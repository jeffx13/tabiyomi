import Foundation
import ObjectiveC
import WebKit

protocol InterceptionDecider: AnyObject {
    func shouldInterceptRequest(
        _ request: [String: Any],
        completion: @escaping ([String: Any]?) -> Void
    )
}

/// WKWebView refuses http(s) handlers unless handlesURLScheme is faked
enum HTTPInterception {
    static let markerPrefix = "mangayomi-intercept-"

    static weak var decider: InterceptionDecider?

    fileprivate static var registeringHTTPHandlers = false

    private static var installed: Bool?

    static func install() -> Bool {
        if let installed { return installed }
        let result =
            exchange(
                WKWebView.self,
                #selector(WKWebView.handlesURLScheme(_:)),
                #selector(WKWebView.mangayomi_handlesURLScheme(_:)),
                classMethod: true
            )
            && exchange(
                WKWebViewConfiguration.self,
                #selector(WKWebViewConfiguration.setURLSchemeHandler(_:forURLScheme:)),
                #selector(WKWebViewConfiguration.mangayomi_setURLSchemeHandler(_:forURLScheme:)),
                classMethod: false
            )
        installed = result
        return result
    }

    private static func exchange(
        _ type: AnyClass,
        _ original: Selector,
        _ replacement: Selector,
        classMethod: Bool
    ) -> Bool {
        let lookup = classMethod ? class_getClassMethod : class_getInstanceMethod
        guard let originalMethod = lookup(type, original),
              let replacementMethod = lookup(type, replacement)
        else { return false }
        method_exchangeImplementations(originalMethod, replacementMethod)
        return true
    }
}

extension WKWebView {
    @objc fileprivate class func mangayomi_handlesURLScheme(_ urlScheme: String) -> Bool {
        if HTTPInterception.registeringHTTPHandlers {
            let scheme = urlScheme.lowercased()
            if scheme == "http" || scheme == "https" { return false }
        }
        // Swizzled, this calls the original
        return mangayomi_handlesURLScheme(urlScheme)
    }
}

extension WKWebViewConfiguration {
    @objc fileprivate func mangayomi_setURLSchemeHandler(
        _ urlSchemeHandler: WKURLSchemeHandler?,
        forURLScheme urlScheme: String
    ) {
        // Swizzled, this calls the original
        mangayomi_setURLSchemeHandler(urlSchemeHandler, forURLScheme: urlScheme)

        guard urlScheme.hasPrefix(HTTPInterception.markerPrefix) else { return }
        let sessionId = String(urlScheme.dropFirst(HTTPInterception.markerPrefix.count))
        let handler = HTTPSchemeHandler(sessionId: sessionId)
        HTTPInterception.registeringHTTPHandlers = true
        defer { HTTPInterception.registeringHTTPHandlers = false }
        mangayomi_setURLSchemeHandler(handler, forURLScheme: "https")
        mangayomi_setURLSchemeHandler(handler, forURLScheme: "http")
    }
}

final class HTTPSchemeHandler: NSObject, WKURLSchemeHandler, URLSessionDataDelegate {
    private final class Load {
        let task: WKURLSchemeTask
        weak var webView: WKWebView?
        var stopped = false
        var isMainFrame = false
        var dataTask: URLSessionDataTask?
        var response: URLResponse?
        var responseDelivered = false
        var bufferedData = Data()
        var completion: Error??

        init(task: WKURLSchemeTask, webView: WKWebView) {
            self.task = task
            self.webView = webView
        }
    }

    let sessionId: String
    private var loads: [ObjectIdentifier: Load] = [:]
    private var loadsByDataTask: [Int: Load] = [:]

    private var createdSession: URLSession?

    private var session: URLSession {
        if let createdSession { return createdSession }
        let configuration = URLSessionConfiguration.default
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration, delegate: WeakSessionDelegate(self), delegateQueue: .main)
        createdSession = session
        return session
    }

    init(sessionId: String) {
        self.sessionId = sessionId
    }

    deinit {
        createdSession?.invalidateAndCancel()
    }

    // MARK: WKURLSchemeHandler

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let load = Load(task: urlSchemeTask, webView: webView)
        loads[ObjectIdentifier(urlSchemeTask)] = load
        let request = urlSchemeTask.request
        load.isMainFrame = request.url.map { Self.isMainFrame(request, url: $0) } ?? false
        let body = Self.body(of: request)

        guard HTTPInterception.decider != nil, let url = request.url else {
            loadFromNetwork(load, request: request, body: body)
            return
        }
        askDecider(for: request, in: load, isRedirect: false) { [weak self] answer in
            guard let self, !load.stopped else { return }
            if let answer {
                self.serve(load, answer: answer, url: url)
            } else {
                self.loadFromNetwork(load, request: request, body: body)
            }
        }
    }

    private func askDecider(
        for request: URLRequest,
        in load: Load,
        isRedirect: Bool,
        completion: @escaping ([String: Any]?) -> Void
    ) {
        guard let decider = HTTPInterception.decider, let url = request.url else {
            completion(nil)
            return
        }
        decider.shouldInterceptRequest([
            "session": sessionId,
            "url": url.absoluteString,
            "method": request.httpMethod ?? "GET",
            "headers": request.allHTTPHeaderFields ?? [:],
            "isForMainFrame": load.isMainFrame,
            "isRedirect": isRedirect,
        ], completion: completion)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        guard let load = loads.removeValue(forKey: ObjectIdentifier(urlSchemeTask)) else { return }
        load.stopped = true
        if let dataTask = load.dataTask {
            loadsByDataTask.removeValue(forKey: dataTask.taskIdentifier)
            dataTask.cancel()
        }
    }

    // MARK: Serving the app's answer

    private func serve(_ load: Load, answer: [String: Any], url: URL) {
        let statusCode = (answer["statusCode"] as? Int) ?? 200
        var headers = (answer["headers"] as? [String: String]) ?? [:]
        if !headers.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }),
           let mimeType = answer["mimeType"] as? String, !mimeType.isEmpty {
            if let encoding = answer["encoding"] as? String, !encoding.isEmpty {
                headers["Content-Type"] = "\(mimeType); charset=\(encoding)"
            } else {
                headers["Content-Type"] = mimeType
            }
        }
        let body = (answer["body"] as? Data) ?? Data()
        let response =
            HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: answer["mimeType"] as? String, expectedContentLength: body.count, textEncodingName: answer["encoding"] as? String)
        load.task.didReceive(response)
        load.task.didReceive(body)
        load.task.didFinish()
        finish(load)
    }

    // MARK: Loading from the network

    private func loadFromNetwork(_ load: Load, request: URLRequest, body: Data?) {
        var outgoing = request
        outgoing.httpBody = body
        outgoing.httpShouldHandleCookies = false
        if outgoing.value(forHTTPHeaderField: "User-Agent") == nil,
           let userAgent = load.webView?.customUserAgent, !userAgent.isEmpty {
            outgoing.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        withCookies(for: outgoing, in: load) { [weak self] prepared in
            guard let self, !load.stopped else { return }
            let dataTask = self.session.dataTask(with: prepared)
            load.dataTask = dataTask
            self.loadsByDataTask[dataTask.taskIdentifier] = load
            dataTask.resume()
        }
    }

    private func withCookies(
        for request: URLRequest,
        in load: Load,
        completion: @escaping (URLRequest) -> Void
    ) {
        guard let url = request.url, let store = load.webView?.configuration.websiteDataStore.httpCookieStore,
              request.value(forHTTPHeaderField: "Cookie") == nil
        else {
            completion(request)
            return
        }
        store.getAllCookies { cookies in
            var prepared = request
            var matching = cookies.filter { Self.cookie($0, matches: url) }
            // WebKit withholds SameSite cookies from cross-site subresources
            if !load.isMainFrame, Self.isCrossSite(request) {
                matching = matching.filter { $0.sameSitePolicy == nil }
            }
            for (name, value) in HTTPCookie.requestHeaderFields(with: matching) {
                prepared.setValue(value, forHTTPHeaderField: name)
            }
            completion(prepared)
        }
    }

    private func storeCookies(
        from response: URLResponse,
        in load: Load,
        completion: @escaping () -> Void
    ) {
        guard let http = response as? HTTPURLResponse, let url = http.url,
              let store = load.webView?.configuration.websiteDataStore.httpCookieStore
        else {
            completion()
            return
        }
        let fields = http.allHeaderFields.reduce(into: [String: String]()) { result, entry in
            if let name = entry.key as? String, let value = entry.value as? String { result[name] = value }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        guard !cookies.isEmpty else {
            completion()
            return
        }
        let group = DispatchGroup()
        for cookie in cookies {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main, execute: completion)
    }

    // MARK: URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        completionHandler(.allow)
        guard let load = loadsByDataTask[dataTask.taskIdentifier], !load.stopped else { return }
        load.response = response
        storeCookies(from: response, in: load) { [weak self] in
            guard let self, !load.stopped else { return }
            load.task.didReceive(Self.forWebKit(response))
            load.responseDelivered = true
            if !load.bufferedData.isEmpty {
                load.task.didReceive(load.bufferedData)
                load.bufferedData = Data()
            }
            if let completion = load.completion {
                self.complete(load, error: completion)
            }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let load = loadsByDataTask[dataTask.taskIdentifier], !load.stopped else { return }
        if load.responseDelivered {
            load.task.didReceive(data)
        } else {
            load.bufferedData.append(data)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let load = loadsByDataTask.removeValue(forKey: task.taskIdentifier), !load.stopped else { return }
        if load.responseDelivered || load.response == nil {
            complete(load, error: error)
        } else {
            load.completion = .some(error)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let load = loadsByDataTask[task.taskIdentifier], !load.stopped else {
            completionHandler(nil)
            return
        }
        storeCookies(from: response, in: load) { [weak self] in
            guard let self, !load.stopped else {
                completionHandler(nil)
                return
            }
            var next = request
            next.httpShouldHandleCookies = false
            next.setValue(nil, forHTTPHeaderField: "Cookie")
            self.withCookies(for: next, in: load) { prepared in
                guard !load.stopped else {
                    completionHandler(nil)
                    return
                }
                self.askDecider(for: prepared, in: load, isRedirect: true) { [weak self] answer in
                    guard let self, !load.stopped else {
                        completionHandler(nil)
                        return
                    }
                    if let answer, let url = prepared.url {
                        completionHandler(nil)
                        if let dataTask = load.dataTask {
                            self.loadsByDataTask.removeValue(forKey: dataTask.taskIdentifier)
                            dataTask.cancel()
                        }
                        self.serve(load, answer: answer, url: url)
                        return
                    }
                    self.followRedirect(load, response: response, to: prepared, completionHandler: completionHandler)
                }
            }
        }
    }

    private func followRedirect(
        _ load: Load,
        response: HTTPURLResponse,
        to prepared: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if !Self.reportRedirect(on: load.task, response: response, newRequest: prepared, completion: completionHandler) {
            completionHandler(prepared)
        }
    }

    // MARK: Helpers

    private func complete(_ load: Load, error: Error?) {
        guard !load.stopped else { return }
        if let error {
            load.task.didFailWithError(error)
        } else {
            if !load.responseDelivered, let url = load.task.request.url {
                load.task.didReceive(URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
            }
            load.task.didFinish()
        }
        finish(load)
    }

    private func finish(_ load: Load) {
        loads.removeValue(forKey: ObjectIdentifier(load.task))
        if let dataTask = load.dataTask { loadsByDataTask.removeValue(forKey: dataTask.taskIdentifier) }
    }

    /// URLSession already decoded the body, drop Content-Encoding and length
    private static func forWebKit(_ response: URLResponse) -> URLResponse {
        guard let http = response as? HTTPURLResponse, let url = http.url else { return response }
        var fields: [(name: String, value: String)] = []
        for (key, value) in http.allHeaderFields {
            guard let name = key as? String, let value = value as? String else { continue }
            fields.append((name, value))
        }
        let decoded = fields.contains { $0.name.lowercased() == "content-encoding" }
        var headers: [String: String] = [:]
        for (name, value) in fields {
            let lowered = name.lowercased()
            if lowered == "content-encoding" || (decoded && lowered == "content-length") { continue }
            headers[name] = value
        }
        return HTTPURLResponse(url: url, statusCode: http.statusCode, httpVersion: "HTTP/1.1", headerFields: headers) ?? response
    }

    private static func reportRedirect(
        on task: WKURLSchemeTask,
        response: HTTPURLResponse,
        newRequest: URLRequest,
        completion: @escaping (URLRequest?) -> Void
    ) -> Bool {
        let selector = NSSelectorFromString("_willPerformRedirection:newRequest:completionHandler:")
        let target = task as AnyObject
        guard target.responds(to: selector) else { return false }
        typealias Redirect = @convention(c) (
            AnyObject, Selector, URLResponse, NSURLRequest, @escaping @convention(block) (NSURLRequest?) -> Void
        ) -> Void
        let implementation = unsafeBitCast(target.method(for: selector), to: Redirect.self)
        implementation(target, selector, response, newRequest as NSURLRequest) { proposed in
            completion(proposed.map { $0 as URLRequest })
        }
        return true
    }

    private static func isMainFrame(_ request: URLRequest, url: URL) -> Bool {
        if let destination = request.value(forHTTPHeaderField: "Sec-Fetch-Dest") {
            return destination == "document"
        }
        return request.mainDocumentURL == url
    }

    private static func isCrossSite(_ request: URLRequest) -> Bool {
        guard let page = request.mainDocumentURL?.host?.lowercased(),
              let host = request.url?.host?.lowercased()
        else { return false }
        return site(of: page) != site(of: host)
    }

    private static func site(of host: String) -> String {
        host.split(separator: ".").suffix(2).joined(separator: ".")
    }

    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }

    private static func cookie(_ cookie: HTTPCookie, matches url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if let expires = cookie.expiresDate, expires < Date() { return false }
        if cookie.isSecure, url.scheme?.lowercased() != "https" { return false }

        var domain = cookie.domain.lowercased()
        let includesSubdomains = domain.hasPrefix(".")
        if includesSubdomains { domain.removeFirst() }
        guard host == domain || (includesSubdomains && host.hasSuffix("." + domain)) else { return false }

        let path = url.path.isEmpty ? "/" : url.path
        let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
        guard path.hasPrefix(cookiePath) else { return false }
        return cookiePath.hasSuffix("/") || path.count == cookiePath.count
            || path[path.index(path.startIndex, offsetBy: cookiePath.count)] == "/"
    }
}

/// URLSession retains its delegate until invalidated, so hold weakly
private final class WeakSessionDelegate: NSObject, URLSessionDataDelegate {
    private weak var handler: HTTPSchemeHandler?

    init(_ handler: HTTPSchemeHandler) {
        self.handler = handler
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let handler else { return completionHandler(.cancel) }
        handler.urlSession(session, dataTask: dataTask, didReceive: response, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        handler?.urlSession(session, dataTask: dataTask, didReceive: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        handler?.urlSession(session, task: task, didCompleteWithError: error)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let handler else { return completionHandler(nil) }
        handler.urlSession(
            session, task: task, willPerformHTTPRedirection: response, newRequest: request,
            completionHandler: completionHandler)
    }
}
