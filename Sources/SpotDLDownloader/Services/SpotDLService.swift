import Foundation

final class DownloadService {
    private var process: Process?

    var isRunning: Bool {
        process?.isRunning ?? false
    }

    func checkDependencies(completion: @escaping (Result<String, DownloadServiceError>) -> Void) {
        runOneShot(arguments: ProjectPaths.downloaderInvocationPrefix + ["doctor"]) { result in
            switch result {
            case .success(let output):
                let firstLine = output
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                completion(.success(firstLine?.isEmpty == false ? firstLine! : "yt-dlp ready"))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    func preview(
        queries: [String],
        outputFolder: String,
        mediaKind: MediaKind,
        completion: @escaping (Result<PreviewResponse, DownloadServiceError>) -> Void
    ) {
        let arguments = ProjectPaths.downloaderInvocationPrefix + [
            "preview",
            "--json",
            "--media", mediaKind.rawValue,
            "--output-dir", URL(fileURLWithPath: outputFolder).standardizedFileURL.path
        ] + queries

        runOneShot(arguments: arguments) { result in
            completion(Self.decodeResult(result, as: PreviewResponse.self))
        }
    }

    func health(
        outputFolder: String,
        probeNetwork: Bool = true,
        completion: @escaping (Result<HelperHealthReport, DownloadServiceError>) -> Void
    ) {
        var arguments = ProjectPaths.downloaderInvocationPrefix + [
            "health",
            "--json",
            "--output-dir", URL(fileURLWithPath: outputFolder).standardizedFileURL.path
        ]
        if !probeNetwork {
            arguments.append("--no-network")
        }

        runOneShot(arguments: arguments) { result in
            completion(Self.decodeResult(result, as: HelperHealthReport.self))
        }
    }

    func download(
        command: DownloadCommand,
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        try runStreaming(arguments: command.arguments, output: output, completion: completion)
    }

    func repairLibrary(
        folders: [String],
        apply: Bool,
        recursive: Bool,
        searchLyrics: Bool,
        lyricsStyle: LyricsStyle,
        updateArtwork: Bool,
        overwriteArtwork: Bool,
        minConfidence: Double,
        renamePattern: String? = nil,
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        let folderPaths = folders.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let selectionFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("spotify-downloader-library-\(UUID().uuidString).json")
        try JSONEncoder().encode(folderPaths).write(to: selectionFile, options: .atomic)
        var arguments = ProjectPaths.downloaderInvocationPrefix
            + ["library", "--paths-file", selectionFile.path]
            + ["--json-events", "--min-confidence", String(format: "%.2f", max(0, min(1, minConfidence)))]

        if apply {
            arguments.append("--apply")
        }
        if !recursive {
            arguments.append("--no-recursive")
        }
        if !searchLyrics {
            arguments.append("--no-lyrics")
        } else if lyricsStyle != .plain {
            arguments.append(contentsOf: ["--lyrics-style", lyricsStyle.rawValue])
        }
        if !updateArtwork {
            arguments.append("--no-artwork")
        }
        if overwriteArtwork {
            arguments.append("--overwrite-artwork")
        }
        if apply, let renamePattern, renamePattern.trimmingCharacters(in: .whitespaces).isEmpty == false {
            arguments.append(contentsOf: ["--rename-pattern", renamePattern])
        }

        do {
            try runStreaming(arguments: arguments, output: output) { code in
                try? FileManager.default.removeItem(at: selectionFile)
                completion(code)
            }
        } catch {
            try? FileManager.default.removeItem(at: selectionFile)
            throw error
        }
    }

    func embedLRCFiles(
        folders: [String],
        recursive: Bool,
        keepLRC: Bool,
        lyricsStyle: LyricsStyle,
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        let folderPaths = folders.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        var arguments = ProjectPaths.downloaderInvocationPrefix
            + ["embed-lrc"]
            + folderPaths
            + ["--json-events", "--lyrics-style", lyricsStyle.rawValue]

        if !recursive {
            arguments.append("--no-recursive")
        }
        if keepLRC {
            arguments.append("--keep-lrc")
        }

        try runStreaming(arguments: arguments, output: output, completion: completion)
    }

    func cleanLyricsTimestamps(
        folders: [String],
        recursive: Bool,
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        let folderPaths = folders.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        var arguments = ProjectPaths.downloaderInvocationPrefix
            + ["clean-lyrics"]
            + folderPaths
            + ["--json-events"]
        if !recursive {
            arguments.append("--no-recursive")
        }
        try runStreaming(arguments: arguments, output: output, completion: completion)
    }

    func installFFmpeg(
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        let arguments = ProjectPaths.downloaderInvocationPrefix + ["ffmpeg-install", "--json-events"]
        try runStreaming(arguments: arguments, output: output, completion: completion)
    }

    /// The most recent `limit` sessions, newest first. Safe to call off the main thread.
    static func downloadHistory(limit: Int = 500) -> [HistoryEntry] {
        let path = Defaults.historyPath
        guard let contents = try? String(contentsOfFile: path, encoding: .utf8) else {
            return []
        }
        let decoder = JSONDecoder()
        var entries: [HistoryEntry] = []
        let recentLines = contents.split(whereSeparator: \.isNewline).suffix(limit)
        for line in recentLines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty == false, let data = trimmed.data(using: .utf8) else { continue }
            if let entry = try? decoder.decode(HistoryEntry.self, from: data) {
                entries.append(entry)
            }
        }
        return entries.reversed()
    }

    func clearHistory() {
        try? FileManager.default.removeItem(atPath: Defaults.historyPath)
    }

    private func runStreaming(
        arguments: [String],
        output: @escaping (String) -> Void,
        completion: @escaping (Int32) -> Void
    ) throws {
        guard process == nil || process?.isRunning == false else {
            throw DownloadServiceError.alreadyRunning
        }

        let newProcess = Process()
        newProcess.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        newProcess.arguments = arguments
        newProcess.environment = Self.processEnvironment()

        let standardOutput = Pipe()
        let standardError = Pipe()
        newProcess.standardOutput = standardOutput
        newProcess.standardError = standardError

        try newProcess.run()
        process = newProcess

        let readers = DispatchGroup()
        for pipe in [standardOutput, standardError] {
            readers.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                var lines = ProcessOutputLines()
                let handle = pipe.fileHandleForReading
                while true {
                    let bytes = handle.availableData
                    if bytes.isEmpty { break }
                    for line in lines.append(bytes) {
                        output(Self.cleaned(line))
                    }
                }
                if let lastLine = lines.finish() {
                    output(Self.cleaned(lastLine))
                }
                readers.leave()
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            newProcess.waitUntilExit()
            readers.wait()
            DispatchQueue.main.async {
                self?.process = nil
                completion(newProcess.terminationStatus)
            }
        }
    }

    func cancel() {
        process?.terminate()
    }

    func runOneShot(
        arguments: [String],
        completion: @escaping (Result<String, DownloadServiceError>) -> Void
    ) {
        let newProcess = Process()
        newProcess.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        newProcess.arguments = arguments
        newProcess.environment = Self.processEnvironment()

        let standardOutput = Pipe()
        let standardError = Pipe()
        newProcess.standardOutput = standardOutput
        newProcess.standardError = standardError

        do {
            try newProcess.run()
        } catch {
            completion(.failure(.launchFailed(error.localizedDescription)))
            return
        }

        let readers = DispatchGroup()
        var outputData = Data()
        var errorData = Data()
        readers.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outputData = standardOutput.fileHandleForReading.readDataToEndOfFile()
            readers.leave()
        }
        readers.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errorData = standardError.fileHandleForReading.readDataToEndOfFile()
            readers.leave()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            newProcess.waitUntilExit()
            readers.wait()
            let output = String(decoding: outputData, as: UTF8.self)
            if newProcess.terminationStatus == 0 {
                completion(.success(output))
            } else {
                let error = String(decoding: errorData, as: UTF8.self)
                completion(.failure(.commandFailed((error + output).trimmingCharacters(in: .whitespacesAndNewlines))))
            }
        }
    }

    private static func decodeResult<T: Decodable>(
        _ result: Result<String, DownloadServiceError>,
        as type: T.Type
    ) -> Result<T, DownloadServiceError> {
        switch result {
        case .success(let output):
            return decodeOutput(output, as: type)
        case .failure(.commandFailed(let output)):
            if case .success(let decoded) = decodeOutput(output, as: type) {
                return .success(decoded)
            }
            return .failure(.commandFailed(output))
        case .failure(let error):
            return .failure(error)
        }
    }

    private static func decodeOutput<T: Decodable>(
        _ output: String,
        as type: T.Type
    ) -> Result<T, DownloadServiceError> {
        guard let data = output.data(using: .utf8) else {
            return .failure(.commandFailed("The downloader returned non-UTF-8 output."))
        }
        do {
            return .success(try JSONDecoder().decode(T.self, from: data))
        } catch {
            return .failure(.commandFailed("Could not parse downloader output: \(error.localizedDescription)\n\(output)"))
        }
    }

    private static func processEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let extraPaths = [
            ProjectPaths.bundledBinURL.path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/Library/Frameworks/Python.framework/Versions/Current/bin",
            "/Library/Frameworks/Python.framework/Versions/3.13/bin",
            "/Library/Frameworks/Python.framework/Versions/3.12/bin",
            "/Library/Frameworks/Python.framework/Versions/3.11/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]
        let existingPath = environment["PATH"] ?? ""
        environment["PATH"] = (extraPaths + [existingPath]).filter { !$0.isEmpty }.joined(separator: ":")
        environment["PYTHONUNBUFFERED"] = "1"
        environment["TERM"] = "dumb"
        if FileManager.default.isExecutableFile(atPath: ProjectPaths.bundledFFmpegURL.path) {
            environment["SPOTIFY_DOWNLOADER_FFMPEG"] = ProjectPaths.bundledFFmpegURL.path
        }
        return environment
    }

    private static func cleaned(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"\u{001B}\[[0-9;?]*[ -/]*[@-~]"#,
            with: "",
            options: .regularExpression
        )
    }
}

struct ProcessOutputLines {
    private var pending = Data()

    mutating func append(_ bytes: Data) -> [String] {
        pending.append(bytes)
        var result: [String] = []
        while let newline = pending.firstIndex(of: 10) {
            result.append(String(decoding: pending[..<newline], as: UTF8.self) + "\n")
            pending.removeSubrange(pending.startIndex...newline)
        }
        return result
    }

    mutating func finish() -> String? {
        guard !pending.isEmpty else { return nil }
        let result = String(decoding: pending, as: UTF8.self)
        pending.removeAll()
        return result
    }
}

enum DownloadServiceError: LocalizedError {
    case alreadyRunning
    case launchFailed(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            "A download is already running."
        case .launchFailed(let details):
            "Could not start the downloader: \(details)"
        case .commandFailed(let details):
            details.isEmpty ? "The downloader returned an error." : details
        }
    }
}
