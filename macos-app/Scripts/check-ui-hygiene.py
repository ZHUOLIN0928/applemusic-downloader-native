#!/usr/bin/env python3
"""AMDL macOS SwiftUI UI 卫生与第一方规范自动化硬门禁。

强检规则 (阻断违反 Apple 第一方设计规范的写法):
1. NO-TOOLBAR-NIL: 禁止 window.toolbar = nil；
2. NO-WINDOW-BG-DRAG: 禁止 window.isMovableByWindowBackground = true；
3. NO-PLAIN-BUTTON: 禁止在 Views/** 中使用裸 .buttonStyle(.plain)；
4. NO-ADHOC-FONT-SIZE: 禁止在 Views/** 中硬编码 .font(.system(size:)；
5. NO-SIDEBAR-GLASS-ON-GLASS: 禁止在 Views/Sidebar/** 中叠加 .glassEffect / nativeLiquidGlassCapsule；
6. NO-GRID-CELL-SHADOW: 禁止在 Views/Browse/** 中挂 .shadow(；
7. NO-SHEET-SILENT-TRY: 禁止在 Views/Sheets/** 中使用 try? 静默吞错；
8. NO-ASYNC-AFTER-HACK: 禁止在 Views/** 中使用 DispatchQueue.main.asyncAfter；
9. NO-OVERSIZED-VIEW: 禁止 Views/** 中单文件超过 400 行（除非显式注明 // AMDL-UI-ALLOW:）。

若极少数底层系统封装确有正当理由，可在该行末尾显式注明 `// AMDL-UI-ALLOW: <理由>` 供审签。
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

MACOS_APP_ROOT = Path(__file__).resolve().parent.parent
APP_ROOT = MACOS_APP_ROOT / "Sources" / "AMDLApp"
ALLOW_MARKER = "AMDL-UI-ALLOW:"
MAX_VIEW_LINES = 400

RULES: list[tuple[str, re.Pattern[str], str, str]] = [
    (
        "NO-TOOLBAR-NIL",
        re.compile(r"\bwindow\.toolbar\s*=\s*nil\b"),
        "app",
        "禁止清空原生窗口 toolbar（会销毁侧栏折叠键并引发红绿灯碰撞）",
    ),
    (
        "NO-WINDOW-BG-DRAG",
        re.compile(r"\bisMovableByWindowBackground\s*=\s*true\b"),
        "app",
        "禁止开启全局 isMovableByWindowBackground（会与文本划选和列表交互冲突）",
    ),
    (
        "NO-PLAIN-BUTTON",
        re.compile(r"\.buttonStyle\(\s*\.plain\s*\)"),
        "views",
        "禁止在 Views 中使用裸 .buttonStyle(.plain)，请改用 DesignSystem/ButtonStyles.swift 语义样式",
    ),
    (
        "NO-ADHOC-FONT-SIZE",
        re.compile(r"\.font\(\s*\.system\(\s*size\s*:"),
        "views",
        "禁止在 Views 中硬编码 .font(.system(size:))，请使用 AMDLTheme.font* 语义字号梯度",
    ),
    (
        "NO-SIDEBAR-GLASS-ON-GLASS",
        re.compile(r"\.(?:glassEffect|nativeLiquidGlassCapsule)\b"),
        "sidebar",
        "禁止在 Sidebar 内叠加 Liquid Glass（违背 Glass-on-Glass 规范）",
    ),
    (
        "NO-GRID-CELL-SHADOW",
        re.compile(r"\.shadow\("),
        "browse",
        "禁止在 Views/Browse/** 高频滚动视图内使用 .shadow()（保 120Hz 流畅度）",
    ),
    (
        "NO-SHEET-SILENT-TRY",
        re.compile(r"\btry\?\s+"),
        "sheets",
        "禁止在弹窗视图中使用 try? 静默吞错，请改用 do/catch + InlineFeedbackBanner",
    ),
    (
        "NO-ASYNC-AFTER-HACK",
        re.compile(r"DispatchQueue\.main\.asyncAfter"),
        "views",
        "禁止在 Views 中使用 DispatchQueue.main.asyncAfter 做时序补丁，请改用结构化 Task",
    ),
]


def scope_matches(rel_posix: str, scope: str) -> bool:
    if scope == "app":
        return rel_posix.startswith("Sources/AMDLApp/")
    if scope == "views":
        return rel_posix.startswith("Sources/AMDLApp/Views/")
    if scope == "sidebar":
        return rel_posix.startswith("Sources/AMDLApp/Views/Sidebar/")
    if scope == "browse":
        return rel_posix.startswith("Sources/AMDLApp/Views/Browse/")
    if scope == "sheets":
        return rel_posix.startswith("Sources/AMDLApp/Views/Sheets/")
    return False


def main() -> int:
    if not APP_ROOT.is_dir():
        print("  跳过：Sources/AMDLApp 尚未初始化")
        return 0

    violations: list[str] = []
    allows: list[str] = []
    checked_files = 0

    for dirpath, dirnames, filenames in os.walk(APP_ROOT):
        dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
        for fname in sorted(filenames):
            if not fname.endswith(".swift"):
                continue
            fpath = Path(dirpath) / fname
            rel = fpath.relative_to(MACOS_APP_ROOT).as_posix()
            checked_files += 1
            lines = fpath.read_text(encoding="utf-8", errors="replace").splitlines()

            if scope_matches(rel, "views") and len(lines) > MAX_VIEW_LINES:
                if any(ALLOW_MARKER in line for line in lines):
                    allows.append(
                        f"  [ALLOW] [NO-OVERSIZED-VIEW] {rel} ({len(lines)} lines > {MAX_VIEW_LINES})"
                    )
                else:
                    violations.append(
                        f"  [FAIL]  [NO-OVERSIZED-VIEW] {rel}: 文件共 {len(lines)} 行，超过 {MAX_VIEW_LINES} 行上限，请按职责拆分或注明 // {ALLOW_MARKER} <理由>"
                    )

            for lineno, line in enumerate(lines, start=1):
                stripped = line.strip()
                if stripped.startswith("//"):
                    continue
                for rule_id, pattern, scope, hint in RULES:
                    if not scope_matches(rel, scope):
                        continue
                    if pattern.search(line):
                        if ALLOW_MARKER in line:
                            allows.append(f"  [ALLOW] [{rule_id}] {rel}:{lineno} -> {stripped}")
                        else:
                            violations.append(f"  [FAIL]  [{rule_id}] {rel}:{lineno}: {hint}")

    print(f"  已检 {checked_files} 个 SwiftUI 源码文件 (9 条 Apple 第一方 UI 卫生强检规则)")
    for item in allows:
        print(item)
    for item in violations:
        print(item)

    if violations:
        print(f"  [BLOCKED] 发现 {len(violations)} 处 UI 卫生与第一方规范违规，门禁阻断！")
        return 1

    print("  OK: Apple 第一方 UI 卫生与控件规范门禁通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
