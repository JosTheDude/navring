<p align="center">
  <img src="docs/icon.png" width="112" alt="">
</p>

<h1 align="center">Navring</h1>

<p align="center">
  Everything you need for files and your Mac, in one ring.
</p>

<p align="center">
  <a href="https://github.com/JosTheDude/navring/actions/workflows/build.yml"><img src="https://github.com/JosTheDude/navring/actions/workflows/build.yml/badge.svg?branch=main" alt="Build status"></a>
  <a href="https://github.com/JosTheDude/navring/releases/latest"><img src="https://img.shields.io/github/v/release/JosTheDude/navring" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/JosTheDude/navring" alt="MIT license"></a>
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#tools">Tools</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="docs/ring.png" width="420" alt="The ring for an image, with Compress highlighted">
</p>

Navring is a radial menu for macOS. Drag a file, press Option, and a ring of tools for that kind of file opens under your pointer. Drop the file on a slice to convert it, compress it, trim it, sign it or send it somewhere.

With nothing dragged, hold Option and Command for the Quick ring: clipboard history, screenshots, music, Keep Awake and other tools for the Mac itself.

It is a native app that lives in the menu bar, with no account and no subscription. Your files are processed on your Mac.

## Install

You need macOS 14 or later, on Apple silicon or Intel.

```sh
brew install --cask JosTheDude/tap/navring
```

Open Navring, and a short welcome window lets you try both rings and choose which permissions to give.

<details>
<summary><b>Install without Homebrew</b></summary>

1. Download the zip from [Releases](https://github.com/JosTheDude/navring/releases/latest), open it, and drag Navring to Applications.
2. Open Navring. macOS blocks it the first time, because the app is not notarized by Apple.
3. Go to **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**.

The Homebrew version skips steps 2 and 3 by removing the mark macOS puts on downloads.

</details>

Navring tells you when a new version is out. Choose **Update now** under **Settings → General**, or **Update to Navring** in the menu bar menu, and it installs the new version and reopens. It never installs one by itself.

<details>
<summary><b>Try the beta</b></summary>

Betas have new features early, and more bugs.

```sh
brew uninstall --cask navring   # if you have it; your settings stay
brew install --cask JosTheDude/tap/navring@beta
```

Navring then offers you newer betas, and the finished version once it is out, while **Settings → General → Get beta updates** is on. It is on from your first beta.

</details>

<details>
<summary><b>Build from source</b></summary>

Apple's Command Line Tools are enough (`xcode-select --install`). You don't need Xcode.

```sh
git clone https://github.com/JosTheDude/navring.git
cd navring
./scripts/build.sh install
```

This builds the app and copies it to `/Applications`, replacing any copy already there.

macOS ties permissions to an app's signature, and an unsigned build gets a new one each time. To keep permissions between builds, sign with your own certificate. A self-signed one works:

```sh
export SIGN_IDENTITY="My Code Signing"
```

</details>

## How it works

| To | Do this |
| --- | --- |
| Open the ring for a file | Drag one or more files, then press <kbd>⌥ Option</kbd> |
| Open the Quick ring | Hold <kbd>⌥ Option</kbd> + <kbd>⌘ Command</kbd> |
| Choose a slice | Drop the files on it. In the Quick ring, release the keys over it, click it, or pull outward |
| Open a submenu | Rest on the slice, or pull outward |
| Go back | Point at the middle, or press <kbd>↑</kbd> or <kbd>⌫</kbd> |
| Close without choosing | Press <kbd>esc</kbd>, or let go in the middle or outside the ring |
| Open clipboard history | <kbd>⌃ Control</kbd> + <kbd>⌘ Command</kbd> + <kbd>V</kbd> |

Tools that need a choice, such as where to trim, open a small window with a preview. The rest run straight away and show a result you can open.

**Your originals stay as they are.** Edits are saved as new files next to the source. Deleting always means the Trash. Moving, copying, organizing and uninstalling can be undone.

### Make it yours

<p align="center">
  <img src="docs/styles.png" alt="The five ring styles side by side: ring, solar, glass, liquid and mono">
</p>

- **Look:** five styles, three materials (clear, frosted and solid) and any accent colour.
- **Rings:** reorder, add or remove slices in every ring. What you leave out is still there, under More or Utilities.
- **Your own slices:** add an app, a website, a folder or a Shortcut from the Shortcuts app.
- **Feel:** change both sets of keys, the hold delay, and how far you pull to choose.

## Tools

The ring matches what you drag, so an image never shows PDF tools.

### Images

- **Convert** to JPG, PNG, HEIC, TIFF or PDF, one file or many.
- **Compress** with a live preview, or to a target size.
- **Resize** by half, to a common size, or to exact pixels.
- **Background:** cut out the subject, or add a colour or gradient with padding and a shadow.
- **Crop, rotate and flip**, freely or to a set ratio.
- **Annotate** with arrows, shapes, freehand, text, highlights and numbered steps.
- **Redact** what you choose, or use **Share Safely** to look for faces, names, emails, phone numbers, addresses, card numbers and codes first. It can miss things, so check the picture before you share it.
- **Collage**, **read QR codes**, and **copy text** out of a picture.

### Video and audio

- **Convert** video to MP4, MOV or GIF, or keep only its sound. Convert audio to M4A, WAV, AIFF or FLAC.
- **Compress** by quality, or make a video fit under a size you set.
- **Trim, split and join**, including videos of different sizes.
- **Change speed** without changing the pitch.
- **Crop** a video, **save frames** as pictures, or **mute** it.

### PDF

- **Convert** to images, Word, Excel, PowerPoint or plain text. Scanned pages are read with text recognition.
- **Merge, split and organize:** reorder, rotate, delete or extract pages.
- **Sign and fill in forms**, with a signature you draw once.
- **Compress**, **add page numbers**, and **make scans searchable**.
- **Add or remove a password.**

### Files

- **Float** files above every window, then drag them out wherever you need them.
- **Shelf:** park files and find them again after a restart.
- **Move or copy** to recent and favourite folders, **AirDrop**, **rename** in bulk, **duplicate**, **zip** and **unzip**.
- **Convert** between Word, RTF, HTML and text, or to PDF.
- **Info** with dimensions and SHA-256, **copy the path or name**, or **open in Terminal**.
- **Uninstall an app** together with its settings, caches and other data. You see the full list, with sizes, before anything moves to the Trash.

### Quick ring

<p align="center">
  <img src="docs/clipboard.png" width="640" alt="Clipboard history, with search, filters and a preview">
</p>

- **Clipboard history** for text, links, colours, images and files, with search, stars and a queue that pastes items in order. It works entirely from the keyboard.
- **Screenshot** an area, window or screen, then annotate it or make it safe to share.
- **Music** at the edge of the screen for Apple Music and Spotify, with synced lyrics.
- **Focus** blurs every window except the one you're using.
- **Keep Awake** for a few hours or until you turn it off, even with the lid closed if you allow it.
- **Clean keyboard** locks the keys while you wipe them. Hold both Command keys to unlock.
- **Organize folder** sorts loose files by kind, with a preview first. **App leftovers** finds data from apps you've deleted.
- **Dark Mode, Mission Control, Lock, Mute, Emoji** and a **colour picker**.

## Permissions

Each one is optional. The welcome window and **Settings → General** offer them, or macOS asks when you first use a tool that needs one.

| Permission | Used for |
| --- | --- |
| Accessibility | Pasting from clipboard history, locking the keyboard, and Lock. The rings work without it, but open a little less promptly. |
| Screen Recording | Screenshots |
| Automation | Controlling Music and Spotify, Dark Mode, Lock, and reading the Finder folder or selection |

If Music or Spotify is already open when Navring starts, macOS asks about it then.

## Privacy

Navring has no analytics and no servers of its own. It goes online for three things only:

| What | Where | When |
| --- | --- | --- |
| Song lyrics | [LRCLIB](https://lrclib.net) | After you agree. It sends the title, artist, album and length of the song that is playing. |
| A website slice's icon | That website | Once, when you add the slice |
| New versions | GitHub | It checks once a day, which you can turn off in Settings. It downloads a new version only when you choose to update. |

**Clipboard history** is on by default and keeps items for 30 days, which you can change. It is stored in a folder only your account can read, but it is **not encrypted**. It skips anything a password manager marks as private. Time Machine leaves it out, but other backup apps may not. You can turn it off or exclude apps under **Settings → Clipboard**.

**Keep Awake with the lid closed** is off by default. Turning it on asks for your password once and adds a rule for your account in `/etc/sudoers.d`, which allows exactly two commands: `pmset -a disablesleep 0` and `pmset -a disablesleep 1`. You can remove it under **Settings → Awake**.

## Good to know

<details>
<summary><b>Images and video</b></summary>

- Redacting a HEIC or TIFF saves a PNG.
- Converting or compressing video turns surround sound into stereo, keeps only the first sound track, and turns HDR into standard range.

</details>

<details>
<summary><b>PDF</b></summary>

- Merging or organizing PDFs drops their bookmarks.
- Passwords use AES-128, the strongest macOS can write, and only the first 32 characters count.
- A PDF that restricts copying or editing needs its owner password, and its copies keep the same or stricter limits. If it also needed a password to open, its copies open with the owner password only.
- In Word and PowerPoint files made from a PDF, text that sits on a picture can appear twice.

</details>

<details>
<summary><b>Files</b></summary>

- Zip files over 4 GB and encrypted zips are not supported.
- A shelf entry follows its path. If another file takes that name, the shelf shows the new one.
- Uninstall looks for other copies of an app in the Applications folders and among the apps macOS knows about. A copy it cannot find may lose shared data, so check the list before you confirm.

</details>

## Uninstall

If you turned on Keep Awake with the lid closed, remove it first under **Settings → Awake**. Then:

```sh
brew uninstall --cask navring         # keep your settings
brew uninstall --cask --zap navring   # remove settings and clipboard history too
```

<details>
<summary><b>Without Homebrew</b></summary>

Quit Navring, then move these to the Trash:

- `/Applications/Navring.app`
- `~/Library/Application Support/Navring`
- `~/Library/Preferences/io.github.josthedude.Navring.plist`

If you deleted the app before removing the lid-closed rule, run:

```sh
sudo pmset -a disablesleep 0
sudo rm /etc/sudoers.d/navring-$(id -u)
```

</details>

## Development

Navring is written in Swift with SwiftUI and AppKit. It uses Apple's frameworks only and has no other dependencies.

```sh
./scripts/test.sh             # all tests
./scripts/test.sh PDFTests    # some of them
./scripts/build.sh            # build/Navring.app and a release zip

# Draw the ring views to PNG files without opening the app
swift build && .build/debug/Navring --snapshot out ring
```

Each folder in `Sources/Navring` is one part of the app (`Ring`, `Images`, `Media`, `PDF`, `Files`, `System`, `Music`, `Keyboard`), and `Core` holds what they share. [`docs/SPEC.md`](docs/SPEC.md) describes every feature and the rules the code follows.

### Releasing

Set the version in `Resources/Info.plist`, commit, and push a tag that matches it. GitHub builds, signs and publishes it, and updates the Homebrew casks.

- `v0.2.0` is a finished version. Everyone is told about it.
- `v0.2.0-beta.1` is a beta. Only people who asked for betas are told.

### Contributing

Bug reports, ideas and pull requests are welcome.

- **Bugs:** [open an issue](https://github.com/JosTheDude/navring/issues) with your macOS version, what you did and what happened. Remove anything private from files and screenshots first.
- **Pull requests:** for anything large, open an issue first. Run `./scripts/test.sh`, add a test for new logic, and use [Conventional Commits](https://www.conventionalcommits.org) (`feat:`, `fix:`, `docs:`).

## License

[MIT](LICENSE). Made by [barnav.pizza](https://barnav.pizza).
