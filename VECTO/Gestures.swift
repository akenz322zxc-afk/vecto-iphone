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
/// Drag offset lives on the row (`@GestureState` + local `@State`); the list never stores per-tick offsets.
struct CardSwipe<Content: View>: View {
    var rowID: String = ""
    var leading: [CardSwipeAction] = []
    var trailing: [CardSwipeAction] = []
    var cornerRadius: CGFloat = VectoTheme.listCardRadius
    @ViewBuilder var content: () -> Content

    @Environment(\.swipeOpenState) private var openState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened: CGFloat = 0
    @GestureState private var drag: CGFloat = 0
    @State private var axisLocked = false

    private let actionWidth: CGFloat = 78
    private let activation: CGFloat = 12

    private var leadingWidth: CGFloat { CGFloat(leading.count) * actionWidth }
    private var trailingWidth: CGFloat { CGFloat(trailing.count) * actionWidth }
    private var identity: String { rowID.isEmpty ? "anon" : rowID }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                actionStack(leading, alignment: .leading)
                Spacer(minLength: 0)
                actionStack(trailing, alignment: .trailing)
            }
            .zIndex(1)
            content()
            .zIndex(0)
                .offset(x: current)
                .allowsHitTesting(abs(current) < 8)
                .simultaneousGesture(swipe)
                .overlay {
                    if abs(opened) > 0 {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { settle(0, haptic: false) }
                    }
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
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

    private var swipe: some Gesture {
        DragGesture(minimumDistance: activation, coordinateSpace: .local)
            .updating($drag) { value, state, _ in
                guard allows(value) else { return }
                state = value.translation.width
            }
            .onChanged { value in
                guard allows(value) else { return }
                if !axisLocked {
                    axisLocked = true
                    openState?.openRowID = identity
                }
            }
            .onEnded { value in
                defer { axisLocked = false }
                guard allows(value) else {
                    settle(opened)
                    return
                }
                let projected = opened + value.translation.width
                let predicted = opened + value.predictedEndTranslation.width
                if predicted < -max(trailingWidth * 2.1, 168), let destructive = trailing.first(where: \.destructive) {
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
    }

    private func allows(_ value: DragGesture.Value) -> Bool {
        if value.startLocation.x < 28 { return false }
        let dx = value.translation.width
        let dy = value.translation.height
        return abs(dx) > abs(dy) && abs(dx) > activation
    }

    private func settle(_ value: CGFloat, haptic: Bool = true) {
        let animation: Animation? = reduceMotion ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.86)
        if let animation {
            withAnimation(animation) { opened = value }
        } else {
            opened = value
        }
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
                        Image(systemName: action.icon).font(.system(size: 16, weight: .semibold))
                        Text(action.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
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
