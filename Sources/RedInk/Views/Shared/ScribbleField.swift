import SwiftUI

/// The graded answer box. UIKit's text view is wrapped rather than using SwiftUI's
/// `TextEditor` because Scribble is a UIKit text-control feature: a Pencil writing
/// inside this field transcribes as it goes, and the result stays editable before
/// submit. It is multi-line because a Paper 4 answer is a paragraph — "state what
/// you observe, then explain it" does not fit on one line.
struct ScribbleField: View {
    @Binding var text: String
    var prompt: String
    var onCommit: () -> Void = {}
    /// On the full page the box *is* the page: it takes the height it is offered and
    /// scrolls its own text, instead of growing down the document line by line.
    var fills: Bool = false

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Underneath the text view, which is transparent, so the caret blinks on
            // top of the prompt rather than vanishing behind it.
            if text.isEmpty {
                Text(prompt)
                    .font(PaperType.prompt)
                    .foregroundStyle(Ink.pencil)
                    .allowsHitTesting(false)
            }

            AnswerText(text: $text, editable: isEnabled, onCommit: onCommit, fills: fills)
        }
    }
}

private struct AnswerText: UIViewRepresentable {
    @Binding var text: String
    let editable: Bool
    let onCommit: () -> Void
    let fills: Bool

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.isScrollEnabled = fills
        // No container inset, so the prompt overlay lines up exactly and the answer
        // starts where the box starts.
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.backgroundColor = .clear
        view.font = DeskFont.answer
        view.adjustsFontForContentSizeCategory = true
        view.textColor = InkUI.graphite
        view.tintColor = InkUI.inkBlue
        view.allowsEditingTextAttributes = false
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartDashesType = .no
        view.smartQuotesType = .no
        // Return inserts a newline here, so dismissal needs its own key.
        view.inputAccessoryView = Self.doneBar(target: context.coordinator,
                                               action: #selector(Coordinator.finish))
        view.text = text
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.owner = uiView
        if uiView.text != text { uiView.text = text }
        // A UIView does not feel SwiftUI's `.disabled`; the mode picker routes the
        // Pencil, and this is where that becomes real.
        uiView.isEditable = editable
        uiView.isSelectable = editable
        uiView.isScrollEnabled = fills
    }

    /// The height is measured from the text at the width SwiftUI proposes, rather than
    /// left to the text view's intrinsic size. The answer box then grows down the page
    /// instead of hiding everything after the second line.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 1 else { return nil }
        if fills, let height = proposal.height, height.isFinite, height > 1 {
            return CGSize(width: width, height: height)
        }
        // A text view with scrolling off measures against its own container, so the
        // container has to see the proposed width before the text does.
        uiView.frame.size.width = width
        let measured = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        guard measured.isFinite, measured > 0 else { return CGSize(width: width, height: 1) }
        return CGSize(width: width, height: measured)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private static func doneBar(target: Coordinator, action: Selector) -> UIToolbar {
        let bar = UIToolbar()
        bar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(barButtonSystemItem: .done, target: target, action: action),
        ]
        bar.sizeToFit()
        return bar
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AnswerText
        weak var owner: UITextView?

        init(_ parent: AnswerText) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.text = textView.text
            parent.onCommit()
        }

        @objc func finish() {
            owner?.resignFirstResponder()
        }
    }
}
