# mira

Max's summon-on-demand panel, public. The menu bar item was dropped on 2026-12-13: a panel summoned when needed is enough, and the menu bar's logic was too complex to be worth keeping (with the bar gone, MaxBar became Mira in 1.7.0: "look!" in Spanish and Italian, and the star whose name is Latin for "wonderful", which brightens and fades from view). The whole product is four files in `Sources/Mira/`: `main.swift` (launch), `App.swift` (state, switches, hot key, the floating panel window), `Monitor.swift` (readings), `Panel.swift` (the SwiftUI view). Keep it that small: every feature has to earn its lines, and nothing may run while the panel is hidden (no timers, polling, or observers), except the one-shot idle timer of Display Off After 10s while that is on, and Sleep's two notification observers from the press until the first sleep after ten minutes awake. Readings start when the panel shows and stop when it hides.

## Essential variable

- Keep Awake: `pmset -g assertions | grep Mira` shows a `PreventUserIdleSystemSleep` assertion named `Mira` while checked, and none after unchecking.
- Sleep (the button, or ⌃⇧⌘S while the panel is up): a second after the last input `pmset -g log` shows `Software Sleep` (sent at once, a mouse move 0.1 s later cancelled it, 2026-12-24 22:17), and until the lid opens no `DarkWake` line names `centauri-beta` (Bluetooth; about one a minute with Bluetooth left on, 2026-12-23: asleep 18% of 194 min; off by hand, 2026-12-24: 99% of 84 min; the first two real uses of the button or key, 1.9.0, 2026-12-25: 99% of 70 min and 98% of 62, no such line, against nine in 18 min of ordinary idle sleep between them). After the screen wakes, Bluetooth is on again. Closing the lid after pressing it wakes the Mac for a moment and must switch Bluetooth off again.
- Display Off: `pmset -g log | grep "Display is turned off"` gains a line a second after the last input following the click.
- Display Off After 10s: with it checked and no input for 10 s, that same line appears about 10 s after the last input, again after every wake; never while `pmset -g assertions` lists a `PreventUserIdleDisplaySleep` or `NoDisplaySleepAssertion` from anything but an agent (`agentHolds` in `App.swift`; agents' holds are ignored since 2026-12-24, after the agent Chrome had held it for two hours). Codex Computer Use lights the screen itself when it acts, and Mira does not turn it off again until there has been input.

- Readings: with the panel up, the numbers change every second and match `top -l 2 -s 1 -o cpu` within a few points (`ps` gives a recent average, and has no kernel_task); after it hides, Mira's CPU time (`ps -o time= -p $(pgrep -x Mira)`) stops growing.
- ⌃⇧⌘M (summon, then put away with the same key): from any app the panel appears without activating Mira; the key again, Esc, or a click elsewhere hides it.

## Performance

Both response time and resource use are to be as low as they can go. Measured on Max's Mac (2026-12-13) with a scratch harness that compiles these sources and shows the panel off screen (`task_info` footprint, `getrusage` CPU):

| | 1.5.0 | 1.6.0 |
|---|---|---|
| CPU while the panel is up | ~34% of a core (SwiftUI ring animation 19%, `top` 15%) plus a 1 s burst as `top` starts | ~4% (app 1%, `ps` ~2.8%) |
| CPU and processes on screen | after 1–2 s | processes in ~0.15 s, CPU split after 1 s |
| Footprint hidden, after use | 22.5 MB | 19.5 MB |

What holds these numbers: no SwiftUI animation in the panel (each frame re-lays out the whole hosting view), one `ps -A -r -o pid=,%cpu=,ucomm=` per second (`comm` doubles its cost), and the panel kept after hiding (releasing it frees nothing, SwiftUI keeps its memory, and rebuilding costs ~35 ms). The first summon after launch builds the panel, ~85 ms; pre-building it at launch would cut that to ~10 ms but hold ~12 MB from login even on days the panel is never opened.

## Release

Max's Mac runs exactly the published release, never a local build.

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Contents/Info.plist`, commit, push `main`.
2. `make release` (`asc notarize mira`, from `max1874/apple-developer`) writes `build/Mira-<version>.dmg` and its `.sha256`.
3. `gh release create v<version> build/Mira-<version>.dmg build/Mira-<version>.dmg.sha256`.
4. `make install` downloads that release and replaces `/Applications/Mira.app`.

## Icon

A switch pushed on, whose knob is a lamp (RoomBridge's logo, taken over on 2026-12-27; it replaced the ∞ from the MaxBar days). Drawn in `design/icon-light.svg` and `design/icon-dark.svg`; `design/AppIcon.icon` is made from them with the `render-icon` skill (`icon.ts package`, after removing the tile's `rx`), and `make app` compiles it.
