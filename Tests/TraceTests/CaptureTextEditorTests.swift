import AppKit
import SwiftUI
import XCTest
@testable import Trace

final class CaptureTextEditorTests: XCTestCase {
    func testReusedCoordinatorWritesToTheCurrentBinding() {
        var original = "新建草稿"
        var edited = "记录内容"
        let first = Binding<String>(get: { original }, set: { original = $0 })
        let second = Binding<String>(get: { edited }, set: { edited = $0 })
        let coordinator = CaptureTextEditor.Coordinator(text: first, isFocused: .constant(false), onPasteImages: nil)
        coordinator.updateBindings(text: second, isFocused: .constant(false), onPasteImages: nil)
        let view = NSTextView()
        view.string = "修改后的记录"
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: view))
        XCTAssertEqual(original, "新建草稿")
        XCTAssertEqual(edited, "修改后的记录")
    }
    func testTagInsertionIsNotDeferredForAnEmptyMarkedRange() {
        let textView = MarkedTextView()
        textView.simulatedMarkedRange = NSRange(location: 0, length: 0)
        let coordinator = CaptureTextEditor.Coordinator(text: .constant(""), isFocused: .constant(false), onPasteImages: nil)
        coordinator.syncTextViewIfNeeded(textView, with: "#产品")
        XCTAssertEqual(textView.string, "#产品")
    }

    func testNonemptyIMECompositionIsPreservedUntilEditingEnds() {
        let textView = MarkedTextView()
        textView.string = "拼"
        textView.simulatedMarkedRange = NSRange(location: 0, length: 1)
        let coordinator = CaptureTextEditor.Coordinator(text: .constant(""), isFocused: .constant(false), onPasteImages: nil)
        coordinator.syncTextViewIfNeeded(textView, with: "#产品")
        XCTAssertEqual(textView.string, "拼")
        textView.simulatedMarkedRange = NSRange(location: NSNotFound, length: 0)
        coordinator.textDidEndEditing(Notification(name: NSText.didEndEditingNotification, object: textView))
        XCTAssertEqual(textView.string, "#产品")
    }

    func testTagCompletionPlacesTheCaretAfterTheCompletedTag() {
        let textView = MarkedTextView()
        textView.string = "#"
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let coordinator = CaptureTextEditor.Coordinator(text: .constant("#"), isFocused: .constant(false), onPasteImages: nil)
        coordinator.syncTextViewIfNeeded(textView, with: "#产品/体验 ")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: ("#产品/体验 " as NSString).length, length: 0))
    }
}

private final class MarkedTextView: NSTextView {
    var simulatedMarkedRange = NSRange(location: NSNotFound, length: 0)
    override func markedRange() -> NSRange { simulatedMarkedRange }
}
