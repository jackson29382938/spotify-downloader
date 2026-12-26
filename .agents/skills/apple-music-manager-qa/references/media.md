# Audio, metadata, and matching

- Run `.venv/bin/python -m pytest -q Tests/test_media_pipeline.py Tests/test_spotify_dl.py`. The media tests generate tones and serve fixture data on loopback. For provider failures, use captured public response shapes with test IDs or mocks.
- Probe the resulting file with FFmpeg or FFprobe. Verify that it decodes, its codec and duration match expectations, and post-encode loudness and true peak match the fixture's limits. The app targets −16 LUFS with a −1.5 dBTP ceiling. Strong peaks can limit attainable loudness. Check mono, silence, short inputs, and failure before file replacement.
- Reopen tags with Mutagen after writing. Check plain and timed lyrics where supported, artwork, and metadata for MP3, M4A, FLAC, Opus, and Ogg. Check that WAV remains playable. On resume expect previously completed files to retain their bytes.
- Replay ambiguity cases with duplicate titles, alternate versions, different scripts and duration ties. Compare match reasons, first preview latency and time to resume a large queue using the same fixture and warm/cold conditions. On macOS, use Instruments when the slowdown is in SwiftUI rather than the helper.
- Consult [FFmpeg loudness](https://ffmpeg.org/ffmpeg-filters.html#loudnorm), [Mutagen](https://mutagen.readthedocs.io/en/latest/), and [yt-dlp](https://github.com/yt-dlp/yt-dlp) for version-specific behavior.
