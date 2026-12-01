import Foundation

/// OpenCode, direct: the two upstream calls OpenCode's own
/// `/api/experimental/usage/limits` route makes, with the sign-in OpenCode
/// saved in its store.
///
/// - Credential: the active `opencode` row of the `credential` table in
///   `opencode.db` (OpenCode 2), read with `/usr/bin/sqlite3 -readonly -json`
///   (the value comes back on stdout, never on a command line):
///   `value.{access | key, expires (ms), metadata.{server, orgID, orgName}}`.
///   Skipped when missing or expiring within a minute.
/// - `GET https://opencode.ai/zen/go/v1/usage` (`x-opencode-org-id`) →
///   `usage.{rolling, weekly, monthly}.{status, percent, resetsAt (ISO)}`.
/// - `GET {metadata.server}/api/policies/current-budgets` (`x-org-id`) →
///   budgets; optional.
///
/// The token is read-only and transient: never refreshed (OpenCode's refresh
/// tokens are single-use), written, cached, logged or passed on a command
/// line, and it only reaches `opencode.ai` (`UsageHosts`; the server URL comes
/// from a file). Anything but a usable answer returns nil and `opencode api
/// --standalone` runs, which also lets OpenCode renew its own sign-in.
extension OpenCodeCollector {
    public static let goUsageEndpoint = "https://opencode.ai/zen/go/v1/usage"
    public static let defaultConsoleServer = "https://opencode.ai/console"
    static let budgetsPath = "/api/policies/current-budgets"
    static let userAgent = "the-agentic-apple/1.0"
    static let expiryMarginMs: Double = 60_000

    struct DirectCredential {
        var token: String
        var orgID: String
        var orgName: String
        var server: String
    }

    static func directCredential(_ context: CollectorContext) -> DirectCredential? {
        guard FileManager.default.isExecutableFile(atPath: sqlitePath),
              let db = databaseURL(context) else { return nil }
        let rows = sqlite(db, "select value from credential where integration_id='opencode' and active=1 limit 1;")
        guard let text = rows.first?["value"] as? String, text.utf8.count <= 64 * 1024,
              let value = Sanitize.jsonObject(Data(text.utf8)) else { return nil }
        let token = (value["access"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (value["key"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard let token, token.count <= 16 * 1024 else { return nil }
        let expires = Sanitize.dateMs(value["expires"])
        if expires > 0 && expires <= context.nowMs + expiryMarginMs { return nil }
        let metadata = value["metadata"] as? [String: Any] ?? [:]
        // OpenCode itself needs the workspace id; without it the route answers nothing.
        let orgID = Sanitize.text(metadata["orgID"], max: 200)
        guard !orgID.isEmpty else { return nil }
        var server = (metadata["server"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? defaultConsoleServer
        // As OpenCode's console-access: the old console host means the default server.
        if URLComponents(string: server)?.host?.lowercased() == "console.opencode.ai" { server = defaultConsoleServer }
        // Only OpenCode's own console; UsageHosts enforces it again on the request.
        guard UsageHosts.isAllowed(server), URLComponents(string: server)?.host?.lowercased() == "opencode.ai"
        else { return nil }
        return DirectCredential(token: token,
                                orgID: orgID,
                                orgName: Sanitize.text(metadata["orgName"], max: 200),
                                server: server.hasSuffix("/") ? String(server.dropLast()) : server)
    }

    /// The usage route's `data` shape (`{workspace, go, budgets}`), built from
    /// the upstream answers; nil to fall back to `opencode api`.
    static func fetchDirect(_ context: CollectorContext) async -> [String: Any]? {
        guard let cred = await Blocking.run({ directCredential(context) }) else { return nil }
        var headers = ["Authorization": "Bearer \(cred.token)", "Accept": "application/json", "User-Agent": userAgent]
        if !cred.orgID.isEmpty { headers["x-opencode-org-id"] = cred.orgID }
        guard let response = try? await context.httpClient.get(goUsageEndpoint, headers),
              response.status == 200, let usage = response.json?["usage"] as? [String: Any]
        else { return nil }

        var data: [String: Any] = ["go": goWindows(usage)]
        if !cred.orgName.isEmpty { data["workspace"] = ["name": cred.orgName] }

        var budgetHeaders = ["Authorization": "Bearer \(cred.token)", "Accept": "application/json", "User-Agent": userAgent]
        if !cred.orgID.isEmpty { budgetHeaders["x-org-id"] = cred.orgID }
        if let response = try? await context.httpClient.get(cred.server + budgetsPath, budgetHeaders),
           response.status == 200,
           let budgets = try? JSONSerialization.jsonObject(with: response.body) as? [Any] {
            data["budgets"] = routeBudgets(budgets)
        }
        return data
    }

    /// Console budgets → the route's `budgets[]`, as OpenCode's `readBudgets`
    /// does: `ruleID` → `id`, `limitDollars` → `limit`, `spentDollars` →
    /// `spent` (dollars), `resetsAt` ISO → epoch ms.
    static func routeBudgets(_ budgets: [Any]) -> [Any] {
        budgets.prefix(50).compactMap { value -> [String: Any]? in
            guard let b = value as? [String: Any] else { return nil }
            var out: [String: Any] = [:]
            if let v = b["ruleID"] { out["id"] = v }
            if let v = b["limitDollars"] { out["limit"] = v }
            if let v = b["spentDollars"] { out["spent"] = v }
            let reset = Sanitize.dateMs(b["resetsAt"])
            if reset > 0 { out["resetsAt"] = reset }
            return out
        }
    }

    /// `{rolling, weekly, monthly}.{status, percent, resetsAt}` → the route's
    /// `{percent, limited, resetsAt}` (status `rate-limited` → limited).
    static func goWindows(_ usage: [String: Any]) -> [String: Any] {
        var go: [String: Any] = [:]
        for window in windows {
            guard let entry = usage[window.field] as? [String: Any] else { continue }
            var mapped: [String: Any] = ["limited": (entry["status"] as? String) == "rate-limited"]
            if let percent = entry["percent"] { mapped["percent"] = percent }
            if let reset = entry["resetsAt"] { mapped["resetsAt"] = reset }
            go[window.field] = mapped
        }
        return go
    }
}
