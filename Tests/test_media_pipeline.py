"""Real download/conversion/tagging with generated media, without external services."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import math
from pathlib import Path
import struct
import subprocess
import threading
from unittest.mock import patch
import wave

import pytest
from PIL import Image
from mutagen import File as AudioFile
from mutagen.mp3 import MP3
import spotify_dl as dl


@pytest.mark.parametrize("gain, extension, codec", [
    ("0.15", "wav", "pcm_s16le"), ("4", "flac", "flac"), ("0.4", "mp3", "libmp3lame"),
    ("2", "m4a", "aac"), ("2", "opus", "libopus"), ("0.4", "ogg", "libvorbis"),
])
def test_volume_standardization_matches_quiet_and_loud_tracks(tmp_path, gain, extension, codec):
    ffmpeg = dl.find_ffmpeg_location() or "ffmpeg"
    options = dl.RunOptions(normalize_volume=True, ffmpeg_location=ffmpeg)
    track = tmp_path / f"{gain}.{extension}"
    subprocess.run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "sine=d=4",
                    "-af", f"volume={gain}", "-c:a", codec, str(track)], check=True)
    assert dl.normalize_track_volume(track, options) is None
    report = subprocess.run(
        [ffmpeg, "-xerror", "-hide_banner", "-i", str(track),
         "-af", "loudnorm=dual_mono=true:print_format=json", "-f", "null", "-"],
        check=True, capture_output=True, text=True,
    ).stderr
    measurements = json.loads(report[report.rindex("{"):report.rindex("}") + 1])
    assert abs(float(measurements["input_i"]) + 16) < 0.5
    assert float(measurements["input_tp"]) <= -1.5
    assert 3.9 <= AudioFile(track).info.length <= 4.2


@pytest.mark.parametrize("source", ["anullsrc=d=1", "sine=d=0.06"])
def test_no_measurable_loudness_preserves_original(tmp_path, source):
    ffmpeg = dl.find_ffmpeg_location() or "ffmpeg"
    track = tmp_path / "fixture.wav"
    subprocess.run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", source, str(track)], check=True)
    original = track.read_bytes()
    warning = dl.normalize_track_volume(track, dl.RunOptions(ffmpeg_location=ffmpeg))
    assert "no measurable loudness" in warning
    assert track.read_bytes() == original


@pytest.mark.parametrize("extension, codec", [
    ("mp3", "libmp3lame"), ("m4a", "aac"), ("flac", "flac"),
    ("opus", "libopus"), ("ogg", "libvorbis"), ("wav", "pcm_s16le"),
])
def test_generated_tags_round_trip(tmp_path, extension, codec):
    ffmpeg = dl.find_ffmpeg_location() or "ffmpeg"
    track = tmp_path / f"track.{extension}"
    cover = tmp_path / "art.png"
    Image.new("RGB", (12, 12), "blue").save(cover)
    artwork = cover.read_bytes()
    subprocess.run([ffmpeg, "-v", "error", "-f", "lavfi", "-i", "sine=d=1",
                    "-c:a", codec, str(track)], check=True)
    original = track.read_bytes()
    with patch.object(dl, "cover_bytes", return_value=(artwork, "image/png")):
        assert dl.tag(track, dl.Track("Fixture", "Artist"), 2, dl.Lyrics(plain="Lyric")) is None
    assert AudioFile(track).info.length > 0.9
    if extension == "wav":
        assert track.read_bytes() == original
        return
    assert dl.read_audio_tags(track)["title"] == "Fixture"
    assert dl.read_embedded_lyrics(track) == "Lyric"
    if extension in {"mp3", "m4a", "flac"}:
        assert dl._has_embedded_cover(track)


def test_generated_media_download_conversion_tags_and_resume(tmp_path):
    source = tmp_path / "source"
    source.mkdir()
    with wave.open(str(source / "tone.wav"), "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(22050)
        audio.writeframes(b"".join(struct.pack("<h", int(10000 * math.sin(2 * math.pi * 440 * n / 22050)))
                                   for n in range(22050)))

    class Handler(SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=str(source)))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    output = tmp_path / "output"
    output.mkdir()
    url = f"http://127.0.0.1:{server.server_port}/tone.wav"
    candidate = {"id": "generated", "title": "Generated tone", "duration": 1, "webpage_url": url}
    track = dl.Track(name="Generated tone", artists="Test fixture", album="Owned synthetic audio", duration_ms=1000)
    timed = "[00:00.10] First line\n[00:00.60] Second line"
    options = dl.RunOptions(lyrics_style="synced", retries=0, json_events=True, normalize_volume=True,
                            ffmpeg_location=dl.find_ffmpeg_location())
    try:
        with patch.object(dl, "find_youtube_candidate", return_value=(candidate, "controlled fixture")), \
             patch.object(dl, "fetch_lyrics_payload", return_value=dl.Lyrics(synced=timed)), \
             patch.object(dl, "YOUTUBE_GATE", dl.YouTubeGate(min_spacing=0)), \
             patch.object(dl, "emit_json_event") as events:
            dl.STOP_EVENT.clear()
            result = dl.download_track(track, output, None, 1, options, None, {})
            assert result.ok, result.detail
            assert result.warning is None
            path = Path(result.path)
            media = MP3(path)
            assert 0.9 <= media.info.length <= 1.5
            assert media.tags["TIT2"].text == ["Generated tone"]
            assert media.tags["TPE1"].text == ["Test fixture"]
            assert media.tags["TALB"].text == ["Owned synthetic audio"]
            assert media.tags.getall("USLT")[0].text == "First line\nSecond line"
            assert media.tags.getall("SYLT")[0].text == [("First line", 100), ("\nSecond line", 600)]
            assert path.with_suffix(".lrc").read_text(encoding="utf-8") == timed
            selected = [call for call in events.call_args_list if call.args[1] == "match_selected"]
            assert selected[0].kwargs["candidate_url"] == url
            assert selected[0].kwargs["reason"] == "controlled fixture"
            original = path.read_bytes()
            resumed = dl.download_track(track, output, None, 1, options, None, {})
            assert resumed.ok and resumed.skipped
            assert path.read_bytes() == original
            assert (output / dl.MANIFEST_FILENAME).exists()
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)
