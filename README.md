# Discord CSS Injector for Windows

Version 1.0.0 — Windows 10 or 11, Discord Stable.

This tool applies a CSS file of your choice to Discord on your PC. Drop the file on the launcher, and the tool locates Discord, restarts it, and loads your style. Discord files are left untouched and nothing is sent over the internet: everything happens on your machine.

## Quick start

1. Prepare a CSS file encoded in UTF-8.
2. Drag that file onto `Injector-Discord.bat`.
3. Let the program run for about ten seconds. Discord closes, reopens, and your style appears.
4. To switch styles, drop another file on the same launcher. To return to the default look, restart Discord in the usual way.

Keep `inject.ps1` in the same folder as the `.bat` file.

## How it works

The launcher hands the work to PowerShell, which carries out the following steps:

- locating `Discord.exe` (running process, install folder, Start menu shortcut, Windows registry);
- fully closing Discord, including its tray icon;
- relaunching Discord with the `--remote-debugging-port=9222` option;
- waiting until local port 9222 is available;
- sending the contents of your CSS file into the Discord window through the Chrome DevTools protocol.

## Important notes

- The applied style is temporary. A normal Discord restart, or a refresh with Ctrl+R, removes it. Simply run the launcher again to bring it back.
- While Discord runs with the debug port open, any program on your machine can drive the Discord window through that port. Close Discord when you no longer need it in that state.
- The CSS file must not be empty. The selectors you use depend on the Discord interface and may stop working after an application update.
- Windows may show a warning for an unsigned script. That is expected behaviour for a small local utility of this kind.

## Troubleshooting

- **Discord not found:** check that Discord Stable is installed, then run the launcher again.
- **Cannot connect to port 9222:** Discord may have needed more time to start. Quit Discord completely and run the launcher again.
- **Style disappeared:** that is normal after a Discord restart. Drop your CSS file on the launcher again.

## Before the first run

Both code files are short. Open them in a text editor to review their contents before launching them ;)
