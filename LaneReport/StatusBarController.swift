import AppKit
import SwiftUI
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "statusitem")

/// Owns the menu-bar status item + popover.
///
/// macOS 26 gates status items owned by *bundled* apps behind
/// "Allow in the Menu Bar" — and on this machine the grant never takes
/// effect: the item is parked in a phantom slot at the right edge
/// (isVisible=true but never composited). Unbundled processes are NOT
/// gated, so as a fallback the app execs a bare-binary helper
/// (Helper/main.swift → Resources/lane-menubar, copied outside the
/// bundle) that owns the item and relays status/clicks through
/// DistributedNotificationCenter.
@MainActor
final class StatusBarController: NSObject {
    private static let kStatus  = Notification.Name("com.alexbonhomme.lane-report.helper.status")
    private static let kClicked = Notification.Name("com.alexbonhomme.lane-report.helper.clicked")
    private static let kReady   = Notification.Name("com.alexbonhomme.lane-report.helper.ready")
    private static let kQuit    = Notification.Name("com.alexbonhomme.lane-report.helper.quit")

    private var item: NSStatusItem?
    private let popover = NSPopover()
    private let appState: AppState

    // helper mode
    private var helperProc: Process?
    private var anchorWindow: NSWindow?
    private var settingsWindow: NSWindow?

    init(appState: AppState) {
        self.appState = appState
        super.init()

        let board = BoardView(onOpenSettings: { [weak self] in
            self?.showSettingsWindow()
        }).environment(appState)
        let hosting = NSHostingController(rootView: board)
        // Without this the controller measures preferredContentSize
        // once and the popover keeps that stale height forever —
        // content growing past it (more rows, expanded detail) gets
        // clipped with no way to reach it.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.delegate = self

        appState.onStatusChange = { [weak self] status in
            self?.pushStatus(status)
        }

        // Try the bundled item first — if the OS ever honors the allow
        // grant, this is the clean path with zero helper machinery.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "LaneReportStatusItem"
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        self.item = item

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(helperClicked(_:)),
            name: Self.kClicked, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(helperReady),
            name: Self.kReady, object: nil)
        // .transient doesn't always close a UIElement app's popover on
        // Space switch — force-close so the next click re-anchors here.
        NotificationCenter.default.addObserver(
            self, selector: #selector(closePopover),
            name: NSApplication.didResignActiveNotification, object: nil)

        updateBundledIcon(appState.overall)
        log.notice("status item created, isVisible=\(item.isVisible)")

        // Hidden items get parked at the extreme right edge (~23 pt slot
        // under the clock). Check placement shortly after creation.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.checkPlacement()
        }
    }

    /// Cancel helper mode cleanly when the app quits.
    func shutdown() {
        DistributedNotificationCenter.default().postNotificationName(
            Self.kQuit, object: nil, deliverImmediately: true)
        helperProc?.terminate()
        helperProc = nil
    }

    // MARK: - bundled item path

    private func updateBundledIcon(_ status: RunStatus) {
        guard let button = item?.button else { return }
        button.image = Self.renderIcon(status)
        button.image?.isTemplate = false
        button.imagePosition = .imageOnly
    }

    /// Gated items report a window frame that is parked offscreen or at
    /// the extreme right edge under the clock — `isVisible` lies, the
    /// frame doesn't. Anything not clearly inside the usable menu-bar
    /// area counts as hidden.
    private func checkPlacement() {
        guard let item, let f = item.button?.window?.frame else { return }
        let screen = NSScreen.main
        let rightArea = screen?.auxiliaryTopRightArea ?? .zero
        let maxX = screen?.frame.maxX ?? 0
        log.notice("button frame=\(String(describing: f), privacy: .public) rightArea=\(String(describing: rightArea), privacy: .public) maxX=\(maxX)")

        var placed = false
        if !rightArea.isEmpty {
            // usable right-hand strip, minus the ~60pt edge where the OS
            // parks hidden items under the clock
            placed = rightArea.insetBy(dx: 60, dy: 0).intersects(f)
        } else if let screen, !f.isEmpty {
            // no notch data: require being inside the top strip, away
            // from the extreme edge
            placed = f.minY > screen.frame.maxY - 40 && f.minX < maxX - 80
        }
        if placed { return }

        log.notice("item not composited (parked/offscreen) — switching to helper mode")
        NSStatusBar.system.removeStatusItem(item)
        self.item = nil
        spawnHelper()
        pushStatus(appState.overall)
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            guard let button = item?.button else { return }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    // MARK: - helper path

    private func spawnHelper() {
        guard let src = Bundle.main.url(forResource: "lane-menubar", withExtension: nil) else {
            log.error("lane-menubar helper missing from bundle")
            return
        }
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/LaneReport")
        let dst = support.appending(path: "lane-menubar")
        do {
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            // refresh the binary whenever it changed
            if FileManager.default.fileExists(atPath: dst.path) {
                let stale = (try? FileManager.default.contentsEqual(atPath: src.path, andPath: dst.path)) == false
                if stale { try FileManager.default.removeItem(at: dst) }
            }
            if !FileManager.default.fileExists(atPath: dst.path) {
                try FileManager.default.copyItem(at: src, to: dst)
            }
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: dst.path)

            let p = Process()
            p.executableURL = dst
            try p.run()
            helperProc = p
            log.notice("helper spawned pid=\(p.processIdentifier)")
        } catch {
            log.error("helper spawn failed: \(error.localizedDescription)")
        }
    }

    @objc private func helperClicked(_ n: Notification) {
        log.notice("helperClicked received, shown=\(self.popover.isShown)")
        // A popover left "shown" on another Space (Mission Control /
        // three-finger swipe doesn't always resign our active state)
        // must be closed and re-anchored here, not treated as open.
        let onThisSpace = popover.contentViewController?.view.window?.isOnActiveSpace ?? false
        if popover.isShown {
            popover.performClose(nil)
            if onThisSpace { return }
        }
        dismissAnchor()
        // Anchor the popover to an invisible window positioned exactly at
        // the helper item's frame (cross-process anchoring isn't possible).
        var frame = NSRect(x: NSEvent.mouseLocation.x - 12, y: NSEvent.mouseLocation.y,
                           width: 24, height: 22)
        if let xs = n.userInfo?["x"] as? String, let x = Double(xs),
           let ys = n.userInfo?["y"] as? String, let y = Double(ys),
           let ws = n.userInfo?["w"] as? String, let w = Double(ws),
           let hs = n.userInfo?["h"] as? String, let h = Double(hs) {
            frame = NSRect(x: x, y: y, width: w, height: h)
        }
        let anchor = NSWindow(contentRect: frame, styleMask: .borderless,
                              backing: .buffered, defer: false)
        // alphaValue = 0 would make AppKit treat the window as invisible
        // and the popover's positioning falls back to a degenerate origin.
        anchor.alphaValue = 0.01
        anchor.ignoresMouseEvents = true
        anchor.level = .statusBar
        anchor.orderFront(nil)
        anchorWindow = anchor
        log.notice("anchor frame=\(String(describing: anchor.frame), privacy: .public)")

        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: anchor.contentView!.bounds,
                     of: anchor.contentView!, preferredEdge: .minY)
        log.notice("popover win=\(String(describing: self.popover.contentViewController?.view.window?.frame), privacy: .public)")
    }

    /// The helper posts `ready` once its DNC observers are registered —
    /// resend status so the icon doesn't sit neutral until the next poll.
    @objc private func helperReady() {
        pushStatus(appState.overall)
    }

    @objc private func closePopover() {
        if popover.isShown { popover.performClose(nil) }
        dismissAnchor()
    }

    private func dismissAnchor() {
        anchorWindow?.orderOut(nil)
        anchorWindow = nil
    }

    // MARK: - settings window

    /// Owns its own settings window — the SwiftUI `Settings` scene's
    /// `showSettingsWindow:` responder action doesn't fire reliably on
    /// macOS 26 when invoked from hosted popover content.
    private func showSettingsWindow() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let hosting = NSHostingController(
                rootView: SettingsView().environment(appState))
            let w = NSWindow(contentViewController: hosting)
            w.title = "Lane Report Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func pushStatus(_ status: RunStatus) {
        updateBundledIcon(status)
        DistributedNotificationCenter.default().postNotificationName(
            Self.kStatus, object: nil,
            userInfo: ["status": status.rawValue], deliverImmediately: true)
    }

    // MARK: - icon

    /// Hand-drawn status lamp — SF Symbol palette images render blank in
    /// the menu bar on macOS 26, so draw a colored disc + white glyph.
    private static func renderIcon(_ status: RunStatus) -> NSImage {
        let tint: NSColor = switch status {
        case .success: .systemGreen
        case .failure: .systemRed
        case .running, .queued: .systemOrange
        case .cancelled: .systemGray
        case .neutral: .systemGray
        }
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            tint.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()

            NSColor.white.setStroke()
            let glyph = NSBezierPath()
            glyph.lineWidth = 1.6
            glyph.lineCapStyle = .round
            glyph.lineJoinStyle = .round
            let c = rect.width / 2
            switch status {
            case .success: // check mark
                glyph.move(to: NSPoint(x: c - 3.6, y: c + 0.2))
                glyph.line(to: NSPoint(x: c - 1.2, y: c - 2.4))
                glyph.line(to: NSPoint(x: c + 3.8, y: c + 3.2))
            case .failure: // x
                for (dx, dy) in [(-1.0, -1.0), (-1.0, 1.0)] {
                    glyph.move(to: NSPoint(x: c + 3 * dx, y: c + 3 * dy))
                    glyph.line(to: NSPoint(x: c - 3 * dx, y: c - 3 * dy))
                }
            case .running: // two circular arrows — same glyph as board rows
                if let g = Self.symbolGlyph("arrow.triangle.2.circlepath") {
                    let s = g.size
                    g.draw(in: NSRect(x: c - s.width / 2, y: c - s.height / 2, width: s.width, height: s.height))
                }
            case .queued: // spinner arc
                glyph.appendArc(withCenter: NSPoint(x: c, y: c), radius: 3.4, startAngle: 300, endAngle: 210)
            case .cancelled: // diagonal slash
                glyph.move(to: NSPoint(x: c - 3, y: c - 3))
                glyph.line(to: NSPoint(x: c + 3, y: c + 3))
            case .neutral: // dash
                glyph.move(to: NSPoint(x: c - 3, y: c))
                glyph.line(to: NSPoint(x: c + 3, y: c))
            }
            glyph.stroke()
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Renders an SF Symbol to a white bitmap for compositing inside the
    /// disc — palette symbol images can't be set on the button directly
    /// (they render blank in the menu bar on macOS 26).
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

extension StatusBarController: NSPopoverDelegate {
    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            // Skip if the popover was re-shown in the meantime — the
            // anchor would then belong to the new presentation.
            guard !self.popover.isShown else { return }
            self.dismissAnchor()
        }
    }
}
