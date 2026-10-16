import AppKit
import SwiftUI
import XCTest
@testable import Trace

final class CaptureTextEditorTests: XCTestCase {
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
