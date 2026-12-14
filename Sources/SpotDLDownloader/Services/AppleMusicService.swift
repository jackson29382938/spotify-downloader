import Foundation

struct AppleMusicImportResult {
    let playlistName: String
    /// True when songs went into a playlist that already had this exact name.
    let reusedExistingPlaylist: Bool
    let addedCount: Int
    let failedCount: Int
    /// Songs that were already in the existing playlist and were not added twice.
    let alreadyPresentCount: Int
    let verifiedCopyCount: Int

    func verifiedAllCopies(expectedCount: Int) -> Bool {
        expectedCount > 0 && addedCount == expectedCount
            && verifiedCopyCount == expectedCount && failedCount == 0 && alreadyPresentCount == 0
    }
}

enum AppleMusicImportError: LocalizedError {
    case noCompatibleFiles
    case automationPermissionDenied
    case launchFailed(String)
    case importFailed(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .noCompatibleFiles:
            "No Apple Music-compatible audio files were completed. Use MP3, M4A, or WAV."
        case .automationPermissionDenied:
            "Allow Apple Music Manager to control Music in System Settings › Privacy & Security › Automation, then try again."
        case .launchFailed(let details):
            "Could not open Apple Music: \(details)"
        case .importFailed(let details):
            details.isEmpty ? "Apple Music could not import the downloaded files." : details
        case .invalidResponse:
            "Apple Music finished importing, but the app could not read the result."
        }
    }
}

final class AppleMusicService {
    private static let compatibleExtensions = Set(["mp3", "m4a", "wav"])

    /// Adds files to the playlist with exactly this name, creating it only
    /// when no such playlist exists yet.
    func addToPlaylist(
        filePaths: [String],
        playlistName: String,
        stagingFolder: URL? = nil,
        completion: @escaping (Result<AppleMusicImportResult, AppleMusicImportError>) -> Void
    ) {
        let compatiblePaths = uniqueCompatiblePaths(from: filePaths)
        guard compatiblePaths.isEmpty == false else {
            completion(.failure(.noCompatibleFiles))
            return
        }

        let requestedName = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseName = requestedName.isEmpty ? Defaults.appleMusicPlaylistName : requestedName
        let process = Process()
        let outputPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let stagingPrefix = stagingFolder.map { $0.resolvingSymlinksInPath().path + "/" } ?? ""
        process.arguments = ["-e", Self.importScript, baseName, stagingPrefix] + compatiblePaths
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        Self.run(process, readingFrom: outputPipe) { process, data in
            completion(Self.parseImportResult(String(decoding: data, as: UTF8.self), status: process.terminationStatus))
        } launchFailed: { error in
            completion(.failure(.launchFailed(error.localizedDescription)))
        }
    }

    static func parseImportResult(_ response: String, status: Int32) -> Result<AppleMusicImportResult, AppleMusicImportError> {
        let output = response.trimmingCharacters(in: .newlines)
        if status != 0 {
            if output.contains("-1743") || output.localizedCaseInsensitiveContains("not authorized") {
                return .failure(.automationPermissionDenied)
            }
            return .failure(.importFailed(output.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        // Name may contain tabs. The final five fields belong to the protocol.
        let fields = output.components(separatedBy: "\t")
        guard fields.count >= 6 else { return .failure(.invalidResponse) }
        let state = fields[fields.count - 5]
        let counts = fields.suffix(4).compactMap { Int($0) }
        guard ["created", "existing"].contains(state),
              counts.count == 4, counts.allSatisfy({ $0 >= 0 }), counts[3] <= counts[0] else {
            return .failure(.invalidResponse)
        }
        return .success(AppleMusicImportResult(
            playlistName: fields.dropLast(5).joined(separator: "\t"),
            reusedExistingPlaylist: state == "existing",
            addedCount: counts[0], failedCount: counts[1],
            alreadyPresentCount: counts[2], verifiedCopyCount: counts[3]
        ))
    }

    /// Names of the user's regular playlists, or nil when Music is not open
    /// (it is never launched just to check) or could not be asked.
    func existingPlaylistNames(completion: @escaping ([String]?) -> Void) {
        let process = Process()
        let outputPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", Self.playlistNamesScript]
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice
        Self.run(process, readingFrom: outputPipe) { process, data in
            let lines = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines)
            guard process.terminationStatus == 0, lines.first == Self.musicRunningMarker else {
                completion(nil)
                return
            }
            completion(lines.dropFirst().filter { $0.isEmpty == false })
        } launchFailed: { _ in
            completion(nil)
        }
    }

    /// Starts `process` and reads its output while it runs. Reading only after
    /// exit can deadlock once the output fills the pipe buffer.
    private static func run(
        _ process: Process,
        readingFrom pipe: Pipe,
        completion: @escaping (Process, Data) -> Void,
        launchFailed: @escaping (Error) -> Void
    ) {
        do {
            try process.run()
        } catch {
            launchFailed(error)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            completion(process, data)
        }
    }

    private static let musicRunningMarker = "MUSIC_RUNNING"

    private func uniqueCompatiblePaths(from filePaths: [String]) -> [String] {
        var seen = Set<String>()
        return filePaths.compactMap { path in
            let standardizedPath = URL(fileURLWithPath: path).standardizedFileURL.path
            let pathExtension = URL(fileURLWithPath: standardizedPath).pathExtension.lowercased()
            guard Self.compatibleExtensions.contains(pathExtension),
                  FileManager.default.fileExists(atPath: standardizedPath),
                  seen.insert(standardizedPath).inserted else {
                return nil
            }
            return standardizedPath
        }
    }

    private static let playlistNamesScript = #"""
    if application "Music" is running then
        tell application "Music"
            try
                set playlistNames to name of every user playlist whose smart is false and special kind is none
            on error
                set playlistNames to name of every user playlist
            end try
        end tell
        set AppleScript's text item delimiters to linefeed
        return "MUSIC_RUNNING" & linefeed & (playlistNames as text)
    end if
    return "MUSIC_CLOSED"
    """#

    private static let importScript = #"""
    on run argv
        set requestedName to item 1 of argv
        set stagingPrefix to item 2 of argv
        set filePaths to items 3 thru (count argv) of argv

        tell application "Music"
            -- Reuse a regular playlist with exactly this name (case-sensitive).
            try
                set candidates to every user playlist whose name is requestedName and smart is false and special kind is none
            on error
                set candidates to every user playlist whose name is requestedName
            end try
            set targetPlaylist to missing value
            considering case
                repeat with candidate in candidates
                    if (name of candidate) is requestedName then
                        set targetPlaylist to contents of candidate
                        exit repeat
                    end if
                end repeat
            end considering

            set reusedPlaylist to targetPlaylist is not missing value
            set existingPaths to {}
            if reusedPlaylist then
                try
                    repeat with trackLocation in (get location of every file track of targetPlaylist)
                        try
                            set end of existingPaths to POSIX path of (contents of trackLocation)
                        end try
                    end repeat
                end try
            else
                set targetPlaylist to make new user playlist with properties {name:requestedName}
            end if

            set addedCount to 0
            set failedCount to 0
            set presentCount to 0
            set verifiedCopyCount to 0
            repeat with filePath in filePaths
                set posixPath to contents of filePath
                if existingPaths contains posixPath then
                    set presentCount to presentCount + 1
                else
                    try
                        set importedTrack to add (POSIX file posixPath as alias) to targetPlaylist
                        set addedCount to addedCount + 1
                        if stagingPrefix is not "" then
                            try
                                if class of importedTrack is list then set importedTrack to item 1 of importedTrack
                                set importedLocation to POSIX path of ((location of importedTrack) as alias)
                                if importedLocation does not start with stagingPrefix and importedLocation is not posixPath then
                                    set verifiedCopyCount to verifiedCopyCount + 1
                                end if
                            end try
                        end if
                    on error
                        set failedCount to failedCount + 1
                    end try
                end if
            end repeat

            if addedCount is 0 and presentCount is 0 then
                if not reusedPlaylist then delete targetPlaylist
                error "Apple Music could not import any of the downloaded files."
            end if

            if reusedPlaylist then
                set playlistState to "existing"
            else
                set playlistState to "created"
            end if
            activate
            return (name of targetPlaylist) & tab & playlistState & tab & addedCount & tab & failedCount & tab & presentCount & tab & verifiedCopyCount
        end tell
    end run
    """#
}
