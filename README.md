<p align="center">
  <img src="Assets/Ada.png" width="144" height="144" alt="Ada app icon">
</p>

<h1 align="center">Ada</h1>

<p align="center">
  A native macOS panel for playback, clipboard history, timers and developer approvals.
</p>

<p align="center">
  <a href="https://github.com/paanah/ada/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/paanah/ada?label=release&amp;color=7357c7"></a>
  <a href="#installation"><img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-2463a6?logo=apple&amp;logoColor=white"></a>
  <a href="#build-from-source"><img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-c44b22?logo=swift&amp;logoColor=white"></a>
  <a href="https://github.com/paanah/ada/releases"><img alt="Total release downloads" src="https://img.shields.io/github/downloads/paanah/ada/total?color=13796b"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-168354"></a>
</p>

<p align="center">
  <a href="https://github.com/paanah/ada/releases/download/v0.8.6/Ada-0.8.6-arm64.dmg"><img src="docs/download-dmg.svg" alt="Download DMG for Apple silicon" width="196" height="48"></a>
  &nbsp;
  <a href="https://github.com/paanah/ada/releases/download/v0.8.6/Ada-0.8.6-personal-source.zip"><img src="docs/personal-build.svg" alt="Download personal build ZIP for interactive approvals" width="196" height="48"></a>
</p>

<p align="center">
  <a href="#installation">Installation</a> · <a href="#connect-codex-or-claude-code">Codex &amp; Claude Code</a> · <a href="#permissions-and-privacy">Privacy</a> · <a href="docs/ada-demo.mp4?raw=1">Full-quality demo</a>
</p>

https://github.com/user-attachments/assets/2a5a663f-dc50-468c-9429-6dce2059d3f2

## Installation

Ada 0.8.6 runs on **Apple silicon Macs with macOS 14 or later**. Choose one download from the [v0.8.6 release](https://github.com/paanah/ada/releases/tag/v0.8.6).

| If you want… | Download |
| --- | --- |
| Playback, clipboard history, timers and system controls | [Standard DMG](https://github.com/paanah/ada/releases/download/v0.8.6/Ada-0.8.6-arm64.dmg) |
| All of the above plus interactive Codex or Claude Code approvals | [Personal build ZIP](https://github.com/paanah/ada/releases/download/v0.8.6/Ada-0.8.6-personal-source.zip) |

### Install the standard DMG

1. Quit any running copy of Ada. Open `Ada-0.8.6-arm64.dmg`.
2. Drag **Ada** to **Applications**, then eject the disk image.
3. Open Ada from Applications. Look for the capsule icon in the menu bar.

The DMG is ad hoc signed and has no Apple notarization ticket. If Gatekeeper blocks it, [build from source](#build-from-source). Changing the signing identity may cause macOS to ask for permissions again.

### Build with interactive approvals

Use **Ada-0.8.6-personal-source.zip** from the release assets. The archive includes the app icon, the personal build script and the approval helper source.

1. Install Xcode with Swift 6 support, CMake and Python 3. Open Xcode once to finish setup. If you use Homebrew, you can install CMake with `brew install cmake`.
2. In Xcode settings, add your Apple Account, select your team and open **Manage Certificates**. If you need a signing identity, choose **+ → Apple Development**. You can use a free Apple Account for local development.
3. Unzip the personal build ZIP. In Terminal, open the extracted `ada` folder and run the following commands. Adjust the path if you extracted it elsewhere.

   ```sh
   cd ~/Downloads/ada
   bash build-local.sh
   ```

4. Wait for **Personal build verified**. Copy the printed path ending in `Ada.app`. In Finder, press **Shift-Command-G**, paste the path and press Return. Quit any running copy of Ada and copy the new app to **Applications**.
5. Open **/Applications/Ada.app**. Follow [Connect Codex or Claude Code](#connect-codex-or-claude-code) to enable approvals for the agents you use.

The script builds Ada and AdaNotify with the same local certificate, runs tests and verifies both signatures. It leaves your existing app and hook settings alone. Keep the signed app private because its certificate identifies you.

If the script finds multiple Apple Development identities, run `security find-identity -v -p codesigning`. Run `ADA_SIGN_IDENTITY="YOUR_CERTIFICATE_SHA1" bash build-local.sh` with the identifier for the certificate you want.

### Build from source

For a basic local build without interactive approvals, install the same developer tools and run these commands from a fresh directory. No Apple Development certificate is required.

```sh
git clone https://github.com/paanah/ada.git
cd ada
bash build.sh
open Ada.app
```

You can also run `bash build.sh` inside the extracted personal build folder. To include the signed approval helper, use `bash build-local.sh` instead.

## Using Ada

Hover over the top of your display or click Ada to open the panel. Pin it to keep it open, or press **Esc** to dismiss it. You can turn off **Open on hover** in the menu bar.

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

## Connect Codex or Claude Code

Use the [personal build](#build-with-interactive-approvals) installed in Applications. Set up your chosen agent first so its configuration directory exists. Review [the installer](Hooks/install.py) and run only the command for the agent you use. Run both commands if you use both agents.

**Codex**

```sh
python3 /Applications/Ada.app/Contents/Resources/install.py --codex
```

**Claude Code**

```sh
python3 /Applications/Ada.app/Contents/Resources/install.py --claude
```

The installer verifies the signing team and identifiers before copying the helper. It updates the selected agent's hook configuration in `~/.codex/hooks.json` or `~/.claude/settings.json` and keeps backups in `~/Library/Application Support/Ada/Hooks`. The build alone does not change either agent's settings.

Keep Ada running and start a new agent session. For Codex, review and trust the AdaNotify entry in `/hooks`. To remove the integration, remove only the AdaNotify entries from `PermissionRequest` in both configurations and `Notification` in Claude's settings.

- **Review** shows the working directory and tool input. Check the full request before choosing **Approve** or **Deny**. When Claude supplies a matching rule, **Session…** lets you review it before allowing it for the current session.
- **Answer** supports eligible single-choice Claude Code questions. **Open in Codex** and **Open in Claude** take you to the source app to respond. Some prompts never emit a hook event. Optional button detection depends on the app exposing its controls to Accessibility.
- Requests expire after 45 seconds. Ada sends no decision on timeout. The signed helper and Ada communicate over a local Unix socket. Ada does not write request contents to disk.

## Testing and compatibility

Quit the running instance before using the standalone UI checks. The profiling mode uses sample cards.

```sh
Ada.app/Contents/MacOS/Ada --check-ui
Ada.app/Contents/MacOS/Ada --profile
```

Ada uses private macOS interfaces for Now Playing and built-in display brightness. System updates can affect these features.

## License

Ada’s original source code is available under the [MIT License](LICENSE). Copyright © 2026 [paanah](https://github.com/paanah).

The bundled [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter/tree/9e9dcbe4f05e322a35e818c256b3e960c3a74f28) retains its [BSD 3-Clause license](Vendor/MediaRemoteAdapter/LICENSE).
