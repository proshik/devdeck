import XCTest
@testable import DevDeck

final class TrayIconTests: XCTestCase {
    func testAccessibilityNamesTheEngineAndItsState() {
        XCTAssertEqual(L10n.trayAccessibility(engineName: nil, running: false), "DevDeck")
        XCTAssertTrue(L10n.trayAccessibility(engineName: "colima", running: true).contains("colima"))
        XCTAssertNotEqual(L10n.trayAccessibility(engineName: "colima", running: true),
                          L10n.trayAccessibility(engineName: "colima", running: false))
    }

    func testProxyIndicatorStateMapping() {
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: nil), .hidden)
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: true), .live)
        XCTAssertEqual(TrayIcon.proxyIndicatorState(isLive: false), .dim)
    }

    func testProxyGlyphIsTemplate() {
        XCTAssertTrue(TrayIcon.proxyGlyph().isTemplate,
                      "template → the host view's tint follows the menu bar appearance")
    }

    func testProxyIndicatorApplicationDrivesTheOverlayView() {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 9, height: 9))

        TrayIcon.applyProxyIndicator(.hidden, to: view)
        XCTAssertTrue(view.isHidden)
        XCTAssertEqual(view.alphaValue, 0)

        TrayIcon.applyProxyIndicator(.live, to: view)
        XCTAssertFalse(view.isHidden)
        XCTAssertEqual(view.alphaValue, 1)

        TrayIcon.applyProxyIndicator(.dim, to: view)
        XCTAssertFalse(view.isHidden)
        XCTAssertEqual(view.alphaValue, 0.4, accuracy: 0.001)

        XCTAssertEqual(view.contentTintColor, .labelColor,
                       "the tint is part of the wiring — without it a template ⇄ stays black")
    }
}