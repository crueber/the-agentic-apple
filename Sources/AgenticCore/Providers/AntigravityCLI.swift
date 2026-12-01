import Foundation

/// Antigravity, last resort: `agy -p /usage --output-format json`.
///
/// Used only when no language server answers and the direct Cloud Code read
/// found the saved sign-in lapsed but renewable (*Limits paused*); never for a
/// missing or refused sign-in, which could make `agy` start a login. At most
/// one run per `cliInterval`: each run writes a log file of `agy`'s own, and
/// between runs the last answer is reused with its original `readAt`.
/// `/usage` is a client command: no model turn, no tokens, no conversation
/// (`num_turns` 0). Running `agy` is expected to renew Antigravity's own
/// sign-in, so the collector re-reads it afterwards. This app never renews it.
///
/// - Only `agy` on the search path (never `antigravity`, which can open the IDE).
/// - Runs through `Shell.run` (own process group, disclaimed TCC
///   responsibility, 30 s timeout, capped output) in an empty working
///   directory, so `agy` has no project to look at.
/// - The answer's `command.data.groups[].buckets[]` (`id`, `name`, `window`,
///   `remaining_fraction`, `reset_time`) is renamed to Cloud Code's
///   `groups[].{displayName, buckets[].{bucketId, displayName, window,
///   remainingFraction, resetTime}}` and mapped by `limitsFromQuotaSummary`,
///   so keys and labels match the direct path.
extension AntigravityCollector {
    /// Runs `agy`'s usage command; the raw JSON answer, or nil. Injectable for tests.
    public typealias UsageRunner = @Sendable (CollectorContext) -> Data?

    static let cliTimeout: TimeInterval = 30
    /// Minimum time between two `agy` runs.
    public static let cliInterval: Double = 10 * 60_000
    static let pausedStatus = "Limits paused"

    /// The last `agy` run (time and answer), shared by every refresh of the process.
    public final class CLIMemo: @unchecked Sendable {
        public static let shared = CLIMemo()
        private let lock = NSLock()
        private var lastRunMs: Double = -.infinity
        private var last: Provider?
        public init() {}

        /// The remembered answer while the interval has not passed, else nil and a claim on a new run.
        func reuse(nowMs: Double) -> (fresh: Bool, cached: Provider?) {
            lock.withLock {
                if nowMs - lastRunMs < AntigravityCollector.cliInterval { return (false, last) }
                lastRunMs = nowMs
                return (true, nil)
            }
        }

        func store(_ provider: Provider?) { lock.withLock { last = provider } }
    }

    @Sendable public static func defaultUsageRunner(_ context: CollectorContext) -> Data? {
        guard let agy = Shell.which("agy", searchPath: context.searchPath) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("the-agentic-apple-agy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let r = Shell.run(agy, ["-p", "/usage", "--output-format", "json", "--print-timeout", "20s"],
                          environment: context.childEnvironment, currentDirectory: dir, timeout: cliTimeout)
        return r.ok ? r.stdout : nil
    }

    /// Limits from `agy`'s usage command, or nil when it did not answer usefully.
    func usageFromCLI(_ context: CollectorContext, tier: String) async -> Provider? {
        let claim = cliMemo.reuse(nowMs: context.nowMs)
        guard claim.fresh else {
            guard var cached = claim.cached else { return nil }
            if cached.tier.isEmpty { cached.tier = tier }
            return cached
        }
        let runner = usageRunner
        guard let data = await Blocking.run({ runner(context) }),
              let limits = Self.limitsFromCLIUsage(data), !limits.isEmpty else {
            cliMemo.store(nil)
            return nil
        }
        var provider = Provider(id: .antigravity, source: "antigravity-cli")
        provider.tier = tier
        provider.limits = limits
        provider.readAt = context.nowMs
        provider.available = true
        cliMemo.store(provider)
        return provider
    }

    /// `agy -p /usage --output-format json` → limits; nil for any other answer.
    public static func limitsFromCLIUsage(_ data: Data) -> [Limit]? {
        guard let root = Sanitize.jsonObject(data),
              let command = root["command"] as? [String: Any],
              (command["name"] as? String) == "usage",
              let groups = (command["data"] as? [String: Any])?["groups"] as? [Any] else { return nil }
        let renamed: [Any] = groups.compactMap { value in
            guard let group = value as? [String: Any] else { return nil }
            let buckets: [Any] = (group["buckets"] as? [Any] ?? []).compactMap { value in
                guard let b = value as? [String: Any] else { return nil }
                var out: [String: Any] = [:]
                if let v = b["id"] { out["bucketId"] = v }
                if let v = b["name"] { out["displayName"] = v }
                if let v = b["window"] { out["window"] = v }
                if let v = b["remaining_fraction"] ?? b["remainingFraction"] { out["remainingFraction"] = v }
                if let v = b["reset_time"] ?? b["resetTime"] { out["resetTime"] = v }
                if let v = b["disabled"] { out["disabled"] = v }
                return out
            }
            return ["displayName": group["name"] ?? group["displayName"] ?? "", "buckets": buckets]
        }
        return limitsFromQuotaSummary(["groups": renamed])
    }
}
