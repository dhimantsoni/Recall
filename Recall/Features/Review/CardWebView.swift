//
//  CardWebView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Renders card HTML the way desktop Anki does: note-type CSS, a
/// `.card.cardN` body, and images loaded from the collection's media folder.
struct CardWebView: UIViewRepresentable {
    let html: String
    let css: String
    let cardOrdinal: UInt32
    let mediaFolder: URL
    var onPlay: (_ index: Int, _ questionSide: Bool) -> Void
    var onTap: () -> Void
    /// When true, panning the card reports its translation for swipe-to-rate.
    var swipeEnabled = false
    var onDrag: (CGSize) -> Void = { _ in }
    var onDragEnded: (_ translation: CGSize, _ velocity: CGSize) -> Void = { _, _ in }
    /// Type-in-the-answer: the box's text as it's typed, and Return pressed.
    var onTyped: (String) -> Void = { _ in }
    var onSubmit: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(MediaSchemeHandler(folder: mediaFolder), forURLScheme: MediaSchemeHandler.scheme)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "recall")

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.navigationDelegate = context.coordinator
        // The card itself moves; its contents shouldn't rubber-band inside the border.
        web.scrollView.bounces = false
        web.scrollView.alwaysBounceVertical = false
        web.scrollView.alwaysBounceHorizontal = false
        // The card slides under the nav bar while swiping; don't inset the content
        // for it or paint the dark scroll-edge band there.
        web.scrollView.contentInsetAdjustmentBehavior = .never
        if #available(iOS 26.0, *) {
            web.scrollView.topEdgeEffect.isHidden = true
            web.scrollView.bottomEdgeEffect.isHidden = true
        }

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        web.addGestureRecognizer(pan)
        // Scrolling only gets a turn when the swipe declines (question side, or a
        // vertical drag on a card long enough to need scrolling).
        web.scrollView.panGestureRecognizer.require(toFail: pan)
        context.coordinator.webView = web
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
        let page = Self.page(body: html, css: css, ordinal: cardOrdinal, dark: colorScheme == .dark)
        guard page != context.coordinator.lastPage else { return }
        context.coordinator.lastPage = page
        web.loadHTMLString(page, baseURL: URL(string: "\(MediaSchemeHandler.scheme)://media/"))
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "recall")
    }

    // MARK: - HTML

    static func page(body: String, css: String, ordinal: UInt32, dark: Bool) -> String {
        let bodyClass = "card card\(ordinal + 1)" + (dark ? " nightMode night_mode" : "")
        return """
        <!doctype html>
        <html class="\(dark ? "night-mode" : "")">
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
        html { -webkit-text-size-adjust: 100%; }
        body { margin: 0; padding: 20px 16px 40px; overflow-wrap: break-word;
               font-family: -apple-system, sans-serif; color: \(dark ? "#e8e8e8" : "#111");
               background: transparent; }
        html.night-mode { background-color: #1c1c1e; }
        img { max-width: 100%; height: auto; }
        .replay-button { display: inline-flex; vertical-align: middle; border: none;
               background: transparent; padding: 2px 4px; cursor: pointer; }
        .replay-button svg { width: 32px; height: 32px; }
        .replay-button circle { fill: \(dark ? "#3a3a3c" : "#e5e5ea"); }
        .replay-button path { fill: \(dark ? "#fff" : "#111"); }
        #typeans { font-size: 20px; width: 92%; box-sizing: border-box; padding: 10px 12px; margin: 12px 0;
               border-radius: 10px; border: 1px solid \(dark ? "#48484a" : "#c7c7cc");
               background: \(dark ? "#2c2c2e" : "#fff"); color: inherit; font-family: inherit; }
        code#typeans { display: inline-block; width: auto; font-family: ui-monospace, Menlo, monospace;
               font-size: 18px; white-space: pre-wrap; }
        .typeGood { background: \(dark ? "#2e5a2e" : "#afa"); color: \(dark ? "#fff" : "#000"); }
        .typeBad { background: \(dark ? "#6b2a2a" : "#faa"); color: \(dark ? "#fff" : "#000"); }
        .typeMissed { background: \(dark ? "#555" : "#ccc"); color: \(dark ? "#fff" : "#000"); }
        mjx-container[display="true"] { overflow-x: auto; overflow-y: hidden; }
        </style>
        <style>\(css)</style>
        <style>
        /* Like desktop Anki: night mode beats the stock `.card { background: white; color: black }`,
           while more specific `.nightMode …` rules in the note type still win. */
        html.night-mode, .nightMode.card { background-color: #1c1c1e; color: #e8e8e8; }
        </style>
        \(containsMath(body) ? mathJaxTags : "")
        </head>
        <body class="\(bodyClass)">
        <div id="qa">\(replacePlayMarkers(body))</div>
        <script>
        document.addEventListener('click', function (e) {
          if (e.target.closest('a, button, input, textarea, summary, details, video, audio')) return;
          window.webkit.messageHandlers.recall.postMessage({ type: 'tap' });
        });
        </script>
        </body>
        </html>
        """
    }

    /// `[anki:play:q:0]` → a replay button that posts back to Swift.
    private static func replacePlayMarkers(_ html: String) -> String {
        let regex = /\[anki:play:(q|a):(\d+)\]/
        return html.replacing(regex) { match in
            let side = match.output.1
            let index = match.output.2
            return """
            <button class="replay-button" onclick="event.stopPropagation();window.webkit.messageHandlers.recall.postMessage({type:'play',side:'\(side)',index:\(index)})">\
            <svg viewBox="0 0 64 64"><circle cx="32" cy="32" r="29"/><path d="M56.502,32.301l-37.502,20.101l0.329,-40.804l37.173,20.703Z"/></svg></button>
            """
        }
    }

    /// Only cards with TeX pay for loading MathJax (~2 MB).
    private static func containsMath(_ html: String) -> Bool {
        html.contains("\\(") || html.contains("\\[")
    }

    /// Same TeX setup as desktop Anki: `\( … \)` inline, `\[ … \]` display.
    private static let mathJaxTags = """
    <script>
    window.MathJax = {
      tex: { displayMath: [["\\\\[", "\\\\]"]], processEscapes: false,
             processEnvironments: false, processRefs: false },
      svg: { fontCache: "global" },
      options: { enableMenu: false }
    };
    </script>
    <script src="\(MediaSchemeHandler.scheme)://app/tex-svg-full.js" async></script>
    """

    // MARK: - Coordinator

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UIGestureRecognizerDelegate {
        var parent: CardWebView?
        var lastPage: String?
        weak var webView: WKWebView?

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let t = pan.translation(in: pan.view)
            let translation = CGSize(width: t.x, height: t.y)
            switch pan.state {
            case .changed:
                parent?.onDrag(translation)
            case .ended, .cancelled:
                let v = pan.velocity(in: pan.view)
                parent?.onDragEnded(translation, CGSize(width: v.x, height: v.y))
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, parent?.swipeEnabled == true else { return false }
            let v = pan.velocity(in: pan.view)
            if abs(v.x) > abs(v.y) { return true }
            // Vertical swipes only when the card fits on screen; otherwise let it scroll.
            guard let scroll = webView?.scrollView else { return true }
            return scroll.contentSize.height <= scroll.bounds.height + 1
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "play":
                if let index = body["index"] as? Int, let side = body["side"] as? String {
                    parent?.onPlay(index, side == "q")
                }
            case "tap":
                parent?.onTap()
            case "typed":
                parent?.onTyped(body["text"] as? String ?? "")
            case "submit":
                parent?.onSubmit()
            default:
                break
            }
        }

        // Open real links (http/https) in Safari, keep everything else in-card.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated, let url = action.request.url,
               ["http", "https"].contains(url.scheme) {
                await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}

/// Serves `recall-media://media/<file>` from the collection.media folder.
final class MediaSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "recall-media"
    let folder: URL

    init(folder: URL) {
        self.folder = folder
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        // recall-media://app/<file> serves bundled scripts (MathJax).
        if url.host == "app" {
            guard url.lastPathComponent == "tex-svg-full.js",
                  let file = Bundle.main.url(forResource: "tex-svg-full", withExtension: "js"),
                  let data = try? Data(contentsOf: file) else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            task.didReceive(URLResponse(url: url, mimeType: "text/javascript", expectedContentLength: data.count, textEncodingName: "utf-8"))
            task.didReceive(data)
            task.didFinish()
            return
        }
        let name = url.path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let file = folder.appending(path: name)
        // Refuse anything that escapes the media folder.
        guard file.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let response = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
