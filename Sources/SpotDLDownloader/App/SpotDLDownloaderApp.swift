import AppKit
import SwiftUI

@main
enum Launcher {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--smoke-test") {
            checkPackagedHelper()
            dispatchMain()
        }
        SpotDLDownloaderApp.main()
    }

    private static func checkPackagedHelper() {
        guard FileManager.default.isExecutableFile(atPath: ProjectPaths.bundledDownloaderURL.path) else {
            fputs("The packaged downloader is missing or is not executable.\n", stderr)
            exit(1)
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("music-manager-smoke-\(UUID().uuidString)", isDirectory: true)
        setenv("SPOTIFY_DOWNLOADER_STATE_DIR", directory.path, 1)
        DownloadService().health(outputFolder: directory.path, probeNetwork: false) { result in
            try? FileManager.default.removeItem(at: directory)
            switch result {
            case .success(let report) where report.ok:
                print("Packaged downloader passed offline checks.")
                exit(0)
            case .success(let report):
                for check in report.checks where !check.ok {
                    fputs("\(check.name): \(check.detail)\n", stderr)
                }
            case .failure(let error):
                fputs("\(error.localizedDescription)\n", stderr)
            }
            exit(1)
        }
    }
}

struct SpotDLDownloaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("Apple Music Manager") {
            ContentView()
                .frame(minWidth: 820, minHeight: 620)
        }
        .defaultSize(width: 1140, height: 850)

        Settings {
            SettingsView()
                .tint(Theme.accent)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
