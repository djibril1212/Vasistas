<div align="center">

<img src="docs/assets/hero.png" alt="Vasistas: your agents, on your real iPhone" width="100%">

**Computer use for your real iPhone: the agents on your Mac see it, touch it and type in it.**

[What it does](#what-it-does) · [The app](#the-app) · [Install](#install) · [Connect your agent](#connect-your-agent) · [Read this first](#read-this-first)

</div>

iPhone Mirroring isn't available in the European Union. Vasistas gives your
coding agent (Open Code, Claude Code, or any MCP client) a way into your phone
anyway, using only Apple's developer tools: a small test runner on your own
iPhone, reached over the encrypted developer connection.

A *vasistas* is the little window in a door you peek through.

## What it does

| Tool | What the agent can do |
| --- | --- |
| `phone_status` | Check whether the session is ready, stopped or blocked without reading the screen or starting a session |
| `phone_inspect` | Search named controls and values by text or kind, with positions and keyboard state, without a screenshot |
| `phone_screen` | Get a screenshot, the named buttons, icons and fields, and other text, with positions |
| `phone_tap`, `phone_swipe`, `phone_pinch` | Tap, long press, double tap, drag, zoom with two fingers |
| `phone_type` | Type into a field, empty it first, erase characters |
| `phone_gesture` | Go back, app switcher, notifications, Control Center, Spotlight |
| `phone_scroll_to`, `phone_wait_for` | Scroll until something shows, wait for it to appear or leave |
| `phone_read_list` | Scroll through a list or a conversation and bring all its text back |
| `phone_home`, `phone_open_app`, `phone_close_app`, `phone_apps` | Move between apps |
| `phone_open_url` | Open a web address or an app link |
| `phone_rotate`, `phone_press`, `phone_siri` | Turn the screen, press volume, Action or camera, ask Siri |
| `phone_clipboard_read`, `phone_clipboard_write` | Move text between phone and Mac |

Every action returns the screen that followed, once it stops moving, so the
agent doesn't have to ask.

## The app

<div align="center">
<img src="docs/assets/window.png" alt="The Vasistas app: a sidebar, the iPhone screen in the middle, the agent's recent actions on the right" width="820">
<br>
<sub>The Mac app, showing a made-up iPhone app.</sub>
</div>

`./scripts/make-app.sh --install` puts **Vasistas** in `~/Applications`
(`vasistas view` opens the same thing from the Terminal):

- **iPhone**: the live screen. Click to tap, drag to swipe, type and paste from
  your keyboard. Back, home, app switcher, rotation and pause float under the
  screen, both clipboards are in the toolbar, and everything is also in the
  menu bar. Press **⌘O** to search installed apps by name or bundle identifier.
  Choose a result with the arrow keys and press Return
  to open it. The list is discarded when the picker closes.
- **Find on iPhone** (⌘F) highlights named controls in a still copy of the
  mirror. Search stays on your Mac. Move between results with ↑ and ↓,
  refresh with ⌘R and close with Escape. Selecting a result never taps it.
- **Activity**: what your agents did.
- **Agents**: connect Open Code, Claude Code or Codex in one click.
- **Setup**: what is missing, and a button to set up your iPhone.
- **In the menu bar**: pause the agents while the window is closed.

The screen refreshes a few times a second; it is not a video stream, and there
is no sound.

Vasistas follows your Mac's light or dark appearance. It uses Liquid Glass on
macOS 26 and iOS 26 or later when built with Xcode 26 or later, and the
standard look everywhere else.

Open **Vasistas** on your iPhone to check whether a session is active.
The panel follows the phone’s language (English or French) and text size.
When offline, opening the icon leaves the phone disconnected. Start a session
from the Mac. **Stop access** (*Bloquer l’accès*) blocks screen reading and
control even across session restarts, until you tap **Allow again**
(*Autoriser à nouveau*) on the phone. Vasistas also
checks access before using Apple's tools to list apps or transfer clipboard
text. An operation already sent to iOS may finish after you press Stop.

To switch to another iPhone or signing team, choose **Stop Runner**, update
**Setup**, then choose **Start Runner**. Each session belongs to one device.

The history holds the last 100 actions in `~/.vasistas`, on your Mac only. It
keeps the names that were tapped, never what was typed or copied.
`vasistas history clear` erases it.

## Read this first

- **Screenshots go to your AI provider.** Whatever is on screen while the agent
  works, messages and notifications included, is sent to the model. Free
  models often keep what they receive.
- **The agent can do what you can do** on the unlocked phone. It is told to ask
  before sending, buying or deleting, but that is an instruction, not a lock.
  Watch it.
- **Full autonomy is yours to turn on.** In the app's Settings, or with
  `vasistas autonomy full`, agents stop asking first. A message or a web page
  that misleads one can then make it act in your name. It is off by default.
  As with pause, an agent that can run shell commands could flip the switch.
- **Pause is not a security boundary.** It refuses the tools above, but an
  agent that can run shell commands could undo it. **Stop access** on the
  iPhone blocks Vasistas tools. It cannot stop an agent with shell access
  from using other developer tools directly.

## Requirements

- A Mac with macOS 14 or later and Xcode.
- An iPhone with iOS 17 or later, in Developer Mode.
- An Apple account signed in to Xcode. A free one works: the runner's signature
  lasts 7 days and is renewed at a later start. It counts towards the few apps
  a free account can install on one phone.

Tested so far on one setup: macOS 27 and Xcode 27.3, with an iPhone on iOS 27.3
by cable for seeing, tapping, swiping, typing, opening apps and the clipboard.
The newer tools (gestures, zoom, rotation, lists, links, Siri, the Stop button)
have been tried on an iOS 18.1 simulator, not yet on a real iPhone. Hardware
buttons have not been tried at all. Reports are welcome.

## Install

**[Download Vasistas 0.3.0](https://github.com/djibril1212/Vasistas/releases/tag/v0.3.0)**,
an early release: `Vasistas.dmg` for the Mac, `Vasistas.apk` for Android. Drag
the Mac app onto Applications, then allow it in *System Settings → Privacy &
Security → Open Anyway*, since it isn't notarized by Apple. Do steps 1 and 2
below, then use its **Setup** page. To build it yourself instead:

1. Connect the iPhone by cable, unlock it and trust the Mac. Turn on
   *Settings → Privacy & Security → Developer Mode*.
2. In Xcode, add your Apple account (*Settings → Accounts*). If you never ran
   an app of your own on the phone, do it once so Xcode creates a certificate.
3. In Terminal:

```sh
sudo DevToolsSecurity -enable        # lets Xcode tools drive the phone
git clone https://github.com/djibril1212/Vasistas.git
cd Vasistas
swift build -c release
mkdir -p ~/.local/bin && cp .build/release/vasistas ~/.local/bin/
~/.local/bin/vasistas setup          # run from the Vasistas folder
~/.local/bin/vasistas start          # with the phone unlocked
```

Or build the app (`./scripts/make-app.sh --install`) and use its **Setup** and
**Agents** pages instead of the last two commands and the next section.

`./scripts/make-app.sh --dmg` makes `.build/Vasistas.dmg`, for Apple and Intel
chips, to give to someone else. It isn't notarized by Apple, so on another Mac
the first opening is refused: go to *System Settings → Privacy & Security* and
choose **Open Anyway**. The app still needs Xcode to reach an iPhone.

The first time, iOS may ask you to trust your developer profile in
*Settings → General → VPN & Device Management*. Keep the folder where it is:
the runner is built from it. `vasistas doctor` says what is missing.

## Connect your agent

Open Code 1.x, in `~/.config/opencode/opencode.json` (use your full path):

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "vasistas": {
      "type": "local",
      "command": ["/Users/you/.local/bin/vasistas", "mcp"],
      "enabled": true
    }
  }
}
```

Claude Code:

```sh
claude mcp add --scope user vasistas -- ~/.local/bin/vasistas mcp
```

Then ask for something: *"Open Calculator on my iPhone and compute 12 × 34."*

The runner starts by itself on the first request and stops after 30 minutes
without one. **Stop Runner** or `vasistas stop` also turns off automatic
reconnection for the mirror and agents. Choose **Start Runner** or run
`vasistas start` to reconnect. This leaves the iPhone's access switch alone.

## Android (early)

The same tools can drive an Android 11 or later phone, without Xcode or a
developer account. Tried so far on one emulator, a Pixel 7 Pro on Android 13,
never on a real phone.

```sh
./scripts/make-apk.sh                      # needs the Android SDK, no Gradle
adb install .build/Vasistas.apk
```

On the phone, open Vasistas and turn it on in *Accessibility*. Then connect it one
of two ways, and run `vasistas start`.

**Over Wi-Fi**, without a cable or USB debugging (newer than 0.3.0: build it from
here). On the phone, choose **Connect over Wi-Fi**. On the Mac, pair it from the
**Setup** page or with:

```sh
vasistas setup --android --wifi            # or add the address the phone shows
```

Both show the same six digits: say so on both. They would differ if someone on the
network stood in between. From then on everything goes through TLS 1.3. The Mac
only talks to the certificate it saw that day, whose key stays in the phone's
keystore, and the phone only obeys that Mac. It listens on its Wi-Fi address
alone, once a computer is paired, and **Forget** on the phone ends that. While it
waits for a computer, no agent can touch it, so none can answer for you.

**By cable**, with USB debugging on:

```sh
vasistas setup --android
```

There the app only listens to the phone itself, and the Mac comes in through adb.
Only adb can hand it the key made for each session, and both ends prove they hold
that key before a command is sent.

**Stop access** works as on an iPhone, either way. Closing an app, rotation and the
voice assistant aren't there yet. Android shows a notice each time the clipboard is
read. A locked phone refuses everything.

## Command line

```
vasistas setup | doctor | status [--json]
vasistas start | stop | view | mcp | pause | resume | history [clear]
vasistas autonomy [ask | full]
vasistas screen [file.jpg] | read
vasistas inspect [--kind KIND] [--limit N] [TEXT]
vasistas tap X Y | tap TEXT | swipe X1 Y1 X2 Y2
vasistas tap --kind KIND LABEL
vasistas find TEXT | wait TEXT | type TEXT
vasistas back | home | apps | open BUNDLE | close BUNDLE | url LINK
vasistas gesture NAME | pinch in|out | rotate WAY | press BUTTON | siri TEXT
vasistas clipboard [TEXT]
```

Use `vasistas status --json` in scripts. It reports the runner state and the
Mac’s agent pause separately, for example `{"agentsPaused":false,"runner":"ready"}`.
Checking status never starts a session or extends its idle timeout with the
current runner. A ready runner does not guarantee that the phone is unlocked.

Try `vasistas inspect --kind field` to find text fields, or
`vasistas inspect --kind button general` to find “Général” in French Settings.
The equivalent MCP call is `phone_inspect` with `{"kind":"button","query":"general"}`.
It reads only the visible controls iOS names, omits password values and
returns up to 60 matches by default (1–200). A search can start a session.
Use `phone_screen` for text or icons that the app leaves unnamed.

To tap a single named control, use `vasistas tap --kind button general` or
`phone_tap` with `{"kind":"button","text":"general"}`. Vasistas reads the
current labels twice and requires the same single control in both readings,
ignoring case and accents. Partial labels and field values cannot trigger the tap.
The MCP action still returns the screen afterwards.

Vasistas allows up to two seconds for local text recognition per image.
macOS prepares its accurate model once for each new version of Vasistas, which
can take a minute. A separate process does it while the fast mode reads.
If the accurate model stalls, it tries Vision’s fast mode within that time.
If neither can read the image, the screen report marks the missing text.
Text taps, list reading and searches that depend on the image stop there.

## Limits

- The phone must be unlocked. Vasistas can't enter your passcode or pass
  Face ID, and can't confirm a payment. For long tasks, set *Settings → Display & Brightness → Auto-Lock*
  to a longer delay, and put it back afterwards.
- Don't use the phone while an agent is working on it: you would be tapping
  against each other.
- Some screens are blank in screenshots (protected video, some secure fields).
- Names come from what each app tells VoiceOver. Where an app says nothing,
  the agent has the picture and the text read from it, which misses icons and
  single characters.
- Apps and web pages choose their own names, so a button can be named other
  than what it shows. The agent gets the picture too, but it can be fooled.
- Opening a link can take a while before iOS says it is done.
- Touch, typing and element names rely on private XCTest interfaces, so a new
  iOS or Xcode can break them.

## How it works

```
agent ── MCP ──▶ vasistas (Mac) ── developer tunnel ──▶ runner (iPhone, XCUITest)
                       └── devicectl: app list, clipboard
```

The runner is a UI test that stays open and listens for commands. It only
accepts connections arriving through Apple's developer tunnel that carry the
random key made at each start. Nothing goes through a server of ours; there is
none. State and logs are in `~/.vasistas`.

## Develop

```sh
swift test
swift run vasistas-art readme docs/assets   # redraw the pictures above
swift run vasistas-art pages /tmp/pages      # every page and sheet, light and dark
```

For an end-to-end check, choose a dedicated iPhone simulator in Xcode,
copy its identifier and run `./scripts/check-simulator.sh SIMULATOR-UDID`.
This builds the runner, runs the Swift suite including the launcher test,
then verifies a live XCTest session and its idle shutdown while polling
`status`. It accepts both ready and locally blocked simulators. The check
uses a temporary Vasistas home, leaves the test host on that simulator and
never needs a signing team or a connected iPhone.

To include the launcher integration test, prepare a disposable simulator
build. This test replaces the generated host executable and verifies its
signature and linked frameworks. It does not boot a simulator.

```sh
derived=$(mktemp -d)
xcodebuild build-for-testing -project Runner/VasistasRunner.xcodeproj \
  -scheme VasistasRunner -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived"
VASISTAS_TEST_HOST="$derived/Build/Products/Debug-iphonesimulator/VasistasRunner-Runner.app" swift test
```

| Folder | What is in it |
| --- | --- |
| `Sources/VasistasKit` | The Mac side: phone, tools, screen reading, history |
| `Sources/VasistasUI` | The Mac app, the icon and the look |
| `Sources/vasistas` | The command line |
| `Android` | The app that runs on an Android phone |
| `Sources/vasistas-art` | Draws the icon and the pictures from the real views |
| `Runner` | What runs on the phone |

## Credits and related work

Synthesizing touches and typing through XCTest follows the path opened by
[WebDriverAgent](https://github.com/appium/WebDriverAgent) and
[agent-device](https://github.com/callstack/agent-device). If you need Android,
simulators or app testing, look at those. Vasistas is the small version for one
job: your own iPhone, from your own Mac.

Not affiliated with Apple. MIT licence.
