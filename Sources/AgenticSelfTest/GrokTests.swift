import Foundation
import AgenticCore

/// Grok: unified.jsonl billing snapshot, session ledgers, Grok Bot blob cache.
/// Every fixture is synthetic; HOME is a temporary directory.
enum GrokTests {
    /// "Now" for every case: 2026-11-17T12:00:00Z.
    static let now = Date(timeIntervalSince1970: 1_794_916_800)
    static let fm = FileManager.default

    /// Every context gets this unless a test injects its own: the direct path never reaches the network.
    static let offline = HTTPClient { _, _ in throw HTTPError.transport("offline") }

    static func context(_ home: URL, environment: [String: String] = [:], grokHome: String = "",
                        botHome: String = "", now: Date = now, http: HTTPClient? = nil) -> CollectorContext {
        var env = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        env.merge(environment) { _, new in new }
        return CollectorContext(home: home, environment: env, searchPath: ["/usr/bin", "/bin"],
                                grokHome: grokHome, botHome: botHome, now: now, http: http ?? offline)
    }

    static func copy(_ fixture: String, to dest: URL) {
        try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: Fixtures.url(fixture), to: dest)
    }

    static func setMtime(_ url: URL, _ date: Date) {
        try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    static let appSupportBot = "Library/Application Support/Grok Bot/sand-client-persistence"

    /// A home with the fixture ~/.grok and the Grok Bot cache in Application Support.
    static func fullHome(_ label: String) -> URL {
        let home = Fixtures.tempHome(label)
        copy("grok/home/.grok", to: home.appendingPathComponent(".grok"))
        copy("grok/bot", to: home.appendingPathComponent(appSupportBot))
        // sess-4 has an in-period turn, but its ledger is older than the scan cutoff.
        setMtime(home.appendingPathComponent(".grok/sessions/ws-beta/sess-4/usage.json"),
                 Date(timeIntervalSince1970: 1_793_491_200)) // 2026-11-01
        return home
    }

    static func billingLine(ts: String, tier: String = "SuperGrok", used: String = "\"creditUsagePercent\":20,",
                            type: String = "BILLING_PERIOD_TYPE_WEEKLY",
                            start: String = "2026-11-16T00:00:00.000Z", end: String = "2026-11-23T00:00:00.000Z") -> String {
        "{\"ts\":\"\(ts)\",\"msg\":\"billing: fetched credits config\",\"ctx\":{\"subscriptionTier\":\"\(tier)\",\"config\":{\(used)\"currentPeriod\":{\"type\":\"\(type)\",\"start\":\"\(start)\",\"end\":\"\(end)\"}}}}"
    }

    static func writeLog(_ home: URL, _ text: String) {
        let logs = home.appendingPathComponent(".grok/logs")
        try? fm.createDirectory(at: logs, withIntermediateDirectories: true)
        try? text.write(to: logs.appendingPathComponent("unified.jsonl"), atomically: true, encoding: .utf8)
    }

    static func run(_ t: TestRun) async {
        t.suite("Grok")
        let c = GrokCollector()
        await direct(t)

        // Full fixture: latest complete snapshot wins over an older one and a torn tail line.
        do {
            let home = fullHome("grok-full")
            let p = await c.collect(context(home))
            t.equal(p.id, .grok)
            t.equal(p.available, true, "available with a snapshot")
            t.equal(p.tier, "SuperGrok", "tier")
            t.equal(p.source, "grok-log")
            t.equal(p.error, "", "no error")
            t.near(p.readAt, 1_794_907_800_000, 0.5, "readAt is the snapshot time")
            t.equal(p.limits.count, 2, "plan + bot")
            if p.limits.count == 2 {
                let w = p.limits[0]
                t.equal(w.key, "weekly")
                t.equal(w.label, "Weekly limit")
                t.equal(w.short, "wk")
                t.near(w.percent, 37.5, 0.001, "latest snapshot's percent")
                t.near(w.resetsAt, 1_795_392_000_000, 0.5, "period end")
                t.equal(w.stale, false)
                let b = p.limits[1]
                t.equal(b.key, "bot")
                t.equal(b.label, "Grok Bot weekly")
                t.equal(b.short, "bot")
                t.near(b.percent, 42, 0.001, "newest blob wins; .txt and junk ignored")
                t.near(b.resetsAt, 1_795_132_800_000, 0.5)
                t.equal(b.stale, false)
            }
            // sess-1: two turns in period (1000 + 2500); sess-2: legacy session total (3 / 4000);
            // sess-3 updated before the period; sess-4 older than the mtime cutoff.
            t.equal(p.activity.period, "week")
            t.equal(p.activity.prompts, 5, "turns this period")
            t.equal(p.activity.tokens, 7500, "tokens this period")
        }

        // Grok Bot reading past its expiry (or reset) is stale.
        do {
            let home = fullHome("grok-bot-stale")
            let later = Date(timeIntervalSince1970: 1_795_132_800 + 3600) // 2026-11-20T01:00Z
            let p = await c.collect(context(home, now: later))
            let bot = p.limits.first { $0.key == "bot" }
            t.check(bot != nil, "bot limit present")
            t.equal(bot?.stale, true, "bot stale past expiry")
            t.equal(p.limits.first?.stale, false, "plan period still current")
        }

        // Expired plan period is stale; a monthly period gets the monthly label.
        do {
            let home = Fixtures.tempHome("grok-monthly")
            writeLog(home, billingLine(ts: "2026-10-31T10:00:00Z", type: "MONTHLY",
                                       start: "2026-10-01T00:00:00Z", end: "2026-11-01T00:00:00Z") + "\n")
            let p = await c.collect(context(home))
            t.equal(p.limits.count, 1, "no bot cache → plan only")
            t.equal(p.limits.first?.label, "Monthly limit")
            t.equal(p.limits.first?.short, "mo")
            t.equal(p.limits.first?.stale, true, "period ended")
            t.equal(p.activity.period, "today", "no sessions dir → no weekly activity")
            t.equal(p.available, true)
        }

        // Daily period; missing creditUsagePercent reads as 0 (fresh period).
        do {
            let home = Fixtures.tempHome("grok-daily")
            writeLog(home, billingLine(ts: "2026-11-17T01:00:00Z", used: "", type: "DAY",
                                       start: "2026-11-17T00:00:00Z", end: "2026-11-18T00:00:00Z"))
            let p = await c.collect(context(home))
            t.equal(p.limits.first?.label, "Daily limit")
            t.equal(p.limits.first?.short, "day")
            t.near(p.limits.first?.percent ?? -1, 0, 0.001, "absent percent is 0")
        }

        // Out-of-range percent is clamped.
        do {
            let home = Fixtures.tempHome("grok-clamp")
            writeLog(home, billingLine(ts: "2026-11-17T01:00:00Z", used: "\"creditUsagePercent\":180,"))
            let p = await c.collect(context(home))
            t.near(p.limits.first?.percent ?? -1, 100, 0.001, "clamped")
        }

        // A snapshot far back in a large log with multibyte noise across chunk boundaries.
        do {
            let home = Fixtures.tempHome("grok-big")
            var log = billingLine(ts: "2026-11-17T02:00:00Z", used: "\"creditUsagePercent\":64,") + "\n"
            let noise = "{\"msg\":\"tool: output\",\"ctx\":{\"text\":\"" + String(repeating: "ü✓é", count: 97) + "\"}}\n"
            while log.utf8.count < 900 * 1024 { log += noise }
            writeLog(home, log)
            let p = await c.collect(context(home))
            t.near(p.limits.first?.percent ?? -1, 64, 0.001, "found past several chunks")
        }

        // No ~/.grok at all: not installed, nothing to say.
        do {
            let home = Fixtures.tempHome("grok-none")
            let p = await c.collect(context(home))
            t.equal(p.available, false)
            t.equal(p.error, "", "not installed is not an error")
            t.equal(p.limits.count, 0)
        }

        // ~/.grok exists but has no log yet / no snapshot yet.
        do {
            let home = Fixtures.tempHome("grok-nolog")
            try? fm.createDirectory(at: home.appendingPathComponent(".grok"), withIntermediateDirectories: true)
            let p = await c.collect(context(home))
            t.equal(p.available, false)
            t.check(p.error.contains("no Grok log"), "missing log reason: \(p.error)")
            t.check(p.hint.contains("grok"), "hint says to run grok")

            writeLog(home, "{\"msg\":\"shell: started\"}\n{\"msg\":\"billing: fetched credits config\",\"ctx\":{}}\n")
            let q = await c.collect(context(home))
            t.equal(q.available, false)
            t.check(q.error.contains("no recognizable config"), "unparseable snapshot: \(q.error)")

            writeLog(home, "{\"msg\":\"shell: started\"}\n")
            let r = await c.collect(context(home))
            t.check(r.error.contains("no billing snapshot"), "no snapshot: \(r.error)")
        }

        // grokHome override and $GROK_HOME; botHome override; ~/.config fallback.
        do {
            let home = Fixtures.tempHome("grok-overrides")
            let custom = home.appendingPathComponent("elsewhere/grok")
            copy("grok/home/.grok", to: custom)
            let bots = home.appendingPathComponent("elsewhere/bot")
            copy("grok/bot", to: bots)

            let a = await c.collect(context(home, grokHome: custom.path))
            t.equal(a.available, true, "grokHome override")
            t.equal(a.limits.count, 1, "no bot cache in the default places")

            let b = await c.collect(context(home, environment: ["GROK_HOME": custom.path]))
            t.equal(b.available, true, "$GROK_HOME")

            let d = await c.collect(context(home, grokHome: custom.path, botHome: bots.path))
            t.near(d.limits.last?.percent ?? -1, 42, 0.001, "botHome override")

            copy("grok/bot", to: home.appendingPathComponent(".config/Grok Bot/sand-client-persistence"))
            let e = await c.collect(context(home, grokHome: custom.path))
            t.equal(e.limits.last?.key, "bot", "~/.config fallback")
        }

        // The Application Support cache wins over ~/.config.
        do {
            let home = fullHome("grok-bot-order")
            let cfg = home.appendingPathComponent(".config/Grok Bot/sand-client-persistence")
            try? fm.createDirectory(at: cfg, withIntermediateDirectories: true)
            try? "{\"value\":{\"reading\":{\"readAtMs\":1794916000000,\"usage\":{\"percentUsed\":77,\"nextResetMs\":1795132800000}}}}"
                .write(to: cfg.appendingPathComponent("x.blob"), atomically: true, encoding: .utf8)
            let p = await c.collect(context(home))
            t.near(p.limits.last?.percent ?? -1, 42, 0.001, "Application Support first")
        }

        // Grok Bot only (no Grok CLI, no ~/.grok): Grok still appears with the
        // Bot meter alone (never a fake 0% placeholder for the CLI plan pool).
        do {
            let home = Fixtures.tempHome("grok-bot-only")
            copy("grok/bot", to: home.appendingPathComponent(appSupportBot))
            let p = await c.collect(context(home))
            t.equal(p.available, true, "Bot-only user is detected")
            t.equal(p.error, "", "no CLI error for a Bot-only user")
            t.equal(p.hint, "")
            t.equal(p.source, "grok-bot")
            t.equal(p.tier, "SuperGrok", "plan label from the Bot reading")
            t.equal(p.limits.map(\.key), ["bot"], "Bot meter only without a CLI reading")
            t.equal(p.limits.first?.label, "Grok Bot weekly")
            t.near(p.limits.first?.percent ?? -1, 42, 0.001, "newest Bot reading")
            t.equal(p.limits.first?.stale, false)
            t.near(p.readAt, 1_794_902_400_000, 1, "readAt from the Bot reading")
            t.equal(p.activity, Activity.empty, "no CLI ledgers, no activity")
        }

        // Grok Bot only, reading expired: still shown, marked stale.
        do {
            let home = Fixtures.tempHome("grok-bot-only-stale")
            copy("grok/bot", to: home.appendingPathComponent(appSupportBot))
            let later = Date(timeIntervalSince1970: 1_795_132_800 + 3600)
            let p = await c.collect(context(home, now: later))
            t.equal(p.available, true)
            t.equal(p.limits.last?.stale, true, "expired Bot-only reading is stale")
        }

        // ~/.grok exists without a snapshot, but Grok Bot has a reading: the Bot meter wins, no error.
        do {
            let home = Fixtures.tempHome("grok-cli-empty-bot")
            try? fm.createDirectory(at: home.appendingPathComponent(".grok"), withIntermediateDirectories: true)
            copy("grok/bot", to: home.appendingPathComponent(appSupportBot))
            let p = await c.collect(context(home))
            t.equal(p.available, true)
            t.equal(p.error, "")
            t.equal(p.limits.map(\.key), ["bot"])
        }

        // Neither the CLI nor Grok Bot: unavailable, silent.
        do {
            let home = Fixtures.tempHome("grok-nothing")
            let p = await c.collect(context(home))
            t.equal(p.available, false)
            t.equal(p.error, "")
            t.equal(p.limits.count, 0)
        }
    }
}

// MARK: - Direct billing call (GrokDirect.swift)

extension GrokTests {
    final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [(String, [String: String])] = []
        func add(_ url: String, _ headers: [String: String]) { lock.withLock { items.append((url, headers)) } }
        var all: [(String, [String: String])] { lock.withLock { items } }
    }

    static func writeAuth(_ home: URL, expires: String, issuer: String = "https://auth.x.ai::client-demo") {
        let dir = home.appendingPathComponent(".grok")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = #"{"\#(issuer)":{"key":"synthetic-key","auth_mode":"oidc","user_id":"user-demo","email":"someone@example.com","refresh_token":"synthetic-refresh","expires_at":"\#(expires)"}}"#
        try? json.write(to: dir.appendingPathComponent("auth.json"), atomically: true, encoding: .utf8)
    }

    static func billingHTTP(_ requests: Requests, status: Int = 200, body: String = "grok/billing.json") -> HTTPClient {
        HTTPClient { url, headers in
            requests.add(url, headers)
            return HTTPResponse(status: status, body: Fixtures.data(body))
        }
    }

    static func direct(_ t: TestRun) async {
        let c = GrokCollector()
        let valid = "2026-11-17T18:00:00.000000Z"
        // A log whose newest billing line carries the CLI version (and the same numbers as billing.json).
        let line = billingLine(ts: "2026-11-17T09:00:00Z", used: "\"creditUsagePercent\":37.5,")
            .replacingOccurrences(of: "{\"ts\"", with: "{\"ver\":\"1.0.97\",\"ts\"")

        // Direct answer: same row as the log path, version header from the log, Bot still added.
        do {
            let home = fullHome("grok-direct")
            writeLog(home, line + "\n")
            writeAuth(home, expires: valid)
            let requests = Requests()
            let p = await c.collect(context(home, http: billingHTTP(requests)))
            t.equal(p.source, "grok-direct")
            t.equal(p.error, "")
            t.equal(p.tier, "SuperGrok")
            t.near(p.readAt, now.timeIntervalSince1970 * 1000, 1, "readAt = now for a live answer")
            t.equal(p.limits.map(\.key), ["weekly", "bot"], "plan + bot; the monthly answer has no quota")
            t.equal(requests.all.map(\.0), [GrokCollector.billingEndpoint, GrokCollector.monthlyEndpoint],
                    "a unified account's weekly window: the monthly quota is asked too")
            if let (url, headers) = requests.all.first {
                t.equal(url, GrokCollector.billingEndpoint)
                t.equal(headers["Authorization"], "Bearer synthetic-key")
                t.equal(headers["X-XAI-Token-Auth"], "xai-grok-cli")
                t.equal(headers["x-userid"], "user-demo")
                t.equal(headers["x-grok-client-version"], "1.0.97", "version from the log's ver")
            }

            let logHome = fullHome("grok-direct-parity")
            writeLog(logHome, line + "\n")
            let viaLog = await c.collect(context(logHome))
            t.equal(viaLog.source, "grok-log")
            t.equal(p.limits.map(\.key), viaLog.limits.map(\.key), "parity: keys")
            t.equal(p.limits.map(\.label), viaLog.limits.map(\.label), "parity: labels")
            t.equal(p.limits.map(\.short), viaLog.limits.map(\.short), "parity: shorts")
            t.equal(p.limits.map(\.percent), viaLog.limits.map(\.percent), "parity: percents")
            t.equal(p.limits.map(\.resetsAt), viaLog.limits.map(\.resetsAt), "parity: resets")
            t.equal(p.limits.map(\.windowMs), viaLog.limits.map(\.windowMs), "parity: window lengths")
            t.check(p.limits.allSatisfy { ($0.windowMs ?? 0) > 0 }, "plan pool and Bot both have a length")
            t.equal(p.limits.last?.windowMs, PaceMath.weekMs, "Grok Bot is weekly")
            t.equal(p.tier, viaLog.tier, "parity: tier")
            t.equal(p.activity, viaLog.activity, "activity stays local on both paths")
        }

        // No log at all: the direct answer alone is enough (no version header).
        do {
            let home = Fixtures.tempHome("grok-direct-nolog")
            writeAuth(home, expires: valid)
            let requests = Requests()
            let p = await c.collect(context(home, http: billingHTTP(requests)))
            t.equal(p.source, "grok-direct")
            t.equal(p.limits.map(\.key), ["weekly"])
            t.check(requests.all.allSatisfy { $0.1["x-grok-client-version"] == nil }, "neither call has a version")
            t.equal(p.tier, "", "the billing answer names no plan; without a log there is none")
            t.equal(requests.all.first?.1["x-grok-client-version"], nil, "no version header without a log")
        }

        // Expired sign-in: no request, the log line is used.
        do {
            let home = fullHome("grok-direct-expired")
            writeAuth(home, expires: "2026-11-17T11:59:30.000000Z")
            let requests = Requests()
            let p = await c.collect(context(home, http: billingHTTP(requests)))
            t.check(requests.all.isEmpty, "expiring within a minute → no request")
            t.equal(p.source, "grok-log")
        }

        // Refused, outdated, rate limited or an unknown shape → the log line.
        for (label, status, body) in [("401", 401, "grok/billing.json"), ("426", 426, "grok/billing.json"),
                                      ("429", 429, "grok/billing.json"), ("shape", 200, "codex/wham-usage.json")] {
            let home = fullHome("grok-direct-\(label)")
            writeAuth(home, expires: valid)
            let requests = Requests()
            let p = await c.collect(context(home, http: billingHTTP(requests, status: status, body: body)))
            t.equal(requests.all.count, 1, "\(label): tried once, no monthly call")
            t.equal(p.source, "grok-log", "\(label): log line used")
            t.near(p.limits.first?.percent ?? -1, 37.5, 0.001, "\(label): log numbers")
        }

        // Only the auth.x.ai issuer's key is used.
        do {
            let home = fullHome("grok-direct-issuer")
            writeAuth(home, expires: valid, issuer: "https://other.example.invalid::client")
            let requests = Requests()
            let p = await c.collect(context(home, http: billingHTTP(requests)))
            t.check(requests.all.isEmpty, "foreign issuer → no request")
            t.equal(p.source, "grok-log")
        }

        await unified(t)
    }
}

// MARK: - Unified billing (credits window + monthly quota)

extension GrokTests {
    /// Answers by URL; anything else is a 404.
    static func routedHTTP(_ requests: Requests, _ routes: [String: (Int, String)]) -> HTTPClient {
        HTTPClient { url, headers in
            requests.add(url, headers)
            guard let (status, body) = routes[url] else { return HTTPResponse(status: 404, body: Data()) }
            return HTTPResponse(status: status, body: Data(body.utf8))
        }
    }

    static func credits(_ extra: String = "", unified: Bool = true) -> String {
        #"{"config":{\#(extra)"isUnifiedBillingUser":\#(unified),"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-11-15T12:00:00Z","end":"2026-11-27T12:00:00Z"}}}"#
    }

    static func monthlyDoc(quota: Double, used: Double) -> String {
        #"{"config":{"monthlyLimit":{"val":\#(quota)},"used":{"val":\#(used)},"billingPeriodStart":"2026-11-07T12:00:00Z","billingPeriodEnd":"2026-12-05T12:00:00Z"}}"#
    }

    static func unified(_ t: TestRun) async {
        let c = GrokCollector()
        let valid = "2026-11-17T18:00:00.000000Z"
        let creditsURL = GrokCollector.billingEndpoint
        let monthlyURL = GrokCollector.monthlyEndpoint
        let monthEnd = 1_796_472_000_000.0 // 2026-12-05T12:00:00Z

        func home(_ label: String, log: String = #"{"ver":"1.0.116","ts":"2026-11-17T11:59:00Z","msg":"billing: fetched credits config","ctx":{"subscriptionTier":"SuperGrok"}}"#) -> URL {
            let h = Fixtures.tempHome(label)
            writeAuth(h, expires: valid)
            writeLog(h, log + "\n")
            return h
        }

        // A new unified-billing account: no credits window, only the monthly quota. One bar.
        do {
            let requests = Requests()
            let p = await c.collect(context(home("grok-unified-monthly"), http: routedHTTP(requests, [
                creditsURL: (200, credits()), monthlyURL: (200, monthlyDoc(quota: 1000, used: 250))])))
            t.equal(p.source, "grok-direct")
            t.equal(p.tier, "SuperGrok", "tier from the log line")
            t.equal(requests.all.map(\.0), [creditsURL, monthlyURL], "credits, then the monthly quota")
            t.equal(p.limits.map(\.key), ["monthly"], "only the monthly bar")
            t.equal(p.limits.first?.label, "Monthly limit")
            t.equal(p.limits.first?.short, "mo")
            t.near(p.limits.first?.percent ?? -1, 25, 1e-9)
            t.near(p.limits.first?.resetsAt ?? 0, monthEnd, 0.5)
            t.near(p.limits.first?.windowMs ?? 0, 28 * 86_400_000, 0.5, "the billing period's own length")
            t.equal(p.limits.first?.stale, false)
            t.equal(p.available, true)
        }

        // A unified account that still has weekly credits shows both.
        do {
            let requests = Requests()
            let p = await c.collect(context(home("grok-unified-both"), http: routedHTTP(requests, [
                creditsURL: (200, credits(#""creditUsagePercent":10,"#)), monthlyURL: (200, monthlyDoc(quota: 1000, used: 500))])))
            t.equal(p.limits.map(\.key), ["weekly", "monthly"])
            t.equal(p.limits.map(\.label), ["Weekly limit", "Monthly limit"])
            t.equal(p.limits.map(\.percent), [10, 50])
        }

        // A unified account with weekly credits whose monthly call fails keeps the weekly window.
        do {
            let p = await c.collect(context(home("grok-unified-monthly-down"), http: routedHTTP(Requests(), [
                creditsURL: (200, credits(#""creditUsagePercent":10,"#)), monthlyURL: (500, "{}")])))
            t.equal(p.source, "grok-direct")
            t.equal(p.limits.map(\.key), ["weekly"], "the weekly window stands alone")
        }

        // A unified account with no monthly quota yet keeps its credits period at 0%.
        do {
            let p = await c.collect(context(home("grok-unified-zero"), http: routedHTTP(Requests(), [
                creditsURL: (200, credits()), monthlyURL: (200, monthlyDoc(quota: 0, used: 0))])))
            t.equal(p.limits.map(\.key), ["weekly"])
            t.near(p.limits.first?.percent ?? -1, 0, 1e-9)
            t.equal(p.source, "grok-direct")
        }

        // An older, non-unified plan: weekly only, no monthly call.
        do {
            let requests = Requests()
            let p = await c.collect(context(home("grok-unified-old"), http: routedHTTP(requests, [
                creditsURL: (200, credits(#""creditUsagePercent":12,"#, unified: false))])))
            t.equal(requests.all.map(\.0), [creditsURL], "no monthly call for an old plan")
            t.equal(p.limits.map(\.key), ["weekly"])
            t.near(p.limits.first?.percent ?? -1, 12, 1e-9)
        }

        // The monthly quota cannot be read and the log has no window: say why, no fake bar.
        do {
            let log = #"{"ts":"2026-11-17T11:00:00Z","msg":"billing: fetched credits config","ctx":{"subscriptionTier":"SuperGrok","config":{"isUnifiedBillingUser":true,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-11-27T12:00:00Z"}}}}"#
            let requests = Requests()
            let p = await c.collect(context(home("grok-unified-down", log: log), http: routedHTTP(requests, [
                creditsURL: (200, credits()), monthlyURL: (503, "{}")])))
            t.equal(requests.all.count, 2)
            t.equal(p.available, false, "no window to show")
            t.equal(p.limits.count, 0)
            t.check(p.error.contains("monthly quota"), "says the quota is live only: \(p.error)")
        }

        // A fresh Grok Bot reading drops an expired CLI window from an older entitlement.
        do {
            let h = Fixtures.tempHome("grok-stale-cli-fresh-bot")
            copy("grok/bot", to: h.appendingPathComponent(appSupportBot))
            writeLog(h, billingLine(ts: "2026-10-18T10:00:00Z", used: #""creditUsagePercent":2,"#,
                                    start: "2026-11-05T00:00:00Z", end: "2026-11-12T00:00:00Z") + "\n")
            let p = await c.collect(context(h))
            t.equal(p.source, "grok-bot")
            t.equal(p.limits.map(\.key), ["bot"], "only the current Grok Bot bar")
            t.equal(p.error, "")

            // Past the Bot's own reset, its reading is still newer than the dead CLI window.
            let later = Date(timeIntervalSince1970: 1_795_132_800 + 3600)
            let q = await c.collect(context(h, now: later))
            t.equal(q.limits.map(\.key), ["bot"], "a newer elapsed Bot reading still supersedes")
            t.equal(q.limits.first?.stale, true)
        }

        // Grok Bot's cache TTL has lapsed but its week is still running.
        do {
            func ttlBot(_ h: URL) {
                let dir = h.appendingPathComponent(appSupportBot)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                // Expired 4 h ago, read 28 h ago, resets 2026-11-20.
                try? #"{"value":{"expiresAtMs":1794902400000,"reading":{"readAtMs":1794816000000,"usage":{"percentUsed":84,"nextResetMs":1795132800000,"grokPlanLabel":"Grok Bot Plan"}}}}"#
                    .write(to: dir.appendingPathComponent("u.blob"), atomically: true, encoding: .utf8)
            }
            // An expired CLI window still gives way: one Bot bar, marked stale.
            let a = Fixtures.tempHome("grok-ttl-bot-expired-cli")
            ttlBot(a)
            writeLog(a, billingLine(ts: "2026-10-18T10:00:00Z", start: "2026-11-05T00:00:00Z", end: "2026-11-12T00:00:00Z") + "\n")
            let pa = await c.collect(context(a))
            t.equal(pa.source, "grok-bot")
            t.equal(pa.tier, "Grok Bot Plan")
            t.equal(pa.limits.map(\.key), ["bot"], "TTL-expired Bot still supersedes an expired CLI window")
            t.equal(pa.limits.first?.stale, true, "the Bot reading itself stays stale")

            // An active CLI window stands beside it.
            let b = Fixtures.tempHome("grok-ttl-bot-active-cli")
            ttlBot(b)
            writeLog(b, billingLine(ts: "2026-11-17T11:00:00Z") + "\n")
            let pb = await c.collect(context(b))
            t.equal(pb.source, "grok-log")
            t.equal(pb.limits.map(\.key), ["weekly", "bot"], "an active CLI window stays beside the Bot bar")
        }

        // Unified billing: a Bot reading past its cache TTL, week still running, is still the same allowance.
        do {
            let h = Fixtures.tempHome("grok-unified-ttl-bot")
            let dir = h.appendingPathComponent(appSupportBot)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? #"{"value":{"expiresAtMs":1794902400000,"reading":{"readAtMs":1794816000000,"usage":{"percentUsed":50,"nextResetMs":1795132800000,"unifiedPlanName":"SuperGrok"}}}}"#
                .write(to: dir.appendingPathComponent("u.blob"), atomically: true, encoding: .utf8)
            writeLog(h, billingLine(ts: "2026-11-17T07:00:00Z", used: #""creditUsagePercent":20,"isUnifiedBillingUser":true,"#,
                                    start: "2026-11-13T00:00:00.000Z", end: "2026-11-20T00:00:00.000Z") + "\n")
            let p = await c.collect(context(h))
            t.equal(p.limits.map(\.key), ["weekly"], "TTL-lapsed Bot on unified billing: still one bar")
            t.near(p.limits.first?.percent ?? -1, 20, 1e-9, "the newer CLI reading's figure")
        }

        // An elapsed Bot reading older than the expired CLI window does not supersede it.
        do {
            let h = Fixtures.tempHome("grok-old-bot-newer-cli")
            let dir = h.appendingPathComponent(appSupportBot)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // Read 2026-11-01, reset 2026-11-08; the CLI window ended 2026-11-12.
            try? #"{"value":{"expiresAtMs":1794614400000,"reading":{"readAtMs":1793577600000,"usage":{"percentUsed":30,"nextResetMs":1794096000000}}}}"#
                .write(to: dir.appendingPathComponent("u.blob"), atomically: true, encoding: .utf8)
            writeLog(h, billingLine(ts: "2026-11-11T10:00:00Z", start: "2026-11-05T00:00:00Z", end: "2026-11-12T00:00:00Z") + "\n")
            let p = await c.collect(context(h))
            t.equal(p.limits.map(\.key), ["weekly", "bot"], "neither is current and the CLI is newer: both kept")
        }

        // Grok Bot 1.15+: digest-framed .kblob files, only the weekly-usage cache key counts.
        do {
            let h = Fixtures.tempHome("grok-bot-kblob")
            let dir = h.appendingPathComponent(appSupportBot)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            func kblob(_ name: String, key: String, _ value: String) {
                try? ("\"\(key)\"\n" + value).write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            kblob("weekly.kblob", key: "sand.client.slice.account.demo%7Cuser_1.weekly-usage.cache",
                  #"{"schemaVersion":3,"value":{"kind":"present","expiresAtMs":1795132800000,"reading":{"readAtMs":1794916795000,"usage":{"percentUsed":7,"nextResetMs":1795132800000,"grokPlanLabel":"Grok Bot Plan"}}}}"#)
            // Usage-shaped, newer, but another slice: ignored.
            kblob("other.kblob", key: "sand.client.slice.account.demo%7Cuser_1.transcript.replicas.abc",
                  #"{"schemaVersion":3,"value":{"reading":{"readAtMs":1794916800000,"usage":{"percentUsed":99,"nextResetMs":1795132800000,"grokPlanLabel":"Wrong"}}}}"#)
            // A key line that is not JSON: ignored.
            try? "not json\n{\"value\":{}}".write(to: dir.appendingPathComponent("broken.kblob"), atomically: true, encoding: .utf8)
            let p = await c.collect(context(h))
            t.equal(p.source, "grok-bot")
            t.equal(p.tier, "Grok Bot Plan")
            t.equal(p.limits.map(\.key), ["bot"])
            t.near(p.limits.first?.percent ?? -1, 7, 1e-9, "the weekly-usage cache value")
            t.equal(p.limits.first?.stale, false)
            t.equal(p.limits.first?.readAt, 1_794_916_795_000)

            // It supersedes an expired CLI window like a .blob reading.
            writeLog(h, billingLine(ts: "2026-10-18T10:00:00Z", start: "2026-11-05T00:00:00Z", end: "2026-11-12T00:00:00Z") + "\n")
            let q = await c.collect(context(h))
            t.equal(q.limits.map(\.key), ["bot"], "a .kblob reading also supersedes the expired CLI window")
        }

        // Unified billing: the CLI window and Grok Bot share one allowance → one bar.
        do {
            func bot(_ h: URL, percent: Double = 42, unifiedPlan: String = "") {
                let dir = h.appendingPathComponent(appSupportBot)
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let name = unifiedPlan.isEmpty ? "" : #","unifiedPlanName":"\#(unifiedPlan)""#
                try? #"{"value":{"expiresAtMs":1795132800000,"reading":{"readAtMs":1794902400000,"usage":{"percentUsed":\#(percent),"nextResetMs":1795132800000,"grokPlanLabel":"SuperGrok","hasNonZeroIncludedLimit":true\#(name)}}}}"#
                    .write(to: dir.appendingPathComponent("u.blob"), atomically: true, encoding: .utf8)
            }
            // Same reset as the Bot reading (2026-11-20T00:00Z).
            func line(ts: String, unified: Bool) -> String {
                billingLine(ts: ts, used: #""creditUsagePercent":20,"isUnifiedBillingUser":\#(unified),"#,
                            start: "2026-11-13T00:00:00.000Z", end: "2026-11-20T00:00:00.000Z")
            }

            // The Bot reading (08:00) is newer than the log line (07:00): its figure.
            let a = Fixtures.tempHome("grok-unified-one-bot-newer")
            bot(a); writeLog(a, line(ts: "2026-11-17T07:00:00Z", unified: true) + "\n")
            let pa = await c.collect(context(a))
            t.equal(pa.limits.map(\.key), ["weekly"], "one bar for one allowance")
            t.equal(pa.limits.first?.label, "Weekly limit")
            t.near(pa.limits.first?.percent ?? -1, 42, 1e-9, "the newer Bot figure")
            t.near(pa.limits.first?.readAt ?? 0, 1_794_902_400_000, 0.5, "read at the Bot's time")

            // The log line (10:00) is newer: its figure.
            let b = Fixtures.tempHome("grok-unified-one-log-newer")
            bot(b); writeLog(b, line(ts: "2026-11-17T10:00:00Z", unified: true) + "\n")
            let pb = await c.collect(context(b))
            t.equal(pb.limits.map(\.key), ["weekly"])
            t.near(pb.limits.first?.percent ?? -1, 20, 1e-9, "the newer log figure")

            // A live answer always wins.
            let d = home("grok-unified-one-direct")
            bot(d)
            let live = #"{"config":{"creditUsagePercent":93,"isUnifiedBillingUser":true,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-11-13T00:00:00Z","end":"2026-11-20T00:00:00Z"}}}"#
            let pd = await c.collect(context(d, http: routedHTTP(Requests(), [
                creditsURL: (200, live), monthlyURL: (200, monthlyDoc(quota: 0, used: 0))])))
            t.equal(pd.source, "grok-direct")
            t.equal(pd.limits.map(\.key), ["weekly"], "live: one bar")
            t.near(pd.limits.first?.percent ?? -1, 93, 1e-9, "the live figure")

            // Not unified (a separate Bot allowance): both bars, even with the same reset.
            let e = Fixtures.tempHome("grok-separate-same-reset")
            bot(e); writeLog(e, line(ts: "2026-11-17T07:00:00Z", unified: false) + "\n")
            let pe = await c.collect(context(e))
            t.equal(pe.limits.map(\.key), ["weekly", "bot"], "separate allowances stay separate")

            // The Bot reading itself says unified: one bar.
            let f = Fixtures.tempHome("grok-unified-from-bot")
            bot(f, unifiedPlan: "SuperGrok"); writeLog(f, line(ts: "2026-11-17T07:00:00Z", unified: false) + "\n")
            let pf = await c.collect(context(f))
            t.equal(pf.limits.map(\.key), ["weekly"], "the Bot's unifiedPlanName is enough")

            // Unified, but resets that differ (the fixture: Nov 20 vs Nov 23): two windows.
            let g = fullHome("grok-unified-different-reset")
            let pg = await c.collect(context(g))
            t.equal(pg.limits.map(\.key), ["weekly", "bot"], "different resets are different allowances")
        }

        // A Bot reading without an included allowance is not a meter.
        do {
            let h = Fixtures.tempHome("grok-bot-no-included")
            let dir = h.appendingPathComponent(appSupportBot)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? #"{"value":{"expiresAtMs":1795132800000,"reading":{"readAtMs":1794902400000,"usage":{"percentUsed":0,"nextResetMs":1795132800000,"grokPlanLabel":"Free","hasNonZeroIncludedLimit":false}}}}"#
                .write(to: dir.appendingPathComponent("a.blob"), atomically: true, encoding: .utf8)
            let alone = await c.collect(context(h))
            t.equal(alone.available, false, "no CLI, no included Bot allowance: nothing to show")
            t.equal(alone.limits.count, 0)

            writeLog(h, billingLine(ts: "2026-11-17T10:00:00Z") + "\n")
            let withCLI = await c.collect(context(h))
            t.equal(withCLI.limits.map(\.key), ["weekly"], "the plan window only")
        }
    }
}
