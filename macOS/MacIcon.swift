import AppKit
import SwiftUI
try MainActor.assumeIsolated {

let image=NSImage(contentsOfFile:"../ios/CinemaIQ/Assets.xcassets/Logo.imageset/Logo.png")!
let destination=URL(fileURLWithPath:".local/Cinema.iconset")
try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=points*scale
        let shape=RoundedRectangle(cornerRadius:185,style:.continuous)
        let tile=Image(nsImage:image).resizable().frame(width:824,height:824)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16),lineWidth:3))
            .shadow(color:.black.opacity(0.23),radius:13,y:11)
            .frame(width:1024,height:1024)
        let renderer=ImageRenderer(content:tile)
        renderer.scale=CGFloat(n)/1024
        guard let bitmap=renderer.cgImage else{fatalError("Cannot render app icon")}
        let file="icon_\(points)x\(points)"+(scale==2 ? "@2x":"")+".png"
        try NSBitmapImageRep(cgImage:bitmap).representation(using:.png,properties:[:])!.write(to:destination.appendingPathComponent(file))
    }
}
}
