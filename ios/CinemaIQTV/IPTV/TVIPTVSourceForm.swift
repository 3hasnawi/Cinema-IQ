import SwiftUI
import UIKit
import CinemaCore

struct TVIPTVSourceForm: View {
    let existing: IPTVSource?
    @EnvironmentObject private var store: IPTVStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind = IPTVSource.Kind.playlist
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var output = IPTVSource.Output.hls
    @State private var allowHTTP = false
    @State private var message: String?
    @State private var submitting = false
    private enum Field: String { case name, address, username, password }
    @State private var editing: Field?
    @State private var editorID = UUID()
    @State private var pendingFocus: String?
    @Namespace private var formScope
    @Environment(\.resetFocus) private var resetFocus
    @State private var preferred = "m3u"
    @State private var submission: Task<Void, Never>?
    @FocusState private var focus: String?
    var body: some View {
        ZStack {
            TVTheme.ink.ignoresSafeArea()
            ZStack {
                ScrollViewReader { proxy in
                    HStack(spacing: 100) {
                        ScrollView {
                            form.padding(.horizontal, 44).padding(.vertical, 40)
                        }
                        .scrollIndicators(.hidden)
                        .scrollClipDisabled()
                        guidance.frame(width: 480, alignment: .leading)
                    }
                    .padding(.horizontal, 76)
                    .focusScope(formScope)
                    .task(id: pendingFocus) {
                        guard let target = pendingFocus, editing == nil else { return }
                        proxy.scrollTo(target, anchor: .center)
                        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                        guard pendingFocus == target, editing == nil else { return }
                        focus = target; resetFocus(in: formScope); pendingFocus = nil
                    }
                }
            }
        }
        .presentationBackground(Color.black)
        .defaultFocus($focus, preferred)
        .onAppear {
            if let existing {
                name = existing.name; kind = existing.kind; address = existing.address.absoluteString
                username = existing.username; password = existing.password; output = existing.output; allowHTTP = existing.allowHTTP
                preferred = kind == .xtream ? "xtream" : "m3u"; focus = preferred
            }
        }
        .onDisappear { submission?.cancel() }
        .onExitCommand { submission?.cancel(); dismiss() }
    }
    private var guidance: some View {
        VStack(alignment: .leading, spacing: 26) {
            Image(systemName: kind == .playlist ? "list.bullet.rectangle" : "person.crop.rectangle")
                .font(.system(size: 68, weight: .medium))
            Text(existing == nil ? "إضافة مصدر" : "تعديل المصدر").font(.title.bold())
            Text(kind == .playlist
                 ? "أدخل رابط قائمة M3U الذي حصلت عليه من مزوّد الخدمة."
                 : "أدخل عنوان الخادم وبيانات اشتراك Xtream. اختر HLS لتوافق أفضل مع Apple TV.")
                .font(.body).fixedSize(horizontal: false, vertical: true)
            Divider()
            Label("يمكنك الكتابة باستخدام iPhone عند ظهور إشعار لوحة المفاتيح.", systemImage: "iphone")
            Label("تُحفظ بيانات الاشتراك على Apple TV في Keychain ولا تُزامَن مع حسابك.", systemImage: "lock")
        }
        .font(.callout)
        .foregroundStyle(.white.opacity(0.86))
        .multilineTextAlignment(.leading)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("طريقة الإضافة").font(.headline)
            HStack(spacing: 28) {
                Button { kind = .playlist; preferred = "m3u"; message = nil } label: { Label("M3U", systemImage: kind == .playlist ? "checkmark.circle.fill" : "link") }
                    .focused($focus, equals: "m3u")
                    .prefersDefaultFocus(preferred == "m3u", in: formScope).accessibilityIdentifier("tv.iptv.form.m3u")
                Button { kind = .xtream; preferred = "xtream"; message = nil } label: { Label("Xtream", systemImage: kind == .xtream ? "checkmark.circle.fill" : "person.crop.rectangle") }
                    .focused($focus, equals: "xtream")
                    .prefersDefaultFocus(preferred == "xtream", in: formScope).accessibilityIdentifier("tv.iptv.form.xtream")
            }.buttonStyle(.bordered)
            Text("بيانات المصدر").font(.headline).padding(.top, 10)
            input(.name)
            input(.address)
            if kind == .xtream {
                input(.username)
                input(.password)
                Picker("صيغة البث", selection: $output) {
                    Text("HLS (m3u8) — مفضّل").tag(IPTVSource.Output.hls)
                    Text("MPEG-TS (ts)").tag(IPTVSource.Output.transportStream)
                }.focused($focus, equals: "output")
                .prefersDefaultFocus(preferred == "output", in: formScope)
                .id("output")
            }
            Divider().padding(.vertical, 4)
            Toggle("السماح باتصال HTTP لهذا المصدر", isOn: $allowHTTP)
                .focused($focus, equals: "allowHTTP")
                .prefersDefaultFocus(preferred == "allowHTTP", in: formScope)
                .id("allowHTTP").accessibilityIdentifier("tv.iptv.form.allowHTTP")
            Text("استخدم HTTPS متى أمكن. اتصال HTTP غير مشفّر وقد يكشف بيانات الاشتراك.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message).foregroundStyle(.red).accessibilityIdentifier("tv.iptv.form.error")
            }
            HStack(spacing: 32) {
                Button(submitting ? "جارٍ الاتصال…" : "اتصال وحفظ", action: connect)
                    .disabled(submitting || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (kind == .xtream && (username.isEmpty || password.isEmpty)))
                    .focused($focus, equals: "save").accessibilityIdentifier("tv.iptv.form.save")
                Button("إلغاء") { submission?.cancel(); dismiss() }
                    .focused($focus, equals: "cancel").accessibilityIdentifier("tv.iptv.form.cancel")
            }.padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.bordered)
    }
    private func editor(_ field: Field) -> some View {
        let session = editorID
        return TVIPTVFieldEditor(title: title(field), value: value(field), contentType: contentType(field),
                          returnKey: field == .password || (field == .address && kind == .playlist) ? .done : .next,
                          secure: field == .password) { text, submitted in
            guard session == editorID, editing == field else { return }
            switch field {
            case .name: name = text
            case .address: address = text
            case .username: username = text
            case .password: password = text
            }
            let target = submitted ? next(field) : field.rawValue
            preferred = target
            editing = nil
            pendingFocus = target
        }
        .id(session)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(0.02)
        .allowsHitTesting(false)
    }
    private func contentType(_ field: Field) -> UITextContentType? {
        switch field {
        case .name: return nil
        case .address: return .URL
        case .username: return .username
        case .password: return .password
        }
    }
    private func title(_ field: Field) -> String {
        switch field {
        case .name: return "اسم المصدر"
        case .address: return kind == .playlist ? "رابط قائمة M3U" : "عنوان خادم Xtream"
        case .username: return "اسم المستخدم"
        case .password: return "كلمة المرور"
        }
    }
    private func value(_ field: Field) -> String {
        switch field { case .name: return name; case .address: return address; case .username: return username; case .password: return password }
    }
    private func next(_ field: Field) -> String {
        switch field { case .name: return "address"; case .address: return kind == .xtream ? "username" : "allowHTTP"
        case .username: return "password"; case .password: return "output" }
    }
    private func input(_ field: Field) -> some View {
        let title = self.title(field), value = self.value(field)
        let display = field == .password && !value.isEmpty ? "••••" : value
        return Button { pendingFocus = nil; editorID = UUID(); editing = field } label: {
            HStack { Text(title).layoutPriority(1); Spacer(); Text(display).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        }
        .background {
            if editing == field { editor(field) }
        }
        .id(field.rawValue).focused($focus, equals: field.rawValue)
        .prefersDefaultFocus(preferred == field.rawValue, in: formScope)
        .accessibilityLabel(title).accessibilityValue(field == .password ? (value.isEmpty ? "" : "محفوظة") : display)
        .privacySensitive(field != .name).accessibilityIdentifier("tv.iptv.form." + field.rawValue)
    }
    private func connect() {
        guard !submitting else { return }
        message = nil
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 8192, username.count <= 1024, password.count <= 4096 else {
            message = "بيانات المصدر أطول من الحد المدعوم."; return
        }
        guard let url = URL(string: text.contains("://") ? text : "https://" + text) else {
            message = "أدخل رابط HTTP أو HTTPS صالحًا لهذا المصدر."; return
        }
        do {
            let source = try IPTVSource(id: existing?.id ?? UUID().uuidString, name: name, kind: kind, address: url,
                username: kind == .xtream ? username.trimmingCharacters(in: .whitespacesAndNewlines) : "",
                password: kind == .xtream ? password : "", output: output, allowHTTP: allowHTTP)
            submitting = true
            submission = Task { @MainActor in
                defer { submitting = false }
                do { try await store.connectAndSave(source); try Task.checkCancellation(); dismiss() }
                catch { if !Task.isCancelled { message = store.safeMessage(error) } }
            }
        } catch { message = store.safeMessage(error) }
    }
}
