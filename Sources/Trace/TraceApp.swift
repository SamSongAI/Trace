import SwiftUI

@main
struct TraceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(settings: appDelegate.settings, navigation: appDelegate.settingsNavigation)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("快速捕获") {
                    appDelegate.showCapturePanel()
                }
                .keyboardShortcut("n")
                Button("打开主窗口") {
                    appDelegate.showLibraryWindow()
                }
                .keyboardShortcut("0")
            }

            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    appDelegate.showSettingsWindow()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
