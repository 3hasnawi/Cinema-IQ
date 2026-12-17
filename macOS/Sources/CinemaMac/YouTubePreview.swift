import SwiftUI
import WebKit

struct YouTubePreview:NSViewRepresentable {
    let video:String
    let muted:Bool
    let slot:PreviewSlot
    let token:UUID
    let event:(String)->Void

    final class Bridge:NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var receive:((String)->Void)?
        var muted:Bool?
        func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
            guard message.frameInfo.isMainFrame,let value=message.body as? String,
                value.range(of:"^(playing|ended|blocked|muted|audible|error[0-9]+|progress[0-9]+)$",options:.regularExpression) != nil else{return}
            if ProcessInfo.processInfo.arguments.contains("--preview-log"){NSLog("Hero %@",value)}
            receive?(value)
        }
        func webViewWebContentProcessDidTerminate(_ webView:WKWebView){receive?("error0")}
        func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){receive?("error0")}
        func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
            if action.targetFrame?.isMainFrame == true && action.navigationType == .linkActivated {
                decisionHandler(.cancel)
                if let url=action.request.url,url.scheme=="https" { NSWorkspace.shared.open(url) }
            } else {decisionHandler(.allow)}
        }
    }
    func makeCoordinator()->Bridge {Bridge()}
    func makeNSView(context:Context)->WKWebView{
        let config=WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback=[]
        config.websiteDataStore = .nonPersistent()
        let bridge=context.coordinator
        bridge.receive=event
        bridge.muted=muted
        config.userContentController.add(bridge,name:"preview")
        let web=WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate=bridge
        guard slot.attach(web,to:token) else{PreviewSlot.clear(web);return web}
        guard video.range(of:"^[A-Za-z0-9_-]{11}$",options:.regularExpression) != nil,
              let identifier=Bundle.main.bundleIdentifier?.lowercased(),
              let origin=URL(string:"https://"+identifier) else{return web}
        let html="""
        <!doctype html><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html,body,#yt{width:100%;height:100%;margin:0;background:black;overflow:hidden;border:0}</style>
        <div id="yt"></div><script>
        let p, quiet=\(muted), started=false;
        function send(v){window.webkit.messageHandlers.preview.postMessage(v)}
        function sound(b){ quiet=b; if(p && p.mute){b?p.mute():p.unMute();setTimeout(()=>send(p.isMuted()?'muted':'audible'),400)} }
        function onYouTubeIframeAPIReady(){
          p=new YT.Player('yt',{videoId:'\(video)',host:'https://www.youtube-nocookie.com',
            playerVars:{controls:0,disablekb:1,fs:0,iv_load_policy:3,playsinline:1,rel:0,origin:'\(origin.absoluteString)'},
            events:{onReady:()=>{sound(quiet);p.playVideo()},
            onError:e=>send('error'+e.data), onAutoplayBlocked:()=>{if(!quiet){sound(true);p.playVideo()}else send('blocked')},
            onStateChange:e=>{if(e.data===0)send('ended');if(e.data===1){setTimeout(()=>{if(p.getPlayerState()===1 && p.getCurrentTime()>0)send('playing')},3250);
            if(!started){started=true;[1500,4000].forEach(ms=>setTimeout(()=>send('progress'+Math.floor(p.getCurrentTime())),ms))}}}}})
        }</script><script src="https://www.youtube.com/iframe_api"></script>
        """
        web.loadHTMLString(html,baseURL:origin)
        return web
    }
    func updateNSView(_ web:WKWebView,context:Context){
        guard slot.owns(token),web.navigationDelegate != nil else{return}
        let bridge=context.coordinator
        bridge.receive=event
        guard bridge.muted != muted else{return}
        bridge.muted=muted
        web.evaluateJavaScript("if(typeof sound==='function')sound(\(muted))")
    }
    static func dismantleNSView(_ web:WKWebView,coordinator:Bridge){
        coordinator.receive=nil
        PreviewSlot.clear(web)
        if ProcessInfo.processInfo.arguments.contains("--preview-log"){NSLog("Hero stopped")}
    }
}
