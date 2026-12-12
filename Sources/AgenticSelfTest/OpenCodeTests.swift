import Foundation
import AgenticCore

enum OpenCodeTests {
    /// A fixed "now" so "today" is deterministic.
    static let now = Date(timeIntervalSince1970: 1_794_931_200)  // 2026-11-17 mid-day UTC

    /// Every context gets this unless a test injects its own: the direct path never reaches the network.
    static let offline = HTTPClient { _, _ in throw HTTPError.transport("offline") }

    static func context(home: URL, opencode: String = "", env: [String: String] = [:],
                        searchPath: [String] = ["/usr/bin", "/bin"], http: HTTPClient? = nil) -> CollectorContext {
        CollectorContext(home: home, environment: env, searchPath: searchPath,
                         opencodeCommand: opencode, now: now, http: http ?? offline)
    }

    /// A fake `opencode` that prints a fixture for `api …` and logs its argv.
    /// `standaloneFails`: `api --standalone` prints nothing usable (only the
    /// shared service answers). `serviceRunning`: what `service status` reports.
    static func fake(_ home: URL, fixture: String, standaloneFails: Bool = false,
                     serviceRunning: Bool = true) -> (bin: String, log: URL) {
        let log = home.appendingPathComponent("args.log")
        let file = Fixtures.url("opencode/" + fixture).path
        let gate = standaloneFails ? #"[ "$2" = "--standalone" ] && { echo 'no private server'; exit 1; }"# : ":"
        let status = serviceRunning ? "echo http://127.0.0.1:49999; exit 0" : "echo 'Not running'; exit 1"
        let bin = Fixtures.fakeBinary(in: home, name: "opencode", script: """
            echo "$@" >> '\(log.path)'
            echo "HOME=$HOME" >> '\(log.path)'
            if [ "$1" = "service" ] && [ "$2" = "status" ]; then
              \(status)
            fi
            if [ "$1" = "api" ]; then
              \(gate)
              cat '\(file)'
              exit 0
            fi
            exit 1
            """)
        return (bin, log)
    }

    static func calls(_ log: URL) -> [String] {
        ((try? String(contentsOf: log, encoding: .utf8)) ?? "")
            .split(separator: "\n").map(String.init).filter { !$0.hasPrefix("HOME=") }
    }

    /// Build a synthetic SQLite store from a .sql fixture, anchored at local midnight of `now`.
    static func makeDB(_ dir: URL, fixture: String) -> Bool {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let midnight = Int64(Calendar.current.startOfDay(for: now).timeIntervalSince1970 * 1000)
        let sql = String(decoding: Fixtures.data("opencode/" + fixture), as: UTF8.self)
            .replacingOccurrences(of: "TODAY_MS", with: String(midnight))
        let db = dir.appendingPathComponent("opencode.db")
        let r = Shell.run("/usr/bin/sqlite3", [db.path], input: Data(sql.utf8), timeout: 10)
        return r.ok
    }

    static func run(_ t: TestRun) async {
        t.suite("OpenCode")
        let c = OpenCodeCollector()
        await direct(t)

        // Full Go answer (the reference test-collect.js case, extended).
        do {
            let home = Fixtures.tempHome("oc-full")
            let (bin, log) = fake(home, fixture: "limits.json")
            let p = await c.collect(context(home: home, opencode: bin))
            t.equal(p.id, .opencode)
            t.equal(p.available, true)
            t.equal(p.error, "")
            t.equal(p.source, "opencode-api")
            t.equal(p.status, "Go")
            t.equal(p.tier, "demo \u{2039}team\u{203A}", "workspace name, sanitized")
            t.check(p.readAt > 0, "readAt set")
            t.equal(p.limits.count, 3)
            t.equal(p.limits.map(\.key), ["session", "weekly", "monthly"])
            t.equal(p.limits.map(\.label), ["5-hour session", "Weekly (7-day)", "Monthly"])
            t.equal(p.limits.map(\.short), ["5h", "7d", "1m"])
            t.equal(p.limits.map(\.percent), [10, 20, 100], "clamped to 100")
            t.equal(p.limits.map(\.limited), [false, false, true])
            t.equal(p.limits.first?.resetsAt, 1_794_960_000_000, "epoch ms kept")
            t.equal(p.budgets.count, 1, "zero-limit budgets dropped")
            t.equal(p.budgets.first?.label, "console")
            t.equal(p.budgets.first?.percent, 25)
            t.equal(p.budgets.first?.spend, 2.5)
            t.equal(p.budgets.first?.limit, 10)
            let args = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            t.equal(calls(log), ["api --standalone GET /api/experimental/usage/limits"],
                    "a private server only: never touches (or starts) the background service")
            t.check(args.contains("HOME=\(home.path)"), "child HOME is context.home")
        }

        // Standalone fails, background service already up: fall back to it
        // (found on the search PATH).
        do {
            let home = Fixtures.tempHome("oc-service")
            let (bin, log) = fake(home, fixture: "limits.json", standaloneFails: true)
            let dir = (bin as NSString).deletingLastPathComponent
            let p = await c.collect(context(home: home, searchPath: [dir, "/usr/bin", "/bin"]))
            t.equal(p.available, true, "running service answers")
            t.equal(p.limits.count, 3)
            t.equal(calls(log), ["api --standalone GET /api/experimental/usage/limits",
                                 "service status",
                                 "api GET /api/experimental/usage/limits"])
        }

        // Standalone fails, service not running: never start it.
        do {
            let home = Fixtures.tempHome("oc-noservice")
            let (bin, log) = fake(home, fixture: "limits.json", standaloneFails: true, serviceRunning: false)
            let p = await c.collect(context(home: home, opencode: bin))
            t.equal(p.available, false)
            t.equal(p.error, "opencode did not answer")
            t.equal(calls(log), ["api --standalone GET /api/experimental/usage/limits", "service status"],
                    "plain `api` (which would auto-start the service) is never run")
        }

        // Signed out: data null.
        do {
            let home = Fixtures.tempHome("oc-signedout")
            let p = await c.collect(context(home: home, opencode: fake(home, fixture: "signed-out.json").bin))
            t.equal(p.available, false)
            t.equal(p.status, "Not signed in")
            t.equal(p.error, "")
            t.equal(p.limits.count, 0)
        }

        // Signed in, no Go plan.
        do {
            let home = Fixtures.tempHome("oc-nogo")
            let p = await c.collect(context(home: home, opencode: fake(home, fixture: "limits-nogo.json").bin))
            t.equal(p.available, false)
            t.equal(p.status, "No Go plan")
            t.equal(p.limits.count, 0)
        }

        // An unwrapped answer (no `data` key) is used as the data itself; seconds → ms.
        do {
            let home = Fixtures.tempHome("oc-bare")
            let p = await c.collect(context(home: home, opencode: fake(home, fixture: "bare.json").bin))
            t.equal(p.available, true)
            t.equal(p.limits.count, 1, "only windows that report a percent")
            t.equal(p.limits.first?.percent, 42)
            t.equal(p.limits.first?.resetsAt, 1_794_960_000_000)
            t.equal(p.tier, "demo")
        }

        // Failures.
        do {
            let home = Fixtures.tempHome("oc-fail")
            let dead = Fixtures.fakeBinary(in: home, name: "opencode", script: "exit 2")
            let p = await c.collect(context(home: home, opencode: dead))
            t.equal(p.available, false)
            t.equal(p.error, "opencode did not answer")

            let home2 = Fixtures.tempHome("oc-weird")
            let weird = Fixtures.fakeBinary(in: home2, name: "opencode", script: #"echo '{"data":"nope"}'"#)
            let p2 = await c.collect(context(home: home2, opencode: weird))
            t.equal(p2.error, "opencode returned no usage data")

            let home3 = Fixtures.tempHome("oc-missing")
            let p3 = await c.collect(context(home: home3, searchPath: [home3.path]))
            t.equal(p3.available, false)
            t.equal(p3.error, "opencode not found")
        }

        // Today's activity from a synthetic OpenCode 2 store (session_message).
        do {
            let home = Fixtures.tempHome("oc-act2")
            let built = makeDB(home.appendingPathComponent(".local/share/opencode"), fixture: "activity-v2.sql")
            t.check(built, "built synthetic v2 store")
            let p = await c.collect(context(home: home, opencode: fake(home, fixture: "limits.json").bin))
            t.equal(p.activity.period, "today")
            t.equal(p.activity.prompts, 2, "user rows today only")
            t.equal(p.activity.tokens, 403, "input+output+reasoning+cache, today only")
        }

        // OpenCode 1 store (message.data.role) under XDG_DATA_HOME; activity survives an API failure.
        do {
            let home = Fixtures.tempHome("oc-act1")
            let xdg = home.appendingPathComponent("xdg")
            t.check(makeDB(xdg.appendingPathComponent("opencode"), fixture: "activity-v1.sql"), "built synthetic v1 store")
            let dead = Fixtures.fakeBinary(in: home, name: "opencode", script: "exit 1")
            let p = await c.collect(context(home: home, opencode: dead, env: ["XDG_DATA_HOME": xdg.path]))
            t.equal(p.error, "opencode did not answer")
            t.equal(p.activity.prompts, 1)
            t.equal(p.activity.tokens, 35)
        }

        // No store, or an unrelated database: empty activity, no error.
        do {
            let home = Fixtures.tempHome("oc-noact")
            let dir = home.appendingPathComponent(".local/share/opencode")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = Shell.run("/usr/bin/sqlite3", [dir.appendingPathComponent("opencode.db").path, "create table other(x);"])
            let p = await c.collect(context(home: home, opencode: fake(home, fixture: "limits.json").bin))
            t.equal(p.activity, Activity.empty)
            t.equal(p.error, "")
        }
    }
}

// MARK: - Direct upstream calls (OpenCodeDirect.swift)

extension OpenCodeTests {
    final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [(String, [String: String])] = []
        func add(_ url: String, _ headers: [String: String]) { lock.withLock { items.append((url, headers)) } }
        var all: [(String, [String: String])] { lock.withLock { items } }
    }

    /// An OpenCode 2 store with one active `opencode` credential row (synthetic values).
    static func credentialDB(_ home: URL, expires: Double, server: String = "https://opencode.ai/console",
                             integration: String = "opencode", orgID: String = "org_demo") {
        let dir = home.appendingPathComponent(".local/share/opencode")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let value = #"{"type":"oauth","methodID":"device","refresh":"synthetic-refresh","access":"synthetic-access","expires":\#(Int64(expires)),"metadata":{"server":"\#(server)","accountID":"acc_demo","email":"someone@example.com","orgID":"\#(orgID)","orgName":"demo <team>"}}"#
        let sql = """
            CREATE TABLE credential (id text PRIMARY KEY, integration_id text NOT NULL, label text, value text NOT NULL, connector_id text, method_id text, active integer, time_created integer, time_updated integer);
            INSERT INTO credential VALUES ('c0','openrouter','OpenRouter','{"type":"key","key":"synthetic-or"}',NULL,NULL,NULL,0,0);
            INSERT INTO credential VALUES ('c1','\(integration)','OpenCode','\(value)',NULL,NULL,1,0,0);
            """
        _ = Shell.run("/usr/bin/sqlite3", [dir.appendingPathComponent("opencode.db").path], input: Data(sql.utf8), timeout: 10)
    }

    static func upstream(_ requests: Requests, usage: String = "opencode/go-usage.json", usageStatus: Int = 200,
                         budgetsStatus: Int = 200) -> HTTPClient {
        HTTPClient { url, headers in
            requests.add(url, headers)
            if url == OpenCodeCollector.goUsageEndpoint {
                return HTTPResponse(status: usageStatus, body: Fixtures.data(usage))
            }
            if url.hasSuffix("/api/policies/current-budgets") {
                return HTTPResponse(status: budgetsStatus, body: Fixtures.data("opencode/budgets.json"))
            }
            return HTTPResponse(status: 404, body: Data())
        }
    }

    static func direct(_ t: TestRun) async {
        let c = OpenCodeCollector()
        let validUntil = now.timeIntervalSince1970 * 1000 + 3_600_000

        // Direct answer: no opencode process, same rows as `opencode api` for the same numbers.
        do {
            let home = Fixtures.tempHome("oc-direct")
            credentialDB(home, expires: validUntil)
            let (bin, log) = fake(home, fixture: "limits.json")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(requests)))
            t.check(calls(log).isEmpty, "direct answer → opencode never runs")
            t.equal(p.source, "opencode-direct")
            t.equal(p.error, "")
            t.equal(p.status, "Go")
            t.equal(p.tier, "demo \u{2039}team\u{203A}", "workspace from the credential's orgName, sanitized")
            t.equal(requests.all.map(\.0), [OpenCodeCollector.goUsageEndpoint, "https://opencode.ai/console/api/policies/current-budgets"])
            if requests.all.count == 2 {
                t.equal(requests.all[0].1["Authorization"], "Bearer synthetic-access")
                t.equal(requests.all[0].1["x-opencode-org-id"], "org_demo")
                t.equal(requests.all[1].1["x-org-id"], "org_demo")
            }

            let cliHome = Fixtures.tempHome("oc-direct-parity")
            let (cliBin, _) = fake(cliHome, fixture: "limits.json")
            let viaCLI = await c.collect(context(home: cliHome, opencode: cliBin))
            t.equal(viaCLI.source, "opencode-api")
            t.equal(p.limits.map(\.key), viaCLI.limits.map(\.key), "parity: keys")
            t.equal(p.limits.map(\.label), viaCLI.limits.map(\.label), "parity: labels")
            t.equal(p.limits.map(\.short), viaCLI.limits.map(\.short), "parity: shorts")
            t.equal(p.limits.map(\.percent), viaCLI.limits.map(\.percent), "parity: percents (clamped)")
            t.equal(p.limits.map(\.limited), viaCLI.limits.map(\.limited), "parity: rate-limited → limited")
            t.equal(p.limits.map(\.resetsAt), viaCLI.limits.map(\.resetsAt), "parity: ISO resets → same ms")
            t.equal(p.limits.map(\.windowMs), viaCLI.limits.map(\.windowMs), "parity: window lengths")
            t.equal(Array(p.limits.prefix(2).map(\.windowMs)), [PaceMath.sessionMs, PaceMath.weekMs], "rolling 5 h, weekly 7 d")
            t.check((p.limits.last?.windowMs ?? 0) >= 28 * PaceMath.dayMs, "monthly: the month to its reset")
            t.equal(p.budgets.map(\.resetsAt), viaCLI.budgets.map(\.resetsAt), "parity: budget resets")
            t.equal(p.budgets.map(\.windowMs), viaCLI.budgets.map(\.windowMs), "parity: budget periods")
            t.equal(p.tier, viaCLI.tier, "parity: workspace")
            t.equal(p.budgets.map(\.label), viaCLI.budgets.map(\.label), "parity: budgets")
            t.equal(p.budgets.map(\.percent), viaCLI.budgets.map(\.percent))
        }

        // Budgets unavailable (403) is not a failure: limits still come direct.
        do {
            let home = Fixtures.tempHome("oc-direct-nobudget")
            credentialDB(home, expires: validUntil)
            let p = await c.collect(context(home: home, opencode: "/nonexistent", http: upstream(Requests(), budgetsStatus: 403)))
            t.equal(p.source, "opencode-direct")
            t.equal(p.limits.count, 3)
            t.equal(p.budgets.count, 0)
        }

        // Expired sign-in: no request, opencode runs (and may renew its own sign-in).
        do {
            let home = Fixtures.tempHome("oc-direct-expired")
            credentialDB(home, expires: now.timeIntervalSince1970 * 1000 - 1000)
            let (bin, log) = fake(home, fixture: "limits.json")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(requests)))
            t.check(requests.all.isEmpty, "expired → no direct request")
            t.check(!calls(log).isEmpty, "expired → opencode api")
            t.equal(p.source, "opencode-api")
        }

        // Refused or blocked (403 from Cloudflare, 401) → opencode api.
        for status in [401, 403, 429] {
            let home = Fixtures.tempHome("oc-direct-\(status)")
            credentialDB(home, expires: validUntil)
            let (bin, log) = fake(home, fixture: "limits.json")
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(Requests(), usageStatus: status)))
            t.check(!calls(log).isEmpty, "\(status) → opencode api")
            t.equal(p.source, "opencode-api", "\(status): CLI answered")
            t.equal(p.limits.count, 3)
        }

        // A 200 without `usage` is an unknown shape → opencode api, never an empty meter.
        do {
            let home = Fixtures.tempHome("oc-direct-shape")
            credentialDB(home, expires: validUntil)
            let (bin, _) = fake(home, fixture: "limits.json")
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(Requests(), usage: "opencode/budgets.json")))
            t.equal(p.source, "opencode-api")
        }

        // A console server other than opencode.ai never receives the token.
        do {
            let home = Fixtures.tempHome("oc-direct-server")
            credentialDB(home, expires: validUntil, server: "https://console.example.invalid")
            let (bin, _) = fake(home, fixture: "limits.json")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(requests)))
            t.check(requests.all.isEmpty, "foreign server → no request at all")
            t.equal(p.source, "opencode-api")
        }

        // No workspace id (OpenCode itself answers nothing then) → no request.
        do {
            let home = Fixtures.tempHome("oc-direct-noorg")
            credentialDB(home, expires: validUntil, orgID: "")
            let (bin, _) = fake(home, fixture: "limits.json")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(requests)))
            t.check(requests.all.isEmpty, "no orgID → no direct request")
            t.equal(p.source, "opencode-api")
        }

        // The old console host means OpenCode's default server, as OpenCode itself rewrites it.
        do {
            let home = Fixtures.tempHome("oc-direct-oldhost")
            credentialDB(home, expires: validUntil, server: "https://console.opencode.ai")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: "/nonexistent", http: upstream(requests)))
            t.equal(p.source, "opencode-direct")
            t.equal(requests.all.last?.0, "https://opencode.ai/console/api/policies/current-budgets")
        }

        // No active opencode credential (only other integrations) → opencode api.
        do {
            let home = Fixtures.tempHome("oc-direct-none")
            credentialDB(home, expires: validUntil, integration: "anthropic")
            let (bin, _) = fake(home, fixture: "limits.json")
            let requests = Requests()
            let p = await c.collect(context(home: home, opencode: bin, http: upstream(requests)))
            t.check(requests.all.isEmpty, "no opencode credential → no request")
            t.equal(p.source, "opencode-api")
        }
    }
}
