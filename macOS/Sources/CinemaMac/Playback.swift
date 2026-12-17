import SwiftUI
import CinemaCore
import AVKit

struct Session:Identifiable {
    let parent:Media
    let media:Media
    let queue:[Media]
    var id:String {media.id}
}
struct Record:Codable {
    var parent:Media
    var media:Media
    var seconds:Double
    var duration:Double
}
let introService=IntroDBClient(cacheURL:URL.cachesDirectory.appendingPathComponent("CinemaMacSegments.json"))
struct Screening:View {
    let session:Session
    let fill:Bool
    let start:Double
    let save:(Record)->Void
    let exit:()->Void
    let advance:(Media)->Void
    private enum Panel { case quality, subtitles }
    @State private var panel:Panel?
    @State private var lastActivity=Date()
    @State private var idle=false
    @State private var player=AVPlayer()
    private var visible:Bool { !idle || panel != nil || paused || failed || current == nil }
    private func wake(){
        lastActivity=Date()
        if idle { idle=false }
    }
    @State private var streams=[StreamChoice]()
    @State private var current:StreamChoice?
    @State private var preparing:StreamChoice?
    @State private var qualityTask:Task<Void,Never>?
    @State private var qualityError=false
    @State private var tracks=[SubtitleTrack]()
    @State private var selection:SubtitleTrack?
    @State private var cues=[SubtitleCue]()
    @State private var line=""
    @State private var segments=SkipSegments()
    @State private var skip:Double?
    @State private var ending=false
    @State private var failed=false
    @State private var streamError:CinemaError?
    private var failureMessage:String {
        if streamError == .unsupportedVideo {
            return "صيغة الفيديو غير مدعومة بمشغّل الماك. جرّب نسخة MP4 أو مصدراً آخر."
        }
        return streamError?.errorDescription ?? "تعذّر تشغيل البث من المصدر"
    }
    @State private var retryID=0
    @State private var reconnecting=false
    @State private var checkpoint:Double?
    @State private var shouldResume=true
    @State private var finished=false
    @State private var stalledSince:Date?
    @State private var paused=false
    @State private var arrowTarget:Double?
    @State private var heldArrow:UInt16?
    @State private var repeatTask:Task<Void,Never>?
    @MainActor private func finishArrow() {
        repeatTask?.cancel()
        repeatTask=nil
        heldArrow=nil
        defer {arrowTarget=nil}
        guard let target=arrowTarget,!finished,!failed,!reconnecting,player.currentItem?.status == .readyToPlay else{return}
        shouldResume=true
        seek(target)
        player.play()
        wake()
    }
    @MainActor private func arrow(_ key:UInt16,_ down:Bool,_ repeated:Bool)->Bool {
        if !down {
            guard heldArrow==key else{return false}
            finishArrow()
            return true
        }
        guard panel==nil,!failed,!reconnecting,!finished else{return false}
        guard !repeated,heldArrow != key else{return true}
        let time=player.currentTime().seconds
        guard let duration=player.currentItem?.duration.seconds,duration.isFinite,duration>0,time.isFinite else{return true}
        repeatTask?.cancel()
        heldArrow=key
        let step:Double=key==124 ? 10 : -10
        arrowTarget=min(duration,max(0,(arrowTarget ?? time)+step))
        wake()
        // Preview locally while held. Only the final target needs a network seek.
        repeatTask=Task { @MainActor in
            do {
                try await Task.sleep(for:.milliseconds(340))
                while let target=arrowTarget,!Task.isCancelled {
                    let next=min(duration,max(0,target+step))
                    if next==target {return}
                    arrowTarget=next
                    try await Task.sleep(for:.milliseconds(160))
                }
            } catch {return}
        }
        return true
    }
    @State private var mark=""
    @AppStorage("height") var height=0.16
    @AppStorage("fontSize") var fontSize=26.0
    @AppStorage("quality") var quality="auto"
    @AppStorage("autoNext") var autoNext=true
    var next:Media? {
        guard let i=session.queue.firstIndex(where:{$0.id==session.id}),i+1<session.queue.count else{return nil}
        return session.queue[i+1]
    }
    func seek(_ t:Double) {
        guard t.isFinite,t>=0 else{return}
        checkpoint=t
        player.seek(to:CMTime(seconds:t,preferredTimescale:600),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    private func advanceOnce(_ media:Media){
        guard !finished else{return}
        finished=true
        player.pause()
        advance(media)
    }
    func persist(){
        let t=player.currentTime().seconds
        guard t.isFinite,t>2,let d=player.currentItem?.duration.seconds,d.isFinite,d>0 else{return}
        save(Record(parent:session.parent,media:session.media,seconds:t,duration:d))
    }
    private func cancelQuality(){
        qualityTask?.cancel()
        qualityTask=nil
        preparing=nil
    }
    // Keep AVKit attached to the playing item until the replacement is ready.
    @MainActor private func changeQuality(_ stream:StreamChoice){
        cancelQuality()
        qualityError=false
        guard stream != current,let original=player.currentItem else{return}
        preparing=stream
        qualityTask=Task { @MainActor in
            let item=AVPlayerItem(url:stream.url)
            item.preferredForwardBufferDuration=3
            let staging=AVPlayer(playerItem:item)
            staging.isMuted=true
            defer {staging.replaceCurrentItem(with:nil)}
            let deadline=ContinuousClock.now.advanced(by:.seconds(22))
            while !Task.isCancelled && !finished && player.currentItem === original && !reconnecting {
                if item.status == .failed || ContinuousClock.now>=deadline {
                    preparing=nil;qualityError=true;wake()
                    return
                }
                if item.status == .readyToPlay {
                    let time=player.currentTime().seconds
                    guard time.isFinite else{preparing=nil;return}
                    let resume=player.timeControlStatus != .paused
                    staging.replaceCurrentItem(with:nil)
                    select(stream,time,resume:resume,prepared:item)
                    return
                }
                do {try await Task.sleep(for:.milliseconds(100))} catch {return}
            }
            if !Task.isCancelled {preparing=nil}
        }
    }
    func select(_ s:StreamChoice,_ t:Double,resume:Bool=true,prepared:AVPlayerItem?=nil){
        cancelQuality()
        qualityError=false
        failed=false;current=s
        shouldResume=resume
        stalledSince=nil
        if t.isFinite && t>=0 {checkpoint=t}
        if !resume {player.pause()}
        let item=prepared.map{AVPlayerItem(asset:$0.asset)} ?? AVPlayerItem(url:s.url)
        item.preferredForwardBufferDuration=12
        player.replaceCurrentItem(with:item)
        if t.isFinite,t>0 {seek(t)}
        if resume {player.play()}
    }
    // Retain the most recent playback position separately from the less frequent disk saves.
    @MainActor private func runPlayback() async {
        var retries=0
        var lastSaved=checkpoint ?? start
        var stableSince:Date?
        while !Task.isCancelled && !finished {
            let list:[StreamChoice]
            do {
                list=try await SourceClient().streams(session.media)
                streamError=nil
            } catch {
                guard !Task.isCancelled else{return}
                streamError=error as? CinemaError
                if streamError == .unsupportedVideo {
                    reconnecting=false;failed=true;wake()
                    return
                }
                list=[]
            }
            guard !Task.isCancelled else{return}
            streams=list
            let preference=VideoQuality(rawValue:quality) ?? .automatic
            if let first=list.first(where:{$0.quality==current?.quality}) ?? preference.select(from:list) {
                select(first,checkpoint ?? start,resume:shouldResume)
                var attempted=Set<String>()
                var waitingSince=Date()
                while !Task.isCancelled && !finished {
                    do {try await Task.sleep(for:.milliseconds(240))} catch {return}
                    if !idle && Date().timeIntervalSince(lastActivity)>2.8 {idle=true}
                    guard let item=player.currentItem,let current else{break}
                    let now=Date()
                    let waiting=player.timeControlStatus == .waitingToPlayAtSpecifiedRate || item.status == .unknown
                    if !waiting {waitingSince=now}
                    let timedOut=waiting && now.timeIntervalSince(stalledSince ?? waitingSince)>18
                    if item.status == .failed || timedOut {
                        cancelQuality()
                        stableSince=nil
                        attempted.insert(current.id)
                        reconnecting=true
                        panel=nil
                        if let alt=list.first(where:{!attempted.contains($0.id)}) {
                            select(alt,checkpoint ?? start,resume:shouldResume)
                            waitingSince=now
                            continue
                        }
                        break
                    }
                    guard item.status == .readyToPlay else{continue}
                    if waiting {continue}
                    stalledSince=nil
                    reconnecting=false
                    if stableSince==nil {stableSince=now}
                    if let since=stableSince,now.timeIntervalSince(since)>5 {retries=0;attempted.removeAll()}
                    paused=player.timeControlStatus == .paused
                    let changed=paused == shouldResume
                    shouldResume = !paused
                    let d=item.duration.seconds,t=player.currentTime().seconds
                    guard d.isFinite,d>0,t.isFinite,t>=0 else{continue}
                    checkpoint=t
                    skip=segments.introTarget(at:t,duration:d)
                    ending=segments.offersNext(at:t,duration:d)
                    line=SubtitleCatalog.cue(at:t,in:cues)?.text ?? ""
                    if abs(t-lastSaved)>=3 || (changed && paused) {persist();lastSaved=t}
                }
            }
            guard !Task.isCancelled,!finished else{return}
            player.pause()
            player.replaceCurrentItem(with:nil)
            line="";stableSince=nil
            guard retries<3 else{reconnecting=false;failed=true;wake();return}
            reconnecting=true
            do {try await Task.sleep(for:.seconds(1 << retries))} catch {return}
            retries+=1
        }
    }
    private func panelBinding(_ option:Panel)->Binding<Bool>{
        Binding(get:{panel==option},set:{ shown in
            if shown { panel=option } else if panel==option {panel=nil}
            wake()
        })
    }

    private func icon(_ symbol:String,_ title:String,action:@escaping ()->Void)->some View {
        Button(action:action){
            Image(systemName:symbol)
        }.buttonStyle(GlassNavigationStyle()).help(title).accessibilityLabel(title)
    }

    private var tools:some View {
        HStack(spacing:8) {
            icon("text.bubble","الترجمة"){wake();panel = .subtitles}
                .popover(isPresented:panelBinding(.subtitles),arrowEdge:.top){subtitlePanel}
            if preparing != nil {ProgressView().controlSize(.small).accessibilityLabel("تجهيز الجودة")}
            if qualityError {Text("تعذّر تبديل الجودة").font(.caption)}
            icon("slider.horizontal.3","جودة الفيديو"){wake();panel = .quality}
                .popover(isPresented:panelBinding(.quality),arrowEdge:.top){qualityPanel}
            icon("arrow.up.left.and.arrow.down.right","ملء الشاشة"){NSApp.keyWindow?.toggleFullScreen(nil)}
        }
    }

    private func choice(_ title:String,_ checked:Bool,action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:10){
                Text(title).lineLimit(2)
                Spacer()
                if checked {Image(systemName:"checkmark").fontWeight(.semibold).foregroundStyle(.orange)}
            }.padding(.horizontal,12).frame(minHeight:36)
                .background(.white.opacity(checked ? 0.1:0),in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(checked ? .isSelected:[])
    }
    private var qualityPanel:some View {
        VStack(alignment:.leading,spacing:4){
            Label("جودة الفيديو",systemImage:"slider.horizontal.3").font(.headline).padding(10)
            Divider()
            ForEach(streams){ stream in
                let title=stream.quality.isEmpty ? "تلقائي":stream.quality
                choice(title,stream==current){
                    panel=nil;wake()
                    changeQuality(stream)
                }
            }
        }.padding(10).frame(width:242).environment(\.layoutDirection,.rightToLeft)
    }
    private var subtitlePanel:some View {
        VStack(alignment:.leading,spacing:6){
            Label("الترجمة",systemImage:"text.bubble").font(.headline).padding(9)
            Divider()
            choice("إيقاف",selection==nil){selection=nil;panel=nil;wake()}
            if tracks.isEmpty {
                Text("لا توجد ترجمة خارجية لهذا العمل").font(.callout).foregroundStyle(.secondary).padding(8)
            } else {
                ScrollView {
                    VStack(spacing:3){
                        ForEach(tracks){t in
                            choice(t.title.isEmpty ? t.language:t.title,t==selection){selection=t;panel=nil;wake()}
                        }
                    }
                }.frame(height:min(156,CGFloat(tracks.count)*39))
            }
            Divider()
            VStack(alignment:.leading,spacing:8){
                HStack{Text("ارتفاع الترجمة");Spacer();Text("\(Int((height*100).rounded()))%").monospacedDigit()}
                Slider(value:$height,in:0.05...0.7).accessibilityLabel("ارتفاع الترجمة")
                HStack{Text("حجم الخط");Spacer();Text("\(Int(fontSize))").monospacedDigit()}
                Slider(value:$fontSize,in:14...50).accessibilityLabel("حجم الخط")
            }.padding(10)
        }.padding(10).frame(width:282).environment(\.layoutDirection,.rightToLeft)
    }
    var body:some View {
        GeometryReader { g in
            ZStack {
                Color.black
                Surface(player:player,fill:fill).environment(\.layoutDirection,.leftToRight)
                if let target=arrowTarget {
                    let t=Int(target)
                    Text(String(format:"%02d:%02d:%02d",t/3600,t/60%60,t%60))
                        .font(.title.monospacedDigit()).padding().background(.regularMaterial,in:Capsule())
                        .environment(\.layoutDirection,.leftToRight).allowsHitTesting(false)
                }
                if paused {
                    Art(url:mark,size:620,fit:true,label:session.parent.title)
                        .frame(width:250,height:85).padding(.top,40).padding(.leading,86)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).allowsHitTesting(false)
                }
                if !line.isEmpty {
                    Text(line).font(.system(size:fontSize,weight:.medium)).multilineTextAlignment(.center)
                        .shadow(color:.black,radius:2).padding(5).background(.black.opacity(0.48))
                        .frame(maxWidth:g.size.width*0.82)
                        .padding(.bottom,max(g.size.height*height,visible ? 110:0))
                        .frame(maxHeight:.infinity,alignment:.bottom).allowsHitTesting(false)
                }
                if failed {
                    VStack(spacing:14) {
                        Text(failureMessage).multilineTextAlignment(.center).frame(maxWidth:400)
                        HStack {
                            if streamError != .unsupportedVideo {
                                Button {failed=false;reconnecting=true;retryID+=1} label:{Label("إعادة المحاولة",systemImage:"arrow.clockwise")}
                            }
                            Button(action:exit){Label("رجوع",systemImage:"chevron.right")}
                        }.buttonStyle(GlassActionStyle())
                    }
                        .padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                } else if reconnecting {ProgressView("إعادة الاتصال…")} else if current == nil {ProgressView()}
                if visible {
                    icon("xmark","إغلاق المشغّل",action:exit)
                        .padding(.top,38).padding(.leading,20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                        .transition(.opacity)
                    if current != nil && !failed && !reconnecting {
                        tools.padding(.horizontal,22).padding(.bottom,54)
                            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                            .transition(.opacity)
                    }
                }
                HStack {
                    if let skip,!failed,!reconnecting {Button {seek(skip)} label:{Label("تخطّي المقدمة",systemImage:"forward.end.fill")}}
                    if let next,ending,!failed,!reconnecting {Button {advanceOnce(next)} label:{Label("الحلقة التالية",systemImage:"play.fill")}}
                }.buttonStyle(GlassActionStyle()).padding(.bottom,54).padding(.horizontal,22)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
            }
            .animation(.easeOut(duration:0.2),value:visible)
            .background(PlayerActivity(wake:wake,arrow:arrow,dismissPanel:{
                guard panel != nil else{return false}
                panel=nil;wake();return true
            }))
        }
        .task(id:retryID) {await runPlayback()}
        .onReceive(NotificationCenter.default.publisher(for:AVPlayerItem.didPlayToEndTimeNotification)){ note in
            guard let item=note.object as? AVPlayerItem,item === player.currentItem,
                  autoNext,let next else{return}
            advanceOnce(next)
        }
        .onReceive(NotificationCenter.default.publisher(for:AVPlayerItem.playbackStalledNotification)){ note in
            guard let item=note.object as? AVPlayerItem,item === player.currentItem else{return}
            stalledSince=Date()
        }
        .task {
            let loaded=await SourceClient().subtitles(session.media)
            guard !Task.isCancelled else{return}
            tracks=loaded
            selection=tracks.first{$0.language.hasPrefix("ar")}
        }.task(id:selection){
            cues=[]
            if let selection,let data=try? await SubtitleCatalog.download(selection),!Task.isCancelled {cues=SubtitleCatalog.cues(String(decoding:data,as:UTF8.self))}
        }.task {
            guard !session.parent.isExternal else{return}
            var id=session.parent.artworkIMDbID
            if id==nil {id=await IMDbHeroPoster.identifier(session.parent)}
            guard let id else{return}
            let m=session.media
            segments=await introService.segments(imdbID:id,season:m.season,episode:m.episode,movie:m.episode==0)
            mark=await TVBranding.fetch(id:id,series:session.parent.isSeries)?.mark ?? ""
            if let end=segments.introEnd,let url=current?.url,!Task.isCancelled,let refined=await IntroFade.refinedEnd(url:url,end:end){segments.introEnd=refined}
        }.onDisappear {cancelQuality();repeatTask?.cancel();heldArrow=nil;arrowTarget=nil;persist();player.pause();player.replaceCurrentItem(with:nil)}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)){_ in
            if heldArrow != nil {finishArrow()}
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in persist()}
    }
}


// AVPlayerView receives mouse movement itself, so a SwiftUI hover gesture can miss it.
private struct PlayerActivity:NSViewRepresentable {
    let wake:()->Void
    let arrow:(UInt16,Bool,Bool)->Bool
    let dismissPanel:()->Bool
    final class Anchor:NSView {
        var monitor:Any?
        var wake:(()->Void)?
        var arrow:((UInt16,Bool,Bool)->Bool)?
        var dismissPanel:(()->Bool)?
        var last:TimeInterval = -.infinity
        override func hitTest(_ point:NSPoint)->NSView? {nil}
    }
    func makeNSView(context:Context)->Anchor {
        let view=Anchor()
        view.monitor=NSEvent.addLocalMonitorForEvents(matching:[.mouseMoved,.leftMouseDown,.leftMouseDragged,.keyDown,.keyUp,.scrollWheel]){ [weak view] event in
            guard let view,let window=view.window else{return event}
            if event.type == .keyDown,event.keyCode==53,
               (event.window === window || event.window?.parent === window || window.isMainWindow),
               view.dismissPanel?()==true {return nil}
            guard event.window === window else{return event}
            if (event.type == .keyDown || event.type == .keyUp),[123,124].contains(event.keyCode),
               event.type == .keyUp || event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
               view.arrow?(event.keyCode,event.type == .keyDown,event.type == .keyDown && event.isARepeat)==true {return nil}
            if event.timestamp-view.last>0.12 || event.type == .leftMouseDown {
                view.last=event.timestamp
                view.wake?()
            }
            return event
        }
        return view
    }
    func updateNSView(_ view:Anchor,context:Context){view.wake=wake;view.arrow=arrow;view.dismissPanel=dismissPanel}
    static func dismantleNSView(_ view:Anchor,coordinator:()){
        if let monitor=view.monitor {NSEvent.removeMonitor(monitor)}
        view.wake=nil;view.arrow=nil;view.dismissPanel=nil
    }
}
