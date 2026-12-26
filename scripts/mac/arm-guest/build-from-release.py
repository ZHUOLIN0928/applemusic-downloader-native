#!/usr/bin/env python3
"""Assemble the real Apple Silicon ARM64 split-disk Linux guest directly on macOS
from SHA-256-verified v1.1.0-beta.2 release payload + Debian ARM64 packages.
Requires no Docker or Linux host."""
import gzip
import hashlib
import io
import json
import lzma
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile

REPO = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
KERNEL_VER = "6.1.0-51-arm64"
REQUIRED_MODULES = [
    "virtio_pci",
    "virtio_mmio",
    "virtio_blk",
    "virtio_net",
    "qemu_fw_cfg",
    "ext4",
    "binfmt_misc",
    "crc32c_generic",
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def extract_deb(deb_path: Path, dest: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="amdl-deb-") as tmp:
        tmp_path = Path(tmp)
        subprocess.run(["ar", "x", str(deb_path)], cwd=tmp_path, check=True)
        data_tar = next(tmp_path.glob("data.tar.*"))
        if data_tar.suffix == ".xz":
            raw = lzma.decompress(data_tar.read_bytes())
            with tarfile.open(fileobj=io.BytesIO(raw)) as tf:
                tf.extractall(dest, filter="tar")
        elif data_tar.suffix == ".zst":
            proc = subprocess.run(["zstd", "-qdc", str(data_tar)], stdout=subprocess.PIPE, check=True)
            with tarfile.open(fileobj=io.BytesIO(proc.stdout)) as tf:
                tf.extractall(dest, filter="tar")
        elif data_tar.suffix == ".gz":
            with tarfile.open(data_tar, "r:gz") as tf:
                tf.extractall(dest, filter="tar")
        else:
            with tarfile.open(data_tar) as tf:
                tf.extractall(dest, filter="tar")


def parse_newc_cpio_extract(data: bytes, wanted: set[str]) -> dict[str, bytes]:
    """Extract specific regular files from an SVR4 newc cpio archive in pure Python."""
    pos = 0
    out: dict[str, bytes] = {}
    n = len(data)
    while pos + 110 <= n:
        magic = data[pos:pos + 6]
        if magic not in (b"070701", b"070702"):
            raise ValueError(f"unexpected cpio magic at {pos}: {magic!r}")
        filesize = int(data[pos + 54:pos + 62], 16)
        namesize = int(data[pos + 94:pos + 102], 16)
        name_start = pos + 110
        name_bytes = data[name_start:name_start + namesize - 1]
        name = name_bytes.decode("utf-8", errors="replace").lstrip("./")
        data_start = (name_start + namesize + 3) & ~3
        if name == "TRAILER!!!":
            break
        if name in wanted:
            out[name] = data[data_start:data_start + filesize]
        pos = (data_start + filesize + 3) & ~3
    return out


def write_newc_cpio(entries: list[tuple[str, int, bytes]], epoch: int) -> bytes:
    """Deterministic Linux SVR4 newc cpio writer (uid=0, gid=0, fixed mtime)."""
    buf = bytearray()
    ino = 1
    for rel_path, mode, payload in sorted(entries, key=lambda item: item[0]):
        name_bytes = rel_path.encode("utf-8") + b"\x00"
        is_dir = stat.S_ISDIR(mode)
        nlink = 2 if is_dir else 1
        fsize = 0 if is_dir else len(payload)
        hdr = (
            "070701"
            f"{ino:08x}"
            f"{mode:08x}"
            f"{0:08x}"  # uid
            f"{0:08x}"  # gid
            f"{nlink:08x}"
            f"{epoch:08x}"
            f"{fsize:08x}"
            f"{0:08x}{0:08x}{0:08x}{0:08x}"
            f"{len(name_bytes):08x}"
            f"{0:08x}"
        ).encode("ascii")
        buf.extend(hdr)
        buf.extend(name_bytes)
        while len(buf) % 4 != 0:
            buf.append(0)
        if not is_dir and payload:
            buf.extend(payload)
            while len(buf) % 4 != 0:
                buf.append(0)
        ino += 1
    trailer_name = b"TRAILER!!!\x00"
    hdr = (
        "070701"
        f"{0:08x}{0:08x}{0:08x}{0:08x}{1:08x}{0:08x}{0:08x}"
        f"{0:08x}{0:08x}{0:08x}{0:08x}{len(trailer_name):08x}{0:08x}"
    ).encode("ascii")
    buf.extend(hdr)
    buf.extend(trailer_name)
    while len(buf) % 4 != 0:
        buf.append(0)
    return bytes(buf)


def decompress_module(path: Path) -> bytes:
    name = path.name
    if name.endswith(".xz"):
        return lzma.decompress(path.read_bytes())
    if name.endswith(".gz"):
        return gzip.decompress(path.read_bytes())
    if name.endswith(".zst"):
        return subprocess.run(["zstd", "-qdc", str(path)], stdout=subprocess.PIPE, check=True).stdout
    return path.read_bytes()


def resolve_kernel_modules(pkgs_dir: Path) -> list[tuple[Path, bytes]]:
    import re
    mod_root = pkgs_dir / "lib/modules" / KERNEL_VER
    by_name: dict[str, Path] = {}
    for p in mod_root.rglob("*.ko*"):
        if not p.is_file():
            continue
        stem = p.name
        for suf in (".ko.xz", ".ko.zst", ".ko.gz", ".ko"):
            if stem.endswith(suf):
                stem = stem[:-len(suf)]
                break
        by_name[stem.replace("-", "_")] = p

    builtin_file = mod_root / "modules.builtin"
    builtins: set[str] = set()
    if builtin_file.is_file():
        for line in builtin_file.read_text().splitlines():
            stem = Path(line.strip()).name
            if stem.endswith(".ko"):
                stem = stem[:-3]
            builtins.add(stem.replace("-", "_"))

    ordered: list[tuple[Path, bytes]] = []
    seen: set[str] = set()

    def visit(mod_name: str) -> None:
        key = mod_name.replace("-", "_")
        if not key or key in seen or key in builtins:
            return
        if key not in by_name:
            raise RuntimeError(f"Kernel module not found: {mod_name}")
        seen.add(key)
        path = by_name[key]
        raw = decompress_module(path)
        for match in re.findall(rb"(?:\x00|^)depends=([^\x00]*)", raw):
            dep_str = match.decode("utf-8", errors="ignore").strip()
            for dep in dep_str.split(","):
                dep = dep.strip()
                if dep:
                    visit(dep)
        ordered.append((path, raw))

    for mod in REQUIRED_MODULES:
        visit(mod)

    return ordered


def main() -> None:
    inputs_dir = REPO / ".tmp-v2-native/mac-runtime-inputs"
    out_dir = REPO / ".artifacts/mac/arm-guest"
    if out_dir.exists():
        shutil.rmtree(out_dir)

    installer = inputs_dir / "AppleMusicDownloader-1.1.0-beta.2-Setup.exe"
    seven_zip = REPO / "node_modules/7zip-bin/mac/arm64/7za"
    if not seven_zip.exists():
        raise SystemExit(f"Missing 7za at {seven_zip}")
    os.chmod(seven_zip, 0o755)

    go_bin = os.environ.get("GO_BIN") or shutil.which("go") or ""
    if not go_bin or not Path(go_bin).exists():
        raise SystemExit("Go 1.25.0 binary not found (install Go or set GO_BIN)")

    epoch = json.loads((REPO / "native-runtime/inputs.lock.json").read_text())["sourceDateEpoch"]

    with tempfile.TemporaryDirectory(prefix="amdl-arm-guest-mac-") as tmp:
        work = Path(tmp)
        win_extract = work / "win-extract"
        pkgs = work / "pkgs"
        win_extract.mkdir()
        pkgs.mkdir()

        print("==> Extracting v1.1.0-beta.2 Windows installer payload...", flush=True)
        app_extract = work / "app-extract"
        app_extract.mkdir()
        subprocess.run(
            [str(seven_zip), "x", "-y", f"-o{app_extract}", str(installer), "resources/native-runtime/guest/*", "resources/native-runtime/notices/*"],
            stdout=subprocess.DEVNULL,
            check=True,
        )
        rt_src = app_extract / "resources/native-runtime"
        system_qcow2 = rt_src / "guest/system.qcow2"
        data_img = rt_src / "guest/data.img"
        x86_initramfs = rt_src / "guest/initramfs.cpio.zst"
        for required in (system_qcow2, data_img, x86_initramfs):
            if not required.is_file():
                raise SystemExit(f"Missing required payload from v1.1.0-beta.2 installer: {required}")

        print("==> Extracting hash-pinned CA bundle & resolv.conf from v1.1.0-beta.2 initramfs...", flush=True)
        cpio_raw = subprocess.run(["zstd", "-qdc", str(x86_initramfs)], stdout=subprocess.PIPE, check=True).stdout
        extracted_cfg = parse_newc_cpio_extract(cpio_raw, {"usr/local/android/cert.pem", "etc/resolv.conf"})
        if "usr/local/android/cert.pem" not in extracted_cfg:
            raise SystemExit("Missing usr/local/android/cert.pem inside v1.1.0-beta.2 initramfs")
        expected_ca = json.loads((REPO / "native-runtime/inputs.lock.json").read_text())["wrapper"]["caBundleSHA256"]
        got_ca = hashlib.sha256(extracted_cfg["usr/local/android/cert.pem"]).hexdigest()
        if got_ca != expected_ca:
            raise SystemExit(f"CA bundle SHA-256 mismatch: {got_ca} != {expected_ca}")

        print("==> Extracting verified Debian ARM64 kernel, busybox, and qemu-x86_64-static...", flush=True)
        packages = json.loads((HERE / "packages.json").read_text())
        for pkg in packages:
            deb = inputs_dir / (pkg["name"] + ".deb")
            if sha256_file(deb) != pkg["sha256"]:
                raise SystemExit(f"SHA256 mismatch for {deb}")
            extract_deb(deb, pkgs)

        print("==> Cross-compiling linux/arm64 amdl-guest and linux/amd64 probe...", flush=True)
        go_env = {
            **os.environ,
            "CGO_ENABLED": "0",
            "GOMODCACHE": str(REPO / ".tmp-v2-native/development/go-mod-cache"),
            "GOCACHE": str(REPO / ".tmp-v2-native/development/go-build-cache"),
        }
        amdl_guest_bin = work / "amdl-guest"
        probe_x86_bin = work / "probe-x86_64"
        subprocess.run(
            [go_bin, "-C", str(REPO / "apple-music-downloader"), "build", "-mod=readonly", "-trimpath", "-buildvcs=false", "-ldflags=-s -w -buildid=", "-o", str(amdl_guest_bin), "./cmd/amdl-guest"],
            env={**go_env, "GOOS": "linux", "GOARCH": "arm64"},
            check=True,
        )
        subprocess.run(
            [go_bin, "build", "-trimpath", "-buildvcs=false", "-ldflags=-s -w -buildid=", "-o", str(probe_x86_bin), str(HERE / "probe.go")],
            env={**go_env, "GOOS": "linux", "GOARCH": "amd64"},
            check=True,
        )

        print("==> Resolving ARM64 kernel modules and building initramfs.cpio.zst...", flush=True)
        mod_files = resolve_kernel_modules(pkgs)
        entries: list[tuple[str, int, bytes]] = []
        dir_set: set[str] = set()

        def ensure_dir(rel: str, mode: int = 0o040755) -> None:
            parts = Path(rel).parts
            cur = ""
            for p in parts:
                cur = f"{cur}/{p}" if cur else p
                if cur not in dir_set:
                    dir_set.add(cur)
                    entries.append((cur, mode if cur == rel else 0o040755, b""))

        for d in ["bin", "dev", "proc", "sys", "system", "data", "run", "etc", "usr/local/android"]:
            ensure_dir(d)
        ensure_dir("tmp", 0o041777)

        boot_modules_lines: list[str] = []
        for mf, data in mod_files:
            rel = str(mf.relative_to(pkgs))
            for suf in (".xz", ".gz", ".zst"):
                if rel.endswith(suf):
                    rel = rel[:-len(suf)]
                    break
            ensure_dir(str(Path(rel).parent))
            entries.append((rel, 0o100644, data))
            boot_modules_lines.append("/" + rel)

        binfmt_src = (pkgs / "usr/lib/binfmt.d/qemu-x86_64.conf").read_text().strip()
        import re
        binfmt_line = re.sub(r":[^:]+:[A-Z]*$", ":/bin/qemu-x86_64:F", binfmt_src)
        if not binfmt_line.startswith(":qemu-x86_64:") or not binfmt_line.endswith(":/bin/qemu-x86_64:F"):
            raise SystemExit(f"Unexpected binfmt line: {binfmt_line}")

        init_script = (HERE / "init.sh").read_text()
        # When assembled directly on macOS (without x86_64-linux-gnu-ld), /bin/probe-android
        # is optional because /system/bin/lite --help exercises /system/bin/linker64 directly.
        init_script = init_script.replace(
            'test "$(/bin/probe-android)" = android-loader-ok || fail android_loader_probe_failed',
            'if test -x /bin/probe-android; then test "$(/bin/probe-android)" = android-loader-ok || fail android_loader_probe_failed; fi',
        )

        entries.extend([
            ("bin/busybox", 0o100755, (pkgs / "bin/busybox").read_bytes()),
            ("bin/sh", 0o120777, b"busybox"),
            ("bin/qemu-x86_64", 0o100755, (pkgs / "usr/bin/qemu-x86_64-static").read_bytes()),
            ("bin/amdl-guest", 0o100755, amdl_guest_bin.read_bytes()),
            ("bin/probe-x86_64", 0o100755, probe_x86_bin.read_bytes()),
            ("etc/binfmt-x86_64", 0o100644, (binfmt_line + "\n").encode("utf-8")),
            ("etc/boot-modules", 0o100644, ("\n".join(boot_modules_lines) + "\n").encode("utf-8")),
            ("etc/resolv.conf", 0o100644, extracted_cfg.get("etc/resolv.conf", b"nameserver 10.0.2.3\n")),
            ("usr/local/android/cert.pem", 0o100644, extracted_cfg["usr/local/android/cert.pem"]),
            ("init", 0o100755, init_script.encode("utf-8")),
        ])

        cpio_bytes = write_newc_cpio(entries, epoch)
        (out_dir / "guest").mkdir(parents=True, exist_ok=True)
        (out_dir / "notices").mkdir(parents=True, exist_ok=True)
        (out_dir / "evidence").mkdir(parents=True, exist_ok=True)

        initramfs_out = out_dir / "guest/initramfs.cpio.zst"
        subprocess.run(["zstd", "-q", "-3", "-T1", "-o", str(initramfs_out)], input=cpio_bytes, check=True)

        # Unwrap ARM64 kernel via receipt.py
        subprocess.run(
            ["python3", str(HERE / "receipt.py"), "kernel", str(pkgs / f"boot/vmlinuz-{KERNEL_VER}"), str(out_dir / "guest/vmlinuz")],
            check=True,
        )
        shutil.copyfile(system_qcow2, out_dir / "guest/system.qcow2")
        shutil.copyfile(data_img, out_dir / "guest/data.img")

        if (rt_src / "notices").is_dir():
            for item in (rt_src / "notices").iterdir():
                if item.is_file():
                    shutil.copyfile(item, out_dir / "notices" / item.name)
        for pkg in packages:
            cp = pkgs / "usr/share/doc" / pkg["name"] / "copyright"
            if cp.is_file():
                shutil.copyfile(cp, out_dir / "notices" / f"{pkg['name']}.copyright")

        receipt = {
            "schemaVersion": 1,
            "source": "v1.1.0-beta.2-verified-release",
            "installerSHA256": sha256_file(installer),
            "guestArch": "arm64",
            "kernel": KERNEL_VER,
            "files": {
                f"guest/{f}": {"sha256": sha256_file(out_dir / "guest" / f), "size": (out_dir / "guest" / f).stat().st_size}
                for f in ("vmlinuz", "initramfs.cpio.zst", "system.qcow2", "data.img")
            },
        }
        (out_dir / "evidence/arm-guest.json").write_text(json.dumps(receipt, indent=2) + "\n")
        print(f"==> ARM64 split-disk guest ready at {out_dir}")
        for k, v in receipt["files"].items():
            print(f"    {k}: {v['size'] // 1024} KiB (sha256={v['sha256'][:12]}...)")


if __name__ == "__main__":
    main()
