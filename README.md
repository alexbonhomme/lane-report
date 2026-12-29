# Lane Report

A macOS menu-bar app that aggregates CI/CD status onto one board — a
status lamp in the menu bar, a popover with per-pipeline detail when
you click it.

- **GitHub Actions** — workflow runs, expandable to per-job status
- **Forgejo Actions** — workflow runs, expandable to per-job status
  (self-hosted forge)
- **Cloudflare Workers** — latest deployment + Workers Builds status

A check mark when it ships, an X the moment it doesn't — the lamp is
a template image, so it follows the menu bar theme like the other
status items. Native failure notifications; tokens live in the macOS
Keychain.

## Requirements

- macOS 14+ (developed on macOS 26 Tahoe — see notes below)
- Xcode
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Build & run

```bash
xcodegen
xcodebuild -project LaneReport.xcodeproj -scheme LaneReport build
```

or open `LaneReport.xcodeproj` in Xcode and ⌘R.

The app lands in
`~/Library/Developer/Xcode/DerivedData/LaneReport-*/Build/Products/Debug/Lane Report.app`.
Launch it — a status lamp appears in the menu bar.

## Tests

```bash
xcodebuild -project LaneReport.xcodeproj -scheme LaneReport test
```

## Usage

Click the menu-bar lamp to toggle the board:

- Each row shows the latest run for a watched repo/worker — status
  icon, workflow, branch, commit, run number, age.
- GitHub discovery lists one item per repo (latest run across all
  workflows) plus one per active workflow (`repo · Release`) — watch a
  workflow lane when e.g. release runs would otherwise hide behind
  newer CI runs on the repo lane.
- **Click a row** to expand last-run details. GitHub and Forgejo rows
  list every job of the run (Forgejo via its actions/tasks list);
  Cloudflare rows show run metadata.
- **Gear icon / ⌘,** opens Settings; **Quit** exits.

### Configuration (Settings → Providers)

| Provider   | What it needs |
|------------|----------------|
| GitHub     | `gh auth token` if the gh CLI is logged in, otherwise a PAT (`repo` scope) |
| Forgejo    | Base URL + token; tries `git credential fill` for the host first |
| Cloudflare | Account ID + API token. For Workers Builds the token must be **user-owned** (My Profile → API Tokens); account-owned tokens 401 on Builds endpoints |

Tick the discovered repos/scripts to watch them. Poll interval is
configurable (default 60 s). The menu-bar lamp reflects the **latest
build** by default — lanes still queued or running always outrank
finished ones (their timestamp freezes while they wait/execute) —
Settings → General → "Menu-bar icon" can switch
it back to **worst status** (one red lane keeps the lamp red).
**Open at login** drops a per-user LaunchAgent
(`~/Library/LaunchAgents/com.alexbonhomme.lane-report.plist`) that runs
`open -b com.alexbonhomme.lane-report`.

Tokens are stored owner-only in
`~/Library/Application Support/LaneReport/secrets.json` (0600).

## How it works

- `LaneReport/StatusBarController.swift` — owns the `NSStatusItem` and
  an `NSPopover` hosting the SwiftUI board.
- `LaneReport/AppState.swift` — polling loop, per-provider refresh,
  status fan-out to the icon + notifications.
- `LaneReport/Providers/` — one `StatusProvider` per backend plus a
  shared `HTTPClient`.
- `LaneReport/Services/` — config persistence (`ConfigStore`), secrets
  (`SecretsStore`), credential discovery (`CredentialSources`),
  notifications, login item (`LaunchAgent`).
- `LaneReport/Views/` — `BoardView`, `ProviderSection`, `PipelineRow`,
  `SettingsView`.
- `Helper/main.swift` + `scripts/build_helper.sh` — a ~120-line
  standalone binary compiled into the bundle's Resources (see below).
- `scripts/render_icon.swift` — renders `AppIcon.appiconset`.

### The macOS 26 status-item gate (why the helper exists)

Tahoe gates status items owned by **bundled** apps behind
"Allow in the Menu Bar" — and on affected machines the grant never
takes effect: the item is placed but parked in a dead slot at the
screen's right edge (`isVisible=true`, never composited). Unbundled
processes bypass the gate entirely (verified experimentally across
signing configurations).

So: `StatusBarController` creates the bundled item first and checks
its button's window frame after ~2.5 s. If it's parked/offscreen it
copies `lane-menubar` out of the bundle to
`~/Library/Application Support/LaneReport/` and execs it — the helper
owns the *visible* `NSStatusItem` and relays status/clicks through
`DistributedNotificationCenter` (`deliverImmediately`, since queued
posts coalesce during event-tracking). The helper self-terminates if
the parent app dies.

## Troubleshooting

**Keychain prompts on every launch.** Each ad-hoc rebuild produces a
new code signature, so an "Always Allow" grant only applies to that
binary. Click *Always Allow* per credential prompt — or sign builds
with a stable identity to make grants stick.

**Icon is a gray dash.** Status push raced the helper's observer —
it corrects itself on the next poll (or immediately if the helper
re-posts `ready`).

**Popover opens under nothing / after a Space switch.** Already
handled in code, but if you find a new dead-click path: logs are in
`log show --predicate 'subsystem == "com.alexbonhomme.lane-report"'`
(category `statusitem`; the helper logs under `.helper`).

## Contributing

Issues and PRs welcome. The codebase is small and deliberately
conventional — a few pointers:

- `project.yml` is the source of truth for the Xcode project — run
  `xcodegen` after adding files; never commit `*.xcodeproj` edits by
  hand.
- Keep new providers behind the `StatusProvider` protocol and add
  decoding/status-mapping tests in `LaneReportTests/` — the live APIs
  are mocked from JSON fixtures there.
- The helper is compiled standalone (`scripts/build_helper.sh`) — it
  must not import app code; keep its icon drawing in sync with
  `StatusBarController.renderIcon`.
- `Helper/` IPC is `NSDistributedNotificationCenter` — always post
  with `deliverImmediately: true` (queued posts drop under load).

## License

[MIT](LICENSE)
