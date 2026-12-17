import SwiftUI
import CinemaCore
#if CIQ_UPDATER
import Sparkle
#endif
let ink=Color(nsColor:NSColor(name:nil){appearance in
    appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        ? NSColor(srgbRed:0.175,green:0.20,blue:0.245,alpha:1)
        : NSColor(srgbRed:0.975,green:0.968,blue:0.95,alpha:1)
})
let logo=NSImage(contentsOf:Bundle.main.url(forResource:"Logo",withExtension:"png")!)!
final class Delegate:NSObject,NSApplicationDelegate {
    #if CIQ_UPDATER
    private(set) var updates:SPUStandardUpdaterController?
    #endif
    func applicationDidFinishLaunching(_ notification:Notification){
        #if CIQ_UPDATER
        updates=SPUStandardUpdaterController(startingUpdater:true,updaterDelegate:nil,userDriverDelegate:nil)
        #endif
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
@main struct CinemaDesktop:App {
    @AppStorage("appearance") var appearance="system"
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    init(){
        #if DEBUG
        ExternalProviders.set([.demo])
        #else
        if UserDefaults.standard.string(forKey:"source") == "ext:demo" {
            UserDefaults.standard.set("cinemana",forKey:"source")
        }
        #endif
        URLCache.shared=URLCache(memoryCapacity:4_000_000,diskCapacity:48_000_000)
        ArtworkMemory.maintain()
    }
    var body:some Scene {
        Window("Cinema iQ",id:"main"){
            Desktop().frame(minWidth:820,minHeight:560).environment(\.layoutDirection,.rightToLeft).preferredColorScheme(appearance=="system" ? nil : appearance=="day" ? .light:.dark).tint(.orange)
        }.defaultSize(width:1180,height:765).windowStyle(.hiddenTitleBar)
        #if CIQ_UPDATER
        .commands {
            CommandGroup(after:.appInfo) {
                Button("التحقق من وجود تحديثات…"){delegate.updates?.checkForUpdates(nil)}
            }
        }
        #endif
    }
}
struct Desktop:View {
    @StateObject private var library=LibraryStore()
    @StateObject private var account=MacAccount()
    @State private var about=false
    let client=SourceClient()
    let names=["الرئيسية","الأفلام","المسلسلات","قائمتي","تابع المشاهدة","الإعدادات"]
    @AppStorage("appearance") var appearance="system"
    @AppStorage("source") var source="cinemana"
    @AppStorage("silent") var silent=true
    @AppStorage("autoTrailer") var autoTrailer=true
    @AppStorage("autoNext") var autoNext=true
    @AppStorage("quality") var quality="auto"
    @State var point:CGPoint?
    @State var heroVisible=false
    @State var opening=true
    @StateObject private var previewSlot=PreviewSlot()
    @State private var minimized=false
    @Environment(\.scenePhase) private var phase
    private var previewTarget:String? {
        guard !opening,!editingSearch,!minimized,phase == .active,playing == nil else{return nil}
        if let selected {return "details-"+selected.id}
        if home,let hero {return "home-"+hero.id}
        return nil
    }
    private let sidebarWidth:CGFloat = 216
    @State var collapsed=false
    @State var busy=false
    @State var page=0
    @State var index=0
    @State var season=0
    @State var retry=0
    @State var query=""
    @State private var searchScope = SearchScope.all
    @State var message=""
    @State private var editingSearch=false
    @State var rows=[Shelf]()
    @State var heroes=[Media]()
    @State private var cursor:CardPosition?
    @State private var gridWidth:CGFloat = 800
    @State private var shelfWidth:CGFloat = 0
    @State private var catalogs = [Int:Catalog]()
    @State private var travel = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var routeID:String { "\(source):\(page):\(selected?.id ?? "")" }
    private var pageMotion:Animation? {
        reduceMotion ? nil : .timingCurve(0.2,0.8,0.22,1,duration:0.26)
    }
    private var routeTransition:AnyTransition {
        .asymmetric(insertion:.opacity.combined(with:.offset(travel)),removal:.opacity)
    }
    private var favorites:[Media] {library.favorites.filter(\.availableOnMac)}
    private var history:[Record] {library.continuing}
    @State var selected:Media?
    @State var seasons=[Season]()
    @State var playing:Session?
    @State var pending=false
    @State var loadError=false
    private struct Location {
        let page: Int
        let query: String
        var scope: SearchScope = .all
        let item: Media?
        let season: Int
        var position:CardPosition? = nil
    }
    @State private var past = [Location]()
    @State private var future = [Location]()
    @State private var cardWidth: CGFloat = 147
    @State private var fillVideo = false
    private var location: Location { Location(page:page,query:query,scope:searchScope,item:selected,season:season,position:cursor) }
    var provider:ContentSource {ContentSource(rawValue:source) ?? .cinemana}
    var hero:Media? {heroes.indices.contains(index) ? heroes[index] : nil}
    var home:Bool {page==0}
    var body:some View {
        ZStack {
            if let s=playing {
                let owner=account.namespace
                Screening(session:s,fill:fillVideo,start:library.resume(s.media),save:{ record in
                    if owner==account.namespace {remember(record)}
                },exit:{playing=nil},advance:{playing=Session(parent:s.parent,media:$0,queue:s.queue)}).id(s.id).environment(\.colorScheme,.dark)
            } else {
                HStack(spacing:0){
                    if !collapsed {sidebar.transition(.move(edge:.leading).combined(with:.opacity))}
                    ZStack(alignment:.topLeading){
                        ink
                        ZStack {
                            ScrollViewReader { reader in
                            ScrollView {
                                LazyVStack(alignment:.leading,spacing:21){
                                    if let item=selected {details(item)}
                                    else if home {homeView}
                                    else if page==5 {settings}
                                    else {grid}
                                }.padding(.bottom,25)
                            }
                            .onChange(of:cursor,initial:true) { old,position in
                                if old==nil && position==nil {return}
                                withAnimation(reduceMotion ? nil:.easeOut(duration:0.17)) {
                                    if let position {
                                        if position.row=="grid" {reader.scrollTo(position)}
                                        else {reader.scrollTo(position.row)}
                                    } else if home || selected != nil {reader.scrollTo("banner",anchor:.top)}
                                }
                            }
                            }
                            .id(routeID)
                            .transition(routeTransition)
                        }
                        .animation(pageMotion,value:routeID)
                        HStack(spacing:8) {
                            Button {withAnimation(pageMotion){collapsed.toggle()}} label:{
                                Label(collapsed ? "إظهار القائمة الجانبية":"إخفاء القائمة الجانبية",systemImage:"sidebar.right")
                            }.keyboardShortcut("s",modifiers:[.control,.command])
                            if selected != nil || !home || !past.isEmpty {
                                Button(action:back){Label("رجوع",systemImage:"chevron.right")}
                                    .help("رجوع").keyboardShortcut(.cancelAction)
                            }
                            if !future.isEmpty {
                                Button(action:forward){Label("تقدّم",systemImage:"chevron.left")}.help("تقدّم")
                            }
                            Button(action:beginSearch){Label("بحث",systemImage:"magnifyingglass")}
                                .help("بحث  ⌘F").keyboardShortcut("f")
                        }
                        .buttonStyle(GlassNavigationStyle())
                        .padding(.horizontal,18).padding(.top,32).opacity(editingSearch ? 0:1)
                    }
                    .clipped()
                    .onGeometryChange(for:CGFloat.self){$0.size.width} action:{shelfWidth=$0}
                }.disabled(editingSearch).accessibilityHidden(editingSearch)
                if editingSearch {
                    CinemaSearch(scope:$searchScope,query:$query,client:client,source:provider,close:closeSearch) { item in
                        open(item,false)
                        closeSearch()
                    }
                    .padding(.leading,collapsed ? 0:sidebarWidth)
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture(perform:closeSearch))
                    .transition(.opacity.combined(with:.offset(y:-10)))
                    .zIndex(2)
                }
            }
            if opening { Opening(point:point){opening=false}.onTapGesture{opening=false} }
        }.animation(reduceMotion ? nil:.easeOut(duration:0.17),value:editingSearch).ignoresSafeArea().onExitCommand(perform:back)
        .background {
            if !opening && !editingSearch { Trackpad(route:playing == nil ? routeID:"player",swipe:swipe,gridMove:moveGrid,zoom:zoom) }
            if !opening && !editingSearch && playing == nil {
                NavigationKeys(route:routeID,handle:cardKey,search:beginSearch)
            }
        }
        .environmentObject(previewSlot)
        .onChange(of:previewTarget,initial:true){_,key in previewSlot.focus(key)}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.willMiniaturizeNotification)){ note in
            guard let window=note.object as? NSWindow,!(window is NSPanel) else{return}
            ArtworkMemory.shared.cache.removeAllObjects()
            minimized=true
            previewSlot.focus(nil)
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didDeminiaturizeNotification)){ note in
            guard let window=note.object as? NSWindow,!(window is NSPanel) else{return}
            minimized=false
        }
        .onDisappear {previewSlot.focus(nil)}
        .onChange(of:playing == nil){_,closed in if closed {fillVideo=false}}
        .coordinateSpace(name:"desktop").onPreferenceChange(WatchPoint.self){point=$0}
        .task(id:source+String(retry)){await load()}
        .task {await account.start(library)}
        .onChange(of:account.namespace){_,_ in
            playing=nil;pending=false;cursor=nil
            if page==3 || page==4 {selected=nil}
            past=[];future=[]
        }
        .onChange(of:phase){_,value in
            if value == .active {ArtworkMemory.maintain()}
            account.active(value == .active)
        }
        .onChange(of:page){_,target in
            if target==3 || target==4 {account.requestRefresh()}
        }
        .onChange(of:playing == nil){_,closed in if closed {account.schedule(urgent:true);account.requestRefresh()}}
        .sheet(isPresented:$about){AboutCinema()}
        .task(id:selected?.id){await detail()}
    }
    var sidebar:some View {
        CinemaSidebar(names:names,page:page,provider:provider,navigate:{ i in
            travel = selected != nil ? CGSize(width:32,height:0) : CGSize(width:0,height:i>page ? 16:-16)
            if i != page || selected != nil {push()}
            cursor=nil;page=i;query="";selected=nil;pending=false
        },switchSource:{ next in
            guard source != next.id else{return}
            past=[];future=[];pending=false;query="";page=0;selected=nil
            cursor=nil;travel = .zero;catalogs=[:];source=next.id
        }).frame(width:sidebarWidth)
    }
    var settings:some View {
        Form {
            Section("الحساب والمزامنة"){AccountControls(account:account)}
            Section("مظهر التطبيق"){
                Picker("النمط",selection:$appearance){
                    Text("حسب النظام").tag("system")
                    Text("نهاري").tag("day")
                    Text("ليلي").tag("night")
                }.pickerStyle(.segmented)
            }
            Section("العرض"){Toggle("تشغيل الإعلان تلقائياً",isOn:$autoTrailer);Toggle("كتم الإعلان",isOn:$silent)}
            Section("المشغّل"){
                LabeledContent("الجودة المفضلة") {
                    GlassChoice(title:"الجودة المفضلة",symbol:"slider.horizontal.3",
                                options:VideoQuality.allCases.map(\.rawValue),selection:$quality) {
                        VideoQuality(rawValue:$0)?.title ?? "تلقائي"
                    }
                }
                Toggle("تشغيل الحلقة التالية",isOn:$autoNext)
            }
            Button {past=[];future=[];page=0;editingSearch=false;opening=true} label:{Label("إعادة عرض الانترو",systemImage:"arrow.counterclockwise")}.buttonStyle(GlassActionStyle())
            Button {about=true} label:{Label("حول التطبيق",systemImage:"info.circle")}.buttonStyle(GlassActionStyle())
        }.formStyle(.grouped).frame(height:650).padding(.top,60)
    }
    @ViewBuilder var homeView:some View {
        if let hero {
            banner(hero,false).highPriorityGesture(DragGesture(minimumDistance:14).onEnded { drag in
                let dx=drag.translation.width
                if abs(dx)>42 && abs(dx)>abs(drag.translation.height)*1.5 {moveHero(dx>0 ? 1:-1)}
            }).id(hero.id).transition(.opacity)
                .onGeometryChange(for:Bool.self){ proxy in
                    proxy.frame(in:.named("desktop")).maxY > proxy.size.height * 0.64
                } action:{ heroVisible=$0 }
                .id("banner")
        } else if rows.isEmpty {status.padding(.top,140)}
        else {Text("استكشف").font(.largeTitle.bold()).padding(.top,65).padding(.horizontal,30)}
        ForEach(homeShelves){shelf($0)}
    }
    @ViewBuilder var status:some View {
        if home && busy {ProgressView().frame(maxWidth:.infinity)}
        else {VStack {Text(!home || message.isEmpty ? "لا توجد أعمال هنا بعد":message);Button {retry+=1} label:{Label("إعادة المحاولة",systemImage:"arrow.clockwise")}.buttonStyle(GlassActionStyle())}.frame(maxWidth:.infinity)}
    }
    private struct Strip:Identifiable {
        let id:String
        let title:String
        let items:[Media]
        var wide=false
        var castCount=0
        var count:Int {max(castCount,items.count)}
    }
    private var homeShelves:[Strip] {
        var strips=rows.filter{!$0.items.isEmpty}.map{Strip(id:"home-"+$0.id,title:$0.title,items:$0.items)}
        if !history.isEmpty {strips.insert(Strip(id:"continue",title:"تابع المشاهدة",items:history.map(\.parent),wide:true),at:0)}
        return strips
    }
    private var gridItems:[Media] {
        page==3 ? favorites : page==4 ? history.map(\.parent) : (catalogs[page]?.items ?? [])
    }
    private var strips:[Strip] {
        if let m=selected {
            var list=[Strip]()
            if let episodes=seasons.first(where:{$0.id==season})?.episodes,!episodes.isEmpty {
                list.append(Strip(id:"episodes",title:"الحلقات",items:episodes,wide:true))
            }
            if !m.catalogCast.isEmpty {
                list.append(Strip(id:"cast",title:"طاقم العمل",items:[],castCount:m.catalogCast.count))
            }
            if let r=rows.first(where:{$0.items.contains(where:{$0.id==m.id})}) ?? rows.first(where:{$0.items.first?.isSeries==m.isSeries}) {
                let others=r.items.filter{$0.id != m.id}
                if !others.isEmpty {list.append(Strip(id:"related",title:"من نفس التصنيف",items:others))}
            }
            return list
        }
        if home {return homeShelves}
        return gridItems.isEmpty ? []:[Strip(id:"grid",title:"",items:gridItems,wide:page==4)]
    }
    private func moveGrid(_ origin:CardPosition,_ delta:Int) {
        guard selected==nil,!gridItems.isEmpty else{return}
        let i=cursor?.index ?? origin.index
        cursor=CardPosition(row:"grid",index:min(gridItems.count-1,max(0,i+delta)))
    }
    private func cardKey(_ code:UInt16,_ pointer:CardPosition?,_ repeated:Bool)->Bool {
        let horizontal=code==123 || code==124
        let delta=code==123 || code==125 ? 1:-1
        let enter=code==36 || code==76
        let list=strips
        let onHero=home && selected==nil && heroVisible
        let start=cursor ?? (horizontal ? pointer:nil)
        if start==nil && onHero && horizontal {
            if !repeated {moveHero(delta)}
            return true
        }
        guard let first=list.first else{return false}
        guard let start,let row=list.firstIndex(where:{$0.id==start.row}) else {
            guard !enter,code != 126 else{return false}
            cursor=CardPosition(row:first.id,index:0)
            return true
        }
        let strip=list[row]
        guard strip.count>0 else{return false}
        let i=min(start.index,strip.count-1)
        if enter {
            if !repeated && strip.items.indices.contains(i) {open(strip.items[i],strip.wide)}
        } else if horizontal || strip.id=="grid" {
            let columns=max(1,Int((gridWidth+15)/(cardWidth+15)))
            let step=horizontal ? 1:columns
            cursor=CardPosition(row:strip.id,index:min(strip.count-1,max(0,i+delta*step)))
        } else if list.indices.contains(row+delta) {
            let next=list[row+delta]
            cursor=CardPosition(row:next.id,index:min(i,next.count-1))
        } else if delta<0 {cursor=nil}
        return true
    }
    @ViewBuilder private func card(_ m:Media,_ pos:CardPosition,_ wide:Bool,_ record:Record?,_ play:Bool)->some View {
        Tile(m:m,wide:wide,record:record){cursor=pos;open(m,play)}
            .overlay {
                if cursor==pos {
                    RoundedRectangle(cornerRadius:14).inset(by:-4).stroke(Color.orange,lineWidth:2.5)
                        .allowsHitTesting(false)
                }
            }.background(CardRegion(route:routeID,row:pos.row,index:pos.index)).id(pos)
    }
    var grid:some View {
        let section=page
        let records=section==4 ? history:[]
        let list=page==4 ? records.map(\.parent):gridItems
        return VStack(alignment:.leading){
            Text(names[page]).font(.largeTitle.bold())
            if list.isEmpty && (page>2 || catalogs[page]?.ended == true) {
                Text("لا توجد أعمال هنا بعد").foregroundStyle(.secondary).padding(.top,55)
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:cardWidth),spacing:15)],spacing:18){
                ForEach(Array(list.enumerated()),id:\.element.id){ i,m in
                    card(m,CardPosition(row:"grid",index:i),section==4,section==4 ? records[i]:nil,section==4)
                        .task(id:catalogRetry) {
                            if i == list.count-1 {await loadCatalog(target:section,count:list.count)}
                        }
                }
            }.onGeometryChange(for:CGFloat.self){$0.size.width} action:{gridWidth=$0}
            if page==1 || page==2 {
                if catalogs[page]?.failed == true {
                    Button {catalogs[page]?.failed=false;catalogRetry+=1} label:{
                        Label("تعذّر التحميل، أعد المحاولة",systemImage:"arrow.clockwise")
                    }.buttonStyle(GlassActionStyle()).frame(maxWidth:.infinity)
                } else if list.isEmpty && catalogs[page]?.ended != true {
                    ProgressView().frame(maxWidth:.infinity).task {await loadCatalog(target:section,count:0)}
                }
            }
        }.padding(.horizontal,30).padding(.top,60)
    }
    private func shelf(_ strip:Strip)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(strip.title).font(.title2.bold()).padding(.horizontal,30)
            ScrollViewReader { reader in
                ScrollView(.horizontal,showsIndicators:false){
                    LazyHStack(alignment:.top,spacing:14){
                        ForEach(Array(strip.items.enumerated()),id:\.element.id){ i,m in
                            card(m,CardPosition(row:strip.id,index:i),strip.wide,strip.wide ? history.first{$0.parent.id==m.id}:nil,strip.wide)
                                .frame(width:strip.wide ? cardWidth*1.61:cardWidth)
                        }
                    }.scrollTargetLayout().padding(.horizontal,30).padding(.vertical,7)
                        .frame(minWidth:shelfWidth,alignment:.leading)
                }.background(CardRegion(route:routeID,row:strip.id))
                .modifier(CardDrag(ids:strip.items.indices.map{CardPosition(row:strip.id,index:$0)}))
                .onChange(of:cursor,initial:true){_,pos in
                    guard let pos,pos.row==strip.id else{return}
                    withAnimation(reduceMotion ? nil:.easeOut(duration:0.16)){reader.scrollTo(pos,anchor:.center)}
                }
            }
        }.id(strip.id)
    }
    func moveHero(_ delta:Int){
        guard heroes.count>1 else{return}
        withAnimation(.easeInOut(duration:0.25)){
            index=(index+delta+heroes.count)%heroes.count
        }
    }
    func banner(_ m:Media,_ full:Bool)->some View {
        Banner(item:m,opening:previewTarget == nil,detailed:full,saved:favorites.contains{$0.id==m.id},play:{if full {start(m)}else{open(m,true)}},more:{open($0,false)},save:{
            library.toggle(m)
        },step:full || heroes.count<2 ? nil:moveHero)
    }
    @ViewBuilder func details(_ m:Media)->some View {
        banner(m,true).id("banner")
        if loadError {Text("تعذّر تحميل التفاصيل من المصدر").padding(.horizontal,30)}
        if pending {ProgressView().padding(.horizontal,30)}
        if !seasons.isEmpty {
            GlassChoice(title:"اختيار الموسم",symbol:"rectangle.stack",options:seasons.map(\.id),
                        selection:Binding(get:{season},set:{cursor=nil;season=$0})){ "الموسم \($0)" }
                .padding(.horizontal,30)
            if let episodes=strips.first(where:{$0.id=="episodes"}) {shelf(episodes)}
        }
        if !m.catalogCast.isEmpty {
            VStack(alignment:.leading,spacing:12) {
                Text("طاقم العمل").font(.title2.bold()).padding(.horizontal,30)
                GeometryReader { bounds in
                    ScrollViewReader { reader in
                        ScrollView(.horizontal,showsIndicators:false) {
                            LazyHStack(alignment:.top,spacing:8) {
                                ForEach(Array(m.catalogCast.enumerated()),id:\.element.id) { i,person in
                                    let pos=CardPosition(row:"cast",index:i)
                                    Portrait(person:person)
                                        .overlay(alignment:.top) {
                                            if cursor==pos {
                                                Circle().inset(by:-4).stroke(Color.orange,lineWidth:2.5)
                                                    .frame(width:94,height:94)
                                            }
                                        }
                                        .background(CardRegion(route:routeID,row:"cast",index:i))
                                        .id(pos)
                                }
                            }.scrollTargetLayout().padding(.horizontal,16).padding(.vertical,6)
                                .frame(minWidth:bounds.size.width,alignment:.leading)
                        }
                        .background(CardRegion(route:routeID,row:"cast"))
                        .modifier(CardDrag(ids:m.catalogCast.indices.map{CardPosition(row:"cast",index:$0)}))
                        .onChange(of:cursor,initial:true){_,pos in
                            guard let pos,pos.row=="cast" else{return}
                            withAnimation(reduceMotion ? nil:.easeOut(duration:0.16)){reader.scrollTo(pos,anchor:.center)}
                        }
                    }
                }.frame(height:146)
            }.id("cast")
        }
        if let related=strips.first(where:{$0.id=="related"}) {shelf(related)}
    }
    func open(_ m:Media,_ play:Bool){
        if play,m.episode>0,let selected {playing=Session(parent:selected,media:m,queue:seasons.flatMap(\.episodes));return}
        if selected?.id==m.id {if play {start(m)};return}
        travel=CGSize(width:-36,height:0)
        push();cursor=nil;season=0;pending=play;seasons=[];loadError=false;selected=m
    }
    func start(_ m:Media){
        let queue=seasons.flatMap(\.episodes)
        let recent=history.first{$0.parent.id==m.id}
        if m.isSeries && queue.isEmpty {loadError=true;return}
        let target=queue.first{$0.id==recent?.media.id} ?? queue.first ?? m
        playing=Session(parent:m,media:target,queue:queue)
    }
    func remember(_ record:Record){
        var item=record.media
        if item.episode>0 && item.seriesID.isEmpty {item.seriesID=record.parent.id}
        let queue=seasons.flatMap(\.episodes)
        let next=queue.firstIndex(where:{$0.id==item.id}).flatMap { $0+1<queue.count ? queue[$0+1]:nil }
        library.save(item,seconds:record.seconds,duration:record.duration,
                     completed:record.duration-record.seconds<=4,next:next)
    }
    func beginSearch(){
        guard !opening else{return}
        pending=false
        editingSearch=true
    }
    private func closeSearch(){
        editingSearch=false
        query="";searchScope = .all
    }
    private func push(){
        past.append(location)
        if past.count > 30 {past.removeFirst()}
        future=[]
    }
    private func restore(_ target:Location){
        pending=false;loadError=false
        page=target.page;query=target.query;searchScope=target.scope;editingSearch = !query.isEmpty
        if selected?.id != target.item?.id {seasons=[]}
        selected=target.item;season=target.season;cursor=target.position
    }
    func back(){
        if opening {opening=false;return}
        if playing != nil {playing=nil;return}
        if editingSearch {closeSearch();return}
        travel=CGSize(width:36,height:0)
        if let previous=past.popLast() {future.append(location);restore(previous)}
        else if !home || selected != nil {future.append(location);restore(Location(page:0,query:"",item:nil,season:0))}
    }
    private func forward(){
        guard playing == nil,let next=future.popLast() else{return}
        travel=CGSize(width:-36,height:0)
        past.append(location);restore(next)
    }
    private func swipe(_ direction:Int){
        if direction>0 {back()} else {forward()}
    }
    private func zoom(_ amount:CGFloat?){
        if playing != nil {fillVideo=amount.map{$0>0} ?? !fillVideo;return}
        if let amount {cardWidth=min(245,max(112,cardWidth+(amount>0 ? 24 : -24)))}
        else {cardWidth=cardWidth==147 ? 207:147}
    }
    func detail() async {
        guard let m=selected else{return}
        let info=try? await client.detail(m)
        guard !Task.isCancelled else{return}
        var work=info?.0 ?? m
        if work.isSeries {work.episode=0}
        // Preserve preview metadata when the provider sends only episode details.
        work.artworkIMDbID=work.artworkIMDbID ?? m.artworkIMDbID
        work.trailerURL=work.trailerURL ?? m.trailerURL
        work.youtubeTrailerID=work.youtubeTrailerID ?? m.youtubeTrailerID
        if work.enTitle.isEmpty {work.enTitle=m.enTitle}
        if work.year.isEmpty {work.year=m.year}
        seasons=info?.1 ?? []
        if !seasons.contains(where:{$0.id==season}) {season=seasons.first?.id ?? 0}
        selected=work;loadError=info==nil || (work.isSeries && seasons.isEmpty)
        if pending {pending=false;if !work.isSeries || !seasons.isEmpty {start(work)}}
    }
    func load() async {
        rows=[];heroes=[];index=0;busy=true;message=""
        let src=provider
        let found=(try? await client.home(src,prioritizeFeaturedMovies:true)) ?? []
        guard !Task.isCancelled else{return}
        rows=found;busy=false
        if found.isEmpty {message="تعذّر الاتصال بـ\(src.title). جرّب مصدراً آخر.";return}
        heroes=Array(FeaturedMovies.select(from:found).prefix(6))
        if heroes.isEmpty {heroes=Array(found.flatMap(\.items).prefix(6))}
        async let a=TVTrends.candidates(found,series:false,source:src)
        async let b=TVTrends.candidates(found,series:true,source:src)
        let lists=await [a,b]
        var picks=[Media]()
        for i in 0..<6 {
            for list in lists where list.indices.contains(i) {
                if Task.isCancelled{return}
                if let p=await TVTrends.resolve(list[i],preference:.automatic),!Task.isCancelled,!picks.contains(where:{$0.id==p.item.id}){
                    picks.append(p.item)
                    if picks.count>=2 && (heroes.first?.id==picks.first?.id || (index==0 && selected==nil)) {heroes=picks}
                }
            }
            if picks.count>=6 {break}
        }
    }
    @State private var catalogRetry=0
    @MainActor private func loadCatalog(target:Int,count:Int) async {
        guard target==1 || target==2,page==target,selected==nil else{return}
        let src=provider
        var catalog=catalogs[target] ?? Catalog()
        guard !catalog.ended,!catalog.failed,catalog.items.count==count else{return}
        do {
            let batch=try await client.catalog(src,series:target==2,query:"",page:catalog.next)
            catalog.append(batch,source:src)
        } catch {catalog.failed=true}
        guard !Task.isCancelled,provider==src,page==target,(catalogs[target]?.items.count ?? 0)==count else{return}
        catalogs[target]=catalog
    }
}
struct Tile:View {
    let m:Media
    let wide:Bool
    let record:Record?
    let action:()->Void
    @State var hover=false
    var body:some View {
        Button(action:action){
            VStack(alignment:.leading,spacing:6){
                Art(url:wide ? m.backdrop:m.poster,backup:wide ? m.poster:m.backdrop,size:wide ? 520:360,fit:wide && m.backdrop.isEmpty).aspectRatio(wide ? 16/9:0.68,contentMode:.fit)
                    .overlay(alignment:.bottom){if let record {ProgressView(value:record.seconds/record.duration).padding(8)}}
                    .clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(.white.opacity(hover ? 0.8:0.08),lineWidth:2))
                Text(wide && record==nil && m.episode>0 ? "الحلقة \(m.episode)  "+m.episodeTitle:m.title).lineLimit(1).font(.headline)
                Text(record?.media.macFacts ?? m.macFacts).lineLimit(1).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).offset(y:hover ? -3:0).onHover{v in withAnimation(.easeOut(duration:0.15)){hover=v}}
    }
}
struct Portrait:View {
    let person:TMDBPerson
    @State var url=""
    var body:some View{
        VStack(spacing:8) {Art(url:url,size:220).frame(width:94,height:94).clipShape(Circle());Text(person.name).lineLimit(2).multilineTextAlignment(.center)}.frame(width:122).task{url=person.photo.isEmpty ? await IMDbHeroPoster.portrait(person.name) ?? "":person.photo}
    }
}

extension Media {
    var macFacts:String {
        if episode>0 && !isSeries {return subtitle}
        var length=duration
        if let raw=Double(duration),raw.isFinite,raw>0,raw<1000000 {
            let minutes=Int((raw/60).rounded())
            length=minutes>0 ? "\(minutes) د" : ""
        }
        return [year,length,quality].filter{!$0.isEmpty}.joined(separator:" · ")
    }
}

// A local monitor also receives arrows when the embedded trailer owns first responder.
private struct NavigationKeys:NSViewRepresentable {
    let route:String
    let handle:(UInt16,CardPosition?,Bool)->Bool
    let search:()->Void
    final class Anchor:NSView {
        var route=""
        var monitor:Any?
        var handle:((UInt16,CardPosition?,Bool)->Bool)?
        var search:(()->Void)?
    }
    func makeNSView(context:Context)->Anchor {
        let anchor=Anchor()
        anchor.route=route;anchor.handle=handle;anchor.search=search
        anchor.monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown){[weak anchor] event in
            guard let anchor, let window=anchor.window, window.isKeyWindow, event.window === window,
                  !(window.firstResponder is NSTextView) else{return event}
            if event.keyCode==3 && event.modifierFlags.intersection([.command,.option,.shift,.control]) == .command {
                if !event.isARepeat {anchor.search?()}
                return nil
            }
            guard event.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty,
                  [123,124,125,126,36,76].contains(event.keyCode) else{return event}
            let pointer=CardRegion.Marker.at(window.mouseLocationOutsideOfEventStream,in:window,route:anchor.route)
            return anchor.handle?(event.keyCode,pointer,event.isARepeat)==true ? nil:event
        }
        return anchor
    }
    func updateNSView(_ view:Anchor,context:Context){view.route=route;view.handle=handle;view.search=search}
    static func dismantleNSView(_ view:Anchor,coordinator:()){
        if let monitor=view.monitor {NSEvent.removeMonitor(monitor)}
        view.monitor=nil
        view.handle=nil;view.search=nil
    }
}
