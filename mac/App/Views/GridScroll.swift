import AppKit
import HarmonicCore
import SwiftUI

/// Sits inside the grid's scroll view and sends each scroll over the grid to the page or to the
/// selected terminal, as `ScrollRouting` decides (D46). It watches the app's own scroll events before
/// they reach a view, since the engines' terminals would otherwise keep every one.
struct GridScroll: NSViewRepresentable {
    /// The selected session's terminal, the only one that scrolls when the page can.
    let selected: NSView?

    func makeNSView(context: Context) -> RouterView { RouterView() }
    func updateNSView(_ view: RouterView, context: Context) { view.selected = selected }
    static func dismantleNSView(_ view: RouterView, coordinator: ()) { view.stop() }

    final class RouterView: NSView {
        weak var selected: NSView?
        private var routing = ScrollRouting()
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.sendsToPage(event) == true } ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Scrolls the page and returns true, or leaves the event to the view under the pointer.
        private func sendsToPage(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, let page = enclosingScrollView, let content = page.documentView,
                // When everything fits, each terminal scrolls under the pointer.
                // The page runs under the toolbar, which the insets account for.
                content.frame.height > page.contentView.bounds.height - page.contentInsets.top
                    - page.contentInsets.bottom + 1,
                // Something over the grid, like the Go To palette, scrolls itself.
                let root = window.contentView, let frame = root.superview,
                let hit = root.hitTest(frame.convert(event.locationInWindow, from: nil)), hit.isDescendant(of: page)
            else { return false }
            let step: ScrollRouting.Step =
                if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
                    .began
                } else if event.phase.isEmpty, event.momentumPhase.isEmpty {
                    .wheel
                } else {
                    .continued
                }
            let target = routing.target(
                for: step, at: event.timestamp, overSelected: selected.map(hit.isDescendant(of:)) ?? false,
                option: event.modifierFlags.contains(.option))
            guard target == .page else {
                // Began over the selected terminal: it keeps the scroll even once the pointer has left it.
                if let selected, !hit.isDescendant(of: selected) {
                    selected.scrollWheel(with: event)
                    return true
                }
                return false
            }
            page.scrollWheel(with: event)
            return true
        }
    }
}
