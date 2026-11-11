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
- **Daily / Topic modes** — Quick capture retains its daily or configured thread destination; switch with `⇧Tab`. The main window does not change that mode
- **Pi sidebar (macOS)** — Add selected text as explicit context, inspect sources, remove excerpts, continue a conversation, and stop generation. Requires an installed and configured local `pi`; file tools are read-only. Requests use Pi's configured model service
- **Custom categories** — Configurable buttons (e.g. "Ideas", "Tasks", "Links") that map to headings in your daily file
- **Thread management** — Preconfigure thread targets for ongoing topics, projects, or problem tracks
- **Shared local files** — The feed reads the daily folder and configured topic files, recognizes existing categories and entry styles, and refreshes after external edits
- **Pin mode** — Panel stays open after save for rapid-fire capture
- **Native capture + React workspace** — SwiftUI/AppKit handles menu-bar capture and system integration; the main window uses the system WKWebView with bundled React, Base UI and CodeMirror assets. No Electron or local server is required
- **File-tree management** — Right-click folders to create documents or subfolders and rename entries; right-click files or press `F2` on a focused entry to rename. The project header `+` creates at the current location. Documents get a `.md` extension automatically; renames preserve drafts and update save paths without overwriting existing targets
- **Local reading and search** — Capture, browsing, and search work offline. The AI assistant is optional

Double-click a record body to edit it. File selection opens a readable document/record view; use the explicit source-editing action for the complete Markdown editor. Ordinary prose stays intact instead of becoming artificially dated records. Capture drafts and source-editing drafts are kept separately, and external file changes block stale writes. Panel toggles live in the native window toolbar.

## 3. Use with Obsidian

Trace writes local `.md` files, making it a natural fit for Obsidian. The key is aligning Trace's write path with Obsidian's read path.

The final file path for diary entries is determined by three settings:

```
Vault Path / Diary Folder / Filename Format.md
```

Match these with your Obsidian Daily Notes plugin:

| Trace Setting | Obsidian Equivalent | Example |
|---|---|---|
| **Vault** | Vault root directory | `/Users/you/MyVault` |
| **Diary Folder** | New file location | `Daily` |
| **Filename Format** | Date format | `yyyy-MM-dd` |

**Setup steps:**

1. Obsidian → Settings → Daily Notes → note the "New file location" and "Date format"
2. Trace → ⚙ Settings → Diary mode
3. **Vault**: your Obsidian vault root (the folder containing `.obsidian`)
4. **Diary Folder**: same value as Obsidian's "New file location" (default: `Daily`)
5. **Filename Format**: choose the format matching Obsidian

Once aligned, press `⌘D` in Obsidian to open today's note — you'll see what Trace just wrote.

If you use Thread mode, you can also point thread files at any Markdown path inside the same vault, so diary entries, topic threads, and standalone documents can live in one local workflow.

> Trace doesn't require Obsidian. Any local Markdown system (Logseq, Typora, iA Writer, etc.) works. Obsidian doesn't need to be running. No plugins required.

## 4. Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘N` | Open capture panel (customizable) |
| `⌘Enter` | Save |
| `⌘⇧Enter` | Append to last entry |
| `⇧Tab` | Switch daily / topic mode in quick capture |
| `⌘K` / `⌘F` | Search in the main window |
| `⌘0` | Open the main window |
| `⌘P` | Toggle Pin mode |
| `⌘1-9` | Switch categories or threads |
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

Requires full Xcode 16 or newer with its Swift 6 toolchain and SwiftUI macro plugins, plus Node.js 22 and npm. Command Line Tools alone cannot build the component library. Run `./scripts/trace.sh check` for the workspace build/tests and Swift build/tests, `./scripts/trace.sh build-app` for `dist/Trace.app`, or `./scripts/trace.sh install` to build and install. The first build needs network access for Swift and npm dependencies.

The React/TypeScript workspace lives in `WorkspaceWeb/`. Run `./scripts/trace.sh build-web` before a direct `swift build`; production assets are copied into the Swift resource bundle. The packaged application runs offline without Node, a CDN or a development server. Swift continues to own Markdown writes, persisted drafts and Pi sessions. Workspace third-party notices are included in the packaged assets.

Settings sections, buttons and toggles use [Luminare](https://github.com/MrKai77/Luminare), adapted to `TraceTheme` through `TraceSettingsComponents`. The dependency is pinned to commit `7958d31`; `Package.resolved` locks the dependency graph. Third-party licenses ship in the app resources; see `Sources/Trace/Resources/ThirdPartyNotices.txt`.

## 6. Origin

Trace started as [ObsidianFlashNote](https://github.com/SamSongAI/ObsidianFlashNote) — a Hammerspoon Lua script that proved the concept. After validating that "capture without leaving your current app" was worth solving, it was rewritten from scratch as a native macOS app in SwiftUI.

The name changed because the mission became clearer. This isn't about "flash notes." It's about leaving a **trace** of every thought that matters — before it evaporates.

## 7. Contact

Built by **Sam Song**.

- X / Twitter: [@SamSongAI](https://twitter.com/SamSongAI)

## License

[MIT](LICENSE) — use it, fork it, make it yours.
