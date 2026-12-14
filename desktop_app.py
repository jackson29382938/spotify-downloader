"""Run the cross-platform desktop application, or its headless smoke check."""
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory


def main():
    from PySide6.QtCore import QSettings, QTimer
    from PySide6.QtWidgets import QApplication
    from desktop.window import MainWindow

    app = QApplication(sys.argv)
    app.setOrganizationName("SpotifyDownloader")
    app.setApplicationName("Desktop")
    if "--smoke-test" in sys.argv:
        with TemporaryDirectory(prefix="music-manager-smoke-") as directory:
            os.environ["SPOTIFY_DOWNLOADER_STATE_DIR"] = directory
            settings = QSettings(str(Path(directory) / "settings.ini"), QSettings.Format.IniFormat)
            window = MainWindow(settings=settings)
            window.output.setText(directory)
            window.show()
            window.runner.completed.connect(lambda code, reason: app.exit(
                1 if code or reason or window.protocol_failed or not window.received_payload else 0))
            QTimer.singleShot(0, lambda: window._health(False))
            QTimer.singleShot(40000, lambda: window.runner.cancel("Smoke check timed out."))
            result = app.exec()
            window.close()
            return result
    window = MainWindow()
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
