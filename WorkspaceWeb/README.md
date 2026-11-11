# Trace 工作台

React + TypeScript + Base UI 的本地主工作台，Markdown 编辑使用 CodeMirror 6。Swift 宿主负责文件、草稿、图片资源与 Pi 生命周期；此目录不实现第二套文件数据库。

```sh
npm ci
npm run build
npm test
```

`dist/` 是提供给 `.app` 打包流程的静态资源。生产版本不需要 Node、开发服务器或 CDN。构建目标为 Safari 16，但这不能代替最低支持 macOS 上的实际 WebKit 验收。

开发服务器使用 `npm run dev`。页面必须由原生宿主提供 `window.webkit.messageHandlers.trace` 才能保存；普通浏览器打开会明确显示未连接，不提供假保存或静默写入浏览器存储。

## 连接约定

- 请求：`postMessage({ type, payload })`，返回 `Promise<{ ok, state?, error? }>`。
- 原生推送：`window.dispatchEvent(new CustomEvent('trace:state', { detail: snapshot }))`。
- 原生工具栏：`trace:command`，事件内容 `{ type: 'focusSearch' | 'toggleSidebar' | 'togglePi' }`。
- 修改请求附带 `routeID`、`scopeID`；Pi 相关请求附带 `conversationID`。草稿带递增序号，过时请求由原生拒绝。
- `revision` 防止过时快照覆盖新状态。前端输入缓冲不随普通刷新快照重置；明确路由切换或文档重载才恢复原生文本。
- 输入草稿短延迟同步；路由切换前等待确认并暂时锁定输入。创建记录只在保存成功且文本没有继续变化时清空编辑器。

Base UI 提供按钮、菜单、弹窗、折叠与选区弹层的交互基础。颜色使用原生 `TraceTheme` 提供的 CSS 变量，不依赖现代 Tailwind CSS 功能。卡片布局和记录语义属于应用层。

首版使用渐进加载保留 DOM 文本选择能力。暂未接入 Web 图片粘贴，图片与外部链接应通过原生资源/导航接口处理。
