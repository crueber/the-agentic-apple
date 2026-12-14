import Foundation
import AgenticCore

/// Codex: a fake `codex` app-server (a shell script speaking JSON-RPC lines),
/// a temporary HOME with synthetic ~/.codex files. Fully offline.
enum CodexTests {
    static let now = Date(timeIntervalSince1970: 1_794_916_800) // 2026-11-17T12:00:00Z
    static let fm = FileManager.default
    static let fast = CodexCollector(requestTimeout: 3, accountTimeout: 1)
    /// Every context gets this unless a test injects its own: the direct path never reaches the network.
    static let offline = HTTPClient { _, _ in throw HTTPError.transport("offline") }

    struct Setup {
        var home: URL
        var bin: String
        var marker: URL
        var log: URL
    }

    /// A temp HOME with ~/.codex/auth.json (ChatGPT sign-in, synthetic values)
    /// and the fake codex at $HOME/bin/codex.
    static func setup(_ label: String, auth: String? = #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"id_token":"synthetic","access_token":"synthetic","refresh_token":"synthetic","account_id":"acct-demo"}}"#,
                      withBinary: Bool = true) -> Setup {
        let home = Fixtures.tempHome(label)
        let codexHome = home.appendingPathComponent(".codex")
        try? fm.createDirectory(at: codexHome, withIntermediateDirectories: true)
        if let auth { try? auth.write(to: codexHome.appendingPathComponent("auth.json"), atomically: true, encoding: .utf8) }
        let script = String(decoding: Fixtures.data("codex/fake-codex.sh"), as: UTF8.self)
        let bin = withBinary ? Fixtures.fakeBinary(in: home, name: "codex", script: script) : ""
        return Setup(home: home, bin: bin, marker: home.appendingPathComponent("launched"),
                     log: home.appendingPathComponent("rpc.log"))
    }

    static func context(_ s: Setup, response: String = "codex/ratelimits-by-id.json", mode: String = "ok",
                        extraEnv: [String: String] = [:], searchPath: [String]? = nil,
                        codexCommand: String = "", http: HTTPClient? = nil) -> CollectorContext {
        var env: [String: String] = [
            "HOME": s.home.path,
            "PATH": "/usr/bin:/bin",
            "FAKE_CODEX_RESPONSE": Fixtures.url(response).path,
            "FAKE_CODEX_MODE": mode,
            "FAKE_CODEX_MARKER": s.marker.path,
            "FAKE_CODEX_LOG": s.log.path,
        ]
        env.merge(extraEnv) { _, new in new }
        return CollectorContext(home: s.home, environment: env,
                                searchPath: searchPath ?? [s.home.appendingPathComponent("bin").path, "/usr/bin", "/bin"],
                                codexCommand: codexCommand, now: now, http: http ?? offline)
    }

    static func launched(_ s: Setup) -> Bool { fm.fileExists(atPath: s.marker.path) }

    static func run(_ t: TestRun) async {
        t.suite("Codex")
        await direct(t)

        // rateLimitsByLimitId: general windows first, model allowances after, legacy view ignored.
        do {
            let s = setup("codex-byid")
            let p = await fast.collect(context(s))
            t.check(launched(s), "app-server launched")
            t.equal(p.error, "", "no error")
            t.equal(p.hint, "", "no hint when healthy")
            t.equal(p.status, "")
            t.equal(p.available, true)
            t.equal(p.tier, "Plus · shared with ChatGPT", "plan name, shared with ChatGPT")
            t.near(p.readAt, now.timeIntervalSince1970 * 1000, 1, "readAt = now")
            t.equal(p.limits.map(\.key), ["session", "weekly", "scoped-weekly", "scoped-review"], "keys + order")
            t.equal(p.limits.map(\.label), ["Session (5-hour)", "Weekly (7-day)", "o3 Weekly", "Code review Weekly"], "labels")
            t.equal(p.limits.map(\.short), ["5h", "7d", "7d", "rev"], "shorts")
            if p.limits.count == 4 {
                t.near(p.limits[0].percent, 25)
                t.near(p.limits[0].resetsAt, 1_794_927_600_000, 0.5, "seconds → ms")
                t.near(p.limits[1].percent, 50)
                t.near(p.limits[1].resetsAt, 1_795_132_800_000, 0.5)
                t.near(p.limits[2].percent, 8)
                t.near(p.limits[3].percent, 10)
            }
            let rpcLog = (try? String(contentsOf: s.log, encoding: .utf8)) ?? ""
            t.check(rpcLog.contains("initialized"), "initialized notification sent")
        }

        // Legacy rateLimits only; no planType → account/read fallback; clamp.
        do {
            let s = setup("codex-legacy")
            let p = await fast.collect(context(s, response: "codex/ratelimits-legacy.json"))
            t.equal(p.tier, "Pro 200 · shared with ChatGPT", "plan from account/read")
            t.equal(p.limits.map(\.key), ["session", "weekly"])
            t.near(p.limits.first?.percent ?? -1, 61.5)
            t.near(p.limits.last?.percent ?? -1, 100, 0.001, "clamped to 100")
        }

        // A Business seat's spend cap without rate windows.
        do {
            let s = setup("codex-spend")
            let p = await fast.collect(context(s, response: "codex/ratelimits-spend.json"))
            t.equal(p.tier, "Business · shared with ChatGPT", "team → Business, shared with ChatGPT")
            t.equal(p.limits.count, 1)
            t.equal(p.limits.first?.key, "scoped-spend", "reference key for the titled spend row")
            t.equal(p.limits.first?.label, "Spend limit")
            t.equal(p.limits.first?.short, "$")
            t.near(p.limits.first?.percent ?? -1, 25, 0.001, "used / cap")
            t.near(p.limits.first?.resetsAt ?? -1, 1_795_478_400_000, 0.5)
        }

        // An answer without either view of the limits.
        do {
            let s = setup("codex-empty")
            let p = await fast.collect(context(s, response: "codex/ratelimits-empty.json"))
            t.equal(p.available, false)
            t.equal(p.status, "Codex limits unavailable")
            t.check(p.error.contains("without its rate limits"), "error: \(p.error)")
        }

        // Auth error from the server → Waiting for auth + login hint.
        do {
            let s = setup("codex-autherr")
            let p = await fast.collect(context(s, mode: "auth-error"))
            t.equal(p.available, false)
            t.equal(p.status, "Waiting for auth")
            t.equal(p.hint, "Run `codex login` to authenticate.")
            t.equal(p.error, "Codex is not signed in.", "an error, so the merge keeps last-good limits")
        }

        // Another server error → its message (sanitized).
        do {
            let s = setup("codex-othererr")
            let p = await fast.collect(context(s, mode: "other-error"))
            t.equal(p.status, "Codex limits unavailable")
            t.equal(p.error, "internal \u{2039}failure\u{203A}", "message passed through, sanitized")
        }

        // Dead with stderr → its last words; dead and silent → login hint; stall → timeout.
        do {
            let s = setup("codex-die")
            let p = await fast.collect(context(s, mode: "die-stderr"))
            t.check(p.error.hasPrefix("codex app-server exited:"), "stderr surfaced: \(p.error)")
            t.check(p.error.contains("error sending request"), "fatal line kept")

            let q = await fast.collect(context(s, mode: "die-silent"))
            t.equal(q.hint, "Run `codex login` to authenticate.", "silent exit → login hint")
            t.equal(q.status, "Codex limits unavailable")
            t.check(!q.error.isEmpty, "silent exit still carries an error")

            // Exits right after initialize: the `initialized` write meets a closed
            // pipe. Must fail cleanly (no SIGPIPE killing the self-test).
            let e = await fast.collect(context(s, mode: "exit-after-init"))
            t.equal(e.available, false)
            t.equal(e.status, "Codex limits unavailable")
            t.check(!e.error.isEmpty, "early exit reported: \(e.error)")

            let quick = CodexCollector(requestTimeout: 0.6, accountTimeout: 0.3)
            let started = Date()
            let r = await quick.collect(context(s, mode: "stall"))
            t.check(r.error.contains("did not answer account/rateLimits/read"), "stall named: \(r.error)")
            t.check(Date().timeIntervalSince(started) < 5, "bounded by the timeout")
        }

        // No credentials → no launch.
        do {
            let s = setup("codex-noauth", auth: nil)
            let p = await fast.collect(context(s))
            t.check(!launched(s), "no app-server without credentials")
            t.equal(p.available, false)
            t.equal(p.status, "Waiting for auth")
            t.equal(p.error, "Codex is not signed in.")
            t.equal(p.hint, "Run `codex login` to authenticate.")
        }

        // CODEX_ACCESS_TOKEN counts as credentials.
        do {
            let s = setup("codex-envtoken", auth: nil)
            let p = await fast.collect(context(s, extraEnv: ["CODEX_ACCESS_TOKEN": "synthetic"]))
            t.check(launched(s), "launched with an access token in the environment")
            t.equal(p.available, true)
        }

        // A keyring store keeps credentials outside auth.json → launch.
        do {
            let s = setup("codex-keyring", auth: nil)
            try? "# synthetic\nmodel = \"o3\"\ncli_auth_credentials_store = \"keyring\" # os store\n[profiles.x]\ncli_auth_credentials_store = \"file\"\n"
                .write(to: s.home.appendingPathComponent(".codex/config.toml"), atomically: true, encoding: .utf8)
            _ = await fast.collect(context(s))
            t.check(launched(s), "keyring store → ask Codex")
        }

        // API-key sign-in → unavailable, no launch.
        do {
            let s = setup("codex-apikey", auth: #"{"auth_mode":"apikey","OPENAI_API_KEY":"synthetic"}"#)
            let p = await fast.collect(context(s))
            t.check(!launched(s), "no app-server for an API key")
            t.equal(p.available, false)
            t.equal(p.hint, "Signed in with an API key, which has no plan limits.")
            t.equal(p.error, "")

            let o = setup("codex-apikey-old", auth: #"{"OPENAI_API_KEY":"synthetic","tokens":{"id_token":"synthetic"}}"#)
            _ = await fast.collect(context(o))
            t.check(!launched(o), "older login with a key and no auth_mode is an API-key login")

            let n = setup("codex-apikey-null", auth: #"{"OPENAI_API_KEY":"","tokens":{"id_token":"synthetic"}}"#)
            _ = await fast.collect(context(n))
            t.check(launched(n), "empty key → ChatGPT sign-in")
        }

        // Not in use at all: nothing to say.
        do {
            let home = Fixtures.tempHome("codex-unused")
            let ctx = CollectorContext(home: home, environment: ["HOME": home.path, "PATH": "/usr/bin:/bin"],
                                       searchPath: ["/usr/bin", "/bin"], now: now, http: offline)
            let p = await fast.collect(ctx)
            t.equal(p.available, false)
            t.equal(p.error, "")
            t.equal(p.status, "")
        }

        // ~/.codex exists but no binary anywhere.
        do {
            let s = setup("codex-nobin", withBinary: false)
            let p = await fast.collect(context(s))
            t.equal(p.status, "Codex limits unavailable")
            t.equal(p.error, "codex not found in PATH")
        }

        // mise: a shim (symlink to mise) and a `mise use` launcher on PATH are skipped;
        // `mise which` fails; a real install under installs/codex/<version> is used.
        do {
            let s = setup("codex-mise", withBinary: false)
            let script = String(decoding: Fixtures.data("codex/fake-codex.sh"), as: UTF8.self)
            let tools = s.home.appendingPathComponent("tools")
            let mise = Fixtures.fakeBinary(in: tools, name: "mise",
                                           script: "echo 'mise ERROR No version is set for shim: codex' >&2\nexit 1\n")
            let shims = s.home.appendingPathComponent(".local/share/mise/shims")
            try? fm.createDirectory(at: shims, withIntermediateDirectories: true)
            try? fm.createSymbolicLink(atPath: shims.appendingPathComponent("codex").path, withDestinationPath: mise)
            let lazyDir = s.home.appendingPathComponent("lazy")
            Fixtures.fakeBinary(in: lazyDir, name: "codex", script: "mise use -g codex@latest\nexec codex \"$@\"\n")
            let old = s.home.appendingPathComponent(".local/share/mise/installs/codex/0.9.0")
            let new = s.home.appendingPathComponent(".local/share/mise/installs/codex/0.10.1")
            Fixtures.fakeBinary(in: old, name: "codex", script: "exit 9\n")
            Fixtures.fakeBinary(in: new, name: "codex", script: script)
            let path = [shims.path, lazyDir.appendingPathComponent("bin").path, tools.appendingPathComponent("bin").path,
                        "/usr/bin", "/bin"]
            let p = await fast.collect(context(s, searchPath: path))
            t.check(launched(s), "real install launched")
            t.equal(p.available, true, "newest mise install used: \(p.error)")
            t.equal(p.tier, "Plus · shared with ChatGPT")
        }

        // npm global inside a mise node version: `bin/codex` → a `#!/usr/bin/env node`
        // script, run by that version's own node (no node anywhere else on PATH).
        do {
            let s = setup("codex-npm-node", withBinary: false)
            let script = String(decoding: Fixtures.data("codex/fake-codex.sh"), as: UTF8.self)
            let nodeRoot = s.home.appendingPathComponent(".local/share/mise/installs/node")
            let version = nodeRoot.appendingPathComponent("26.8.0")
            let pkg = version.appendingPathComponent("lib/node_modules/@openai/codex/bin")
            try? fm.createDirectory(at: pkg, withIntermediateDirectories: true)
            let js = pkg.appendingPathComponent("codex.js")
            try? ("#!/usr/bin/env node\n" + script).write(to: js, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: js.path)
            // A fake `node` that runs the wrapper as a shell script.
            Fixtures.fakeBinary(in: version, name: "node", script: "f=\"$1\"; shift; exec /bin/sh \"$f\" \"$@\"\n")
            try? fm.createSymbolicLink(atPath: version.appendingPathComponent("bin/codex").path,
                                       withDestinationPath: "../lib/node_modules/@openai/codex/bin/codex.js")
            try? fm.createDirectory(at: nodeRoot.appendingPathComponent("22.1.0/bin"), withIntermediateDirectories: true)
            try? fm.createSymbolicLink(atPath: nodeRoot.appendingPathComponent("latest").path, withDestinationPath: "./22.1.0")
            let p = await fast.collect(context(s, searchPath: ["/usr/bin", "/bin"]))
            t.check(launched(s), "npm codex launched via its own node")
            t.equal(p.available, true, "npm global under mise node: \(p.error)")
        }

        // mise: `mise which codex` resolves an installed binary.
        do {
            let s = setup("codex-misewhich", withBinary: false)
            let script = String(decoding: Fixtures.data("codex/fake-codex.sh"), as: UTF8.self)
            let real = Fixtures.fakeBinary(in: s.home.appendingPathComponent("npm"), name: "codex", script: script)
            let tools = s.home.appendingPathComponent("tools")
            Fixtures.fakeBinary(in: tools, name: "mise",
                                script: "[ \"$1 $2\" = \"which codex\" ] && [ \"$MISE_OFFLINE\" = 1 ] && echo '\(real)' && exit 0\nexit 1\n")
            let p = await fast.collect(context(s, searchPath: [tools.appendingPathComponent("bin").path, "/usr/bin", "/bin"]))
            t.equal(p.available, true, "resolved by mise which: \(p.error)")
        }

        // Explicit override path wins.
        do {
            let s = setup("codex-override", withBinary: false)
            let script = String(decoding: Fixtures.data("codex/fake-codex.sh"), as: UTF8.self)
            let custom = Fixtures.fakeBinary(in: s.home.appendingPathComponent("custom"), name: "codex-cli", script: script)
            let p = await fast.collect(context(s, searchPath: ["/usr/bin", "/bin"], codexCommand: custom))
            t.equal(p.available, true, "override used")
        }
    }
}

// MARK: - Direct wham/usage (CodexDirect.swift)

extension CodexTests {
    final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [(String, [String: String])] = []
        func add(_ url: String, _ headers: [String: String]) { lock.withLock { items.append((url, headers)) } }
        var all: [(String, [String: String])] { lock.withLock { items } }
    }

    /// A synthetic unsigned JWT whose `exp` is `exp` (epoch seconds).
    static func jwt(exp: Double) -> String {
        let payload = Data(#"{"sub":"synthetic","exp":\#(Int(exp))}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "eyJhbGciOiJub25lIn0.\(payload).c2lnbmF0dXJl"
    }

    static func chatgptAuth(token: String) -> String {
        #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"id_token":"synthetic","access_token":"\#(token)","refresh_token":"synthetic","account_id":"acct-demo"}}"#
    }

    static func whamHTTP(_ fixture: String, status: Int = 200, _ requests: Requests) -> HTTPClient {
        HTTPClient { url, headers in
            requests.add(url, headers)
            return HTTPResponse(status: status, body: Fixtures.data(fixture))
        }
    }

    static func direct(_ t: TestRun) async {
        let valid = jwt(exp: now.timeIntervalSince1970 + 3600)

        // Direct answer: no app-server, same rows as the app-server path for the same numbers.
        do {
            let s = setup("codex-direct", auth: chatgptAuth(token: valid))
            let requests = Requests()
            let p = await fast.collect(context(s, http: whamHTTP("codex/wham-usage.json", requests)))
            t.check(!launched(s), "direct answer → app-server not started")
            t.equal(p.source, "codex-direct")
            t.equal(p.error, "")
            t.equal(p.available, true)
            t.equal(p.tier, "Plus · shared with ChatGPT")
            t.near(p.readAt, now.timeIntervalSince1970 * 1000, 1)
            t.equal(requests.all.count, 1, "one request")
            if let (url, headers) = requests.all.first {
                t.equal(url, CodexCollector.usageEndpoint)
                t.equal(headers["Authorization"], "Bearer \(valid)", "saved access token as Bearer")
                t.equal(headers["ChatGPT-Account-Id"], "acct-demo", "workspace header")
            }

            let a = setup("codex-direct-parity")
            let viaServer = await fast.collect(context(a, response: "codex/ratelimits-by-id.json"))
            t.equal(viaServer.source, "codex-app-server")
            t.equal(p.limits.map(\.key), viaServer.limits.map(\.key), "parity: keys")
            t.equal(p.limits.map(\.label), viaServer.limits.map(\.label), "parity: labels")
            t.equal(p.limits.map(\.short), viaServer.limits.map(\.short), "parity: shorts")
            t.equal(p.limits.map(\.percent), viaServer.limits.map(\.percent), "parity: percents")
            t.equal(p.limits.map(\.resetsAt), viaServer.limits.map(\.resetsAt), "parity: resets")
            t.equal(p.limits.map(\.windowMs), viaServer.limits.map(\.windowMs), "parity: window lengths")
            t.equal(viaServer.limits.map(\.windowMs), [5 * PaceMath.hourMs, PaceMath.weekMs, PaceMath.weekMs, PaceMath.weekMs],
                    "windowDurationMins → ms")
            t.equal(p.tier, viaServer.tier, "parity: tier")
        }

        // A Business seat's spend cap with no windows: same row as the app-server's.
        do {
            let s = setup("codex-direct-spend", auth: chatgptAuth(token: valid))
            let p = await fast.collect(context(s, http: whamHTTP("codex/wham-usage-spend.json", Requests())))
            let a = setup("codex-direct-spend-parity")
            let viaServer = await fast.collect(context(a, response: "codex/ratelimits-spend.json"))
            t.equal(p.source, "codex-direct")
            t.equal(p.tier, "Business · shared with ChatGPT")
            t.equal(p.limits.map(\.key), viaServer.limits.map(\.key), "spend parity: keys")
            t.equal(p.limits.map(\.percent), viaServer.limits.map(\.percent), "spend parity: percent")
            t.equal(p.limits.map(\.resetsAt), viaServer.limits.map(\.resetsAt), "spend parity: reset")
            t.equal(p.limits.map(\.windowMs), viaServer.limits.map(\.windowMs), "spend parity: window")
            t.check(p.limits.allSatisfy { $0.resetsAt == 0 || ($0.windowMs ?? 0) >= 28 * PaceMath.dayMs },
                    "the spend cap is paced over the month to its reset")
        }

        // Shared ChatGPT and Codex allowance (December 2026): Pro and Business Premium
        // have a weekly window only, in either slot; Free has one 30-day window.
        for (name, wham, server, keys, labels, shorts, windowMs, tier) in [
            ("weekly-only", "codex/wham-usage-weekly-only.json", "codex/ratelimits-weekly-only.json",
             ["weekly"], ["Weekly (7-day)"], ["7d"], [PaceMath.weekMs], "Pro 200 · shared with ChatGPT"),
            ("secondary-only", "codex/wham-usage-secondary-only.json", "codex/ratelimits-secondary-only.json",
             ["weekly"], ["Weekly (7-day)"], ["7d"], [PaceMath.weekMs], "Business Premium · shared with ChatGPT"),
            ("monthly", "codex/wham-usage-monthly.json", "codex/ratelimits-monthly.json",
             ["monthly"], ["Monthly"], ["1m"], [30 * PaceMath.dayMs], "Free"),
        ] as [(String, String, String, [String], [String], [String], [Double], String)] {
            let s = setup("codex-direct-\(name)", auth: chatgptAuth(token: valid))
            let p = await fast.collect(context(s, http: whamHTTP(wham, Requests())))
            let a = setup("codex-server-\(name)")
            let viaServer = await fast.collect(context(a, response: server))
            t.equal(p.source, "codex-direct", "\(name): direct")
            t.equal(viaServer.source, "codex-app-server", "\(name): app-server")
            for (path, q) in [("direct", p), ("app-server", viaServer)] {
                t.equal(q.limits.map(\.key), keys, "\(name) \(path): keys")
                t.equal(q.limits.map(\.label), labels, "\(name) \(path): labels")
                t.equal(q.limits.map(\.short), shorts, "\(name) \(path): shorts")
                t.equal(q.limits.compactMap(\.windowMs), windowMs, "\(name) \(path): window length")
                t.equal(q.tier, tier, "\(name) \(path): tier")
            }
            t.equal(p.limits.map(\.percent), viaServer.limits.map(\.percent), "\(name): parity percents")
            t.equal(p.limits.map(\.resetsAt), viaServer.limits.map(\.resetsAt), "\(name): parity resets")
        }

        // Window names follow Codex's /status: daily, annual, and ±5% of five hours is a session.
        do {
            let s = setup("codex-spans")
            let p = await fast.collect(context(s, response: "codex/ratelimits-spans.json"))
            t.equal(p.limits.map(\.key), ["daily", "annual", "scoped-session"], "spans: keys")
            t.equal(p.limits.map(\.label), ["Daily", "Annual", "o3 Session"], "spans: labels")
            t.equal(p.limits.map(\.short), ["1d", "1y", "5h"], "spans: shorts")
            t.equal(p.tier, "Academic Researchers", "sci plan name, not shared")
        }

        // Expired token: no request at all, the app-server runs (and may renew Codex's own sign-in).
        do {
            let s = setup("codex-direct-expired", auth: chatgptAuth(token: jwt(exp: now.timeIntervalSince1970 - 10)))
            let requests = Requests()
            let p = await fast.collect(context(s, http: whamHTTP("codex/wham-usage.json", requests)))
            t.check(requests.all.isEmpty, "expired token → no direct request")
            t.check(launched(s), "expired token → app-server")
            t.equal(p.source, "codex-app-server")
        }
        // Expiring within the margin counts as expired.
        do {
            let s = setup("codex-direct-margin", auth: chatgptAuth(token: jwt(exp: now.timeIntervalSince1970 + 30)))
            let requests = Requests()
            _ = await fast.collect(context(s, http: whamHTTP("codex/wham-usage.json", requests)))
            t.check(requests.all.isEmpty, "token expiring within a minute → no direct request")
        }

        // Refused, rate limited or empty → app-server.
        for (label, status, fixture) in [("401", 401, "codex/wham-usage.json"), ("429", 429, "codex/wham-usage.json"),
                                         ("empty", 200, "codex/wham-usage-empty.json")] {
            let s = setup("codex-direct-\(label)", auth: chatgptAuth(token: valid))
            let requests = Requests()
            let p = await fast.collect(context(s, http: whamHTTP(fixture, status: status, requests)))
            t.equal(requests.all.count, 1, "\(label): direct tried once")
            t.check(launched(s), "\(label): falls back to the app-server")
            t.equal(p.source, "codex-app-server", "\(label): app-server answered")
            t.equal(p.limits.map(\.key), ["session", "weekly", "scoped-weekly", "scoped-review"], "\(label): app-server limits")
        }

        // Paths that never read the token: keyring store, API key, CODEX_ACCESS_TOKEN.
        do {
            let k = setup("codex-direct-keyring", auth: chatgptAuth(token: valid))
            try? "cli_auth_credentials_store = \"keyring\"\n".write(
                to: k.home.appendingPathComponent(".codex/config.toml"), atomically: true, encoding: .utf8)
            let rk = Requests()
            _ = await fast.collect(context(k, http: whamHTTP("codex/wham-usage.json", rk)))
            t.check(rk.all.isEmpty, "keyring store → no direct request")

            let api = setup("codex-direct-apikey", auth: #"{"auth_mode":"apikey","OPENAI_API_KEY":"sk-synthetic","tokens":{"access_token":"\#(valid)"}}"#)
            let ra = Requests()
            let pa = await fast.collect(context(api, http: whamHTTP("codex/wham-usage.json", ra)))
            t.check(ra.all.isEmpty, "API-key sign-in → no direct request")
            t.equal(pa.hint, "Signed in with an API key, which has no plan limits.")

            let e = setup("codex-direct-envtoken", auth: chatgptAuth(token: valid))
            let re = Requests()
            _ = await fast.collect(context(e, extraEnv: ["CODEX_ACCESS_TOKEN": "synthetic"], http: whamHTTP("codex/wham-usage.json", re)))
            t.check(re.all.isEmpty, "CODEX_ACCESS_TOKEN → app-server, no direct request")
        }

        // No codex binary at all: the direct path still answers.
        do {
            let s = setup("codex-direct-nobin", auth: chatgptAuth(token: valid), withBinary: false)
            let p = await fast.collect(context(s, http: whamHTTP("codex/wham-usage.json", Requests())))
            t.equal(p.source, "codex-direct")
            t.equal(p.error, "", "no 'codex not found' when the service answered")
        }
    }
}
