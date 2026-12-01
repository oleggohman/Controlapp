import AppKit
import SwiftUI

/// Holds the `NSWindow` that hosts a view, so the view can close it.
/// A window-style `MenuBarExtra` panel is not dismissed by `@Environment(\.dismiss)`.
@MainActor
public final class WindowHandle {
    public private(set) weak var window: NSWindow?

    public init() {}

    func set(_ window: NSWindow?) {
        self.window = window
    }

    /// Closes the hosting window; does nothing before the view reached a window (or in a snapshot).
    public func close() {
        window?.close()
    }
}

/// Invisible background that reports its hosting window to a `WindowHandle`.
public struct WindowAccessor: NSViewRepresentable {
    private let handle: WindowHandle

    public init(handle: WindowHandle) {
        self.handle = handle
    }

    public func makeNSView(context: Context) -> WindowReportingView {
        let view = WindowReportingView()
        view.handle = handle
        return view
    }

    public func updateNSView(_ nsView: WindowReportingView, context: Context) {
        nsView.handle = handle
        handle.set(nsView.window)
    }

    /// Reports the window as soon as the view is attached (and clears it when detached).
    public final class WindowReportingView: NSView {
        weak var handle: WindowHandle?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = window
            // Hop to the main actor: the view hierarchy callbacks are not isolated.
            MainActor.assumeIsolated { handle?.set(window) }
        }
    }
}
