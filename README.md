# PadLab: key binding and lighting for the Razer Tartarus V2 and Naga Hex V2 on macOS

PadLab is a new, from-scratch macOS app (SwiftUI, Apple Silicon, macOS 13 or later). It replaces the
discontinued Razer Synapse 2.0 for Mac. It contains no Razer code, and it doesn't use kernel drivers.

## What it does

**Keys:** for any key on the Tartarus V2 (keys 01–20, thumb key, space, D-pad) or the Naga Hex V2's
seven thumb-wheel buttons, you can:
- remap it to another key, which macOS's own key remapper does for that device only
- make it send a shortcut such as ⌘C or ⇧1 (PadLab sends these while it runs)
- disable it

**Tartarus scroll wheel:** scroll up, scroll down and the wheel click can each send a key or a shortcut,
or be disabled. Each notch of the wheel presses the key once. Your mouse and trackpad keep scrolling
normally.

Your normal keyboard isn't affected. If you quit PadLab, the devices go back to their factory keys.

**Lighting:**
- Tartarus V2: Off, Static, Breathing (random, one or two colours), Spectrum, Wave, Reactive, and
  brightness. The keypad stores the effect itself.
- Naga Hex V2: Off, Static, Breathing (random, one or two colours), Spectrum and Reactive, with a
  separate colour for the logo, scroll wheel and thumb wheel if you want, plus brightness. The mouse
  stores the effect itself.

PadLab sits in the menu bar. It restores your settings when a device is plugged in, and it can open
at login.

## Get it

**Easiest:** open this repository's **Releases** page, download **PadLab.dmg** from "PadLab (latest
build)", open it and drag PadLab to Applications. GitHub builds a new one automatically every time
the code changes.

The first time you open PadLab, macOS may say it can't verify the developer, because the app isn't
signed with a paid Apple developer account. Open System Settings > Privacy & Security, click **Open
Anyway**, then open PadLab again.

**Without GitHub:** run `./build.sh` in Terminal on your Mac (needs Apple's Command Line Tools:
`xcode-select --install`).

## First run: permissions

macOS will ask for two permissions. You can also find them under **Settings & Permissions** in the app.
- **Input Monitoring:** needed for lighting and for "Detect key".
- **Accessibility:** needed for shortcuts and disabled keys. Plain key remaps work without it.

After you allow PadLab in System Settings, quit and reopen it. Because the app is signed on your Mac
rather than by Apple, macOS may ask again after each rebuild.

## Using it

- Choose a device in the sidebar, then click a key. Pick **Key / shortcut**, then either click **Record
  from keyboard** and press what you want, or choose from the list and the ⌃ ⌥ ⇧ ⌘ toggles.
- If a key isn't where the diagram shows, click **Detect key** and press it on the device.
- Under **Lighting**, changes apply right away.

## Notes and limits

- Games that read the keyboard hardware directly ignore any key remapper, including this one. Most Mac
  games, including World of Warcraft, use normal macOS key events, which PadLab handles.
- Shortcuts rely on macOS telling PadLab which device a key came from. That part uses a macOS function
  that isn't public. If **Settings > Status > Device detection** says "Unavailable", or a shortcut also
  fires from your normal keyboard, turn on **Compatibility mode**. Up to 8 keys can then have shortcuts.
- Scroll wheel actions also rely on device detection, and Compatibility mode can't stand in for it.
  If you have "Natural scrolling" turned on, PadLab still uses the wheel's physical direction. If up
  and down are swapped on your unit, swap the two actions.
- The lighting commands are ported from openrazer's driver source and checked against it.
- Settings are stored in `~/Library/Application Support/PadLab/config.json`.

## Files

- `Sources/Keys.swift`: key tables (USB codes to Mac key codes)
- `Sources/Model.swift`: devices, settings, and how each binding is routed
- `Sources/KeyEngine.swift`: hidutil remaps, and the event tap for shortcuts
- `Sources/RazerHID.swift`: finding the devices and sending Razer control reports
- `Sources/Lighting.swift`: lighting effects for each device
- `Sources/AppState.swift`, `Views.swift`, `App.swift`: the app and its interface

## Device photos

On the Customize tab, switch from **Layout** to **Photo** and choose a picture of your device. A photo
you take yourself is ideal: the Tartarus from straight above, and the Naga Hex V2 from the side with
the thumb buttons in the middle. PadLab copies the picture into its own folder on your Mac. It never
goes into the app download or this repository. Click **Arrange buttons** to drag the markers onto the
buttons, then click a marker to set that button.

## Credits and license

PadLab's lighting protocol (report layout, command bytes, LED IDs, transaction IDs and control
interfaces) is ported from the openrazer project, https://github.com/openrazer/openrazer, which is
licensed GPL-2.0-or-later. Because of that, PadLab is also released under GPL-2.0-or-later. You can
use and change it freely. If you share it, share the source with it under the same license.
