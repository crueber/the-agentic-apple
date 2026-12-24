import Foundation

/// Grok collector, ported from the reference plugin's `grok.js` + `collectGrok`.
///
/// Direct first: the CLI's own billing calls with its saved sign-in
/// (`GrokDirect.swift`): the credits window and, for a unified-billing account,
/// the monthly included quota. Otherwise Grok's TUI logs the billing snapshot it
/// fetched when a session starts as `billing: fetched credits config` in
/// `~/.grok/logs/unified.jsonl`. That line carries the current period's
/// included usage, the period and the tier. Reading it needs no token, no
/// network and no Grok process of our own.
///
/// Plan windows: only the ones the account has. A grandfathered weekly plan
/// shows its **Weekly limit**; a unified-billing account with no credits window
/// shows its **Monthly limit** (`/v1/billing`'s `monthlyLimit` against `used`);
/// an account with both shows both. A unified account with no monthly quota yet
/// keeps its 0% credits window. A Grok Bot reading supersedes an expired CLI
/// window (`botSupersedes`) instead of showing it beside the Bot meter.
///
/// On unified billing the CLI and Grok Bot draw on one allowance: when the Bot
/// reading resets with a current plan window (within `sameResetMs`), the two
/// are one bar, with the fresher figure (a live direct answer always wins).
///
/// Local session ledgers (`sessions/<workspace>/<session>/usage.json`) give
/// per-turn token counts for this period's activity. Only numbers are read;
/// prompts and responses are never opened (`auth.json` only by the direct path).
///
/// Grok Bot keeps a separate weekly allowance; its desktop app caches the
/// reading under its persistence directory: older builds as small JSON
/// `<key>.blob` files, Grok Bot 1.15+ as digest-framed `<digest>.kblob` files
/// (a JSON key line, then the same JSON value), of which only the
/// `sand.….weekly-usage.cache` entry is read.
public struct GrokCollector: ProviderCollector {
    public init() {}
    public var id: ProviderID { .grok }

    static let dayMs: Double = 86_400_000
    static let maxLogScan = 32 * 1024 * 1024
    static let chunk = 256 * 1024
    static let billingMarker = "billing: fetched credits config"
    /// A Bot reading and a plan window that reset this close together are one allowance.
    static let sameResetMs: Double = 3_600_000

    public func collect(_ context: CollectorContext) async -> Provider {
        let logURL = Self.grokHome(context).appendingPathComponent("logs/unified.jsonl")
        let found = await Blocking.run { Self.lastBillingMessage(logURL) }
        let version = Self.headerSafe(found.message?["ver"])
        let direct = await Self.fetchDirect(context, clientVersion: version)
        return await Blocking.run { Self.collectSync(context, found: found, direct: direct) }
    }

    // MARK: - Paths

    static func expand(_ path: String, home: URL) -> URL {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home.appendingPathComponent(String(path.dropFirst(2))) }
        return URL(fileURLWithPath: path)
    }

    /// grokHome override, else $GROK_HOME, else ~/.grok.
    static func grokHome(_ context: CollectorContext) -> URL {
        let explicit = context.grokHome.trimmingCharacters(in: .whitespaces)
        if !explicit.isEmpty { return expand(explicit, home: context.home) }
        if let env = context.environment["GROK_HOME"], !env.isEmpty { return expand(env, home: context.home) }
        return context.home.appendingPathComponent(".grok")
    }

    /// Grok Bot persistence directories, in the order they are tried.
    static func botHomes(_ context: CollectorContext) -> [URL] {
        let explicit = context.botHome.trimmingCharacters(in: .whitespaces)
        if !explicit.isEmpty { return [expand(explicit, home: context.home)] }
        if let env = context.environment["GROK_BOT_HOME"], !env.isEmpty { return [expand(env, home: context.home)] }
        let config: URL
        if let xdg = context.environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            config = expand(xdg, home: context.home)
        } else {
            config = context.home.appendingPathComponent(".config")
        }
        return [
            context.home.appendingPathComponent("Library/Application Support/Grok Bot/sand-client-persistence"),
            config.appendingPathComponent("Grok Bot/sand-client-persistence"),
        ]
    }

    // MARK: - Snapshot

    /// Scan the log backwards in chunks and return the last billing snapshot.
    /// Works on bytes so a chunk boundary can never split a UTF-8 character.
    static func lastBillingMessage(_ logURL: URL) -> (message: [String: Any]?, error: String) {
        guard let handle = try? FileHandle(forReadingFrom: logURL) else {
            return (nil, "no Grok log at \(logURL.path)")
        }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return (nil, "could not read the Grok log") }

        let marker = Data(billingMarker.utf8)
        var end = size
        var carry = Data()
        var scanned = 0
        while end > 0 && scanned < maxLogScan {
            let start = end > UInt64(chunk) ? end - UInt64(chunk) : 0
            let length = Int(end - start)
            guard (try? handle.seek(toOffset: start)) != nil,
                  let read = try? handle.read(upToCount: length) else { break }
            var buffer = read
            buffer.append(carry)
            var lines = buffer.split(separator: 0x0A, omittingEmptySubsequences: false)
            if start > 0, !lines.isEmpty {
                carry = Data(lines.removeFirst())
            } else {
                carry = Data()
            }
            for line in lines.reversed() {
                guard line.range(of: marker) != nil else { continue }
                // A torn write can leave a partial line; keep looking backwards.
                if let row = Sanitize.jsonObject(Data(line)), (row["msg"] as? String) == billingMarker {
                    return (row, "")
                }
            }
            scanned += length
            end = start
        }
        return (nil, "no billing snapshot in the Grok log yet")
    }

    /// One plan window: the credits endpoint's current period, or a
    /// unified-billing account's monthly included quota.
    struct PlanWindow: Equatable {
        var monthly: Bool
        var usedPercent: Double
        var periodType: String
        var periodStart: Double
        var resetsAt: Double
        var expired: Bool
    }

    struct Snapshot {
        var tier: String
        var unified: Bool
        var snapshotAt: Double
        /// The credits window; nil on a unified-billing account that counts
        /// usage against its monthly quota instead.
        var window: PlanWindow?
    }

    static func isUnified(_ config: [String: Any]) -> Bool {
        (config["isUnifiedBillingUser"] as? Bool) == true
    }

    /// A billing amount: `{"val": n}` or a bare number.
    static func amount(_ value: Any?) -> Double? {
        if let object = value as? [String: Any], let n = Sanitize.number(object["val"]) { return n }
        return Sanitize.number(value)
    }

    /// The credits endpoint's one window: how much of the current period's
    /// included usage is gone. A unified-billing account leaves
    /// `creditUsagePercent` out and counts usage against the monthly quota
    /// (nil, unless `unified` is false: the zero-quota fallback); an ended
    /// period without a percentage says nothing; otherwise absent is 0%, as the
    /// TUI renders a fresh period.
    static func creditsWindow(_ config: [String: Any], nowMs: Double, unified: Bool) -> PlanWindow? {
        guard let period = config["currentPeriod"] as? [String: Any] else { return nil }
        let endMs = Sanitize.dateMs(period["end"])
        guard endMs > 0 else { return nil }
        var used = Sanitize.number(config["creditUsagePercent"])
        if used == nil {
            if unified && isUnified(config) { return nil }
            if endMs <= nowMs { return nil }
            used = 0
        }
        let type = Sanitize.text(period["type"], max: 60)
        return PlanWindow(monthly: type.uppercased().contains("MONTH"),
                          usedPercent: Sanitize.clamp(used ?? 0, 0, 100), periodType: type,
                          periodStart: Sanitize.dateMs(period["start"]), resetsAt: endMs,
                          expired: nowMs >= endMs)
    }

    /// A unified-billing account's monthly included quota (`/v1/billing`'s
    /// `config.monthlyLimit`): nil without a config, 0 when absent.
    static func monthlyQuota(_ doc: [String: Any]) -> Double? {
        guard let config = doc["config"] as? [String: Any] else { return nil }
        return amount(config["monthlyLimit"]) ?? 0
    }

    /// The monthly quota as a window (`used` against `monthlyLimit`, ending at
    /// `billingPeriodEnd`); nil for a zero or absent quota.
    static func monthlyWindow(_ doc: [String: Any], nowMs: Double) -> PlanWindow? {
        guard let config = doc["config"] as? [String: Any],
              let quota = amount(config["monthlyLimit"]), quota > 0 else { return nil }
        let used = amount(config["used"]) ?? 0
        let endMs = Sanitize.dateMs(config["billingPeriodEnd"])
        guard endMs > 0 else { return nil }
        return PlanWindow(monthly: true, usedPercent: Sanitize.clamp(used / quota * 100, 0, 100),
                          periodType: "USAGE_PERIOD_TYPE_MONTHLY",
                          periodStart: Sanitize.dateMs(config["billingPeriodStart"]), resetsAt: endMs,
                          expired: nowMs >= endMs)
    }

    /// The billing snapshot; nil without a period, or without a credits window
    /// on an account that is not on unified billing.
    static func parseConfig(_ message: [String: Any], nowMs: Double) -> Snapshot? {
        guard let ctx = message["ctx"] as? [String: Any],
              let config = ctx["config"] as? [String: Any],
              let period = config["currentPeriod"] as? [String: Any],
              Sanitize.dateMs(period["end"]) > 0 else { return nil }
        let window = creditsWindow(config, nowMs: nowMs, unified: true)
        let unified = isUnified(config)
        if window == nil && !unified { return nil }
        return Snapshot(tier: Sanitize.plain(ctx["subscriptionTier"], max: 60), unified: unified,
                        snapshotAt: max(0, Sanitize.dateMs(message["ts"])), window: window)
    }

    /// A window's length: its own start to its end when it has both, else the
    /// period type's (month to the reset, a day, a week).
    static func periodMs(_ window: PlanWindow) -> Double {
        if window.periodStart > 0, window.resetsAt > window.periodStart {
            return window.resetsAt - window.periodStart
        }
        let value = window.periodType.uppercased()
        if value.contains("MONTH") { return PaceMath.monthMs(endingAt: window.resetsAt) }
        if value.contains("DAY") { return PaceMath.dayMs }
        return PaceMath.weekMs
    }

    /// The plan window's row: `monthly` for a monthly window, else `weekly`
    /// (a daily period keeps that key, with its own label).
    static func planLimit(_ window: PlanWindow) -> Limit {
        let period = period(window.periodType)
        return Limit(key: window.monthly ? "monthly" : "weekly", label: period.detail, short: period.short,
                     percent: window.usedPercent, resetsAt: window.resetsAt,
                     stale: window.expired, windowMs: periodMs(window))
    }

    /// The panel title and bar label for the plan pool's period.
    static func period(_ periodType: String) -> (short: String, detail: String) {
        let value = periodType.uppercased()
        if value.contains("MONTH") { return ("mo", "Monthly limit") }
        if value.contains("DAY") { return ("day", "Daily limit") }
        return ("wk", "Weekly limit")
    }

    // MARK: - Grok Bot

    struct BotReading {
        var percent: Double
        var resetsAt: Double
        var readAt: Double
        var expiresAt: Double
        var plan: String
        /// False when the Bot reading says the plan has no included allowance.
        var hasIncluded = true
        /// The unified plan's name; non-empty when the Bot shares the account's unified allowance.
        var unifiedPlan = ""
    }

    /// The longest `.kblob` key line read before giving up on a file.
    static let maxKeyLine = 1024

    /// Whether a `.kblob` key line names the weekly-usage cache (`sand.….weekly-usage.cache`).
    static func isWeeklyUsageKey(_ line: Data) -> Bool {
        guard let key = (try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed)) as? String
        else { return false }
        return key.hasPrefix("sand.") && key.hasSuffix(".weekly-usage.cache")
    }

    /// The document of one persistence file (≤ 64 KB): a `.blob` is the JSON
    /// value itself; a `.kblob` is a JSON key line, a newline, then the value.
    /// Only the key line of a `.kblob` is read until it names the weekly-usage
    /// cache, so other entries (transcripts) are never loaded.
    static func botDocument(_ file: URL, name: String) -> [String: Any]? {
        guard name.hasSuffix(".kblob") else {
            guard let data = try? Data(contentsOf: file), data.count <= 65_536 else { return nil }
            return Sanitize.jsonObject(data)
        }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: maxKeyLine), let nl = head.firstIndex(of: 0x0A),
              isWeeklyUsageKey(head[head.startIndex..<nl]) else { return nil }
        guard (try? handle.seek(toOffset: UInt64(nl - head.startIndex + 1))) != nil,
              let rest = try? handle.read(upToCount: 65_536) else { return nil }
        return Sanitize.jsonObject(rest)
    }

    /// The newest small cache entry (`*.blob` or `*.kblob`) carrying
    /// percentUsed/nextResetMs. Never touches transcripts, the browser session
    /// or any token.
    static func readBotUsage(_ root: URL) -> BotReading? {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return nil }
        var best: BotReading?
        for name in names where name.hasSuffix(".blob") || name.hasSuffix(".kblob") {
            let file = root.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: file.path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let size = attrs[.size] as? NSNumber, size.intValue <= 65_536,
                  let doc = botDocument(file, name: name),
                  let value = doc["value"] as? [String: Any],
                  let reading = value["reading"] as? [String: Any],
                  let usage = reading["usage"] as? [String: Any],
                  let pct = Sanitize.number(usage["percentUsed"]),
                  let reset = Sanitize.number(usage["nextResetMs"]) else { continue }
            let mtime = ((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000
            let readAt = Sanitize.number(reading["readAtMs"]).flatMap { $0 != 0 ? $0 : nil } ?? mtime
            guard readAt != 0 else { continue }
            let candidate = BotReading(percent: Sanitize.clamp(pct, 0, 100), resetsAt: reset, readAt: readAt,
                                       expiresAt: Sanitize.number(value["expiresAtMs"]) ?? 0,
                                       plan: Sanitize.plain(usage["grokPlanLabel"], max: 60),
                                       hasIncluded: (usage["hasNonZeroIncludedLimit"] as? Bool) != false,
                                       unifiedPlan: Sanitize.plain(usage["unifiedPlanName"], max: 60))
            if best == nil || candidate.readAt > best!.readAt { best = candidate }
        }
        return best
    }

    // MARK: - Local session ledgers

    struct LocalTotals {
        var sessions = 0
        var turns = 0.0
        var tokens = 0.0
    }

    static func walkSessionUsage(_ root: URL, sinceMs: Double) -> LocalTotals? {
        let fm = FileManager.default
        guard let workspaces = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
        else { return nil }
        var totals = LocalTotals()
        let cutoff = sinceMs - dayMs
        func isDir(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }
        func endedMs(_ value: Any?) -> Double? {
            guard let s = value as? String, !s.isEmpty else { return nil }
            let ms = Sanitize.isoDateMs(s)
            return ms > 0 ? ms : nil
        }
        for workspace in workspaces where isDir(workspace) {
            guard let sessions = try? fm.contentsOfDirectory(at: workspace, includingPropertiesForKeys: [.isDirectoryKey])
            else { continue }
            for session in sessions where isDir(session) {
                let usageURL = session.appendingPathComponent("usage.json")
                guard let attrs = try? fm.attributesOfItem(atPath: usageURL.path),
                      let mtime = attrs[.modificationDate] as? Date,
                      mtime.timeIntervalSince1970 * 1000 >= cutoff,
                      let doc = Sanitize.readJSONFile(usageURL) else { continue }

                var matched = false
                var countedTurn = false
                for case let turn as [String: Any] in (doc["turns"] as? [Any]) ?? [] {
                    if let ended = endedMs(turn["endedAt"]), ended < sinceMs { continue }
                    matched = true
                    countedTurn = true
                    totals.turns += max(1, Sanitize.number(turn["turnCount"]) ?? 1)
                    totals.tokens += max(0, Sanitize.number(turn["totalTokens"]) ?? 0)
                }
                if !countedTurn {
                    // Older ledgers have no turns array: use the session total only
                    // when the session itself was updated inside the period.
                    guard let updated = endedMs(doc["updatedAt"]), updated >= sinceMs,
                          let usage = doc["session"] as? [String: Any] else { continue }
                    matched = true
                    totals.turns += max(0, Sanitize.number(usage["turnCount"]) ?? 0)
                    totals.tokens += max(0, Sanitize.number(usage["totalTokens"]) ?? 0)
                }
                if matched { totals.sessions += 1 }
            }
        }
        return totals
    }

    // MARK: - Collect

    /// `found` is the newest billing log line; `direct` the live answer's plan
    /// windows (nil when the direct read could not be used).
    static func collectSync(_ context: CollectorContext, found: (message: [String: Any]?, error: String),
                            direct: DirectRead? = nil) -> Provider {
        var provider = Provider(id: .grok, source: "grok-log")
        let nowMs = context.nowMs
        let home = grokHome(context)

        // Grok Bot (the desktop app) keeps its own weekly allowance, read from its
        // cache. It is read first: someone who only uses Grok Bot has no CLI log.
        var bot: BotReading?
        for root in botHomes(context) {
            if let reading = readBotUsage(root) { bot = reading; break }
        }
        let usableBot = bot.flatMap { $0.hasIncluded ? $0 : nil }

        let snapshot = found.message.flatMap { parseConfig($0, nowMs: nowMs) }
        var windows: [PlanWindow] = []
        if let direct {
            // The billing answers name no plan; the CLI adds `subscriptionTier`
            // to its log line from elsewhere, so take it from the newest line.
            windows = direct.windows
            provider.source = "grok-direct"
            provider.tier = Sanitize.plain((found.message?["ctx"] as? [String: Any])?["subscriptionTier"], max: 60)
            provider.readAt = nowMs
        } else if let snapshot, let window = snapshot.window {
            windows = [window]
            provider.tier = snapshot.tier
            provider.readAt = snapshot.snapshotAt
        }
        // A Grok Bot reading is the current allowance; an expired CLI window
        // from an older entitlement does not stand beside it. An active CLI
        // window always does.
        if let bot = usableBot {
            let cliAt = direct == nil ? (snapshot?.snapshotAt ?? 0) : 0
            windows.removeAll { $0.expired && botSupersedes(bot, resetsAt: $0.resetsAt, recordedAt: cliAt, nowMs: nowMs) }
        }

        guard !windows.isEmpty else {
            // No CLI window, but Grok Bot has a reading: show only the Bot
            // meter (never fabricate a 0% placeholder for the CLI plan pool).
            if let bot = usableBot {
                provider = Provider(id: .grok, source: "grok-bot")
                provider.tier = bot.plan
                provider.readAt = bot.readAt
                provider.limits.append(botLimit(bot, nowMs: nowMs))
                provider.available = true
                return provider
            }
            // Grok not installed: nothing to say. Installed but no snapshot yet:
            // say how to create one (the bar skips an unavailable agent anyway).
            provider = Provider(id: .grok, source: "grok-log")
            if FileManager.default.fileExists(atPath: home.path) {
                if found.message == nil {
                    provider.error = Sanitize.plain(found.error, max: 300)
                    provider.hint = "Run `grok` once (and open /usage) to create the first usage snapshot."
                } else if snapshot?.unified == true {
                    provider.error = "Grok's monthly quota is only read live, and that read did not work (expired sign-in or a failed request)"
                    provider.hint = "Run `grok` once so it renews its own sign-in."
                } else {
                    provider.error = "the latest billing line has no recognizable config"
                    provider.hint = "Run `grok` once (and open /usage) to create the first usage snapshot."
                }
            }
            return provider
        }

        provider.limits = windows.map(planLimit)
        if let bot = usableBot {
            let botRow = botLimit(bot, nowMs: nowMs)
            let unified = (direct?.unified ?? snapshot?.unified ?? false) || !bot.unifiedPlan.isEmpty
            // The Bot's week still running is enough: its cache TTL lapsing
            // does not make it a second allowance.
            if unified, botRow.resetsAt > nowMs,
               let i = windows.firstIndex(where: { !$0.expired && abs($0.resetsAt - botRow.resetsAt) <= sameResetMs }) {
                // One allowance, one bar: the live answer, else the newer reading.
                if direct == nil && bot.readAt > provider.readAt {
                    provider.limits[i].percent = botRow.percent
                    provider.limits[i].readAt = bot.readAt
                }
            } else {
                provider.limits.append(botRow)
            }
        }

        let starts = windows.map(\.periodStart).filter { $0 > 0 }
        let since = starts.min() ?? nowMs - 7 * dayMs
        if let local = walkSessionUsage(home.appendingPathComponent("sessions"), sinceMs: since) {
            provider.activity = Activity(period: "week", prompts: Int(min(local.turns, 1e9).rounded()),
                                         tokens: Int(min(local.tokens, Double(Int.max / 2)).rounded()))
        }
        provider.available = !provider.limits.isEmpty || !provider.tier.isEmpty
        return provider
    }

    /// The Grok Bot weekly window; stale once past the cache's expiry or its reset.
    /// Whether a Bot reading supersedes an expired CLI window that reset at
    /// `resetsAt` and was recorded at `recordedAt` (the log line's time; 0 for
    /// a live read): while the Bot's own week is still running (even past its
    /// 24 h cache TTL), or when the Bot reading is the newer of the two.
    static func botSupersedes(_ bot: BotReading, resetsAt: Double, recordedAt: Double, nowMs: Double) -> Bool {
        let botReset = Sanitize.dateMs(bot.resetsAt)
        if botReset > nowMs { return true }
        return max(bot.readAt, botReset) > max(resetsAt, recordedAt)
    }

    static func botLimit(_ bot: BotReading, nowMs: Double) -> Limit {
        let expired = bot.expiresAt > 0 && nowMs > bot.expiresAt
        let elapsed = bot.resetsAt > 0 && nowMs >= bot.resetsAt
        return Limit(key: "bot", label: "Grok Bot weekly", short: "bot",
                     percent: bot.percent, resetsAt: Sanitize.dateMs(bot.resetsAt),
                     stale: expired || elapsed, windowMs: PaceMath.weekMs, readAt: bot.readAt)
    }
}
