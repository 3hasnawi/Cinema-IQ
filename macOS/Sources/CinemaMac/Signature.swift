import SwiftUI
import AVFoundation

struct WatchPoint:PreferenceKey {
    static var defaultValue:CGPoint? {nil}
    static func reduce(value:inout CGPoint?,nextValue:()->CGPoint?){value=nextValue() ?? value}
}
func phase(_ t:Double,_ start:Double,_ end:Double)->Double {
    let p=min(1,max(0,(t-start)/(end-start)))
    return p*p*(3-2*p)
}
private func resource(_ name:String,_ ext:String)->URL {Bundle.main.url(forResource:"tv_signature_"+name,withExtension:ext)!}
struct Opening:View {
    let point:CGPoint?
    let finish:()->Void
    @State private var start=Date()
    @State private var frozen=false
    @State private var sound:AVAudioPlayer?
    @State private var destination:CGPoint?
    @Environment(\.accessibilityReduceMotion) var reduced
    #if canImport(UIKit)
    private static let title = UIImage(contentsOfFile: resource("wordmark","png").path)!.cgImage!.cropping(to: CGRect(x:68,y:16,width:248,height:52))!
    private static let creditImage = Image(uiImage: UIImage(contentsOfFile: resource("credit","png").path)!)
    #else
    private static let title=NSImage(contentsOf:resource("wordmark","png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!.cropping(to:CGRect(x:68,y:16,width:248,height:52))!
    private static let credit=NSImage(contentsOf:resource("credit","png"))!
    private static let creditImage = Image(nsImage: credit)
    #endif
    var body:some View {
        TimelineView(.animation(minimumInterval:1/60)){
            tick in Canvas {ctx,size in
                draw(&ctx,size,frozen ? 1.85 : tick.date.timeIntervalSince(start))
            }
        }.environment(\.layoutDirection,.leftToRight).task{
            if reduced {finish();return}
            sound=try? AVAudioPlayer(contentsOf:resource("chime","m4a"))
            start=Date();sound?.play()
            do {
                try await Task.sleep(for:.milliseconds(1850))
                if destination == nil {
                    sound?.pause()
                    frozen=true
                    for _ in 0..<24 {
                        if destination != nil {break}
                        try await Task.sleep(for:.milliseconds(50))

                    }
                    start=Date().addingTimeInterval(-1.85);frozen=false;sound?.play()
                }
                try await Task.sleep(for:.milliseconds(1290))
                finish()
            }catch{}
        }.onAppear{destination=point}.onChange(of:point){_,p in if frozen || Date().timeIntervalSince(start)<2.19,let p {destination=p}}
        .onDisappear{sound?.stop()}
    }
    func draw(_ c:inout GraphicsContext,_ size:CGSize,_ t:Double){
        func f(_ a:Double,_ b:Double)->Double {phase(t,a,b)}
#if os(iOS)
        let scale=min(size.width/720,size.height/720)
#else
        let scale=min(size.width/1280,size.height/720)
#endif
        let dx=size.width/2-640*scale,dy=size.height/2-360*scale
        c.translateBy(x:dx,y:dy);c.scaleBy(x:scale,y:scale)
        let diagonal=hypot(size.width,size.height)/scale
        let move=f(0.81,1.52),x=640-154.67*move,y=360.0
        let reveal=f(2.14,3),r=56-10.67*f(0.16,0.88)+max(925,diagonal*0.63)*reveal
        let fade=1-f(2,2.24),arc=288*f(0.02,0.84),gap=36*(1-f(2.09,2.30)),ring=1-f(2.26,2.9)
        let center=CGPoint(x:x,y:y)
        let circle=Path(ellipseIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r))
        let gold=Color(red:1,green:0.714,blue:0.27)
        let shade=GraphicsContext.Shading.radialGradient(Gradient(colors:[Color(red:0.047,green:0.059,blue:0.086),Color(red:0.008,green:0.008,blue:0.012)]),center:CGPoint(x:640,y:360),startRadius:0,endRadius:600)
        if reveal<1 {
            var mask=Path(CGRect(x:x-diagonal,y:y-diagonal,width:2*diagonal,height:2*diagonal))
            mask.addPath(circle)
            c.fill(mask,with:shade,style:FillStyle(eoFill:true))
            c.opacity=1-f(2.13,2.40);c.fill(circle,with:shade);c.opacity=1
        }
        func glow(_ ctx:GraphicsContext,_ px:Double,_ py:Double,_ w:Double,_ h:Double,_ alpha:Double,_ color:Color = .orange){
            guard alpha>0 else{return}
            var a=ctx;a.opacity=alpha;a.translateBy(x:px,y:py);a.scaleBy(x:w,y:h)
            a.fill(Path(ellipseIn:CGRect(x:-1,y:-1,width:2,height:2)),with:.radialGradient(Gradient(colors:[color,color.opacity(0)]),center:.zero,startRadius:0,endRadius:1))
        }
        if fade>0 {
            let flare=f(0.57,0.74)*(1-f(0.74,1.21))
            glow(c,x,y,114,114,(0.18+0.23*flare)*fade*f(0.03,0.59))
            var word=c;word.clip(to:Path(CGRect(x:x+74,y:300,width:700,height:120)))
            word.opacity=fade*f(0.87,1.31)
            word.draw(Image(decorative:Self.title,scale:1),in:CGRect(x:x+(454*move-340)/1.5,y:332,width:289.33,height:60.67))
            c.opacity=fade*f(0.81,1.28)
            c.draw(Self.creditImage,in:CGRect(x:473.33,y:558.67,width:333.34,height:120))
            c.opacity=1
        }
        let width=1.47+12.8*f(0.25,0.82)-12*f(2.14,2.55)
        for i in [1.0,2.0] {
            c.stroke(circle,with:.color(gold.opacity((29-8*i)/255*f(2,2.12)*ring)),lineWidth:width+i*(17+36*reveal))
        }
        var path=Path()
        path.addArc(center:center,radius:r,startAngle:.degrees(gap),endAngle:.degrees(arc+72-gap),clockwise:false)
        c.stroke(path,with:.color(gold.opacity(ring)),lineWidth:width)
        let a=(arc+36)*Double.pi/180,hx=x+r*cos(a),hy=y+r*sin(a),pulse=f(0,0.14)*(1-f(0.57,0.97))
        glow(c,hx,hy,40,40,pulse*0.56);glow(c,hx,hy,102,1.6,pulse*0.88,.white);glow(c,hx,hy,8,8,pulse,.white)
        let z=f(0.5,0.81),flight=f(2.19,2.95),px=x+4.67-7.33*(1-z)
        let target=destination.map{CGPoint(x:($0.x-dx)/scale,y:($0.y-dy)/scale)} ?? CGPoint(x:px,y:y)
        let tx=px+(target.x-px)*flight,ty=y+(target.y-y)*flight+115*sin(.pi*flight)
        let visible=destination == nil ? fade:1-f(2.83,3.01)
        glow(c,tx,ty,21,21,visible*0.36*f(2.1,2.42))
        c.translateBy(x:tx,y:ty)
        let k=(0.62+0.38*z)*(1-0.6*flight)
        c.scaleBy(x:k,y:k)
        var triangle=Path()
        triangle.addLines([CGPoint(x:-13,y:-18),CGPoint(x:-11,y:-19),CGPoint(x:17,y:0),CGPoint(x:-11,y:19),CGPoint(x:-13,y:18)])
        triangle.closeSubpath()
        c.fill(triangle,with:.color(Color(red:1,green:0.972,blue:0.898).opacity(z*visible)))
    }
}
