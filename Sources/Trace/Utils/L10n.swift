import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"

    static let defaultValue: AppLanguage = .zhHans

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Centralized bilingual UI strings (Simplified Chinese & English).
enum L10n {
    static func pick(_ language: AppLanguage, zh: String, en: String) -> String {
        switch language {
        case .zhHans: return zh
        case .en: return en
        }
    }

    private static var current: AppLanguage {
        AppSettings.shared.languageSnapshot()
    }

    // MARK: - Vault Validation

    static func vaultEmpty(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "请先选择笔记库文件夹。", en: "Please select a notes folder first.")
    }

    static func vaultNotExist(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "笔记库路径不存在，请重新选择。", en: "The selected folder does not exist. Please choose again.")
    }

    static func vaultNotDirectory(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "笔记库路径必须是文件夹。", en: "The notes path must be a folder.")
    }

    static func vaultNotWritable(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "笔记库路径不可写，请检查文件夹权限。", en: "The notes folder is not writable. Check folder permissions.")
    }

    // MARK: - Capture Panel

    static func capturePlaceholder(_ lang: AppLanguage) -> String {
        pick(lang, zh: "记下此刻的想法…", en: "Write down what's on your mind…")
    }

    static func openTimelineHelp(_ lang: AppLanguage) -> String {
        pick(lang, zh: "打开时间链（⌘O）", en: "Open Timeline (⌘O)")
    }

    static func openTimelineLabel(_ lang: AppLanguage) -> String {
        pick(lang, zh: "打开时间链", en: "Open Timeline")
    }

    static func pinPanelHelp(_ lang: AppLanguage) -> String {
        pick(lang, zh: "固定面板，保存后不关闭（⌘P）", en: "Pin panel to stay open after saving (⌘P)")
    }

    static func shortcutPinPanel(_ lang: AppLanguage) -> String {
        pick(lang, zh: "固定面板", en: "Pin Panel")
    }

    static func settingsHelp(_ lang: AppLanguage) -> String {
        pick(lang, zh: "设置（⌘,）", en: "Settings (⌘,)")
    }

    static func closeCaptureHelp(_ lang: AppLanguage) -> String {
        pick(lang, zh: "收起，保留草稿（Esc）", en: "Dismiss and keep draft (Esc)")
    }

    static func closeCaptureLabel(_ lang: AppLanguage) -> String {
        pick(lang, zh: "收起快捷捕获", en: "Dismiss Capture Panel")
    }

    static func switchToSectionLabel(_ title: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "切换到分区 \(title)", en: "Switch to section \(title)")
    }

    // MARK: - Toast & Alerts

    static func emptyNotSaved(_ lang: AppLanguage) -> String {
        pick(lang, zh: "内容为空，未保存", en: "Empty note was not saved")
    }

    static func savedToSection(_ title: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "已保存到「\(title)」", en: "Saved to \"\(title)\"")
    }

    static func recalledLastEntry(_ lang: AppLanguage) -> String {
        pick(lang, zh: "已回填上一条记录", en: "Restored previous entry")
    }

    static func openSettings(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "打开设置", en: "Open Settings")
    }

    static func hotkeyRegistrationFailed(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "无法注册全局快捷键", en: "Unable to Register Global Shortcut")
    }

    static func hotkeyConflictMessage(_ lang: AppLanguage = current) -> String {
        pick(
            lang,
            zh: "当前快捷键可能与其他应用冲突，请前往设置修改快捷键。",
            en: "The current shortcut may conflict with another app. Please change it in Settings."
        )
    }

    static func later(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "稍后", en: "Later")
    }

    static func cannotOpenTimeline(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "无法打开本地时间链", en: "Unable to Open Timeline")
    }

    static func ok(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "好", en: "OK")
    }

    // MARK: - Writer & Image Errors

    static func vaultNotConfigured(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "笔记库路径未配置，请点击右上角 ⚙ 进入设置。", en: "Notes folder not configured. Click ⚙ in the top-right to open Settings.")
    }

    static func invalidTargetFolder(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "目标目录必须是笔记库内的相对路径，且不能包含 ..", en: "Target folder must be a relative path inside your notes folder without '..'")
    }

    static func unclosedCodeFence(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "文档末尾的代码块尚未关闭，请先在 Markdown 文件中补全后再保存。", en: "Unclosed code block at end of file. Please close the Markdown fence before saving.")
    }

    static func imageVaultNotConfigured(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "笔记库路径未配置或不可写，无法保存图片。", en: "Notes folder is not configured or writable; unable to save image.")
    }

    static func imageEncodingFailed(_ lang: AppLanguage = current) -> String {
        pick(lang, zh: "图片编码失败，无法写入 PNG 文件。", en: "Failed to encode image as PNG.")
    }

    static func imagePastedOne(_ lang: AppLanguage) -> String {
        pick(lang, zh: "已粘贴 1 张图片", en: "Pasted 1 image")
    }

    static func imagePastedMultiple(_ count: Int, _ lang: AppLanguage) -> String {
        pick(lang, zh: "已粘贴 \(count) 张图片", en: "Pasted \(count) images")
    }

    static func imagePasteFailed(_ lang: AppLanguage) -> String {
        pick(lang, zh: "图片粘贴失败", en: "Failed to paste image")
    }

    // MARK: - Menus

    static func menuAbout(_ appName: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "关于 \(appName)", en: "About \(appName)")
    }

    static func menuSettings(_ lang: AppLanguage) -> String {
        pick(lang, zh: "设置…", en: "Settings…")
    }

    static func menuHide(_ appName: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "隐藏 \(appName)", en: "Hide \(appName)")
    }

    static func menuHideOthers(_ lang: AppLanguage) -> String {
        pick(lang, zh: "隐藏其他", en: "Hide Others")
    }

    static func menuShowAll(_ lang: AppLanguage) -> String {
        pick(lang, zh: "全部显示", en: "Show All")
    }

    static func menuQuit(_ appName: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "退出 \(appName)", en: "Quit \(appName)")
    }

    static func menuFile(_ lang: AppLanguage) -> String {
        pick(lang, zh: "文件", en: "File")
    }

    static func menuQuickCapture(_ lang: AppLanguage) -> String {
        pick(lang, zh: "快速捕获", en: "Quick Capture")
    }

    static func menuQuickCaptureWithShortcut(_ shortcut: String, _ lang: AppLanguage) -> String {
        pick(lang, zh: "快速捕获  (\(shortcut))", en: "Quick Capture  (\(shortcut))")
    }

    static func menuOpenTodayNote(_ lang: AppLanguage) -> String {
        pick(lang, zh: "打开今日日记", en: "Open Today's Note")
    }

    static func menuOpenTimeline(_ lang: AppLanguage) -> String {
        pick(lang, zh: "打开时间链", en: "Open Timeline")
    }

    static func menuCloseWindow(_ lang: AppLanguage) -> String {
        pick(lang, zh: "关闭窗口", en: "Close Window")
    }

    static func menuEdit(_ lang: AppLanguage) -> String {
        pick(lang, zh: "编辑", en: "Edit")
    }

    static func menuUndo(_ lang: AppLanguage) -> String {
        pick(lang, zh: "撤销", en: "Undo")
    }

    static func menuRedo(_ lang: AppLanguage) -> String {
        pick(lang, zh: "重做", en: "Redo")
    }

    static func menuCut(_ lang: AppLanguage) -> String {
        pick(lang, zh: "剪切", en: "Cut")
    }

    static func menuCopy(_ lang: AppLanguage) -> String {
        pick(lang, zh: "拷贝", en: "Copy")
    }

    static func menuPaste(_ lang: AppLanguage) -> String {
        pick(lang, zh: "粘贴", en: "Paste")
    }

    static func menuSelectAll(_ lang: AppLanguage) -> String {
        pick(lang, zh: "全选", en: "Select All")
    }

    static func settingsWindowTitle(_ lang: AppLanguage) -> String {
        pick(lang, zh: "Trace 设置", en: "Trace Settings")
    }

    // MARK: - Theme Names & Descriptions

    static func themeLightTitle(_ lang: AppLanguage) -> String {
        pick(lang, zh: "纯白", en: "Pure")
    }

    static func themePaperTitle(_ lang: AppLanguage) -> String {
        pick(lang, zh: "暖纸", en: "Paper")
    }

    static func themeDarkTitle(_ lang: AppLanguage) -> String {
        pick(lang, zh: "炭黑", en: "Carbon")
    }

    static func themeLightSummary(_ lang: AppLanguage) -> String {
        pick(lang, zh: "通透纯白底板配深灰墨色，清爽现代、干净克制。", en: "Crisp pure white card with clean dark slate ink.")
    }

    static func themePaperSummary(_ lang: AppLanguage) -> String {
        pick(lang, zh: "温润米白纸感配墨黑字色，像随手写在便签纸上。", en: "Warm ivory paper with rich ink, made for writing.")
    }

    static func themeDarkSummary(_ lang: AppLanguage) -> String {
        pick(lang, zh: "柔和深炭灰底配暖白字色，夜间记录安静不刺眼。", en: "Soft dark graphite with warm light text for night use.")
    }
}
