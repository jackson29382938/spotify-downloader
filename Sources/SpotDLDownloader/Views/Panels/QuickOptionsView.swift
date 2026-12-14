import SwiftUI

/// The handful of choices people change per download. Everything else lives
/// in the Settings window so the Download page stays short.
struct QuickOptionsView: View {
    @AppStorage("mediaKind") private var mediaKind = MediaKind.audio.rawValue
    @AppStorage("audioFormat") private var audioFormat = AudioFormat.mp3.rawValue
    @AppStorage("bitrate") private var bitrate = Bitrate.kbps192.rawValue
    @AppStorage("overwrite") private var overwrite = ExistingFileBehavior.skip.rawValue
    @AppStorage("searchLyrics") private var searchLyrics = true
    @AppStorage("normalizeVolume") private var normalizeVolume = false
    @AppStorage("cookiesBrowser") private var cookiesBrowser = CookiesBrowser.none.rawValue

    private var selectedMediaKind: MediaKind {
        MediaKind(rawValue: mediaKind) ?? .audio
    }

    private var overwriteOptions: [ExistingFileBehavior] {
        selectedMediaKind == .video ? [.skip, .force] : ExistingFileBehavior.allCases
    }

    private var overwriteSelection: Binding<String> {
        Binding(
            get: {
                let behavior = ExistingFileBehavior(rawValue: overwrite) ?? .skip
                return (selectedMediaKind == .video && behavior == .metadata ? .skip : behavior).rawValue
            },
            set: { overwrite = $0 }
        )
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader("Download options", systemImage: "slider.horizontal.3") {
                    SettingsLink {
                        Label("All Settings", systemImage: "gearshape")
                    }
                    .controlSize(.small)
                }

                FlowLayout(horizontalSpacing: 20, verticalSpacing: 14) {
                    Picker("Media", selection: $mediaKind) {
                        ForEach(MediaKind.allCases) { kind in
                            Label(kind.label, systemImage: kind.systemImage).tag(kind.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()

                    if selectedMediaKind == .audio {
                        Picker("Format", selection: $audioFormat) {
                            ForEach(AudioFormat.allCases) { format in
                                Text(format.rawValue.uppercased()).tag(format.rawValue)
                            }
                        }
                        .fixedSize()

                        Picker("Quality", selection: $bitrate) {
                            ForEach(Bitrate.allCases) { option in
                                Text(option.label).tag(option.rawValue)
                            }
                        }
                        .fixedSize()
                    }

                    Picker("Existing", selection: overwriteSelection) {
                        ForEach(overwriteOptions) { option in
                            Text(option.label).tag(option.rawValue)
                        }
                    }
                    .fixedSize()
                    .help("Skip keeps files, Metadata refreshes tags and lyrics, Replace downloads again.")
                }

                if selectedMediaKind == .audio {
                    Divider()
                    FlowLayout(horizontalSpacing: 24, verticalSpacing: 14) {
                        Toggle("Lyrics", isOn: $searchLyrics)
                            .toggleStyle(.checkbox)
                            .fixedSize()
                            .help("Embed clean lyrics and MP3 timing. Settings > Lyrics controls whether to also save an .lrc file.")

                        Toggle("Standardize volume", isOn: $normalizeVolume)
                            .toggleStyle(.checkbox)
                            .fixedSize()
                            .help("Adjust new audio to a shared perceived loudness. Existing files you skip are left as they are.")

                        MatchFlexibilityControl()
                    }
                }

                statusNotes
            }
        }
    }

    @ViewBuilder
    private var statusNotes: some View {
        let cookies = CookiesBrowser(rawValue: cookiesBrowser) ?? .none
        if cookies != .none {
            Label("Using \(cookies.label) cookies for YouTube", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
