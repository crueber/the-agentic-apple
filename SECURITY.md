# Security

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting on this repository
(**Security → Report a vulnerability**) instead of a public issue. Include the
app version (`agentic-apple --version`), your macOS version, what you observed,
and the smallest reproduction you can. You should get an acknowledgement within
a few days.

## Trust model

The Agentic Apple is an unsandboxed, ad-hoc-signed, non-notarized menu bar app
that runs as you. It can read what you can read. Build it from this repository
(`scripts/install.sh`) and review changes like any other tool that handles your
agent credentials. A build downloaded from elsewhere has no Apple notarization
vouching for it; prefer building from source, or the DMG attached to this
repository's GitHub releases.

From 0.2.0 an installed copy also updates itself from those releases (see
[Updates](#updates) below). Every update must carry a signature from a key
compiled into the copy you already run, so the trust you placed in that copy
is what admits the next one. Turn this off with the **Install updates
automatically** setting (`autoUpdate`).

## Updates

### Signing keys

- Releases are signed with **Ed25519** (CryptoKit `Curve25519.Signing`). The
  signature, `The-Agentic-Apple-<version>.dmg.sig`, is the base64 of a
  signature over the exact bytes of `The-Agentic-Apple-<version>.dmg`.
- The public keys the app accepts are the base64 raw keys listed in
  `Sources/AgenticCore/Update/UpdateKeys.swift` (`UpdateKeys.trusted`),
  compiled into the app. There is **no runtime override**: no setting,
  environment variable, file or argument can add a key or change where the app
  looks for updates. With an empty list the app installs nothing.
- **Key custody.** `scripts/generate-update-key.sh` (run once by the
  maintainer) generates the key pair, writes the private key to
  `~/.config/the-agentic-apple/update-signing-key` (directory `0700`, file
  `0600`, outside the repository) and stores it as the GitHub Actions secret
  `UPDATE_SIGNING_KEY` over stdin. The private key is never printed, never on a
  command line and never committed. In CI it reaches
  `scripts/sign-update.swift` only through the environment of the signing
  steps.
- **Release gate.** `.github/workflows/release.yml` refuses to publish unless
  the tag equals `VERSION`, the secret is set, its public key is in the
  committed `UpdateKeys.swift`, and the signed DMG verifies against that file.
  The DMG and its `.sig` are uploaded in the same `gh release create` call.
- **Rotation.** Installed copies trust only the keys compiled into them, so a
  new key must first reach them in a release signed with the old one:
  1. `scripts/generate-update-key.sh --rotate` writes a new private key to
     `~/.config/the-agentic-apple/update-signing-key.next` and **appends** its
     public key to `UpdateKeys.trusted`. The `UPDATE_SIGNING_KEY` secret keeps
     the old key.
  2. Commit and release: that bridging release trusts both keys and is signed
     with the old one, so every installed copy accepts it.
  3. `scripts/generate-update-key.sh --activate` switches the secret to the new
     key and keeps the old one as `update-signing-key.old`. Keep the old public
     key in the list until every installed copy has updated past the bridging
     release, then remove it.

  A compromised key is retired the same way, but copies that never update
  past the bridging release keep trusting it: say so in a security advisory.
- **Lost key.** Without a trusted private key no further update can be
  installed automatically; users must install the next release by hand.

### What the app checks before installing

1. The release comes from `api.github.com` (this repository's
   `releases/latest`). Drafts and prereleases are ignored; the tag must be a
   plain version strictly newer than the running one, and the release must
   carry both `The-Agentic-Apple-<version>.dmg` and its `.dmg.sig`.
2. Both assets are downloaded over HTTPS into a fresh `0700` work directory
   (files created exclusively, mode `0600`). The first URL and every redirect
   must be on `github.com` or `*.githubusercontent.com` (at most five hops);
   anything else is refused. No cookies, cache or credentials. The signature is
   capped at 4 KB and the disk image at 64 MB, and the size must match the one
   the release lists.
3. The signature must verify against one of `UpdateKeys.trusted` over the whole
   downloaded file **before anything mounts it**. With no trusted keys the
   app installs nothing.
4. The image is attached read-only (`hdiutil attach -readonly -nobrowse
   -noautoopen`) at a private mount point and always detached again. It must
   hold exactly one `.app` (a real directory, not a symlink), whose
   `Info.plist` has the bundle ID `com.crueber.agentic-apple` and a version
   equal to the release's and **strictly newer** than the running copy. This
   in-bundle check is the replay defense: an older, validly signed release
   cannot be served to downgrade you.
5. `codesign --verify --deep --strict` on the mounted app; then
   `ditto --noqtn` to a hidden staging folder beside the installed bundle
   (same volume). The updater removes the quarantine attribute only from that
   verified staged copy; it does not otherwise touch Gatekeeper or any other
   file. The staged copy is verified with `codesign` again, and its own
   `agentic-apple --version` must print the expected version.
6. The installed bundle is renamed to a hidden backup and the staged copy
   renamed into its place. If any step fails, the old app is restored and the
   staged copy removed. The app then relaunches: it asks LaunchServices to start
   the new bundle as a new instance (passing only its own PID, in
   `AGENTIC_APPLE_RELAUNCH_AFTER`), and quits once that launch is confirmed; the
   new instance waits for the old PID to exit before its single-instance check.
   Only if LaunchServices refuses does the fixed `/bin/sh` helper below take
   over. The new version removes the
   backup and any leftover staging folder when it starts.

### Where it never installs

Only an installed copy in a writable Applications folder (`/Applications` or
`~/Applications`) updates itself. A copy run from a disk image, a translocated
path or `dist/`, `swift run`, the command-line modes (`--text`, `--json`, …)
and the self-test never install an update. Where the folder is not writable,
a manual check only reports the new version.

## What the app reads

| Agent | Read | Never read |
| --- | --- | --- |
| OpenRouter | a management key from `OPENROUTER_MANAGEMENT_KEY`, else the app's own Keychain item `com.crueber.agentic-apple.openrouter-management-key` (via `/usr/bin/security`); without one, `OPENROUTER_API_KEY`; the configured auth file or `OPENROUTER_AUTH_FILE`; OpenCode's `auth.json`; the output of `opencode auth export` | the full key label (only a key's `name`, or four trailing characters, are shown) |
| OpenCode | the active `opencode` sign-in in `opencode.db`'s `credential` table (access token or key, expiry, console server, workspace id and name), through `/usr/bin/sqlite3 -readonly`; otherwise the local API through `opencode api --standalone GET /api/experimental/usage/limits` (or an already-running OpenCode service); `opencode.db` message counts and token sums | message text, other integrations' credentials, the renewal token's use |
| Grok | `~/.grok/auth.json`'s `https://auth.x.ai` entry: `key`, `expires_at` and `user_id` only; `~/.grok/logs/unified.jsonl` (the billing snapshot line and its `ver`); `~/.grok/sessions/**/usage.json` (numeric ledgers); Grok Bot's small cached `*.blob` JSON and the weekly-usage `*.kblob` entry (≤ 64 KB) | the email, name and other profile fields, prompts, responses, Grok Bot's session or cookies |
| Codex | `~/.codex/auth.json`: `auth_mode`, whether an API key field is non-empty, and the ChatGPT `access_token` and `account_id` for the direct request (only when the store is the file, the sign-in is ChatGPT and the token's `exp` has not passed); `cli_auth_credentials_store` in `~/.codex/config.toml`; otherwise the app-server's rate-limit answer | the refresh token's use, Codex's Keychain item |
| Claude | the Keychain item `Claude Code-credentials` (via `/usr/bin/security`) or `~/.claude/.credentials.json`; the tier in `~/.claude.json`; today's transcripts under `~/.claude/projects/**/*.jsonl` | — (transcripts are parsed in memory; only counts and id hashes are kept) |
| Antigravity | running Antigravity `language_server_macos*` loopback Connect-RPC (`127.0.0.1`, `GetUserStatus` / `RetrieveUserQuotaSummary` / `GetCommandModelConfigs`); when not running and Antigravity is installed, the Keychain item `gemini` / `antigravity` (via `/usr/bin/security`), the CLI's `antigravity-oauth-token` or `oauth_creds.json` under `~/.gemini/antigravity*`; when that sign-in has lapsed, the answer of `agy -p /usage --output-format json` | conversation files, prompts, responses, refresh token values |

No prompt text, response text or session content is stored or displayed.

With **Keep at the left end of the menu bar** (`keepLeftmost`) on, the app
also reads the level and bounds of on-screen windows
(`CGWindowListCopyWindowInfo`) about every 30 seconds and after an app
launches, to see whether another menu bar item sits left of its own. It reads
no window names or screen contents and needs no Screen Recording permission.

## Credentials

- **Read-only.** Keys and tokens are read at request time, held in memory for
  that request, and dropped. The app never refreshes any agent's sign-in
  (Claude, Codex, Grok and OpenCode use each renewal token once, so a refresh
  here would sign the agent out; Antigravity's is left to Antigravity too),
  never writes any credential back, and never stores one in its cache, its
  defaults domain or a log. The one credential the app writes is the
  OpenRouter management key you paste into Settings, and only to the Keychain
  (below).
- **Never on a command line.** No key or token is passed as an argument to
  any process. `security find-generic-password -w` prints the Claude
  credential to the app over a pipe.
- **Header only.** The OpenRouter key is sent only in an HTTPS
  `Authorization` header to `openrouter.ai`; Claude's access token only in one
  to `api.anthropic.com`; Codex's access token (and `ChatGPT-Account-Id`) only
  in one to `chatgpt.com`; Grok's key only in one to `cli-chat-proxy.grok.com`;
  OpenCode's sign-in only in one to `opencode.ai`; Antigravity's OAuth access
  token (fallback only) only in one to `daily-cloudcode-pa.googleapis.com`;
  Antigravity's ephemeral local CSRF nonce only in `X-Codeium-Csrf-Token` to
  `127.0.0.1`. Every collector request carrying an `Authorization` header is
  checked against an exact-host allowlist (`UsageHosts`: `openrouter.ai`,
  `api.anthropic.com`, `chatgpt.com`, `cli-chat-proxy.grok.com`, `opencode.ai`,
  `cloudcode-pa.googleapis.com`, `daily-cloudcode-pa.googleapis.com`; HTTPS,
  default port, no user info) and refused before sending otherwise, so a URL
  read from a file (OpenCode's console server) cannot take a token elsewhere.
  Error text from OpenRouter is scrubbed of the key before it is displayed.
- **OpenRouter management key.** Optional; pasted into **Settings → Advanced**
  (a secure field) or exported as `OPENROUTER_MANAGEMENT_KEY`. **Save** trims
  it, accepts only letters, digits and `-_.~+/=:` (so it is always one token
  for the command below) and a sane length, and has **`/usr/bin/security`
  create the item**: `security -i` (interactive) is started with no arguments
  but `-i`, and two commands are written to its **stdin** —
  `delete-generic-password -s com.crueber.agentic-apple.openrouter-management-key -a default`
  and `add-generic-password -U -s … -a default -l "…" -w <key>` — so the key
  never appears on a command line or in the process list. The result is a
  generic password in the **login Keychain** whose creator and trusted
  application is `security`. That matters: an item created by the app itself
  is bound to the app's ad-hoc signature (its partition list), so every read
  by `security` would prompt, and the signature changes with every update.
  The collector reads the item with `security find-generic-password -s … -a
  default -w` (key on stdout) **once per launch** and keeps it in memory;
  Save and Remove update that copy. A refused read is remembered for the run
  (no repeated prompts) and Settings asks to re-save the key. Settings checks
  that the item exists with `find-generic-password` *without* `-w` (no secret,
  no prompt) and shows `•••• saved`. The app no longer uses the Security
  framework at all. **Save** also sends the
  key once to `GET /api/v1/keys` to verify it. **Remove** runs
  `security delete-generic-password -s … -a default`.
  The key is never written to the defaults domain, the cache, the update log,
  an error, `--json`/`--text` output or the `Provider` model; errors from
  OpenRouter are scrubbed of it. When a management key is set it replaces the
  inference key entirely (the inference key is not even looked up), and a
  failing management key is reported, never silently replaced.
- **Keychain.** The Claude item is read through Apple's `/usr/bin/security`
  so the user's **Always Allow** applies to that system tool rather than to an
  ad-hoc signature that changes on every rebuild. Denying access is safe: the
  app falls back to the credentials file or leaves Claude out.
- **Never printed.** `agentic-apple --text` and `--json` print display data
  only; the OpenRouter key appears at most as a three-character tail
  (`key …2eb`).

## Network access

The app makes requests of its own to these destinations (plus local loopback):

- OpenRouter:
  - `GET https://openrouter.ai/api/v1/key`
  - `GET https://openrouter.ai/api/v1/credits` (optional)
  - with a management key instead: `GET https://openrouter.ai/api/v1/keys?offset=N`
    (at most 10 pages per refresh, and once when you click **Save**) and
    `GET https://openrouter.ai/api/v1/credits`; for the N-month baseline (none
    when the usage meter is off), at
    most once per month and launch (the result is cached):
    `GET https://openrouter.ai/api/v1/analytics/meta` and
    `POST https://openrouter.ai/api/v1/analytics/query` with
    `Content-Type: application/json` and a fixed-shape body
    (`{"metrics":["<cost metric>"],"granularity":"month","time_range":{…}}`,
    under 16 KB). POSTs follow the same rules as GETs.
- Anthropic: `GET https://api.anthropic.com/api/oauth/usage`
- OpenAI (Codex, while its saved ChatGPT sign-in is valid):
  `GET https://chatgpt.com/backend-api/wham/usage`
- xAI (Grok, while its saved sign-in is valid):
  `GET https://cli-chat-proxy.grok.com/v1/billing?format=credits`, and for a
  unified-billing account `GET https://cli-chat-proxy.grok.com/v1/billing` (its
  monthly included quota)
- OpenCode (while its saved sign-in is valid):
  `GET https://opencode.ai/zen/go/v1/usage` and
  `GET https://opencode.ai/console/api/policies/current-budgets`
- Google Antigravity:
  - primary (when running): loopback Connect-RPC (`127.0.0.1:<port>` only;
    self-signed TLS trusted strictly for `127.0.0.1`, 5 s timeout, 1 MB cap) to
    `/exa.language_server_pb.LanguageServerService/{GetUserStatus,RetrieveUserQuotaSummary,GetCommandModelConfigs}`
  - fallback (when not running and installed): `POST https://daily-cloudcode-pa.googleapis.com/v1internal:{loadCodeAssist,retrieveUserQuotaSummary,fetchAvailableModels,retrieveUserQuota}`
- GitHub, for updates (about 2 minutes after launch, then every 6 hours, only
  when `autoUpdate` is on; or when you choose **Check for Updates…**):
  - `GET https://api.github.com/repos/crueber/the-agentic-apple/releases/latest`
  - the release's `.dmg` and `.dmg.sig` from `github.com`, redirected to
    `release-assets.githubusercontent.com`

The usage requests go through an ephemeral `URLSession`: HTTPS only, redirects
not followed, no cookies, no URL cache, a 15-second timeout and a 1 MB
response cap. The update requests are HTTPS only, follow redirects only to
`github.com` and `*.githubusercontent.com`, send no cookies, credentials or
identifiers beyond a generic `User-Agent` (`TheAgenticApple-Updater`), and are
size-capped (4 KB signature, 64 MB disk image).

`opencode` (its local API, its standalone server, `auth export`), the Codex
app-server and `agy` make their own requests under their own credentials when the app
starts them. There is no telemetry and no analytics; the update check sends
nothing about you or your agents.

## Processes the app starts

| Executable | Arguments | When |
| --- | --- | --- |
| your login shell (`$SHELL`, else `/bin/zsh`) | `-l -i -c` with a fixed script printing `PATH` and an allowlist of variables | once per launch, in its own session with no terminal, bounded by a timeout |
| `/usr/bin/security` | `find-generic-password -s "Claude Code-credentials" -w` | each refresh |
| `/usr/bin/security` | `find-generic-password -s gemini -a antigravity -w` | fallback when Antigravity is installed but no local language server answered |
| `/bin/ps` | `-ww -eo pid=,args=` | each refresh, to locate a running Antigravity `language_server_macos*` (loopback listening ports are read socket-only via `libproc` without inspecting files or mounts) |
| `/usr/bin/security` | `find-generic-password -s com.crueber.agentic-apple.openrouter-management-key -a default -w` | once per launch, unless `OPENROUTER_MANAGEMENT_KEY` is set |
| `/usr/bin/security` | `find-generic-password -s … -a default` (no `-w`) | when Settings shows the key's status |
| `/usr/bin/security` | `-i`, with `delete-generic-password …` and `add-generic-password -U … -w <key>` on stdin | when you click **Save** |
| `/usr/bin/security` | `delete-generic-password -s … -a default` | when you click **Remove** |
| `/usr/bin/sqlite3` | `-readonly -json -cmd ".timeout 2000" <opencode.db> <fixed query>` | each refresh, when OpenCode's store exists |
| `opencode` | `api --standalone GET /api/experimental/usage/limits`; only if that fails, `service status` and, when the background service is already running, `api GET …`; `auth export openrouter`, `auth export` | when OpenCode's direct request can't be used (no valid saved sign-in, or it failed); `auth export` when OpenRouter needs a key |
| `codex` | `-s read-only -a on-request app-server` | when Codex is signed in to a plan and the direct request can't be used (Keychain store, expired token, refusal); shut down after it answers |
| `agy` | `-p /usage --output-format json --print-timeout 20s`, in an empty folder under the temporary directory | when Antigravity is installed, no language server answered and its saved sign-in has lapsed but is renewable (*Limits paused*); never for a missing or refused sign-in; at most once every 10 minutes; a client command (no model turn); 30 s timeout; each run adds one log file under `agy`'s own log folder |
| `mise` | `which codex` with `MISE_OFFLINE=1` | when no real `codex` is on the search path |
| `/usr/bin/hdiutil` | `attach -readonly -nobrowse -noautoopen` and `detach` of the downloaded disk image, only after its signature has verified | during an update |
| `/usr/bin/codesign` | `--verify --deep --strict` on the mounted app, then `--verify` on the staged copy | during an update |
| `/usr/bin/ditto` | `--noqtn` copy of the new app from the image to the staging folder | during an update |
| the staged `agentic-apple` | `--version` | during an update, to confirm the staged version |
| `/usr/bin/open` | launch the updated app | after an update, only if LaunchServices refused the direct relaunch |
| `/bin/sh` | a fixed relaunch helper script (no outside text in it) that waits for the old copy to quit, then opens the new one | fallback only, as above; it outlives the app by design |

Processes are started directly with an argument list; no outside text is ever
interpolated into a command (the only shells involved are the fixed `PATH`
probe and the fixed relaunch helper above). Each, except the relaunch helper that must outlive the app, has a
timeout (killed after it), stdin closed or fed a fixed payload, and output
capped (8 MB stdout, 256 KB stderr); children run in their own process group,
which is killed as a whole on timeout. Collector children also *disclaim macOS
privacy (TCC) responsibility*: each, and anything it starts, answers for itself.
Otherwise a long-lived process a tool starts on first use (plain `opencode api`
auto-starts OpenCode's background service; the app therefore uses
`--standalone` and never starts that service) would make macOS attribute all of
that tool's later work to The Agentic Apple and show privacy prompts such as
"would like to access data from other apps" in its name. The updater's own
tools (`hdiutil`, `codesign`, `ditto`, the relaunch helper) keep the app's
identity. The app itself only reads the paths listed above. The login-shell probe imports only `PATH`
and the variables listed in the README (`OPENROUTER_API_KEY`,
`OPENROUTER_MANAGEMENT_KEY`, `CODEX_HOME`,
`CLAUDE_CONFIG_DIR`, …); their values are never logged. It runs your shell's
startup files once; if that is not acceptable, launch the app from a context
whose `PATH` already holds your tools and set the command paths in Settings.

The `opencode`, `codex` and Grok home paths in Settings are yours to set; the
app runs whatever executable you point it at.

## What the app writes

- `~/Library/Caches/com.crueber.agentic-apple/` — directory mode `0700`,
  files `0600`, written atomically:
  - `usage.json`: displayed numbers, plan labels, statuses, hints and errors
    (sanitized), reset times and window lengths, activity counts, the masked
    OpenRouter key label, the OpenRouter previous-cycle baseline, and dynamic
    thresholds' held readings (`paceLocks`: agent id, window key, reset time,
    percent used and share of time elapsed);
  - `claude-activity.json`: today's incremental transcript scan — transcript
    file paths, sizes, byte offsets, counts and 64-bit FNV hashes of message and
    request ids. No text.
- The user defaults domain `com.crueber.agentic-apple` (settings only).
- The login Keychain item `com.crueber.agentic-apple.openrouter-management-key`
  (account `default`), only when you save an OpenRouter management key, and
  deleted by **Remove**. `scripts/uninstall.sh` leaves it; delete it with
  `security delete-generic-password -s com.crueber.agentic-apple.openrouter-management-key -a default`.
- A login item, when you turn on **Launch at Login** (`SMAppService`).
- `~/Library/Logs/The Agentic Apple/update.log` (directory `0700`, file
  `0600`, rotated at 256 KB with one `.1` kept): what the updater did —
  versions, steps, PIDs and plain error text. Never a key, token or agent data.
- During an update only: the downloaded image and signature, and the mount
  point, in a fresh `0700` directory under the temporary folder, removed
  afterwards; and a hidden staging copy of the new app
  (`.The Agentic Apple.update-<hex>.app`) and backup of the old one
  (`.The Agentic Apple.backup-<hex>.app`) beside the installed bundle. A failed
  update restores the old app and removes the staging copy; after a
  successful one the new version removes the backup when it starts.

`scripts/install.sh` additionally writes the app bundle to `~/Applications` (or
`$INSTALL_DIR`) and a symlink at `~/.local/bin/agentic-apple`.

## Text and inputs

Every string that comes from a file, a command or a network response is
bounded and neutralized before display (control characters removed, angle
brackets replaced). Percentages are clamped to 0–100, numbers must be finite,
collection sizes are bounded, files are size-checked before they are read, and
the cache is re-sanitized when it is loaded. A cache with timestamps from the
future is distrusted.

## Preview images

`docs/images/*.png` are rendered offline by `agentic-apple --render-preview`
from an invented fixture compiled into the app. No real key, account,
workspace, spend, credit or usage figure appears in them, and the renderer
touches no agent, Keychain, cache or network. Every test fixture under
`Tests/Fixtures/` is synthetic as well.

## Supported versions

Only the latest release is supported. Installed copies from 0.2.0 on update
themselves (unless `autoUpdate` is off); 0.1.0 has no updater, so install
0.2.0 by hand once. A copy built from source picks up fixes from `main` with
`git pull && scripts/install.sh`.
