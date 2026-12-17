import SwiftUI

// Lock the axis at the start. Momentum must never change the new page.
struct SwipeTracker {
    private var x = 0.0, y = 0.0
    private var locked = false
    private(set) var consumed = false
    mutating func add(_ dx: Double, _ dy: Double) -> Int? {
        guard !locked else { return nil }
        x += dx
        y += dy
        if abs(y) >= 8 && abs(y) >= abs(x) * 0.75 { locked = true }
        if !locked && abs(x)>4 && abs(x)>abs(y)*2 {consumed=true}
        guard !locked, abs(x) >= 65, abs(x) > abs(y)*2 else { return nil }
        locked = true
        consumed = true
        return x > 0 ? 1 : -1
    }
}

struct CardDrag<ID:Hashable>: ViewModifier {
    let ids: [ID]
    @State private var first: ID?
    func body(content:Content)->some View {
        content.scrollPosition(id:$first,anchor:.leading)
            .highPriorityGesture(DragGesture(minimumDistance:12).onEnded { drag in
                let dx=drag.translation.width
                guard abs(dx)>32,abs(dx)>abs(drag.translation.height)*1.5,!ids.isEmpty else{return}
                let index=first.flatMap{ids.firstIndex(of:$0)} ?? 0
                let steps=max(1,Int(abs(dx)/150))
                let target=min(ids.count-1,max(0,index+(dx>0 ? steps : -steps)))
                withAnimation(.easeOut(duration:0.22)){first=ids[target]}
            })
    }
}

struct Trackpad: NSViewRepresentable {
    let route:String
    let swipe: (Int)->Void
    let gridMove: (CardPosition,Int)->Void
    let zoom: (CGFloat?)->Void
    final class Listener: NSView {
        var monitor: Any?
        var actions: Trackpad?
        var tracker = SwipeTracker()
        var origin: CardPosition?
        var pinch = 0.0
        var didZoom = false
        override func hitTest(_ point:NSPoint)->NSView? { nil }
        func handle(_ e:NSEvent)->NSEvent? {
            guard let window, window.isKeyWindow, e.window === window,
                  !(window.firstResponder is NSTextView) else {return e}
            if e.type == .keyDown {
                let mods=e.modifierFlags.intersection([.command,.control,.option,.shift])
                guard mods == .command else{return e}
                switch e.keyCode {
                case 33,123: if !e.isARepeat {actions?.swipe(1)}
                case 30,124: if !e.isARepeat {actions?.swipe(-1)}
                default:return e
                }
                return nil
            }
            guard
                  e.modifierFlags.intersection([.command,.control,.option,.shift]).isEmpty else { return e }
            // Horizontal scrolling must never dismiss the player or reach AVKit scrubbing.
            if actions?.route == "player" {
                if e.type == .swipe {return nil}
                if e.type == .scrollWheel {return abs(e.scrollingDeltaX)>abs(e.scrollingDeltaY) ? nil:e}
            }
            switch e.type {
            case .scrollWheel:
                guard e.hasPreciseScrollingDeltas else { return e }
                if !e.momentumPhase.isEmpty { return tracker.consumed ? nil : e }
                if e.phase.contains(.began) {
                    tracker = SwipeTracker()
                    let p=e.locationInWindow
                    origin = p.x<24 || p.x>window.frame.width-24 ? nil : CardRegion.Marker.at(p,in:window,route:actions?.route)
                }
                if let origin,origin.row != "grid" {return e}
                guard e.phase.contains(.began) || e.phase.contains(.changed) else { return e }
                if let direction = tracker.add(e.scrollingDeltaX,e.scrollingDeltaY) {
                    if let origin {actions?.gridMove(origin,direction)}
                    else {actions?.swipe(direction)}
                }
                return tracker.consumed ? nil : e
            case .swipe:
                guard e.deltaX != 0 else { return e }
                actions?.swipe(e.deltaX > 0 ? 1 : -1)
            case .magnify:
                if e.phase.contains(.began) { pinch = 0; didZoom = false }
                pinch += e.magnification
                if !didZoom && abs(pinch) >= 0.1 {
                    didZoom = true
                    actions?.zoom(pinch)
                }
            case .smartMagnify: actions?.zoom(nil)
            default: return e
            }
            return nil
        }
    }
    func makeNSView(context:Context)->Listener {
        let view = Listener()
        view.actions = self
        view.monitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.scrollWheel,.swipe,.magnify,.smartMagnify]) { [weak view] event in
            guard let view else { return event }
            return view.handle(event)
        }
        return view
    }
    func updateNSView(_ view:Listener,context:Context) { view.actions = self }
    static func dismantleNSView(_ view:Listener,coordinator:()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
        view.actions = nil
        view.monitor = nil
    }
}

// A horizontal scroll belongs to the row where the gesture began, including its momentum.
struct CardPosition: Hashable {
    let row: String
    let index: Int
}

// SwiftUI can flatten nested lazy stacks into one AppKit host. Track the actual
// SwiftUI frames, not the host's visibleRect, which can span the entire page.
struct CardRegion: View {
    let route:String
    let row:String
    var index:Int = -1
    @State private var token=UUID()
    @MainActor enum Marker {
        static var frames=[UUID:(String,CardPosition,CGRect)]()
        static func at(_ point:NSPoint,in window:NSWindow,route:String?)->CardPosition? {
            let location=CGPoint(x:point.x,y:window.frame.height-point.y)
            var fallback:CardPosition?
            for (owner,position,rect) in frames.values where owner==route && rect.contains(location) {
                if position.index>=0 {return position}
                fallback=CardPosition(row:position.row,index:0)
            }
            return fallback
        }
    }
    var body:some View {
        GeometryReader { proxy in
            Color.clear.onChange(of:proxy.frame(in:.named("desktop")),initial:true){_,rect in
                Marker.frames[token]=(route,CardPosition(row:row,index:index),rect)
            }
            .onDisappear {Marker.frames.removeValue(forKey:token)}
        }.allowsHitTesting(false)
    }
}
