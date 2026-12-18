# Explorer Order for VLC

Open a video from Windows File Explorer, and VLC plays the whole folder **in the order you see in Explorer**. Next and Previous follow that order too.

Sorted by date, size, length, or name, up or down: what Explorer shows is what VLC plays.

It also adds keys that VLC 3 does not have: **3** to [rotate the video](#rotate-the-video), **Delete** to [move the video to the Recycle Bin](#delete-the-video), and **4** to [select the video in File Explorer](#select-the-video-in-file-explorer).

> This is an independent project. It is not made, endorsed, or supported by VideoLAN.

## Before and after

A folder in Explorer, sorted by **Date modified, newest first**:

```
Holiday.mp4      <- newest
Birthday.mp4
Concert.mp4      <- you open this one
Airport.mp4
```

| | VLC alone | With Explorer Order |
|---|---|---|
| Playlist | `Concert` only | `Holiday, Birthday, Concert, Airport` |
| Starts with | `Concert` | `Concert` |
| Next | nothing to play | `Airport` |
| Previous | nothing to play | `Birthday` |
| You change the sort in Explorer | no effect | the next video you open uses the new order |

## Requirements

- Windows 10 or 11
- VLC **3.0.2 or a newer 3.x version**, desktop version from [videolan.org](https://www.videolan.org/vlc/)
- Nothing else. The small program is compiled on your PC by the compiler that is already part of Windows (.NET Framework 4).
- No administrator rights

| Tested | Result |
|---|---|
| VLC 3.0.24, 3.0.16 and 3.0.2, 64-bit | works |
| VLC 3.0.21, 32-bit | works |
| Windows 11, 64-bit | works |
| Windows 10, Windows on ARM | not tested |
| VLC 4 (development version), VLC 2 | not supported |
| Portable VLC, VLC from the Microsoft Store | not supported |

## Install

1. Download this repository (**Code > Download ZIP**) and extract it.
2. Close VLC.
3. Open the extracted folder, click the address bar, type `powershell`, and press Enter. Do not use "Run as administrator".
4. Run:

   ```powershell
   powershell -ExecutionPolicy Bypass -File install.ps1
   ```

`-ExecutionPolicy Bypass` applies to this one command only. It does not change your PC's settings. You can read all the code first: it is five short files.

After that you can delete the downloaded folder.

## Use

Open a video from File Explorer:

- **VLC is your default player:** double-click the video.
- **VLC is not your default player:** right-click the video > **Open with** > **VLC media player**. Windows may show the name **Explorer Order (plays in VLC)** instead. Both do the same thing.

If you select several videos and open them together, only those play.

### Rotate the video

Press **3** while a video plays or is paused. Each press turns the picture 90 degrees clockwise:

0 -> 90 -> 180 -> 270 -> 0

The playback position does not change, and the video file is never modified. The next video starts unrotated.

**To use another key:**

1. Press `Win + R`, type `%APPDATA%\vlc\video-rotate-key.txt`, and press Enter.
2. Replace `3` with the key you want, and save. You can use a letter, a digit, a sign, or `F1` to `F12`, alone or with `Ctrl`, `Alt`, or `Shift`. For example: `r`, `F7`, `Ctrl+r`.
3. Close VLC and open it again.

### Delete the video

Press **Delete** while a video plays. VLC plays the next video, and the one you were watching goes to the **Recycle Bin**. It is not deleted for good: you can restore it from the Recycle Bin.

The file moves a moment after the next video starts, because VLC keeps a file locked while it plays it.

### Select the video in File Explorer

Review videos in VLC with their folder open in File Explorer. Press **4** on each video you want to keep, rename or move. It becomes selected in Explorer, like a Ctrl+click. Press **4** again on it to unselect it. When you are done, switch to Explorer once and work on all the selected files together.

- Files you selected yourself stay selected.
- VLC keeps the keyboard and keeps playing. Explorer's windows do not move.
- VLC shows "Selected in Explorer" or "Unselected in Explorer" for a moment. If the folder is not open in Explorer, it says so, and nothing happens.

VLC's own shortcuts are in **Tools > Preferences > Hotkeys**. Choose a key that is not in that list. If VLC already uses the key, both things happen. The installer warns you about this.

## Uninstall

Close VLC and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ExplorerOrder\install.ps1" -Uninstall
```

This removes the two scripts and the rotate key file, and restores the VLC setting and the Windows commands. Your other VLC settings are kept.

Uninstall this **before** you uninstall VLC or move to VLC 4.

## What it changes

VLC itself is not modified. No VLC file is replaced.

| Where | What |
|---|---|
| `%LOCALAPPDATA%\ExplorerOrder\` | New folder: the program, its source, and the installer |
| `%APPDATA%\vlc\lua\intf\` | Three new scripts that VLC loads: `explorer_order.lua`, `video_rotate.lua` and `explorer_keys.lua` |
| `%APPDATA%\vlc\video-rotate-key.txt` | New file: the key that rotates the video |
| `%APPDATA%\vlc\vlcrc` | One setting: the three scripts are added to `extraintf`. Other interfaces and scripts you use stay on. |
| `HKEY_CURRENT_USER\Software\Classes` | The "open" command of VLC's 57 video types, and of VLC in the **Open with** list, for your Windows user only |

## How it works

```
You open a video
   -> Windows starts ExplorerOrder.exe
      -> it asks File Explorer for the files in the order shown
      -> it writes that list to %APPDATA%\vlc\explorer-order.txt
   -> explorer_order.lua, running inside VLC, reads the list, deletes the file, and plays
```

For the order, a script alone is not enough. VLC scripts cannot see File Explorer, so they can only guess the order.

If anything goes wrong, the program opens the video in VLC the normal way.

`video_rotate.lua` waits for the key and turns on VLC's own `transform` video filter, the same one as in **Tools > Effects and Filters > Video Effects > Geometry**.

`explorer_keys.lua` waits for the Delete and 4 keys and writes the file's full path to a request file in `%APPDATA%\vlc\`. `ExplorerOrder.exe` stays in the background while VLC is open and carries out the request: it sends the file to the Recycle Bin once VLC has closed it, or selects or unselects it in the Explorer window of its folder. A VLC script cannot reach the Recycle Bin or Explorer by itself.

## Known limitations

- The order is read when you open a video. If you change the sort later, open a video again.
- Opening a video replaces the current VLC playlist.
- Videos opened from the desktop, or from another app or file manager, play in name order.
- Only video files are queued. Music opens the normal way.
- Very large folders take longer to start: about 1 second with 1,300 videos and 2 seconds with 3,000 on the author's PC.
- While a video is rotated, the processor turns the picture instead of the graphics card. On the author's PC (Ryzen 5 5500GT), 1080p at 60 pictures per second stays smooth, but 4K at 60 drops to about 25.
- When you rotate in a normal window, VLC also resizes the window to fit the picture. To stop that, turn off **Resize interface to video size** in VLC's preferences.
- When the playlist panel has the keyboard focus, Delete removes the item from the playlist (VLC's own behavior), and the file stays. Click the video first.
- If VLC was opened some other way than by opening a video (for example from the Start menu), a black command window flashes for a moment the first time you press Delete or 4.
- 4 works when the video's own folder is open in Explorer, not in search results or the desktop. If the folder is open in several windows or tabs, the first one found is used.
- VLC cannot load scripts if your Windows user name has characters outside your Windows language. The installer checks this and stops.

## Troubleshooting

| Problem | Fix |
|---|---|
| Only one video plays, or the rotate key does nothing | VLC's preferences were reset or restored from a backup. Close VLC and run `install.ps1` again. |
| A video takes about 5 seconds to open | VLC was open but did not answer, for example because it is stuck. Close all VLC windows and open the video again. |
| The rotate key types into a box instead | Click the video first. While you type in a search box, keys go to the box. |
| "Close VLC first" but no window is open | End `vlc.exe` in Task Manager. |
| Videos do not open after you reinstalled VLC in another folder | Run `install.ps1` again, so that it finds the new location. |
| Windows or your antivirus blocks `ExplorerOrder.exe` | The program is compiled on your PC and has no digital signature, so strict settings such as Smart App Control may block it. Uninstall this if you cannot allow it. |

## Tests

Close VLC, then run:

```powershell
powershell -STA -ExecutionPolicy Bypass -File tests\order.tests.ps1
powershell -ExecutionPolicy Bypass -File tests\install.tests.ps1
powershell -STA -ExecutionPolicy Bypass -File tests\play.tests.ps1
powershell -STA -ExecutionPolicy Bypass -File tests\rotate.tests.ps1
powershell -STA -ExecutionPolicy Bypass -File tests\close.tests.ps1
```

They use temporary folders, a temporary registry key, and a private copy of your VLC. Your own VLC settings are not touched.

## License

Copyright (C) 2026 Joncas0

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 2 of the License, or (at your option) any later version. It comes with no warranty. See [LICENSE](LICENSE).

## Credits

- Created and maintained by [Joncas0](https://github.com/Joncas0), developed with the help of Claude, an AI assistant by Anthropic.
- [VLC media player](https://www.videolan.org/vlc/) is made by VideoLAN and the VLC authors. This repository contains no VLC code. It uses VLC's documented [Lua scripting interface](https://github.com/videolan/vlc/blob/3.0.x/share/lua/README.txt).
- [vlc-next-in-folder](https://github.com/diegogliarte/vlc-next-in-folder) solves a similar problem with a fixed sort order. We tried it before making this project. No code from it is used here.

VideoLAN, VLC, and VLC media player are trademarks of VideoLAN. Windows is a trademark of Microsoft. They are used here only to say what this project works with.
