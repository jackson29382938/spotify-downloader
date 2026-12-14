import Foundation
import XCTest
@testable import SpotDLDownloader

final class DownloadServiceTests: XCTestCase {
    func testImportResponseRequiresValidCopyCountsAndRecognizesPermissionDenial() throws {
        let imported = try AppleMusicService.parseImportResult("Fixture\tMix\texisting\t1\t0\t0\t1\n", status: 0).get()
        XCTAssertEqual(imported.playlistName, "Fixture\tMix")
        XCTAssertTrue(imported.reusedExistingPlaylist)
        XCTAssertTrue(imported.verifiedAllCopies(expectedCount: 1))
        for response in ["Fixture\tunknown\t1\t0\t0\t1", "Fixture\tcreated\t1\t-1\t0\t1",
                         "Fixture\tcreated\t1\t0\t0\t2"] {
            guard case .failure(.invalidResponse) = AppleMusicService.parseImportResult(response, status: 0) else {
                return XCTFail("Expected an invalid response")
            }
        }
        guard case .failure(.automationPermissionDenied) =
            AppleMusicService.parseImportResult("Automation denied (-1743)", status: 1) else {
            return XCTFail("Expected an Automation permission error")
        }
    }

    @MainActor func testStagingCleanupRequiresEveryFileAndPreservesSymlinks() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let staging = root.appendingPathComponent("staging")
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let original = root.appendingPathComponent("original.mp3")
        let imported = staging.appendingPathComponent("song.mp3")
        try Data("original audio".utf8).write(to: original)
        XCTAssertFalse(try DownloadViewModel.removeStagingFolder(staging, importedPaths: [imported.path]))
        try manager.createSymbolicLink(at: imported, withDestinationURL: original)
        XCTAssertFalse(try DownloadViewModel.removeStagingFolder(staging, importedPaths: [imported.path]))
        XCTAssertEqual(try Data(contentsOf: original), Data("original audio".utf8))
    }

    @MainActor func testShareableDiagnosticsOmitLocalPathsAndCredentials() {
        let model = DownloadViewModel()
        model.status = .ready(version: "yt-dlp /Users/private")
        model.lastCommand = "--output-dir /Users/private https://example.invalid/?token=secret"
        XCTAssertTrue(model.diagnosticsSummary.contains("Status: Ready"))
        XCTAssertFalse(model.diagnosticsSummary.contains("private"))
        XCTAssertFalse(model.diagnosticsSummary.contains("secret"))
    }

    func testStagedFilesRequireVerifiedCopiesForEveryTrack() {
        func imported(verified: Int, failed: Int = 0) -> AppleMusicImportResult {
            AppleMusicImportResult(
                playlistName: "Test", reusedExistingPlaylist: true, addedCount: 2,
                failedCount: failed, alreadyPresentCount: 0, verifiedCopyCount: verified
            )
        }
        XCTAssertTrue(imported(verified: 2).verifiedAllCopies(expectedCount: 2))
        XCTAssertFalse(imported(verified: 1).verifiedAllCopies(expectedCount: 2))
        XCTAssertFalse(imported(verified: 2, failed: 1).verifiedAllCopies(expectedCount: 2))
        XCTAssertFalse(imported(verified: 2).verifiedAllCopies(expectedCount: 3))
    }

    @MainActor func testStagingCleanupKeepsFilesFromAnEarlierAttempt() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let earlier = folder.appendingPathComponent("Earlier.mp3")
        let imported = folder.appendingPathComponent("Imported.mp3")
        for file in [earlier, imported, folder.appendingPathComponent(".spotify-downloader-manifest.jsonl")] {
            try Data().write(to: file)
        }
        XCTAssertFalse(try DownloadViewModel.removeStagingFolder(folder, importedPaths: [imported.path]))
        XCTAssertTrue(manager.fileExists(atPath: earlier.path))
        try manager.removeItem(at: earlier)
        XCTAssertTrue(try DownloadViewModel.removeStagingFolder(folder, importedPaths: [imported.path]))
        XCTAssertFalse(manager.fileExists(atPath: folder.path))
    }

    @MainActor func testChangedEditorLinksTakePrecedenceOverOldPreview() {
        let selected = DownloadViewModel.selectedQueries(
            editor: ["https://youtu.be/new"],
            previewed: ["https://youtu.be/old"],
            queue: [DownloadQueueItem(url: "https://youtu.be/old")],
            override: nil
        )
        XCTAssertEqual(selected, ["https://youtu.be/new"])
    }

    func testOutputLinesPreserveUtf8AcrossReadBoundaries() {
        var lines = ProcessOutputLines()
        let bytes = Data("Café\nlast".utf8)

        XCTAssertEqual(lines.append(Data(bytes.prefix(4))), [])
        XCTAssertEqual(lines.append(Data(bytes.dropFirst(4))), ["Café\n"])
        XCTAssertEqual(lines.finish(), "last")
    }

    func testOneShotDrainsLargeOutputBeforeWaitingForExit() {
        let finished = expectation(description: "large helper output finishes")
        let service = DownloadService()
        service.runOneShot(arguments: ["/bin/sh", "-c", "printf '%0100000d' 0"]) { result in
            switch result {
            case .success(let output):
                XCTAssertEqual(output.count, 100_000)
            case .failure(let error):
                XCTFail(error.localizedDescription)
            }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
    }

    func testOneShotKeepsStderrOutOfJsonStdout() {
        let finished = expectation(description: "helper output finishes")
        let service = DownloadService()
        service.runOneShot(arguments: ["/bin/sh", "-c", "printf 'progress\\n' >&2; printf '{\"ok\":true}\\n'"]) { result in
            switch result {
            case .success(let output):
                XCTAssertEqual(output.trimmingCharacters(in: .whitespacesAndNewlines), "{\"ok\":true}")
            case .failure(let error):
                XCTFail(error.localizedDescription)
            }
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
    }
}
