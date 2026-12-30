<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/banner-dark.svg" />
  <img src=".github/assets/banner-light.svg" alt="Scrunny: screenshots, already framed" width="100%" />
</picture>

<p align="center">
  <img alt="MIT" src="https://img.shields.io/badge/license-MIT-f0a050?style=flat-square" />
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-9aa1ae?style=flat-square&logo=apple&logoColor=white" />
  <img alt="Swift" src="https://img.shields.io/badge/language-Swift-f05138?style=flat-square&logo=swift&logoColor=white" />
  <img alt="no dependencies" src="https://img.shields.io/badge/dependencies-none-3cc6a4?style=flat-square" />
  <img alt="on-device" src="https://img.shields.io/badge/on--device-100%25-7c5cff?style=flat-square" />
</p>

<p align="center"><b>English</b> · <a href="README.pt-BR.md">Português</a></p>

<p align="center">
  Press the shortcut, select an area, paste. The image is <b>already framed</b> on your clipboard.<br />
  Every capture is kept in a library of plain folders on <b>your</b> Mac, sorted by app and site.
</p>

<p align="center">
  <a href="https://scrunny.runelay.com"><b>Website</b></a> ·
  <a href="#-install"><b>Install</b></a> ·
  <a href="#-shortcuts"><b>Shortcuts</b></a> ·
  <a href="#-privacy"><b>Privacy</b></a> ·
  <a href="https://x.com/andersonbrdev"><b>Follow the build</b></a> ·
  <a href="https://github.com/sponsors/Andsu-dev"><b>☕ Support</b></a>
</p>

<br />

<p align="center">
  <img src=".github/assets/library.png" alt="Scrunny library: folders per app on top, list of captures below, interface in Portuguese" width="960" />
</p>

<p align="center"><sub>The library with sample data. The app is in English and Portuguese (Brazil), with a language picker in Settings.</sub></p>

## 🎬 Features

<table>
<tr>
<td width="45%">
<h3>Select, and it is already framed</h3>
<p>Press the shortcut and drag over an area. The framed image is on the clipboard and a thumbnail shows up in the corner without taking focus. Paste it anywhere.</p>
<p><a href="#-after-a-capture">Docs →</a></p>
</td>
<td><img src=".github/assets/features/capture.webp" alt="Selecting an area of a sample dashboard, the thumbnail saying Copiado, and the framed image pasted into a chat" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Point at what matters</h3>
<p>Arrows, rectangles, ellipses, pen, highlighter, text and pixelate. Every annotation stays editable after you close the editor.</p>
<p><a href="#-shortcuts">Docs →</a></p>
</td>
<td><img src=".github/assets/features/editor.webp" alt="Drawing an arrow and a rectangle, then pixelating two email addresses" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>A frame that fits</h3>
<p>Eight built-in backgrounds or your own color, gradient or image. Margin and corners update live.</p>
<p><a href="#-after-a-capture">Docs →</a></p>
</td>
<td><img src=".github/assets/features/background.webp" alt="Switching backgrounds, then changing margin and corner radius with the sliders" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Ready for a post</h3>
<p>Pick a canvas (16:9, 4:3, 1:1, 4:5, 9:16 or <b>Carrossel X</b>) and place the screenshot freely: drag, scale or use a preset like <b>Sangrar à direita</b> to push it off an edge. Add your own PNG figures, such as a logo, in front of or behind the window, then move, turn or hide them. <b>Dividir para o X</b> cuts the image into 2, 3 or 4 numbered slices.</p>
<p><a href="#-shortcuts">Docs →</a></p>
</td>
<td><img src=".github/assets/features/post.webp" alt="Switching the canvas from 16:9 to 1:1, 4:5 and Carrossel X, dragging the screenshot off the right edge, then Dividir para o X showing three numbered slices" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Every capture, kept</h3>
<p>Folders per app, opened with a fan of the latest captures. Grid or list, search with ⌘K.</p>
<p><a href="#-where-captures-live">Docs →</a></p>
</td>
<td><img src=".github/assets/features/library.webp" alt="Hovering folder cards, opening the Safari folder and switching between grid and list" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Sorts itself</h3>
<p>Captures go to a folder for their source app, and a subfolder for the site in browsers. <b>Organizar agora</b> sorts what is left, with a preview and undo.</p>
<p><a href="#-after-a-capture">Docs →</a></p>
</td>
<td><img src=".github/assets/features/organize.webp" alt="Organizar agora showing the plan, then new folders for Safari, Finder and Terminal" width="100%" /></td>
</tr>
<tr>
<td width="45%">
<h3>Clean up without fear</h3>
<p>Delete a selection or everything older than 7 or 30 days. It all goes to the macOS Trash, with <b>Desfazer</b>.</p>
<p><a href="#-shortcuts">Docs →</a></p>
</td>
<td><img src=".github/assets/features/cleanup.webp" alt="Deleting two selected captures, then the ones older than 30 days, then undoing" width="100%" /></td>
</tr>
</table>

<p><sub>Rendered frame by frame from the app's own views with sample data. The desktop, the dashboard and the chat around them are mocks.</sub></p>

## 🚀 Install

### Terminal

```sh
curl -fsSL scrunny.runelay.com/install | sh
```

### Download

1. Download [**Scrunny.dmg**](https://github.com/runelay/scrunny/releases/latest/download/Scrunny.dmg), open it and drag Scrunny to Applications.
2. Open Scrunny. macOS blocks the first open, because the app is signed with a self-signed certificate, not an Apple Developer ID, and it is not notarized.
   - **macOS 15 and later:** open **System Settings → Privacy & Security**, scroll to the message about Scrunny and click **Open Anyway**.
   - **macOS 13 and 14:** right-click Scrunny in Applications, choose **Open**, then **Open** again.
   - **Or in Terminal:** `xattr -dr com.apple.quarantine /Applications/Scrunny.app` removes the download flag that makes Gatekeeper check the app.

Releases are signed with the maintainer's local certificate, the same one every time, so the Screen Recording permission survives updates downloaded from releases. A build from source is signed with your own certificate instead, so switching between the two asks for the permission again.

There is no Homebrew formula yet.

### Build from source

You need Xcode or the Command Line Tools (`xcode-select --install`) with the macOS 15 SDK or newer.

```sh
git clone https://github.com/runelay/scrunny.git
cd scrunny
./scripts/create-signing-identity.sh
./build.sh
open /Applications/Scrunny.app
```

`build.sh` compiles with `swiftc` for arm64 and x86_64, assembles `build/Scrunny.app`, signs it and copies it to `/Applications`, replacing any Scrunny already there. To build without installing, run `SKIP_INSTALL=1 ./build.sh`.

To update a build from source, quit Scrunny, then run `git pull` and `./build.sh`. A downloaded release updates itself, see [Updates](#-updates). `./scripts/make-dmg.sh` builds the same DMG that is published in releases.

### Why a signing identity

macOS ties the Screen Recording permission to the app's signature. An ad-hoc signature changes on every build, so macOS would forget the permission each time. `build.sh` signs with a certificate named **Scrunny Local** and stops if it is missing.

`scripts/create-signing-identity.sh` creates that certificate once:

- self-signed, valid for code signing only, for 10 years
- stored with its private key in your login keychain, usable by `/usr/bin/codesign`
- no trust settings added, so nothing else on your Mac starts trusting it
- temporary files live in a private folder that is removed when the script ends
- if the identity already exists, it does nothing

The first time it signs, macOS may ask for your login password so `codesign` can use the key. This certificate is local to your Mac. It is not an Apple Developer ID and the app is not notarized.

To remove it:

```sh
security delete-identity -c "Scrunny Local"
```

### Uninstall

1. If Scrunny uses ⌘⇧4, open **Ajustes** (⌘,) and click **Devolver ⌘⇧4 ao macOS** first. Otherwise the system shortcut stays off.
2. Turn off **Abrir na inicialização** in **Ajustes** and quit from the menu bar icon.
3. Delete `/Applications/Scrunny.app` and remove the certificate as above.
4. Your screenshots and recordings stay in `~/Scrunny Projects`. Check for projects and exported files you want to keep before deleting the folder.

### Compatibility

| | |
|---|---|
| Tested | One Apple silicon MacBook Air, macOS 26 |
| Built for, untested | macOS 13 and 14, Intel Macs |
| Building | Only Swift 6.4 was tried. Apple does not ship the macOS 15 SDK tools for macOS 13, so build on a newer Mac. |
| Language | English and Portuguese (Brazil), picked in Settings |

## 👋 First run

A guided setup opens. Each step checks itself and moves on.

1. **Start**: click **Configurar**. "Abrir na inicialização" (open at login) is turned on here. Switch it off on the same screen if you do not want it.
2. **Screen Recording**: **Permitir** adds Scrunny to the list and opens System Settings. You flip the switch. If it is on and still does not work, **Já liguei e não funcionou** offers a reset of Scrunny's permission only (`tccutil reset ScreenCapture com.andersonbr.scrunny`).
3. **Shortcut**: take ⌘⇧4 from macOS or record another one.
4. **Test**: a real capture with the shortcut, then pick the default background.
5. **Done**: the library opens.

**Scrunny → Refazer configuração** runs it again. If a permission or the shortcut breaks later, the app shows only that step.

### What taking ⌘⇧4 does

⌘⇧4 belongs to macOS. Two apps cannot own the same shortcut, so the button **Usar ⌘⇧4 no Scrunny** changes a system preference. It only happens when you click.

- It turns off one entry, number 30 of `AppleSymbolicHotKeys` in `com.apple.symbolichotkeys`. This is the same checkbox as System Settings → Keyboard → Keyboard Shortcuts → Screenshots.
- The previous value of that entry is saved first. If the backup fails, nothing is changed.
- The other entries are compared before and after the write.
- To apply it without a logout, Scrunny runs `activateSettings -u`, a tool inside a private macOS framework. If that fails, it opens Keyboard settings so you can do it by hand.
- **Ajustes → Devolver ⌘⇧4 ao macOS** restores the saved value and moves Scrunny to ⌃⇧4.

If you would rather not touch it, record any other shortcut.

## 🖥️ Menu bar and appearance

Scrunny lives in the menu bar, with no Dock icon. It shows up in the Dock and in ⌘Tab only while the library, an editor, Ajustes, the setup or **Sobre o Scrunny** is open, and goes back to the menu bar when you close the last one. The thumbnail after a capture never brings it to the Dock. **Ajustes → Mostrar no Dock** keeps the icon there all the time. A launch at login stays silent.

The menu bar icon has **Capturar área**, **Abrir biblioteca**, **Ajustes…**, **Sobre o Scrunny**, **Procurar atualizações…** and **Sair**.

**Ajustes → Aparência** follows the system by default, or stays on **Claro** (light) or **Escuro** (dark). It changes every window at once. The background of your captures and the images you copy or save never change with it.

## 🔄 Updates

Once a day at most, Scrunny asks GitHub's public API which release is the latest (`api.github.com/repos/runelay/scrunny/releases/latest`). When there is a newer one, the menu bar menu shows **Atualizar para 0.x.y**, and **Ajustes** and **Sobre o Scrunny** show the release notes with an **Atualizar** button.

**Atualizar** downloads `Scrunny.dmg` from that release and checks it before touching anything: a valid signature (`codesign --verify --strict --deep`), the same bundle identifier, the version of the release, and a signature from the same certificate as the running app. If any check fails it stops and says why. Then it moves the old app to the Trash, puts the new one in `/Applications` and reopens. Open editors are saved first.

**Ajustes → Procurar atualizações automaticamente** turns the daily check off. **Procurar agora** still checks when you click it.

## 🎯 Shortcuts

| Anywhere | |
|---|---|
| ⌘⇧4, or the one you recorded | Capture. Drag for an area, Space for a window, Esc to cancel |

| Library | |
|---|---|
| ⌘K | Search by name, folder, date, app, or text in screenshots. You can enter multiple words and skip accents. |
| Click, ⌘-click, ⇧-click, ⌘A | Select |
| Double click, Return | Open in the editor |
| ⌘C | Copy framed |
| ⌘S | Save to the Desktop |
| Delete | Move to the Trash |
| ⌘Z | Undo the last move, delete or organize |
| ⌘0 · ⌘, | Open the library · Settings |

| Editor | |
|---|---|
| V · A · R · O | Select · arrow · rectangle · ellipse |
| P · H · T · N · B | Pen · highlighter · text · numbered step · pixelate |
| 1–6 · [ ] | Color · thinner or thicker stroke |
| M | Position: drag the screenshot or a figure, scroll or pinch to scale, ⌥-scroll or rotate to turn a figure, double click resets |
| ⇧ while drawing | Arrow snaps to 45°, shapes stay square |
| ⌘Z · ⌘⇧Z | Undo · redo |
| Delete | Remove the selected annotation or figure |
| ⌘C | Copy and close |
| ⇧⌘C | Copy the image and numbered notes for an AI agent |
| ⌘T · ⌘N · ⌘D | Textures · new background · set as default background |
| ⌘F · ⌘G · ⌘E | Format · stickers · split for X |
| ⌘S | Save to the Desktop |
| Esc | Close |

Edits go back to the library on copy, save and close.

## Record an iPhone or iPad over USB (Pro)

1. Connect your device to your Mac with a USB data cable. Unlock it and tap **Trust** if prompted.
2. Press **⌘⇧6**, click **Device** and select your iPhone or iPad by name. If macOS asks for camera access, allow it to receive the screen video over USB.
3. Choose whether to include your webcam, microphone and device audio. Device audio starts off. Click **Record** and keep the device unlocked and in the same orientation.

Scrunny saves an editable project in your library. With **Auto zoom** on, Scrunny analyzes changes in the video on your Mac to highlight actions. USB recordings don’t include tap locations. You can move, resize or remove each zoom on the timeline. In an older project, turn on **Auto zoom** in the editor’s **Zoom** panel to generate zooms around your existing manual edits.

New iPhone recordings have **iPhone frame** turned on by default in the editor’s **Frame** panel. Cropping the screen hides the frame until you remove the crop.

## 📸 After a capture

The framed image is on the clipboard and the thumbnail shows up. It goes away after 6 seconds or when you click elsewhere, and waits while the pointer is over it. In **Ajustes** you can open the editor right away instead, or copy without the frame.

Sorting uses the app under the pointer when the selection ends. For browsers, the site is guessed from the window title. Rules in **Ajustes** ("title contains", "app") are checked first. Captures you moved by hand are left alone. **Organizar agora** sorts what is in **Sem pasta** (unfiled), with a preview and undo.

## 📁 Where captures live

Scrunny automatically saves screenshots in `~/Scrunny Projects/Pictures` and editable recordings in `~/Scrunny Projects/Models`. Exported MP4s, GIFs and `.scrunny` project copies go to `~/Scrunny Projects/Videos`. The first time you open Scrunny after updating, it moves your existing library, including one in `~/Pictures/Scrunny`, into these folders.

```
~/Scrunny Projects/
  Pictures/                              screenshots
    Homepage.scrunny/                    screenshot package
      original.png                       untouched
      .meta.json                         annotations, background, margin, corners, date, source app
      .thumb-2.jpg                       framed thumbnail (up to 640 px)
    Safari/                              a folder (up to 2 levels)
      .scrunny-folder                    folder color and app
      Screenshot ….scrunny/
  Models/                                editable recordings, with the same folders (up to 2 levels)
    Walkthrough.scrunnyrec/              editable recording package
      screen.mp4                         original recording
      project.json                       edits, when present
  Videos/                                exports
    Walkthrough.mp4                      exported video or GIF
    Walkthrough.scrunny                  project copy
  .scrunny/                              settings.json, backgrounds/, incoming/
```

The framed image is rendered when you copy, save or drag. If `.meta.json` is missing or broken, the capture stays in the library with the default background.

In the video editor, **Save project** (⌘S) saves edits immediately to the library. Autosave stays on. Reopen the recording in the library to continue editing.

Open **Exports** in the library to search by filename, preview a video or GIF in Quick Look, reveal it in Finder, or move it to the Trash. **Undo** restores the export. Your editable project stays in Models. The list includes MP4s and GIFs directly in Videos and new exports Scrunny saves elsewhere.

**Settings → Recording → Export folder** sets the default destination for exported videos, GIFs and project copies. It starts as `~/Scrunny Projects/Videos`. Changing it leaves your library in place.

**Export a copy of the project…** creates a single editable `.scrunny` file. Screenshots use the same extension for a package. The exported project includes the original recording, even the parts you cut, covered or blurred. To share only the edited result, export an MP4 or GIF and review it first.

## 🤖 Agents (MCP)

Claude Code, Codex, Cursor and any other MCP client can take, find, read, name and organize your screenshots. The agent starts `Scrunny --mcp`, a small bridge that talks to the running app over a local socket (`~/Scrunny Projects/.scrunny/agent.sock`, readable only by you), so captures use the app's Screen Recording permission and the library updates live. If Scrunny is closed, the bridge opens it in the background.

**Setup.** In **Ajustes → Agentes**, click **Conectar ao Claude Code**, or run:

```sh
claude mcp add scrunny -- /Applications/Scrunny.app/Contents/MacOS/Scrunny --mcp
```

For Cursor, Codex and other clients that take a JSON config:

```json
{
  "mcpServers": {
    "scrunny": {
      "command": "/Applications/Scrunny.app/Contents/MacOS/Scrunny",
      "args": ["--mcp"]
    }
  }
}
```

**Tools.**

| Tool | What it does |
|---|---|
| `take_screenshot` | Capture the screen, an app's window, a region or a selection you drag; saves it in the library and returns the image |
| `list_screenshots` | Browse by folder, app, date or name, newest first |
| `search_screenshots` | Find screenshots by the text in them (on-device OCR, Portuguese and English) and by name |
| `get_screenshot` | Metadata, OCR text and the image, original or framed |
| `rename_screenshot` | Give a capture a descriptive name |
| `move_screenshots` | Move captures to a folder like `Safari/Design`, created if missing |
| `list_folders` · `create_folder` | The folder tree with counts, and new folders |
| `delete_screenshots` | Move captures to the macOS Trash |
| `organize_library` | File unfiled captures by app and site |
| `copy_screenshot` | Put a capture on the clipboard |
| `list_recording_targets` | Displays and windows you can record |
| `start_recording` · `stop_recording` | Record a display, window or area (Pro), with optional `duration_seconds` to stop by itself, and save the video in the library |
| `recording_status` | Whether a recording is running and for how long |
| `get_recording` | Read a recording's edit (trim, cuts, speed, zoom, aspect, captions, export) and its transcript (Pro) |
| `edit_recording` | Change the edit: trim, cut, speed up, zoom, aspect, background, captions, export settings (Pro) |
| `get_recording_frame` | Watch a recording in stills: one moment, several, or frames spread over the whole take (Pro) |
| `pause_recording` · `resume_recording` | Pause and resume the current recording |
| `open_recording` | Open a recording in the video editor (Pro) |
| `export_recording` | Render the edited recording to mp4 or gif (Pro) |

**Example prompts.**

- "Take a screenshot of the Safari window and tell me what's wrong with the layout."
- "Find the screenshot with the error message from yesterday and explain it."
- "Rename today's screenshots to describe what's in them and move the Figma ones to Design/Mockups."
- "Capture the simulator, then copy it framed so I can paste it in the PR."

Scrunny uses Apple’s Vision framework to read text on your Mac after each capture and saves it as `text` in `.meta.json`. It adds older screenshots to the local search index in the background. Search results update as more screenshots become searchable. Captures taken by an agent are marked with `"origin": "agent"` in their source.

## 🔒 Privacy

- One network request: the [update check](#-updates), a GET to GitHub's public API at most once a day, with a plain `Scrunny/<version>` user agent and no cookies. It sends no captures, file names or personal data, only what any HTTPS request carries (your IP address). Turn it off in **Ajustes**. Downloading an update happens only when you click **Atualizar**.
- No account and no telemetry. If Scrunny crashes, it shows you the report on the next launch and only sends it if you click **Send**. It never includes captures or recordings.
- [Agents (MCP)](#-agents-mcp) talk to the app over a local socket only, readable by your user alone, and add no network request. Once you connect an agent, it can capture your screen without asking each time, so connect only agents you trust.
- Text recognition (OCR) runs on the Mac with Apple's Vision framework.
- Scrunny requests Screen Recording for Mac captures, Camera for your webcam or an iPhone or iPad screen over USB, and Microphone to record your voice. macOS may ask for access to the Desktop folder when Scrunny saves there.
- The capture itself is taken by macOS (`/usr/sbin/screencapture`).
- Scrunny saves the source app and window title in `.meta.json` to organize captures. Its local search index also stores the app name, bundle ID, and recognized text. Check the window title and text for private information before sharing a `.scrunny` folder.
- **Pixelate covers the image you export, not the original.** `original.png` stays untouched on disk. Share the copied or saved image, not the folder.
- While the thumbnail is visible, Scrunny listens for mouse clicks to know when to hide it. It stops when the thumbnail goes away.

## ⚡ Performance

Measured on one Apple silicon MacBook Air. Expect different numbers on other machines.

| | |
|---|---|
| App size, 0.1.1 | 3.5 MB, both architectures |
| CPU when idle, over 30 s, 0.1.1 | 0.0% |
| Memory when idle in the menu bar, 0.1.1 | 50 MB, after opening and closing the library |
| Memory, library open with 6 captures | 43 MB, measured before 0.1.1 |
| Memory, test library with 1,200 captures, not scrolled | 83 MB, measured before 0.1.1 |

## 🗺️ Roadmap

- Rename captures
- Create subfolders by hand
- Drop captures onto folder cards
- Signed and notarized release
- Homebrew tap
- Testing on macOS 13, macOS 14 and Intel

Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).

## 🧰 More open source

- [**runelay**](https://github.com/runelay/runelay): open-source, self-hosted MCP gateway. One MCP endpoint for every account, skill and memory your agents use. [runelay.com](https://runelay.com)
- [**speech.md**](https://github.com/Andsu-dev/speech.md): on-device voice transcription for macOS. Dictation, meetings and audio files, nothing leaves your Mac.

## ☕ Support Scrunny

Scrunny is free, MIT licensed and built by one person. If it saves you time, sponsoring it on GitHub keeps it alive: [github.com/sponsors/Andsu-dev](https://github.com/sponsors/Andsu-dev).

<br />

<p align="center">
  MIT · made by <a href="https://x.com/andersonbrdev"><b>@andersonbrdev</b></a>. Follow the build on X.
</p>
