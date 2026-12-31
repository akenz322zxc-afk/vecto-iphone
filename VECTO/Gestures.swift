import SwiftUI
import UIKit

struct CardSwipeAction: Identifiable {
    let id: String
    let title: String
    let icon: String
    var tint: Color = VectoTheme.honey
    var destructive = false
    let run: () -> Void

    init(_ title: String, icon: String, tint: Color = VectoTheme.honey, destructive: Bool = false, run: @escaping () -> Void) {
        self.id = title + icon
        self.title = title
        self.icon = icon
        self.tint = tint
        self.destructive = destructive
        self.run = run
    }
}

/// Shared, lightweight open-row tracker. Only the identity is stored so lists do not re-render from drag ticks.
@Observable
final class SwipeOpenState {
    var openRowID: String?
}

private struct SwipeOpenStateKey: EnvironmentKey {
    static let defaultValue: SwipeOpenState? = nil
}

extension EnvironmentValues {
    var swipeOpenState: SwipeOpenState? {
        get { self[SwipeOpenStateKey.self] }
        set { self[SwipeOpenStateKey.self] = newValue }
    }
}

/// Horizontal card swipe that yields to vertical scrolling and the left-edge pop gesture.
/// The pan lives on UIKit so a vertical flick fails immediately and the enclosing ScrollView keeps the touch.
struct CardSwipe<Content: View>: View {
    var rowID: String = ""
    var leading: [CardSwipeAction] = []
    var trailing: [CardSwipeAction] = []
    var cornerRadius: CGFloat = VectoTheme.listCardRadius
    @ViewBuilder var content: () -> Content

    @Environment(\.swipeOpenState) private var openState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened: CGFloat = 0
    @State private var drag: CGFloat = 0
    @State private var axisLocked = false

    private let actionWidth: CGFloat = 78

    private var leadingWidth: CGFloat { CGFloat(leading.count) * actionWidth }
    private var trailingWidth: CGFloat { CGFloat(trailing.count) * actionWidth }
    private var identity: String { rowID.isEmpty ? "anon" : rowID }
    private var swipeEnabled: Bool { !leading.isEmpty || !trailing.isEmpty }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                actionStack(leading, alignment: .leading)
                Spacer(minLength: 0)
                actionStack(trailing, alignment: .trailing)
            }
            .zIndex(1)
            .allowsHitTesting(abs(current) > 8)
            content()
                .zIndex(0)
                .offset(x: current)
                .allowsHitTesting(abs(current) < 8)
                .overlay {
                    if abs(opened) > 0 {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { settle(0, haptic: false) }
                    }
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .background {
            if swipeEnabled {
                HorizontalRowSwipe(
                    onChanged: handleChanged,
                    onEnded: handleEnded
                )
                .allowsHitTesting(false)
            }
        }
        .onChange(of: openState?.openRowID) { _, next in
            guard !identity.isEmpty, next != identity, opened != 0 else { return }
            settle(0, haptic: false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(rowID.isEmpty ? "swipe.row" : "list.row.\(rowID)")
    }

    private var current: CGFloat {
        let next = opened + drag
        let maxLeading = leadingWidth
        let maxTrailing = trailingWidth
        if next > 0 { return min(maxLeading + 24, next) }
        return max(-(maxTrailing + 36), next)
    }

    private func handleChanged(_ translation: CGFloat) {
        guard allows(translation) else { return }
        drag = translation
        if !axisLocked {
            axisLocked = true
            openState?.openRowID = identity
        }
    }

    private func handleEnded(_ translation: CGFloat, _ predicted: CGFloat) {
        defer {
            axisLocked = false
            drag = 0
        }
        guard allows(translation) || abs(opened) > 0 else {
            settle(opened)
            return
        }
        let projected = opened + translation
        let forecast = opened + predicted
        if forecast < -max(trailingWidth * 2.1, 168), let destructive = trailing.first(where: \.destructive) {
            VectoHaptic.confirm()
            settle(0, haptic: false)
            destructive.run()
            return
        }
        if projected > leadingWidth * 0.42, !leading.isEmpty {
            settle(leadingWidth)
        } else if projected < -trailingWidth * 0.42, !trailing.isEmpty {
            settle(-trailingWidth)
        } else {
            settle(0)
        }
    }

    private func allows(_ translation: CGFloat) -> Bool {
        if translation > 0 { return !leading.isEmpty }
        if translation < 0 { return !trailing.isEmpty }
        return abs(opened) > 0
    }

    private func settle(_ value: CGFloat, haptic: Bool = true) {
        let animation: Animation? = reduceMotion ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.86)
        if let animation {
            withAnimation(animation) { opened = value }
        } else {
            opened = value
        }
        drag = 0
        if value == 0 {
            if openState?.openRowID == identity { openState?.openRowID = nil }
        } else {
            openState?.openRowID = identity
            if haptic { VectoHaptic.tap() }
        }
    }

    @ViewBuilder private func actionStack(_ actions: [CardSwipeAction], alignment: Alignment) -> some View {
        HStack(spacing: 6) {
            ForEach(actions) { action in
                Button {
                    settle(0, haptic: false)
                    action.run()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: action.icon).font(.headline.weight(.semibold))
                        Text(action.title).font(.caption2.weight(.semibold)).lineLimit(1)
                    }
                    .foregroundStyle(action.destructive ? Color.white : VectoTheme.honeyInk)
                    .frame(width: actionWidth - 6)
                    .frame(maxHeight: .infinity)
                    .background(
                        action.destructive ? VectoTheme.danger : action.tint,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(action.title)
                .accessibilityIdentifier((action.destructive || action.title == "Удалить") && current < -8 ? "swipe.delete" : "swipe.action.\(action.title)")
                .accessibilityHidden((action.destructive || action.title == "Удалить") && current >= -8)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
        .opacity(alignment == .leading ? (current > 8 ? 1 : 0) : (current < -8 ? 1 : 0))
    }
}

/// Installs a pan on the row host. Vertical movement fails before the recognizer begins, so ScrollView scrolls.
private struct HorizontalRowSwipe: UIViewRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: CatcherView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        uiView.coordinator = context.coordinator
        uiView.install()
    }

    static func dismantleUIView(_ uiView: CatcherView, coordinator: Coordinator) {
        uiView.uninstall()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat) -> Void
        var onEnded: (CGFloat, CGFloat) -> Void

        init(onChanged: @escaping (CGFloat) -> Void, onEnded: @escaping (CGFloat, CGFloat) -> Void) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            let view = pan.view
            let translation = pan.translation(in: view).x
            let predicted = pan.velocity(in: view).x * 0.18 + translation
            switch pan.state {
            case .began, .changed:
                onChanged(translation)
            case .ended, .cancelled, .failed:
                onEnded(translation, predicted)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let start = pan.location(in: view)
            if start.x < 28 { return false }
            let velocity = pan.velocity(in: view)
            let translation = pan.translation(in: view)
            let dx = abs(velocity.x) > 12 ? velocity.x : translation.x
            let dy = abs(velocity.y) > 12 ? velocity.y : translation.y
            if abs(dx) < 8 && abs(dy) < 8 { return false }
            return abs(dx) > abs(dy) * 1.5
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            false
        }
    }

    final class CatcherView: UIView {
        var coordinator: Coordinator?
        private let pan = UIPanGestureRecognizer()
        private weak var host: UIView?

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            install()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
        }

        func install() {
            guard let coordinator else { return }
            pan.removeTarget(nil, action: nil)
            pan.addTarget(coordinator, action: #selector(Coordinator.handle(_:)))
            pan.delegate = coordinator
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.maximumNumberOfTouches = 1
            let nextHost = superview
            if host !== nextHost {
                uninstall()
                host = nextHost
            }
            if let host, pan.view !== host {
                host.addGestureRecognizer(pan)
            }
        }

        func uninstall() {
            if pan.view != nil {
                pan.view?.removeGestureRecognizer(pan)
            }
            host = nil
        }
    }
}

extension View {
    func cardSwipe(rowID: String = "", leading: [CardSwipeAction] = [], trailing: [CardSwipeAction] = [], cornerRadius: CGFloat = VectoTheme.listCardRadius) -> some View {
        CardSwipe(rowID: rowID, leading: leading, trailing: trailing, cornerRadius: cornerRadius) { self }
    }

    func enableInteractivePop() -> some View {
        background(InteractivePopEnabler().frame(width: 1, height: 1).opacity(0).allowsHitTesting(false))
    }
}

/// Restores the native edge-swipe pop even when a custom back button is shown.
private struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.restore()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            restore()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            restore()
        }

        func restore() {
            guard let nav = navigationController ?? parent?.navigationController else { return }
            nav.interactivePopGestureRecognizer?.isEnabled = nav.viewControllers.count > 1
            nav.interactivePopGestureRecognizer?.delegate = self
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController ?? parent?.navigationController)?.viewControllers.count ?? 0 > 1
        }
    }
}
