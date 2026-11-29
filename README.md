<p align="center">
  <img src="Sources/Trace/Resources/logo.png" width="112" height="112" alt="Trace logo" />
</p>

<h1 align="center">Trace</h1>

<p align="center">
  <strong>macOS 原生轻量闪念入口，直接写入本地每日 Markdown。</strong><br/>
  在任意应用中按下快捷键唤起，写完即走，焦距不离开手头的事。
</p>

<p align="center">
  macOS 13+ · SwiftUI &amp; AppKit · 零外部依赖 · MIT
</p>

<p align="center">
  <a href="#为什么做-trace">理念</a> ·
  <a href="#核心功能">功能</a> ·
  <a href="#快捷键">快捷键</a> ·
  <a href="#文件格式与目录配置">格式</a> ·
  <a href="#隐私与安全">隐私与安全</a> ·
  <a href="#构建与安装">构建</a> ·
  <a href="README_EN.md">English</a>
</p>

---

## 为什么做 Trace

想法冒出来的时候，人通常正在工作、看文章或写代码。

如果还要切换窗口、新建文档、挑目录、排版格式，很多念头在切屏的那两秒就已经散了。**Trace 在系统层面把摩擦降到零**——全局快捷键在当前应用上方直接浮出输入面板，写完按 `⌘↵`，内容自动带时间戳插到今日 Markdown 顶部，面板收起并把焦点还回原来的窗口。

只做「入口」，把后续的双链、整理与检索留给你自己的本地笔记库。

| 设计原则 | 说明 |
| --- | --- |
| **极简捕获** | 不做复杂分类树和重编辑器，打开即写，写完即走 |
| **本地纯文本** | 无账号、无云端、无遥测，只读写你的本地 `.md` 与 PNG 文件 |
| **零外部依赖** | 纯 SwiftUI + AppKit + macOS 系统框架构建，体积极小、启动即用 |

---

## 核心功能

```
任意应用 ──⌘N──▶ Trace 浮动面板 ──⌘↵──▶ Daily/yyyy-MM-dd.md (倒序时间流)
                                   │
                                   └──⌘O──▶ 内置本地时间链 (127.0.0.1 只读)
```

<table>
  <tr>
    <td width="40%" align="center" valign="top">
      <img src="assets/capture-panel.png" alt="Trace 浮动捕获面板" /><br/>
      <sub><strong>浮动捕获面板</strong>（支持 <code>⌘1</code>–<code>⌘9</code> 分区、截图粘贴与四套主题）</sub>
    </td>
    <td width="60%" align="center" valign="top">
      <img src="assets/timeline-view.png" alt="Trace Mempool 本地时间链视图" /><br/>
      <sub><strong>内置本地时间链 <code>⌘O</code></strong>（按需启动、纯本机只读与全文搜索）</sub>
    </td>
  </tr>
</table>

- **即唤即记**
  - 全局快捷键 `⌘N`（支持自定义）随时唤起，也支持从 Dock 栏或顶部菜单栏点击打开。
  - 按 `⌘↵`（兼容大回车与数字小键盘）保存，居中轻量胶囊提示确认；按 `⌘P` 开启固定模式，适合连续输入多条想法；未发送草稿自动保留。
- **倒序时间流写入**
  - 可自定义 1–9 个日记分区（默认 `Note`、`Memo`、`Link`、`Task`），捕获时通过底部胶囊或 `⌘1`–`⌘9` 瞬间切换。
  - 每条记录以独立一行 `` `yyyy-MM-dd HH:mm` `` 作为时间标记、空一行后对齐正文、条目间以 `---` 分隔，**最新内容始终插在所属分区最前方**；自动跳过围栏代码块并保留 YAML frontmatter。
- **多图粘贴与拖拽**
  - 支持直接粘贴截图、拖拽本地图片文件或提取剪贴板中的内联/本地图片，自动导出为本地 PNG 并插入相对路径链接，输入框下方支持缩略图与点击大图预览。
- **内置本地时间链 (`⌘O`)**
  - 基于苹果原生 `Network.framework` 按需懒启动的纯本机只读页面，在浏览器以 3D 纸面方块直观回看历史每日记录，支持全文即时搜索（`/` 或 `⌘K`）、键盘切日（`←` / `→`）以及一键跳转 Obsidian 打开原文。
- **四套主题与设置预览**
  - 内置 `Light`、`Dark`、`Paper`、`Dune` 四套主题，浮动捕获面板与三页签设置窗口（存储 / 分区 / 外观与快捷键）同步生效，并提供实时目录与 Markdown 格式预览。

---

## 快捷键

| 快捷键 | 作用域 | 说明 |
| --- | --- | --- |
| `⌘N`（可自定义） | 全局 | 唤起 / 聚焦捕获面板 |
| `⌘↵` | 捕获面板 | 保存记录（倒序插入所属分区顶部） |
| `⌘1`–`⌘9` | 捕获面板 | 切换写入分区 |
| `⌘O` | 捕获面板 | 打开内置本地时间链 |
| `⌘P` | 捕获面板 | 固定或取消固定面板 |
| `⌘,` | 捕获面板 | 打开 Trace 设置 |
| `Esc` | 捕获面板 | 退出图片预览，或收起面板（保留草稿） |
| `/` 或 `⌘K` | 时间链页面 | 聚焦搜索 |
| `←` / `→` | 时间链页面 | 切换前 / 后一天方块 |

---

## 文件格式与目录配置

Trace 生成标准本地 Markdown，在「设置 → 存储」中将以下规则与 Obsidian「日记（Daily Notes）」或你的本地目录对齐即可：

```
<笔记库根目录> / <日记目录> / <文件名格式>.md
```

- **笔记库位置**：本地笔记库根文件夹（如 `~/Documents/MyNotes`）
- **日记目录**：子目录名（如 `Daily`；留空则直接写入笔记库根目录）
- **文件名格式**：`yyyy-MM-dd`（也支持 `yyyy-MM-dd EEEE`、`yyyy M月d日`、`yyyy M月d日 EEEE`、`yyyy/MM/dd`）
- **图片附件目录**：保存于日记目录下的子目录（如 `assets`，实际路径为 `<日记目录>/assets/yyyy-MM-dd/trace-*.png`）

写入效果示例（最新记录在顶部）：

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

## 隐私与安全

- **数据不出本机**：所有文字与图片仅保存在你选择的本地目录，零账号、零遥测、零云服务。
- **只读回环时间链**：内置本地服务仅在点击立方体图标或按 `⌘O` 时懒启动，严格绑定 `127.0.0.1`、仅响应 `GET / HEAD`，应用退出时自动关闭。
- **边界与响应头防护**：校验 `Host` 请求头防止 DNS 重绑定，路径与软链接解析严格锁定在当前笔记库根目录内；附件接口仅放行常见图片与 PDF 后缀并附带 `X-Content-Type-Options: nosniff` 与 `Content-Security-Policy: sandbox`。
- **安全写入**：拒绝越界相对路径与软链接逃逸；检测到目标文件存在未闭合代码块时中止写入并保留原内容与草稿。

---

## 构建与安装

环境要求：macOS 13.0+，Xcode 15+ 或 Swift 5.9+ 工具链。

```bash
# 编译并运行全部单元测试
./scripts/trace.sh check

# 构建 Trace.app 并安装到 /Applications
./scripts/trace.sh install

# 构建、安装并立即启动
./scripts/trace.sh reinstall

# 打包可拖拽安装的 DMG 镜像（输出到 dist/Trace.dmg）
./scripts/trace.sh build-dmg
```

版本历史见 [CHANGELOG.md](CHANGELOG.md)。

---

## 开源协议与致谢

- 基于 [MIT License](LICENSE) 开源。
- 内置时间链页面样式使用了 [DAUB UI](https://daub.dev)（v3.20.6，MIT License）。
