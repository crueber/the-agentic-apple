<p align="center">
  <a href="https://crueber.github.io/the-agentic-apple/">
    <img src="docs/images/social-preview.png" width="1200" alt="The Agentic Apple: every AI agent's limits, one glance away in your menu bar. The app icon, an apple made of four meters, beside the menu bar and the open panel.">
  </a>
</p>

One macOS menu bar item for every AI agent this Mac actually uses.
**OpenRouter, OpenCode, Grok, Codex, Claude and Antigravity** each keep their own mark and
their own limit meters; an agent you have no plan, key or usage for simply
stays out of the bar. That is also the default bar order.

[![CI](https://github.com/crueber/the-agentic-apple/actions/workflows/ci.yml/badge.svg)](https://github.com/crueber/the-agentic-apple/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black.svg?logo=apple)](#requirements)
[![Sponsor](https://img.shields.io/github/sponsors/crueber?label=Sponsor&logo=GitHub-Sponsors&color=ea4aaa)](https://github.com/sponsors/crueber)

**Website:** <https://crueber.github.io/the-agentic-apple/>

All images in this repository are composed from invented data: no real key,
account, workspace, spend, credits or usage figure is shown.

The Agentic Apple is a native Swift port of the Omarchy plugin
[Agent Meters](https://github.com/crueber/omarchy-plugin-agent-meters): the same
agents, the same rules and the same panel, rebuilt for the macOS menu bar with
no Node, no Omarchy and no daemon of its own.

## Contents

- [What you get](#what-you-get)
- [Automatic selection](#automatic-selection)
- [Order, switches and dragging](#order-switches-and-dragging)
- [Each agent in detail](#each-agent-in-detail)
- [How it fetches](#how-it-fetches)
- [Colors and thresholds](#colors-and-thresholds)
- [Install](#install)
- [Use](#use)
- [Updates](#updates)
- [Settings](#settings)
- [Privacy and security](#privacy-and-security)
- [Known limitations](#known-limitations)
- [Troubleshooting](#troubleshooting)
- [Remove](#remove)
- [Development](#development)
- [Credits](#credits)
- [License and trademarks](#license-and-trademarks)

## What you get

| Agent | Menu bar | Panel rows |
| --- | --- | --- |
| **OpenRouter** | OpenRouter mark + meter, or dollars | This cycle's spend against the key's own limit (or the previous cycle), account credits, reset; with a [management key](#management-key-account-wide), the credits left in the bar, this month's spend across every key and the keys used most |
| **OpenCode** | OpenCode mark + up to three meters | 5-hour session, weekly, monthly, Console budgets, today's activity |
| **Grok** | Grok mark + plan and Grok Bot meters | Weekly or monthly plan limit (only the windows the account has; both on a unified-billing account that carries both), Grok Bot's separate weekly allowance, this week's local activity |
| **Codex** | Codex mark + up to three meters | Session, weekly (shared with ChatGPT on Plus, Pro and Business), monthly, code review, model-scoped allowances, a Business seat's spend cap |
| **Claude** | Anthropic asterisk + up to three meters | Session (5-hour), weekly (7-day), model-scoped allowances (e.g. Fable weekly), today's activity |
| **Antigravity** | Antigravity mark + up to three meters | Session (5-hour) and Weekly (7-day) limits (plus shared Claude & GPT buckets when used), or per-pool model quotas |

Every agent gets:

- its mark drawn as a monochrome vector that follows the menu bar's own
  color, light or dark, and stays crisp at menu bar size;
- one meter per limit window (the bar draws the first three), colored by that
  window's own state;
- a panel section with percentages, meters, reset countdowns and captions;
- an optional local-activity line (today, or this week for Grok);
- a show switch and a drag handle.

The agent marks are deliberately **not** tinted by state. When something is at
its limit, the meter and the percentage turn critical; the mark stays in the
menu bar color beside its neighbors.

Three bar styles are available: **Meters** (mark plus up to three tiny stacked
meters, the default), **Percentages** (mark plus `5h 18% · 7d 62%`) and
**Marks only**.

## Automatic selection

Every refresh runs all six sources concurrently and reports what each agent's
own source says. The bar only draws the agents that pass:

- **OpenRouter** — appears when a key is found in `OPENROUTER_API_KEY`, an
  explicit auth file (the **OpenCode auth file** setting or
  `OPENROUTER_AUTH_FILE`), OpenCode's `auth.json`, or OpenCode 2's credential
  store (`opencode auth export`), or when an OpenRouter [management
  key](#management-key-account-wide) is saved in Settings (or in
  `OPENROUTER_MANAGEMENT_KEY`). Keys are never cached.
- **OpenCode** — appears when OpenCode's service (asked directly with
  OpenCode's saved sign-in, else through the installed `opencode`) reports a Go
  allowance.
- **Grok** — appears when Grok's service (asked directly with the CLI's saved
  sign-in) or its local billing snapshot has a weekly or monthly reading, or
  when the Grok Bot desktop app has cached its weekly allowance (Grok Bot alone
  is enough — no Grok CLI needed).
- **Codex** — appears when the Codex CLI is signed in to a plan with rate
  limits. An API-key sign-in has no plan limits and stays out of the bar.
  Since December 2026, Plus, Pro and Business share one allowance between
  ChatGPT and Codex, so on those plans the meters count ChatGPT use too and
  the plan reads *Plus · shared with ChatGPT*.
- **Claude** — appears when Claude Code has a plan or limits. An expired
  sign-in still appears, labeled *Sign-in expired*, with a hint to run
  `claude auth login`.
- **Antigravity** — appears when a running Antigravity language server (CLI,
  Desktop App or IDE) reports a plan or quota, or when the read-only OAuth
  fallback or `agy -p /usage` returns a plan or quota.

An agent with no plan, no key and no usage is left out rather than shown as an
empty shell. Detection is per Mac: copy the app to another computer and it
shows that computer's agents.

> **Environment variables and GUI apps.** An app launched from Finder, Spotlight
> or at login does not inherit the variables your shell's startup files export.
> So once per launch The Agentic Apple asks your login shell (`$SHELL -l -i`)
> for its `PATH` and for these variables only: `OPENROUTER_API_KEY`,
> `OPENROUTER_AUTH_FILE`, `OPENROUTER_MANAGEMENT_KEY`, `CODEX_HOME`, `CODEX_ACCESS_TOKEN`,
> `CLAUDE_CONFIG_DIR`, `XDG_DATA_HOME`, `XDG_CONFIG_HOME`, `MISE_DATA_DIR`,
> `GROK_HOME`, `GROK_BOT_HOME` and `ANTIGRAVITY_HOME`. Set in `~/.zshrc` (or your shell's
> equivalent), they reach the menu bar app as well as `agentic-apple --text`.
> Nothing else from the shell is kept. A value changed in your startup files
> takes effect at the app's next launch. If the shell does not answer in time,
> the app carries on with its own environment and the well-known tool
> directories.

## Order, switches and dragging

- **Default order:** OpenRouter, OpenCode, Grok, Codex, Claude, Antigravity. A saved
  `providerOrder` wins; agents missing from it are appended in the default
  order, so a newly supported agent appears without a settings edit.
- **Drag to reorder:** grab an agent section by its `⠿` grip and drop it where
  you want it. A ghost follows the pointer, an accent line shows the insertion
  point, and the menu bar follows immediately. The **Agents** settings pane
  offers the same list with drag handles and a **Reset Order** button.
- **Show switches:** every section has a switch, on by default. Turning one off
  hides the agent from both the menu bar and the dropdown panel so there is room
  for the rest; turn it back on in **Settings → Agents**. The panel header
  counts hidden agents, and an all-hidden bar shows the app's dimmed apple glyph
  whose tooltip points to Settings.
- The panel, the Settings window and `defaults` all write the same keys
  (`providerOrder`, `show<Agent>`), so they never drift.

## Each agent in detail

### OpenRouter

OpenRouter has no subscription. The app asks OpenRouter for the key's own
budget with `GET https://openrouter.ai/api/v1/key`; the key is used only in an
HTTPS `Authorization` header. Account credits come from
`GET https://openrouter.ai/api/v1/credits` when OpenRouter reports them.

Key lookup, first match wins:

1. `OPENROUTER_API_KEY` (see the note on [environment
   variables](#automatic-selection));
2. the **OpenCode auth file** setting, else `OPENROUTER_AUTH_FILE` — only that
   file is read;
3. `$XDG_DATA_HOME/opencode/auth.json`, then `~/.local/share/opencode/auth.json`
   (an `openrouter` entry with `key` or `apiKey`);
4. `opencode auth export openrouter`, then `opencode auth export` (OpenCode 2).
   The output stays in memory.

What the meter shows:

- **Limited key:** a meter of current-cycle spend against the key's limit.
- **No key limit:** the spend in dollars. Once one completed cycle has been
  observed, the previous cycle's spend becomes the effective limit and a meter
  appears. Going over it switches back to dollars and turns yellow.
- **Zero spend:** only the mark is drawn; the panel still shows the cycle,
  limit and reset details.
- **Previous cycle:** exactly one current and one previous cycle are kept. A
  previous cycle is used only when it was observed within six hours of its
  reset, so a partial or missed cycle cannot become a misleading baseline.
- **Key label:** reduced to a three-character tail (`key …2eb`); the rest of
  OpenRouter's label is never displayed or cached.
- **Reset:** the key's own reset interval and date, monthly by default.

#### Management key (account-wide)

An inference key only sees itself. A **management key** sees the whole
account: create one at
[openrouter.ai/settings/management-keys](https://openrouter.ai/settings/management-keys),
then paste it into **Settings → Advanced → OpenRouter** and click **Save**.
Management keys cannot run completions; the app only uses one to read usage.

- **Where it lives:** only in your login Keychain, as the generic password
  `com.crueber.agentic-apple.openrouter-management-key` (account `default`).
  It is not a defaults key, and it is never cached, logged or shown again; the
  field reads `•••• saved` afterwards. The item is created by Apple's
  `/usr/bin/security` (the key goes to it on stdin, never on a command line),
  so `security` owns it and the app's reads never raise a Keychain prompt,
  even after an update; the key is read once per launch and kept in memory.
  `OPENROUTER_MANAGEMENT_KEY`, exported by your login shell, works too and
  wins over the saved key.
- **Tested an early 1.1.0?** Its first build created the item itself, which
  makes macOS ask for the key at every launch. Click **Remove**, then paste the
  key and **Save** once; Settings says *Re-save the key once to stop Keychain
  prompts* when it detects this.
- **Save** stores it, checks it with one `GET /api/v1/keys` and says
  *Verified · N keys* or why not (expired or invalid, not allowed, or — for
  some personal accounts — unable to list keys). **Remove** deletes the
  Keychain item and OpenRouter goes back to the per-key view.
- **When it is set it takes over** — the inference key is not looked up at
  all. The app reads `GET /api/v1/keys` (enabled, unexpired keys, 100 per page,
  up to 10 pages) and `GET /api/v1/credits`, and shows:
  - **All keys · this month** — the sum of every key's monthly spend. With the
    **Usage meter** on (the default) it is a meter against the **average of
    the last N full calendar months** (UTC; **Average of the last N months**,
    1–12, default 2; `openrouterAverageMonths`), captioned like
    *$49.93 of $61.20 avg (Sep–Oct) · Resets in 11d 7h* — *avg (Aug–Oct)* for
    three months, *$49.93 of $40.00 (Oct)* for one. Over the average it turns
    yellow, says *over the 2-month average* (or *over last month*) and shows
    the real percent (say 120%; the bar is full). The average comes from
    OpenRouter's analytics (`GET /api/v1/analytics/meta`, then one
    `POST /api/v1/analytics/query` per month and N, cached); if that isn't
    available, from the months the app has observed itself (up to twelve) —
    *avg (2 of 3 months)* when it knows fewer than N. With the usage meter off,
    or no baseline at all, it is the dollar figure only, and with it off no
    analytics request is made;
  - **Credits** — what is left on the account, as a plain figure
    (*$20.81 left*); lifetime purchases and usage are not shown;
  - **the top N keys by spend this month** — N is **Show the top N keys**
    next to the management key (default 3, 0–12; `openrouterKeyRows`). Keys
    with no spend this month are left out. A key with a spending limit shows a
    meter against it with its reset (daily at 00:00 UTC, weekly on Monday 00:00
    UTC, monthly on the 1st 00:00 UTC); a key without one shows
    *$X.XX this month*. Rows are titled with the key's name (or `Key …` and
    four characters — never the full label).

  The **menu bar** shows the mark, the credits left (`$20.81`, normal color)
  and one meter — this month against the N-month average — when the usage
  meter is on and there is a baseline (Percentages style: `$20.81 · 82%`). Never key rows; Marks only
  stays marks only. If OpenRouter does not report credits for the account, it
  shows this month's spend instead. The tooltip and
  `--text` read `OpenRouter: $20.81 credits left · $49.93 this month`.
- **If the management key fails** (expired, revoked, offline) the app says so
  and keeps the last account-wide numbers; it does not quietly switch back to
  the inference key. Fix or remove the key in Settings.

### OpenCode

No second login and no key to paste: the app uses the sign-in OpenCode already
saved. First it asks OpenCode's own service directly, the same two requests
OpenCode makes for its usage page:

- `GET https://opencode.ai/zen/go/v1/usage` for the Go allowance;
- `GET https://opencode.ai/console/api/policies/current-budgets` for Console budgets.

The sign-in is the active `opencode` row of the `credential` table in
`opencode.db`, read with `/usr/bin/sqlite3 -readonly`. It is used only while it
is valid, only sent to `opencode.ai`, and never renewed: OpenCode's renewal
tokens work only once, so renewing one here would sign OpenCode out.

When that sign-in has expired or the request fails, the app asks the installed
OpenCode instead, which renews its own sign-in:

```bash
opencode api --standalone GET /api/experimental/usage/limits
```

That endpoint reports the same Go allowance and Console budgets.
`--standalone` starts a private server for that one request, with the same
credentials, and nothing is left running afterwards. The app never starts OpenCode's shared background service
(plain `opencode api` would); only if the standalone request fails and that
service is already running (`opencode service status`) does it ask the service
instead.

The panel shows the 5-hour session, weekly and monthly windows, up to six
Console budgets, and today's prompts and tokens. Activity is read from
OpenCode's own SQLite store (`~/.local/share/opencode/opencode.db`, or under
`$XDG_DATA_HOME`) with `/usr/bin/sqlite3 -readonly`; the query selects only
counts and token sums, never message text. Both OpenCode 2 (`session_message`)
and OpenCode 1 (`message`) schemas are understood.

A signed-out OpenCode reports *Not signed in* and a workspace without Go *No Go
plan*; both leave OpenCode out of the bar, so look for them in
`agentic-apple --json`. **The endpoint is experimental**, so a future OpenCode release may change
its shape.

### Grok

There is no API key to paste and no second login. First the app asks Grok's
service directly, with the same billing requests the Grok CLI makes:

```text
GET https://cli-chat-proxy.grok.com/v1/billing?format=credits
GET https://cli-chat-proxy.grok.com/v1/billing
```

The first carries the current period's included usage: a **Weekly limit** on a
grandfathered weekly plan, or a **Monthly limit** when that is the period. A
unified-billing account leaves its percentage out and counts usage against a
monthly included quota instead, which the second request answers
(`monthlyLimit` against `used`, ending at `billingPeriodEnd`). The second is
only asked for a unified-billing account. The panel shows only the windows the
account has: just the **Monthly limit** when the quota is the only one, both
side by side when the account still has weekly credits too, and the weekly
window at 0% while a new unified account has no monthly quota yet.

Both requests use the sign-in the CLI saved in `~/.grok/auth.json` (only its key, expiry
and user id are read). It is used only while it is valid, only sent to
`cli-chat-proxy.grok.com`, and never renewed: xAI's renewal tokens work only
once, so renewing one here would sign the CLI out. The request names the CLI
version from Grok's log, never by running `grok`. The billing answers don't
name your plan, so the plan name also comes from Grok's newest log line.

When that sign-in has expired or the request fails, the app falls back to what
the CLI logged. The CLI asks its own service for billing data when a session
starts and logs the answer to:

```text
~/.grok/logs/unified.jsonl
```

The app scans that log backwards (at most 32 MB) for the last
`billing: fetched credits config` line, and reads the plan pool's percentage,
period and tier from it. The window is labeled from its own period: *Weekly
limit*, *Daily limit* or *Monthly limit*. A unified-billing account's monthly
quota is not in that line, so it only appears while the sign-in is valid. For local activity it sums the
numeric per-turn ledgers under `~/.grok/sessions/<workspace>/<session>/usage.json`
for the current period. Prompts and responses are never opened. The Grok home is the **Grok home** setting, else `$GROK_HOME`, else
`~/.grok`.

**Grok Bot** has a separate weekly allowance. Its desktop app caches the reading:
older builds as small JSON `<key>.blob` files, Grok Bot 1.15 and later as
`<digest>.kblob` files whose first line is the JSON key and the rest the same
JSON value (only the `…weekly-usage.cache` entry counts). The app reads the
newest one (≤ 64 KB) for `percentUsed` and `nextResetMs`. Directories tried, in order: the **Grok Bot
cache** setting, else `$GROK_BOT_HOME`, else

1. `~/Library/Application Support/Grok Bot/sand-client-persistence`
2. `~/.config/Grok Bot/sand-client-persistence` (or under `$XDG_CONFIG_HOME`)

Grok Bot on its own is enough: without the Grok CLI, Grok still appears with
**Grok Bot weekly** and the plan label taken from the Bot's reading. Once the
Grok CLI writes a billing snapshot, the plan's window appears beside it. A
Grok Bot reading replaces a CLI window whose period has already ended while
the Bot's own week is still running (even once its cached reading has expired),
or when the Bot reading is newer than that window. So an account with just the
Bot allowance shows one bar, not an old weekly window beside it. A Bot reading without an included allowance shows no meter.

On unified billing, Grok Bot and the Grok CLI draw on the same allowance. When
the account is on unified billing (Grok's billing answer says so, or the Bot's
reading names a unified plan) and the Bot's reading resets together with a
current plan window, they are one bar: the plan's window, with whichever figure
is fresher (a live answer from Grok's service always wins). A Bot allowance with
its own reset keeps its own bar.

Open Grok Bot to refresh that cache. A reading past its expiry or its reset is
shown as *stale* with an em dash.

Grok only updates its log when a Grok session runs, and its sign-in lasts a
limited time, so run `grok` once (and open `/usage` if this is the first time)
when Grok shows nothing. A plan window past its period end is marked stale until
a fresh reading arrives.

### Codex

First the app asks OpenAI directly, the same request the Codex CLI makes for
its rate limits:

```text
GET https://chatgpt.com/backend-api/wham/usage
```

with the ChatGPT sign-in Codex saved in `~/.codex/auth.json` (or
`$CODEX_HOME`). It is used only when Codex keeps its sign-in in that file (not
the Keychain), the sign-in is a ChatGPT plan rather than an API key, and the
access token has not expired. It is only sent to `chatgpt.com` and never
renewed: OpenAI's renewal tokens work only once, so renewing one here would
sign Codex out. The answer is mapped exactly as the app-server's is, so the rows
are the same either way.

Otherwise, including when that token has expired, limits come from the Codex
app-server, the same RPC Omarchy's Codex collector uses, and Codex renews its
own sign-in. The app starts:

```bash
codex -s read-only -a on-request app-server
```

and speaks newline-delimited JSON-RPC to it on stdio: `initialize` →
`initialized` → `account/rateLimits/read` (falling back to `account/read` only
to name the plan). The process is shut down as soon as it answers; each request
has an 8-second timeout. What it shows:

- the general windows, named by length as Codex's `/status` names them (each
  within 5%): **session** (5 hours), **daily**, **weekly**, **monthly** (30 days)
  and **annual**. Any of them may be missing: Pro and Business Premium have a
  weekly window only, and a Free account has been seen with a single
  monthly one;
- **code-review** windows when the account has them;
- a **model's own allowance**, titled with its name and span, kept as a
  separate row;
- a Business seat's **spend cap** when that is what the app-server reports;
- the plan as Codex's own `/status` names it (*Plus*, *Pro 200*, *Business*, …),
  followed by *shared with ChatGPT* on the plans whose allowance ChatGPT and
  Codex share (Plus, Pro and Business, per OpenAI's
  [shared usage limits](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits)).
  The usage response carries no flag for this, so the plan decides.

Finding `codex`: the **codex** setting if set; else the first real `codex` on
the search path, skipping mise shims and other lazy launchers; else
`mise which codex` with `MISE_OFFLINE=1`; else a real binary under mise's
`installs/` (including an npm-installed codex inside a mise node version, run
with its own `node` first on `PATH`).

Before starting the app-server, the app checks `~/.codex` (or `$CODEX_HOME`)
for credentials: `auth.json`'s `auth_mode` and whether an API key is present,
and `cli_auth_credentials_store` from `config.toml`. The access token is read
only for the direct request above and is never kept. Without credentials Codex stays out of the bar
(`--json` reports *Waiting for auth*); an API-key sign-in has no plan limits and stays out of the bar. Run
`codex login` to use a subscription plan.

### Claude

Claude's limits come from the same OAuth usage endpoint Claude Code's `/usage`
uses, ported from Omarchy's Claude collector:

```text
GET https://api.anthropic.com/api/oauth/usage
```

The OAuth token is read, never refreshed and never written:

1. the macOS Keychain item **Claude Code-credentials**, through
   `/usr/bin/security find-generic-password -s "Claude Code-credentials" -w`
   (see [the Keychain prompt](#the-keychain-prompt));
2. `~/.claude/.credentials.json` (or under `$CLAUDE_CONFIG_DIR`).

When both exist, the one with the later expiry wins. The plan label (*Max 5x*,
*Pro*, *Team 5x*) comes from the credentials and Claude Code's profile
(`~/.claude.json`).

Windows:

- **Session (5-hour)**
- **Weekly (7-day)**
- **Model-scoped allowances** — any model's own allowance the endpoint reports,
  such as **Fable weekly**, shown as its own meter and row.

Sign-in states:

| Status | Meaning | Fix |
| --- | --- | --- |
| *Sign-in expired* | The access token and its refresh token have lapsed, or Anthropic refused the token | `claude auth login` (or start Claude Code) |
| *Limits paused* | The access token lapsed but Claude Code can still refresh it | Start Claude Code; no new sign-in needed |
| *Waiting for auth* | `~/.claude` exists but holds no sign-in | `claude auth login` |

In the first two states Claude stays in the bar (once it has a plan or earlier
numbers) and keeps its last numbers, marked stale, so the meters return as soon
as the sign-in is fixed. *Waiting for auth* leaves Claude out of the bar; you
see it in `agentic-apple --json`.

Today's prompts and tokens are counted from Claude Code's transcripts under
`~/.claude/projects/**/*.jsonl`. Only typed prompts count (not tool results,
subagent tasks or local slash commands such as `/clear`), and each reply's
tokens are counted once. The scan is incremental: each refresh reads only the
bytes appended since the last one.

### Antigravity

Antigravity usage works across the Antigravity CLI (`antigravity` / `agy`),
Antigravity Desktop App (2.0) and Antigravity IDE:

1. **Local language server (preferred, no Keychain prompt):** when an
   Antigravity `language_server_macos*` process is running, the app locates its
   loopback port (`127.0.0.1`) via `ps` and Darwin's socket-only `libproc` API
   (never touching files or folders) and queries its local Connect-RPC service
   (`GetUserStatus`, `RetrieveUserQuotaSummary`, falling back to
   `GetCommandModelConfigs`).
2. **Read-only OAuth fallback:** when Antigravity is installed on this Mac
   (`~/.gemini/antigravity-cli`, `~/.gemini/antigravity`, `Antigravity.app`, or
   `antigravity` / `agy` on `PATH`) and no local server is running, the app
   reads the macOS Keychain item `gemini` / `antigravity` (through
   `/usr/bin/security … -w`), the CLI's `antigravity-oauth-token` file or
   `oauth_creds.json` under the Antigravity home
   (`antigravityHome` setting or `ANTIGRAVITY_HOME`), and queries
   `https://daily-cloudcode-pa.googleapis.com` (`v1internal:loadCodeAssist`,
   `v1internal:retrieveUserQuotaSummary`, `v1internal:fetchAvailableModels`,
   `v1internal:retrieveUserQuota`). Tokens are read-only and never refreshed.
3. **`agy` fallback:** when that sign-in has lapsed but can still be renewed
   (*Limits paused*), the app runs `agy -p /usage --output-format json` (only
   `agy`, never `antigravity`, in an empty working folder, 30-second limit, at
   most once every 10 minutes; each run adds one log file to `agy`'s own log
   folder). It is a client command: no model turn, no tokens used. Running
   `agy` is expected to renew Antigravity's own sign-in, so the app reads the
   sign-in again right after. A missing or refused sign-in never starts `agy`
   (it could begin a login); then, or if `agy` can't answer, the panel shows
   *Limits paused* or *Sign-in expired* and keeps the last numbers, marked
   stale.

When `RetrieveUserQuotaSummary` returns grouped windows, the panel shows
**Session (5-hour)** and **Weekly (7-day)** for Antigravity's primary Gemini
quota (and includes **Claude & GPT** buckets only when used). Otherwise,
per-model quotas are grouped into shared pools (**Gemini Pro**, **Gemini Flash**,
**Claude & GPT**) showing the highest used percentage in each pool.

## How it fetches

One collector feeds the whole app. Each provider keeps its own source, and the
collector normalizes them into the same shape:

| Agent | Source |
| --- | --- |
| OpenRouter | A management key (`OPENROUTER_MANAGEMENT_KEY`, else the Keychain item via `security`) → `/api/v1/keys` and `/api/v1/credits`; otherwise `OPENROUTER_API_KEY`, an auth file, OpenCode's `auth.json`, or `opencode auth export`; then `/api/v1/key` and `/api/v1/credits` |
| OpenCode | The saved sign-in in `opencode.db` → `opencode.ai/zen/go/v1/usage` and Console budgets; otherwise `opencode api --standalone GET /api/experimental/usage/limits` (falls back to an already-running service); activity from `opencode.db` via `sqlite3 -readonly` |
| Grok | The saved sign-in in `~/.grok/auth.json` → `cli-chat-proxy.grok.com/v1/billing?format=credits`, plus `/v1/billing` for a unified-billing account's monthly quota; otherwise `~/.grok/logs/unified.jsonl`; activity from `~/.grok/sessions/**/usage.json`; the Grok Bot app cache |
| Codex | The saved ChatGPT sign-in in `~/.codex/auth.json` → `chatgpt.com/backend-api/wham/usage`; otherwise `codex -s read-only -a on-request app-server` → `account/rateLimits/read` |
| Claude | Keychain or `~/.claude/.credentials.json`, then `api.anthropic.com/api/oauth/usage`; activity from `~/.claude/projects` |
| Antigravity | Running local `language_server_macos*` Connect-RPC on `127.0.0.1` (`GetUserStatus` / `RetrieveUserQuotaSummary`), else read-only Keychain `gemini` / `antigravity`, `antigravity-oauth-token` or `oauth_creds.json` → `daily-cloudcode-pa.googleapis.com`, else `agy -p /usage --output-format json` |

Schedule and caching:

- **Automatic refresh:** `refreshIntervalSec`, default **5 minutes**
  (60–3600 seconds).
- **Manual refresh** (the panel's button, `R`, middle click, **Refresh Now**):
  at most once every **30 seconds**.
- **Back-off:** when every detected agent fails at once (typically no network)
  or the whole collection takes longer than 90 seconds, the next try waits
  **1, 2, 4, 8, then 10 minutes**.
- **Wake and open:** the app refreshes a few seconds after the Mac wakes, and
  when the panel opens on numbers older than the interval.
- **Cache:** the last result is written to
  `~/Library/Caches/com.crueber.agentic-apple/usage.json` after every attempt
  and painted immediately on the next launch; the app then waits out the rest
  of the refresh interval instead of re-reading.
- **Isolation:** a failed provider keeps its last good numbers and gains an
  error line. One endpoint being down never blanks the other agents. If the
  Keychain cannot be read for a moment, Claude keeps its last numbers. A
  collection that runs past 90 seconds counts as a failed attempt, but the
  next one waits until it has really finished.
- **Finding tools:** an app launched from Finder or at login does not inherit
  your shell's `PATH`. Once per launch the app runs your login shell
  (`$SHELL -l -i -c`, in its own session and bounded by a timeout) to read its `PATH` and the
  [allowlisted variables](#automatic-selection), then adds
  `~/.local/bin`, mise shims, `~/.bun/bin`, `~/.npm-global/bin`,
  `~/.opencode/bin`, `~/.cargo/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.
  Set the **opencode** or **codex** command in Settings if a tool still is not
  found.

## Colors and thresholds

Each meter follows its own window. **Settings → Thresholds** colors every
window one of two ways — all by how full they are, or all by their pace, never
a mix.

**How full they are** (static):

1. **Red / critical** — at or above `criticalPercent` (default 90), or a window
   the source marks as limited.
2. **Orange / warning** — at or above `warnPercent` (default 70).
3. **Yellow** — OpenRouter only: the current cycle is over the previous
   completed cycle.
4. **Menu bar color** — everything else.

**Their pace** (dynamic, `dynamicThresholds`, the default): pace is the share of a window
used divided by the share of its time gone. At 100% the window runs out
exactly when it resets; 40% of a weekly limit two days in is a pace of 140%.

1. **Red / critical** — a full window, one the source marks as limited, or a
   pace at or above `paceCriticalPercent` (default 150).
2. **Orange / warning** — a pace at or above `paceWarnPercent` (default 100).
3. **Menu bar color** — until `paceIgnoreUsagePercent` (default 15) of the
   window is used, so a quick start doesn't light it up; and for a window whose
   length or reset time is unknown.
4. Over the last `paceLockTimePercent` (default 15) of a window's time — the
   last 45 minutes of a 5-hour session, the last 25.2 hours of a week — the
   color holds at the reading from just before that point, so using up what's
   left at the end neither colors nor clears it.
5. **Yellow** — OpenRouter, as above. Its month is paced against its average
   month, and a key limit against its reset period.

Window lengths come from each source: 5-hour sessions, 7-day weeks, Codex's
own window minutes, Grok's period start and end, and for monthly windows the
calendar month up to the reset. A Codex seat's spend cap and OpenCode's
console budgets name no period of their own and are taken as monthly.
Antigravity quotas read from its model list carry no window, so they stay
uncolored unless full. The panel's caption shows each window's pace
(*pace 140%*, *(held)* during the last stretch), and `agentic-apple --json`
adds `windowMs`, `pace` and `paceLocked` to every window.

`warningColor` and `criticalColor` override the built-in orange and red
(tuned separately for light and dark menu bars); empty values keep the
defaults. Agent marks always use the menu bar's own color.

## Install

### Download the DMG

Grab `The-Agentic-Apple-<version>.dmg` from the
[latest release](https://github.com/crueber/the-agentic-apple/releases/latest),
open it, and drag **The Agentic Apple** onto **Applications**. Then open it from
Applications (see [First launch and Gatekeeper](#first-launch-and-gatekeeper) —
a downloaded copy needs one extra click). The command-line helper is inside the
app; link it if you want it on your `PATH`:

```bash
ln -sf "/Applications/The Agentic Apple.app/Contents/MacOS/agentic-apple" ~/.local/bin/agentic-apple
```

### Build from source

```bash
git clone https://github.com/crueber/the-agentic-apple && cd the-agentic-apple && scripts/install.sh
```

`scripts/install.sh` builds a release binary with SwiftPM, assembles
`The Agentic Apple.app`, signs it ad hoc, and then:

- quits a running copy and installs the app to `~/Applications`
  (set `INSTALL_DIR` to install elsewhere);
- links the command-line helper `~/.local/bin/agentic-apple` to the app's
  executable;
- opens the app (pass `--no-open` to skip).

The app lives in the menu bar only — no Dock icon, no main window. Its icon
(`Resources/AppIcon.icns`) shows in Finder, the About window and Login Items,
and the panel header draws the same apple. The icon's source is
`Resources/AppIcon.svg`; after changing it, run `swift scripts/make-icon.swift`
to rebuild the icns, the PNGs and the site's favicon.

### Starting at login

The first time an installed copy opens (from `/Applications` or
`~/Applications`), it turns on **Launch at Login**, so it is back in the menu
bar after every restart. Switch it off from the menu or **Settings → General**
and that choice sticks. If the registration is lost — after a reinstall or a
move — the app re-registers itself at its next launch as long as the setting is
on. A copy run straight from the disk image or from `dist/` never registers
itself, since that path would be gone after a restart. Disabling the app under
**System Settings → General → Login Items** is respected too.

### Requirements

- macOS 14 Sonoma or later.
- A Swift 6 toolchain: Xcode, or just the Command Line Tools
  (`xcode-select --install`). No Xcode project, no third-party packages.
- At least one of:
  - an OpenRouter key (`OPENROUTER_API_KEY`, or signed in to OpenRouter through
    OpenCode);
  - OpenCode signed in to a workspace with a Go plan (`opencode auth login`);
  - the Grok CLI with an existing login and at least one session;
  - the Codex CLI signed in to a ChatGPT plan (`codex login`);
  - Claude Code signed in (`claude auth login`);
  - Google Antigravity (CLI, Desktop App or IDE) signed in.

No administrator rights, no helper service, no daemon of its own.

### First launch and Gatekeeper

The app is **ad-hoc signed, not notarized** by Apple. Built from source on your
own Mac, as above, it carries no quarantine flag and opens without a warning.

A copy downloaded from the internet or received from another Mac is
quarantined, and Gatekeeper will refuse to open it at first. Any one of these
lets it through:

- **macOS 15 Sequoia and later:** try to open the app once, then go to
  **System Settings → Privacy & Security**, scroll to the message about
  The Agentic Apple and click **Open Anyway**.
- **macOS 14 Sonoma:** Control-click (or right-click) the app in Finder, choose
  **Open**, then **Open** again in the dialog. **Open Anyway** in Privacy &
  Security works here too.
- **Terminal, any version:** clear the quarantine flag yourself:

  ```bash
  xattr -dr com.apple.quarantine ~/Applications/"The Agentic Apple.app"
  ```

> [!NOTE]
> Hey! It's @crueber. If someone wants to pay for my Apple Developer Account,
> I'm happy to get rid of the annoying nag when installing this tool.
> [Sponsor me on GitHub](https://github.com/sponsors/crueber) — the **Sponsor**
> button at the top of this repository goes to the same place.

### The Keychain prompt

Claude Code keeps its sign-in in your login Keychain. On the first refresh,
macOS asks whether `security` may use the item **Claude Code-credentials**.
Click **Always Allow**; with **Allow** alone the question returns on every
refresh.

Why it asks, and what happens to the token:

- The app reads the item through Apple's own `/usr/bin/security` tool rather
  than linking the Keychain directly, so the permission belongs to `security`
  and survives every ad-hoc rebuild of the app.
- The read is **read-only**. The token is held in memory for one request, sent
  only in the `Authorization` header to `api.anthropic.com`, and then dropped.
  It is never refreshed, written back, cached, logged or printed.
- When the token expires the app does not try to renew it. Claude shows
  *Sign-in expired* (or *Limits paused*, when only Claude Code needs to start)
  until you run `claude auth login`.
- If you click **Deny**, the app falls back to `~/.claude/.credentials.json`
  when it exists; otherwise Claude simply stays out of the bar.

No prompt appears if you do not use Claude Code.

### Verify your setup

The command-line helper runs the same collectors with the same settings and
prints the result without starting the UI:

```bash
agentic-apple --text   # one line per agent shown in the bar, or "no agents"
agentic-apple --json   # every agent (detected or not), its status, hint, error and windows
```

```text
$ agentic-apple --text
OpenRouter: 62%
OpenCode: 5h 24% · 7d 41% · 1m 9%
Grok: 7d 41% · bot 42.7%
Codex: 5h 12% · 7d 34% · rev 5%
Claude: 5h 18% · 7d 62% · fable 7%
Antigravity: 5h 28% · 7d 52%
```

(Invented figures, from `agentic-apple --fixture --text`.) `--json` lists all
six agents with `available` and `shown`, so an agent missing from the bar
shows its `status`, `hint` and `error` there. Neither mode ever prints a key or
token. If `agentic-apple` is not found, add `~/.local/bin` to your `PATH` or
run the app's executable directly:
`~/Applications/"The Agentic Apple.app"/Contents/MacOS/agentic-apple --text`.

Running these from a terminal also triggers the Keychain prompt above the first
time. A terminal passes your whole shell environment; the menu bar app gets
only the [allowlisted variables](#automatic-selection) from your login shell.

## Use

- **Left click** — open or close the panel.
- **Right click** or **Control-click** — the menu: **Refresh Now** (`⌘R`),
  **Settings…** (`⌘,`), **Launch at Login**, **Check for Updates…**,
  **About The Agentic Apple**, **Quit The Agentic Apple** (`⌘Q`).
- **Middle click** — refresh every agent now.
- **Opening the app again** (Finder, Spotlight, `open`) while it runs — opens
  the panel. Only one copy runs at a time.

In the panel:

- **`R`** — refresh.
- **`Esc`** — close.
- **`⌘,`** or the gear next to the refresh button — Settings.
- **Drag the `⠿` grip** — reorder agents.
- **Switch** — show or hide an agent in the menu bar.
- **Hover** the menu bar item — a tooltip with every shown agent's windows and
  reset times.

The panel header shows the number of agents, how many are hidden and when the
numbers were read.

## Updates

From 0.2.0 on, an installed copy keeps itself up to date from this repository's
[GitHub Releases](https://github.com/crueber/the-agentic-apple/releases).

> [!IMPORTANT]
> **0.1.0 has no updater.** If you run 0.1.0, install 0.2.0 by hand once —
> download the DMG and drag it over the old copy, or run
> `git pull && scripts/install.sh` — and later releases arrive on their own.

**How it works.** About 2 minutes after launch, and then every 6 hours, the app
asks GitHub for the latest release. When that release is newer than the running
copy it downloads `The-Agentic-Apple-<version>.dmg` and its signature
`The-Agentic-Apple-<version>.dmg.sig`, verifies both, installs the new app in
place and relaunches into it: the old copy asks macOS to start the new one,
which waits for the old copy to quit before taking over. Drafts and
prereleases are ignored. Each step is recorded in
`~/Library/Logs/The Agentic Apple/update.log` (versions, steps and plain error
text only). Your
settings and cache carry over.

**What is verified before anything is installed:**

- **The signature.** The `.sig` file is an Ed25519 signature over the exact
  bytes of the disk image. It must verify against one of the public keys
  compiled into the app (`Sources/AgenticCore/Update/UpdateKeys.swift`). There
  is no setting, variable or file that adds a key or points the app at another
  feed.
- **The app inside the image.** Its bundle ID must be
  `com.crueber.agentic-apple` and its version strictly newer than the running
  one, so an older (validly signed) release can never be pushed back onto you.
- **The download itself.** HTTPS only, from `github.com` and redirects to
  `*.githubusercontent.com` (any other redirect is refused), no cookies or
  credentials, at most 4 KB for the signature and 64 MB for the disk image.

**How it installs.** The verified app is copied to a hidden staging folder
beside the installed one and checked again; then the old copy is renamed to a
hidden backup and the new one takes its place. If any step fails, the old copy
is put back and keeps running. The new version removes the backup (and any
leftover staging folder) when it starts.

**Where it cannot update itself.** The updater only replaces an installed copy
in a writable Applications folder (`/Applications` or `~/Applications`). A copy
run from the disk image or from `dist/`, `swift run`, the `agentic-apple`
command-line modes and the self-tests never update. Nor does a copy in a folder
you cannot write to (for example `/Applications` from a standard account when
an administrator installed it): there **Check for Updates…** reports the new
version, and you install it by hand from the
[latest release](https://github.com/crueber/the-agentic-apple/releases/latest).

**The setting.** **Install updates automatically** (`autoUpdate`) is on by
default. Turn it off and the app makes no background update checks at all;
**Check for Updates…** in the menu still checks when you ask. To switch it off
from a terminal (quit the app first, as for every `defaults` change):

```bash
osascript -e 'tell application id "com.crueber.agentic-apple" to quit'
defaults write com.crueber.agentic-apple autoUpdate -bool false
open -b com.crueber.agentic-apple
```

A copy built from source and installed with `scripts/install.sh` is an
installed copy too: it updates to the published releases unless you turn
`autoUpdate` off.

## Settings

Open **Settings…** from the menu or the panel. It has five panes:

| Pane | What it holds |
| --- | --- |
| **General** | Menu bar style (Meters, Percentages, Marks only); refresh interval (1 minute to 1 hour); local-activity line; Launch at login |
| **Agents** | All six agents with drag handles and show switches, whether each is detected on this Mac, **Reset Order** |
| **Thresholds** | Color by a window's pace (the default: warning and critical pace, the usage to ignore at the start, the share of time to hold at the end) or by how full it is (warning and critical sliders); warning and critical colors (**Use Default** clears them); a live preview |
| **Advanced** | OpenRouter management key (**Save**, **Remove**, stored in the Keychain); paths to `opencode` and `codex`; Grok home, Grok Bot cache, Antigravity home, OpenCode auth file; **Reveal Cache in Finder**, **Clear Cache** |
| **About** | Version and links |

The usual editing shortcuts (`⌘C`, `⌘V`, `⌘X`, `⌘A`, `⌘Z`) work in the
Settings text fields, and `⌘W` closes the window.

Settings are stored in the user defaults domain `com.crueber.agentic-apple`,
under the same keys as the Omarchy plugin (plus `autoUpdate` and
`keepLeftmost`, which are this app's own). Every change in the window is saved
and applied at once. You can also script them with `defaults` — quit the app
first, because it reads the domain only at launch:

```bash
osascript -e 'tell application id "com.crueber.agentic-apple" to quit'
defaults write com.crueber.agentic-apple refreshIntervalSec -int 600
defaults write com.crueber.agentic-apple barStyle -string text
defaults write com.crueber.agentic-apple showCodex -bool false
defaults write com.crueber.agentic-apple providerOrder -string "claude,codex"
defaults write com.crueber.agentic-apple warningColor -string "#f67400"
open -b com.crueber.agentic-apple

defaults read com.crueber.agentic-apple          # what is set
defaults delete com.crueber.agentic-apple        # back to every default
```

Use the types shown: a `show…` key written as a string reads as *shown*.

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `barStyle` | string | `bars` | `bars` (meters), `text` (short percentages per agent) or `icon` (marks only) |
| `showOpenrouter` | bool | `true` | Show OpenRouter in the menu bar |
| `showOpencode` | bool | `true` | Show OpenCode in the menu bar |
| `showGrok` | bool | `true` | Show Grok in the menu bar |
| `showCodex` | bool | `true` | Show Codex in the menu bar |
| `showClaude` | bool | `true` | Show Claude in the menu bar |
| `showAntigravity` | bool | `true` | Show Antigravity in the menu bar |
| `providerOrder` | string | `""` | Comma-separated ids (`openrouter,opencode,grok,codex,claude,antigravity`); missing ids follow in the default order; empty uses the default |
| `refreshIntervalSec` | int | `300` | Automatic refresh, clamped to 60–3600 |
| `warnPercent` | int | `70` | Warning threshold, 0–100 |
| `criticalPercent` | int | `90` | Critical threshold, 0–100 |
| `dynamicThresholds` | bool | `true` | Color every window by its pace instead of the two thresholds above; `false` colors by how full it is (see [Colors and thresholds](#colors-and-thresholds)) |
| `paceWarnPercent` | int | `100` | Dynamic: pace that turns a window orange, 50–400 |
| `paceCriticalPercent` | int | `150` | Dynamic: pace that turns a window red, 50–400 |
| `paceIgnoreUsagePercent` | int | `15` | Dynamic: share of a window used before it can be colored, 0–60 |
| `paceLockTimePercent` | int | `15` | Dynamic: last share of a window's time over which the color holds, 0–50 |
| `warningColor` | string | `""` | `#rrggbb`; empty uses the built-in orange |
| `criticalColor` | string | `""` | `#rrggbb`; empty uses the built-in red |
| `showActivity` | bool | `true` | Show the local-activity line per agent |
| `opencodeCommand` | string | `""` | Path to `opencode`; empty searches the login `PATH` |
| `codexCommand` | string | `""` | Path to `codex`; empty searches the login `PATH`, mise and its installs |
| `grokHome` | string | `""` | Grok home; empty uses `$GROK_HOME` or `~/.grok` |
| `botHome` | string | `""` | Grok Bot cache directory; empty tries the locations listed under [Grok](#grok) |
| `antigravityHome` | string | `""` | Antigravity home directory; empty uses `$ANTIGRAVITY_HOME`, `~/.gemini/antigravity-cli` and `~/.gemini/antigravity` |
| `authFile` | string | `""` | An OpenCode 1 `auth.json` holding the OpenRouter key; when set, only this file is read |
| `openrouterAverageMonths` | int | `2` | With an OpenRouter management key: the usage meter compares this month with the average of the last N full months, 1–12; `0` turns the meter off (no meter, no analytics request). The Settings toggle **Usage meter** is simply this value > 0 |
| `openrouterKeyRows` | int | `3` | With an OpenRouter management key: how many of the keys used most this month the panel lists, 0–12 (0 = none); the bar never shows them |
| `autoUpdate` | bool | `true` | Check for and install signed updates in the background (see [Updates](#updates)); **Check for Updates…** works either way |
| `keepLeftmost` | bool | `false` | **Keep at the left end of the menu bar**: when another app adds a menu bar item to the left, the app recreates its own so it is leftmost again (a few seconds after an app launches, otherwise within about 30 seconds; at most four times in ten minutes, and if something else keeps taking the left end it stops trying until the next app launch). Off, the item stays where macOS or your ⌘-drag puts it. The leftmost items are the first macOS hides on a crowded menu bar or one with a notch |

**Launch at login** is managed by macOS (`SMAppService`) and also appears under
**System Settings → General → Login Items**; toggle it from the app, not with
`defaults`.

The **OpenRouter management key** is deliberately *not* a defaults key: it is
stored only in the login Keychain (see [Management
key](#management-key-account-wide)). Set it in Settings, or from a terminal
with `security add-generic-password -U -s
com.crueber.agentic-apple.openrouter-management-key -a default -w` (no value
after `-w`, so `security` asks for it instead of taking it on the command line).

## Privacy and security

- **Keys and tokens are never cached, logged, printed or passed on a command
  line.** The OpenRouter key (inference or management) is used only in an
  HTTPS `Authorization` header to `openrouter.ai`; Claude's OAuth token only in
  one to `api.anthropic.com`; Codex's access token only in one to `chatgpt.com`;
  Grok's sign-in key only in one to `cli-chat-proxy.grok.com`; OpenCode's sign-in
  only in one to `opencode.ai`; Antigravity's OAuth token (fallback only) only in
  one to `daily-cloudcode-pa.googleapis.com`; Antigravity's ephemeral local CSRF
  nonce only in `X-Codeium-Csrf-Token` to `127.0.0.1`. A request carrying a key
  or token to any other host is refused before it is sent. Agents' sign-ins are
  read-only: never renewed or written back (their renewal tokens work only once,
  so renewing one would sign the agent out). They are re-read at request time
  and dropped afterwards. Error text from OpenRouter is scrubbed of
  the key before display.
- **The OpenRouter management key** is stored only in your login Keychain
  (generic password `com.crueber.agentic-apple.openrouter-management-key`,
  account `default`), created by `/usr/bin/security -i` with the key written
  to its stdin, never on a command line. The collector reads it back once per
  launch with `security find-generic-password … -w` (the key arrives on
  stdout) and keeps it in memory. It is never put in the defaults domain, the cache, logs,
  errors or `--json`/`--text` output, and the field never shows it again.
- **Network requests made by the app** go to these destinations (plus local
  loopback for a running Antigravity language server):
  1. OpenRouter's `/api/v1/key` and `/api/v1/credits` — or, with a management
     key, `/api/v1/keys` and `/api/v1/credits`, plus at most once a month
     `/api/v1/analytics/meta` and a `POST` to `/api/v1/analytics/query` (a small
     JSON body: the cost metric and the previous N months; none when the usage
     meter is off);
  2. Anthropic's `/api/oauth/usage`;
  3. `chatgpt.com/backend-api/wham/usage` (Codex), `cli-chat-proxy.grok.com/v1/billing?format=credits`
     (Grok), and `opencode.ai/zen/go/v1/usage` plus
     `opencode.ai/console/api/policies/current-budgets` (OpenCode), each only
     while that agent's saved sign-in is valid;
  4. Google Antigravity's local loopback Connect-RPC (`127.0.0.1` only, when a
     language server is running), or `daily-cloudcode-pa.googleapis.com`
     (`v1internal:loadCodeAssist`, `v1internal:retrieveUserQuotaSummary`,
     `v1internal:fetchAvailableModels`, `v1internal:retrieveUserQuota`) as the
     read-only OAuth fallback when installed and not running;
  5. GitHub, for [updates](#updates): `api.github.com` for this repository's
     `releases/latest`, then the release's `.dmg` and `.dmg.sig` from
     `github.com`, which redirects to `release-assets.githubusercontent.com`
     (only `github.com` and `*.githubusercontent.com` are accepted).
     These requests carry no key, token, cookie or identifier — only a generic
     `User-Agent` — and are skipped entirely in the background when
     `autoUpdate` is off.

  The usage requests are HTTPS only, follow no redirects, and have a 15-second
  timeout and a 1 MB response cap. Update downloads are HTTPS only, follow
  redirects only to those GitHub hosts, and are capped at 4 KB (signature) and
  64 MB (disk image).
  None of them sends cookies or uses a URL cache. `opencode`, the Codex
  app-server and `agy`, when the app starts them, make their own requests
  under their own credentials.
- **No telemetry, no analytics.** The update check is the only request that is
  not about your agents' usage, and it identifies nothing about you.
- **Local reads:** the app's own OpenRouter management key Keychain item (when
  saved); Claude Code's Keychain item and credential file, profile and
  transcripts; Antigravity's running local language server (or, when not running
  and installed, its `gemini` / `antigravity` Keychain item,
  `antigravity-oauth-token` or `oauth_creds.json`); Codex's `auth.json` (mode,
  key presence, and the ChatGPT access token and account id for the direct
  request) and `config.toml`; `~/.grok` logs, session ledgers and `auth.json`
  (key, expiry and user id only); the Grok Bot app cache; OpenCode's
  `auth.json`, `opencode.db` (counts, and the active `opencode` sign-in) and
  local API.
- **Cache:** `~/Library/Caches/com.crueber.agentic-apple/`, a mode-`0700`
  directory with two mode-`0600` files:
  - `usage.json` — displayed numbers, plan labels, statuses, reset times and
    window lengths, today's activity counts, the masked OpenRouter key label,
    the OpenRouter cycle baseline and, per window, the reading from just before
    its last stretch (for dynamic thresholds);
  - `claude-activity.json` — the incremental transcript scan for today: the
    paths of today's transcript files, byte offsets, counts and 64-bit hashes
    of message ids.

  Neither holds prompts, responses, keys or tokens. **Clear Cache** in Settings
  removes both, forgets the numbers on screen (OpenRouter's previous cycle and
  Claude's activity scan included) and fetches afresh; deleting the directory
  while the app is quit does the same.
- **Untrusted text:** every string from a file, a command or the network is
  bounded and neutralized before display; percentages are clamped to 0–100;
  command output, files and responses are size- and time-limited.
- **Executables run:** `/usr/bin/security`, `/usr/bin/sqlite3`, `/bin/ps`,
  `opencode`, `codex`, `mise` (only `mise which codex`, offline) and, once per launch, your
  login shell to read `PATH` and the allowlisted variables. During an update:
  `hdiutil` (attach and detach the downloaded image, read-only), `codesign`
  (verify the new app), `ditto` (copy it), the new app's own
  `agentic-apple --version`; the relaunch goes through LaunchServices, with
  `open` and a fixed `/bin/sh` helper only as a fallback. Arguments are passed directly; no outside
  text is ever put into a shell string.
- The app writes nothing outside its cache directory and its defaults domain
  (plus the optional login item, and the management key's Keychain item when
  you save one) — except during an update: the download goes
  to a private temporary folder (removed afterwards), and a hidden staging
  copy and a backup of the old app are written beside its own bundle in the
  Applications folder; the new version removes them when it starts.

See [`SECURITY.md`](SECURITY.md) for reporting and the full data-flow notes.

## Known limitations

- **Grok's direct billing request is not yet field-tested.** It follows the
  Grok CLI's own request and passes the offline fixtures, but it has only been
  checked live with an expired sign-in (which correctly falls back to the log).
- **OpenCode's usage endpoint is experimental** (`/api/experimental/…`) and may
  change shape in a future OpenCode release.
- **Codex may start its own app-server briefly** — only when the direct
  request can't be used (Keychain-stored sign-in, expired token, or a refusal):
  a short-lived `codex app-server` process, shut down as soon as it answers.
- **Only allowlisted shell variables reach the menu bar app**, read once per
  launch (see [Automatic selection](#automatic-selection)).

## Troubleshooting

**No agents in the menu bar.** Run `agentic-apple --text`. If it prints
`no agents`, either none of the six sources is configured on this Mac or every
agent is switched off; `agentic-apple --json` shows each agent's `available`,
`shown`, `status`, `hint` and `error`. The panel's empty state names the
sign-in path for each agent.

**The CLI finds an agent but the menu bar does not.** The difference is
almost always the environment: your terminal exports everything, the menu bar
app only the [allowlisted variables](#automatic-selection) from your login
shell, read at launch. Quit and reopen the app after changing your startup
files, or set the matching path in **Settings → Advanced** and refresh.

**An agent should appear but does not.**

| Agent | Check |
| --- | --- |
| OpenRouter | `OPENROUTER_API_KEY` exported by your login shell, `opencode auth export` contains an `openrouter` credential, set **OpenCode auth file**, or save a management key in **Settings → Advanced** |
| OpenCode | `opencode auth list`; `opencode api --standalone GET /api/experimental/usage/limits` answers with a `go` block |
| Grok | `~/.grok/auth.json` holds a current sign-in, or `~/.grok/logs/unified.jsonl` exists; run `grok` once and open `/usage` |
| Codex | `codex login`; an API-key sign-in intentionally has no plan limits; set **codex** in Settings if it lives somewhere unusual |
| Claude | `claude auth login`; allow `security` at the Keychain prompt |
| Antigravity | Open Antigravity, or make sure `agy` is on your login shell's `PATH`: when the saved sign-in has lapsed the app runs `agy -p /usage` (at most every 10 minutes). *Sign-in expired* needs `agy` (or Antigravity) to sign in again. Allow `security` on the `gemini` / `antigravity` Keychain item, or set **Antigravity home** in Settings |

**Claude says "Sign-in expired".** Run `claude auth login` (or start Claude
Code) and refresh. **"Limits paused"** only needs Claude Code to start once.
Claude stays visible either way, with its last numbers marked stale.

**The Keychain prompt keeps coming back.** Click **Always Allow**, not
**Allow**. If you clicked **Deny**, the prompt returns at the next refresh;
choose **Always Allow** then. If the prompt is for the *OpenRouter management
key*, the item was made by an early 1.1.0 build: in **Settings → Advanced**
click **Remove**, then paste the key and **Save** once.

**"codex not found in PATH".** Set the full path to `codex` in
**Settings → Advanced**. Check what your shell resolves with `command -v codex`
(a mise shim with no version selected cannot run; the app skips it).

**Grok Bot shows an em dash or "stale reading".** Its cached reading has
expired. Open the Grok Bot desktop app to refresh it.

**OpenCode did not answer.** The endpoint is experimental. Confirm the CLI
works with `opencode api --standalone GET /api/experimental/usage/limits`; the
app falls back to `opencode api GET …` only when OpenCode's background service
is already running.

**OpenRouter is missing.** Without a key, OpenRouter is simply left out — no
error, `available: false` in `--json`. Export `OPENROUTER_API_KEY` from your
login shell, sign in to OpenRouter in OpenCode (`opencode auth login`), or
point **OpenCode auth file** at a file with an `openrouter` entry. OpenCode 2
users need no extra step: the app reads `opencode auth export`.

**OpenRouter says "Management key expired or invalid".** OpenRouter answered
401 for the saved management key. Create a new one at
[openrouter.ai/settings/management-keys](https://openrouter.ai/settings/management-keys)
and **Save** it in **Settings → Advanced**, or **Remove** the key to go back to
the per-key view (the app does not fall back on its own). *"This management
key can't list keys"* means OpenRouter returned 404 — some personal accounts
need an organization for this; *"isn't allowed"* is a 403 for a key without
that permission. If `OPENROUTER_MANAGEMENT_KEY` is set in your shell it wins
over the saved key; unset it and relaunch.

**Numbers look old.** Open the panel or press `R`; the footer says when they
were read. After a failure the next try backs off up to 10 minutes, and a
manual refresh is allowed every 30 seconds.

**macOS will not open the app.** See [First launch and
Gatekeeper](#first-launch-and-gatekeeper).

**Launch at login does not stick.** Approve it under **System Settings →
General → Login Items** if macOS asks. It only works from the installed
`.app`, not from `swift run`.

## Remove

```bash
scripts/uninstall.sh
```

The script quits the app, unregisters its login item (it runs the installed
app's `agentic-apple --unregister-login-item`), deletes it from
`~/Applications` and `/Applications`, removes the `~/.local/bin/agentic-apple`
link, the cache directory and the `com.crueber.agentic-apple` defaults domain.
To do it by hand:

```bash
osascript -e 'tell application id "com.crueber.agentic-apple" to quit'
~/Applications/"The Agentic Apple.app"/Contents/MacOS/agentic-apple --unregister-login-item
rm -rf ~/Applications/"The Agentic Apple.app" ~/.local/bin/agentic-apple
rm -rf ~/Library/Caches/com.crueber.agentic-apple
defaults delete com.crueber.agentic-apple
```

If you clicked **Always Allow** at the Keychain prompt, that permission belongs
to `/usr/bin/security` on the Claude Code item; remove it in Keychain Access if
you like. A saved OpenRouter management key stays in your login Keychain until
you click **Remove** in Settings first, or delete it with
`security delete-generic-password -s com.crueber.agentic-apple.openrouter-management-key -a default`. The app writes nothing else (an update's staging copy and backup are
removed by the new version when it starts).

## Development

The repository is a plain Swift package — no Xcode project. `AGENTS.md`
documents the architecture and invariants for anyone, human or agent, changing
the app.

```bash
scripts/test.sh                 # offline self-test (every suite)
scripts/test.sh Claude          # one suite: Logic, Shell, OpenRouter, OpenCode, Grok, Codex, Claude, Antigravity
scripts/build-app.sh            # dist/The Agentic Apple.app, ad-hoc signed
scripts/install.sh --no-open    # build and install to ~/Applications
scripts/make-dmg.sh             # dist/The-Agentic-Apple-<version>.dmg
swift run agentic-apple --fixture --text
swift run agentic-apple --render-preview /tmp/previews
```

- **Tests** are an executable, `agentic-selftest`, with a tiny assertion
  harness: the Command Line Tools ship neither XCTest nor swift-testing. They
  are fully offline. Logic covers formatting, meter state, ordering, cycle
  history, merging, scheduling and the cache; each provider suite runs its
  collector against synthetic fixtures in `Tests/Fixtures/`, a temporary
  `HOME`, fake `opencode`/`codex` scripts and an injected HTTP client, so no
  real account, Keychain or network is touched.
- **`--fixture`** (or `AGENTIC_APPLE_FIXTURE=1`) swaps the real collectors for
  the invented preview data in `--text` and `--json`. `AGENTIC_APPLE_FIXTURE=1`
  also runs the menu bar app itself on that data (reset times follow the real
  clock, and the cache goes to a temporary directory, never your real one):
  `AGENTIC_APPLE_FIXTURE=1 "dist/The Agentic Apple.app/Contents/MacOS/agentic-apple"`.
- **`--render-preview <dir>`** writes the bar, the panel and the composite
  preview, light and dark, at @2x, from the same invented data, plus extra
  states (empty panel, bar styles, edge cases), one small panel colored by how
  full and by pace (`panel-full-*`, `panel-pace-*`), every mark at bar and panel
  sizes (`marks.png`) and the 1200 × 630 social preview card
  (`social-preview.png`, also the repository's social preview). The images in
  `docs/images/` come from it.
- `build-app.sh` honors `VERSION` (default: the `VERSION` file),
  `BUILD_NUMBER` and `SCRATCH_PATH`.
- CI (`.github/workflows/ci.yml`) runs the self-test and builds the app bundle
  and the DMG on a macOS runner for every push to `main` and every pull
  request, and uploads both (the bundle zipped with `ditto` so the executable
  bit survives) as artifacts.
- **Releases are signed.** Once, before the first release, run
  `scripts/generate-update-key.sh` yourself: it creates an Ed25519 key, keeps
  the private half in `~/.config/the-agentic-apple/update-signing-key` (back it
  up), stores it as the Actions secret `UPDATE_SIGNING_KEY`, and appends the
  public half to `Sources/AgenticCore/Update/UpdateKeys.swift`. Commit that file.
- **Cutting a release:**
  1. bump `VERSION` (for example `0.2.1`) and add a `## 0.2.1 — <date>`
     section to `CHANGELOG.md`;
  2. commit and push to `main`;
  3. `git tag v0.2.1 && git push origin v0.2.1`.

  `.github/workflows/release.yml` then checks that the tag matches `VERSION`,
  that the secret is set and that its public key is in `UpdateKeys.swift`;
  runs the self-test; builds the DMG; signs it with
  `scripts/sign-update.swift`; verifies the signature against the committed
  trusted keys (so a mismatched key can never publish); and creates the GitHub
  release with the DMG and its `.sig` attached in one step, using that
  version's CHANGELOG section as the notes. Installed copies pick it up within
  six hours.

Layout:

```text
Package.swift                 macOS 14+, three targets
Sources/AgenticCore/          pure logic, no AppKit
  Model/Provider.swift        ProviderID, Limit, Activity, Money, Budget, Provider, CollectorContext
  Logic/                      meter state, ordering, OpenRouter cycle history, merge, schedule,
                              formatting, summaries, cache
  Providers/                  one collector per agent, plus Collector, Shell, HTTP, Sanitize
  Update/                     signed updates: UpdateKeys (trusted Ed25519 public keys) and the updater
Sources/AgenticApple/         the app (AppKit + SwiftUI)
  main.swift, App/            CLI modes, AppDelegate, Store (fetch lifecycle), settings, login item
  Bar/                        status item, bar view
  Panel/                      panel, agent sections, controls
  Settings/                   settings window and panes
  Marks/                      the monochrome agent marks as vector shapes
  Preview/                    --render-preview and the invented fixture
  Shared/                     DisplayState, palette
Sources/AgenticSelfTest/      offline test suites
Tests/Fixtures/               synthetic fixtures per agent
scripts/                      build-app, make-dmg, install, uninstall, test,
                              generate-update-key, sign-update.swift
docs/                         GitHub Pages site
```

### Adding a provider

1. Add a case to `ProviderID` (`Model/Provider.swift`), its `displayName`, and
   its place in `defaultOrder`.
2. Write `Providers/<Name>.swift`: a `ProviderCollector` that never throws,
   sets `available` only for a plan, key or usage, puts failures in `error`, and
   passes every outside string through `Sanitize`.
3. Register it in `Collector.all` and `Collector.live` (`Providers/Collector.swift`).
4. Add its mark to `Marks/MarkShapes.swift` and both switches in
   `Marks/ProviderMark.swift`.
5. Add its sign-in hint to `PanelEmptyState.paths` (`Panel/PanelView.swift`)
   and, ideally, an entry to `Preview/PreviewFixture.swift`.
6. Add a suite in `Sources/AgenticSelfTest/`, register it in that target's
   `main.swift`, and put synthetic fixtures under `Tests/Fixtures/<id>/`.

The show switch (`show<Id>`), ordering, settings and CLI pick it up from
`ProviderID.allCases`. Then update this README, `SECURITY.md` and `AGENTS.md`.

## Credits

- A port of [Agent Meters](https://github.com/crueber/omarchy-plugin-agent-meters)
  for Omarchy: its behavior, text, color rules and marks.
- The Claude and Codex sources are ported from Omarchy's own collectors,
  `omarchy-agent-usage-claude` and `omarchy-agent-usage-codex`, in
  [omacom/omarchy](https://github.com/omacom/omarchy).

If The Agentic Apple saves you a surprise rate limit, consider
[sponsoring](https://github.com/sponsors/crueber).

## License and trademarks

[MIT](LICENSE). Claude and Anthropic are trademarks of Anthropic; Codex and
OpenAI are trademarks of OpenAI; Grok and xAI are trademarks of their
respective owner; Antigravity and Google are trademarks of Google LLC;
OpenCode and OpenRouter are trademarks of their respective
owners; Apple and macOS are trademarks of Apple Inc. The marks in this
repository are traced monochrome geometry used only to identify the service
each meter belongs to. This project is not affiliated with any of them.
