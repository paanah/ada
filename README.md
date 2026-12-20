# Ada

Ada is a native macOS panel that opens from the top of your display. Hover or click to control playback, find something you copied, start a timer, or review a developer tool's request. Move the pointer away to collapse it, or pin the panel to keep it open.

[![Ada showing playback controls and recent clipboard items. Watch the demo.](docs/preview.jpg)](docs/ada-demo.mp4)

[Watch the 29-second demo](docs/ada-demo.mp4) · [Build from source](#build-from-source) · [Permissions and privacy](#permissions-and-privacy)

The demo uses sample content, an original soundtrack, and edited cursor movements and zooms.

## Build from source

Ada 0.8.5 targets **Apple silicon Macs running macOS 14 or later**. Install a Swift 6 toolchain, the macOS SDK, and CMake. Then run the following commands in Terminal.

```sh
git clone https://github.com/paanah/ada.git
cd ada
bash build.sh
open Ada.app
```

The build script compiles the bundled media adapter, Ada, and the optional approval helper. It runs the model tests and signs the app locally. Without a configured signing identity, the build uses an ad hoc signature. Changing signatures can cause macOS to request permissions again.

Look for the capsule icon in the menu bar. Use its menu to open a specific view, turn off **Open on hover**, or quit Ada. Press **Esc** to dismiss the panel.

## Using Ada

| View | What you can do |
| --- | --- |
| Home | See the current track and up to three recent or pinned clips. Click a clip to copy it again. |
| Music | Play, pause, skip, scrub the timeline, or jump ten seconds in either direction when the player supports it. |
| Clipboard | Save text and images locally. Pin favorites, drag cards to reorder them, or hold a card near either edge to scroll. A mouse wheel also scrolls the shelf horizontally. |
| Timer | Choose a preset or set a duration from 1 to 99 minutes. The countdown stays visible alongside playback. Quitting Ada stops the timer. |
| System controls | See volume and built-in display brightness changes in the collapsed panel. Hold Option and Shift together for smaller steps on supported hardware. |
| Approvals | Review supported Codex and Claude Code permission requests. The optional helper requires a signed build and hook setup. |

### Playback and browser video

Ada follows macOS Now Playing. When a player omits metadata, controls or artwork may be unavailable. Apple Music and Spotify also support AppleScript controls.

For YouTube in Zen, keep the video tab selected briefly so Ada can identify it. With Accessibility access, Ada can read the matching video ID and request its thumbnail from `i.ytimg.com`. Ada does not search your browsing history, switch tabs, or send the video title to a search engine. If Zen disables the standard next-track command, Ada can try the selected YouTube player's Next control. Background tabs may require you to return to the video.

### Clipboard history

Choose **Clipboard → Enable history** to start collecting clips. Enabling history can import the current clipboard. Copy the image itself for image clips. Finder file references and rich text formatting are unsupported.

- History survives restarts and updates. Ada stores up to 100 cards or 256 MB, with a maximum of 500 KB per text clip and 12 MB or 20 megapixels per image.
- Pinned items stay first. Reorder cards within either group. When space runs out, Ada removes unpinned items from the end of the shelf. If pinned items fill the available space, new items are skipped.
- **Clear history** asks for confirmation. Choose **Keep Pinned** or **Clear All**. Clearing history leaves the current system clipboard unchanged. Pausing collection keeps saved items.

## Permissions and privacy

Enable only the features you need. You can review access under **System Settings → Privacy & Security**.

- **Clipboard.** Ada encrypts saved clips with AES-GCM in `~/Library/Application Support/Ada/Clipboard`. The key is stored in macOS Keychain. Ada skips several private and temporary pasteboard types. Unmarked passwords and other sensitive text can still be saved.
- **Audio.** The default animated bars indicate playback without capturing audio. **Live waveform for this playback** uses system audio access until playback pauses, the item changes, or Ada restarts. macOS shows its recording indicator during capture. Several audible browser tabs can contribute to the same waveform. Ada does not use the microphone or save audio.
- **Accessibility.** Optional features use this permission to handle volume and brightness keys, interact with Zen, or detect prompt buttons in ChatGPT and Claude. Depending on macOS, this permission may appear under **Device Control and Data Access**.
- **Automation.** macOS may ask for permission to control Music or Spotify.

## Optional developer approvals

Interactive approvals require Ada and AdaNotify to be signed by the same Apple Developer team. To select an identity, set `ADA_SIGN_IDENTITY` to your local Apple Development certificate's SHA-1 identifier before building. Alternatively, store the identifier in `.build/signing-identity`. Keep that file local.

The installer expects existing `~/.codex/hooks.json` and `~/.claude/settings.json` files and Python 3. Review [the installer](Hooks/install.py) before running it. It adds hooks to both configurations and backs up changed files in `~/Library/Application Support/Ada/Hooks`.

```sh
bash build.sh
python3 Hooks/install.py
```

Open Ada, review the AdaNotify entry in Codex's `/hooks` menu, and start a fresh session. To remove the integration, remove only the AdaNotify entries from `PermissionRequest` in both configurations and `Notification` in Claude's settings.

- **Review** shows the working directory and tool input. Check the full request before choosing **Approve** or **Deny**. When Claude supplies a matching rule, **Session…** lets you review it before allowing it for the current session.
- **Answer** supports eligible single-choice Claude Code questions. **Open in Codex** and **Open in Claude** take you to the source app to respond. Some prompts never emit a hook event. Optional button detection depends on the app exposing its controls to Accessibility.
- Requests expire after 45 seconds. Ada sends no decision on timeout. The signed helper and Ada communicate over a local Unix socket. Ada does not write request contents to disk.

## Testing and compatibility

Quit the running instance before using the standalone UI checks. The profiling mode uses sample cards.

```sh
Ada.app/Contents/MacOS/Ada --check-ui
Ada.app/Contents/MacOS/Ada --profile
```

Ada uses private macOS interfaces for Now Playing and built-in display brightness. System updates can affect these features. The bundled [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter/tree/9e9dcbe4f05e322a35e818c256b3e960c3a74f28) is distributed under its [BSD 3-Clause license](Vendor/MediaRemoteAdapter/LICENSE).
