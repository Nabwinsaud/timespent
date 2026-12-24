# Timespent

Where did the day go? A small menu bar app for Mac that shows when your Mac was awake, asleep or off,
and which apps you spent your time in.

<p>
  <img src="docs/day-light.png" width="380" alt="Timespent in light mode, with sample data">
  <img src="docs/day-dark.png" width="380" alt="Timespent in dark mode, with sample data">
</p>

- Useful from the first minute: it fills in the past week from the history macOS already keeps.
- Today's awake time, always in the menu bar.
- The last seven days, one click away.
- One bar for the whole day: active, away, asleep and off. Point at it for exact times.
- Top apps, battery through the day, longest sleep and longest stretch of work.
- Away starts after 5 minutes without input. Watching a video does not count as away.
- Everything stays on your Mac. No account, no network access, no permissions needed.

Needs macOS 14 or newer, on Apple silicon or Intel.

## Install

```sh
brew install --cask nabwinsaud/tap/timespent
```

If Homebrew says the tap isn't trusted, run `brew trust nabwinsaud/tap` first.

Then open Timespent once. It opens by itself at every login; you can turn that off in
System Settings > General > Login Items.

Timespent isn't notarized by Apple yet. The Homebrew install clears the download quarantine for you, so it
opens normally. If you download `Timespent.zip` from [Releases](https://github.com/Nabwinsaud/timespent/releases)
instead, macOS blocks the first launch: go to System Settings > Privacy & Security and click **Open Anyway**.

Or build it yourself with the Xcode command line tools:

```sh
git clone https://github.com/Nabwinsaud/timespent.git
cd timespent
./build.sh install
```

## Good to know

- It records app names only: never websites, window titles or files.
- For days before it was installed, it knows sleep, screen and battery times, but not which apps you used.
- "Not tracked" means the Mac was on, but Timespent was not running.
- Tools that keep the screen on, such as `caffeinate -d`, look the same as a video.
- The history is a text file in `~/Library/Application Support/Timespent`. **Delete History** removes it.

## Code

`Recorder.swift` listens to macOS, `Timeline.swift` turns events into a day, `DayView.swift` is the look.
The rules are explained in [PLAN.md](PLAN.md). `./test.sh` runs the tests, and `./check.sh` compares the
recorded sleep times with macOS's own log.

## License

[MIT](LICENSE)
