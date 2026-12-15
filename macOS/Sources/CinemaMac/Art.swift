import SwiftUI
import CinemaCore
import ImageIO
import AVKit

// NSCache supports concurrent reads. Reuse decoded artwork on the first frame of a transition.
final class ArtworkMemory: @unchecked Sendable {
    static let shared = ArtworkMemory()
    let cache = NSCache<NSString,CGImage>()
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
    private init() {
        cache.totalCostLimit = 24*1024*1024
        cache.countLimit = 85
        pressure.setEventHandler { [weak self] in self?.cache.removeAllObjects() }
        pressure.resume()
    }
    static func maintain(_ cache:URLCache = .shared, defaults:UserDefaults = .standard, now:Date = Date()) {
        let key="mac.httpCache.cleaned"
        let last=defaults.object(forKey:key) as? Date
        if last==nil || now.timeIntervalSince(last ?? now)>=7*86400 || cache.currentDiskUsage>cache.diskCapacity {
            cache.removeAllCachedResponses()
            defaults.set(now,forKey:key)
        }
    }
    func lookup(_ address:String, _ pixels:Int)->CGImage? {
        cache.object(forKey:"\(pixels):\(address)" as NSString)
    }
}

actor Thumbnails {
    static let shared = Thumbnails()
    private let cache = ArtworkMemory.shared.cache
    func get(_ address:String, _ pixels:Int) async -> CGImage? {
        let key = "\(pixels):\(address)" as NSString
        if let found = cache.object(forKey:key) { return found }
        guard let url = URL(string:address), url.scheme == "https",
              let (data,_) = try? await URLSession.shared.data(for:URLRequest(url:url, cachePolicy:.returnCacheDataElseLoad,timeoutInterval:9)),
              !Task.isCancelled, let source = CGImageSourceCreateWithData(data as CFData,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:pixels,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else {return nil}
        cache.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
        return image
    }
}
struct Art:View {
    let url:String
    var backup = ""
    var size = 420
    var fit = false
    var label = ""
    @State private var bitmap:CGImage?
    var body:some View {
        GeometryReader { g in
            Group {
                if let bitmap = bitmap ?? ArtworkMemory.shared.lookup(url,size) ?? ArtworkMemory.shared.lookup(backup,size) {
                    Image(decorative:bitmap,scale:1).resizable().aspectRatio(contentMode:fit ? .fit : .fill)
                } else if !label.isEmpty {
                    Text(label).font(.system(size:39,weight:.heavy)).lineLimit(2).minimumScaleFactor(0.45)
                } else { Color.white.opacity(0.045) }
            }.frame(width:g.size.width,height:g.size.height,alignment:fit ? .leading : .center).clipped()
        }.task(id:url+backup) {
            if let cached=ArtworkMemory.shared.lookup(url,size) {bitmap=cached;return}
            bitmap=nil
            var result = await Thumbnails.shared.get(url,size)
            if result == nil && !Task.isCancelled { result = await Thumbnails.shared.get(backup,size) }
            if !Task.isCancelled { bitmap=result }
        }.onDisappear {bitmap=nil}
    }
}
struct Surface:NSViewRepresentable {
    let player:AVPlayer
    var controls=true
    var fill=false
    final class Coordinator:NSObject,AVPlayerViewPictureInPictureDelegate {
        // Closing the last window would end the session and terminate the app.
        func playerViewShouldAutomaticallyDismissAtPicture(inPictureStart playerView:AVPlayerView)->Bool {false}
    }
    func makeCoordinator()->Coordinator {Coordinator()}
    func makeNSView(context:Context)->AVPlayerView {
        let v=AVPlayerView()
        v.controlsStyle=controls ? .inline : .none
        // Full screen belongs to the window so the subtitle and source controls stay with the video.
        v.showsFullScreenToggleButton=false
        if controls {v.pictureInPictureDelegate=context.coordinator}
        v.allowsPictureInPicturePlayback=controls
        v.videoGravity=controls && !fill ? .resizeAspect : .resizeAspectFill
        v.player=player
        return v
    }
    func updateNSView(_ v:AVPlayerView,context:Context) { if v.player !== player { v.player=player };v.videoGravity=controls && !fill ? .resizeAspect : .resizeAspectFill }
    static func dismantleNSView(_ v:AVPlayerView,coordinator:Coordinator) { v.player?.pause();v.player=nil }
}
struct Banner:View {
    let item:Media
    let opening:Bool
    @EnvironmentObject private var slot:PreviewSlot
    @State private var token=UUID()
    private var previewKey:String {(detailed ? "details-":"home-")+item.id}
    @State private var clip:String?
    @State private var unavailable=false
    @State private var manual=false
    @State private var visible=false
    private var heroHeight:CGFloat { detailed ? 422:390 }
    @State private var extraID:String?
    @State private var extraURL:URL?
    var youtube:String? {item.youtubeTrailerID ?? extraID ?? brand?.trailerStreams?.first?.ytId}
    var direct:URL? {item.trailerURL ?? extraURL}
    var enabled:Bool {visible && !opening && phase == .active && (autoTrailer || manual)}
    let detailed:Bool
    let saved:Bool
    let play:()->Void
    let more:(Media)->Void
    private func openDetails(){
        var work=item
        work.trailerURL=direct
        work.youtubeTrailerID=youtube
        work.artworkIMDbID=work.artworkIMDbID ?? brand?.imdb_id
        stop()
        more(work)
    }
    let save:()->Void
    var step:((Int)->Void)?
    @State var brand:TVBranding?
    @State var preview:AVPlayer?
    @State var ready=false
    @AppStorage("silent") var silent=true
    @AppStorage("autoTrailer") var autoTrailer=true
    @Environment(\.scenePhase) var phase
    // Only the media extends behind the shelf. Keep foreground layout and hit targets fixed.
    private var heroBackground:some View {
        let overlap:CGFloat = 146
        let blendHeight:CGFloat = overlap+82
        return ZStack(alignment:.bottom) {
            Art(url:[brand?.wide ?? "",item.backdrop,item.poster].first{!$0.isEmpty} ?? "",backup:item.poster,size:1600)
            if let id=clip {
                GeometryReader { box in
                    let height=max(box.size.height,box.size.width*9/16)
                    YouTubePreview(video:id,muted:!ready || silent,slot:slot,token:token){event in
                        guard slot.owns(token),clip==id else{return}
                        if event=="playing" {withAnimation(.easeInOut(duration:0.45)){ready=true}}
                        if event=="muted" && ready && !silent {silent=true}
                        if event=="ended" || event=="blocked" || event.hasPrefix("error"){
                            unavailable=event != "ended"
                            stop()
                            manual=false
                        }
                    }
                    .id(id)
                    .frame(width:height*16/9,height:height)
                    .position(x:box.size.width/2,y:box.size.height/2)
                    .task(id:id){
                        try? await Task.sleep(for:.seconds(14))
                        if !Task.isCancelled && !ready && clip==id {unavailable=true;stop();manual=false}
                    }
                }.opacity(ready ? 1:0).allowsHitTesting(false).accessibilityHidden(true)
            }
            if let preview,ready { Surface(player:preview,controls:false).allowsHitTesting(false).transition(.opacity) }
            LinearGradient(colors:[.black.opacity(0.78),.black.opacity(0.44),.clear],startPoint:.trailing,endPoint:.leading).environment(\.layoutDirection,.leftToRight)
            Rectangle().fill(.ultraThinMaterial)
                .frame(height:blendHeight)
                .mask(LinearGradient(stops:[
                    .init(color:.clear,location:0),
                    .init(color:.black.opacity(0.16),location:0.22),
                    .init(color:.black.opacity(0.85),location:0.55),
                    .init(color:.black,location:0.78)
                ],startPoint:.top,endPoint:.bottom))
            LinearGradient(stops:[
                .init(color:ink.opacity(0),location:0),
                .init(color:ink.opacity(0.12),location:0.24),
                .init(color:ink.opacity(0.54),location:0.50),
                .init(color:ink.opacity(0.80),location:0.72),
                .init(color:ink,location:1)
            ],startPoint:.top,endPoint:.bottom)
            .frame(height:blendHeight)
        }
        .frame(height:heroHeight+overlap).clipped()
        .frame(height:heroHeight,alignment:.top)
        .allowsHitTesting(false)
    }

    var body:some View {
        ZStack(alignment:.leading) {
            heroBackground
            VStack(alignment:.leading,spacing:13) {
                Art(url:brand?.mark ?? "",size:680,fit:true,label:item.enTitle.isEmpty ? item.title : item.enTitle).frame(width:310,height:88).shadow(radius:8)
                HStack {
                    Text(item.isSeries ? "مسلسل":"فيلم")
                    Text(item.macFacts)
                    if let rating = [brand?.imdbRating ?? "",item.rating].first(where:{(Double($0) ?? 0)>0}) {Text("★ "+rating).foregroundStyle(.orange)}
                }.font(.headline)
                Text(item.overview.isEmpty ? brand?.description ?? "" : item.overview).font(.custom("Cairo-Regular",size:14)).foregroundStyle(.white.opacity(0.86)).lineLimit(detailed ? 4:3).frame(maxWidth:410,alignment:.leading)
                HStack {
                    Button(action:play){HStack{Image(systemName:"play.fill").background(GeometryReader{proxy in let rect=proxy.frame(in:.named("desktop"));Color.clear.preference(key:WatchPoint.self,value:CGPoint(x:rect.midX,y:rect.midY))});Text("مشاهدة")}}.buttonStyle(GlassActionStyle(prominent:true))
                    if !detailed {Button(action:openDetails){Label("التفاصيل",systemImage:"info.circle")}.buttonStyle(GlassActionStyle())}
                    Button(action:save){Image(systemName:saved ? "checkmark":"plus")}.help("قائمتي").accessibilityLabel(saved ? "إزالة من قائمتي":"إضافة إلى قائمتي")
                    if ready { Button {silent.toggle();preview?.isMuted=silent} label:{Image(systemName:silent ? "speaker.slash":"speaker.wave.2")}.accessibilityLabel(silent ? "تشغيل صوت الإعلان":"كتم الإعلان") }
                    if clip != nil || preview != nil {
                        Button {stop();manual=false} label:{Image(systemName:"xmark")}.help("إغلاق الإعلان").accessibilityLabel("إغلاق الإعلان")
                    } else if unavailable,let video=youtube,let url=URL(string:"https://www.youtube.com/watch?v="+video) {
                        Button {NSWorkspace.shared.open(url)} label:{Label("فتح يوتيوب",systemImage:"arrow.up.right")}.buttonStyle(GlassActionStyle())
                    } else if youtube != nil || direct != nil {
                        Button {if enabled {begin()} else {manual=true}} label:{Label("الإعلان",systemImage:"film")}.buttonStyle(GlassActionStyle())
                    }
                }.buttonStyle(GlassNavigationStyle())
            }.foregroundStyle(.white).environment(\.colorScheme,.dark).padding(.horizontal,38).padding(.top,12)
            if let step {
                HStack(spacing:8) {Spacer()
                    ForEach([-1,1],id:\.self){ n in Button {step(n)} label:{Label(n==1 ? "التالي":"السابق",systemImage:n==1 ? "chevron.left":"chevron.right")}}
                }.buttonStyle(GlassNavigationStyle()).padding(30).padding(.bottom,22).frame(maxHeight:.infinity,alignment:.bottom)
            }
        }
        .frame(maxWidth:.infinity).frame(height:heroHeight)
        .onGeometryChange(for:Bool.self){proxy in
            proxy.frame(in:.named("desktop")).maxY > proxy.size.height*0.64
        } action:{ inView in
            visible=inView
            if !inView {stop();manual=false}
        }
        .task(id:item.id){
            if item.youtubeTrailerID==nil && item.trailerURL==nil && !detailed && !item.isExternal,
               let info=try? await SourceClient().detail(item), !Task.isCancelled {
                extraID=info.0.youtubeTrailerID;extraURL=info.0.trailerURL
            }
        }.task(id:item.id + ":" + (item.artworkIMDbID ?? "") + ":" + item.year){
            guard !item.isExternal else{return}
            var id=item.artworkIMDbID
            if id==nil {id=await IMDbHeroPoster.identifier(item)}
            if let id,let match=await TVBranding.fetch(id:id,series:item.isSeries),!Task.isCancelled {brand=match}
        }.task(id:"\(enabled)-\(item.id)-\(direct?.absoluteString ?? "")-\(youtube ?? "")"){
            guard enabled else{stop();manual=false;return}
            guard clip==nil && preview==nil else{return}
            if !manual {try? await Task.sleep(for:.milliseconds(direct == nil ? 650:4000))}
            if !Task.isCancelled && enabled && preview==nil && clip==nil {begin()}
        }.task(id:preview.map{ObjectIdentifier($0)}){
            guard let p=preview else{return}
            let limit=Date().addingTimeInterval(10)
            while !Task.isCancelled && p.currentItem?.status != .failed {
                do {try await Task.sleep(for:.milliseconds(300))}catch{return}
                guard preview === p,slot.owns(token) else{return}
                if p.timeControlStatus == .playing && !ready {withAnimation {ready=true}}
                if !ready && Date()>limit {break}
                if let length=p.currentItem?.duration.seconds,length.isFinite && p.currentTime().seconds >= length-0.4 {stop();return}
            }
            if !Task.isCancelled,preview === p,slot.owns(token) {stop();showYouTube()}
        }.task(id:ready){
            guard ready && !manual && autoTrailer else{return}
            do {try await Task.sleep(for:.seconds(25))}catch{return}
            stop()
        }.onDisappear {stop()}
    }
    func stop(){
        slot.release(token)
        preview=nil;clip=nil;ready=false
    }
    func showYouTube(){
        guard enabled,let youtube,slot.acquire(token,for:previewKey) else{return}
        clip=youtube
    }
    func begin(){
        guard enabled,clip==nil,preview==nil else{return}
        unavailable=false
        if let direct {
            guard slot.acquire(token,for:previewKey) else{return}
            let p=AVPlayer(url:direct)
            slot.attach(p,to:token)
            p.isMuted=silent;preview=p;p.play()
        }
        else {showYouTube()}
    }
}
