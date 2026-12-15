import SwiftUI
import AVFoundation
import WebKit

// One slot per window. Outgoing banners can outlive their route during animation.
@MainActor final class PreviewSlot: ObservableObject {
    private var target:String?
    private var owner:UUID?
    private weak var player:AVPlayer?
    private weak var browser:WKWebView?
    private let logging=ProcessInfo.processInfo.arguments.contains("--preview-log")

    func focus(_ key:String?) {
        guard target != key else {return}
        release()
        target=key
    }

    func acquire(_ token:UUID,for key:String)->Bool {
        guard target==key else{return false}
        if owner != token {
            release()
            owner=token
            if logging {NSLog("Hero acquired")}
        }
        return true
    }

    func owns(_ token:UUID)->Bool {owner==token}

    func attach(_ p:AVPlayer,to token:UUID){
        guard owns(token) else{return}
        player=p
    }

    func attach(_ web:WKWebView,to token:UUID)->Bool {
        guard owns(token) else{return false}
        if let old=browser,old !== web {Self.clear(old)}
        browser=web
        return true
    }

    func release(_ token:UUID?=nil){
        guard let current=owner,token==nil || token==current else{return}
        owner=nil
        player?.pause()
        player?.replaceCurrentItem(with:nil)
        player=nil
        if let web=browser {Self.clear(web)}
        browser=nil
        if logging {NSLog("Hero released")}
    }

    static func clear(_ web:WKWebView){
        guard web.navigationDelegate != nil else{return}
        web.navigationDelegate=nil
        web.configuration.userContentController.removeScriptMessageHandler(forName:"preview")
        web.stopLoading()
        web.pauseAllMediaPlayback(completionHandler:nil)
        web.evaluateJavaScript("if (typeof p !== 'undefined' && p && p.destroy) p.destroy(); document.body.replaceChildren();",completionHandler:nil)
    }
}
