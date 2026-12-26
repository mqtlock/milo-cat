<p align="center"><img src="docs/milo.gif" alt="Milo, a black pixel-art cat, walks along the top of a window, sits, grooms and wanders off" width="880"></p>

<h1 align="center">Milo Cat</h1>

<p align="center">A small black cat that lives on your Mac's screen and stays out of your way.<br>
Native Swift, AppKit and SpriteKit. No dependencies, no network access, no permissions.</p>

Milo sits on your windows and above your Dock. Most of the time he naps, grooms or watches. Every few
minutes he takes a short walk or hops to another window. Move his window and he rides along; close it
and he lands on his feet.

<p align="center"><img src="docs/poses.png" alt="Twelve of Milo's poses: sit, groom, stretch, walk, run, jump, stalk, held, dizzy, loaf, sleep and too hot" width="760"></p>

## He won't bother you

- Clicks go straight through him, and he never takes keyboard focus.
- He never touches your windows or your cursor.
- He makes no sounds unless you turn them on, and shows no notifications or popups.
- He moves away from the cursor while you type or click.
- He hides while an app is fullscreen or using the microphone.
- He respects the Reduce Motion setting.

## Install

1. Download `Milo-Cat.zip` from [Releases](../../releases/latest) and unzip it.
2. Move **Milo Cat** to Applications and open it.
3. The app isn't notarised by Apple, so macOS blocks it the first time. Open **System Settings > Privacy
   & Security**, scroll down and choose **Open Anyway**.

A cat icon appears in the menu bar. Needs macOS 15 or later on Apple silicon.

## Play with him

| Do this | What happens |
| --- | --- |
| Hold <kbd>Option</kbd> and drag him | Pick him up, carry him, throw him |
| Move the cursor slowly back and forth over him | He closes his eyes and leans in |
| <kbd>Ctrl</kbd> <kbd>Option</kbd> <kbd>C</kbd> | Hide or show him |
| Menu bar icon | Activity, size, naps, sounds and the rest |

He also stalks near your cursor now and then, sleeps when you're away, gets sleepier at night, slows
down on low battery, and fans himself when your Mac is working hard.

### Feeding him files

This is off until you turn on **File Feeding** in the menu. Then hold a dragged file over him for 0.7
seconds and drop it when he opens his mouth. The file goes to the Trash, and **Undo Last Snack** puts it
back. He refuses folders, apps, links, several files at once, and anything on an external, network or
cloud-storage drive.

## Performance

Measured on a 14" M5 MacBook Pro, release build.

| | CPU, one core | Memory |
| --- | --- | --- |
| Moving non-stop | 2.8% | 64 MB |
| Sitting | 0.2% | 20 MB |

## Known limits

- The Dock's exact width needs Accessibility permission, so it is estimated. Milo may stand slightly past
  its end.
- With the Dock on another display, a maximised window on the notched display can look fullscreen, and Milo
  hides.
- macOS may show its own notice for Launch at Login, and may ask before Milo moves a file out of a
  protected folder.

## Uninstall

1. In the menu, turn off **Launch at Login** if you used it, then choose **Quit Milo**.
2. Move **Milo Cat** to the Trash.
3. To clear his settings too, run `defaults delete local.milo.cat`.

## Build it yourself

Built with Xcode 27.3 (Swift 6).

```sh
./build.sh    # makes dist/Milo Cat.app
swift test    # runs the tests
```

| Folder | Contents |
| --- | --- |
| `Sources/CatCore` | State machine, physics, screen geometry, feeding rules and the sprites. No AppKit. |
| `Sources/MiloCat` | The panel, rendering, system monitors and menu. |
| `Tests` | Tests for behaviour, coordinates and feeding safety. |

Milo is drawn entirely by code in `Sprites.swift`; there are no image files. After changing him, refresh the
pictures above with `MiloCat --hero docs/milo.gif` and `MiloCat --poses docs/poses.png`.
