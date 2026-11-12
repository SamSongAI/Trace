<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="128" height="128" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>System-level quick capture for macOS. Writes directly to Markdown files.</strong><br/>
  Press a hotkey from any app. Floating panel appears. Type. Done.
</p>

<p align="center">
  <a href="#1-why-trace">Why</a> · <a href="#2-features">Features</a> · <a href="#3-use-with-obsidian">Obsidian Setup</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="https://github.com/SamSongAI/Trace/releases/latest">Download</a> · <a href="README.md">中文</a>
</p>

---

## 1. Why Trace

When a thought hits mid-task, you have two bad options: lose it, or break your flow to write it down.

Every `⌘Tab` to your note app fragments your attention. The context switch costs way more than the few seconds it takes. Getting back into the zone is the real price.

**Trace solves this at the OS level.** One hotkey summons a floating panel. Type your thought, press `⌘Enter`, it's written to a local Markdown file. You never left your work.

After capture, browse by document and search in the main window. Both surfaces use the same local Markdown files.

**Design principles:**

- **Capture before organize** — Save the thought first, then find it through tags and search
- **Zero friction** — Global hotkey, no load time, no extra steps
- **Local first** — No accounts, no cloud, no telemetry. Your files stay on your disk
- **Find it again** — Capture, browsing, and search work with the same local records

## 2. Features

```
Any App  ──hotkey──▶  Trace Panel  ──⌘Enter──▶  Local .md file
                     (floating)                 (direct file write)
```

- **Global hotkey** — Summon the capture panel from any app, fully customizable
- **Main window (macOS)** — Collapsible project folders, timestamped record cards, inline record editing, and Markdown documents. Selecting a record reveals its project without changing the current feed
- **Tags and search (macOS)** — Keep inline tags in your notes and search records and documents across the library. Press `⌘K` to search
- **Document capture** — Selecting a Markdown file opens its record feed; new entries append to that exact file. Clicking a project opens its default `记录.md`. All records and Inbox still capture to the daily file. Capture drafts remain separate per document
- **Documents and Inbox** — The workspace writes to the selected document. Quick capture always writes to the current library’s Inbox.
- **Pi sidebar (macOS)** — Add selected text as explicit context, inspect sources, remove excerpts, continue a conversation, and stop generation. Requires an installed and configured local `pi`; file tools are read-only. Requests use Pi's configured model service
- **Shared local files** — The feed reads Markdown files only within the selected library, recognizes existing categories and entry styles, and refreshes after external edits
- **Pin mode** — Panel stays open after save for rapid-fire capture
- **Native capture + React workspace** — SwiftUI/AppKit handles menu-bar capture and system integration; the main window uses the system WKWebView with bundled React, Base UI and CodeMirror assets. No Electron or local server is required
- **File-tree management** — Right-click folders to create documents or subfolders and rename entries; right-click files or press `F2` on a focused entry to rename. The project header `+` creates at the current location. Documents get a `.md` extension automatically; renames preserve drafts and update save paths without overwriting existing targets
- **Local reading and search** — Capture, browsing, and search work offline. The AI assistant is optional

Double-click a record body to edit it. File selection opens a readable document/record view; use the explicit source-editing action for the complete Markdown editor. Ordinary prose stays intact instead of becoming artificially dated records. Capture drafts and source-editing drafts are kept separately, and external file changes block stale writes. Panel toggles live in the native window toolbar.

## 3. Local library and quick capture

Use the library menu at the top left to open another library or reveal it in Finder. An Obsidian folder works directly, without plugins.

The workspace writes to the selected document. Native quick capture always writes to the Inbox, independent of the current document or legacy Note/Thread mode. The existing capture chrome, pinning, fonts, theme and image preview remain. Escape retains the draft; Command-Return saves it. New captures use `Daily/yyyy-MM-dd.md` with images under `assets/`. Legacy modes, Thread destinations, categories, date formats and path settings no longer control reading or saving. Existing Markdown files inside the selected library remain readable without automatic migration or rewriting.

The standalone settings center is retired. Change the global capture shortcut through the macOS Trace menu. Pi connection options live in the Pi panel and reuse the local Pi configuration.

## 4. Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | Open capture panel within Trace |
| `⌘Enter` | Save |
| `⌘K` / `⌘F` | Search in the main window |
| `⌘0` | Open the main window |
| `⌘P` | Toggle Pin mode |
| `Esc` | Dismiss |

## 5. Download

All platform installers live on [GitHub Releases](https://github.com/SamSongAI/Trace/releases/latest).

### macOS

Grab `Trace.dmg`.

1. Open the DMG. You'll see `Trace.app` and an `Applications` shortcut. Drag `Trace.app` onto `Applications`
2. On first launch, macOS may show "unverified developer" warning. To fix:
   - **Option A**: Right-click Trace.app → "Open" → click "Open" in the dialog
   - **Option B**: Run `xattr -cr /Applications/Trace.app` in Terminal, then launch normally
3. Click ⚙ in the top-right corner to configure your vault path

Requires macOS 13+.

### Windows

Pick the installer for your CPU architecture:

- **Intel / AMD desktop** (most users): `Trace-0.2.3-x64.exe`
- **ARM laptop** (e.g. Surface Pro X): `Trace-0.2.3-arm64.exe`

1. Double-click the installer. Windows SmartScreen will show a blue "Windows protected your PC" warning — the current build is unsigned. Click "More info" → "Run anyway" to proceed (signed builds via SignPath Foundation are planned)
2. Accept the license in the bootstrapper, click Install. The installer writes to `C:\Program Files\Trace\` and prompts once for UAC
3. Start Menu and Desktop shortcuts are created automatically. On first run, open Settings to configure your vault path

Requires Windows 10 or newer.

### Migrate legacy HTML diary notes

Trace saves diary and thread notes as `.md` files. To migrate diary HTML generated by an older Trace build, quit Trace and preview with Python 3:

```bash
python3 scripts/migrate_html_notes.py "/path/to/notes/Daily"
```

Add `--apply --backup-dir "/path/to/notes/Archive/Trace-migration"` to convert. The backup directory must be new and outside the diary directory. Originals are archived; existing Markdown files are never overwritten. Text, timestamps, sections, and image references are preserved. Add `--clean-inline` to remove generated HTML timestamp and hidden style markers from legacy Trace/FlashNote Markdown notes. Unrelated HTML documents are left alone.

Run migration tests with `python3 -m unittest discover -s scripts/tests -v`.

### Build from source (macOS)

Requires full Xcode 16 or newer with its Swift 6 toolchain and SwiftUI macro plugins, plus Node.js 22 and npm. Run `./scripts/trace.sh check` for the workspace build/tests and Swift build/tests, `./scripts/trace.sh build-app` for `dist/Trace.app`, or `./scripts/trace.sh install` to build and install. The first workspace build needs network access for npm dependencies.

The React/TypeScript workspace lives in `WorkspaceWeb/`. Run `./scripts/trace.sh build-web` before a direct `swift build`; production assets are copied into the Swift resource bundle. The packaged application runs offline without Node, a CDN or a development server. Swift continues to own Markdown writes, persisted drafts and Pi sessions. Workspace third-party notices are included in the packaged assets.


## 6. Origin

Trace started as [ObsidianFlashNote](https://github.com/SamSongAI/ObsidianFlashNote) — a Hammerspoon Lua script that proved the concept. After validating that "capture without leaving your current app" was worth solving, it was rewritten from scratch as a native macOS app in SwiftUI.

The name changed because the mission became clearer. This isn't about "flash notes." It's about leaving a **trace** of every thought that matters — before it evaporates.

## 7. Contact

Built by **Sam Song**.

- X / Twitter: [@SamSongAI](https://twitter.com/SamSongAI)

## License

[MIT](LICENSE) — use it, fork it, make it yours.
