import AppKit
import SwiftUI

/// Holds the sidebar at one width, whatever happens to the window: SwiftUI's `navigationSplitViewColumnWidth` alone
/// lets AppKit lay the column out narrower (on the first launch, with a sheet over the window, after a resize). Put it
/// in the sidebar's content: it finds the split view item the sidebar lives in and pins its thickness both ways. Hidden, the
/// sidebar is left alone.
struct SidebarWidthLock: NSViewRepresentable {
    /// The one width the sidebar has (KPSidebar's column width).
    static let width: CGFloat = 220

    func makeNSView(context: Context) -> NSView {
        Anchor()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? Anchor)?.lock()
    }

    private final class Anchor: NSView {
        private var observers: [NSObjectProtocol] = []
        private var wasHidden = false
        /// Sliding back in: its width is its own until then.
        private var slidesUntil = Date.distantPast
        private static let slide: TimeInterval = 0.6

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            // Again on every change of the window's size or of the sheet over it: AppKit may lay the columns out anew.
            observers = [NSWindow.didResizeNotification, NSWindow.didEndSheetNotification, NSWindow.didBecomeKeyNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.lock() }
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.lock()
            }
        }

        override func layout() {
            super.layout()
            lock()
        }

        /// The split view controller whose first item holds this view.
        private var splitController: NSSplitViewController? {
            var view: NSView? = superview
            while let current = view {
                if let split = current as? NSSplitView, let controller = split.delegate as? NSSplitViewController {
                    return controller
                }
                view = current.superview
            }
            return nil
        }

        func lock() {
            guard let controller = splitController, let item = controller.splitViewItems.first else { return }
            let width = SidebarWidthLock.width
            if item.minimumThickness != width { item.minimumThickness = width }
            if item.maximumThickness != width { item.maximumThickness = width }
            if !item.canCollapse { item.canCollapse = true }
            // A narrow window hides it too, but at ContentView's own width.
            if item.canCollapseFromWindowResize { item.canCollapseFromWindowResize = false }
            item.holdingPriority = .init(NSLayoutConstraint.Priority.defaultHigh.rawValue + 10)
            guard !item.isCollapsed else {
                wasHidden = true
                return
            }
            if wasHidden {
                wasHidden = false
                slidesUntil = .now + Self.slide
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.slide) { [weak self] in self?.lock() }
            }
            guard Date.now >= slidesUntil else { return }
            let split = controller.splitView
            if let first = split.arrangedSubviews.first, abs(first.frame.width - width) > 0.5 {
                split.setPosition(width, ofDividerAt: 0)
            }
        }
    }
}
