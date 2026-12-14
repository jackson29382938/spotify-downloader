#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="SpotDLDownloader"
BUNDLE_NAME="Apple Music Manager"
BUNDLE_ID="local.spotify.downloader"
MIN_SYSTEM_VERSION="14.0"
BUNDLE_FFMPEG="${BUNDLE_FFMPEG:-1}"
SIGNING_IDENTITY="${MACOS_SIGNING_IDENTITY:-}"
NOTARY_PROFILE="${MACOS_NOTARYTOOL_PROFILE:-}"

if [[ -n "$SIGNING_IDENTITY" && "$BUNDLE_FFMPEG" != "0" ]]; then
  echo "Set BUNDLE_FFMPEG=0 for Developer ID distribution builds." >&2
  exit 2
fi
if [[ -n "$NOTARY_PROFILE" && ( -z "$SIGNING_IDENTITY" || ( "$MODE" != "--package" && "$MODE" != "package" ) ) ]]; then
  echo "A notarization profile requires MACOS_SIGNING_IDENTITY and --package." >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_VERSION="$(tr -d '\r\n' < "$ROOT_DIR/VERSION")"
if [[ ! "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "VERSION must contain a numeric major.minor.patch version" >&2
  exit 2
fi
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$BUNDLE_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_ICON="$ROOT_DIR/Resources/AppIcon.icns"
APP_DOWNLOADER="$APP_RESOURCES/downloader"
APP_RESOURCE_BIN="$APP_RESOURCES/bin"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
PACKAGE_ZIP="$DIST_DIR/Apple-Music-Manager-$APP_VERSION-macOS-$(uname -m).zip"
PORTABLE_BUILD_DIR="$ROOT_DIR/.build/portable-downloader"
PORTABLE_DOWNLOADER="$PORTABLE_BUILD_DIR/spotify_dl"
PORTABLE_STAMP="$PORTABLE_BUILD_DIR/.build-inputs"
PYTHON_BOOTSTRAP="${PYTHON_BOOTSTRAP:-python3}"
PYTHON_BIN="${BUILD_PYTHON:-$ROOT_DIR/.venv/bin/python}"

cd "$ROOT_DIR"

case "$MODE" in
  run|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify)
    # Only launching needs the old copy closed; packaging leaves it running.
    pkill -x "$APP_NAME" >/dev/null 2>&1 || true
    ;;
esac

ensure_python_env() {
  if [[ ! -x "$PYTHON_BIN" ]]; then
    if [[ -n "${BUILD_PYTHON:-}" ]]; then
      echo "BUILD_PYTHON is not executable: $PYTHON_BIN" >&2
      exit 2
    fi
    echo "Creating local Python environment..."
    rm -rf "$ROOT_DIR/.venv"
    "$PYTHON_BOOTSTRAP" -m venv "$ROOT_DIR/.venv"
  fi

  if ! "$PYTHON_BIN" - <<'PY' >/dev/null 2>&1
import PyInstaller  # noqa: F401
import mutagen  # noqa: F401
import requests  # noqa: F401
import yaml  # noqa: F401
import yt_dlp  # noqa: F401
import yt_dlp_ejs  # noqa: F401
from importlib.metadata import version
assert version("pyinstaller") == "6.22.3"
PY
  then
    echo "Installing downloader packaging dependencies..."
    "$PYTHON_BIN" -m pip install --upgrade pip
    "$PYTHON_BIN" -m pip install -r "$ROOT_DIR/requirements-build.txt"
  fi
}

# Fingerprint of everything that goes into the bundled helper: its source,
# the build settings, and the exact installed package versions.
portable_inputs_hash() {
  {
    cat "$ROOT_DIR/spotify_dl.py" "$ROOT_DIR/requirements.txt" "$ROOT_DIR/requirements-build.txt" \
      "$ROOT_DIR/script/build_and_run.sh"
    "$PYTHON_BIN" -m pip freeze --all 2>/dev/null
    printf '%s\n' "$SIGNING_IDENTITY"
  } | shasum -a 256 | cut -d' ' -f1
}

swift build
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

ensure_python_env

if [[ ! -f "$APP_ICON" || "$ROOT_DIR/script/generate_app_icon.py" -nt "$APP_ICON" || "$ROOT_DIR/Resources/logo.svg" -nt "$APP_ICON" || "$ROOT_DIR/Resources/AppIconSource.png" -nt "$APP_ICON" ]]; then
  echo "Generating app icon..."
  "$PYTHON_BIN" "$ROOT_DIR/script/generate_app_icon.py"
fi

INPUTS_HASH="$(portable_inputs_hash)"
pyinstaller_signing=()
if [[ -n "$SIGNING_IDENTITY" ]]; then
  pyinstaller_signing=(--codesign-identity "$SIGNING_IDENTITY")
fi
if [[ ! -x "$PORTABLE_DOWNLOADER" || "$(cat "$PORTABLE_STAMP" 2>/dev/null)" != "$INPUTS_HASH" ]]; then
  echo "Packaging standalone downloader..."
  rm -rf "$PORTABLE_BUILD_DIR"
  mkdir -p "$PORTABLE_BUILD_DIR"
  "$PYTHON_BIN" -m PyInstaller \
    --clean \
    --onefile \
    --name spotify_dl \
    --distpath "$PORTABLE_BUILD_DIR" \
    --workpath "$ROOT_DIR/.build/pyinstaller-work" \
    --specpath "$ROOT_DIR/.build/pyinstaller-spec" \
    --collect-all yt_dlp \
    --collect-all yt_dlp_ejs \
    ${pyinstaller_signing[@]+"${pyinstaller_signing[@]}"} \
    "$ROOT_DIR/spotify_dl.py"
  chmod +x "$PORTABLE_DOWNLOADER"
  echo "$INPUTS_HASH" >"$PORTABLE_STAMP"
else
  echo "Using cached standalone downloader."
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_DOWNLOADER" "$APP_RESOURCE_BIN"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"
cp "$PORTABLE_DOWNLOADER" "$APP_DOWNLOADER/spotify_dl"
chmod +x "$APP_DOWNLOADER/spotify_dl"

if [[ -f "$APP_ICON" ]]; then
  cp "$APP_ICON" "$APP_RESOURCES/AppIcon.icns"
fi

FFMPEG_SOURCE="${FFMPEG_PATH:-}"
if [[ -z "$FFMPEG_SOURCE" || ! -x "$FFMPEG_SOURCE" ]]; then
  for candidate in \
    "$ROOT_DIR/vendor/ffmpeg" \
    "$HOME/.spotdl/ffmpeg" \
    "$(command -v ffmpeg || true)"
  do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      FFMPEG_SOURCE="$candidate"
      break
    fi
  done
fi

if [[ "$BUNDLE_FFMPEG" == "0" ]]; then
  echo "FFmpeg is external for this build; install it on the destination Mac."
elif [[ -n "$FFMPEG_SOURCE" && -x "$FFMPEG_SOURCE" ]]; then
  cp "$FFMPEG_SOURCE" "$APP_RESOURCE_BIN/ffmpeg"
  chmod +x "$APP_RESOURCE_BIN/ffmpeg"
else
  echo "warning: ffmpeg was not found; the app can launch, but downloads may fail." >&2
fi

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>Apple Music Manager</string>
  <key>CFBundleDisplayName</key>
  <string>Apple Music Manager</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$APP_VERSION</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Apple Music Manager saves downloaded music to your selected folder.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>Apple Music Manager can save downloaded music to folders you choose.</string>
  <key>NSDesktopFolderUsageDescription</key>
  <string>Apple Music Manager can save downloaded music to folders you choose.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>Apple Music Manager can add completed audio files to a playlist in Apple Music.</string>
</dict>
</plist>
PLIST

if [[ -n "$SIGNING_IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" \
    --entitlements "$ROOT_DIR/Resources/AppleEvents.entitlements" "$APP_BUNDLE"
  codesign --verify --deep --strict "$APP_BUNDLE"
elif command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null
  codesign --verify --deep --strict "$APP_BUNDLE"
fi

verify_zip() (
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  ditto -x -k "$PACKAGE_ZIP" "$work"
  bundle="$work/$BUNDLE_NAME.app"
  plutil -lint "$bundle/Contents/Info.plist"
  codesign --verify --deep --strict "$bundle"
  "$PYTHON_BIN" -c 'import subprocess, sys; subprocess.run([sys.argv[1], "--smoke-test"], check=True, timeout=60)' \
    "$bundle/Contents/MacOS/$APP_NAME"
)

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  --package|package)
    rm -f "$PACKAGE_ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$PACKAGE_ZIP"
    verify_zip
    if [[ -n "$NOTARY_PROFILE" ]]; then
      xcrun notarytool submit "$PACKAGE_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$APP_BUNDLE"
      xcrun stapler validate "$APP_BUNDLE"
      rm -f "$PACKAGE_ZIP"
      ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$PACKAGE_ZIP"
      verify_zip
    fi
    echo "$PACKAGE_ZIP"
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--package]" >&2
    exit 2
    ;;
esac
