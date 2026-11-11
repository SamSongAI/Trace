import AppKit
import Carbon
import SwiftUI

/// One small task dialog, not a second settings navigation system.
struct CaptureShortcutView: View {
    @ObservedObject var settings: AppSettings
    let onApply: (KeyboardShortcut) -> Bool
    let onClose: () -> Void
    @State private var recording = false
    @State private var monitor: Any?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("快捷捕获快捷键").font(.headline)
            Button(recording ? "请按下组合键…" : KeyboardShortcut(keyCode: settings.hotKeyCode, modifiers: settings.hotKeyModifiers).displayLabel) {
                stopRecording()
                recording = true
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard recording, event.window === NSApp.keyWindow, event.window?.title == "快捷捕获快捷键" else { return event }
                    if event.keyCode == UInt16(kVK_Escape) { stopRecording(); return nil }
                    let candidate = KeyboardShortcut.from(event: event)
                    guard candidate.hasModifier else { error = "请使用包含 ⌘、⌥ 或 ⌃ 的组合键。"; return nil }
                    guard candidate.modifiers & UInt32(cmdKey | optionKey | controlKey) != 0,
                          candidate != KeyboardShortcut(keyCode: UInt32(kVK_Return), modifiers: UInt32(cmdKey)) else {
                        error = "请使用其他组合键，⌘↵ 用于保存记录。"; return nil
                    }
                    if onApply(candidate) { error = nil; stopRecording() }
                    else { error = "这个快捷键不可用，请换一个。原快捷键仍然保留。" }
                    return nil
                }
            }.frame(maxWidth: .infinity).controlSize(.large)
            if let error { Text(error).font(.caption).foregroundStyle(settings.appTheme.capture.textSecondary) }
            HStack { Spacer(); Button("完成") { stopRecording(); onClose() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 350)
            .background(settings.appTheme.capture.panelBackground)
            .foregroundStyle(settings.appTheme.capture.textPrimary)
            .onDisappear { stopRecording() }
    }
    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil; recording = false
    }
}
