# <img alt="dictate-icon" src="icon.png" height="60" align="absmiddle"> ‎ ‎ ‎dictate

[![macOS](https://img.shields.io/badge/macOS-26%2B-FF653A?style=flat-square)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.2-FF653A?style=flat-square)](https://swift.org)
[![License](https://img.shields.io/badge/license-MIT-FF653A?style=flat-square)](LICENSE)

**dictate** is push-to-talk dictation for macOS. Hold Right ⌘, talk, and let go. Your speech is transcribed on-device with Parakeet, cleaned up by Claude Haiku, and pasted wherever your cursor is. If no text field has focus, the dictation stays on the clipboard so you can paste it yourself.

## Install

```
./build.sh
```

Allow Accessibility and Microphone access when asked. For cleanup, add an Anthropic API key:

```
security add-generic-password -U -s com.ravibandaru.dictate -a anthropic-api-key -T /Applications/Dictate.app -w
```

Without a key or internet, Apple's on-device model does the cleanup instead.

## Shortcuts

| Key | Action |
|-----|--------|
| Hold `Right ⌘` | Dictate, release to paste |
| Double-tap `Right ⌘` | Hands-free, tap again to finish |
| `Shift` | Paste the raw transcript |
| `Esc` | Cancel |

## Siri Remote

[remote](https://github.com/bananasrlowkeygood/remote) maps the Siri Remote's Siri button to Dictate: hold it, talk,
and let go. It posts the distributed notifications `com.ravibandaru.dictate.remote.down`, `.hold` and `.up`. On `down`,
Dictate connects to remote's `remote-mic` helper at `/var/run/com.ravibandaru.remote-mic.sock`, which streams the
remote's own microphone as Opus frames (a 2-byte big-endian length, then the frame). If the helper isn't running,
Dictate records from the Mac's microphone instead. It skips Bluetooth headset mics (recording from one drops the
headset to muffled call-quality playback), the iPhone's Continuity mic and the Teams virtual mic, and uses a Studio
Display mic when the default input is one of those.

## Contact

- Ravi Bandaru: ravi.bandaru@northwestern.edu

## License

MIT. See the included `LICENSE` file.
