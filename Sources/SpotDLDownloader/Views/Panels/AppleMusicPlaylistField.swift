import SwiftUI

/// Apple Music toggle and playlist name, with a small note under the name
/// when a playlist with exactly that name already exists.
struct AppleMusicPlaylistField: View {
    var nameFieldWidth: CGFloat = 180

    @AppStorage("addToAppleMusic") private var addToAppleMusic = false
    @AppStorage("keepLocalCopy") private var keepLocalCopy = true
    @AppStorage("appleMusicPlaylistName") private var playlistName = Defaults.appleMusicPlaylistName
    @AppStorage("audioFormat") private var audioFormat = AudioFormat.mp3.rawValue
    @ObservedObject private var checker = AppleMusicPlaylistChecker.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmedName: String {
        playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Add to Apple Music", isOn: $addToAppleMusic)
                .toggleStyle(.checkbox)

            if addToAppleMusic {
                FlowLayout(horizontalSpacing: 14, verticalSpacing: 8) {
                    HStack {
                        Text("Playlist").accessibilityHidden(true)
                        TextField("Playlist", text: $playlistName, prompt: Text(Defaults.appleMusicPlaylistName))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Playlist")
                            .frame(width: nameFieldWidth)
                    }
                    Toggle("Keep a copy in the download folder", isOn: $keepLocalCopy)
                        .toggleStyle(.checkbox)
                }
                if !keepLocalCopy {
                    Text("Temporary files are removed once Music’s copies are verified. In Music › Settings › Files, enable “Copy files to Media folder when adding to library”.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if checker.exists(trimmedName) {
                    Label(
                        "Songs will be added to the existing “\(trimmedName)” playlist.",
                        systemImage: "music.note.list"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                }
                if !(AudioFormat(rawValue: audioFormat) ?? .mp3).canImportIntoAppleMusic {
                    Label("Apple Music import needs MP3, M4A, or WAV.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: checker.exists(trimmedName))
        .task(id: addToAppleMusic ? trimmedName : "") {
            guard addToAppleMusic else { return }
            // Wait for typing to pause before asking Music for its playlists.
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            checker.refresh()
        }
    }
}
