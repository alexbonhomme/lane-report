import AppKit
import SwiftUI
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "statusitem")

/// Owns the menu-bar status item + popover. Replaces SwiftUI's MenuBarExtra,
/// which on macOS 26 produces a blank/hidden status item and lets the app
/// terminate itself. Manual NSStatusItem gives deterministic rendering and
/// a stable autosaveName for Control Center.
@MainActor
final class StatusBarController: NSObject {
    private let item: NSStatusItem
    private let popover = NSPopover()
    private let appState: AppState

    init(appState: AppState) {
        self.appState = appState
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "LaneReportStatusItem"
        super.init()

        item.button?.target = self
        item.button?.action = #selector(togglePopover)

        let board = BoardView().environment(appState)
        popover.contentViewController = NSHostingController(rootView: board)
        popover.behavior = .transient

        appState.onStatusChange = { [weak self] status in
            self?.updateIcon(status)
        }
        updateIcon(appState.overall)
        log.notice("status item created, isVisible=\(self.item.isVisible)")
    }

    private func updateIcon(_ status: RunStatus) {
        let (symbol, tint): (String, NSColor) = switch status {
        case .success: ("checkmark.circle.fill", .systemGreen)
        case .failure: ("xmark.octagon.fill", .systemRed)
        case .running, .queued: ("arrow.triangle.2.circlepath.circle.fill", .systemOrange)
        case .cancelled: ("slash.circle.fill", .systemGray)
        case .neutral: ("minus.circle.fill", .systemGray)
        }
        guard let button = item.button else { return }
        let config = NSImage.SymbolConfiguration(paletteColors: [.white, tint])
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Lane Report")?
            .withSymbolConfiguration(config)
        button.image?.isTemplate = false
        log.notice("icon updated: \(symbol), isVisible=\(self.item.isVisible)")
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            guard let button = item.button else { return }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}
