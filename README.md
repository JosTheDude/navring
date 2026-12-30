# Navring

A free, open source radial menu for the Mac. Drag a file, press Option, and a ring of tools for that kind of file opens under the pointer. Hold Option and Command with nothing dragged, and the Quick ring opens, with tools that need no file. Both sets of keys can be changed in Settings.

<img src="docs/ring.png" width="380" alt="The image ring, with Compress highlighted">

Needs macOS 14 or later. Files are processed on your Mac. The app uses the network for three things only: song lyrics from LRCLIB, after asking, the icon of a website you add as a slice, and a daily look at GitHub for a newer version, which you can turn off in Settings.

## What it does

| Ring | Tools |
| --- | --- |
| Images | Convert, compress, resize, remove or add a background, crop, annotate, redact, Share Safely, collage, read QR codes, copy text |
| Video | Convert, GIF, compress to a size, trim, split, join, speed, crop, stills, mute |
| Audio | Convert, compress, trim, split, join, speed |
| PDF | Convert to images, Word, Excel, PowerPoint or text, merge, split, organize, sign, fill forms, compress, password, make searchable, page numbers |
| Files | Convert documents, float, shelf, AirDrop, move, copy, rename, zip, info, uninstall an app, open in Terminal |
| Quick | Clipboard history, screenshot, Focus, Keep Awake, Dark Mode, Mission Control, Lock, Mute, emoji, colour picker, music, clean the keyboard, organize a folder, find leftovers |

Originals are never overwritten. New files land next to the source, and deleting always means the Trash.

You can reorder every ring, add apps, websites, folders and Shortcuts as slices, and choose from five styles and three materials.

## Install

Build it from source with Apple's Command Line Tools (`xcode-select --install`). Xcode is not needed.

```sh
git clone https://github.com/JosTheDude/navring.git
cd navring
./scripts/build.sh install
```

This builds `build/Navring.app` and copies it to `/Applications`, replacing any copy already there.

Release downloads are not notarized by Apple, so macOS blocks the first launch. Open System Settings, Privacy & Security, and choose Open Anyway.

### Keep permissions between builds

macOS ties permissions to the app's signature, and an unsigned build gets a new one each time. To sign with your own certificate, including a self-signed one, set its name first:

```sh
export SIGN_IDENTITY="My Code Signing"
```

## Permissions

The welcome window offers each of these, and so does Settings, General. Skip any of them and macOS asks when you first use the feature that needs it. If Music or Spotify is already open, it asks about that one when Navring starts.

| Permission | Used for |
| --- | --- |
| Accessibility | Pasting from clipboard history, locking the keyboard and Lock. The rings work without it, a little less promptly. |
| Screen Recording | Screenshots |
| Automation | Controlling Music and Spotify, Dark Mode, Lock (through System Events), and reading the Finder folder or selection |

**Keep Awake with the lid closed** is off by default. Turning it on asks for your password once and adds a rule for your account, `/etc/sudoers.d/navring-` followed by your user number, which allows exactly two commands: `pmset -a disablesleep 0` and `pmset -a disablesleep 1`. Remove it under Settings, Awake, before you delete the app, or run:

```sh
sudo pmset -a disablesleep 0
sudo rm /etc/sudoers.d/navring-$(id -u)
```

**Clipboard history** opens from the Quick ring or with ⌃⌘V, and works entirely from the keyboard. It is on by default and kept for 30 days in a folder only your account can read. It is not encrypted. Time Machine leaves it out, but other backup apps may not. It skips entries that password managers mark as private. Turn it off or exclude apps under Settings, Clipboard.

## Good to know

- Redacting a HEIC or TIFF saves a PNG.
- Re-encoding turns surround sound into stereo, keeps the first sound track only, and turns HDR into standard range.
- Merging or organizing PDFs drops their bookmarks.
- Zip files over 4 GB and encrypted zips are not supported.
- A PDF that restricts copying or editing needs its owner password, and its copies keep the same or stricter limits.
- If such a PDF also needed a password to open, its copies open with the owner password only. The old reading password no longer works on them.
- A shelf entry follows its path. If another file takes that name, the shelf shows the new one.
- Uninstall looks for other copies of an app in the Applications folders and among the apps macOS knows about. A copy it cannot find may lose shared data, so check the list before you confirm.
- In Word and PowerPoint files made from a PDF, text that sits on a picture can appear twice.

## Develop

```sh
./scripts/test.sh             # all tests
./scripts/test.sh PDFTests    # some of them
swift build && .build/debug/Navring --snapshot out ring   # render views to PNG
```

`docs/SPEC.md` describes every feature. Each folder in `Sources/Navring` is one module, and `Core` holds what they share. There are no dependencies.

## License

[MIT](LICENSE)
