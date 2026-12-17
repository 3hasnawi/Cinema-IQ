import SwiftUI
import CinemaCore

struct AccountControls:View {
    @ObservedObject var account:MacAccount
    @State private var showLogin=false
    @State private var confirmLogout=false
    var body:some View {
        if !account.configured {
            Text("إعداد المزامنة غير متوفر في هذه النسخة.")
        } else if let user=account.session {
            LabeledContent("الحساب"){Text(user.email).textSelection(.enabled)}
            Group {
                if !user.verified {
                    HStack {
                        Button("تحقّقت من البريد"){Task{await account.sync()}}
                        Button("إعادة إرسال التأكيد"){Task{await account.sync(resend:true)}}
                    }
                } else {
                    if account.loaded && account.profiles.isEmpty {
                        Button("إنشاء ملف شخصي"){Task{await account.sync(create:true)}}
                    } else if !account.profiles.isEmpty {
                        Picker("الملف الشخصي",selection:Binding(get:{account.profile ?? ""},set:{ id in
                            if !id.isEmpty {Task{await account.sync(select:id)}}
                        })){
                            if account.profile==nil {Text("اختر ملفاً").tag("")}
                            ForEach(account.profiles){p in Text(p.name).tag(p.id)}
                        }
                    }
                    HStack {
                        Button("مزامنة الآن"){Task{await account.sync()}}
                        Text(account.status).foregroundStyle(.secondary)
                    }
                }
                Button("تسجيل الخروج"){confirmLogout=true}
                    .confirmationDialog("الرجوع إلى مكتبة هذا الماك؟",isPresented:$confirmLogout){
                        Button("تسجيل الخروج"){Task{await account.logout()}}
                        Button("إلغاء",role:.cancel){}
                    } message:{Text("ستبقى التغييرات غير المرسلة محفوظة لهذا الحساب حتى تدخل إليه مجدداً.")}
            }.disabled(account.busy)
            if account.busy {ProgressView().controlSize(.small)}
            if !account.message.isEmpty {Text(account.message).foregroundStyle(.secondary)}
        } else {
            HStack {
                Label("حساب Cinema iQ",systemImage:"person.crop.circle")
                Spacer()
                Button("تسجيل الدخول"){account.message="";showLogin=true}.buttonStyle(GlassActionStyle())
            }.sheet(isPresented:$showLogin){LoginSheet(account:account)}
        }
    }
}

private struct LoginSheet:View {
    @ObservedObject var account:MacAccount
    @Environment(\.dismiss) private var dismiss
    @State private var email=""
    @State private var password=""
    @State private var register=false
    @FocusState private var focus:Field?
    private enum Field {case email,password}
    private var valid:Bool {email.contains("@") && !password.isEmpty && (!register || password.count>=6)}
    private func submit(){
        guard valid,!account.busy else{return}
        Task {
            await account.login(email:email,password:password,register:register)
            password=""
            if account.session != nil {dismiss()} else {focus = .password}
        }
    }
    var body:some View {
        VStack(spacing:16){
            Image(nsImage:logo).resizable().frame(width:62,height:62).clipShape(RoundedRectangle(cornerRadius:14))
            Text("حساب Cinema iQ").font(.title2.bold())
            Text("استخدم حسابك في تطبيق أندرويد لمزامنة قائمتك وتقدّم المشاهدة. تبقى مكتبة الماك منفصلة.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            Picker("الحساب",selection:$register){
                Text("تسجيل الدخول").tag(false)
                Text("حساب جديد").tag(true)
            }.pickerStyle(.segmented).labelsHidden().onChange(of:register){_,_ in
                password="";account.message="";focus = .email
            }
            VStack(alignment:.leading,spacing:8){
                Text("البريد الإلكتروني")
                TextField("name@example.com",text:$email).textContentType(.username)
                    .focused($focus,equals:.email).onSubmit{focus = .password}
                    .environment(\.layoutDirection,.leftToRight)
                Text(register ? "كلمة المرور (٦ أحرف على الأقل)" : "كلمة مرور Cinema iQ")
                SecureField("",text:$password).textContentType(register ? .newPassword:.password)
                    .focused($focus,equals:.password).onSubmit(submit).environment(\.layoutDirection,.leftToRight)
            }.textFieldStyle(.roundedBorder).controlSize(.large)
            if !register {
                Button("نسيت كلمة المرور؟"){Task{await account.reset(email)}}.buttonStyle(.link).disabled(!email.contains("@"))
            }
            if !account.message.isEmpty {Text(account.message).fixedSize(horizontal:false,vertical:true)}
            HStack {
                Button("إلغاء"){dismiss()}.keyboardShortcut(.cancelAction)
                Spacer()
                if account.busy {ProgressView().controlSize(.small)}
                Button(register ? "إنشاء الحساب":"دخول",action:submit).buttonStyle(.borderedProminent).disabled(!valid)
            }
        }.padding(28).frame(width:420).disabled(account.busy).interactiveDismissDisabled(account.busy)
        .onAppear{focus = .email}.onDisappear{password=""}
    }
}

struct AboutCinema:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:12){
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:104,height:104)
            Text("Cinema iQ").font(.largeTitle.bold())
            let info=Bundle.main.infoDictionary ?? [:]
            Text("الإصدار \(info["CFBundleShortVersionString"] as? String ?? "")  ·  البناء \(info["CFBundleVersion"] as? String ?? "")")
                .foregroundStyle(.secondary)
            Divider()
            Text("تطوير").foregroundStyle(.secondary)
            Text("Emad Hasnawi").font(.headline)
            Button("تم"){dismiss()}.buttonStyle(GlassActionStyle()).keyboardShortcut(.defaultAction)
        }.padding(28).frame(width:340)
    }
}
