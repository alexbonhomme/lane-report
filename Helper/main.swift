import AppKit
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report.helper", category: "helper")

// Bare-binary menu-bar item for Lane Report.
//
// macOS 26 gates status items owned by *bundled* apps behind
// "Allow in the Menu Bar" — ours never renders even when allowed.
// Unbundled processes bypass the gate entirely (verified: a bare
// adhoc binary shows immediately). This helper owns the NSStatusItem;
// the real app pushes status via DistributedNotificationCenter and
// receives clicks back the same way. It must be exec'd from OUTSIDE
// the .app wrapper (Bundle.main would otherwise resolve the bundle id
// and the item would be gated again).
//
// Compiled by scripts/build_helper.sh — NOT part of the app target.

private let kPrefix = "com.alexbonhomme.lane-report.helper."
private let kStatus  = Notification.Name(kPrefix + "status")   // app → helper, userInfo["status"]
private let kClicked = Notification.Name(kPrefix + "clicked")  // helper → app, userInfo = item frame
private let kReady   = Notification.Name(kPrefix + "ready")    // helper → app
private let kQuit    = Notification.Name(kPrefix + "quit")     // app → helper

final class MenuBarHelper: NSObject {
    private let item: NSStatusItem
    private var status = "neutral"
    private var parentPid: pid_t = 0
    private var parentTimer: Timer?

    override init() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        item.button?.target = self
        item.button?.action = #selector(clicked)
        render()

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(setStatus(_:)), name: kStatus, object: nil)
        dnc.addObserver(self, selector: #selector(quitNow), name: kQuit, object: nil)
        dnc.postNotificationName(kReady, object: nil, deliverImmediately: true)

        // Self-destruct when the parent app is gone (orphan guard).
        parentPid = getppid()
        parentTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.parentPid > 1 && kill(self.parentPid, 0) != 0 { NSApp.terminate(nil) }
        }
    }

    @objc private func clicked() {
        var info: [String: String] = [:]
        if let f = item.button?.window?.frame {
            info = ["x": "\(f.minX)", "y": "\(f.minY)", "w": "\(f.width)", "h": "\(f.height)"]
        }
        log.notice("clicked frame=\(String(describing: self.item.button?.window?.frame), privacy: .public)")
        // deliverImmediately — queued posts can coalesce/drop while the
        // app's runloop is in event-tracking (scroll, popover, etc.)
        DistributedNotificationCenter.default().postNotificationName(
            kClicked, object: nil, userInfo: info, deliverImmediately: true)
    }

    @objc private func setStatus(_ n: Notification) {
        guard let s = n.userInfo?["status"] as? String else { return }
        status = s
        render()
    }

    @objc private func quitNow() { NSApp.terminate(nil) }

    /// Same hand-drawn lamp as the app's StatusBarController.renderIcon —
    /// duplicated because the helper is compiled standalone.
    private func render() {
        let tint: NSColor = switch status {
        case "success": .systemGreen
        case "failure": .systemRed
        case "running", "queued": .systemOrange
        default: .systemGray
        }
        let st = status
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            tint.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            NSColor.white.setStroke()
            let glyph = NSBezierPath()
            glyph.lineWidth = 1.6
            glyph.lineCapStyle = .round
            glyph.lineJoinStyle = .round
            let c = rect.width / 2
            switch st {
            case "success":
                glyph.move(to: NSPoint(x: c - 3.6, y: c + 0.2))
                glyph.line(to: NSPoint(x: c - 1.2, y: c - 2.4))
                glyph.line(to: NSPoint(x: c + 3.8, y: c + 3.2))
            case "failure":
                for (dx, dy) in [(-1.0, -1.0), (-1.0, 1.0)] {
                    glyph.move(to: NSPoint(x: c + 3 * dx, y: c + 3 * dy))
                    glyph.line(to: NSPoint(x: c - 3 * dx, y: c - 3 * dy))
                }
            case "running":
                if let g = Self.symbolGlyph("arrow.triangle.2.circlepath") {
                    let s = g.size
                    g.draw(in: NSRect(x: c - s.width / 2, y: c - s.height / 2, width: s.width, height: s.height))
                }
            case "queued":
                glyph.appendArc(withCenter: NSPoint(x: c, y: c), radius: 3.4, startAngle: 300, endAngle: 210)
            case "cancelled":
                glyph.move(to: NSPoint(x: c - 3, y: c - 3))
                glyph.line(to: NSPoint(x: c + 3, y: c + 3))
            default:
                glyph.move(to: NSPoint(x: c - 3, y: c))
                glyph.line(to: NSPoint(x: c + 3, y: c))
            }
            glyph.stroke()
            return true
        }
        img.isTemplate = false
        item.button?.image = img
        item.button?.imagePosition = .imageOnly
    }

    /// Same as StatusBarController.symbolGlyph — renders an SF Symbol to
    /// a white bitmap for compositing inside the disc. Duplicated here
    /// because the helper is compiled standalone.
    private static func symbolGlyph(_ name: String) -> NSImage? {
        guard let sym = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10.5, weight: .semibold)) else { return nil }
        return NSImage(size: sym.size, flipped: false) { r in
            sym.draw(in: r)
            NSColor.white.setFill()
            r.fill(using: .sourceIn)
            return true
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// Global binding — the helper must outlive app.run() since the button's
// target is a weak reference.
let helper = MenuBarHelper()
_ = helper
app.run()
