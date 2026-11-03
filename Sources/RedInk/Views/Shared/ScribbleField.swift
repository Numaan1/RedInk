import SwiftUI
import PencilKit

/// The graded answer box. UIKit's text field is wrapped rather than using
/// SwiftUI's `TextField` because Scribble is a UIKit text-control feature: a
/// pencil writing inside this field transcribes as it goes, and the result stays
/// editable before submit.
struct ScribbleField: UIViewRepresentable {
    @Binding var text: String
    var prompt: String
    var autofocus: Bool = false
    var onCommit: () -> Void = {}

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.isUserInteractionEnabled = true
        field.allowsEditingTextAttributes = false
        field.borderStyle = .none
        field.clearButtonMode = .never
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.tintColor = UIColor(red: 0.12, green: 0.23, blue: 0.58, alpha: 1)

        field.attributedPlaceholder = NSAttributedString(
            string: prompt,
            attributes: [
                .foregroundColor: UIColor.secondaryLabel,
                .font: UIFont(name: "Georgia-Italic", size: 15.5) ?? .preferredFont(forTextStyle: .body),
            ]
        )
        field.font = UIFont(name: "Georgia", size: 16.5) ?? .preferredFont(forTextStyle: .body)
        field.text = text
        field.addTarget(context.coordinator, action: #selector(Coordinator.edited(_:)), for: .editingChanged)

        if autofocus { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.onCommit = onCommit
        if uiView.text != text {
            uiView.text = text
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: ScribbleField
        var onCommit: () -> Void
        init(_ parent: ScribbleField) {
            self.parent = parent
            onCommit = parent.onCommit
        }

        @objc func edited(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            onCommit()
            return true
        }
    }
}
