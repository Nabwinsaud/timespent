# Timespent: implementation plan

A menu bar app that shows where the day went, and when the Mac was awake, asleep or off.
Local only. No account, no permission prompts.

## What macOS gives without permissions

| Need | Source | Permission |
|---|---|---|
| Sleep / wake | `NSWorkspace` `willSleep` / `didWake` | none |
| Shutdown, restart, log out | `NSWorkspace` `willPowerOff` (cannot tell the three apart) | none |
| Was the Mac off? | `kern.bootsessionuuid`: a new value means a new boot | none |
| Battery and charger | `IOKit.ps` change notification | none |
| App in front | `NSWorkspace.frontmostApplication`, `didActivateApplication` | none |
| Idle time | `CGEventSource.secondsSinceLastEventType` | none |
| Video playing | `IOPMCopyAssertionsStatus`, `PreventUserIdleDisplaySleep` | none |

- Background wakes are frequent: often hundreds a week, some only 2 seconds long.
- `pmset -g log` keeps about a week of system history. Its text format is undocumented, so the app
  uses it only once, on first launch, to fill in the days before it was installed. `check.sh` compares against it.
- App names from before the install would need Full Disk Access, so they are left out.
- Xcode is not needed: Command Line Tools, Swift Package Manager and `build.sh` are enough.

## Rules for the time line

Every moment has exactly one state.

| State | Meaning |
|---|---|
| Awake, active | Awake, with input in the last 5 minutes or a video playing |
| Awake, away | Awake, but no input for 5 minutes, screen locked, screen off, or another user is in front |
| Asleep | From `sleep` to the next `wake` |
| Off | From the last sign of life to the next boot |
| Not tracked | Same boot, but Timespent was not running. Never shown as Off |

1. **Awake time** in the menu bar and the headline is active + away: how long the Mac was awake.
   The main screen shows active time below it. App time counts active time only.
2. **Away starts at the last input**, not 5 minutes later. Those 5 minutes are taken back from the app.
3. **Background wakes are sleep.** Everything between `sleep` and `wake` is ignored except "still here".
4. **Off** starts at `powerOff` if nothing followed it, otherwise at the last "still here". It ends at the
   boot time, not when the app opened. A cancelled shutdown is visible because events continue after it.
5. **Battery dies during sleep:** asleep until the last "still here", then off. Background wakes refresh
   "still here", so this is approximate, and the bar should not pretend otherwise.
6. **Midnight:** store raw events and cut them into days only when displaying. A sleep from 23:00 to 07:00
   gives 1 hour to one day and 7 to the next. A day starts at `Calendar.startOfDay`; it can be 23 or 25 hours.
7. **Clock and time zone:** each event stores local time with its UTC offset plus a steady counter that
   runs during sleep and ignores clock changes. Within one boot, durations come from the counter.
   Days are shown in the Mac's current time zone.
8. **Video:** while an app keeps the display on, Away is not started. Limit: a tool such as
   `caffeinate -d` looks the same as a video.

## Data

`~/Library/Application Support/Timespent/`

- `events.jsonl`: one JSON object per line, append only, flushed to disk on every event.
- `macos-history.jsonl`: the days before the install, imported once. Awake there means the screen was on.
- `last-seen.json`: overwritten every minute. Keeps 1,440 useless lines a day out of the log.

A readable text file is enough for this volume (roughly tens of MB a year), needs no database, and you can
check it by eye. If loading ever feels slow, split it by month.

Delete history: confirm, remove the files, start again from now. Nothing is imported again.

## Code

| File | Job |
|---|---|
| `EventLog.swift` | Write and read events and "still here"; survive a half-written last line |
| `Attention.swift` | Decide whether somebody is at the Mac |
| `Recorder.swift` | Listen to macOS and turn notifications into events |
| `SystemHistory.swift` | Import the week macOS already recorded |
| `Timeline.swift` | Pure functions: events in, segments and days out. The rules above live here, with tests |
| `DayView.swift` | Main screen |
| `TimespentApp.swift` | Menu bar item, login item |

## Status

Version 1 is built. Still to confirm on a real Mac: close the lid a few times, shut down once, then run
`./check.sh`. The times should agree with macOS within a few seconds.

## Later, in this order

1. **Where was I?** After 15+ minutes away or asleep, show the last apps; a click activates one.
2. **Battery.** The day chart is already there. Sessions are the stretches between charger events. Drain is % per hour; charging is left out.
   Wording: "in use while draining", never "caused by".
3. **Peak hour, first wake, last sleep.** All computed from existing segments.
4. **Week view.** The strip of seven days is already there. Next: seven full bars, stacked.

None of these needs a change to what is recorded, so history collected from today stays useful.

## Risks

- **Not notarized:** a direct download is blocked on first launch. The Homebrew cask clears the quarantine.
- **App force-quit:** that time becomes "not tracked". The app cannot know what happened.
- **Mac sleeps so fast that `sleep` is not logged:** The app compares the steady counter with one that stops during sleep, and adds the missed sleep.

## Not included
Websites, window titles, file names, projects, timesheets, billing, sync.
