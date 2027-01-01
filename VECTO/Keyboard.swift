import SwiftUI
import UIKit

enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension UIKeyboardType {
    var needsDoneBar: Bool {
        switch self {
        case .decimalPad, .numberPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation:
            return true
        default:
            return false
        }
    }
}

/// Background tap that resigns first responder without cancelling button or row taps.
struct KeyboardDismissCatcher: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        @objc func handle() { Keyboard.dismiss() }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var node: UIView? = touch.view
            while let current = node {
                if current is UIControl || current is UITextField || current is UITextView { return false }
                node = current.superview
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

struct KeyboardDoneToolbar: ViewModifier {
    var clearTitle: String? = nil
    var clear: (() -> Void)? = nil
    var submitTitle: String = "Готово"
    var submit: (() -> Void)? = nil

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if let clear {
                    Button(clearTitle ?? "Очистить", action: clear)
                }
                Spacer()
                Button(submitTitle) {
                    submit?()
                    Keyboard.dismiss()
                }
                .fontWeight(.semibold)
            }
        }
    }
}

struct KeyboardChrome: ViewModifier {
    var dismissOnTap = true

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .background {
                if dismissOnTap { KeyboardDismissCatcher() }
            }
            .modifier(KeyboardDoneToolbar())
    }
}

extension View {
    func vectoKeyboard(clear: (() -> Void)? = nil, submitTitle: String = "Готово", submit: (() -> Void)? = nil) -> some View {
        modifier(KeyboardDoneToolbar(clearTitle: clear != nil ? "Очистить" : nil, clear: clear, submitTitle: submitTitle, submit: submit))
            .scrollDismissesKeyboard(.interactively)
    }

    func vectoKeyboardChrome() -> some View {
        modifier(KeyboardChrome())
            .vectoScrollEdges()
    }

    func vectoScrollEdges() -> some View {
        modifier(VectoScrollEdges())
    }

    func vectoDynamicTypeCap() -> some View {
        dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    func vectoSheetChrome() -> some View {
        modifier(VectoSheetChrome())
    }
}

struct RegisterPinnedBar<Bar: View>: ViewModifier {
    var enabled: Bool
    @ViewBuilder var bar: () -> Bar

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.vectoPinnedBar(bar: bar)
        } else {
            content
        }
    }
}

@MainActor
final class DockChromeState: ObservableObject {
    @Published private(set) var compact = false

    func setCompact(_ value: Bool) {
        guard compact != value else { return }
        compact = value
    }
}

private struct VectoDockChromeKey: EnvironmentKey {
    static let defaultValue: DockChromeState? = nil
}

extension EnvironmentValues {
    var vectoDockChrome: DockChromeState? {
        get { self[VectoDockChromeKey.self] }
        set { self[VectoDockChromeKey.self] = newValue }
    }
}

private struct DockScrollMetrics: Equatable {
    var y: CGFloat
    var maxY: CGFloat
}

private struct VectoTrackDockScroll: ViewModifier {
    @Environment(\.vectoDockChrome) private var chrome
    @State private var lastClamped: CGFloat = 0
    @State private var travel: CGFloat = 0
    @State private var userDriven = false
    @State private var dragging = false
    @State private var settleUntil = Date.distantPast
    private let hysteresis: CGFloat = 20

    func body(content: Content) -> some View {
        if chrome != nil {
            tracked(content)
        } else {
            content
        }
    }

    @ViewBuilder
    private func tracked(_ content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: DockScrollMetrics.self) { geometry in
                    let maxY = max(0, geometry.contentSize.height - geometry.containerSize.height)
                    return DockScrollMetrics(y: geometry.contentOffset.y, maxY: maxY)
                } action: { _, metrics in
                    handle(metrics)
                }
                .onScrollPhaseChange { _, next in
                    userDriven = next == .interacting || next == .tracking || next == .decelerating
                    dragging = next == .interacting || next == .tracking
                    if next == .idle, lastClamped <= 6 {
                        travel = 0
                        chrome?.setCompact(false)
                    }
                }
        } else {
            content
        }
    }

    private func handle(_ metrics: DockScrollMetrics) {
        guard let chrome else { return }
        let y = metrics.y
        let overscrollingTop = y < -1
        let overscrollingBottom = metrics.maxY > 40 && y > metrics.maxY + 1
        let clamped = min(max(y, 0), max(metrics.maxY, 0))
        let dy = clamped - lastClamped
        lastClamped = clamped

        if y <= 6 || overscrollingTop {
            travel = 0
            chrome.setCompact(false)
            return
        }
        if overscrollingBottom { return }

        if !userDriven { return }
        if Date() < settleUntil, !dragging { return }
        guard abs(dy) >= 0.35 else { return }

        if travel == 0 || (travel > 0 && dy > 0) || (travel < 0 && dy < 0) {
            travel += dy
        } else {
            travel = dy
        }
        if travel >= hysteresis, !chrome.compact {
            chrome.setCompact(true)
            travel = 0
            settleUntil = Date().addingTimeInterval(0.32)
        } else if travel <= -hysteresis, chrome.compact {
            chrome.setCompact(false)
            travel = 0
            settleUntil = Date().addingTimeInterval(0.32)
        }
    }
}

extension View {
    @ViewBuilder
    func vectoTrackListScroll(_ scrolled: Binding<Bool>) -> some View {
        if #available(iOS 18.0, *) {
            onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y > 56
            } action: { _, next in
                if scrolled.wrappedValue != next {
                    scrolled.wrappedValue = next
                }
            }
        } else {
            self
        }
    }

    func vectoTrackDockScroll() -> some View {
        modifier(VectoTrackDockScroll())
    }

    @ViewBuilder
    func vectoPinnedBar<Bar: View>(@ViewBuilder bar: () -> Bar) -> some View {
        VStack(spacing: 0) {
            bar()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.systemGroupedBackground))
            self
                .clipped()
        }
    }
}

private struct VectoScrollEdges: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct VectoSheetChrome: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.presentationDragIndicator(.visible)
        } else {
            content
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        #else
        content
            .presentationDragIndicator(.visible)
            .presentationBackground(.ultraThinMaterial)
        #endif
    }
}

/// Glass text field that can join a FocusState chain.
struct ChainGlassField<Focus: Hashable>: View {
    let title: String
    var hint: String? = nil
    @Binding var text: String
    var axis: Axis = .horizontal
    var keyboard: UIKeyboardType = .default
    var focus: FocusState<Focus?>.Binding
    var equals: Focus
    var submit: SubmitLabel = .next
    var onSubmit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            TextField(hint ?? title, text: $text, axis: axis)
                .font(.headline)
                .keyboardType(keyboard)
                .focused(focus, equals: Optional(equals))
                .submitLabel(submit)
                .onSubmit(onSubmit)
                .padding(.horizontal, 13)
                .frame(minHeight: 46)
                .background(VectoTheme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(VectoTheme.fieldLine, lineWidth: 1))
        }
    }
}
