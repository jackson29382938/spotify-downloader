# Apple Music Manager

Native macOS app plus a Python downloader that avoids `spotdl`. It reads public
Spotify embed metadata for tracks/playlists, searches YouTube with `yt-dlp`,
downloads audio, and writes local metadata when `mutagen` is available. It can
also download direct YouTube video URLs as MP4 files.

Linux and Windows desktop apps are also available. Portable downloads are
published on the [GitHub releases page](https://github.com/jackson29382938/spotify-downloader/releases).

Use this only with music you own, have permission to download, or are otherwise
allowed to store locally. See [DISCLAIMER.md](DISCLAIMER.md) for the full local
usage notice.

## Features

- Spotify tracks, playlists, albums, locale URLs, and `spotify:` URIs.
- Full-playlist fallback when Spotify's embed page exposes only the first page.
- Strict YouTube matching by title, artist, and duration, with an optional
  closest-duration fallback for hard-to-match international tracks.
- Per-track artwork and real album metadata when Spotify exposes it.
- Resume manifests inside playlist/album folders plus existing-file handling.
- Track-number filename prefixes that can be turned off.
- MP3 tags saved as ID3v2.3 for wider player compatibility, plus metadata for
  M4A, FLAC, Opus, and Ogg. WAV downloads are left untagged.
- Rotating diagnostic logs in `~/Library/Logs/Spotify Downloader`.
- More resilient Spotify page parsing for embed-layout changes.
- Resume-aware large-playlist metadata fetching, so completed tracks do not
  force another round of per-track Spotify lookups on the next run.
- Preview-before-download, a native queue/detail view, retry failed items,
  diagnostics copy, helper health checks, and download history.
- Optional automatic import of completed MP3, M4A, and WAV downloads into an
  Apple Music playlist. If a playlist with exactly that name exists, songs are
  added to it. Uncheck **Keep a copy in the download folder** for Apple Music-only
  delivery. The app removes its staged files once it verifies that Music copied
  every track. Enable **Copy files to Media folder when adding to library** in
  Music → Settings → Files to use this mode.
- Optional **Standardize volume** targets −16 LUFS of integrated loudness for
  new audio downloads. The CLI equivalent is `--normalize-volume`.
- In-progress **Pause & Keep Completed**, **Stop & Keep Completed**, and
  **Stop & Delete Completed** controls. Pause allows playlist downloads to resume
  without re-downloading completed tracks; Stop ends the run.
- Configurable failed-track retries (two additional attempts by default), with
  a different search route, YouTube client, and audio-stream preference each time.

## Linux and Windows desktop app

A cross-platform Qt interface is available alongside the native macOS app.
It reuses the Python downloader for preview, audio/video downloads, progress,
pause/resume, retries, diagnostics, history, and local library tools.
See [DESKTOP.md](DESKTOP.md) for installation, testing, and portable builds.

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-desktop.txt
.venv/bin/python desktop_app.py
```

## Native Mac App

The sidebar switches between pages:

- **Download**: paste links, pick media/format/quality, and watch per-song progress.
- **Preview Queue**: inspect detected tracks, artwork, and output folders before downloading.
- **History**: past download sessions.
- **Library Tools**: clean up selected Apple Music playlists, albums, individual
  local songs, or folders. **Embed .lrc Lyrics** moves old `.lrc` sidecar files
  into the songs themselves.
- **Diagnostics**: helper health checks and the activity log.

Everything else is in **Settings** (⌘,), grouped into General, Audio, Lyrics,
YouTube, and Advanced tabs.

Paste Spotify or YouTube URLs on separate lines, choose **Audio** or
**YouTube Video**, then press **Preview** to inspect detected tracks, artwork,
output folders, and possible errors. Press **Download** when the queue looks
right.

- **Audio** downloads Spotify tracks/playlists/albums or direct YouTube URLs as audio.
- **YouTube Video** downloads direct YouTube URLs as MP4 video files.

Defaults:

- Test track: `https://open.spotify.com/track/1gQzzNczLJ05y9KVx40hVU?si=45ba5354a24e4bca`
- Download folder: your macOS `Downloads` folder
- Parallel downloads: 4 worker threads
- Format: MP3 at `192k`
- Matching: strict by default
- Filenames: track-number prefixes on by default

Run it from Codex with the **Run** action, or from Terminal:

```bash
./script/build_and_run.sh
```

To get the latest version from GitHub, update yt-dlp, rebuild, and launch in one
step (local uncommitted edits are stashed first so the pull can't fail):

```bash
./script/update.sh
```

The run script creates or repairs `.venv` when needed, installs the downloader
requirements plus PyInstaller, and then bundles the Python helper into the app.
It also ad-hoc signs the generated app and verifies the bundle when `codesign`
is available.

The portable app bundle is created at:

```text
dist/Apple Music Manager.app
```

To build a zip that preserves the app bundle:

```bash
./script/build_and_run.sh --package
```

That creates:

```text
dist/Apple-Music-Manager-<version>-macOS-<architecture>.zip
```

## Setup

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python spotify_dl.py doctor
```

The Mac app automatically uses `.venv/bin/python` when that environment exists.

If `doctor` reports that FFmpeg is missing:

```bash
brew install ffmpeg
```

Install a JavaScript runtime so yt-dlp can unlock every YouTube stream. Without
one, downloads often fail with `HTTP Error 403: Forbidden`:

```bash
brew install deno
```

If YouTube says "Sign in to confirm you're not a bot", choose your browser under
**Settings > YouTube > Browser cookies** (or pass `--cookies-browser safari`) and
keep concurrent downloads low.

## Lyrics

The standard lyrics tag (MP3 `USLT`, M4A `©lyr`, FLAC/Ogg `LYRICS`) contains
readable text. MP3 files also store word or line timing in a `SYLT` frame when
LRCLib provides timing.

Select **Save .lrc for playback** in the Mac app or use `--lyrics-style synced`
to save timing alongside the song for players that read `.lrc` files. The CLI
also accepts `--lrc`. Keep the audio and lyrics files together.

Copy clean lyrics from existing `.lrc` files into their songs. The command keeps
the sidecar when it is needed to preserve timing, or when passed `--keep-lrc`.

```bash
python3 spotify_dl.py embed-lrc "$HOME/Downloads" "$HOME/Music"
```

Apple Music only scrolls time-synced lyrics for songs from its own catalog;
for your own files it shows the lyrics tag as plain text. If songs show
`[00:42.92]` timestamps there, turn them back into clean text (MP3 files keep the
timing in their `SYLT` frame, and other formats keep it in an `.lrc` file):

```bash
python3 spotify_dl.py clean-lyrics "$HOME/Downloads" "$HOME/Music"
```

## Command Line

Preview the default test track without downloading:

```bash
python3 spotify_dl.py preview --json \
  "https://open.spotify.com/track/1gQzzNczLJ05y9KVx40hVU?si=45ba5354a24e4bca"
```

Check local helper diagnostics:

```bash
python3 spotify_dl.py health --json
```

Preview metadata cleanup for an existing music folder or audio file:

```bash
python3 spotify_dl.py library "$HOME/Music" --json
```

The app's Library Cleanup page can also select items from Apple Music. It
processes local audio files in those selections; cloud-only tracks have no
editable file and are excluded.

Apply matched title, artist, album, genre, artwork, and lyrics updates:

```bash
python3 spotify_dl.py library "$HOME/Music" --apply
```

Download a track:

```bash
python3 spotify_dl.py download \
  "https://open.spotify.com/track/1gQzzNczLJ05y9KVx40hVU?si=45ba5354a24e4bca"
```

Download a playlist with more parallel workers:

```bash
python3 spotify_dl.py download --threads 8 \
  "https://open.spotify.com/playlist/5muwkD7R2mvt4ejSrymQsb?si=c95c68b2234d4f80"
```

Useful options:

```bash
# Download a YouTube video as MP4
python3 spotify_dl.py download --media video \
  "https://www.youtube.com/watch?v=dQw4w9WgXcQ"

# Download a YouTube URL as audio
python3 spotify_dl.py download --media audio \
  "https://www.youtube.com/watch?v=dQw4w9WgXcQ"

# Change output folder
python3 spotify_dl.py download -o "$HOME/Downloads/Music" <spotify-url>

# M4A output
python3 spotify_dl.py download --format m4a --bitrate 192k <spotify-url>

# Replace existing files instead of skipping them
python3 spotify_dl.py download --overwrite force <spotify-url>

# Refresh metadata for existing files
python3 spotify_dl.py download --overwrite metadata <spotify-url>

# Turn off playlist/album track-number filename prefixes
python3 spotify_dl.py download --no-track-number-prefix <spotify-url>

# Use the closest duration match when strict title/artist matching fails
python3 spotify_dl.py download --allow-closest-match <spotify-url>

# Loosen matching for obscure tracks (0 = strict, 1 = closest match; default 0.25)
python3 spotify_dl.py download --match-flexibility 0.6 <spotify-url>

# Write verbose diagnostics to the rotating log
python3 spotify_dl.py download --debug-log <spotify-url>

# Make up to four additional attempts for failed tracks
python3 spotify_dl.py download --retries 4 <spotify-url>

# Emit newline-delimited JSON progress events while still preserving CLI behavior
python3 spotify_dl.py download --json-events <spotify-url>
```

Download history is appended to:

```text
~/Library/Application Support/Spotify Downloader/download-history.jsonl
```

Desktop 1.2.0 adds restart-safe queues and selected-match details to the Linux/Windows app, plus OS-specific dependency guidance. See [DESKTOP.md](DESKTOP.md).

For contributor checks, see the [project QA skill](.agents/skills/apple-music-manager-qa/SKILL.md) and [skill audit](SKILL_AUDIT.md). **Copy Diagnostics** shares check results and counts. The Diagnostics view keeps detailed activity available locally.
