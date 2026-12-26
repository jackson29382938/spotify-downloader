---
name: apple-music-manager-qa
description: Verify Apple Music Manager changes to downloads, match selection, tagging, loudness, Music imports, the SwiftUI or PySide6 desktop clients, or native release packages. Use for queue recovery, accessibility, helper diagnostics, and release acceptance work in this repository.
---

# Apple Music Manager QA

1. Identify the affected entry point and run its existing fixture tests. Use `QT_QPA_PLATFORM=offscreen .venv/bin/python -m pytest -q Tests` for the helper and Qt. Run `swift test` on macOS. Use the repository's Run action for interactive SwiftUI work.
2. Read the applicable reference below and record which pass conditions were exercised. Use generated audio, temporary app state, and permissioned test inputs.
3. Report host OS and architecture, source versus extracted-package results, and any acceptance checks still outstanding.

- [Audio, metadata, and matching](references/media.md)
- [Music imports and library writes](references/music-import.md)
- [Desktop accessibility, packaging, and release](references/desktop-release.md)

Use [the skill audit](../../../SKILL_AUDIT.md) for pinned upstream sources and tool prerequisites. The references record when a specialist review adds coverage. Keep external tool evaluation scoped to the task and run any approved executable against fixtures first.
