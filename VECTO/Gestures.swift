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

/// Horizontal card swipe that yields to vertical scrolling and the left-edge pop gesture.
struct CardSwipe<Content: View>: View {
    var leading: [CardSwipeAction] = []
    var trailing: [CardSwipeAction] = []
    @ViewBuilder var content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var opened: CGFloat = 0
    @GestureState private var drag: CGFloat = 0

    private var leadingWidth: CGFloat { CGFloat(leading.count) * 76 }
    private var trailingWidth: CGFloat { CGFloat(trailing.count) * 76 }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                actionStack(leading, alignment: .leading)
                Spacer(minLength: 0)
                actionStack(trailing, alignment: .trailing)
            }
            content()
                .offset(x: current)
                .simultaneousGesture(swipe)
        }
        .clipped()
    }

    private var current: CGFloat {
        let next = opened + drag
        return min(leadingWidth, max(-trailingWidth, next))
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .global)
            .updating($drag) { value, state, _ in
                guard allows(value) else { return }
                state = value.translation.width
            }
            .onEnded { value in
                guard allows(value) else {
                    settle(opened)
                    return
                }
                let projected = opened + value.translation.width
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
        return abs(value.translation.width) > abs(value.translation.height) + 4
    }

    private func settle(_ value: CGFloat) {
        withAnimation(.snappy(duration: 0.22)) {
            opened = value
            offset = value
        }
        if value != 0 { VectoHaptic.tap() }
    }

    @ViewBuilder private func actionStack(_ actions: [CardSwipeAction], alignment: Alignment) -> some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                Button {
                    settle(0)
                    action.run()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: action.icon).font(.system(size: 16, weight: .semibold))
                        Text(action.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(action.destructive ? Color.white : VectoTheme.honeyInk)
                    .frame(width: 76)
                    .frame(maxHeight: .infinity)
                    .background(action.destructive ? VectoTheme.danger : action.tint)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .frame(maxHeight: .infinity)
        .opacity(alignment == .leading ? (current > 8 ? 1 : 0) : (current < -8 ? 1 : 0))
    }
}

extension View {
    func cardSwipe(leading: [CardSwipeAction] = [], trailing: [CardSwipeAction] = []) -> some View {
        CardSwipe(leading: leading, trailing: trailing) { self }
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
