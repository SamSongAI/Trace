# Changelog

This file tracks shipped changes for public Trace releases.

本文件记录 Trace 对外发布版本的主要更新，不逐条罗列所有 commit，只保留用户真正会感知到的变化。

## [1.1.0] - 2026-11-29

### Added

- Built-in zero-dependency local timeline viewer (`Trace Mempool`, `⌘O` / menu bar) powered by Apple's `Network.framework`, strictly read-only on `127.0.0.1` with 3D day blocks, keyword search, and Obsidian deep links.
- Redesigned 3-tab Settings window (`存储`, `分区`, `外观与快捷键`) featuring live Markdown format preview, section bar preview, and theme cards across `Light`, `Dark`, `Paper`, and `Dune`.

### Changed

- Updated Daily Note formatting to standalone full date-time pills (`` `yyyy-MM-dd HH:mm` ``) with a blank line before body text and `---` dividers, inserted **newest-first** at the top of each section.
- Switched to regular macOS activation policy so Trace shows its running indicator in the Dock alongside the menu bar item.
- Streamlined the capture workflow to focus solely on fast daily note capture, removing redundant legacy storage modes and dead assets.

## [1.0.3] - 2026-04-14

Release: [Trace v1.0.3](https://github.com/SamSongAI/Trace/releases/tag/v1.0.3)

### Added

- Thread mode is included in the current macOS package. You can now append notes by topic into a chosen thread file for continuous tracking.

### Fixed

- Fixed the issue where the capture panel could fail to appear in the current full-screen or non-desktop Space after invoking the hotkey.
- Brightened the dark theme placeholder text to improve readability and restore test coverage.
- Updated the packaging flow so `build-dmg` always rebuilds the latest app bundle before creating a new DMG.

## [1.0.2] - 2026-04-07

Release: [Trace v1.0.2](https://github.com/SamSongAI/Trace/releases/tag/v1.0.2)

### Changed

- Tuned the macOS DMG window layout.
- Enlarged the DMG window.
- Reduced icon size and adjusted the positions of `Trace.app` and `Applications` for a cleaner install flow.

## [1.0.1] - 2026-04-07

Release: [Trace v1.0.1](https://github.com/SamSongAI/Trace/releases/tag/v1.0.1)

### Added

- Added drag-to-Applications installation flow in the DMG.

### Changed

- The DMG now includes an `Applications` shortcut.
- Opening the DMG shows the direct install path for dragging `Trace.app` into `Applications`.

## [1.0.0] - 2026-04-03

Release: [Trace v1.0.0](https://github.com/SamSongAI/Trace/releases/tag/v1.0.0)

### Added

- First public macOS release of Trace.
- Distributed as a local-first `Trace.dmg` package for macOS 13+.
- Global hotkey capture panel and direct local Markdown writing workflow.
