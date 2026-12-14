import Foundation

struct DownloadCommand {
    var queries: [String]
    var outputFolder: String
    var mediaKind: MediaKind
    var threads: Int
    var format: AudioFormat
    var bitrate: Bitrate
    var overwrite: ExistingFileBehavior
    var trackNumberPrefix: Bool
    var allowClosestMatch: Bool
    var matchFlexibility: Double
    var searchLyrics: Bool
    var normalizeVolume = false
    var lyricsStyle: LyricsStyle
    var cookiesBrowser: CookiesBrowser
    var artworkMaxSize: ArtworkMaxSize
    var artworkJpeg: Bool
    var debugLogging: Bool
    var retries: Int

    var displayString: String {
        arguments.map { value in
            value.contains(" ") ? "\"\(value)\"" : value
        }.joined(separator: " ")
    }

    var arguments: [String] {
        var values = ProjectPaths.downloaderInvocationPrefix + [
            "download",
            "--media", mediaKind.rawValue,
            "--threads", "\(max(1, threads))",
            "--format", format.rawValue,
            "--bitrate", bitrate.rawValue,
            "--overwrite", overwrite.rawValue,
            "--retries", "\(min(5, max(0, retries)))",
            "--output-dir", URL(fileURLWithPath: outputFolder).standardizedFileURL.path,
            "--json-events"
        ]

        if !trackNumberPrefix {
            values.append("--no-track-number-prefix")
        }

        if allowClosestMatch {
            values.append("--allow-closest-match")
        }

        values.append(contentsOf: ["--match-flexibility", String(format: "%.2f", min(1, max(0, matchFlexibility)))])

        if !searchLyrics {
            values.append("--no-lyrics")
        }

        if mediaKind == .audio && normalizeVolume {
            values.append("--normalize-volume")
        }

        if searchLyrics, lyricsStyle != .plain {
            values.append(contentsOf: ["--lyrics-style", lyricsStyle.rawValue])
        }

        if let cookies = cookiesBrowser.flagValue {
            values.append(contentsOf: ["--cookies-browser", cookies])
        }

        if artworkMaxSize != .unlimited {
            values.append(contentsOf: ["--artwork-max-size", artworkMaxSize.flagValue])
        }

        if artworkJpeg {
            values.append("--artwork-jpeg")
        }

        if debugLogging {
            values.append("--debug-log")
        }

        return values + queries
    }
}
