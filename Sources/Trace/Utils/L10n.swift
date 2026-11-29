import Foundation

/// Centralized UI strings in Chinese.
enum L10n {
    // MARK: - Shortcut Names

    static let shortcutPinPanel = "固定面板"

    // MARK: - Vault Validation

    static let vaultEmpty = "请先选择笔记库文件夹。"
    static let vaultNotExist = "笔记库路径不存在，请重新选择。"
    static let vaultNotDirectory = "笔记库路径必须是文件夹。"
    static let vaultNotWritable = "笔记库路径不可写，请检查文件夹权限。"

    // MARK: - Capture Panel

    static let pinPanelHelp = "固定面板，保存后不关闭 (⌘P)"

    // MARK: - Toast & Alerts

    static let emptyNotSaved = "内容为空，未保存"
    static let openSettings = "打开设置"

    // MARK: - Global Hotkey Alert

    static let hotkeyRegistrationFailed = "无法注册全局快捷键"
    static let hotkeyConflictMessage = "当前快捷键可能与其他应用冲突，请前往设置修改快捷键。"
    static let later = "稍后"

    // MARK: - Writer Errors

    static let vaultNotConfigured = "笔记库路径未配置，请点击右上角 ⚙ 进入设置。"
    static let invalidTargetFolder = "目标目录必须是笔记库内的相对路径，且不能包含 .."
    static let imageVaultNotConfigured = "笔记库路径未配置或不可写，无法保存图片。"
    static let imageEncodingFailed = "图片编码失败，无法写入 PNG 文件。"
    static let imagePastedOne = "已粘贴 1 张图片"
    static let imagePastedMultiple = "已粘贴 %d 张图片"
    static let imagePasteFailed = "图片粘贴失败"

    // MARK: - Theme Descriptions

    static let themeLightSummary = "参考 Obsidian Light 的灰白底色和紫色强调，更干净、更通用。"
    static let themeDarkSummary = "黑白灰夜间主题，保留足够对比度，避免紫色品牌偏移。"
    static let themePaperSummary = "纸张米白与墨黑正文，适合长时间阅读、整理和静态编辑。"
    static let themeDuneSummary = "燕麦底与陶土橙强调，整体更暖、更柔和，也更有材料感。"
}
