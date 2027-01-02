# Chpok! (iOS)

A native iOS port of the classic bubble-shooter game at [bubbleshooter.com](https://www.bubbleshooter.com/): the original's engine logic (deployed in an iframe from `https://cdn.bubbleshooter.com/games/bubbleshooter-game/`) is ported 1:1 to a deterministic, unit-tested Swift core, driving a SwiftUI + SpriteKit front end. The site was the starting point only; the game's look and feel now evolve according to the app owner's own requirements rather than mirroring the site.

## Requirements

- Xcode 26 (developed/tested with Xcode 26.6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) — generates `BubbleShooter.xcodeproj` from `project.yml`; the generated project is not checked into git
- iOS 17+ simulator or device

## Commands

The project is built, tested and run through the scripts in `scripts/`. Each one is self-contained (`cd`s to the repo root itself) and targets a fixed simulator: iPhone 17 Pro, bundle id `com.dimazhuravlev.chpok`.

| Script | What it does |
|---|---|
| `scripts/build.sh` | Regenerates the Xcode project (`xcodegen generate`) and builds the `BubbleShooter` app for the simulator (Debug). Log: `build/xcodebuild-build.log`. |
| `scripts/run-sim.sh [path-to-.app]` | Boots the simulator, opens `Simulator.app`, installs and launches the app, and saves a screenshot to `build/screenshots/`. Defaults to the app produced by `build.sh`. |
| `scripts/run-gameover-demo.sh` | Same as `run-sim.sh`, but launches with `-showGameOverDemo` so the app opens straight into the fullscreen game-over screen (sample data) instead of a fresh board — useful for eyeballing that screen without playing a match to the end. |
| `scripts/test-core.sh` | Runs the core engine's unit tests (`swift test` in `Packages/BubbleShooterCore`). |
| `scripts/test-ui.sh` | Builds and runs the UI test bundle (`BubbleShooterUITests`) on the simulator via `xcodebuild test`. Log: `build/xcodebuild-test.log`. |
| `scripts/testflight.sh` | Archives and uploads to TestFlight with an App Store Connect API key, no Xcode UI and no certificates; what the TestFlight workflow runs. `--archive-only` stops before signing. |
| `scripts/make-app-icon.py` | Draws the app icons, one per palette set: a circle of one set color on another (each set's `icon` pair in `PaletteSets.swift`; the sets sheet draws the same icons in-app, `AppIconView`). The default set — the first in `PaletteSet.all` — gets the primary icon, the others alternate icons the app switches to with the set. Re-run after adding a set or changing its colors or icon pair. |

Run them in that rough order (`test-core` → `build` → `test-ui` → `run-sim`) for a full check of a change.

### Installing on a physical iPhone

Simulator builds are intentionally unsigned. To install on a real device: run `xcodegen generate` (or any script above, which does this for you), open the generated `BubbleShooter.xcodeproj` in Xcode, select your iPhone as the run destination, and press **Run**. Automatic signing (`DEVELOPMENT_TEAM = Z55ZV5538M`) provisions and signs the app; the first run may need you to trust the developer certificate on the device under Settings → General → VPN & Device Management.

## Release

Version and build number are set in `project.yml`, under the `BubbleShooter` target's settings: `MARKETING_VERSION` (the user-facing version shown in the App Store, e.g. `1.0`) and `CURRENT_PROJECT_VERSION` (the build number). The build number is set by hand — bump `CURRENT_PROJECT_VERSION` before every new upload to TestFlight; App Store Connect rejects a re-upload of the same build number for a given version.

### Publishing to TestFlight from GitHub

No Mac needed: the **TestFlight** workflow (`.github/workflows/testflight.yml`) archives, signs and uploads on GitHub's macOS runners.

Once, set three repository secrets (Settings → Secrets and variables → Actions) from an App Store Connect API key — a *team* key with the **Admin** role, which signing for distribution needs (App Store Connect → Users and Access → Integrations → App Store Connect API):

| Secret | What |
|---|---|
| `ASC_KEY_ID` | The key's ID |
| `ASC_ISSUER_ID` | The issuer ID, shown above the list of keys |
| `ASC_KEY_P8` | The whole text of the downloaded `.p8` file, `BEGIN`/`END` lines included |

Then, for every upload: bump `CURRENT_PROJECT_VERSION` in `project.yml` on `main`, and run Actions → TestFlight → **Run workflow**. The **Build** workflow (`.github/workflows/build.yml`) runs the core tests and a simulator build on every push.

### Publishing to TestFlight from a Mac

Requires a paid Apple Developer account connected in Xcode (Settings → Accounts) and an app record already created in App Store Connect for bundle id `com.dimazhuravlev.chpok`.

Signing for distribution is picked automatically: `project.yml` sets `CODE_SIGN_STYLE: Automatic` and `DEVELOPMENT_TEAM`, with no `CODE_SIGN_IDENTITY` override for `iphoneos`. With automatic signing, Xcode itself chooses the right certificate type for the build it's doing — `Apple Development` when running on a device, `Apple Distribution` when archiving for release. There should never be a manual certificate-type pin in the project again; if archiving still signs with `Apple Development`, that means no distribution certificate exists yet (Xcode Organizer's Distribute App flow, or `-allowProvisioningUpdates` with an authenticated account, creates one).

1. Bump `CURRENT_PROJECT_VERSION` in `project.yml` (App Store Connect rejects re-uploading a build number already used for the current `MARKETING_VERSION`).
2. Run `scripts/archive.sh`. It regenerates the project, builds a Release archive with `xcodebuild archive`, and drops it in Xcode's standard archives folder (`~/Library/Developer/Xcode/Archives/<date>/`) so it shows up in Organizer automatically. It prints `ARCHIVE=<path>` on success.
3. Open Xcode → Window → Organizer → Archives, select the new archive, and click **Distribute App**.
4. Follow the Organizer flow (App Store Connect → Upload); resolve any certificate/profile prompts there — the script deliberately does not sign for distribution or upload anything itself.
5. Wait for the build to finish processing in App Store Connect, then assign it to a TestFlight group.

## Architecture

- **`Packages/BubbleShooterCore`** — a platform-independent Swift package with the game engine (no UIKit/SwiftUI/SpriteKit imports). `GameEngine` advances state on a fixed **15 ms** tick (`GameConsts.tickMs`), driven by a single `TimerQueue` that replaces the original's one-Phaser-timer-per-bubble scheme with an equivalent deterministic global tick. State changes are reported as a stream of `GameEvent`s (score changed, bubble removed, game over, …) for the app layer to consume. `GameEngine` can be created fresh or restored from a `GameSnapshot`, and is covered by its own test target, `BubbleShooterCoreTests`.
- **`App`** — the iOS app. `GameViewModel` (`ObservableObject`) owns the `GameEngine`/`GameScene` pair and republishes their state to SwiftUI views (`RootView`, `HUDView`, `GameOverScreen`). `GameScene` (SpriteKit) renders the board and turns taps into shots. `GameSaveStore` persists the single in-progress match as JSON under Application Support; `GameViewModel` loads it on launch and saves on backgrounding/turn resolution.
- **`UITests`** — `SmokeUITests` (app launches), `GameplayUITests` (tap-to-fire, Restart resets the board, gameplay screenshot), `PersistenceUITests` (save/resume across a relaunch), `PaletteSheetUITests` (the background slider follows the finger; the icon carousel picks the set in its middle).

## Game rules and constants (from the original)

- Board: **17 columns × 9 starting rows**, **6** bubble colors.
- A shot fires when the finger lifts, toward the lift point — unlike the original, which fires on pointer-*down*.
- A landing cluster of same-colored, ceiling-connected bubbles pops once it reaches **3+** bubbles.
- Score per popped bubble: **`ceil(k/3)`**, where `k` is the bubble's 1-based position within the cluster (1, 1, 1, 2, 2, 2, 3, …).
- Bubbles left disconnected from the ceiling after a pop ("hanging") are swept separately and score a flat **10** each.
- **5** starting lives; each miss costs one life; once lives reach 0, a miss instead adds **`1 + (colors currently absent from the board)`** new row(s) at the top: the board first slides down to make room, then the new bubbles appear one by one in a quick wave, left to right, each fading in as it drops the last little way into its cell.
- Winning (board fully cleared) doubles the score: final = `score + bonus`, with `bonus = score`.

The full derivation of these rules — every timer, coordinate formula and quirk — was written up while porting and is kept outside this repository.

## Deliberate deviations from the original

- **Loss boundary is measured from the cannon**, not the original's hardcoded `boardCoordY > 14 && pixelY > 470` (a fixed offset from the top of its 800×600 canvas). The port derives the equivalent thresholds from the cannon's own Y position instead, so the loss line scales with the on-screen layout rather than being pixel-fixed — a conscious choice made for the full-screen portrait layout below.
- **Layout**: portrait only; the board is stretched to fill the screen beneath the HUD header, instead of the original's fixed 800×600 desktop canvas. The status bar is hidden; in its place, either side of the Dynamic Island, sit `settings` (the palette-sets sheet: background slider and a carousel of the app icons, one per set, in the set's colors on the current background and going round without end, where the ring in the middle works as a magnifying glass (an icon is enlarged only where it is inside the ring) and the icon resting in it is the set in play; a long press on it opens the color editor) and `restart`, and the header below holds only the lives, centered; no score is shown anywhere, the game-over screen gives the time over a background pulsing through the set's colors, pure white and pure black left out.
- **Board in and out**: a new match's board pours in from the top of the screen, row after row from the bottom, and only then do the lives, `settings` and `restart` fade in; Restart first collapses the board, bubbles falling off row after row from the bottom like hanging ones do in play. A resumed match just fades in. The scene is drawn up under the header to make room for the pour, and out over the board's side margins to the screen edges, so a bubble at a wall is never cut off.
- **Release = shoot**: the shot goes off when the finger lifts, toward the lift point, so a press can be slid to adjust the aim; the original fires on pointer-down. An aim line in the color of the bubble in the cannon shows the path of a bank shot — one that bounces off a wall — while the finger is down; a straight shot gets no line. It is drawn as if by hand with a 1 pt pen (`HandDrawnLine`): each stretch bows by up to a quarter of a bubble and trembles, and the ink varies, but the bounces and the end are exactly where the shot's are. Every press draws a slightly different line, which quivers by a hair while it is up.
- **Flatter shots**: a shot can go out up to 82° from straight up (8° above the horizontal; the original stops at 75°), and aiming reaches down to 24 units above the cannon (64 before).
- **Wall bounce**: a flight step that crosses a wall is folded back at it, so the bubble leaves the wall from the point it hit at the mirrored angle; the original clamped x onto the wall and kept the overshoot in y, sliding the bubble up to half a bubble along the wall first.
- Board uses true hexagonal packing: row height is 32·√3/2 ≈ 27.71 instead of the original's 32, so all six neighbours of a cell are exactly one bubble diameter apart and the rows have no gaps between them.
- Bubbles are drawn 30 px wide on a 32 px grid with no stroke, leaving an even 2 px gap, with a glass look borrowed from the iOS 26 app icon (lighter top, darker bottom, a thin light rim, `BubbleNode`); the background is pure black by default; a slider in the palette-sets sheet (`settings`) — a thick capsule whose inner capsule fills it with the black-to-white range, stretching and springing under the finger with haptics (`CapsuleSlider`) — moves it through greys to pure white, and the bubble colors adapt to it (`BackgroundAdaptation`): on black they are exactly as authored.
- Rows alternate 17 and 16 bubbles so both board edges are straight; the parity reference flips with every dropped row, so the board keeps its silhouette and no longer shifts sideways.

## Not ported

- Sound.
- The original's dev cheats (Space/Q hotkeys to change the ready bubble's color or drop the last row).
- Dead/unreachable code identified in the original while reading it (unused constants, the unreachable "add high score" name-entry flow, `banBubbleFromShooting`, the always-zero recoil offset, etc.).
- The Top 10 high-score screen.
- Any menu: the app opens straight into the board. Only the current in-progress match is ever persisted (no history), Restart acts immediately without a confirmation prompt, and winning starts a brand-new match from scratch.
