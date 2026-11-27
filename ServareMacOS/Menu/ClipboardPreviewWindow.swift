import AppKit
import QuartzCore
import SwiftUI

// use a child panel so the menu stays put
struct ClipboardPreviewWindow: NSViewRepresentable {
    let entry: ClipboardEntry?
    let model: MacClipboardModel
    let reduceMotion: Bool
    let onHover: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.windowChanged = { [weak coordinator = context.coordinator] view in
            coordinator?.update(anchor: view)
        }
        return view
    }

    func updateNSView(_ view: AnchorView, context: Context) {
        context.coordinator.entry = entry
        context.coordinator.model = model
        context.coordinator.reduceMotion = reduceMotion
        context.coordinator.onHover = onHover
        context.coordinator.update(anchor: view)
    }

    static func dismantleNSView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.close()
    }

    final class AnchorView: NSView {
        var windowChanged: ((AnchorView) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowChanged?(self)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var entry: ClipboardEntry?
        var model: MacClipboardModel?
        var reduceMotion = false
        var onHover: ((Bool) -> Void)?
        private var panel: NSPanel?
        private weak var parent: NSWindow?
        private var isPresented = false
        private var displayedEntryID: Int64?
        private var animationID = 0

        func update(anchor: NSView) {
            guard let entry, let model, let window = anchor.window, window.isVisible else {
                hide()
                return
            }
            if parent !== window {
                close()
                parent = window
                NotificationCenter.default.addObserver(
                    self, selector: #selector(parentVisibilityChanged),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window)
                NotificationCenter.default.addObserver(
                    self, selector: #selector(parentVisibilityChanged),
                    name: NSWindow.willCloseNotification, object: window)
            }
            let preview: NSPanel
            if let panel {
                preview = panel
            } else {
                preview = NSPanel(
                    contentRect: .zero,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered, defer: false)
                preview.isReleasedWhenClosed = false
                preview.isOpaque = false
                preview.backgroundColor = .clear
                preview.hasShadow = true
                preview.hidesOnDeactivate = true
                preview.becomesKeyOnlyIfNeeded = true
                preview.animationBehavior = .none
                panel = preview
            }
            if displayedEntryID != entry.id || preview.contentView == nil {
                let content = ClipboardHoverPreview(entry: entry, model: model)
                    .frame(width: 290, height: 540)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .onHover { [weak self] hovering in self?.onHover?(hovering) }
                if let host = preview.contentView as? NSHostingView<AnyView> {
                    host.rootView = AnyView(content)
                } else {
                    preview.contentView = NSHostingView(rootView: AnyView(content))
                }
                displayedEntryID = entry.id
            }
            let screen = window.screen?.visibleFrame ?? window.frame
            let width = min(CGFloat(290), screen.width)
            let height = min(CGFloat(540), screen.height)
            let opensLeft = window.frame.minX - screen.minX >= width + 8
            let proposedX = opensLeft ? window.frame.minX - width - 8 : window.frame.maxX + 8
            let target = NSRect(
                x: min(max(proposedX, screen.minX), screen.maxX - width),
                y: min(max(window.frame.maxY - height, screen.minY), screen.maxY - height),
                width: width, height: height)
            if !isPresented {
                isPresented = true
                animationID += 1
                preview.alphaValue = 0
                preview.setFrame(
                    target.offsetBy(dx: reduceMotion ? 0 : (opensLeft ? 8 : -8), dy: 0),
                    display: true)
                window.addChildWindow(preview, ordered: .above)
                preview.orderFront(nil)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = reduceMotion ? 0.12 : 0.22
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    preview.animator().alphaValue = 1
                    preview.animator().setFrame(target, display: true)
                }
            } else {
                preview.setFrame(target, display: true)
            }
        }

        private func hide() {
            guard isPresented, let panel else { return }
            isPresented = false
            animationID += 1
            let currentAnimation = animationID
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.animationID == currentAnimation else { return }
                    self.parent?.removeChildWindow(panel)
                    panel.orderOut(nil)
                }
            }
        }

        @objc private func parentVisibilityChanged(_ notification: Notification) {
            if notification.name == NSWindow.willCloseNotification
                || parent?.occlusionState.contains(.visible) != true
            {
                close()
            }
        }

        func close() {
            animationID += 1
            isPresented = false
            NotificationCenter.default.removeObserver(self)
            if let panel {
                parent?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
            panel = nil
            displayedEntryID = nil
            parent = nil
        }
    }
}
