import AppKit
import SwiftUI

/// Hosts SettingsView in a regular titled window (the app is an accessory, so
/// the window is brought forward explicitly).
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    init(settings: AppSettings, store: Store, updater: Updater) {
        let controller = NSHostingController(rootView: SettingsView(settings: settings, store: store, updater: updater))
        // The window takes the selected tab's size (AppKit keeps its top edge in place),
        // so switching tabs or threshold modes never leaves empty space.
        controller.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: controller)
        window.title = "\(AppInfo.name) Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("AgenticAppleSettings")
        // A frame saved by an older build may carry an older size: keep its
        // place, but size the window to the current content.
        window.setContentSize(controller.view.fittingSize)
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
