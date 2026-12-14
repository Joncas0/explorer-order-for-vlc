# Explorer Order for VLC

Open a video from Windows File Explorer, and VLC plays the whole folder **in the order you see in Explorer**. Next and Previous follow that order too.

Sorted by date, size, length, or name, up or down: what Explorer shows is what VLC plays.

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

`-ExecutionPolicy Bypass` applies to this one command only. It does not change your PC's settings. You can read all the code first: it is three short files.

After that you can delete the downloaded folder.

## Use

Open a video from File Explorer:

- **VLC is your default player:** double-click the video.
- **VLC is not your default player:** right-click the video > **Open with** > **VLC media player**. Windows may show the name **Explorer Order (plays in VLC)** instead. Both do the same thing.

If you select several videos and open them together, only those play.

## Uninstall

Close VLC and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ExplorerOrder\install.ps1" -Uninstall
```

This restores the two VLC settings and the Windows commands as they were before. Other VLC settings you changed in the meantime are kept.

Uninstall this **before** you uninstall VLC or move to VLC 4.

## What it changes

VLC itself is not modified. No VLC file is replaced.

| Where | What |
|---|---|
| `%LOCALAPPDATA%\ExplorerOrder\` | New folder: the program, its source, the installer, and a copy of your VLC settings file from before |
| `%APPDATA%\vlc\lua\intf\explorer_order.lua` | New file: a script that VLC loads |
| `%APPDATA%\vlc\vlcrc` | Two settings: `luaintf` is added to `extraintf`, and `lua-intf` becomes `explorer_order` |
| `HKEY_CURRENT_USER\Software\Classes` | The "open" command of VLC's 57 video types, and of VLC in the **Open with** list, for your Windows user only |

## How it works

```
You open a video
   -> Windows starts ExplorerOrder.exe
      -> it asks File Explorer for the files in the order shown
      -> it writes that list to %APPDATA%\vlc\explorer-order.txt
   -> explorer_order.lua, running inside VLC, reads the list, deletes the file, and plays
```

A script alone cannot do this. VLC scripts cannot see File Explorer, so they can only guess the order.

If anything goes wrong, the program opens the video in VLC the normal way.

## Known limitations

- The order is read when you open a video. If you change the sort later, open a video again.
- Opening a video replaces the current VLC playlist.
- Videos opened from the desktop, or from another app or file manager, play in name order.
- Only video files are queued. Music opens the normal way.
- VLC can load only one script with the `lua-intf` setting. If you already use one, it is off until you uninstall this. The installer tells you.
- Very large folders take longer to start: about 1 second with 1,300 videos and 2 seconds with 3,000 on the author's PC.
- VLC cannot load scripts if your Windows user name has characters outside your Windows language. The installer checks this and stops.

## Troubleshooting

| Problem | Fix |
|---|---|
| Only one video plays, without the rest of the folder | VLC's preferences were reset or restored from a backup. Close VLC and run `install.ps1` again. |
| A video takes about 5 seconds to open | VLC was open but did not answer, for example because it is stuck. Close all VLC windows and open the video again. |
| "Close VLC first" but no window is open | End `vlc.exe` in Task Manager. |
| Videos do not open after you reinstalled VLC in another folder | Run `install.ps1` again, so that it finds the new location. |
| Windows or your antivirus blocks `ExplorerOrder.exe` | The program is compiled on your PC and has no digital signature, so strict settings such as Smart App Control may block it. Uninstall this if you cannot allow it. |

## Tests

Close VLC, then run:

```powershell
powershell -STA -ExecutionPolicy Bypass -File tests\order.tests.ps1
powershell -ExecutionPolicy Bypass -File tests\install.tests.ps1
powershell -STA -ExecutionPolicy Bypass -File tests\play.tests.ps1
```

They use temporary folders, a temporary registry key, and a private copy of your VLC. Your own VLC settings are not touched.

## License

Copyright (C) 2026 Joncas0

This program is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation, either version 2 of the License, or (at your option) any later version. It comes with no warranty. See [LICENSE](LICENSE).

## Credits

- Created and maintained by [Joncas0](https://github.com/Joncas0), developed with the help of Claude, an AI assistant by Anthropic.
- [VLC media player](https://www.videolan.org/vlc/) is made by VideoLAN and the VLC authors. This repository contains no VLC code. It uses VLC's documented [Lua scripting interface](https://github.com/videolan/vlc/blob/3.0.x/share/lua/README.txt).
- [vlc-next-in-folder](https://github.com/diegogliarte/vlc-next-in-folder) solves a similar problem with a fixed sort order. No code from it is used here.

VideoLAN, VLC, and VLC media player are trademarks of VideoLAN. Windows is a trademark of Microsoft. They are used here only to say what this project works with.
