# Lane Report

macOS menu-bar app that aggregates CI/CD status on one board:

- **GitHub Actions** — workflow runs
- **Forgejo Actions** — workflow runs (self-hosted forge, e.g. `git.abc-lab.dev`)
- **Cloudflare Workers** — latest deployment per script + Workers Builds status

Green when it ships, red the moment it doesn't. Native failure
notifications; tokens live in the macOS Keychain.

## Requirements

- macOS 14+
- Xcode + [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build & run

```bash
xcodegen
open LaneReport.xcodeproj          # or:
xcodebuild -scheme LaneReport build
```

The generated `Lane Report.app` lands in
`~/Library/Developer/Xcode/DerivedData/LaneReport-*/Build/Products/Debug/`.
Launch it — a status icon appears in the menu bar.

## Tests

```bash
xcodebuild -scheme LaneReport test
```

## Configuration

Click the menu-bar icon → gear button (or `⌘,`):

- **GitHub**: tries `gh auth token` first; otherwise paste a PAT
  (`repo` scope).
- **Forgejo**: base URL + token. Tries `git credential fill` for the
  configured host first (reuses your osxkeychain git credentials).
- **Cloudflare**: account ID + API token. For Workers Builds status the
  token must be *user-owned* (My Profile → API Tokens); account-owned
  tokens work for deployments but Builds calls return 401.

Tick discovered repos/scripts to watch them. Poll interval is
configurable (default 60 s).

## Icon vanished? (macOS 26 Tahoe)

Tahoe keys menu-bar visibility on the item's *name*. Anonymous items
(plain `MenuBarExtra`, unnamed `NSStatusItem`) register as `Item-N`
and can get flagged hidden — the "Allow in the Menu Bar" toggle does
not always re-enable them. Lane Report therefore uses a manual
`NSStatusItem` with `autosaveName = "LaneReportStatusItem"`, which
gets a stable named identity the visibility flag sticks to.

When hidden, the app still runs and notifications still fire — it
refuses to self-terminate on system hide.

If it ever gets flagged hidden again:

```sh
defaults write com.alexbonhomme.lane-report \
  "NSStatusItem VisibleCC LaneReportStatusItem" -int 1
killall ControlCenter cfprefsd   # flush the pref cache, else it reverts
# then relaunch the app
```

(the `killall` is essential — without it cfprefsd overwrites the
write with the system-cached `0`.)
