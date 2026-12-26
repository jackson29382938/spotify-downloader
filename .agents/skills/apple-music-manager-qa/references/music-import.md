# Music imports and library writes

- Run `swift test` for parsed results, permission denial, and cleanup invariants. Review `AppleMusicService.swift` and the staging logic in `DownloadViewModel.swift` when either side of the contract changes.
- Use a scratch Music library, disposable playlist and synthetic MP3/M4A/WAV inputs for real Apple Events. Cover allow and deny, an existing exact-name playlist, duplicate names and tracks, total and partial failure, and both states of Music’s copy-to-media-folder setting.
- Before removing inputs, confirm that the reported copies can be located outside staging and that unrelated files remain untouched. Confirm the app points to retained files after partial or unverified import, including an interrupted run. Repeat the same test with Keep a copy enabled.
- Record the Music version and whether this used the normal signed bundle. An XCTest or offline package check can exercise the import contract. Real TCC and copy behavior require a graphical macOS session and the scratch library.
