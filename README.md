<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="128" height="128" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>macOS 系统级快速捕获工具，直接写入 Obsidian Daily Markdown 文件。</strong><br/>
  在任何应用中按下快捷键，浮动面板出现，写完即走。
</p>

<p align="center">
  <em>万象皆留痕。</em>
</p>

<p align="center">
  <a href="#1-为什么做-trace">为什么做 Trace</a> · <a href="#2-功能">功能</a> · <a href="#3-配合-obsidian-使用">Obsidian 配置</a> · <a href="#4-构建与安装">构建与安装</a> · <a href="README_EN.md">English</a>
</p>

---

## 1. 为什么做 Trace

灵感和想法来的时候，你正在做别的事。

切换窗口到笔记应用去记录，每次都会打断当前心流。**Trace 在系统层面解决这个问题**——一个全局快捷键唤起浮动面板，写完按 `⌘Enter`，内容按时间戳倒序写入当天的 Markdown 日记文件中，面板自动收起并把焦点还给原来的应用。

这不是又一个重型笔记软件，而是一个专注、轻量的**日常闪念入口**。

**设计原则：**

- **只做捕获** — 按时间流写入当天日记，把整理和链接留给 Obsidian
- **零摩擦** — 全局快捷键随叫随到（支持全屏应用上方悬浮），无加载等待
- **本地纯文件** — 无账号、无云端、无网络请求，直接读写你的本地 `.md` 文件
- **原生轻量** — 纯 SwiftUI + AppKit，零外部依赖

---

## 2. 功能

```
任意应用  ──快捷键──▶  Trace 浮动面板  ──⌘Enter──▶  Daily/yyyy-MM-dd.md
                      (系统级悬浮)                  (按时间戳倒序写入)
```

- **全局快捷键** — 任意应用（含全屏应用）上方唤起，默认 `⌘N`，可在设置中自定义
- **底部快捷分区 (`⌘1`–`⌘9`)** — 自定义最多 9 个日记分区（如 `Note`、`Link`、`Task`），捕获时一键点击或 `⌘` + 数字切换，写入对应 `## 分区` 标题下
- **纯时间流写入** — 每条记录以独立一行 `` `yyyy-MM-dd HH:mm` `` 作为时间徽章、空一行后自然对齐正文，条目之间用 `---` 分隔，按最新在前的顺序插入所属分区顶部
- **纯键盘 `⌘↵` 保存** — 写完即走，无多余保存按钮干扰；保存后居中胶囊提示确认
- **图片粘贴与拖拽** — 支持多图粘贴、拖拽图片文件以及从网页/微信剪贴板提取图片，保存为本地 PNG 并在下方显示缩略图预览与点击放大
- **Pin 固定模式 (`⌘P`)** — 保存后不关闭面板，适合连续记录多条想法
- **草稿保护** — 面板收起或保存异常时自动保留未发送草稿，不会丢失输入
- **4 套主题** — 内置 `Light`、`Dark`、`Paper`、`Dune`，同步适配面板与设置窗口
- **菜单栏快速操作** — 支持一键切换面板、直接打开今日日记文件、打开设置 (`⌘,`)

---

## 3. 配合 Obsidian 使用

Trace 写入标准本地 Markdown 文件，只需在设置中让以下路径与 Obsidian 的「日记（Daily Notes）」插件对齐即可：

```
<笔记库文件夹> / <日记目录> / <文件名格式>.md
```

示例：
- 笔记库文件夹：`~/Documents/MyNotes`
- 日记目录：`Daily`（留空则直接写入笔记库根目录）
- 文件名格式：`yyyy-MM-dd`（也支持 `yyyy-MM-dd EEEE`、`yyyy M月d日`、`yyyy M月d日 EEEE`、`yyyy/MM/dd`）
- 图片附件目录：`assets`（保存为 `<日记目录>/assets/yyyy-MM-dd/trace-*.png`）

每条保存后的记录格式：

```markdown
## Note

`2026-11-29 20:05`

记下来的多行想法，支持 #标签、代码块和图片：
![image](assets/2026-11-29/trace-20261129-200512-123.png)

---

`2026-11-29 19:17`

今天跑步 5 公里。
```

---

## 4. 构建与安装

环境要求：macOS 13.0+，Xcode 或 Swift 5.9+ 工具链。

```bash
# 编译并运行测试
./scripts/trace.sh check

# 构建 Trace.app 并安装到 /Applications
./scripts/trace.sh install

# 构建并立即启动
./scripts/trace.sh reinstall
```
