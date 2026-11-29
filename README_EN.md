<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="112" height="112" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>A native macOS quick-capture utility that writes straight to local Daily Markdown notes.</strong><br/>
  Summon from anywhere with a hotkey, capture your thought, and return straight to work.
</p>

<p align="center">
  macOS 13+ · SwiftUI &amp; AppKit · Zero External Dependencies · MIT
</p>

<p align="center">
  <a href="#why-trace">Why Trace</a> ·
  <a href="#features">Features</a> ·
  <a href="#shortcuts">Shortcuts</a> ·
  <a href="#format--storage-layout">Format &amp; Setup</a> ·
  <a href="#privacy--security">Privacy &amp; Security</a> ·
  <a href="#build--install">Build</a> ·
  <a href="README.md">中文</a>
</p>

---

## Why Trace

Ideas show up while you are already in the middle of something else.

Switching windows, picking folders, and formatting a new file breaks momentum in seconds. **Trace removes that friction at the OS level**: press a global hotkey to raise a lightweight capture bar over any app, hit `⌘↵` to prepend a timestamped entry into today's Markdown file, and return focus right back to where you were.

Trace intentionally stays small—capture first, leaving linking and curation to your knowledge base.

| Principle | Description |
| --- | --- |
| **Capture-First** | No heavy editor or nested workspaces—open, type, save, and move on |
| **Local Plain Text** | No accounts, no cloud sync, no telemetry—only your local `.md` and PNG files |
| **Zero Dependencies** | Pure SwiftUI, AppKit, and system frameworks with a minimal footprint |

---

## Features

```
Any App ──⌘N──▶ Trace Capture Panel ──⌘↵──▶ Daily/yyyy-MM-dd.md (Newest-first stream)
                                       │
                                       └──⌘O──▶ Built-in Local Timeline (127.0.0.1 read-only)
```

<table>
  <tr>
    <td width="40%" align="center" valign="top">
      <img src="assets/capture-panel.png" alt="Trace Floating Capture Panel" /><br/>
      <sub><strong>Floating Capture Panel</strong> (Quick sections <code>⌘1</code>–<code>⌘9</code>, image paste &amp; 4 themes)</sub>
    </td>
    <td width="60%" align="center" valign="top">
      <img src="assets/timeline-view.png" alt="Trace Mempool Built-in Local Timeline" /><br/>
      <sub><strong>Built-In Local Timeline <code>⌘O</code></strong> (Lazy loopback read-only viewer &amp; search)</sub>
    </td>
  </tr>
</table>

- **Instant Capture**
  - Global hotkey (`⌘N`, customizable in Settings) plus Dock icon and menu bar access.
  - Press `⌘↵` (Return or Keypad Enter) to save with a subtle capsule confirmation; press `⌘P` to pin the panel open for rapid-fire capture; unsent drafts are preserved automatically.
- **Newest-First Timestamped Stream**
  - Configure 1–9 custom sections (`Note`, `Memo`, `Link`, `Task`, etc.) and switch with a click or `⌘1`–`⌘9`.
  - Formats each entry with a standalone `` `yyyy-MM-dd HH:mm` `` pill, blank line before body text, and `---` dividers—inserted **newest-first** at the top of its `## <Section>` while preserving YAML frontmatter and skipping fenced code blocks.
- **Multi-Image Paste & Drop**
  - Paste screenshots, drag local image files, or extract inline/local images from HTML clipboards; exports local PNGs with relative Markdown links, inline thumbnails, and click-to-zoom preview.
- **Built-In Local Timeline (`⌘O`)**
  - Lazy-started, read-only localhost viewer powered by Apple's `Network.framework`; browse daily 3D paper blocks, filter with instant search (`/` or `⌘K`), step across days (`←` / `→`), and jump straight into Obsidian.
- **4 Themes & Live Settings Preview**
  - Includes `Light`, `Dark`, `Paper`, and `Dune` palettes synced across the capture panel and the 3-tab Settings window (Storage, Sections, Appearance & Shortcuts) with live Markdown output preview.

---

## Shortcuts

| Shortcut | Scope | Action |
| --- | --- | --- |
| `⌘N` (customizable) | Global | Summon / focus capture panel |
| `⌘↵` | Capture Panel | Save entry newest-first to today's note |
| `⌘1`–`⌘9` | Capture Panel | Switch target section |
| `⌘O` | Capture Panel | Open built-in local timeline in browser |
| `⌘P` | Capture Panel | Toggle pin mode (stay open after save) |
| `⌘,` | Capture Panel | Open Trace Settings |
| `Esc` | Capture Panel | Dismiss image preview, or close panel keeping draft |
| `/` or `⌘K` | Timeline Page | Focus search input |
| `←` / `→` | Timeline Page | Step to previous / next day block |

---

## Format & Storage Layout

Trace writes standard local Markdown files aligned with Obsidian Daily Notes or any folder-based workflow:

```
<Vault Root> / <Daily Folder> / <Date Format>.md
```

- **Vault Location**: root folder of your local note library
- **Daily Folder**: subfolder such as `Daily` (leave empty to write directly in the vault root)
- **Date Format**: `yyyy-MM-dd`, `yyyy-MM-dd EEEE`, `yyyy M月d日`, `yyyy M月d日 EEEE`, or `yyyy/MM/dd`
- **Image Assets Folder**: subfolder under the Daily folder (e.g. `assets`, storing `<Daily Folder>/assets/yyyy-MM-dd/trace-*.png`)

Example output (newest entry on top):

```markdown
## Note

`2026-11-29 20:05`

Multi-line note with #tags, code blocks, and images:
![image](assets/2026-11-29/trace-20261129-200512-123.png)

---

`2026-11-29 19:17`

Ran 5 km today.
```

---

## Privacy & Security

- **Local-only data**: All notes and PNGs reside strictly in your chosen local directory with zero telemetry or cloud calls.
- **Lazy loopback timeline**: The embedded HTTP server starts only when requested (`⌘O` / menu bar), binds exclusively to `127.0.0.1`, accepts `GET / HEAD` only, and stops cleanly on exit.
- **Boundary & header hardening**: Enforces a loopback `Host` allowlist against DNS rebinding, confines all directory & symlink resolution inside the vault root, restricts `/api/asset` to safe image/PDF extensions, and adds `X-Content-Type-Options: nosniff` + `Content-Security-Policy: sandbox`.
- **Safe writes**: Rejects path traversal, escaping symlinks, and files ending with unclosed fenced code blocks without altering existing content.

---

## Build & Install

Requires macOS 13.0+ and Xcode 15+ or Swift 5.9+ toolchain.

```bash
# Build and run all unit tests
./scripts/trace.sh check

# Build Trace.app and install to /Applications
./scripts/trace.sh install

# Build, install, and launch
./scripts/trace.sh reinstall

# Build distributable disk image (dist/Trace.dmg)
./scripts/trace.sh build-dmg
```

See [CHANGELOG.md](CHANGELOG.md) for release notes.

---

## License & Acknowledgments

- Released under the [MIT License](LICENSE).
- Built-in timeline styles incorporate [DAUB UI](https://daub.dev) (v3.20.6, MIT License).
