import CryptoKit
import Foundation
import Testing
@testable import AMDLCore

@Suite("RealGoServiceIntegrationTests")
struct RealGoServiceIntegrationTests {
    @Test("AMDLServiceProcess + AMDLClient round-trip against compiled darwin/arm64 amdl-service")
    func realGoServiceHandshakeAndAPI() async throws {
        guard let binaryPath = ProcessInfo.processInfo.environment["AMDL_REAL_SERVICE_BIN"],
              FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return
        }

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("amdl-swift-go-e2e-\(UUID().uuidString)", isDirectory: true)
        let runtimeDir = tempRoot.appendingPathComponent("native-runtime", isDirectory: true)
        let dataDir = tempRoot.appendingPathComponent("data", isDirectory: true)
        let outputDir = tempRoot.appendingPathComponent("downloads", isDirectory: true)
        try fm.createDirectory(at: runtimeDir.appendingPathComponent("qemu", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: runtimeDir.appendingPathComponent("guest", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // Create a minimal structurally-valid ARM64 bundle manifest so amdl-service boots cleanly
        // and exposes its HTTP control API even without starting a live VM guest.
        let dummyFiles: [String: Data] = [
            "qemu/qemu-system-aarch64": Data("#!/bin/sh\nexit 1\n".utf8),
            "guest/vmlinuz": Data("vmlinuz-fixture".utf8),
            "guest/initramfs.cpio.zst": Data("initramfs-fixture".utf8),
            "guest/system.qcow2": Data("system-fixture".utf8),
            "guest/data.img": Data("data-fixture".utf8)
        ]
        var fileIdentities: [String: [String: Any]] = [:]
        for (rel, bytes) in dummyFiles {
            let fileURL = runtimeDir.appendingPathComponent(rel)
            try bytes.write(to: fileURL)
            if rel.hasPrefix("qemu/") {
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fileURL.path)
            }
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            fileIdentities[rel] = ["sha256": digest, "size": bytes.count]
        }

        let manifestObj: [String: Any] = [
            "schemaVersion": 1,
            "wrapperCommit": "ce4f10cbd1f9c926b8dd9b8a1719be1c8e182a88",
            "isolated": true,
            "controlProtocol": 1,
            "guestArch": "arm64",
            "qemu": "qemu/qemu-system-aarch64",
            "kernel": "guest/vmlinuz",
            "initramfs": "guest/initramfs.cpio.zst",
            "systemDisk": "guest/system.qcow2",
            "dataTemplate": "guest/data.img",
            "files": fileIdentities
        ]
        let manifestURL = runtimeDir.appendingPathComponent("bundle.json")
        let manifestData = try JSONSerialization.data(withJSONObject: manifestObj, options: [.prettyPrinted])
        try manifestData.write(to: manifestURL)

        let service = AMDLServiceProcess()
        let paths = AMDLBundlePaths(
            executableURL: URL(fileURLWithPath: binaryPath),
            manifestURL: manifestURL,
            toolDirectoryURL: URL(fileURLWithPath: binaryPath).deletingLastPathComponent()
        )
        let handshake = try await service.start(
            paths: paths,
            dataDirectory: dataDir,
            outputDirectory: outputDir
        )
        #expect(!handshake.version.isEmpty)
        #expect(handshake.port > 0)

        let client = AMDLClient(baseURL: handshake.baseURL, token: handshake.token)
        let state = try await client.getState()
        #expect(state.native == true)
        #expect(!state.downloadDirectory.isEmpty)

        let settings = try await client.getDownloadSettings()
        #expect(!settings.preferences.songFileFormat.isEmpty)

        let updatedSettings = try await client.saveDownloadSettings(settings.preferences)
        #expect(updatedSettings.preferences.songFileFormat == settings.preferences.songFileFormat)

        let concurrency = try await client.getDownloadConcurrency()
        #expect(concurrency.concurrency >= 1)
        let savedConc = try await client.saveDownloadConcurrency(4)
        #expect(savedConc.concurrency == 4)

        let altDir = tempRoot.appendingPathComponent("downloads-alt", isDirectory: true)
        try fm.createDirectory(at: altDir, withIntermediateDirectories: true)
        let switched = try await client.setDownloadDirectory(altDir.path)
        #expect(switched.downloadDirectory.contains("downloads-alt"))

        let caps = try await client.getCapabilities()
        #expect(caps.queue?.state == "ready")
        #expect((caps.qualities?.count ?? 0) >= 4)

        let jobs = try await client.listJobs(limit: 10, summary: true)
        #expect(jobs.jobs.isEmpty)

        await service.shutdown()
    }
}
