import SwiftUI
import CinemaCore

enum SearchScope: Int, CaseIterable {
    case all, films, shows
    var title: String {
        switch self { case .all: return "بحث"; case .films: return "الأفلام"; case .shows: return "المسلسلات" }
    }
}

struct CinemaSearch: View {
    @Binding var scope: SearchScope
    @Binding var query: String
    let client: SourceClient
    let source: ContentSource
    let close: () -> Void
    let choose: (Media) -> Void

    @FocusState private var typing: Bool
    @State private var matches = [Media]()
    private var items: [Media] {
        scope == .all ? matches : matches.filter { $0.isSeries == (scope == .shows) }
    }
    private var expanded: Bool { scope == .all }
    private var motion: Animation? { reduceMotion ? nil : .spring(duration:0.34,bounce:0.07) }
    @State private var cursor = 0
    @State private var completed: String?
    @State private var failed = false
    @State private var navigating = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let columns = 5
    private var term: String { query.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var ready: Bool { !term.isEmpty && completed == term }

    var body: some View {
        GeometryReader { frame in
            ZStack {
                Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture(perform:close)
                let width = min(640,frame.size.width-48)
                let center = CGPoint(x:frame.size.width/2,y:12+59/2.0)
                let cardWidth = (width-32-12*CGFloat(columns-1))/CGFloat(columns)
                let rowHeight = ceil(cardWidth/0.69)
                let height = min(frame.size.height-106,items.count>columns ? 2*rowHeight+44:rowHeight+32)
                HStack(spacing:0) {
                    field.frame(width:width-(expanded ? 0:132),height:59)
                        .spotlightGlass()
                    ForEach([SearchScope.films,.shows],id:\.self) { option in
                        Button { select(option == scope ? .all:option) } label: {
                            Image(systemName:option == .films ? "film":"tv")
                                .font(.system(size:22,weight:.medium))
                                .foregroundStyle(option == scope ? Color.white:Color.secondary)
                                .frame(width:57,height:57)
                                .spotlightGlass(active:option == scope)
                                .contentShape(Circle())
                        }.buttonStyle(.plain).focusable(false)
                            .help(option.title).accessibilityLabel(option.title)
                            .keyboardShortcut(option == .films ? "1":"2",modifiers:.command)
                            .scaleEffect(expanded ? 0.55:1)
                            .opacity(expanded ? 0:1)
                            .frame(width:expanded ? 0:66,alignment:.trailing)
                            .allowsHitTesting(!expanded)
                    }
                }.frame(width:width,height:59)
                    .animation(motion,value:scope)
                    .position(center)
                if ready {
                    Group {
                        if items.isEmpty {
                            Text(failed ? "تعذّر الاتصال بالمصدر" : "لا توجد نتائج لهذا البحث")
                                .font(.headline).padding(.horizontal,22).frame(height:48).glassPanel(20)
                        } else {
                            cards.id(scope).frame(width:width,height:height).glassPanel(22)
                        }
                    }
                    .position(x:center.x,y:center.y+41+(items.isEmpty ? 24:height/2))
                    .transition(.opacity)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:ready)
        }
        .task { await Task.yield(); typing=true }
        .task(id:term) { await lookup(term) }
        .onExitCommand(perform:close)
        .background(SearchKeys(handle:key))
    }

    private var field: some View {
        HStack(spacing:14) {
            Image(systemName:"magnifyingglass").font(.system(size:24,weight:.medium)).foregroundStyle(.secondary)
            TextField("",text:$query)
                .multilineTextAlignment(.trailing).environment(\.layoutDirection,.leftToRight)
                .textFieldStyle(.plain).focused($typing).accessibilityLabel("بحث")
                .overlay(alignment:.leading) {
                    if query.isEmpty {
                        Text(expanded ? "بحث Cinema iQ" : "بحث في " + scope.title)
                            .foregroundStyle(.secondary).padding(.horizontal,4).allowsHitTesting(false)
                    }
                }
                .onSubmit { if ready && items.indices.contains(cursor) { choose(items[cursor]) } }
            if !term.isEmpty && !ready { ProgressView().controlSize(.small) }
            if !query.isEmpty {
                Button { query=""; typing=true } label: {
                    Image(systemName:"xmark").font(.system(size:12,weight:.semibold)).frame(width:26,height:26).cinemaGlass(Circle())
                }.buttonStyle(.plain).accessibilityLabel("مسح البحث")
            }
            if !expanded {
                Text(scope == .films ? "⌘ ١":"⌘ ٢").font(.system(size:13,weight:.medium))
                    .foregroundStyle(.secondary).padding(.horizontal,7).padding(.vertical,3)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:6))
            }
        }.font(.system(size:25)).padding(.horizontal,22)
    }

    private func select(_ option:SearchScope) {
        cursor=0; navigating=false; scope=option; typing=true
    }

    private var cards: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:columns),spacing:12) {
                    ForEach(items.indices,id:\.self) { i in
                        let item=items[i]
                        Button { choose(item) } label: {
                            Art(url:item.poster,backup:item.backdrop,size:330)
                                .aspectRatio(0.69,contentMode:.fit)
                                .background(Color.black.opacity(0.48))
                                .overlay(alignment:.bottomLeading) {
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(item.title).font(.system(size:13,weight:.semibold)).lineLimit(2)
                                        Text([item.isSeries ? "مسلسل":"فيلم",item.year].filter{!$0.isEmpty}.joined(separator:" · "))
                                            .font(.caption).foregroundStyle(.white.opacity(0.82))
                                    }.foregroundStyle(.white).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                        .padding(.top,32).background(LinearGradient(colors:[.clear,.black.opacity(0.84),.black.opacity(0.95)],startPoint:.top,endPoint:.bottom))
                                }
                                .clipShape(RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:14).inset(by:-3).stroke(cursor==i ? Color.orange:Color.clear,lineWidth:2))
                        }.buttonStyle(.plain).focusable(false).id(i)
                            .onHover { inside in if inside { navigating=false;cursor=i } }
                    }
                }.padding(.horizontal,16).padding(.vertical,5)
            }.padding(.vertical,11).onChange(of:cursor) { _,i in if navigating {proxy.scrollTo(i)} }
        }
    }

    private func key(_ code:UInt16)->Bool {
        if code==53 {
            if expanded {close()} else {select(.all)}
            return true
        }
        if !navigating && (code==123 || code==124) {
            let next = scope.rawValue + (code==123 ? 1:-1)
            if let option=SearchScope(rawValue:next) {select(option);return true}
            return false
        }
        guard ready,!items.isEmpty else{return false}
        switch code {
        case 125: cursor = navigating ? min(items.count-1,cursor+columns):cursor
        case 126:
            if cursor<columns { navigating=false;typing=true;return true }
            cursor-=columns
        case 123 where navigating: cursor=min(cursor+1,items.count-1)
        case 124 where navigating: cursor=max(cursor-1,0)
        default: return false
        }
        navigating=true
        return true
    }

    private func lookup(_ text:String) async {
        cursor=0; navigating=false; completed=nil; matches=[]
        guard !text.isEmpty else{return}
        do {try await Task.sleep(for:.milliseconds(270))} catch {return}
        async let films = try? client.catalog(source,series:false,query:text,page:1)
        async let shows = try? client.catalog(source,series:true,query:text,page:1)
        let (a,b) = await (films,shows)
        guard !Task.isCancelled,term==text else{return}
        failed = a==nil && b==nil
        var ids=Set<String>()
        let movies=a ?? [], series=b ?? []
        for i in 0..<max(movies.count,series.count) {
            for group in [movies,series] where group.indices.contains(i) {
                if ids.insert(group[i].id).inserted {matches.append(group[i])}
            }
        }
        func rank(_ item:Media)->Int {
            let names=[item.title,item.enTitle]
            if names.contains(where:{$0.localizedCaseInsensitiveCompare(text) == .orderedSame}) {return 0}
            return names.contains(where:{$0.localizedStandardContains(text)}) ? 1:2
        }
        matches.sort {rank($0)<rank($1)}
        completed=text
    }
}

private extension View {
    func spotlightGlass(active:Bool=false)->some View {
        searchGlass(Capsule(),active:active)
    }
    func glassPanel(_ radius:CGFloat)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        return clipShape(shape).searchGlass(shape,active:false)
    }
    @ViewBuilder private func searchGlass<S:Shape>(_ shape:S,active:Bool)->some View {
        let tint=Color.orange
        self.cinemaGlass(shape,tint:active ? tint.opacity(0.85):.clear,interactive:false)
            .shadow(color:.black.opacity(0.18),radius:14,y:5)
    }

}

// Left/right select a scope. Down transfers navigation to the card grid.
private struct SearchKeys:NSViewRepresentable {
    let handle:(UInt16)->Bool
    final class Anchor:NSView {
        var monitor:Any?
        var handle:((UInt16)->Bool)?
    }
    func makeNSView(context:Context)->Anchor {
        let view=Anchor()
        view.monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak view] event in
            guard let view,let window=view.window,window.isKeyWindow,event.window === window,
                  event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
                  (window.firstResponder as? NSTextView)?.hasMarkedText() != true else{return event}
            return view.handle?(event.keyCode)==true ? nil:event
        }
        return view
    }
    func updateNSView(_ view:Anchor,context:Context){view.handle=handle}
    static func dismantleNSView(_ view:Anchor,coordinator:()){
        if let monitor=view.monitor {NSEvent.removeMonitor(monitor)}
        view.handle=nil
    }
}
