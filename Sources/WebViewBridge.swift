import UIKit
import Darwin

/// 透過 Objective-C runtime 使用 tvOS 系統內建、但未公開的 WKWebView。
/// tvOS SDK 沒有 WebKit 標頭檔，所以全部用字串名稱在執行時呼叫。
final class WebViewBridge {
    let view: UIView

    static func make() -> WebViewBridge? {
        for path in ["/System/Library/Frameworks/WebKit.framework/WebKit",
                     "/System/Library/PrivateFrameworks/WebKit.framework/WebKit"] {
            if dlopen(path, RTLD_NOW) != nil { break }
        }
        guard let cls = NSClassFromString("WKWebView") as? NSObject.Type,
              let webView = cls.init() as? UIView else { return nil }
        return WebViewBridge(view: webView)
    }

    private init(view: UIView) {
        self.view = view
    }

    // MARK: 狀態

    var url: URL? { view.value(forKey: "URL") as? URL }
    var title: String? { view.value(forKey: "title") as? String }
    var progress: Double { (view.value(forKey: "estimatedProgress") as? NSNumber)?.doubleValue ?? 0 }
    var isLoading: Bool { (view.value(forKey: "loading") as? NSNumber)?.boolValue ?? false }
    var canGoBack: Bool { (view.value(forKey: "canGoBack") as? NSNumber)?.boolValue ?? false }
    var canGoForward: Bool { (view.value(forKey: "canGoForward") as? NSNumber)?.boolValue ?? false }
    var scrollView: UIScrollView? { view.value(forKey: "scrollView") as? UIScrollView }

    // MARK: 操作

    func load(_ url: URL) { send("loadRequest:", URLRequest(url: url) as NSURLRequest) }
    func goBack() { send("goBack") }
    func goForward() { send("goForward") }
    func reload() { send("reload") }

    func setUserAgent(_ userAgent: String) {
        guard view.responds(to: NSSelectorFromString("setCustomUserAgent:")) else { return }
        view.setValue(userAgent, forKey: "customUserAgent")
    }

    func setPageZoom(_ zoom: Double) {
        guard view.responds(to: NSSelectorFromString("setPageZoom:")) else { return }
        view.setValue(NSNumber(value: zoom), forKey: "pageZoom")
    }

    /// 在網頁中執行 JavaScript；completion 會在主執行緒收到結果。
    func eval(_ script: String, completion: ((Any?) -> Void)? = nil) {
        let sel = NSSelectorFromString("evaluateJavaScript:completionHandler:")
        guard view.responds(to: sel) else { return }
        if let completion {
            let block: @convention(block) (Any?, Error?) -> Void = { result, _ in
                DispatchQueue.main.async { completion(result) }
            }
            _ = view.perform(sel, with: script, with: unsafeBitCast(block, to: AnyObject.self))
        } else {
            _ = view.perform(sel, with: script, with: nil)
        }
    }

    private func send(_ name: String, _ argument: Any? = nil) {
        let sel = NSSelectorFromString(name)
        guard view.responds(to: sel) else { return }
        if name.hasSuffix(":") {
            _ = view.perform(sel, with: argument)
        } else {
            _ = view.perform(sel)
        }
    }
}
