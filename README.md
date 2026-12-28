# Vasistas

**Let the agents on your Mac see and touch your real iPhone.**

iPhone Mirroring isn't available in the European Union. Vasistas gives your
coding agent (Open Code, Claude Code, or any MCP client) a way into your phone
anyway, using only Apple's developer tools: a small test runner on your own
iPhone, reached over the encrypted developer connection.

A *vasistas* is the little window in a door you peek through.

## What it does

| Tool | What the agent can do |
| --- | --- |
| `phone_screen` | Get a screenshot, the named buttons, icons and fields, and other text, with positions |
| `phone_tap` | Tap a word or a position, long press, double tap |
| `phone_swipe` | Scroll, change page, drag an item |
| `phone_type` | Type into the focused field |
| `phone_home`, `phone_open_app`, `phone_apps` | Move between apps |
| `phone_clipboard_read`, `phone_clipboard_write` | Move text between phone and Mac |

Every action returns the screen that followed, once it stops moving, so the
agent doesn't have to ask.

`vasistas view` also opens a window with the screen: click to tap, drag to
swipe, type on your Mac keyboard. It refreshes a few times a second; it is not
a video stream, and there is no sound.

## Read this first

- **Screenshots go to your AI provider.** Whatever is on screen while the agent
  works, messages and notifications included, is sent to the model. Free
  models often keep what they receive.
- **The agent can do what you can do** on the unlocked phone. It is told to ask
  before sending, buying or deleting, but that is an instruction, not a lock.
  Watch it.
- **`vasistas pause` is not a security boundary.** It refuses the tools above.
  An agent that can run shell commands could undo it or call the command line.
  To really stop, lock the phone or unplug it.

## Requirements

- A Mac with macOS 14 or later and Xcode.
- An iPhone with iOS 17 or later, in Developer Mode.
- An Apple account signed in to Xcode. A free one works: the runner's signature
  lasts 7 days and is renewed at a later start. It counts towards the few apps
  a free account can install on one phone.

Tested so far on one setup only: macOS 27, Xcode 27.3, iOS 27.3, with a cable.
Reports from other versions are welcome.

## Install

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
without one. `vasistas stop` ends it sooner.

## Command line

```
vasistas start | stop | view | mcp | pause | resume | doctor
vasistas screen [file.jpg]
vasistas tap X Y | tap TEXT
vasistas swipe X1 Y1 X2 Y2
vasistas type TEXT | home | open BUNDLE | apps
vasistas clipboard [TEXT]
```

## Limits

- The phone must be unlocked. Vasistas can't enter your passcode or pass
  Face ID. For long tasks, set *Settings → Display & Brightness → Auto-Lock*
  to a longer delay, and put it back afterwards.
- Don't use the phone while an agent is working on it: you would be tapping
  against each other.
- Some screens are blank in screenshots (protected video, some secure fields).
- Names come from what each app tells VoiceOver. Where an app says nothing,
  the agent has the picture and the text read from it, which misses icons and
  single characters.
- Apps and web pages choose their own names, so a button can be named other
  than what it shows. The agent gets the picture too, but it can be fooled.
- Portrait is what has been tested.
- Touch, typing and element names rely on private XCTest interfaces, so a new iOS or Xcode can
  break them.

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
```

`Sources/VasistasKit` is the Mac side, `Sources/vasistas` the command line and
the window, `Runner` what runs on the phone.

## Credits and related work

Synthesizing touches and typing through XCTest follows the path opened by
[WebDriverAgent](https://github.com/appium/WebDriverAgent) and
[agent-device](https://github.com/callstack/agent-device). If you need Android,
simulators or app testing, look at those. Vasistas is the small version for one
job: your own iPhone, from your own Mac.

Not affiliated with Apple. MIT licence.
