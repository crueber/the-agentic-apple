import Foundation

public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data
    public var headers: [String: String]
    public init(status: Int, body: Data, headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }
    public var json: [String: Any]? { Sanitize.jsonObject(body) }
}

public enum HTTPError: Error, Sendable, CustomStringConvertible {
    case transport(String)
    case tooLarge
    case invalidURL
    /// A request carrying credentials was aimed at a host outside `UsageHosts`.
    case hostNotAllowed(String)

    public var description: String {
        switch self {
        case .transport(let m): return m
        case .tooLarge: return "response too large"
        case .invalidURL: return "invalid URL"
        case .hostNotAllowed(let host): return "refused to send credentials to \(host.isEmpty ? "that address" : host)"
        }
    }
}

/// The only hosts that may receive an agent's saved sign-in or key: exact
/// host match, HTTPS, default port, no user info. Enforced for every request
/// that carries an `Authorization` header through `CollectorContext.httpClient`,
/// so a URL read from a file (OpenCode's console server) can never take a
/// token anywhere else.
public enum UsageHosts {
    public static let allowed: Set<String> = [
        "openrouter.ai",
        "api.anthropic.com",
        "chatgpt.com",
        "cli-chat-proxy.grok.com",
        "opencode.ai",
        "cloudcode-pa.googleapis.com",
        "daily-cloudcode-pa.googleapis.com",
    ]

    public static func isAllowed(_ urlString: String) -> Bool {
        guard let c = URLComponents(string: urlString), c.scheme?.lowercased() == "https",
              let host = c.host?.lowercased(), c.user == nil, c.password == nil,
              c.port == nil || c.port == 443 else { return false }
        return allowed.contains(host)
    }

    static func carriesCredentials(_ headers: [String: String]) -> Bool {
        headers.keys.contains { $0.lowercased() == "authorization" }
    }

    /// Throws `hostNotAllowed` when credentials would leave for a host outside the list.
    static func check(_ url: String, _ headers: [String: String]) throws {
        guard carriesCredentials(headers), !isAllowed(url) else { return }
        throw HTTPError.hostNotAllowed(URLComponents(string: url)?.host.map { Sanitize.plain($0, max: 80) } ?? "")
    }
}

/// Injectable HTTP: the real one uses URLSession; tests pass closures.
public struct HTTPClient: Sendable {
    public typealias Get = @Sendable (_ url: String, _ headers: [String: String]) async throws -> HTTPResponse
    public typealias Post = @Sendable (_ url: String, _ headers: [String: String], _ body: Data) async throws -> HTTPResponse

    public var get: Get
    /// JSON POST (OpenRouter analytics, Antigravity's Cloud Code calls). nil = this client cannot POST.
    public var post: Post?

    public init(get: @escaping Get, post: Post? = nil) {
        self.get = get
        self.post = post
    }

    public static let maxBody = 1024 * 1024
    /// Request bodies are small JSON documents.
    public static let maxRequestBody = 16 * 1024
    public static let timeout: TimeInterval = 15

    /// HTTPS only, no redirects followed, no cookies, no cache, 1 MB cap, 15 s timeout.
    public static let live = HTTPClient(
        get: { url, headers in try await perform("GET", url, headers, body: nil) },
        post: { url, headers, body in try await perform("POST", url, headers, body: body) })

    static func perform(_ method: String, _ urlString: String, _ headers: [String: String], body: Data?) async throws -> HTTPResponse {
        guard let url = URL(string: urlString), url.scheme == "https" else { throw HTTPError.invalidURL }
        if let body, body.count > maxRequestBody { throw HTTPError.tooLarge }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpShouldHandleCookies = false
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if let body { request.httpBody = body }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.urlCache = nil
        config.httpCookieStorage = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            guard data.count <= maxBody else { throw HTTPError.tooLarge }
            let http = response as? HTTPURLResponse
            var h: [String: String] = [:]
            for (k, v) in http?.allHeaderFields ?? [:] { h[String(describing: k).lowercased()] = String(describing: v) }
            return HTTPResponse(status: http?.statusCode ?? 0, body: data, headers: h)
        } catch let e as HTTPError {
            throw e
        } catch {
            throw HTTPError.transport((error as NSError).localizedDescription)
        }
    }
}

extension HTTPClient {
    /// This client with `UsageHosts.check` in front of every request.
    public func guardingCredentials() -> HTTPClient {
        let inner = self
        let post: Post? = inner.post.map { send in
            { url, headers, body in
                try UsageHosts.check(url, headers)
                return try await send(url, headers, body)
            }
        }
        return HTTPClient(get: { url, headers in
            try UsageHosts.check(url, headers)
            return try await inner.get(url, headers)
        }, post: post)
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

extension CollectorContext {
    /// The collectors' HTTP client (injected in tests, else `.live`), wrapped so
    /// a request carrying an `Authorization` header only reaches `UsageHosts`.
    public var httpClient: HTTPClient { (http ?? .live).guardingCredentials() }

    /// Find a tool: explicit override wins, else search PATH.
    public func resolveCommand(_ override: String, default name: String) -> String? {
        let o = override.trimmingCharacters(in: .whitespaces)
        if !o.isEmpty { return Shell.which(o, searchPath: searchPath) }
        return Shell.which(name, searchPath: searchPath)
    }

    /// Environment for child processes: the caller's, with PATH set to our search path and HOME to `home`.
    public var childEnvironment: [String: String] {
        var env = environment
        env["PATH"] = searchPath.joined(separator: ":")
        env["HOME"] = home.path
        return env
    }
}
