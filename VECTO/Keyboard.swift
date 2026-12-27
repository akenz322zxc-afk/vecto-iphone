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
    }

    func vectoSheetChrome() -> some View {
        presentationDragIndicator(.visible)
            .presentationBackground(.ultraThinMaterial)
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
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            TextField(hint ?? title, text: $text, axis: axis)
                .font(.system(size: 16))
                .keyboardType(keyboard)
                .focused(focus, equals: Optional(equals))
                .submitLabel(submit)
                .onSubmit(onSubmit)
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .frame(minHeight: 42)
                .background(VectoTheme.stone, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VectoTheme.line, lineWidth: 1))
        }
    }
}
