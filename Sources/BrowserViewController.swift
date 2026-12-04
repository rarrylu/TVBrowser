import UIKit

// MARK: - 小元件

private final class RootView: UIView {
    override var canBecomeFocused: Bool { true }
}

private final class CursorView: UIView {
    var scrollMode = false { didSet { refreshLook() } }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        isUserInteractionEnabled = false
        layer.cornerRadius = 14
        layer.borderWidth = 3
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.6
        layer.shadowRadius = 4
        layer.shadowOffset = .zero
        refreshLook()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshLook() {
        backgroundColor = scrollMode
            ? UIColor.systemBlue.withAlphaComponent(0.75)
            : UIColor.white.withAlphaComponent(0.85)
        layer.borderColor = scrollMode ? UIColor.white.cgColor : UIColor.black.cgColor
        transform = scrollMode ? CGAffineTransform(scaleX: 1.5, y: 1.5) : .identity
    }
}

private final class ToastLabel: UILabel {
    private let insets = UIEdgeInsets(top: 14, left: 28, bottom: 14, right: 28)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right,
                      height: s.height + insets.top + insets.bottom)
    }
}

// MARK: - 瀏覽器主畫面

final class BrowserViewController: UIViewController {

    private enum Key {
        static let home = "home"
        static let last = "lastURL"
        static let bookmarks = "bookmarks"
        static let zoom = "pageZoom"
        static let speed = "cursorSpeed"
    }

    private let defaults = UserDefaults.standard
    private let defaultHome = "https://www.google.com"
    private let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private var web: WebViewBridge?
    private let cursor = CursorView()
    private let progressBar = UIProgressView(progressViewStyle: .default)
    private let toastLabel = ToastLabel()

    private var lastTouch: CGPoint?
    private var swallowedPresses = Set<UIPress.PressType>()
    private var refreshTimer: Timer?
    private var toastWork: DispatchWorkItem?
    private var lastSavedURL: String?
    private var didPlaceCursor = false
    private var scrollMode = false { didSet { cursor.scrollMode = scrollMode } }

    private var homeURL: String {
        get { defaults.string(forKey: Key.home) ?? defaultHome }
        set { defaults.set(newValue, forKey: Key.home) }
    }
    private var pageZoom: Double {
        get { let v = defaults.double(forKey: Key.zoom); return v > 0 ? v : 1.25 }
        set { defaults.set(newValue, forKey: Key.zoom) }
    }
    private var cursorSpeed: CGFloat {
        get { let v = defaults.double(forKey: Key.speed); return v > 0 ? CGFloat(v) : 1.6 }
        set { defaults.set(Double(newValue), forKey: Key.speed) }
    }
    private var bookmarks: [[String: String]] {
        get { defaults.array(forKey: Key.bookmarks) as? [[String: String]] ?? [] }
        set { defaults.set(newValue, forKey: Key.bookmarks) }
    }

    // MARK: 生命週期

    override func loadView() { view = RootView() }

    override var preferredFocusEnvironments: [UIFocusEnvironment] { [view] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        guard let web = WebViewBridge.make() else {
            showWebKitMissing()
            return
        }
        self.web = web
        web.view.frame = view.bounds
        web.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.view.isUserInteractionEnabled = false   // 所有操作由我們的游標接手
        view.addSubview(web.view)
        web.setUserAgent(desktopUserAgent)
        web.setPageZoom(pageZoom)

        progressBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 6)
        progressBar.autoresizingMask = [.flexibleWidth]
        progressBar.progressTintColor = .systemBlue
        progressBar.trackTintColor = .clear
        view.addSubview(progressBar)

        toastLabel.font = .systemFont(ofSize: 30, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        toastLabel.layer.cornerRadius = 16
        toastLabel.clipsToBounds = true
        toastLabel.alpha = 0
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)
        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -60),
            toastLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 1500)
        ])

        view.addSubview(cursor)

        open(defaults.string(forKey: Key.last) ?? homeURL)

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            self?.refreshStatus()
        }
        showToast("按 ⏯ 開啟選單・按下觸控板＝點擊")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !didPlaceCursor, view.bounds.width > 0 {
            cursor.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            didPlaceCursor = true
        }
    }

    private func showWebKitMissing() {
        let label = UILabel()
        label.text = "無法載入系統內建的 WebKit，這個 tvOS 版本可能不支援。"
        label.textColor = .white
        label.font = .systemFont(ofSize: 36)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.frame = view.bounds.insetBy(dx: 100, dy: 100)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
    }

    private func refreshStatus() {
        guard let web else { return }
        progressBar.isHidden = !web.isLoading
        progressBar.setProgress(Float(web.progress), animated: true)
        if let url = web.url?.absoluteString, url != lastSavedURL {
            lastSavedURL = url
            defaults.set(url, forKey: Key.last)
        }
    }

    // MARK: 觸控板：移動游標 / 捲動

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastTouch = touches.first?.location(in: view)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: view)
        defer { lastTouch = point }
        guard let last = lastTouch else { return }
        let dx = (point.x - last.x) * cursorSpeed
        let dy = (point.y - last.y) * cursorSpeed

        if scrollMode {
            scroll(by: CGPoint(x: -dx * 1.5, y: -dy * 1.5), animated: false)
        } else {
            moveCursor(dx: dx, dy: dy)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lastTouch = nil }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lastTouch = nil }

    private func moveCursor(dx: CGFloat, dy: CGFloat) {
        let bounds = view.bounds
        let desired = CGPoint(x: cursor.center.x + dx, y: cursor.center.y + dy)
        let clamped = CGPoint(x: min(max(desired.x, 0), bounds.width),
                              y: min(max(desired.y, 0), bounds.height))
        cursor.center = clamped

        // 游標頂到畫面邊緣時，把超出的量拿來捲動頁面
        let overflow = CGPoint(x: desired.x - clamped.x, y: desired.y - clamped.y)
        if overflow != .zero {
            scroll(by: CGPoint(x: overflow.x * 2, y: overflow.y * 2), animated: false)
        }
    }

    private func scroll(by delta: CGPoint, animated: Bool) {
        if scrollNative(by: delta, animated: animated) { return }
        guard let web else { return }
        let p = view.convert(cursor.center, to: web.view)
        web.eval(PageScripts.scroll(atX: p.x, y: p.y, dx: delta.x, dy: delta.y,
                                    width: web.view.bounds.width, smooth: animated))
    }

    private func scrollNative(by delta: CGPoint, animated: Bool) -> Bool {
        guard let sv = web?.scrollView else { return false }
        let inset = sv.adjustedContentInset
        let minX = -inset.left, minY = -inset.top
        let maxX = max(minX, sv.contentSize.width - sv.bounds.width + inset.right)
        let maxY = max(minY, sv.contentSize.height - sv.bounds.height + inset.bottom)
        let current = sv.contentOffset
        let target = CGPoint(x: min(max(current.x + delta.x, minX), maxX),
                             y: min(max(current.y + delta.y, minY), maxY))
        guard abs(target.x - current.x) > 0.5 || abs(target.y - current.y) > 0.5 else { return false }
        sv.setContentOffset(target, animated: animated)
        return true
    }

    // MARK: 遙控器按鍵

    private func wantsToHandle(_ type: UIPress.PressType) -> Bool {
        guard web != nil else { return false }
        switch type {
        case .select, .playPause, .upArrow, .downArrow, .leftArrow, .rightArrow:
            return true
        case .menu:
            return web?.canGoBack ?? false   // 沒有上一頁時交給系統（回到主畫面）
        default:
            return false
        }
    }

    private func handlePress(_ type: UIPress.PressType) {
        let pageH = view.bounds.height * 0.7
        let pageW = view.bounds.width * 0.4
        switch type {
        case .select:     click()
        case .playPause:  showMenu()
        case .menu:       web?.goBack()
        case .upArrow:    scroll(by: CGPoint(x: 0, y: -pageH), animated: true)
        case .downArrow:  scroll(by: CGPoint(x: 0, y: pageH), animated: true)
        case .leftArrow:  scroll(by: CGPoint(x: -pageW, y: 0), animated: true)
        case .rightArrow: scroll(by: CGPoint(x: pageW, y: 0), animated: true)
        default: break
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for press in presses {
            if wantsToHandle(press.type) { swallowedPresses.insert(press.type) } else { rest.insert(press) }
        }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for press in presses {
            if swallowedPresses.remove(press.type) != nil { handlePress(press.type) } else { rest.insert(press) }
        }
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for press in presses {
            if swallowedPresses.remove(press.type) == nil { rest.insert(press) }
        }
        if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
    }

    // MARK: 點擊與表單

    private func click() {
        guard let web else { return }
        if scrollMode {
            scrollMode = false
            showToast("游標模式")
            return
        }
        UIView.animate(withDuration: 0.08, animations: {
            self.cursor.transform = self.cursor.transform.scaledBy(x: 0.7, y: 0.7)
        }, completion: { _ in
            UIView.animate(withDuration: 0.08) { self.cursor.refreshLook() }
        })
        let p = view.convert(cursor.center, to: web.view)
        web.eval(PageScripts.click(x: p.x, y: p.y, width: web.view.bounds.width)) { [weak self] result in
            self?.handleClickResult(result)
        }
    }

    private func handleClickResult(_ result: Any?) {
        guard let json = result as? String,
              let data = json.data(using: .utf8),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = info["type"] as? String else { return }
        switch type {
        case "text":
            promptForField(value: info["value"] as? String ?? "",
                           placeholder: info["placeholder"] as? String ?? "",
                           isPassword: info["password"] as? Bool ?? false)
        case "select":
            promptForSelect(options: info["options"] as? [String] ?? [],
                            selected: info["index"] as? Int ?? -1)
        default:
            break
        }
    }

    private func promptForField(value: String, placeholder: String, isPassword: Bool) {
        let alert = UIAlertController(title: placeholder.isEmpty ? "輸入文字" : placeholder,
                                      message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = value
            field.isSecureTextEntry = isPassword
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        let apply: (Bool) -> Void = { [weak self, weak alert] submit in
            let text = alert?.textFields?.first?.text ?? ""
            self?.web?.eval(PageScripts.setText(text, submit: submit))
        }
        alert.addAction(UIAlertAction(title: "送出", style: .default) { _ in apply(true) })
        alert.addAction(UIAlertAction(title: "只填入", style: .default) { _ in apply(false) })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func promptForSelect(options: [String], selected: Int) {
        guard !options.isEmpty else { return }
        let sheet = UIAlertController(title: "選擇", message: nil, preferredStyle: .actionSheet)
        for (i, option) in options.enumerated() {
            let title = (i == selected ? "✓ " : "") + option
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.web?.eval(PageScripts.selectOption(i))
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    // MARK: 選單

    private func showMenu() {
        guard let web else { return }
        let pageTitle = (web.title?.isEmpty == false) ? web.title! : "瀏覽器"
        let sheet = UIAlertController(title: pageTitle, message: web.url?.absoluteString,
                                      preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: "輸入網址或搜尋", style: .default) { [weak self] _ in
            self?.promptAddress()
        })
        if web.canGoBack {
            sheet.addAction(UIAlertAction(title: "上一頁", style: .default) { [weak self] _ in self?.web?.goBack() })
        }
        if web.canGoForward {
            sheet.addAction(UIAlertAction(title: "下一頁", style: .default) { [weak self] _ in self?.web?.goForward() })
        }
        sheet.addAction(UIAlertAction(title: "重新整理", style: .default) { [weak self] _ in self?.web?.reload() })
        sheet.addAction(UIAlertAction(title: "首頁", style: .default) { [weak self] _ in
            guard let self else { return }
            self.open(self.homeURL)
        })
        sheet.addAction(UIAlertAction(title: "書籤", style: .default) { [weak self] _ in self?.showBookmarks() })
        sheet.addAction(UIAlertAction(title: "加入書籤", style: .default) { [weak self] _ in self?.addBookmark() })
        sheet.addAction(UIAlertAction(title: scrollMode ? "切換為游標模式" : "切換為捲動模式",
                                      style: .default) { [weak self] _ in
            guard let self else { return }
            self.scrollMode.toggle()
            self.showToast(self.scrollMode ? "捲動模式：滑動觸控板捲動頁面，按一下回到游標" : "游標模式")
        })
        sheet.addAction(UIAlertAction(title: "設定", style: .default) { [weak self] _ in self?.showSettings() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func promptAddress() {
        let alert = UIAlertController(title: "輸入網址或搜尋", message: nil, preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            field.text = self?.web?.url?.absoluteString
            field.placeholder = "例如 youtube.com 或 今天天氣"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "前往", style: .default) { [weak self, weak alert] _ in
            self?.open(alert?.textFields?.first?.text ?? "")
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func showSettings() {
        let sheet = UIAlertController(title: "設定", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "文字大小（目前 \(Int(pageZoom * 100))%）", style: .default) { [weak self] _ in
            self?.showZoomOptions()
        })
        sheet.addAction(UIAlertAction(title: "游標速度", style: .default) { [weak self] _ in
            self?.showSpeedOptions()
        })
        sheet.addAction(UIAlertAction(title: "將目前頁面設為首頁", style: .default) { [weak self] _ in
            guard let self, let url = self.web?.url?.absoluteString else { return }
            self.homeURL = url
            self.showToast("已設為首頁")
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func showZoomOptions() {
        let sheet = UIAlertController(title: "文字大小", message: nil, preferredStyle: .actionSheet)
        for zoom in [1.0, 1.25, 1.5, 1.75, 2.0] {
            let title = (abs(zoom - pageZoom) < 0.01 ? "✓ " : "") + "\(Int(zoom * 100))%"
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.pageZoom = zoom
                self?.web?.setPageZoom(zoom)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func showSpeedOptions() {
        let sheet = UIAlertController(title: "游標速度", message: nil, preferredStyle: .actionSheet)
        let options: [(String, CGFloat)] = [("慢", 1.0), ("中", 1.6), ("快", 2.4), ("很快", 3.2)]
        for (name, speed) in options {
            let title = (abs(speed - cursorSpeed) < 0.01 ? "✓ " : "") + name
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.cursorSpeed = speed
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    // MARK: 書籤

    private func addBookmark() {
        guard let web, let url = web.url?.absoluteString else { return }
        let title = (web.title?.isEmpty == false) ? web.title! : url
        var list = bookmarks
        list.removeAll { $0["url"] == url }
        list.insert(["title": title, "url": url], at: 0)
        bookmarks = list
        showToast("已加入書籤")
    }

    private func showBookmarks() {
        let list = bookmarks
        guard !list.isEmpty else {
            showToast("還沒有書籤")
            return
        }
        let sheet = UIAlertController(title: "書籤", message: nil, preferredStyle: .actionSheet)
        for item in list {
            sheet.addAction(UIAlertAction(title: item["title"] ?? item["url"] ?? "", style: .default) { [weak self] _ in
                self?.open(item["url"] ?? "")
            })
        }
        sheet.addAction(UIAlertAction(title: "刪除書籤…", style: .destructive) { [weak self] _ in
            self?.showDeleteBookmarks()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    private func showDeleteBookmarks() {
        let sheet = UIAlertController(title: "刪除哪一個書籤？", message: nil, preferredStyle: .actionSheet)
        for item in bookmarks {
            sheet.addAction(UIAlertAction(title: item["title"] ?? "", style: .destructive) { [weak self] _ in
                self?.bookmarks.removeAll { $0["url"] == item["url"] }
                self?.showToast("已刪除")
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(sheet, animated: true)
    }

    // MARK: 工具

    private func open(_ input: String) {
        guard let url = normalizedURL(from: input) else { return }
        web?.load(url)
    }

    private func normalizedURL(from input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }
        if !text.contains(" "), text.contains("."), let url = URL(string: "https://" + text) {
            return url
        }
        var components = URLComponents(string: "https://www.google.com/search")!
        components.queryItems = [URLQueryItem(name: "q", value: text)]
        return components.url
    }

    private func showToast(_ text: String) {
        toastLabel.text = text
        toastWork?.cancel()
        UIView.animate(withDuration: 0.2) { self.toastLabel.alpha = 1 }
        let work = DispatchWorkItem { [weak self] in
            UIView.animate(withDuration: 0.4) { self?.toastLabel.alpha = 0 }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}
