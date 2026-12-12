import Foundation
import AgenticCore

/// Dynamic thresholds (`Logic/Pace.swift`): pace = used ÷ elapsed, the usage
/// gate at the start, the lock over a window's last stretch, and the plumbing
/// through `Meters`, `Summary` and the cache. Fixed clock throughout.
enum PaceTests {
    static func run(_ t: TestRun) async {
        t.suite("Pace")
        lengths(t)
        evaluate(t)
        locks(t)
        meters(t)
        cache(t)
    }

    static let week = PaceMath.weekMs
    /// A week window ending on 1 Dec 2026, 00:00 UTC.
    static let resets = LogicTests.utc(2026, 12, 1)
    /// `fraction` of that week gone.
    static func at(_ fraction: Double) -> Double { resets - week + fraction * week }

    static func eval(_ percent: Double, elapsed: Double, rule: PaceRule = PaceRule(), locks: PaceLocks = .empty,
                     limited: Bool = false, capped: Bool = true, windowMs: Double = week,
                     resetsAt: Double = resets, readAt: Double? = nil, now: Double? = nil) -> PaceResult {
        let n = now ?? at(elapsed)
        return PaceMath.evaluate(provider: .claude, key: "weekly", percent: percent, resetsAt: resetsAt,
                                 windowMs: windowMs, limited: limited, capped: capped,
                                 readAt: readAt ?? n, pace: Pace(rule: rule, now: n, locks: locks))
    }

    static func lengths(_ t: TestRun) {
        let rule = PaceRule()
        t.equal([rule.warn, rule.critical, rule.ignoreUsage, rule.lockTime], [100, 150, 15, 15], "defaults")
        t.near(rule.lockStart, 0.85, 1e-9, "lock from 85% of the time")
        let odd = PaceRule(warn: .nan, critical: -5, ignoreUsage: 500, lockTime: 200)
        t.equal([odd.warn, odd.critical, odd.ignoreUsage, odd.lockTime], [100, 1, 99, 90], "rule clamped")

        t.equal(PaceMath.sessionMs, 5 * 3_600_000)
        t.equal(PaceMath.monthMs(endingAt: LogicTests.utc(2026, 12, 1)), 30 * PaceMath.dayMs, "November")
        t.equal(PaceMath.monthMs(endingAt: LogicTests.utc(2027, 3, 1)), 28 * PaceMath.dayMs, "February 2027")
        t.equal(PaceMath.monthMs(endingAt: LogicTests.utc(2027, 1, 15, 6)), 31 * PaceMath.dayMs, "mid-month reset")
        t.equal(PaceMath.monthMs(endingAt: 0), 30 * PaceMath.dayMs, "unknown reset: 30 days")
        t.equal(PaceMath.intervalMs("monthly", resetsAt: LogicTests.utc(2026, 12, 1)), 30 * PaceMath.dayMs)
        t.equal(PaceMath.intervalMs("Weekly", resetsAt: 0), PaceMath.weekMs)
        t.equal(PaceMath.intervalMs("daily", resetsAt: 0), PaceMath.dayMs)
        t.equal(PaceMath.intervalMs("", resetsAt: 0), nil, "no interval")
        t.equal(PaceMath.intervalMs("lifetime", resetsAt: 0), nil)

        t.near(PaceMath.elapsed(resetsAt: resets, windowMs: week, at: at(0.25)) ?? -1, 0.25, 1e-9)
        t.equal(PaceMath.elapsed(resetsAt: resets, windowMs: week, at: resets - 2 * week), 0, "clamped at 0")
        t.equal(PaceMath.elapsed(resetsAt: resets, windowMs: week, at: resets + 1), 1, "clamped at 1")
        t.equal(PaceMath.elapsed(resetsAt: 0, windowMs: week, at: at(0.5)), nil, "no reset")
        t.equal(PaceMath.elapsed(resetsAt: resets, windowMs: 0, at: at(0.5)), nil, "no length")

        t.equal(Limit(key: "k", label: "k", short: "k", percent: 1, windowMs: -1).windowMs, nil, "negative length dropped")
        t.equal(Limit(key: "k", label: "k", short: "k", percent: 1, windowMs: .infinity).windowMs, nil)
        t.equal(Limit(key: "k", label: "k", short: "k", percent: 1, windowMs: 1000 * PaceMath.dayMs).windowMs, nil, "too long")
    }

    static func evaluate(_ t: TestRun) {
        // The worked examples: 40% two days into a week, 60% four hours into a 5-hour session.
        let weekly = eval(40, elapsed: 2.0 / 7)
        t.equal(weekly.state, .warning, "40% at 2 of 7 days")
        t.near(weekly.pace ?? 0, 140, 1e-6, "pace 140%")
        let session = PaceMath.evaluate(provider: .claude, key: "session", percent: 60, resetsAt: resets,
                                        windowMs: PaceMath.sessionMs, limited: false, readAt: resets - 3_600_000,
                                        pace: Pace(now: resets - 3_600_000))
        t.equal(session.state, .normal, "60% at 4 of 5 hours")
        t.near(session.pace ?? 0, 75, 1e-6)

        t.equal(eval(50, elapsed: 0.5).state, .warning, "exactly 100%: warning")
        t.equal(eval(49, elapsed: 0.5).state, .normal)
        t.equal(eval(75, elapsed: 0.5).state, .critical, "exactly 150%: critical")
        t.equal(eval(60, elapsed: 2.0 / 7).state, .critical, "210%")
        t.equal(eval(40, elapsed: 0.5, rule: PaceRule(warn: 70, critical: 90)).state, .warning, "custom thresholds")

        // Hard states first.
        t.equal(eval(5, elapsed: 0.5, limited: true).state, .critical, "limited is always critical")
        t.equal(eval(100, elapsed: 0.99).state, .critical, "a full window is critical")
        t.equal(eval(100, elapsed: 0.99).pace, nil)
        t.equal(eval(120, elapsed: 0.99, capped: false).state, .warning, "uncapped 120% at 99%: paced")

        // No timing → normal.
        t.equal(eval(90, elapsed: 0.1, windowMs: 0).state, .normal, "unknown length")
        t.equal(eval(90, elapsed: 0.1, resetsAt: 0, now: at(0.1)).state, .normal, "unknown reset")
        t.equal(eval(90, elapsed: 0.5, now: resets + 1).state, .normal, "the window has reset since")
        t.equal(eval(90, elapsed: 0.5, now: resets + 1).pace, nil)

        // The usage gate at the start.
        let early = eval(10, elapsed: 0.01)
        t.equal(early.state, .normal, "10% in the first hour: under the 15% gate")
        t.equal(early.pace, nil, "no pace shown under the gate")
        t.equal(eval(16, elapsed: 0.01).state, .critical, "past the gate early: a real burst")
        t.equal(eval(35, elapsed: 0.05, rule: PaceRule(ignoreUsage: 40)).state, .normal, "a 40% gate")
        t.equal(eval(1, elapsed: 0.0001, rule: PaceRule(ignoreUsage: 0)).state, .critical, "gate off: anything early is fast")
        t.equal(eval(0, elapsed: 0, rule: PaceRule(ignoreUsage: 0)).state, .normal, "nothing used is never fast")

        // The reading's own time: an hour-old 40% at 2/7 is judged at 2/7, not now.
        let old = eval(40, elapsed: 2.0 / 7, readAt: at(2.0 / 7), now: at(4.0 / 7))
        t.near(old.pace ?? 0, 140, 1e-6, "elapsed at readAt")
        t.equal(eval(40, elapsed: 0.5, readAt: at(0.9), now: at(0.5)).pace.map { ($0 * 1000).rounded() / 1000 }, 80,
                "a readAt in the future counts as now")

        // A readAt from before the window began (Grok's CLI snapshot vs. its Bot
        // window): not this window's reading, so judged now.
        let foreign = eval(40, elapsed: 0.5, readAt: resets - 2 * week, now: at(0.5))
        t.near(foreign.pace ?? 0, 80, 1e-6, "readAt before the window: now")
        t.equal(PaceMath.readingTime(readAt: at(0.2), now: at(0.5), resetsAt: resets, windowMs: week), at(0.2))
        t.equal(PaceMath.readingTime(readAt: 0, now: at(0.5), resetsAt: resets, windowMs: week), at(0.5))

        // A window's own reading time wins over the provider's (Grok Bot vs. its CLI snapshot).
        let grok = Provider(id: .grok, available: true, source: "test", limits: [
            Limit(key: "bot", label: "Grok Bot weekly", short: "bot", percent: 40, resetsAt: resets,
                  windowMs: week, readAt: at(4.0 / 7)),
        ], readAt: at(2.0 / 7))
        let bot = Meters.windowsFor(grok, pace: Pace(now: at(5.0 / 7)))[0]
        t.equal(bot.readAt, at(4.0 / 7))
        t.near(bot.pace ?? 0, 70, 1e-6, "40% judged at the Bot reading's 4/7, not the snapshot's 2/7")
        let botLock = PaceLocks.empty.updated(with: [grok], rule: PaceRule(), now: at(5.0 / 7))
        t.near(botLock.entries.first?.elapsed ?? 0, 4.0 / 7, 1e-9, "locks record the window's own time")

        // The lock: the last 15% of the time keeps the reading from before it.
        let pre = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets, percent: 40, elapsed: 0.8)])
        let held = eval(99, elapsed: 0.9, locks: pre)
        t.equal(held.state, .normal, "a final burst doesn't color: 40% at 80% held")
        t.near(held.pace ?? 0, 50, 1e-6)
        t.equal(held.locked, true)
        let hot = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets, percent: 96, elapsed: 0.8)])
        t.equal(eval(97, elapsed: 0.95, locks: hot).state, .warning, "nor clears: 96% at 80% held (120%)")
        t.equal(eval(100, elapsed: 0.95, locks: pre).state, .critical, "but a full window is still critical")
        t.equal(eval(60, elapsed: 0.95, locks: pre, limited: true).state, .critical, "and so is a limited one")
        t.equal(eval(99, elapsed: 0.84, locks: pre).locked, false, "before the lock point: live")
        t.equal(eval(99, elapsed: 0.9).locked, false, "no record: the live reading")
        t.equal(eval(99, elapsed: 0.9, rule: PaceRule(lockTime: 0), locks: pre).locked, false, "lock off")
        let jitter = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets - 90_000, percent: 40, elapsed: 0.8)])
        t.equal(eval(99, elapsed: 0.9, locks: jitter).locked, true, "a reset moved by 90 s is the same window")
        let lastWeek = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets - week, percent: 40, elapsed: 0.8)])
        t.equal(eval(99, elapsed: 0.9, locks: lastWeek).locked, false, "last week's lock doesn't apply")
        let otherKey = PaceLocks(entries: [PaceLock(provider: "codex", key: "weekly", resetsAt: resets, percent: 40, elapsed: 0.8)])
        t.equal(eval(99, elapsed: 0.9, locks: otherKey).locked, false, "another agent's lock doesn't apply")
        let lowLock = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets, percent: 10, elapsed: 0.8)])
        t.equal(eval(90, elapsed: 0.9, locks: lowLock).state, .normal, "the gate applies to the held reading")
    }

    static func provider(_ percent: Double, readAt: Double, key: String = "weekly", resetsAt: Double = resets,
                         stale: Bool = false) -> Provider {
        Provider(id: .claude, available: true, tier: "Max", source: "test",
                 limits: [Limit(key: key, label: "Weekly (7-day)", short: "7d", percent: percent,
                                resetsAt: resetsAt, stale: stale, windowMs: week)],
                 readAt: readAt)
    }

    static func locks(_ t: TestRun) {
        let rule = PaceRule()
        var l = PaceLocks.empty.updated(with: [provider(20, readAt: at(0.3))], rule: rule, now: at(0.3))
        t.equal(l.entries.count, 1, "recorded")
        l = l.updated(with: [provider(50, readAt: at(0.8))], rule: rule, now: at(0.8))
        t.equal(l.entries.first?.percent, 50, "each pre-lock reading replaces the last")
        t.near(l.entries.first?.elapsed ?? 0, 0.8, 1e-9)
        l = l.updated(with: [provider(95, readAt: at(0.9))], rule: rule, now: at(0.9))
        t.equal(l.entries.first?.percent, 50, "inside the lock period the record stays")
        t.equal(l.entries.count, 1)

        let late = PaceLocks.empty.updated(with: [provider(70, readAt: at(0.9))], rule: rule, now: at(0.9))
        t.equal(late.entries.first?.percent, 70, "first seen inside the lock period: locks at that reading")
        let later = late.updated(with: [provider(99, readAt: at(0.95))], rule: rule, now: at(0.95))
        t.equal(later.entries.first?.percent, 70, "and keeps it")

        let stale = PaceLocks.empty.updated(with: [provider(70, readAt: at(0.5), stale: true)], rule: rule, now: at(0.5))
        t.equal(stale.entries.count, 0, "stale readings are not recorded")
        let hidden = PaceLocks.empty.updated(with: [Provider(id: .claude, available: false)], rule: rule, now: at(0.5))
        t.equal(hidden.entries.count, 0)

        let next = l.updated(with: [provider(5, readAt: resets + 60_000, resetsAt: resets + week)], rule: rule,
                             now: resets + 60_000)
        t.equal(next.entries.map(\.resetsAt), [resets + week], "a window that reset is dropped; the new one recorded")

        let moved = l.updated(with: [provider(96, readAt: at(0.92), resetsAt: resets + 30_000)], rule: rule, now: at(0.92))
        t.equal(moved.entries.count, 1, "a jittered reset updates nothing and adds nothing")
        t.equal(moved.entries.first?.percent, 50)

        // Bounded and sanitized.
        let many = PaceLocks(entries: (0..<200).map {
            PaceLock(provider: "claude", key: "k\($0)", resetsAt: resets + Double($0), percent: 10, elapsed: 0.5)
        }).normalized(now: at(0.5))
        t.equal(many.entries.count, 96, "at most 96")
        let junk = PaceLocks(entries: [
            PaceLock(provider: "nobody", key: "weekly", resetsAt: resets, percent: 10, elapsed: 0.5),
            PaceLock(provider: "claude", key: "", resetsAt: resets, percent: 10, elapsed: 0.5),
            PaceLock(provider: "claude", key: "weekly", resetsAt: .nan, percent: 10, elapsed: 0.5),
            PaceLock(provider: "claude", key: "weekly", resetsAt: resets, percent: -4, elapsed: 7),
        ]).normalized(now: at(0.5))
        t.equal(junk.entries.count, 1, "unknown agents, empty keys, broken numbers dropped")
        t.equal(junk.entries.first?.percent, 0)
        t.equal(junk.entries.first?.elapsed, 1)
    }

    static func meters(_ t: TestRun) {
        let now = at(2.0 / 7)
        let p = Provider(id: .claude, available: true, tier: "Max", source: "test", limits: [
            Limit(key: "session", label: "Session (5-hour)", short: "5h", percent: 60, resetsAt: now + 3_600_000,
                  windowMs: PaceMath.sessionMs),
            Limit(key: "weekly", label: "Weekly (7-day)", short: "7d", percent: 40, resetsAt: resets, windowMs: week),
            Limit(key: "other", label: "Other", short: "o", percent: 95, resetsAt: resets),
        ], readAt: now)
        let pace = Pace(now: now)

        // Static: unchanged, the length still carried.
        let fixed = Meters.windowsFor(p)
        t.equal(fixed.map(\.state), [.normal, .normal, .critical], "static thresholds as before")
        t.equal(fixed.map(\.pace), [nil, nil, nil], "no pace in static mode")
        t.equal(fixed.map(\.windowMs), [PaceMath.sessionMs, week, 0])

        // Dynamic: every window by pace; the session (60% with 1 h left) is under pace.
        let dyn = Meters.windowsFor(p, pace: pace)
        t.equal(dyn.map(\.state), [.normal, .warning, .normal], "60% at 4 of 5 h, 40% at 2 of 7 d, no length")
        t.near(dyn[1].pace ?? 0, 140, 1e-6)
        t.equal(dyn[2].pace, nil, "no length: no pace")
        t.equal(Meters.providerColor(p, pace: pace), .warning)
        t.equal(Meters.isAlarming(p, pace: pace), false)
        t.equal(Meters.isAlarming(p), true, "the static view would alarm")
        t.equal(Meters.heroState([p]), .critical, "static hero: the top percent's threshold")
        t.equal(Meters.heroState([p], pace: pace), .normal, "dynamic hero: the top window's own color")

        // Captions and tooltips say why.
        t.check(Summary.windowCaption(dyn[1], now: now).contains("pace 140%"), "caption shows the pace")
        t.check(!Summary.windowCaption(fixed[1], now: now).contains("pace"), "not in static mode")
        var heldW = dyn[1]; heldW.paceLocked = true
        t.check(Summary.windowCaption(heldW, now: now).contains("pace 140% (held)"), "held pace")
        t.check(Summary.providerTooltip(p, now: now, pace: pace).contains("pace 140%"), "tooltip too")

        // OpenRouter key limit: $6 of $10 halfway through November.
        let mid = LogicTests.utc(2026, 11, 16)
        let or = Provider(id: .openrouter, available: true, source: "test",
                          money: Money(label: "key", limit: 10, spend: 6, resetInterval: "monthly",
                                       resetsAt: LogicTests.utc(2026, 12, 1)), readAt: mid)
        let orw = Meters.openrouterWindow(or, pace: Pace(now: mid))
        t.near(orw?.pace ?? 0, 120, 1e-6, "60% at half the month")
        t.equal(orw?.color, .warning)
        t.equal(orw?.windowMs, 30 * PaceMath.dayMs)
        t.equal(Meters.openrouterWindow(or)?.color, .normal, "static: 60% is under 70")

        // Budgets: paced over their month; no period → normal unless full.
        let b = Budget(label: "console", spend: 5, limit: 10, percent: 50, resetsAt: LogicTests.utc(2026, 12, 1),
                       windowMs: 30 * PaceMath.dayMs)
        let oc = Provider(id: .opencode, available: true, readAt: LogicTests.utc(2026, 11, 7))
        t.equal(Meters.budgetState(b, provider: oc, pace: Pace(now: LogicTests.utc(2026, 11, 7))), .critical, "50% in 6 of 30 days")
        t.equal(Meters.budgetState(b), .normal, "static: 50%")
        let bare = Budget(label: "x", spend: 9, limit: 10, percent: 90)
        t.equal(Meters.budgetState(bare, pace: Pace(now: mid)), .normal, "no period")
        t.equal(Meters.budgetState(Budget(label: "x", spend: 10, limit: 10, percent: 100), pace: Pace(now: mid)), .critical)
    }

    static func cache(_ t: TestRun) {
        let now = at(0.5)
        let locks = PaceLocks(entries: [PaceLock(provider: "claude", key: "weekly", resetsAt: resets, percent: 40, elapsed: 0.4)])
        let budget = Budget(label: "console", spend: 1, limit: 10, percent: 10, resetsAt: resets, windowMs: week)
        var p = provider(40, readAt: now)
        p.budgets = [budget]
        let doc = UsageCache(providers: [p], attemptedAt: now, paceLocks: locks).serialize()
        guard let back = UsageCache.parse(doc, now: now) else { t.check(false, "cache parses"); return }
        t.equal(back.paceLocks, locks, "locks round-trip")
        t.equal(back.providers.first?.limits.first?.windowMs, week, "window length round-trips")
        let botBack = UsageCache.parse(UsageCache(providers: [Provider(id: .grok, available: true, limits: [
            Limit(key: "bot", label: "b", short: "b", percent: 1, readAt: now)])]).serialize(), now: now)
        t.equal(botBack?.providers.first?.limits.first?.readAt, now, "a window's own reading time round-trips")
        t.equal(back.providers.first?.budgets.first?.windowMs, week)
        t.equal(back.providers.first?.budgets.first?.resetsAt, resets)
        t.equal(UsageCache.parse(doc, now: resets + 1)?.paceLocks.entries.count, 0, "expired locks dropped on read")

        // Caches written before this feature: no windowMs, no paceLocks.
        let old = #"{"version":1,"fetchedAt":1,"attemptedAt":1,"failures":0,"error":"","history":{},"# +
            #""data":{"providers":[{"id":"claude","name":"Claude","available":true,"tier":"","status":"","hint":"","# +
            #""error":"","source":"x","limits":[{"key":"weekly","label":"W","short":"7d","percent":5,"resetsAt":0,"# +
            #""limited":false,"stale":false}],"activity":{"period":"today","prompts":0,"tokens":0},"budgets":[],"readAt":0}]}}"#
        let parsed = UsageCache.parse(old, now: now)
        t.equal(parsed?.providers.count, 1, "an older cache still loads")
        t.equal(parsed?.providers.first?.limits.first?.windowMs, nil)
        t.equal(parsed?.paceLocks, .empty)
        let broken = UsageCache.parse(old.replacingOccurrences(of: #""history":{}"#,
            with: #""history":{},"paceLocks":{"entries":[{"provider":"claude"},{"provider":"claude","key":"weekly","resetsAt":"# +
                  "\(resets)" + #","percent":40,"elapsed":0.4}]}"#), now: now)
        t.equal(broken?.paceLocks.entries.count, 1, "a broken lock is dropped, not the list")
    }
}
