import Foundation

/// Grok, direct: `GET https://cli-chat-proxy.grok.com/v1/billing?format=credits`,
/// the call whose answer the Grok CLI logs as `billing: fetched credits config`,
/// and for a unified-billing account `GET /v1/billing` (no format), whose
/// `config.monthlyLimit` / `used` / `billingPeriodEnd` are the monthly included
/// quota. That second call is made when the credits answer has no window (the
/// quota is then the only bar; a zero quota falls back to the credits period at
/// 0%) or alongside a weekly credits window (both are shown).
///
/// - Credential: the `https://auth.x.ai` entry of `$GROK_HOME/auth.json`
///   (size-checked); only `key`, `expires_at` and `user_id` are read. Skipped
///   when missing or expiring within a minute.
/// - Headers as the CLI sends them: `Authorization: Bearer`,
///   `X-XAI-Token-Auth: xai-grok-cli`, `x-userid`, and `x-grok-client-version`
///   taken from the newest billing log line's `ver` (never by running `grok`).
/// - The credits answer's `config` is the log line's `ctx.config`, so it goes
///   through the same `parseConfig`: identical keys and labels. Neither answer
///   names a plan; `collect` takes `subscriptionTier` from the newest log line.
///
/// The token is read-only and transient: never refreshed (xAI rotates refresh
/// tokens; a refresh here would sign the CLI out), written, cached, logged or
/// passed on a command line, and only reaches `cli-chat-proxy.grok.com`
/// (`UsageHosts`). Anything but a usable answer returns nil and the log line is
/// used, as before.
extension GrokCollector {
    public static let billingEndpoint = "https://cli-chat-proxy.grok.com/v1/billing?format=credits"
    public static let monthlyEndpoint = "https://cli-chat-proxy.grok.com/v1/billing"
    static let issuerPrefix = "https://auth.x.ai"
    static let userAgent = "the-agentic-apple/1.0"
    static let expiryMarginMs: Double = 60_000

    /// The live answer: its plan windows, and whether the account is on unified billing.
    struct DirectRead {
        var windows: [PlanWindow]
        var unified: Bool
    }

    struct DirectCredential {
        var key: String
        var userId: String
    }

    static func directCredential(_ context: CollectorContext) -> DirectCredential? {
        let url = grokHome(context).appendingPathComponent("auth.json")
        guard let auth = Sanitize.readJSONFile(url, maxBytes: 256 * 1024) else { return nil }
        let entry = auth.keys.sorted().lazy
            .filter { $0.hasPrefix(issuerPrefix) }
            .compactMap { auth[$0] as? [String: Any] }
            .first { ($0["key"] as? String).map { !$0.isEmpty } ?? false }
        guard let entry, let key = entry["key"] as? String, key.count <= 16 * 1024 else { return nil }
        let expires = Sanitize.dateMs(entry["expires_at"])
        if expires > 0 && expires <= context.nowMs + expiryMarginMs { return nil }
        return DirectCredential(key: key, userId: headerSafe(entry["user_id"]))
    }

    /// The live plan windows, or nil to fall back to the log line.
    static func fetchDirect(_ context: CollectorContext, clientVersion: String) async -> DirectRead? {
        guard let cred = await Blocking.run({ directCredential(context) }) else { return nil }
        var headers = ["Authorization": "Bearer \(cred.key)",
                       "X-XAI-Token-Auth": "xai-grok-cli",
                       "Accept": "application/json",
                       "User-Agent": userAgent]
        if !cred.userId.isEmpty { headers["x-userid"] = cred.userId }
        if !clientVersion.isEmpty { headers["x-grok-client-version"] = clientVersion }
        let nowMs = context.nowMs
        guard let response = try? await context.httpClient.get(billingEndpoint, headers),
              response.status == 200, let json = response.json,
              let snapshot = parseConfig(["ctx": json], nowMs: nowMs) else { return nil }

        func monthlyDoc() async -> [String: Any]? {
            guard let answer = try? await context.httpClient.get(monthlyEndpoint, headers),
                  answer.status == 200 else { return nil }
            return answer.json
        }

        if let window = snapshot.window {
            var windows = [window]
            // A unified account can carry both the weekly credits and the
            // monthly quota; Grok's own /usage shows them side by side.
            if snapshot.unified, !window.monthly, let doc = await monthlyDoc(),
               let monthly = monthlyWindow(doc, nowMs: nowMs) {
                windows.append(monthly)
            }
            return DirectRead(windows: windows, unified: snapshot.unified)
        }
        // Unified billing without a credits window: the monthly quota is the
        // only bar, unless there is no quota yet (then the credits period at 0%).
        guard let doc = await monthlyDoc(), let quota = monthlyQuota(doc) else { return nil }
        if quota <= 0 {
            guard let config = json["config"] as? [String: Any],
                  let fallback = creditsWindow(config, nowMs: nowMs, unified: false) else { return nil }
            return DirectRead(windows: [fallback], unified: true)
        }
        return monthlyWindow(doc, nowMs: nowMs).map { DirectRead(windows: [$0], unified: true) }
    }

    /// A version or id fit for a header: short, `[A-Za-z0-9._+-]` only.
    static func headerSafe(_ value: Any?) -> String {
        let s = Sanitize.text(value, max: 80)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._+-"))
        return s.unicodeScalars.allSatisfy({ allowed.contains($0) && $0.isASCII }) ? s : ""
    }
}
