import AppKit
import SwiftUI

private struct ZenModeKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var zenMode: Bool {
        get { self[ZenModeKey.self] }
        set { self[ZenModeKey.self] = newValue }
    }
}

@MainActor
final class ZenMode: NSObject, ObservableObject {
    @Published private(set) var isActive = false
    @Published private(set) var isTransitioning = false
    private weak var window: NSWindow?
    private var restoreWindowed = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnter(_:)), name: NSWindow.didEnterFullScreenNotification, object: nil)
        center.addObserver(self, selector: #selector(didExit(_:)), name: NSWindow.didExitFullScreenNotification, object: nil)
        center.addObserver(self, selector: #selector(didExit(_:)), name: NSWindow.willCloseNotification, object: nil)
    }

    func toggle() {
        guard !isTransitioning, let window = window ?? NSApp.mainWindow, window.attachedSheet == nil else { return }
        if isActive {
            isActive = false
            if restoreWindowed && window.styleMask.contains(.fullScreen) {
                isTransitioning = true
                window.toggleFullScreen(nil)
            } else {
                reset()
            }
        } else {
            self.window = window
            restoreWindowed = !window.styleMask.contains(.fullScreen)
            if restoreWindowed {
                isTransitioning = true
                window.toggleFullScreen(nil)
            } else {
                isActive = true
            }
        }
    }

    @objc private func didEnter(_ notification: Notification) {
        guard let sender = notification.object as? NSWindow, sender === window else { return }
        isTransitioning = false
        isActive = true
    }

    @objc private func didExit(_ notification: Notification) {
        guard let sender = notification.object as? NSWindow, sender === window else { return }
        reset()
    }

    private func reset() {
        isActive = false
        isTransitioning = false
        restoreWindowed = false
        window = nil
    }
}
