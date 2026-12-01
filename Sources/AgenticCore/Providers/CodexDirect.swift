import Foundation

/// Codex, direct: `GET https://chatgpt.com/backend-api/wham/usage` with the
/// ChatGPT sign-in Codex saved in `$CODEX_HOME/auth.json` — the endpoint the
/// Codex CLI itself reads its rate limits from.
///
/// Tried before the app-server, only when:
/// - the credential store is the file (`cli_auth_credentials_store` unset or
///   `file`; Codex's own Keychain item is never read, it would prompt),
/// - the sign-in is ChatGPT, not an API key, and `CODEX_ACCESS_TOKEN` is unset,
/// - the access token's JWT `exp` is still at least a minute away.
///
/// The token is read-only and transient: never refreshed (OpenAI rotates
/// refresh tokens, so a refresh here would sign Codex out), written, cached,
/// logged or passed on a command line; it travels only in the HTTPS
/// `Authorization` header to `chatgpt.com` (enforced by `UsageHosts`).
/// Any other outcome returns nil and the app-server runs, which also lets
/// Codex renew its own sign-in.
///
/// The response is translated into the app-server's bucket shape and mapped
/// by the same `bucketLimits` / `mapLimits` / `planName`, so both paths yield
/// identical keys, labels and tier.
extension CodexCollector {
    public static let usageEndpoint = "https://chatgpt.com/backend-api/wham/usage"
    static let userAgent = "the-agentic-apple/1.0"
    /// Skip a token that expires within this margin.
    static let expiryMarginMs: Double = 60_000

    struct DirectCredentials {
        var accessToken: String
        var accountId: String
    }

    /// The saved ChatGPT sign-in, or nil when the direct path does not apply.
    static func directCredentials(_ context: CollectorContext) -> DirectCredentials? {
        let env = context.environment
        guard (env["CODEX_ACCESS_TOKEN"] ?? "").isEmpty else { return nil }
        let home = codexHome(context)
        guard credentialStore(home) == .file, !apiKeyLogin(home, env),
              let auth = Sanitize.readJSONFile(home.appendingPathComponent("auth.json"), maxBytes: 1024 * 1024),
              let tokens = auth["tokens"] as? [String: Any],
              let access = tokens["access_token"] as? String, !access.isEmpty, access.count <= 16 * 1024
        else { return nil }
        let expiry = Sanitize.jwtExpiryMs(access)
        if expiry > 0 && expiry <= context.nowMs + expiryMarginMs { return nil }
        let account = (tokens["account_id"] as? String) ?? ""
        return DirectCredentials(accessToken: access, accountId: account.count <= 200 ? account : "")
    }

    /// The direct read, or nil to fall back to the app-server.
    static func collectDirect(_ context: CollectorContext) async -> Provider? {
        guard let creds = directCredentials(context) else { return nil }
        var headers = ["Authorization": "Bearer \(creds.accessToken)",
                       "Accept": "application/json",
                       "User-Agent": userAgent]
        if !creds.accountId.isEmpty { headers["ChatGPT-Account-Id"] = creds.accountId }
        guard let response = try? await context.httpClient.get(usageEndpoint, headers),
              response.status == 200, let json = response.json else { return nil }
        return provider(fromUsage: json, nowMs: context.nowMs)
    }

    /// Map a `wham/usage` body; nil when it carries no limits (the app-server decides then).
    static func provider(fromUsage json: [String: Any], nowMs: Double) -> Provider? {
        let buckets = directBuckets(json)
        var raw = bucketLimits(buckets)
        if let spend = individualSpendLimit(buckets, [:]) { raw.append(spend) }
        guard !raw.isEmpty else { return nil }
        var provider = Provider(id: .codex, source: "codex-direct")
        provider.tier = Sanitize.plain(planName(nonEmpty(json["plan_type"]) ?? ""), max: 60)
        provider.hint = ""
        provider.limits = mapLimits(raw)
        provider.readAt = nowMs
        provider.available = true
        return provider
    }

    /// `wham/usage` → the app-server's `rateLimitsByLimitId` buckets: the
    /// general `codex` bucket from `rate_limit`, one bucket per
    /// `additional_rate_limits[]` entry, and code review as its own bucket.
    static func directBuckets(_ json: [String: Any]) -> [(id: String, bucket: [String: Any])] {
        var buckets: [(id: String, bucket: [String: Any])] = []
        // A Business seat may have a spend cap and no rate windows at all.
        var general = appServerBucket(json["rate_limit"]) ?? [:]
        if let spend = json["spend_control"] as? [String: Any],
           let individual = spend["individual_limit"] as? [String: Any] {
            general["individualLimit"] = appServerSpendLimit(individual)
        }
        if !general.isEmpty {
            if let plan = nonEmpty(json["plan_type"]) { general["planType"] = plan }
            buckets.append(("codex", general))
        }
        if var review = appServerBucket(json["code_review_rate_limit"]) {
            review["limitName"] = "Code review"
            buckets.append(("code_review", review))
        }
        for case let extra as [String: Any] in (json["additional_rate_limits"] as? [Any] ?? []).prefix(12) {
            guard var bucket = appServerBucket(extra["rate_limit"]) else { continue }
            let name = nonEmpty(extra["limit_name"]) ?? nonEmpty(extra["metered_feature"]) ?? "Limit"
            bucket["limitName"] = name
            buckets.append((nonEmpty(extra["metered_feature"]) ?? name, bucket))
        }
        return buckets
    }

    /// `{primary_window, secondary_window}` → `{primary, secondary}` with the
    /// app-server's window fields (`usedPercent`, `windowDurationMins`, `resetsAt` in seconds).
    static func appServerBucket(_ value: Any?) -> [String: Any]? {
        guard let limit = value as? [String: Any] else { return nil }
        var bucket: [String: Any] = [:]
        for (from, to) in [("primary_window", "primary"), ("secondary_window", "secondary")] {
            guard let w = limit[from] as? [String: Any], let used = Sanitize.number(w["used_percent"]) else { continue }
            var window: [String: Any] = ["usedPercent": used]
            // As codex-rs: window_minutes = (limit_window_seconds + 59) / 60.
            if let seconds = Sanitize.number(w["limit_window_seconds"]), seconds > 0 {
                window["windowDurationMins"] = (seconds / 60).rounded(.up)
            }
            if let reset = Sanitize.number(w["reset_at"]), reset > 0 { window["resetsAt"] = reset }
            bucket[to] = window
        }
        return bucket.isEmpty ? nil : bucket
    }

    /// `spend_control.individual_limit` (`limit`, `used` as strings,
    /// `remaining_percent`, `reset_at` epoch seconds) → the app-server's
    /// `individualLimit` (`limit`, `used`, `remainingPercent`, `resetsAt`), as
    /// codex-rs's `map_individual_limit` does.
    static func appServerSpendLimit(_ details: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        if let v = details["limit"] { out["limit"] = v }
        if let v = details["used"] { out["used"] = v }
        if let v = details["remaining_percent"] { out["remainingPercent"] = v }
        if let v = details["reset_at"] { out["resetsAt"] = v }
        return out
    }
}
