import Foundation

/// Centralized localization strings. All UI text reads from `AppSettings.shared.language`.
enum L10n {
    private static func s(_ zh: String, _ ja: String, _ en: String) -> String {
        switch AppSettings.shared.language {
        case .zh: return zh
        case .ja: return ja
        case .en: return en
        }
    }

    // MARK: - Shortcut Names

    static var shortcutPinPanel: String { s("固定面板", "パネルを固定", "Pin Panel") }

    // MARK: - Vault Validation

    static var vaultEmpty: String {
        s("请先选择笔记库文件夹。",
          "ノート保管庫のフォルダを選択してください。",
          "Please select a vault folder first.")
    }
    static var vaultNotExist: String {
        s("笔记库路径不存在，请重新选择。",
          "ノート保管庫のパスが存在しません。再選択してください。",
          "Vault path does not exist. Please select again.")
    }
    static var vaultNotDirectory: String {
        s("笔记库路径必须是文件夹。",
          "ノート保管庫のパスはフォルダである必要があります。",
          "Vault path must be a directory.")
    }
    static var vaultNotWritable: String {
        s("笔记库路径不可写，请检查文件夹权限。",
          "ノート保管庫のパスに書き込めません。フォルダの権限を確認してください。",
          "Vault path is not writable. Check folder permissions.")
    }

    // MARK: - Capture Panel

    static var pinPanelHelp: String {
        s("固定面板，保存后不关闭 (⌘P)",
          "パネルを固定、保存後も閉じない (⌘P)",
          "Pin panel, stay open after save (⌘P)")
    }

    // MARK: - Toast & Alerts

    static var emptyNotSaved: String { s("内容为空，未保存", "内容が空のため保存されませんでした", "Empty content, not saved") }
    static var openSettings: String { s("打开设置", "設定を開く", "Open Settings") }

    // MARK: - Global Hotkey Alert

    static var hotkeyRegistrationFailed: String {
        s("无法注册全局快捷键",
          "グローバルショートカットの登録に失敗しました",
          "Cannot register global hotkey")
    }
    static var hotkeyConflictMessage: String {
        s("当前快捷键可能与其他应用冲突，请前往设置修改快捷键。",
          "現在のショートカットが他のアプリと競合している可能性があります。設定で変更してください。",
          "The current shortcut may conflict with other apps. Go to Settings to change it.")
    }
    static var later: String { s("稍后", "後で", "Later") }

    // MARK: - Writer Errors

    static var vaultNotConfigured: String {
        s("笔记库路径未配置，请点击右上角 ⚙ 进入设置。",
          "ノート保管庫のパスが未設定です。右上の ⚙ をクリックして設定してください。",
          "Vault path not configured. Click the ⚙ icon to open Settings.")
    }
    static var invalidTargetFolder: String {
        s("目标目录必须是笔记库内的相对路径，且不能包含 ..",
          "対象ディレクトリは保管庫内の相対パスで、.. を含むことはできません",
          "Target must be a relative path within the vault and cannot contain ..")
    }
    static var imageVaultNotConfigured: String {
        s("笔记库路径未配置或不可写，无法保存图片。",
          "ノート保管庫のパスが未設定または書き込み不可のため、画像を保存できません。",
          "Vault path not configured or not writable. Cannot save image.")
    }
    static var imageEncodingFailed: String {
        s("图片编码失败，无法写入 PNG 文件。",
          "画像のエンコードに失敗しました。PNG ファイルを書き込めません。",
          "Image encoding failed. Cannot write PNG file.")
    }
    static var imagePastedOne: String {
        s("已粘贴 1 张图片",
          "画像 1 枚を貼り付けました",
          "Pasted 1 image")
    }
    static var imagePastedMultiple: String {
        s("已粘贴 %d 张图片",
          "画像 %d 枚を貼り付けました",
          "Pasted %d images")
    }
    static var imagePasteFailed: String {
        s("图片粘贴失败",
          "画像の貼り付けに失敗しました",
          "Image paste failed")
    }

    // MARK: - Theme Descriptions

    static var themeLightSummary: String {
        s("参考 Obsidian Light 的灰白底色和紫色强调，更干净、更通用。",
          "Obsidian Light にインスパイアされたグレースケールとパープルアクセント。",
          "Clean grayscale with purple accent, inspired by Obsidian Light.")
    }
    static var themeDarkSummary: String {
        s("黑白灰夜间主题，保留足够对比度，避免紫色品牌偏移。",
          "十分なコントラストを保つダークテーマ。",
          "Dark theme with strong contrast, no purple brand shift.")
    }
    static var themePaperSummary: String {
        s("纸张米白与墨黑正文，适合长时间阅读、整理和静态编辑。",
          "紙のアイボリーとインクブラックの本文。長時間の読書と編集に最適。",
          "Paper white with ink-black text, ideal for long reading and editing.")
    }
    static var themeDuneSummary: String {
        s("燕麦底与陶土橙强调，整体更暖、更柔和，也更有材料感。",
          "オートミールの背景と陶土オレンジのアクセント。温かみのある質感。",
          "Oat background with clay-orange accent, warm and tactile.")
    }
}
