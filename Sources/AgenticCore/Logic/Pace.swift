import Foundation

/// Dynamic ("pace") thresholds: a window is colored by how fast it is being
/// used rather than how full it is (README "Colors and thresholds").
///
///   pace = used % ÷ elapsed % of the window × 100
///
/// At 100% the window runs out exactly when it resets. Either every window is
/// colored this way or none is (`dynamicThresholds`); the static
/// `warnPercent`/`criticalPercent` are then not used at all. Per window:
///   1. `.critical` — the source marks it `limited`, or a capped window is at 100%
///   2. `.normal`   — no length (`Limit.windowMs`) or reset time, or it has reset since
///   3. the last `lockTime`% of the window's time uses the reading from just
///      before that point (`PaceLocks`), so a final burst neither colors nor clears it
///   4. `.normal`   — less than `ignoreUsage`% used (an early burst never colors)
///   5. `.critical` at pace ≥ `critical`, `.warning` at pace ≥ `warn`, else `.normal`
/// Time is measured at the reading's own time (`Limit.readAt`, else the provider's
/// `readAt`), so a
/// failed refresh doesn't calm a window down as the clock moves on; a `readAt`
/// from before the window began is not its reading, and `now` is used instead.
///
/// Public API:
/// - `struct PaceRule` — warn (100), critical (150), ignoreUsage (15), lockTime (15), all percents
/// - `struct Pace` — rule + now (epoch ms) + locks; `Meters`/`Summary` take `pace: Pace?` (nil = static)
/// - `struct PaceLock`, `struct PaceLocks` — the remembered pre-lock readings, kept in the usage cache;
///   `updated(with:history:rule:now:)`, `find(_:key:resetsAt:windowMs:)`, `normalized(now:)`
/// - `struct PaceResult` — state, pace (nil when not judged by pace), locked
/// - `PaceMath` — window lengths (`sessionMs`, `dayMs`, `weekMs`, `monthMs(endingAt:)`,
///   `intervalMs(_:resetsAt:)`), `elapsed(resetsAt:windowMs:at:)`, `evaluate(...)`
public struct PaceRule: Equatable, Sendable {
    public static let defaultWarn: Double = 100
    public static let defaultCritical: Double = 150
    public static let defaultIgnoreUsage: Double = 15
    public static let defaultLockTime: Double = 15

    /// Pace (%) at which a window turns warning.
    public var warn: Double
    /// Pace (%) at which a window turns critical.
    public var critical: Double
    /// Used (%) below which a window is never colored.
    public var ignoreUsage: Double
    /// The last share (%) of a window's time that keeps the color from before it.
    public var lockTime: Double

    public init(warn: Double = defaultWarn, critical: Double = defaultCritical,
                ignoreUsage: Double = defaultIgnoreUsage, lockTime: Double = defaultLockTime) {
        func clean(_ x: Double, _ lo: Double, _ hi: Double, _ fallback: Double) -> Double {
            x.isFinite ? min(hi, max(lo, x)) : fallback
        }
        self.warn = clean(warn, 1, 1000, Self.defaultWarn)
        self.critical = clean(critical, 1, 1000, Self.defaultCritical)
        self.ignoreUsage = clean(ignoreUsage, 0, 99, Self.defaultIgnoreUsage)
        self.lockTime = clean(lockTime, 0, 90, Self.defaultLockTime)
    }

    /// Elapsed fraction (0…1) from which the lock holds.
    public var lockStart: Double { 1 - lockTime / 100 }
}

/// Everything `Meters` needs to color by pace.
public struct Pace: Equatable, Sendable {
    public var rule: PaceRule
    /// Epoch ms.
    public var now: Double
    public var locks: PaceLocks

    public init(rule: PaceRule = PaceRule(), now: Double, locks: PaceLocks = .empty) {
        self.rule = rule
        self.now = now
        self.locks = locks
    }
}

public struct PaceResult: Equatable, Sendable {
    public var state: MeterState
    /// The pace the color came from; nil when the window wasn't judged by pace
    /// (limited, no timing, reset, or under `ignoreUsage`).
    public var pace: Double?
    /// The pace is the remembered pre-lock reading.
    public var locked: Bool

    public init(state: MeterState, pace: Double? = nil, locked: Bool = false) {
        self.state = state
        self.pace = pace
        self.locked = locked
    }
}

/// One window's reading from just before its lock point. `elapsed` is 0…1.
public struct PaceLock: Codable, Equatable, Sendable {
    public var provider: String
    public var key: String
    public var resetsAt: Double
    public var percent: Double
    public var elapsed: Double

    public init(provider: String, key: String, resetsAt: Double, percent: Double, elapsed: Double) {
        self.provider = provider
        self.key = key
        self.resetsAt = resetsAt
        self.percent = percent
        self.elapsed = elapsed
    }
}

public struct PaceLocks: Codable, Equatable, Sendable {
    public var entries: [PaceLock]
    static let maxEntries = 96

    public static let empty = PaceLocks(entries: [])

    public init(entries: [PaceLock] = []) { self.entries = entries }

    /// The lock for this window: same provider and key, and a reset time within
    /// `PaceMath.sameWindow` of it (some sources move it by seconds between reads).
    public func find(_ provider: ProviderID, key: String, resetsAt: Double, windowMs: Double) -> PaceLock? {
        entries.first {
            $0.provider == provider.rawValue && $0.key == key
                && PaceMath.sameWindow($0.resetsAt, resetsAt, windowMs: windowMs)
        }
    }

    /// Record the newest readings: before a window's lock point each reading
    /// replaces the last; from the lock point on, the first one recorded stays
    /// (a window first seen inside its lock period locks at that reading).
    /// Stale readings are not recorded. Windows that have reset are dropped.
    public func updated(with providers: [Provider], history: CycleHistory = .empty,
                        rule: PaceRule, now: Double) -> PaceLocks {
        var next = entries
        func record(_ provider: Provider, key: String, percent: Double, resetsAt: Double, windowMs: Double, at: Double) {
            guard now < resetsAt,
                  let elapsed = PaceMath.elapsed(resetsAt: resetsAt, windowMs: windowMs, at: at) else { return }
            let lock = PaceLock(provider: provider.id.rawValue, key: key, resetsAt: resetsAt,
                                percent: percent, elapsed: elapsed)
            if let i = next.firstIndex(where: {
                $0.provider == lock.provider && $0.key == key
                    && PaceMath.sameWindow($0.resetsAt, resetsAt, windowMs: windowMs)
            }) {
                if elapsed < rule.lockStart { next[i] = lock }
            } else {
                next.append(lock)
            }
        }
        for provider in providers where provider.available {
            for w in Meters.windowsFor(provider, history: history) where w.mode == .meter && !w.stale {
                record(provider, key: w.key, percent: w.percent, resetsAt: w.resetsAt, windowMs: w.windowMs,
                       at: PaceMath.readingTime(readAt: w.readAt, now: now, resetsAt: w.resetsAt, windowMs: w.windowMs))
            }
            for b in provider.budgets {
                let resetsAt = b.resetsAt ?? 0, windowMs = b.windowMs ?? 0
                record(provider, key: Meters.budgetKey(b), percent: b.percent, resetsAt: resetsAt, windowMs: windowMs,
                       at: PaceMath.readingTime(readAt: provider.readAt, now: now, resetsAt: resetsAt, windowMs: windowMs))
            }
        }
        return PaceLocks(entries: next).normalized(now: now)
    }

    /// Sanitized: finite figures in range, display-safe keys, windows that have
    /// reset dropped, at most `maxEntries` (the latest resets kept).
    public func normalized(now: Double) -> PaceLocks {
        let clean = entries.compactMap { e -> PaceLock? in
            let provider = Sanitize.plain(e.provider, max: 24)
            let key = Sanitize.plain(e.key, max: 80)
            guard ProviderID(rawValue: provider) != nil, !key.isEmpty,
                  e.resetsAt.isFinite, e.resetsAt > now,
                  e.percent.isFinite, e.elapsed.isFinite else { return nil }
            return PaceLock(provider: provider, key: key, resetsAt: e.resetsAt,
                            percent: min(9999, max(0, e.percent)), elapsed: min(1, max(0, e.elapsed)))
        }
        return PaceLocks(entries: Array(clean.sorted { $0.resetsAt < $1.resetsAt }.suffix(Self.maxEntries)))
    }

    // Lenient decoding: a broken entry is dropped, not the whole list.
    enum CodingKeys: String, CodingKey { case entries }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let list = (try? c.decode([Lossy].self, forKey: .entries)) ?? []
        entries = list.compactMap(\.value)
    }

    private struct Lossy: Decodable {
        var value: PaceLock?
        init(from decoder: Decoder) throws { value = try? PaceLock(from: decoder) }
    }
}

public enum PaceMath {
    public static let hourMs: Double = 3_600_000
    public static let dayMs: Double = 86_400_000
    public static let sessionMs: Double = 5 * hourMs
    public static let weekMs: Double = 7 * dayMs
    /// Below this elapsed fraction pace is computed against it (no division by ~0).
    static let minElapsed = 0.001

    static var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    /// The month ending at `resetsAt`: from the same moment one calendar month
    /// earlier (UTC). 30 days when the reset time is unknown.
    public static func monthMs(endingAt resetsAt: Double) -> Double {
        guard resetsAt.isFinite, resetsAt > 0 else { return 30 * dayMs }
        let end = Date(timeIntervalSince1970: resetsAt / 1000)
        guard let start = utc.date(byAdding: .month, value: -1, to: end) else { return 30 * dayMs }
        return end.timeIntervalSince(start) * 1000
    }

    /// A reset interval's length ("daily", "weekly", "monthly", "month", …); nil when unknown.
    public static func intervalMs(_ interval: String, resetsAt: Double) -> Double? {
        let text = interval.lowercased()
        if text.contains("month") { return monthMs(endingAt: resetsAt) }
        if text.contains("week") { return weekMs }
        if text.contains("day") || text.contains("daily") { return dayMs }
        return nil
    }

    /// The time a window's figures describe: the provider's `readAt`, never later
    /// than `now`. A `readAt` from before the window began can't be this window's
    /// (Grok's comes from its CLI snapshot, not the Bot reading): then `now`.
    public static func readingTime(readAt: Double, now: Double, resetsAt: Double, windowMs: Double) -> Double {
        guard readAt.isFinite, readAt > 0 else { return now }
        let at = min(readAt, now)
        return at < resetsAt - windowMs ? now : at
    }

    /// The share (0…1) of the window gone at `at`; nil without a length or reset time.
    public static func elapsed(resetsAt: Double, windowMs: Double, at: Double) -> Double? {
        guard resetsAt.isFinite, resetsAt > 0, windowMs.isFinite, windowMs > 0, at.isFinite else { return nil }
        return min(1, max(0, (at - (resetsAt - windowMs)) / windowMs))
    }

    /// Two reset times belong to the same window: within 2% of its length, at least a minute.
    public static func sameWindow(_ a: Double, _ b: Double, windowMs: Double) -> Bool {
        abs(a - b) <= max(60_000, windowMs * 0.02)
    }

    /// pace % for `used` % at `elapsed` (0…1): used % ÷ elapsed %, capped at 9999.
    public static func pacePercent(used: Double, elapsed: Double) -> Double {
        min(9999, max(0, used) / max(minElapsed, elapsed))
    }

    /// The pace color of one meter window (see the rules at the top of the file).
    /// `capped`: the percent is of a hard limit, so 100% means out (false for
    /// OpenRouter's month against its average, which may pass 100).
    public static func evaluate(provider: ProviderID, key: String, percent: Double, resetsAt: Double,
                                windowMs: Double, limited: Bool, capped: Bool = true,
                                readAt: Double, pace: Pace) -> PaceResult {
        if limited || (capped && percent >= 100) { return PaceResult(state: .critical) }
        let at = readingTime(readAt: readAt, now: pace.now, resetsAt: resetsAt, windowMs: windowMs)
        guard pace.now < resetsAt,
              var elapsed = elapsed(resetsAt: resetsAt, windowMs: windowMs, at: at) else {
            return PaceResult(state: .normal)
        }
        var used = percent.isFinite ? percent : 0
        var locked = false
        if elapsed >= pace.rule.lockStart,
           let lock = pace.locks.find(provider, key: key, resetsAt: resetsAt, windowMs: windowMs) {
            used = lock.percent
            elapsed = lock.elapsed
            locked = true
        }
        if used < pace.rule.ignoreUsage { return PaceResult(state: .normal) }
        let p = pacePercent(used: used, elapsed: elapsed)
        let state: MeterState = p >= pace.rule.critical ? .critical : (p >= pace.rule.warn ? .warning : .normal)
        return PaceResult(state: state, pace: p, locked: locked)
    }
}
