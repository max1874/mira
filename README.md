# Mira

A tiny macOS panel you summon when you need it: glance at CPU, memory and the busiest processes, keep the Mac awake, turn the display off, put it to sleep for the bag. No Dock icon, no menu bar icon, no settings window, no network, no dependencies.

Press **⌃⇧⌘M** anywhere and the panel appears where Spotlight does; press it again, hit Esc, or click elsewhere and it is gone. Opening Mira from Finder or Spotlight shows it too.

It reads nothing until it is shown. Stats and iStat Menus sample the system around the clock to draw live numbers in the menu bar; Mira samples only while its panel is up, once a second, like Activity Monitor with its window open, and stops the moment the panel goes away.

| In the panel | What it does |
|---|---|
| Readings | CPU (user, system, load average), memory (app, wired, compressed, swap, pressure) and the five processes using the most CPU, including system ones such as `kernel_task` and `WindowServer`. |
| Keep Awake | Holds a power assertion so the Mac does not idle-sleep while you are away. The display still turns off on its own schedule; closing the lid still sleeps. Off at every launch. |
| Display Off After 10s | Turns the displays off after 10 seconds without keyboard or mouse input, unless a video, call or game is holding the display on. Screenshots and screen control by AI agents (Chrome capturing a page, Codex Computer Use) do not count. Your own System Settings timeout is never changed: switch this off and it applies again. Remembered across launches. Uses one timer wakeup per 10 seconds while on, none while off. |
| Open at Login | Adds Mira to Login Items; started at login it stays out of sight until ⌃⇧⌘M. |
| Sleep | **⌃⇧⌘S** while the panel is up, or the button. Once keyboard and mouse have been still for a second, it turns Bluetooth off, puts the Mac to sleep, and turns Bluetooth back on when the screen next wakes. The Apple menu's Sleep leaves Bluetooth on, and on an M5 MacBook Pro it then woke the closed Mac about once a minute; with it off the Mac slept 99% of the time. While it sleeps a Bluetooth keyboard or mouse cannot wake it. Uses private IOBluetooth functions; if macOS drops them, it only sleeps. |
| Display Off | Turns every display off (`pmset displaysleepnow`) once keyboard and mouse have been still for a second. The Mac keeps running. Summoning the panel again calls it, or Sleep, off. |
| Activity Monitor | Opens Activity Monitor for the full picture. |

Menus follow the system language (English, 简体中文).

## Install

Download the DMG from [Releases](https://github.com/max1874/mira/releases/latest) and drag Mira to Applications. Signed with Developer ID and notarized. Requires macOS 14 or later.

## Build

```sh
make app   # build/Mira.app, ad-hoc signed
```

Check Keep Awake is working: `pmset -g assertions | grep Mira`.

## License

MIT
