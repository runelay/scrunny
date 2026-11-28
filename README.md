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

<p align="center"><sub>The library with sample data. The interface is in Portuguese only for now.</sub></p>

## ✨ Why

A raw screenshot looks rough in a chat, a doc or a post, and the file ends up lost on the Desktop. Framing it by hand means opening another tool every time.

Scrunny does it on capture: **select, and the framed image is on the clipboard**. You stay in the app you were using. The original is kept untouched, so background, margin and annotations can change later.

```mermaid
flowchart LR
  K[Shortcut] --> S[Select an area]
  S --> M((Scrunny))
  M --> C[Framed image on the clipboard]
  M --> L[Library, sorted by app and site]
  L --> E[Edit, copy or drag later]
  classDef hub fill:#f0a050,stroke:#f0a050,color:#111,font-weight:bold
  class M hub
```

## 🧩 What you get

| | |
|---|---|
| 🖼️ **Framed on capture** | Background, margin and rounded corners applied and copied. Eight built-in backgrounds, or your own color, gradient or image. |
| 👀 **Quick preview** | A thumbnail in the bottom right corner that does not take focus. Save, edit, close or drag it into another app. |
| ✏️ **Editor** | Arrow, rectangle, ellipse, pen, highlighter, text and pixelate. Undo and redo. Edits stay editable. |
| 🗂️ **Sorts itself** | Each capture goes to a folder for its source app. In browsers, to a subfolder for the site. Your own rules come first. |
| 🔎 **Library** | Grid or list, search, multiple selection, drag to move or to export, one background applied to many captures. |
| ♻️ **Trash, not delete** | Captures you delete go to the macOS Trash, with undo. |
| 🏠 **Yours** | Plain folders in `~/Pictures/Scrunny`. No account, no server, no third-party code. MIT. |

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
<p><a href="#-what-you-get">Docs →</a></p>
</td>
<td><img src=".github/assets/features/background.webp" alt="Switching backgrounds, then changing margin and corner radius with the sliders" width="100%" /></td>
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

To update, quit Scrunny, then run `git pull` and `./build.sh`. `./scripts/make-dmg.sh` builds the same DMG that is published in releases.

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
2. Turn off **Abrir na inicialização** in the menu bar menu and quit.
3. Delete `/Applications/Scrunny.app` and remove the certificate as above.
4. Your captures stay in `~/Pictures/Scrunny`. Delete that folder only if you no longer want them.

### Compatibility

| | |
|---|---|
| Tested | One Apple silicon MacBook Air, macOS 26 |
| Built for, untested | macOS 13 and 14, Intel Macs |
| Building | Only Swift 6.4 was tried. Apple does not ship the macOS 15 SDK tools for macOS 13, so build on a newer Mac. |
| Language | Interface in Portuguese (Brazil) only |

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

## 🎯 Shortcuts

| Anywhere | |
|---|---|
| ⌘⇧4, or the one you recorded | Capture. Drag for an area, Space for a window, Esc to cancel |

| Library | |
|---|---|
| ⌘K | Search by name, folder or date |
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
| P · H · T · B | Pen · highlighter · text · pixelate |
| ⇧ while drawing | Arrow snaps to 45°, shapes stay square |
| ⌘Z · ⌘⇧Z | Undo · redo |
| Delete | Remove the selected annotation |
| ⌘C | Copy and close |
| ⌘S | Save to the Desktop |
| Esc | Close |

Edits go back to the library on copy, save and close.

## 📸 After a capture

The framed image is on the clipboard and the thumbnail shows up. It goes away after 6 seconds or when you click elsewhere, and waits while the pointer is over it. In **Ajustes** you can open the editor right away instead, or copy without the frame.

Sorting uses the app under the pointer when the selection ends. For browsers, the site is guessed from the window title. Rules in **Ajustes** ("title contains", "app") are checked first. Captures you moved by hand are left alone. **Organizar agora** sorts what is in **Sem pasta** (unfiled), with a preview and undo.

## 📁 Where captures live

```
~/Pictures/Scrunny/
  Captura 2026-11-28 15.42.10.scrunny/   one folder per capture
    original.png                         untouched
    .meta.json                           annotations, background, margin, corners, date, source app
    .thumb-2.jpg                         framed thumbnail (up to 640 px)
  Safari/                                a folder (up to 2 levels)
    .scrunny-folder                      folder color and app
    Captura ….scrunny/
  .scrunny/                              settings.json, backgrounds/, incoming/
```

The framed image is rendered when you copy, save or drag. If `.meta.json` is missing or broken, the capture stays in the library with the default background.

## 🔒 Privacy

- No networking code. No account, telemetry, crash reports or update checks.
- The only permission it asks for is Screen Recording. It does not ask for Accessibility. macOS may ask for access to the Desktop folder when Scrunny saves there.
- The capture itself is taken by macOS (`/usr/sbin/screencapture`).
- The source app and its window title are read at capture time to sort the file, and stored only in `.meta.json`. A window title can hold private text, so keep that in mind before sharing a `.scrunny` folder.
- **Pixelate covers the image you export, not the original.** `original.png` stays untouched on disk. Share the copied or saved image, not the folder.
- While the thumbnail is visible, Scrunny listens for mouse clicks to know when to hide it. It stops when the thumbnail goes away.

## ⚡ Performance

Measured on one Apple silicon MacBook Air, before the project was renamed to Scrunny. Expect different numbers on other machines.

| | |
|---|---|
| App size | 2.9 MB, both architectures |
| Memory, library open with 6 captures | 43 MB |
| Memory, test library with 1,200 captures, not scrolled | 83 MB |
| CPU when idle, over 30 s | 0.0% |

## 🗺️ Roadmap

- Localization, English first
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
