import AppKit
@preconcurrency import WebKit

/// Renders a web / WebGL / shader wallpaper in a non-interactive, transparent WKWebView.
/// Handles local `index.html` folders (with relative assets) and remote URLs.
final class WebWallpaperRenderer: NSObject, WallpaperRenderer {
    let view: NSView
    private let webView: WKWebView
    private let url: URL
    private let isRemote: Bool
    private var isLoaded = false

    init(url: URL, isRemote: Bool) {
        self.url = url
        self.isRemote = isRemote

        let config = WKWebViewConfiguration()
        config.suppressesIncrementalRendering = false
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = [] // let embedded <audio>/<video> autoplay
        config.userContentController.addUserScript(Self.bootstrapScript())

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.autoresizingMask = [.width, .height]
        // Transparent WebView background. `drawsBackground` is a private KVC key; probe
        // before setting so a future WebKit that drops it can't raise an uncatchable
        // NSUnknownKeyException. The bootstrap CSS also forces a transparent page body.
        if wv.responds(to: NSSelectorFromString("setDrawsBackground:")) {
            wv.setValue(false, forKey: "drawsBackground")
        }
        wv.underPageBackgroundColor = .clear
        wv.allowsMagnification = false
        wv.allowsBackForwardNavigationGestures = false

        webView = wv
        let container = NonInteractiveContainer()
        container.autoresizingMask = [.width, .height]
        wv.frame = container.bounds
        container.addSubview(wv)
        view = container
        super.init()
    }

    func play() {
        if !isLoaded { loadContent() }
        webView.isHidden = false
        setPaused(false)
    }

    func pause() {
        // Stop the rAF loop (via the bridge) + media, then hide to halt compositing.
        setPaused(true)
        if #available(macOS 12.0, *) { webView.pauseAllMediaPlayback() }
        webView.isHidden = true
    }

    func teardown() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        webView.removeFromSuperview()
    }

    func snapshot(_ completion: @escaping (CGImage?) -> Void) {
        // A hidden (paused) or not-yet-loaded web view snapshots blank; skip those.
        guard isLoaded, !webView.isHidden else { completion(nil); return }
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = true
        webView.takeSnapshot(with: cfg) { image, _ in
            completion(image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        }
    }

    private func loadContent() {
        isLoaded = true
        if isRemote {
            webView.load(URLRequest(url: url))
        } else {
            // Allow read access to the wallpaper's whole folder so relative assets resolve.
            let dir = url.deletingLastPathComponent()
            webView.loadFileURL(url, allowingReadAccessTo: dir)
        }
    }

    /// Drives the injected pause bridge + the Page Visibility shim (desktop windows
    /// never report real visibility changes, so we synthesize them).
    private func setPaused(_ paused: Bool) {
        guard isLoaded else { return }
        let js = """
        (function(){try{
          if (window.__muralSetPaused) window.__muralSetPaused(\(paused));
          Object.defineProperty(document,'hidden',{configurable:true,get:()=>\(paused)});
          Object.defineProperty(document,'visibilityState',{configurable:true,get:()=>'\(paused ? "hidden" : "visible")'});
          document.dispatchEvent(new Event('visibilitychange'));
        }catch(e){}})();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Injected at documentStart: transparent background, inert input, a pause bridge,
    /// and no-op Wallpaper Engine globals so WE web wallpapers don't throw.
    private static func bootstrapScript() -> WKUserScript {
        let source = """
        (function(){
          var s=document.createElement('style');
          s.textContent='html,body{background:transparent !important;margin:0;overflow:hidden;'
            +'user-select:none;-webkit-user-select:none;cursor:none}';
          (document.head||document.documentElement).appendChild(s);
          ['contextmenu','selectstart','dragstart','wheel','mousedown']
            .forEach(function(e){window.addEventListener(e,function(ev){ev.preventDefault();},{passive:false});});
          window.__muralPaused=false;
          window.__muralSetPaused=function(p){
            window.__muralPaused=p;
            document.dispatchEvent(new Event(p?'mural-pause':'mural-resume'));
          };
          if(!window.wallpaperPropertyListener) window.wallpaperPropertyListener={};
          if(!window.wallpaperRegisterAudioListener) window.wallpaperRegisterAudioListener=function(){};
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
}

/// A container that swallows all mouse events so clicks pass through to the desktop.
private final class NonInteractiveContainer: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
