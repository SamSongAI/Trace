<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="128" height="128" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>A native macOS quick-capture bar that writes straight to your local Daily Markdown notes.</strong><br/>
  Press a global hotkey anywhere, jot down a thought, and stay in flow.
</p>

<p align="center">
  <a href="#1-why-trace">Why Trace</a> ·
  <a href="#2-features">Features</a> ·
  <a href="#3-shortcuts">Shortcuts</a> ·
  <a href="#4-obsidian--local-markdown-setup">Setup &amp; Format</a> ·
  <a href="#5-privacy--security">Privacy &amp; Security</a> ·
  <a href="#6-build--install">Build &amp; Install</a> ·
  <a href="README.md">中文</a>
</p>

---

## 1. Why Trace

Switching apps with `⌘Tab` just to jot down a fleeting thought breaks your flow. **Trace solves this at the OS level**: press a global hotkey to summon a floating capture panel over any app (including fullscreen spaces), press `⌘↵` to insert directly at the top of today's Markdown section, and immediately return focus to what you were doing.

Trace is intentionally small and focused: **capture only, zero bloat**.

- **Capture-first** — Insert timestamped thoughts straight into today's note; leave organizing and linking to your knowledge base
- **Zero friction** — Instant native floating panel with zero startup lag
- **Local Markdown only** — No account, no cloud, no telemetry, no outbound network calls
- **Zero external dependencies** — Pure SwiftUI + AppKit

---

## 2. Features

```
Any App  ──Hotkey──▶  Trace Floating Panel  ──⌘↵──▶  Daily/yyyy-MM-dd.md
                      (System-level overlay)          (Newest-first insert)
                                          │
                                          └──⌘O──▶  Built-in Local Timeline (127.0.0.1)
```

- **Global Hotkey** — Summon over any desktop or fullscreen space (default `⌘N`, customizable in Settings with conflict alerts)
- **Quick Sections (`⌘1`–`⌘9`)** — Configure 1–9 daily sections (`Note`, `Memo`, `Link`, `Task`, etc.) at the bottom of the capture bar and switch with a click or `⌘` + number
- **Flomo-Style Newest-First Stream** — Inserts each entry at the top of its `## <Section>` with a standalone `` `yyyy-MM-dd HH:mm` `` pill line, aligned body paragraphs below, and `---` dividers; preserves YAML frontmatter and skips fenced code blocks
- **Keyboard-First (`⌘↵`)** — Supports Return and Keypad Enter without a cluttered Save button, with centered capsule toast confirmation
- **Multi-Image Paste & Drop** — Paste screenshots, drag image files, or extract inline/local HTML clipboard images; saves PNGs locally with relative Markdown links, inline thumbnails, and click-to-zoom lightbox
- **Pin Mode (`⌘P`)** — Keep the panel open after saving for rapid-fire capture
- **Draft Protection** — Unsent text survives closing the panel or write validation errors
- **Built-In Local Timeline (`⌘O` / Cube Icon)** — Lazy-started, read-only localhost HTTP viewer built on Apple's `Network.framework` (no background polling, zero dependencies); browse daily 3D paper blocks, search (`/` or `⌘K`), step across days (`←` / `→`), and jump into Obsidian
- **4 Themes** — `Light`, `Dark`, `Paper`, and `Dune`, shared across the floating capture panel and the 3-tab Settings window (Storage, Sections, Appearance & Shortcuts)
- **Menu Bar Actions** — Toggle the capture panel, open today's note file directly, open the local timeline, or open Settings (`⌘,`)

---

## 3. Shortcuts

| Shortcut | Scope | Action |
| --- | --- | --- |
| `⌘N` (customizable) | Global | Summon / focus quick capture panel |
| `⌘↵` | Capture Panel | Save entry newest-first to today's note |
| `⌘1`–`⌘9` | Capture Panel | Switch quick section |
| `⌘O` | Capture Panel | Open built-in local timeline in browser |
| `⌘P` | Capture Panel | Toggle pin mode (stay open after save) |
| `⌘,` | Capture Panel | Open Trace Settings |
| `Esc` | Capture Panel | Dismiss image preview, or close panel keeping draft |
| `/` or `⌘K` | Timeline Page | Focus search input |
| `←` / `→` | Timeline Page | Step between day blocks |

---

## 4. Obsidian & Local Markdown Setup

Align Trace's storage settings with your Obsidian Daily Notes configuration (or any plain Markdown folder):

```
<Vault Folder> / <Daily Folder> / <Date Format>.md
```

- **Vault Folder**: your local note library root directory
- **Daily Folder**: e.g. `Daily` (leave empty to write directly in the vault root)
- **Date Format**: `yyyy-MM-dd`, `yyyy-MM-dd EEEE`, `yyyy M月d日`, `yyyy M月d日 EEEE`, or `yyyy/MM/dd`
- **Image Assets Folder**: e.g. `assets` (saves PNGs under `<Daily Folder>/assets/yyyy-MM-dd/trace-*.png`)

Example newest-first output:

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

## 5. Privacy & Security

- **Offline-first & telemetry-free**: All notes and images stay strictly in your chosen local folder.
- **Lazy loopback-only viewer**: The built-in timeline HTTP server starts only when you open it (`⌘O` / menu bar), binds exclusively to `127.0.0.1`, accepts `GET / HEAD` only, and shuts down cleanly when Trace quits.
- **Boundary & header hardening**: Validates loopback `Host` headers against DNS rebinding, confines directory & asset resolution (after symlink normalization) within your vault root, restricts `/api/asset` to safe image/PDF extensions, and sends `X-Content-Type-Options: nosniff` + `Content-Security-Policy: sandbox`.
- **Safe writes**: Rejects path traversal, escaping symlinks, and files ending with unclosed fenced code blocks without modifying existing content.

---

## 6. Build & Install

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

## 7. License & Acknowledgments

- Released under the [MIT License](LICENSE).
- Built-in timeline styles incorporate [DAUB UI](https://daub.dev) (v3.20.6, MIT License).
