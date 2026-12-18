import SwiftUI
import UIKit

/// Only the editor owns a text responder. All persistent form rows participate in tvOS button focus.
struct TVIPTVFieldEditor: UIViewRepresentable {
    let title: String
    let value: String
    let contentType: UITextContentType?
    let returnKey: UIReturnKeyType
    let secure: Bool
    let finish: (String, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(value: value, finish: finish) }

    func makeUIView(context: Context) -> Input {
        let input = Input()
        input.placeholder = title
        input.text = value
        input.isSecureTextEntry = secure
        input.textContentType = contentType
        input.autocorrectionType = .no
        input.autocapitalizationType = .none
        input.returnKeyType = returnKey
        input.textAlignment = .natural
        input.delegate = context.coordinator
        input.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        input.accessibilityIdentifier = "tv.iptv.form.editor"
        return input
    }

    func updateUIView(_ input: Input, context: Context) {}

    final class Input: UITextField {
        private var requested = false
        // Keep directional focus on the visible row when the system keyboard closes.
        override var canBecomeFocused: Bool { false }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !requested else { return }
            requested = true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        let finish: (String, Bool) -> Void
        private var draft: String
        private var submitted = false
        private var finished = false
        init(value: String, finish: @escaping (String, Bool) -> Void) {
            self.draft = value; self.finish = finish
        }

        @objc func changed(_ field: UITextField) {
            if !finished, field.isEditing { draft = field.text ?? "" }
        }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let previous = textField.text ?? ""
            if let edit = Range(range, in: previous) { draft = previous.replacingCharacters(in: edit, with: string) }
            return true
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            draft = textField.text ?? draft
            submitted = true
            textField.resignFirstResponder()
            complete(textField)
            return false
        }

        func textFieldDidEndEditing(_ textField: UITextField) { complete(textField) }

        func textFieldDidEndEditing(_ textField: UITextField, reason: UITextField.DidEndEditingReason) {
            if reason == .committed { draft = textField.text ?? draft; submitted = true }
            complete(textField)
        }

        func complete(_ textField: UITextField) {
            guard !finished else { return }
            finished = true
            // The tvOS Menu action restores the launch value in UITextField before ending editing.
            let value = draft, next = submitted
            DispatchQueue.main.async { [finish] in finish(value, next) }
        }
    }
}

/// A single remote focus target per field. Submit after the modal has released focus.
struct TVKeyboardField: View {
    let title: String
    @Binding var text: String
    var contentType: UITextContentType? = nil
    var returnKey: UIReturnKeyType = .done
    var secure = false
    var suggestions: [String] = []
    var finished: (Bool) -> Void = { _ in }
    @State private var presented = false
    @State private var draft = ""
    @State private var submitted = false

    var body: some View {
        Button { draft = text; submitted = false; presented = true } label: {
            HStack(spacing: 20) {
                Image(systemName: returnKey == .search ? "magnifyingglass" : secure ? "lock" : "keyboard")
                Text(title).layoutPriority(1)
                Spacer()
                Text(secure && !text.isEmpty ? "••••••" : text)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        }
        .accessibilityLabel(title)
        .accessibilityValue(secure ? (text.isEmpty ? "" : "محفوظة") : text)
        .privacySensitive(secure || contentType != nil)
        .fullScreenCover(isPresented: $presented, onDismiss: {
            // tvOS can dismiss the cover directly on Back without delivering onExitCommand.
            text = draft
            draft = ""
            finished(submitted)
        }) {
            TVKeyPanel(field: self, draft: $draft) { submit in
                submitted = submit
                presented = false
            }
        }
    }
}

private struct TVKeyPanel: View {
    let field: TVKeyboardField
    @Binding var draft: String
    let finish: (Bool) -> Void
    private enum Page { case arabic, latin, caps, symbols }
    @State private var page: Page?
    @State private var native = false
    @State private var closed = false
    @FocusState private var focus: String?
    private var active: Page { page ?? (field.contentType == nil && !field.secure ? .arabic : .latin) }
    private var rows: [String] {
        let letters: [String]
        switch active {
        case .arabic: letters = ["ضصثقفغعهخح", "جدشسيبلاتن", "مكطئءؤرلىة", "وزظأإآذپچگ"]
        case .latin, .caps:
            let english = ["qwertyuiop", "asdfghjkl:", "zxcvbnm.-_", "/@?=&+#%,!"]
            letters = active == .caps ? english.map { $0.uppercased() } : english
        case .symbols: letters = ["!@#$%^&*()", "-_=+[]{}<>", ":;/?.~,|\\`", "'\"،؛؟…ـ÷×°"]
        }
        return ["1234567890"] + letters
    }
    private var matches: [String] {
        let query = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return Array(field.suggestions.lazy.filter {
            query.isEmpty || $0.localizedCaseInsensitiveContains(query)
        }.prefix(3))
    }
    private var submitTitle: String {
        switch field.returnKey { case .next: return "التالي"; case .search: return "بحث"; default: return "تم" }
    }
    private func close(_ submit: Bool) {
        guard !closed else { return }
        closed = true
        finish(submit)
    }
    private func key(_ label: String, _ id: String, units: Int = 1, primary: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: units == 1 ? 35 : 28, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.68)
                .frame(width: CGFloat(units * 108 - 12), height: 73)
                .contentShape(Rectangle())
        }
        .buttonStyle(TVKeyAppearance(primary: primary))
        .focusEffectDisabled().focused($focus, equals: id)
        .accessibilityIdentifier("tv.keyboard." + id)
    }
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.11), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 19) {
                HStack {
                    Text(field.title).font(.title3.bold())
                    Spacer()
                    Label("للتأكيد", systemImage: "playpause.fill").font(.caption).foregroundStyle(.secondary)
                }.environment(\.layoutDirection, .rightToLeft)
                Text(draft.isEmpty ? "ابدأ الكتابة" : field.secure ? String(repeating: "•", count: min(28, draft.count)) : draft)
                    .font(.system(size: 39, weight: .medium)).foregroundStyle(.white.opacity(draft.isEmpty ? 0.38 : 1))
                    .lineLimit(1).truncationMode(.head).padding(.horizontal, 26)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
                    .environment(\.layoutDirection, active == .arabic ? .rightToLeft : .leftToRight)
                    .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 20))
                    .privacySensitive(field.secure || field.contentType != nil)
                    .accessibilityIdentifier("tv.keyboard.value")
                HStack(spacing: 12) {
                    key("لوحة النظام", "system", units: 3) { native = true }
                    key("العربية", "arabic", units: 2) { page = .arabic }
                    key(active == .latin ? "ABC" : "abc", "latin", units: 2) { page = active == .latin ? .caps : .latin }
                    key("#+=", "symbols", units: 1) { page = .symbols }
                    key("⌫", "delete", units: 2) { if !draft.isEmpty { draft.removeLast() } }.accessibilityLabel("حذف حرف")
                }
                VStack(spacing: 12) {
                    ForEach(rows.indices, id: \.self) { row in
                        HStack(spacing: 12) {
                            let values = rows[row].map(String.init)
                            ForEach(values.indices, id: \.self) { col in
                                let letter = values[col]
                                key(letter, "r\(row)c\(col)") { draft.append(contentsOf: letter) }
                            }
                        }
                    }
                }
                if !field.suggestions.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(matches, id: \.self) { match in
                            Button { draft = match; close(true) } label: {
                                Label(match, systemImage: "magnifyingglass")
                                    .font(.system(size: 26, weight: .medium)).lineLimit(1)
                                    .padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 68)
                            }
                            .buttonStyle(TVKeyAppearance(primary: false)).focusEffectDisabled()
                        }
                        if matches.isEmpty {
                            Text("اضغط بحث لعرض النتائج من المصدر").font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(height: 68).environment(\.layoutDirection, .rightToLeft)
                }
                if field.contentType == .URL || field.contentType == .emailAddress {
                    HStack(spacing: 12) {
                        ForEach(field.contentType == .URL ? ["https://", "http://", ".com", ".net", ".m3u"] : ["@", ".com", ".net", ".org", ".iq"], id: \.self) { item in
                            key(item, item, units: 2) { draft += item }
                        }
                    }
                }
                HStack(spacing: 12) {
                    key("إلغاء", "cancel", units: 2) { draft = field.text; close(false) }
                    key("مسح الكل", "clear", units: 2) { draft = "" }
                    key("مسافة", "space", units: 3) { draft += " " }
                    key(submitTitle, "submit", units: 3, primary: true) { close(true) }
                }
            }
            .frame(width: 1068)
            .padding(44).background(Color(white: 0.105), in: RoundedRectangle(cornerRadius: 42))
            .overlay { RoundedRectangle(cornerRadius: 42).stroke(.white.opacity(0.1), lineWidth: 1) }
            .environment(\.layoutDirection, .leftToRight)
            if native {
                TVIPTVFieldEditor(title: field.title, value: draft, contentType: field.contentType,
                                  returnKey: field.returnKey, secure: field.secure) { value, submit in
                    draft = value
                    native = false
                    close(submit)
                }.frame(width: 1, height: 1).opacity(0.02).allowsHitTesting(false)
            }
        }
        .defaultFocus($focus, "r1c0")
        .onExitCommand(perform: native ? nil : { close(false) })
        .onPlayPauseCommand(perform: native ? nil : { close(true) })
    }
}

private struct TVKeyAppearance: ButtonStyle {
    let primary: Bool
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(focused || primary ? .black : .white)
            .background(focused ? Color.white : primary ? TVTheme.accent : .white.opacity(0.095),
                        in: RoundedRectangle(cornerRadius: 16))
            .scaleEffect(reduced ? 1 : configuration.isPressed ? 0.97 : focused ? 1.055 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: focused)
    }
}
