import AppKit

/// Menu bar icon: a mini "control panel" (console frame + horizontal faders).
/// Drawn in code → crisp at any size; `isTemplate` → adapts to light/dark menu bar appearance.
enum TrayIcon {
    /// Glyph side in points. The proxy ⇄ overlay is pinned to this box's bottom-left corner.
    static let glyphSize: CGFloat = 18

    static func image() -> NSImage {
        let size = NSSize(width: glyphSize, height: glyphSize)
        let image = NSImage(size: size, flipped: false) { rect in
            let body = rect.insetBy(dx: 1.5, dy: 1.5)

            // Console frame.
            let frame = NSBezierPath(roundedRect: body, xRadius: 3, yRadius: 3)
            frame.lineWidth = 1.2
            NSColor.black.setStroke()
            frame.stroke()

            // Three faders: track + knob at different positions.
            let faders: [(y: CGFloat, x: CGFloat)] = [(0.72, 0.62), (0.50, 0.32), (0.28, 0.50)]
            let trackLeft = body.minX + 3
            let trackRight = body.maxX - 3
            let knob = NSSize(width: 3, height: 2.4)

            for fader in faders {
                let y = body.minY + body.height * fader.y

                let track = NSBezierPath()
                track.move(to: NSPoint(x: trackLeft, y: y))
                track.line(to: NSPoint(x: trackRight, y: y))
                track.lineWidth = 0.8
                NSColor.black.withAlphaComponent(0.5).setStroke()
                track.stroke()

                let knobX = trackLeft + (trackRight - trackLeft) * fader.x - knob.width / 2
                let knobRect = NSRect(x: knobX, y: y - knob.height / 2, width: knob.width, height: knob.height)
                let knobPath = NSBezierPath(roundedRect: knobRect, xRadius: 0.8, yRadius: 0.8)
                NSColor.black.setFill()
                knobPath.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The ⇄ overlay's state, derived from the active proxy — a pure mapping so the
    /// controller's view juggling stays trivial and testable.
    enum ProxyIndicatorState: Equatable {
        /// No proxy selected — the overlay is hidden.
        case hidden
        /// Selected and live — full strength.
        case live
        /// Selected but down — dimmed: "selected but down" is a state worth seeing,
        /// unlike "no proxy at all".
        case dim
    }

    /// nil (no active proxy) → hidden; live → full strength; selected but down → dimmed.
    static func proxyIndicatorState(isLive: Bool?) -> ProxyIndicatorState {
        guard let isLive else { return .hidden }
        return isLive ? .live : .dim
    }

    /// Apply an indicator state to the overlay view — the tray's whole view juggling, extracted
    /// so the wiring (tint included) is testable without a status item.
    static func applyProxyIndicator(_ state: ProxyIndicatorState, to view: NSImageView) {
        switch state {
        case .hidden:
            view.isHidden = true
            view.alphaValue = 0
        case .live:
            view.isHidden = false
            view.alphaValue = 1
        case .dim:
            view.isHidden = false
            view.alphaValue = 0.4
        }
        // A template image is a mask — the color comes from the HOST, and unlike NSButton a
        // plain NSImageView does not tint it on its own. .labelColor is dynamic, so the ⇄
        // follows the menu bar appearance (light/dark) like the glyph under it.
        view.contentTintColor = .labelColor
    }

    /// Mini "traffic goes through a middleman" glyph: two opposing horizontal arrows (⇄).
    /// Drawn in code like the main glyph → crisp at 9 pt, where a font-drawn character turns
    /// to mush. Template — but a template is only a MASK: the actual color comes from the
    /// hosting view's `contentTintColor` (the MenuBarController's image view sets `.labelColor`),
    /// which is what makes it follow the menu bar appearance. An NSImageView does not tint a
    /// template automatically the way an NSButton does.
    static func proxyGlyph() -> NSImage {
        let size = NSSize(width: 9, height: 9)
        let image = NSImage(size: size, flipped: false) { rect in
            let line: CGFloat = 1
            // Arrowheads are tiny filled triangles; the shafts stop short of them.
            let head: CGFloat = 2.6
            let shaftInset = head - line / 2

            NSColor.black.setFill()
            NSColor.black.setStroke()

            // Top arrow → (right): shaft + head at the right edge.
            let topY = rect.maxY - 2.5
            let topShaft = NSBezierPath()
            topShaft.move(to: NSPoint(x: rect.minX, y: topY))
            topShaft.line(to: NSPoint(x: rect.maxX - shaftInset, y: topY))
            topShaft.lineWidth = line
            topShaft.stroke()
            let topHead = NSBezierPath()
            topHead.move(to: NSPoint(x: rect.maxX, y: topY))
            topHead.line(to: NSPoint(x: rect.maxX - head, y: topY + head / 2))
            topHead.line(to: NSPoint(x: rect.maxX - head, y: topY - head / 2))
            topHead.close()
            topHead.fill()

            // Bottom arrow ← (left): mirrored.
            let bottomY = rect.minY + 2.5
            let bottomShaft = NSBezierPath()
            bottomShaft.move(to: NSPoint(x: rect.maxX, y: bottomY))
            bottomShaft.line(to: NSPoint(x: rect.minX + shaftInset, y: bottomY))
            bottomShaft.lineWidth = line
            bottomShaft.stroke()
            let bottomHead = NSBezierPath()
            bottomHead.move(to: NSPoint(x: rect.minX, y: bottomY))
            bottomHead.line(to: NSPoint(x: rect.minX + head, y: bottomY + head / 2))
            bottomHead.line(to: NSPoint(x: rect.minX + head, y: bottomY - head / 2))
            bottomHead.close()
            bottomHead.fill()

            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Proxy"
        return image
    }
}
