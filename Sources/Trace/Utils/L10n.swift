import Foundation

/// Centralized localization strings. All UI text reads from `AppSettings.shared.language`.
/// Views that observe `AppSettings` will automatically refresh when language changes.
enum L10n {
    private static func s(_ zh: String, _ ja: String, _ en: String) -> String {
        switch AppSettings.shared.language {
        case .zh: return zh
        case .ja: return ja
        case .en: return en
        }
    }

    // MARK: - Settings Labels

    static var dateChineseWeekday: String { s("中文日期与星期", "中国語の日付と曜日", "Chinese Date and Weekday") }
    static var dateChinese: String { s("中文日期", "中国語の日付", "Chinese Date") }
    static var dateNumeric: String { s("数字日期", "数字の日付", "Numeric Date") }
    static var dateNumericWeekday: String { s("数字日期与星期", "数字の日付と曜日", "Numeric Date and Weekday") }
    static var dateFolderHierarchy: String { s("按年月分文件夹", "年・月別フォルダ", "Year and Month Folders") }

    // MARK: - Shortcut Names

    static var shortcutPinPanel: String { s("固定面板", "パネルを固定", "Pin Panel") }

    // MARK: - Shortcut Recorder

    static func shortcutConflict(with name: String) -> String {
        s("与「\(name)」冲突",
          "「\(name)」と競合しています",
          "Conflicts with \"\(name)\"")
    }

    // MARK: - Write Mode

    static var writeModeDailyTitle: String { s("日记", "デイリー", "Daily") }
    static var writeModeDailyDestination: String { s("追加到当天日记", "今日のデイリーに追加", "Append to today's daily") }
    static var writeModeDailySummary: String {
        s("追加到当天的日记文件，适合快速收集和后续整理。",
          "今日のデイリーファイルに追加。素早いメモや後での整理に最適。",
          "Append to today's daily file. Great for quick capture and later review.")
    }
    static var writeModeDailyTarget: String {
        s("按模块追加到当天日记，底部保留自定义模块切换。",
          "セクションごとに今日のデイリーに追加。下部でセクション切替可能。",
          "Append by section to today's daily note, with section switching at bottom.")
    }

    // MARK: - Thread Mode

    static var writeModeDailyCompact: String { s("Note", "Note", "Note") }
    static var writeModeThreadTitle: String { s("线程", "スレッド", "Thread") }
    static var writeModeThreadCompact: String { s("Thread", "Thread", "Thread") }
    static var writeModeThreadDestination: String { s("追加到线程", "スレッドに追加", "Append to thread") }
    static var writeModeThreadSummary: String {
        s("按主题追加到对应线程文件，适合连续追踪同一话题。",
          "テーマごとに対応するスレッドファイルに追加。同じトピックの継続的なトラッキングに最適。",
          "Append to corresponding thread file by topic. Great for continuous tracking of the same topic.")
    }
    static var writeModeThreadTarget: String {
        s("按主题追加到对应线程文件，方便连续追踪。",
          "テーマごとに対応するスレッドファイルに追加。継続的なトラッキングに最適。",
          "Append to corresponding thread file by topic for continuous tracking.")
    }

    // MARK: - Agent Mode

    static var writeModeAgentCompact: String { s("Agent", "Agent", "Agent") }

    // MARK: - Entry Theme Presets

    static var entryCodeBlock: String { s("代码块", "コードブロック", "Code Block") }
    static var entryPlainText: String { s("普通文本（推荐）", "テキスト（推奨）", "Plain Text (Recommended)") }
    static var entryQuote: String { s("引用", "引用", "Quote") }
    static var entryPlainTextHint: String {
        s("直接保存文字、链接和图片，并附上保存时间。适合日常记录。",
          "テキスト・リンク・画像を保存時刻とともに保存。日常のメモに適しています。",
          "Save text, links and images with a timestamp. Good for everyday notes.")
    }
    static var entryQuoteHint: String {
        s("用引用块区分每条记录，链接和图片仍可正常显示。",
          "引用ブロックでノートを区別。リンクや画像も表示できます。",
          "Separate notes with quote blocks. Links and images still display normally.")
    }
    static var entryCodeBlockHint: String {
        s("保留原始排版；链接和图片会以文本显示。",
          "元の書式を保持。リンクや画像はテキストとして表示されます。",
          "Keep the original spacing. Links and images display as text.")
    }

    // MARK: - Separator Styles

    static var separatorNone: String { s("仅空行", "空行のみ", "Empty lines only") }
    static var separatorHorizontalRule: String { s("--- 分割线", "--- 区切り線", "--- divider") }
    static var separatorAsteriskRule: String { s("*** 分割线", "*** 区切り線", "*** divider") }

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

    static func captureDestination(_ name: String) -> String {
        s("追加到「\(name)」", "「\(name)」に追加", "Append to \"\(name)\"")
    }
    static func captureModeHelp(_ shortcut: String) -> String {
        s("切换 Note / Thread（\(shortcut)）", "Note / Thread を切り替え（\(shortcut)）", "Switch Note / Thread (\(shortcut))")
    }
    static func captureSaveHelp(_ shortcut: String) -> String {
        s("保存到下方所示文件（\(shortcut)）", "表示中のファイルに保存（\(shortcut)）", "Save to the shown file (\(shortcut))")
    }
    static var pinPanelHelp: String {
        s("固定面板，保存后不关闭 (⌘P)",
          "パネルを固定、保存後も閉じない (⌘P)",
          "Pin panel, stay open after save (⌘P)")
    }

    // MARK: - Toast & Alerts

    static var emptyNotSaved: String { s("内容为空，未保存", "内容が空のため保存されませんでした", "Empty content, not saved") }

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
