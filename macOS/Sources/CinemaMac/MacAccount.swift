import SwiftUI
import CinemaCore
import Security

extension LibraryStore {
    // Preserve the old keys for rollback. Migrate only into the signed-out library.
    func migrateMac(_ defaults:UserDefaults = .standard) {
        guard !defaults.bool(forKey:"mac.library.migrated") else{return}
        if defaults.data(forKey:"ios.local.favorites.v1")==nil,let data=defaults.data(forKey:"saved"),
           let saved=try? JSONDecoder().decode([Media].self,from:data) {
            for item in saved.reversed() where !isFavorite(item) {toggle(item)}
        }
        if let data=defaults.data(forKey:"history"),progress.isEmpty,
           let old=try? JSONDecoder().decode([Record].self,from:data) {
            for record in old.reversed() {
                var item=record.media
                if item.episode>0 {item.seriesID=record.parent.id}
                save(item,seconds:record.seconds,duration:record.duration)
            }
        }
        defaults.set(true,forKey:"mac.library.migrated")
    }
    func resume(_ item:Media)->Double {
        guard let entry=progress[item.id],!entry.completed else{return 0}
        return entry.seconds
    }
    var continuing:[Record] {
        recent.compactMap { item in
            guard item.availableOnMac else{return nil}
            var parent=item
            if item.episode>0 && !item.seriesID.isEmpty {
                parent.id=item.seriesID
                parent.episode=0
                parent.episodeTitle=""
                parent.isSeries=true
            }
            return Record(parent:parent,media:item,seconds:resume(item),duration:max(1,progress[item.id]?.duration ?? 0))
        }
    }
}

extension Media {
    var availableOnMac:Bool {
        guard let owner=try? ContentSource.owner(of:id) else{return false}
        return !isExternal || ContentSource(rawValue:owner.id) != nil
    }
}

private enum LoginVault {
    static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "CinemaMac")+".firebase",
         kSecAttrAccount as String:"session"]
    }
    static func load()->CloudSession? {
        var q=query
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var value:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&value)==errSecSuccess,let data=value as? Data else{return nil}
        return try? JSONDecoder().decode(CloudSession.self,from:data)
    }
    static func store(_ session:CloudSession?)->Bool {
        guard let session else {
            let code=SecItemDelete(query as CFDictionary)
            return code==errSecSuccess || code==errSecItemNotFound
        }
        guard let data=try? JSONEncoder().encode(session) else{return false}
        let fields=[kSecValueData as String:data]
        let code=SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if code != errSecItemNotFound {return code==errSecSuccess}
        var item=query
        item[kSecValueData as String]=data
        item[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary,nil)==errSecSuccess
    }
}

@MainActor final class MacAccount:ObservableObject {
    @Published private(set) var session:CloudSession?
    @Published private(set) var profiles=[CloudProfile]()
    @Published private(set) var profile:String?
    @Published private(set) var busy=false
    @Published var message=""
    @Published private(set) var status=""
    @Published private(set) var loaded=false
    private weak var library:LibraryStore?
    private let defaults=UserDefaults.standard
    private var pending=[String:String]()
    private var known=[String:String]()
    private var timer:Task<Void,Never>?
    private var sender:Task<Void,Never>?
    private var refresh:Task<Void,Never>?
    private var latest:Date?
    private var lastProfiles=Date.distantPast
    private var foreground=true
    var namespace:String? {
        guard let session,session.verified,let profile else{return nil}
        return session.uid+"."+profile
    }
    private let client:CloudClient? = {
        guard let url=Bundle.main.url(forResource:"GoogleService-Info",withExtension:"plist"),
              let config=NSDictionary(contentsOf:url),
              let key=config["API_KEY"] as? String,let project=config["PROJECT_ID"] as? String,
              let bundle=config["BUNDLE_ID"] as? String else{return nil}
        return CloudClient(config:CloudConfig(apiKey:key,projectID:project,bundleID:bundle))
    }()
    var configured:Bool {client != nil}
    func start(_ store:LibraryStore) async {
        guard library==nil else{return}
        store.migrateMac()
        library=store
        store.recordSink={ [weak self] edits in self?.enqueue(edits) }
        if !defaults.bool(forKey:"signedOut") {session=LoginVault.load()}
        if let session,session.verified {switchProfile(defaults.string(forKey:"profile."+session.uid))}
        active(true)
    }
    func active(_ active:Bool) {
        foreground=active
        timer?.cancel()
        guard active else {schedule(urgent:true);return}
        guard session?.verified == true else{return}
        requestRefresh()
        timer=Task { [weak self] in
            while !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(15))} catch {return}
                self?.requestRefresh()
            }
        }
    }
    // Coalesce navigation and activation. Never discard a refresh during an upload.
    func requestRefresh() {
        guard foreground,session?.verified==true,refresh==nil else{return}
        refresh=Task { [weak self] in
            while self?.busy==true {
                do {try await Task.sleep(for:.milliseconds(200))} catch {return}
            }
            guard let self,!Task.isCancelled else{return}
            defer {self.refresh=nil}
            if self.foreground {await self.sync(automatic:true)}
        }
    }
    private func run(_ action:() async throws->Void) async {
        guard !busy else{return}
        busy=true;message=""
        defer {busy=false}
        do {try await action()}
        catch is CancellationError {}
        catch CloudError.auth(let code) where ["TOKEN_EXPIRED","INVALID_REFRESH_TOKEN","USER_DISABLED","USER_NOT_FOUND"].contains(code) && session != nil {
            signOut();message="انتهت الجلسة. سجّل الدخول من جديد."
        }
        catch {message=error.localizedDescription.replacingOccurrences(of:"الآيفون",with:"الماك")}
    }
    private func store(_ value:CloudSession) {
        session=value
        let saved=LoginVault.store(value)
        defaults.set(!saved,forKey:"signedOut")
        if !saved {message="تعذّر حفظ الجلسة في سلسلة المفاتيح."}
    }
    func login(email:String,password:String,register:Bool) async {
        guard let client,session==nil else{return}
        let email=email.trimmingCharacters(in:.whitespacesAndNewlines)
        await run {
            if register {
                let value=try await client.signUp(email:email,password:password)
                store(value)
                try await client.sendVerification(value)
                message="افتح رابط التأكيد المرسل إلى بريدك."
            } else {
                let value=try await client.signIn(email:email,password:password)
                store(value)
                if value.verified {switchProfile(defaults.string(forKey:"profile."+value.uid))}
            }
        }
        active(true)
    }
    func reset(_ email:String) async {
        await run {
            try await client?.sendPasswordReset(email:email.trimmingCharacters(in:.whitespacesAndNewlines))
            message="تحقّق من بريدك لإعادة تعيين كلمة المرور."
        }
    }
    func logout() async {
        guard !busy else{return}
        if !pending.isEmpty {await sync(pushOnly:true)}
        if session != nil {signOut()}
    }
    private func signOut() {
        timer?.cancel()
        refresh?.cancel();refresh=nil
        defaults.set(true,forKey:"signedOut")
        switchProfile(nil)
        session=nil;profiles=[];loaded=false;message=""
        if !LoginVault.store(nil) {message="تعذّر حذف الجلسة من سلسلة المفاتيح."}
    }
    private func switchProfile(_ id:String?) {
        sender?.cancel();sender=nil
        profile=id;known=[:];status="";latest=nil
        library?.switchTo(account:namespace)
        pending=namespace.flatMap{defaults.dictionary(forKey:"pending."+$0) as? [String:String]} ?? [:]
    }
    private func savePending(){
        guard let namespace else{return}
        defaults.set(pending,forKey:"pending."+namespace)
    }
    private func enqueue(_ changes:[String:String]){
        guard namespace != nil else{return}
        var urgent=false
        for (key,value) in changes where !key.contains("ext:") && known[key] != value {
            pending[key]=value;known[key]=value
            if !key.hasPrefix("playback/") {urgent=true}
        }
        savePending()
        schedule(urgent:urgent)
    }
    func schedule(urgent:Bool) {
        guard !pending.isEmpty,urgent || sender==nil else{return}
        sender?.cancel()
        sender=Task { [weak self] in
            do {try await Task.sleep(for:.seconds(urgent ? 1:30))} catch {return}
            self?.sender=nil
            if self?.busy==true {self?.schedule(urgent:true);return}
            await self?.sync(pushOnly:true)
        }
    }
    func sync(select:String?=nil,create:Bool=false,resend:Bool=false,pushOnly:Bool=false,automatic:Bool=false) async {
        guard let client,var user=session else{return}
        await run {
            if user.needsRefresh {user=try await client.refresh(user);store(user)}
            if !user.verified {
                if resend {try await client.sendVerification(user);message="أُعيد إرسال رابط التأكيد.";return}
                guard try await client.isVerified(user) else{message="أكّد بريدك أولاً، ثم اضغط «تحقّقت من البريد».";return}
                user=try await client.refresh(user);user.verified=true;store(user);active(true)
            }
            let checkProfiles = !loaded || (!pushOnly && (!automatic || Date().timeIntervalSince(lastProfiles)>=180))
            if checkProfiles {
                if create && loaded && profiles.isEmpty {
                    try await client.createProfile(user,id:UUID().uuidString.lowercased(),name:"الملف الشخصي")
                }
                profiles=try await client.profiles(user)
                loaded=true;lastProfiles=Date()
                var next=select ?? profile
                if next==nil && profiles.count==1 {next=profiles[0].id}
                if !profiles.contains(where:{$0.id==next}) {next=nil}
                if next != profile {switchProfile(next)}
                defaults.set(next,forKey:"profile."+user.uid)
            }
            guard let profile else{return}
            if automatic && !checkProfiles,let latest {
                // A failed lightweight query falls back to a full read on the next attempt.
                self.latest=nil
                let newest=try await client.latestChange(user,profile:profile)
                self.latest=latest
                if latest==newest && (pending.isEmpty || sender != nil) {return}
            }
            if !pending.isEmpty && (!automatic || sender==nil) {
                let batch=pending
                do {try await client.write(batch,session:user,profile:profile)}
                catch {
                    status="التغييرات محفوظة على الماك بانتظار المزامنة."
                    throw error
                }
                for (key,value) in batch where pending[key]==value {pending[key]=nil}
                savePending()
            }
            if !pushOnly {
                let records=try await client.records(user,profile:profile)
                latest=records.compactMap(\.updatedAt).max() ?? .distantPast
                known=Dictionary(records.map{($0.key,$0.value)},uniquingKeysWith:{a,_ in a})
                known.merge(pending){_,local in local}
                let local=pending.map {CloudRecord(key:$0.key,value:$0.value,updatedAt:Date())}
                library?.applyRemote(records.filter{pending[$0.key]==nil}+local)
            }
            status=(pushOnly ? "أُرسلت التغييرات " : "تمت المزامنة ")+Date().formatted(date:.omitted,time:.shortened)
        }
    }
}
