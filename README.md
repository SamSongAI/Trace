<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="128" height="128" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>macOS 系统级快速捕获工具，直接写入 Markdown 文件。</strong><br/>
  在任何应用中按下快捷键，浮动面板出现，写完即走。
</p>

<p align="center">
  <em>万象皆留痕。</em>
</p>

<p align="center">
  <a href="#1-为什么做-trace">产品灵感</a> · <a href="#2-功能">功能</a> · <a href="#3-配合-obsidian-使用">Obsidian 配置</a> · <a href="CHANGELOG.md">更新日志</a> · <a href="https://github.com/SamSongAI/Trace/releases/latest">下载</a> · <a href="README_EN.md">English</a>
</p>

---

## 1. 为什么做 Trace

灵感来的时候，你正在做别的事。

两个选择都很糟——要么忘掉它，要么 `⌘Tab` 切到笔记应用去记录。每一次切换窗口，注意力就碎了一次。回到心流状态的代价远比你想象的高。

**Trace 在操作系统层面解决这个问题。** 一个快捷键唤起浮动面板，写完按 `⌘Enter`，内容直接写入本地 Markdown 文件。你从未离开过当前的工作。

捕获之后，可以在主窗口按项目浏览和修改记录、编辑 Markdown 文档，并把选中的材料交给 Pi。主窗口与快捷面板共享本地 Markdown 文件。

**设计原则：**

- **捕获优先于整理** — 先留住想法，用标签和搜索逐步组织记录
- **零摩擦** — 全局快捷键唤起，没有加载时间，没有多余的步骤
- **本地优先** — 没有账号，没有云端，没有遥测。你的文件就在你的硬盘上
- **随时找回** — 写入、浏览与检索连接在同一份本地记录上

## 2. 功能

```
任意应用  ──快捷键──▶  Trace 浮动面板  ──⌘Enter──▶  本地 .md 文件
                      (系统级悬浮)                  (直接文件写入)
```

- **全局快捷键** — 从任何应用唤起捕获面板，快捷键可自定义
- **主窗口（macOS）** — 可收起的项目目录、轻卡片记录流与 Markdown 编辑；卡片只显示时间和正文，选中记录会定位左侧所属项目
- **标签与搜索（macOS）** — 正文可保留 `#标签`；左上 `⌘K` 搜索当前笔记库的记录与文档
- **文档与随手记** — 选中文档后，主区展示该文件的记录，新增写回同一个文件；点击项目打开默认 `记录.md`。全部记录与随手记入口仍写入每日文件；新增记录草稿按文档独立保留
- **文件树管理** — 右键文件夹新建文档、子文件夹或重命名，右键文件重命名；文件和文件夹均可在 Finder 中显示；聚焦条目后也可按 `F2`。项目栏 `+` 在笔记库根目录新建项目，文档自动补 `.md`；重命名同步保存路径和草稿，同名目标不会被覆盖
- **Pi 侧栏（macOS）** — 选中文本后加入待发送上下文，支持查看出处、移除选段、持续对话和停止生成。使用本机已安装并配置的 `pi`；当前启用只读文件工具
- **共享本地文件** — 主窗口只读取当前笔记库内的 Markdown 文件，兼容旧分类与三种记录样式；外部编辑后自动刷新
- **Pin 模式** — 保存后面板不关闭，适合连续记录
- **原生快捷捕获 + React 工作台** — SwiftUI/AppKit 负责菜单栏和快捷捕获；主窗口通过系统 WKWebView 运行打包的 React、Base UI 与 CodeMirror 界面，不依赖 Electron 或本地服务器
- **本地读写与检索** — 捕获、浏览和搜索无需网络；AI 助手为可选功能

记录流按时间倒序排列；同一分钟内后追加的记录显示在前，原 Markdown 文件不重排。主窗口支持 `⌘Enter` 保存当前聚焦的编辑区，双击记录正文进入编辑，也可以使用右键菜单。点击 `.md` 文件默认进入记录阅读与追加视图，通过“编辑源文件”显式进入整篇 Markdown 编辑。普通文章保留完整正文，不按段落强拆记录，也不伪造时间；新增记录追加到当前文件。源码草稿与新增记录草稿分别保存，外部修改冲突时保留草稿，不覆盖源文件。左、右侧栏分别由窗口顶部按钮控制。Pi 请求会把显式选段以及它按任务读取的材料交给本机 Pi 所配置的模型服务；纯记录功能无需网络。

## 3. 本地笔记库与快捷捕获

左上角笔记库菜单可打开其他笔记库、在 Finder 中显示当前笔记库。可以直接选择 Obsidian 使用的文件夹，无需插件。

工作台写入左侧选中的文档。原生快捷捕获始终写入“随手记”，不受当前文档或历史 Note／Thread 模式影响。捕获保留原有顶栏、置顶、字体、主题和图片预览；Esc 收起并保留草稿，⌘Enter 保存。新随手记统一写入当前笔记库的 `Daily/yyyy-MM-dd.md`，图片保存在对应目录下的 `assets/`。旧模式、Thread 目标、分类、日期格式和路径配置不再参与读取或保存；当前库内的旧 Markdown 文件仍可读取，原文不会自动迁移或重写。

独立设置中心已下架。全局唤起快捷键在 macOS 的 Trace 菜单中修改；Pi 的连接入口位于右侧 Pi 菜单，复用本机 Pi 的模型配置。

## 4. 快捷键

| 快捷键 | 功能 |
|---|---|
| `⌘N` | 在 Trace 内唤起捕获面板 |
| `⌘Enter` | 保存 |
| `⌘K` / `⌘F` | 主窗口搜索记录 |
| `⌘0` | 打开主窗口 |
| `⌘P` | 切换 Pin 模式 |
| `Esc` | 关闭面板 |

## 5. 下载安装

所有平台的安装包都在 [GitHub Releases](https://github.com/SamSongAI/Trace/releases/latest)。

### macOS

下载 `Trace.dmg`。

1. 打开 DMG 后，你会看到 `Trace.app` 和 `Applications` 图标，把 `Trace.app` 直接拖到 `Applications`
2. 首次打开时，macOS 可能提示"无法验证开发者"。解决方法：
   - **方式一**：右键点击 Trace.app → 选择「打开」→ 在弹窗中点击「打开」
   - **方式二**：打开终端，运行 `xattr -cr /Applications/Trace.app`，然后正常启动
3. 在主窗口左上角选择笔记库；全局快捷键可通过 macOS 的 Trace 菜单修改

系统要求：macOS 13+。

### Windows

按机器架构选对应安装器：

- **Intel / AMD 桌面机**（绝大多数用户）：`Trace-0.2.3-x64.exe`
- **ARM 笔记本**（Surface Pro X 等）：`Trace-0.2.3-arm64.exe`

1. 双击安装器。Windows SmartScreen 会弹蓝色警告「Windows 已保护你的电脑」——这是因为当前版本未代码签名。点击「更多信息」→「仍要运行」即可继续（后续计划通过 SignPath Foundation 提供签名版本）
2. 在引导器中同意许可协议，点击 Install，安装器会写入 `C:\Program Files\Trace\` 并弹一次 UAC 请求管理员权限
3. 安装完成后，开始菜单和桌面都会有 Trace 快捷方式；首次运行后在设置里配置笔记库路径

系统要求：Windows 10 或更新版本。

### 历史 HTML 日记迁移

Trace 仅将日记和线程保存为 `.md`。旧版生成的 HTML 日记可用 Python 3 迁移，正文、时间、图片引用和分区会保留。先退出 Trace，再运行预览：

```bash
python3 scripts/migrate_html_notes.py "/path/to/笔记库/Daily"
```

确认预览后，添加 `--apply --backup-dir "/path/to/笔记库/Archive/Trace迁移备份"` 执行。备份目录必须为新目录，且位于日记目录之外。原 HTML 会移入备份目录，已有同名 `.md` 时停止，不覆盖。`--clean-inline` 可同时清理旧版 Trace/FlashNote 在 Markdown 中生成的 HTML 时间与隐藏样式标记。其他来源的 HTML 文件保持原样。

迁移工具测试：`python3 -m unittest discover -s scripts/tests -v`。

### 从源码构建（macOS）

需要完整的 Xcode 16 或更新版本及其 Swift 6 工具链，以及 Node.js 22 和 npm。运行 `./scripts/trace.sh check` 构建工作台、运行前端测试并编译和测试 Swift；`./scripts/trace.sh build-app` 生成 `dist/Trace.app`，`./scripts/trace.sh install` 构建并安装。首次构建需要联网获取 npm 依赖。

`WorkspaceWeb/` 是 React + TypeScript 工作台。`./scripts/trace.sh build-web` 将生产资源打包到 Swift 资源目录；随后可以直接运行 `swift build`。开发前端可在该目录执行 `npm run dev`，浏览器页面没有原生连接时会明确提示未连接，真实保存必须在应用内验证。发布包离线加载界面，不需要 Node、CDN 或开发服务器；Markdown 读写、草稿持久化和 Pi 仍由 Swift 服务负责。前端第三方许可随工作台一起打包。


## 6. 起源

Trace 的前身是 [ObsidianFlashNote](https://github.com/SamSongAI/ObsidianFlashNote)——一个 Hammerspoon Lua 脚本。验证了"不离开当前应用就能捕获想法"这个概念后，用 SwiftUI 从零重写为原生 macOS 应用。

改名是因为定位更清晰了。这不是"闪念笔记"，而是为每一个值得记住的想法**留下痕迹**——在它消失之前。

## 7. 联系

作者：**Sam Song**

- X / Twitter: [@SamSongAI](https://twitter.com/SamSongAI)
- Telegram: [Trace 交流群](https://t.me/+udvzWZVJtnZkYzg1)

## License

[MIT](LICENSE) — 自由使用、fork、改造。
