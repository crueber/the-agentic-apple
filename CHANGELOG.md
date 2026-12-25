# Changelog

## 1.4.4 — 2026-12-25

- **Grok Bot 1.15's cache format.** Current Grok Bot builds save their usage
  reading as a digest-framed `*.kblob` file (a JSON key line, then the value)
  instead of a plain `*.blob`. The app now reads both, accepting only the
  weekly-usage entry; before, a current Grok Bot was invisible and an old CLI
  weekly window stayed on as stale.
- A Grok Bot reading now replaces an ended Grok CLI window even after the Bot's
  24-hour cache has expired, as long as the Bot's week is still running or its
  reading is the newer one, instead of bringing the old window back beside it.
- On Grok unified billing, a Grok Bot reading whose cache has expired but whose
  week is still running stays merged into the plan's bar, instead of coming
  back as a second bar.

## 1.4.3 — 2026-12-22

- **Grok's unified billing.** A unified-billing Grok account counts usage
  against a monthly included quota, which the app now reads from Grok's billing
  service (`GET /v1/billing`) beside the credits window. An account with only
  that quota shows one **Monthly limit**; a grandfathered weekly plan keeps its
  **Weekly limit**; an account with both shows both. A new unified account with
  no monthly quota yet keeps its weekly window at 0%.
- A fresh Grok Bot reading replaces a Grok CLI window whose period has already
  ended, instead of showing a stale *Weekly limit* beside it. A Grok Bot
  reading without an included allowance no longer shows a meter.
- **One Grok bar on unified billing.** Grok Bot and the Grok CLI share one
  allowance on unified billing, so the panel no longer shows the same usage
  twice (*Weekly limit* and *Grok Bot weekly*). The two merge into the plan's
  window, using the fresher figure; a Bot allowance with its own reset keeps
  its own bar.

## 1.4.2 — 2026-12-14

- **Codex and ChatGPT share one allowance.** Since December 2026, OpenAI
  counts ChatGPT and Codex use against the same limits on Plus, Pro and
  Business. On those plans the Codex row now reads *Plus · shared with
  ChatGPT*, and a weekly-only plan (Pro, Business Premium) shows just its weekly
  meter, from either the direct read or the app-server.
- Codex windows are named by their length, as Codex's own `/status` names
  them: a 30-day window (seen on a Free account) is **Monthly** instead of *720h window*, and
  daily and annual windows get their own names.
- Codex recognizes more plans: the Enterprise variants `hc_consumption`, `law`
  and `finserv`, and Academic Researchers (`sci`, `sci_plus`).
- **No more percentage in the panel header.** The badge beside the refresh
  button showed the single highest window across every agent, which read like
  an overall total: one full window made it say 100%. Each agent's own
  percentage is still beside its name.

## 1.4.1 — 2026-12-13

- **Color by pace is now the default.** Windows are colored by their pace
  unless you chose otherwise: if you picked **How full they are** in
  **Settings → Thresholds**, that choice stays. Pace is listed first there.
- A social preview card for links to the project (1200 × 630): the icon, the
  name and the menu bar with its panel. `--render-preview` writes it as
  `social-preview.png`; the website and the README use it.
- The website is rewritten for 1.4: what the app does for you first (pace
  coloring shown on the same panel colored both ways, the features, install,
  privacy), then a section for developers (command line, building, how each
  agent is read). `--render-preview` also draws those two panels
  (`panel-full-*`, `panel-pace-*`) from invented readings whose countdowns and
  pace agree.

## 1.4.0 — 2026-12-11

- **Dynamic thresholds.** **Settings → Thresholds** can now color every
  window by its pace instead of how full it is: the share used divided by the
  share of the window's time gone. A window turns orange at a pace of 100%
  (on course to run out exactly at its reset) and red at 150%; both are
  adjustable. Nothing is colored until 15% of a window is used, and over the
  last 15% of its time the color holds at the reading from before that point,
  so spending what's left at the end doesn't light it up. Both shares are
  adjustable too. It's all or nothing: either every window is colored by
  pace or none is.
- Every limit now carries its window's length (`windowMs` in `--json`), and
  the panel caption shows the pace in dynamic mode.
- The Settings window fits each tab's content instead of a fixed size, and the
  Agents list shows every agent without scrolling.
- The Settings gear moved from the panel's footer to its header, next to the
  refresh button.
- American English spelling throughout the app and its documentation.
- **A new app icon: an apple made of four usage meters.** It is now the one
  mark everywhere: the app bundle and disk image, the panel header and the
  About pane (where the robot carried over from Agent Meters used to be), the
  dimmed glyph in the menu bar when every agent is hidden, and the website's
  favicon, header and panel mock-up. `Resources/AppIcon.svg` is its source;
  `swift scripts/make-icon.swift` builds the icns and the PNGs from it.

## 1.3.1 — 2026-12-02

- **Keep the bar at the left end of the menu bar.** A new setting, off by
  default (**Settings → General → Keep at the left end of the menu bar**).
  macOS puts each new menu bar item left of the others, so an app that starts
  later pushes this one right. With the setting on, the app moves its item back
  to the left end, a few seconds after an app launches or within about 30
  seconds.
- Self-tests no longer treat an Antigravity.app in this Mac's /Applications
  as installed.

## 1.3.0 — 2026-12-01

- **Codex, Grok and OpenCode now ask their services directly.** Reading local
  data kept breaking: CLI upgrades, a background service that raised privacy
  prompts in this app's name, a missing log line. Each now makes the same
  usage request the agent itself makes, with the sign-in it already saved, and
  only falls back to the old local path when that can't be used:
  - **Codex:** `chatgpt.com/backend-api/wham/usage` with the ChatGPT sign-in in
    `~/.codex/auth.json`; no `codex app-server` on a normal refresh.
  - **Grok:** `cli-chat-proxy.grok.com/v1/billing?format=credits` with the
    sign-in in `~/.grok/auth.json`; the billing log line is the fallback.
  - **OpenCode:** `opencode.ai/zen/go/v1/usage` and the Console budgets with
    the sign-in in `opencode.db`; no `opencode` process on a normal refresh.
  The rows, labels and plan are identical on both paths.
- **Antigravity can stay live when it is closed.** When its saved sign-in has
  lapsed but is renewable, the app runs `agy -p /usage --output-format json`
  (at most once every 10 minutes), a client command that uses no model turn,
  then reads the sign-in again in case `agy` renewed it. A missing or refused
  sign-in never starts `agy`. A disabled quota bucket now counts as used up
  rather than free.
- **Sign-ins are still never renewed.** Codex, Claude, Grok and OpenCode use
  each renewal token only once, so renewing one here would sign the agent out.
  An expired sign-in skips the direct request, and the agent's own tool (which
  renews itself) or the last numbers, marked stale, take over.
- **A token can only reach its own service.** Every request that carries a key
  or token is checked against a fixed list of hosts and refused otherwise, so
  a server address read from a file can never receive one.

## 1.2.4 — 2026-12-01

- **Antigravity limits while the CLI is in use.** Antigravity CLI 1.5.x no
  longer runs a separate `language_server_macos` process, and its built-in
  server needs a token this app cannot read, so Antigravity showed
  *Antigravity language server is not running* even mid-session. The
  read-only fallback now also reads the CLI's own sign-in file,
  `~/.gemini/antigravity-cli/antigravity-oauth-token`, alongside the Keychain
  item and `oauth_creds.json` (the later expiry wins). Session (5-hour) and
  Weekly (7-day) limits show while `agy` runs and for up to an hour after; the
  token is never refreshed, so after that the last numbers stay, marked
  *Limits paused*, until the CLI runs again.

## 1.2.3 — 2026-11-30

- **No more "The Agentic Apple would like to access data from other apps".**
  The OpenCode collector's `opencode api` call auto-started OpenCode's
  long-lived background service as a child of this app, so macOS held The
  Agentic Apple responsible for everything OpenCode later ran (`rg`, `git`,
  `cargo`, shell commands) and raised its privacy prompts in this app's name.
  OpenCode is now read with `opencode api --standalone` (a private server that
  exits with the request) and the shared service is used only when it is
  already running, never started. As a backstop, every process the collectors
  start now disclaims macOS privacy responsibility, so nothing they leave
  behind is attributed to this app. If an OpenCode service started by an
  earlier version is still running, restart it once
  (`opencode service restart`) to drop the old attribution.

## 1.2.2 — 2026-11-28

- **No empty `0%` Grok placeholder.** When only Grok Bot is present (without a
  Grok CLI billing log), Grok now shows **Grok Bot weekly** alone instead of
  fabricating a `0%` **Weekly limit** row. Once the Grok CLI writes a billing
  snapshot, **Weekly limit** appears beside it with its real percentage and
  reset time.
- **Manual refresh is never blocked by automatic polls.** Clicking **Refresh**
  (or pressing `R`) now tracks its 30-second cooldown separately from
  background polls, so an automatic refresh that just ran can no longer
  silently swallow a manual click. During the 30-second manual cooldown, the
  Refresh button and **Refresh Now** menu item visibly disable with a tooltip.

## 1.2.1 — 2026-11-27

- **Antigravity Session & Weekly limits.** Send a versioned `User-Agent`
  (`antigravity/acp/2.0.0`) to `v1internal:retrieveUserQuotaSummary` so Google
  returns the primary **Gemini Models** quota group instead of dropping it and
  returning only third-party (`Claude & GPT`) buckets; also read `bucketId` on
  returned buckets.
- Map Antigravity's primary 5-hour and weekly buckets to **Session (5-hour)**
  (`5h`) and **Weekly (7-day)** (`7d`), and omit untouched 0% third-party
  (`Claude & GPT`) buckets when the primary limits are present.

## 1.2.0 — 2026-11-27

- **Antigravity support.** Added Google Antigravity (CLI, Desktop App and IDE)
  with its own monochrome arch mark, menu bar meters, panel section and
  **Settings → Advanced → Antigravity home** override (`antigravityHome` /
  `ANTIGRAVITY_HOME`):
  - prefers a running local Antigravity `language_server_macos*` over loopback
    (`127.0.0.1`) Connect-RPC (`GetUserStatus`, `RetrieveUserQuotaSummary`,
    `GetCommandModelConfigs`), locating listening TCP ports directly via
    Darwin's socket-only `libproc` API without `lsof` or folder access;
  - falls back read-only when installed and not running to the macOS Keychain
    item `gemini` / `antigravity` (via `/usr/bin/security`, unwrapping
    `go-keyring-base64:` and hex blobs) or local `oauth_creds.json` against
    `daily-cloudcode-pa.googleapis.com`; tokens are never refreshed, cached or
    logged.
- **Hidden agents leave the dropdown panel too.** Switching an agent off in the
  panel or in **Settings → Agents** now hides it from both the menu bar and the
  main dropdown panel to save space; re-enable any hidden agent from
  **Settings → Agents**. If every detected agent is switched off, the panel
  offers a direct **Open Settings…** button.

## 1.1.1 — 2026-11-19

- **OpenRouter key with a daily limit** now reads that day's spend
  (`usage_daily`) instead of the month's.
- **OpenRouter history only moves on a clean read.** A failed or partial
  OpenRouter read (whose numbers are filled in from the last good one) no
  longer advances the month-by-month history, so last month's spend can't be
  recorded against a new month.
- **OpenRouter history is kept per scope.** Switching between one key and the
  management key (account-wide), or to another key, starts a new history, so
  one key's spend never becomes the account's average. Histories from 1.1.0
  carry on under whichever mode reads next.

## 1.1.0 — 2026-11-19

- **OpenRouter account-wide with a management key.** Paste an OpenRouter
  management key (from openrouter.ai/settings/management-keys) into
  **Settings → Advanced → OpenRouter** and OpenRouter covers every key on the
  account, not just one inference key:
  - **All keys · this month** — every key's monthly spend as a meter against
    the average of the last N calendar months (*$49.93 of $61.20 avg
    (Sep–Oct)*), from OpenRouter's analytics (queried at most once a month),
    else from the months the app has observed; yellow and the real percent
    when over. **Usage meter** (on/off) and **Average of the last N months**
    (1–12, default 2) sit next to the key in Settings; off means no meter and
    no analytics request;
  - **Credits** — the credits left (*$20.81 left*), with no lifetime totals;
  - the top N keys by spend this month (**Show the top N keys**, default 3,
    0–12): a meter against the key's limit with its reset, or
    *$X.XX this month* for a key without a limit. Unused keys are left out.

  The menu bar shows the credits left (`$20.81`) beside the mark — or this
  month's spend when credits aren't available — and that one monthly meter. **Save** verifies the
  key (*Verified · N keys*, or why not); **Remove** returns to the per-key
  view. `OPENROUTER_MANAGEMENT_KEY` from your login shell works too.
- **Stored only in the Keychain.** The management key lives in your login
  Keychain (`com.crueber.agentic-apple.openrouter-management-key`), never in
  settings, the cache, logs or CLI output, and is never shown again after
  saving. The item is created by `/usr/bin/security` (key on stdin), so reading
  it never prompts, and it is read once per launch. **If you tested an early
  1.1.0 build and macOS keeps asking for the key, click Remove, then Save the
  key once.** A failing management key is reported (for example *Management key
  expired or invalid*) and the last numbers are kept; the app does not quietly
  fall back to the inference key.
- Without a management key, OpenRouter behaves exactly as before.

## 1.0.2 — 2026-11-18

- **Grok shows both meters.** With only Grok Bot in use, Grok now shows the
  plan's **Weekly limit** meter (empty, since only the Grok CLI reports it)
  beside **Grok Bot weekly**, instead of the Bot meter alone.
- **Reliable relaunch after an update.** The updated app is now started
  directly through LaunchServices as a new instance, which waits for the old
  copy to quit before taking over; the shell helper is only a fallback. 1.0.1
  could install an update and then not come back.
- **Update log.** The updater records each step in
  `~/Library/Logs/The Agentic Apple/update.log`, so a failed update or relaunch
  can be diagnosed.

> Updating **from 1.0.1** to 1.0.2 still uses 1.0.1's relaunch, so if the app
> does not come back after this one update, open it once; later updates use the
> new relaunch.

## 1.0.1 — 2026-11-18

- **Grok Bot without the Grok CLI.** Grok now appears when only the Grok Bot
  desktop app is in use: its cached weekly allowance is shown with the plan
  label from the Bot's own reading. Before, the Grok Bot meter was only read
  when a Grok CLI snapshot existed, so Bot-only users saw no Grok at all.
- Grok Bot's macOS cache location
  (`~/Library/Application Support/Grok Bot/sand-client-persistence`) is now
  confirmed against a real install.

## 1.0.0 — 2026-11-17

General availability.

The Agentic Apple is now considered stable: the meters, the panel, settings,
launch at login and signed automatic updates make up the supported 1.x feature
set, and the settings keys, CLI flags (`--text`, `--json`) and cache locations
are stable across 1.x releases.

- First release delivered by the app's own updater: installed copies of 0.2.0
  update themselves to 1.0.0.
- Releases build on GitHub's `macos-latest` runners.

> **Coming from 0.1.0?** Install 1.0.0 by hand once (0.1.0 has no updater);
> later releases arrive on their own.

## 0.2.0 — 2026-11-17

Signed automatic updates.

> **Coming from 0.1.0?** 0.1.0 has no updater. Install 0.2.0 by hand once
> (download the DMG and drag it over the old copy, or `git pull &&
> scripts/install.sh`); every later release then arrives on its own.

- **Automatic updates from GitHub Releases.** The app checks for a new release
  about 2 minutes after launch and then every 6 hours. A newer version is
  downloaded, verified and installed, and the app relaunches into it.
- **Every update is verified before it is installed:**
  - the disk image must carry an Ed25519 signature (`.dmg.sig`) from a key
    listed in the app itself (`UpdateKeys.swift`); there is no way to add a
    key or change the feed at run time;
  - the app inside the image must have the same bundle ID
    (`com.crueber.agentic-apple`) and a strictly newer version than the
    running copy, so an older signed release cannot be replayed.
- **Installs only where it is safe:** the updater replaces an installed copy in
  a writable Applications folder (`/Applications` or `~/Applications`). A copy
  run from the disk image, from `dist/`, through `swift run` or the CLI is
  never touched.
- **Swap with rollback:** the new app is staged beside the old one, the old
  one is moved aside as a backup, and if anything fails the backup is put
  back. The app then relaunches, and the new version removes the backup.
- Downloads are HTTPS only from `github.com` / `*.githubusercontent.com`
  (other redirects are refused) and capped at 64 MB for the disk image.
- **Install updates automatically** setting (`autoUpdate`, on by default).
  When it is off, nothing is checked in the background; **Check for
  Updates…** in the menu still checks by hand.
- Releases are now signed in CI (`scripts/sign-update.swift`) and the
  signature is verified against the committed trusted keys before anything is
  published; the DMG and its `.sig` are uploaded together.
- `scripts/generate-update-key.sh` sets up the signing key once.

## 0.1.0 — 2026-11-17

First release: a native macOS port of the Omarchy plugin
[Agent Meters](https://github.com/crueber/omarchy-plugin-agent-meters) 1.1.1.

- One menu bar item for OpenRouter, OpenCode, Grok, Codex and Claude, each
  with its own monochrome mark and up to three limit meters. Three bar styles:
  meters, short percentages, or marks only.
- Automatic selection: an agent appears only when it has a plan, a key or
  usage on this Mac.
- A panel with every limit window, reset countdowns, local activity,
  OpenRouter credits and previous-cycle comparison, and OpenCode Console
  budgets; per-agent show switches and drag-to-reorder.
- All five sources are native Swift; no Node and no Omarchy collectors:
  - **Claude** reads Claude Code's OAuth sign-in read-only (Keychain via
    `/usr/bin/security`, or `~/.claude/.credentials.json`) and calls Anthropic's
    usage endpoint, ported from Omarchy's Claude collector. Session, weekly and
    model-scoped windows (such as Fable weekly). An expired sign-in shows
    *Sign-in expired* or *Limits paused* and keeps the last numbers, marked
    stale. Today's prompts and tokens come from an incremental scan of Claude
    Code's transcripts.
  - **Codex** talks JSON-RPC to a short-lived `codex app-server`, ported from
    Omarchy's Codex collector, including mise-aware binary discovery, plan
    names, code-review and model-scoped windows, and a Business seat's spend
    cap.
  - **OpenCode** uses `opencode api` (with a `--standalone` retry) and reads
    today's activity from its SQLite store read-only.
  - **OpenRouter** keeps the plugin's key lookup, key-limit and dollar modes,
    and six-hour previous-cycle rule.
  - **Grok** reads the billing snapshot and session ledgers under `~/.grok` and
    Grok Bot's cache (macOS Application Support path first). Ported and
    fixture-tested; not yet verified against a live Grok install on macOS.
- Refresh every 5 minutes by default (1 minute to 1 hour), manual refresh at
  most every 30 seconds, back-off from 1 to 10 minutes, refresh on wake. The
  last result is cached and painted at launch; one failing agent keeps its
  last good numbers.
- Login-shell `PATH` discovery for tools installed with Homebrew, mise, npm,
  bun or cargo, with per-tool overrides in Settings.
- Settings window (General, Agents, Thresholds, Advanced, About) over the same
  keys as the Omarchy plugin, in the defaults domain
  `com.crueber.agentic-apple`. Launch at login through `SMAppService`: an
  installed copy turns it on at its first launch and re-registers itself if
  macOS loses the registration, so the app survives restarts; switching it
  off is remembered.
- Command-line modes on the app's executable: `--text`, `--json`,
  `--render-preview <dir>`, `--version`, `--help`; `--fixture` for invented
  data.
- An installable disk image (`scripts/make-dmg.sh`): the app plus an
  Applications shortcut, attached to each GitHub release by the release
  workflow.
- `scripts/install.sh`, `scripts/uninstall.sh`, `scripts/build-app.sh` and
  `scripts/test.sh`: builds with the Command Line Tools alone, ad-hoc signed.
- Offline self-test executable with synthetic fixtures for every agent, run in
  CI on macOS along with the app bundle build.
- README, SECURITY.md, AGENTS.md and a GitHub Pages site; every image is
  composed from invented data.
