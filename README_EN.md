<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="128" height="128" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>A native macOS quick-capture bar that writes straight to your Obsidian Daily Notes.</strong><br/>
  Press a global hotkey anywhere, jot down a thought, and stay in flow.
</p>

<p align="center">
  <a href="#1-why-trace">Why Trace</a> · <a href="#2-features">Features</a> · <a href="#3-obsidian-setup">Obsidian Setup</a> · <a href="#4-build--install">Build &amp; Install</a> · <a href="README.md">中文</a>
</p>

---

## 1. Why Trace

Switching apps with `⌘Tab` just to jot down a fleeting thought breaks your flow. **Trace solves this at the OS level**: press a global hotkey to summon a floating capture panel over any app (including fullscreen spaces), press `⌘Enter` to append directly to today's Markdown file, and immediately return focus to what you were doing.

Trace is intentionally small and focused: **capture only, zero bloat**.

- **Capture-first** — Append timestamped thoughts straight into your daily note; leave organizing and linking to Obsidian
- **Zero friction** — Instant native floating panel with zero startup lag
- **Local Markdown only** — No account, no cloud, no telemetry, no network calls
- **Zero external dependencies** — Pure SwiftUI + AppKit

---

## 2. Features

```
Any App  ──Hotkey──▶  Trace Floating Panel  ──⌘Enter──▶  Daily/yyyy-MM-dd.md
                      (System-level overlay)              (Timestamped append)
```

- **Global Hotkey** — Summon from any app or fullscreen space (default `⌘N`, customizable in Settings)
- **Quick Sections (`⌘1`–`⌘9`)** — Configure up to 9 daily sections (`Note`, `Link`, `Task`, etc.) at the bottom of the capture bar and switch with `⌘` + number
- **Clean Timestamped Stream** — Appends each entry chronologically under `## <Section>` with a standalone `` `HH:mm` `` pill line, aligned body paragraphs below, and `---` dividers between entries
- **Keyboard-First (`⌘↵`)** — No distracting Save button; press `⌘↵` to append with centered capsule confirmation
- **Image Paste & Drop** — Paste screenshots, drag image files, or extract images from HTML clipboards; saves PNGs locally with inline thumbnail previews
- **Pin Mode (`⌘P`)** — Keep the panel open after saving for rapid-fire capture
- **Draft Protection** — Unsent text survives closing the panel or transient write errors
- **4 Themes** — `Light`, `Dark`, `Paper`, and `Dune`
- **Menu Bar Actions** — Toggle capture panel, open today's daily note directly, or open Settings (`⌘,`)

---

## 3. Obsidian Setup

Align Trace's three storage settings with your Obsidian Daily Notes configuration:

```
<Vault Folder> / <Daily Folder> / <Date Format>.md
```

- **Vault Folder**: your local note library directory
- **Daily Folder**: e.g. `Daily` (leave empty to write directly in the vault root)
- **Date Format**: `yyyy-MM-dd`, `yyyy-MM-dd EEEE`, `yyyy M月d日`, `yyyy M月d日 EEEE`, or `yyyy/MM/dd`
- **Image Assets Folder**: e.g. `assets` (saves PNGs under `<Daily Folder>/assets/yyyy-MM-dd/`)

---

## 4. Build & Install

Requires macOS 13.0+ and Xcode / Swift 5.9+ toolchain.

```bash
# Build and run tests
./scripts/trace.sh check

# Build Trace.app and install to /Applications
./scripts/trace.sh install

# Build, install, and launch
./scripts/trace.sh reinstall
```
