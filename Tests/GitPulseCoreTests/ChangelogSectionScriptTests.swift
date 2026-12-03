import Foundation
import Testing

/// `Scripts/changelog-section.sh` builds the release notes; a silent break would only show at release time.
struct ChangelogSectionScriptTests {
    private static let changelog = """
        # Changelog

        ## [Unreleased]

        - Next thing.

        ## [0.2.0] - 2026-02-01

        ### Fixed

        - A bug.

        [0.2.0]: https://github.com/drosam/gitpulse/compare/v0.1.0...v0.2.0

        ## [0.1.0] - 2026-01-01

        ## [0.0.1] - 2025-12-01

        - First.

        [0.1.0]: https://github.com/drosam/gitpulse/releases/tag/v0.1.0
        """

    private func run(_ version: String) throws -> (status: Int32, output: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("CHANGELOG-\(UUID().uuidString).md")
        try Self.changelog.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let script = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Scripts/changelog-section.sh")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, version, file.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test func printsOnlyTheRequestedSectionWithoutLinkReferences() throws {
        let result = try run("0.2.0")
        #expect(result.status == 0)
        #expect(result.output.contains("- A bug."))
        #expect(!result.output.contains("compare/"))
        #expect(!result.output.contains("Next thing"))
        #expect(!result.output.contains("First."))
    }

    @Test func missingOrEmptySectionFails() throws {
        #expect(try run("9.9.9").status != 0)
        #expect(try run("0.1.0").status != 0)
    }
}
