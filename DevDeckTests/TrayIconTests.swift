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
}