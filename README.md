# NoteAI E2E

End-to-end tests for the Note AI Android app. One script (`run.sh`) drives the whole flow on a connected device and spits out an HTML report.

## Why Maestro

Tried a few options before settling on Maestro.

Appium works but you spend half a day getting the server, drivers and capabilities lined up before you write a single test. Espresso is fast but it's Java/Kotlin only and you have to ship the test apk with the app. Detox is RN-flavoured and the app is Flutter.

Maestro is a single binary and the tests are just YAML. Anyone on the team can read what the test does without knowing Java or Selenium. It also reads Flutter's `content-desc` semantics out of the box, which matters here because Flutter doesn't expose `resource-id`s — Appium's XPath story on Flutter is rough.

Other things that helped:
- auto-waits on every command (no `Thread.sleep` everywhere)
- built-in retry on flake
- `--format junit` for CI, no plugin
- you can prototype interactively with `maestro studio`

If we ever outgrow it (parallel device sharding, complex assertions on response payloads), we'd reach for Appium. Right now we don't need that.

## What's in here

```
flows/
  full-e2e.yaml         the main happy-path flow
  subflows/             smaller pieces, kept for reference
test-assets/
  note_test.m4a         28s synthetic audio for the upload step
reports/                generated, gitignored
run.sh                  the orchestrator
```

## Setup

You need Java 11+, `adb`, Maestro and Allure. On a Mac:

```bash
brew install openjdk@17 android-platform-tools allure
curl -fsSL "https://get.maestro.mobile.dev" | bash
```

Maestro installs into `~/.maestro/bin` — add it to your PATH if your shell doesn't pick it up.

Quick sanity check:

```bash
adb devices       # should list at least one "device"
maestro --version
allure --version
```

The Note AI apk needs to be installed on the device beforehand (sideload or Play Store).

## Running it

Plug in a phone with USB debugging on, or fire up an emulator. Then:

```bash
./run.sh
```

That's it. The script:

1. checks a device is attached
2. finds the package name (looks for `noteai` / `note.ai` in third-party packages)
3. pushes the test audio to `/sdcard/Download/` and triggers a media scan
4. runs `flows/full-e2e.yaml` with a clean app state
5. takes 12 screenshots along the way
6. produces JUnit XML and an Allure HTML dashboard
7. updates `reports/latest-allure` to point at the newest run

Takes about 1m 30s — most of that is waiting for the audio to transcribe and the translation to come back.

If autodetection misses the package, override it:

```bash
NOTE_AI_APP_ID=com.hubx.noteai ./run.sh
```

### What the flow actually does

1. launch app (clean state)
2. Get Started → Terms of Use → back
3. Get Started → Privacy Policy → back
4. Continue through onboarding (handles 1 or 2 screens depending on build)
5. Land on Home, check `Note AI`, `All Notes`, `Record`, `New Note`
6. New Note → Upload Audio → system picker → pick `note_test.m4a`
7. Wait for transcription, open the note, check Note Tools
8. Translate → Albanian → Done
9. Wait for translated note in the list, open it
10. Quiz → wait for the first question to render

### Running flows by hand

If you're iterating on a flow:

```bash
maestro test flows/full-e2e.yaml -e APP_ID=com.hubx.noteai
maestro studio                                  # interactive
```

Don't forget the `-e APP_ID=…` — Maestro doesn't pick up the shell env var on its own.

## Reports

Each run goes into `reports/run-YYYYMMDD-HHMMSS/`:

- `junit.xml` — feed this into CI
- `screenshots/` — `01-launched.png` through `12-quiz-generated.png`
- `debug/` — Maestro's full log plus a screenshot per command, useful when something fails
- `allure-html/` — the dashboard

To open the latest report:

```bash
open reports/latest-allure/index.html
```

Or if you want Allure's local server:

```bash
allure open reports/latest-allure
```

The dashboard has the usual stuff — pass/fail, duration trends, per-step breakdown, retries, a timeline. Environment data (package, device model, Android version, Maestro version) is filled in automatically. History is kept across runs in `reports/.allure-history/` so the trend graphs actually mean something after the second run.

### CI

Rough sketch for GitHub Actions:

```yaml
- run: ./run.sh
- uses: actions/upload-artifact@v4
  if: always()
  with:
    name: allure-report
    path: reports/latest-allure
```

## When things break

A few things that have bitten us:

- **No device found.** `adb devices` shows nothing — replug, accept the RSA prompt, or start the emulator.
- **Package not detected.** Pass `NOTE_AI_APP_ID=…` explicitly.
- **`Unable to launch app undefined`.** You ran `maestro test` directly without `-e APP_ID=…`. Use `run.sh` or pass the flag.
- **File picker label.** Selector matches `Ses|Audio`. If your device locale shows something else, add it.
- **Transcription timeout.** Default wait for the note to land in the list is 2 min. Slow network → bump it.
- **Flutter content-desc is multi-line.** The Translate tile is literally `"Translate\nConvert notes into other languages"`. Always match with regex, never exact text.
- **Onboarding screens vary.** The flow uses `runFlow: when: visible:` for each onboarding page so it doesn't matter if the build skips one.

## Notes for whoever maintains this next

- The audio file is regenerated with macOS `say` + `ffmpeg`. Keep the script content deterministic — the quiz step assumes specific phrases.
- Selectors are text-based. If the copy changes in the app, update the regex. Don't switch to coordinates, they break the moment someone rotates the device.
- Allure keeps the last 20 runs in history by default. The trend chart needs at least 2 runs to draw anything.
- Safe to delete `reports/run-*` whenever. Don't delete `.allure-history` unless you want to lose the trend.
