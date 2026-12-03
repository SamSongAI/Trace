import AppKit
import XCTest
@testable import Trace

final class CapturePanelControllerTests: XCTestCase {
    func testTraceRunsAsRegularAppWithDockPresence() {
        XCTAssertEqual(AppDelegate.defaultActivationPolicy, .regular)
    }

    func testDefaultPanelStyleMaskKeepsPanelActivatingAndResizable() {
        let styleMask = CapturePanelController.defaultPanelStyleMask

        XCTAssertTrue(styleMask.contains(.fullSizeContentView))
        XCTAssertTrue(styleMask.contains(.resizable))
        XCTAssertFalse(styleMask.contains(.nonactivatingPanel))
    }

    func testBuiltPanelUsesTransparentBackingForRoundedCorners() throws {
        let suiteName = "TraceTests.CapturePanelControllerTests.\(#function)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        let writer = DailyNoteWriter(settings: settings)
        let controller = CapturePanelController(settings: settings, writer: writer)
        let panel = controller.buildPanel()

        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .clear)
        XCTAssertTrue(panel.hasShadow)
    }

    func testDefaultPanelCollectionBehaviorSupportsCurrentFullScreenSpace() {
        let behavior = CapturePanelController.defaultPanelCollectionBehavior

        // .moveToActiveSpace and .canJoinAllSpaces are mutually exclusive;
        // combining them causes -[NSWindow _validateCollectionBehavior:] to
        // throw an exception on macOS 13+.  We use .moveToActiveSpace so the
        // panel follows the user to their active Space.
        XCTAssertTrue(behavior.contains(.moveToActiveSpace))
        XCTAssertTrue(behavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(behavior.contains(.canJoinAllApplications))
        XCTAssertTrue(behavior.contains(.transient))
        XCTAssertTrue(behavior.contains(.ignoresCycle))
        XCTAssertFalse(behavior.contains(.canJoinAllSpaces),
                       ".canJoinAllSpaces conflicts with .moveToActiveSpace")
    }

    func testSectionGridColumnCountAvoidsOrphanRows() {
        XCTAssertEqual(NoteSection.gridColumnCount(for: 1), 1)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 3), 3)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 4), 4)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 5), 3)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 6), 3)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 8), 4)
        XCTAssertEqual(NoteSection.gridColumnCount(for: 9), 3)
    }
}
