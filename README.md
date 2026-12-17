# Sunbird removal guide: Windows, Linux, macOS

Complete local tools and instructions to remove the **Sunbird** launcher, loader and leftovers for Discord Phoenix on Windows, Linux and macOS.

Files in this folder:

| File | Purpose |
|---|---|
| `Remove-Sunbird.ps1` | Windows cleanup and `discord://` handler repair. Read-only audit unless `-Apply` is passed. |
| `sunbird-uninstall.sh` | Linux cleanup. Read-only audit unless `--apply` is passed. |
| `sunbird-uninstall-macos.sh` | macOS cleanup. Read-only audit unless `--apply` is passed. |
| `uninstall` | POSIX entry point served at `/uninstall` and `/uninstall.sh`; selects Linux or macOS and forwards arguments. |
| `worker/build.mjs` | Generates `worker/index.js` from the scripts above. |
| `worker/index.js` | Cloudflare Worker `sunbird-uninstall` serving the scripts on `krexizm.cc`. |
| `README.md` | This guide, usage and verification steps. |
| `LOCAL-PC-AUDIT.md` | Machine-specific read-only findings and expected removal footprint from the Windows PC this guide was written for. |

None of the scripts remove Discord Phoenix, Discord accounts, cache, store data or login credentials. They remove Sunbird and Sunbird-only runtime data.

## Hosted curl entry points

Hosted on `https://krexizm.cc` by the `sunbird-uninstall` Cloudflare Worker:

| URL | Content |
|---|---|
| `https://krexizm.cc/uninstall` | OS-detecting POSIX entry for `curl ... \| sh` (Linux and macOS) |
| `https://krexizm.cc/uninstall.sh` | Same POSIX entry |
| `https://krexizm.cc/sunbird-uninstall.sh` | Linux script directly |
| `https://krexizm.cc/sunbird-uninstall-macos.sh` | macOS script directly |
| `https://krexizm.cc/Remove-Sunbird.ps1` | Windows PowerShell script (also `/uninstall-macos.sh` and `/uninstall.ps1` aliases) |

Linux / macOS:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply --keep-runtime
```

Windows:

```powershell
irm https://krexizm.cc/uninstall.ps1 -OutFile .\Remove-Sunbird.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1 -Apply
```

`/uninstall` checks `uname -s` (`Linux` uses `/sunbird-uninstall.sh`, `Darwin` uses `/sunbird-uninstall-macos.sh`), downloads the matching script over HTTPS to a temporary file with `mktemp`, runs it with the original arguments, and deletes the temporary file. The audit is the default; nothing changes without `--apply` or `-Apply`.

Hosting details: the Worker is named `sunbird-uninstall` and is routed on `krexizm.cc/uninstall*`, `krexizm.cc/sunbird-uninstall*`, and `krexizm.cc/Remove-Sunbird.ps1`. After editing any script, run `node worker/build.mjs`, upload `worker/index.js` as the `sunbird-uninstall` Worker, and purge the cached endpoint URLs so stale copies are not served.

---

## Read this first: why Phoenix is "locked out"

Discord Phoenix is in early access and ships with an **access gate**. Sunbird works by injecting its loader into Phoenix on launch; that loader is what opens the gate so Phoenix becomes usable:

- Windows: `%LOCALAPPDATA%\Sunbird\phoenix.dll` is injected by `sunbird.exe`.
- Linux: `libphoenix.so` from `~/.local/share/sunbird` is loaded into the Phoenix binary.
- macOS: `libphoenix.dylib` from `~/Library/Application Support/Sunbird` is injected into the `Sunbird.app` copy of Phoenix.

Consequences:

1. If `%LOCALAPPDATA%\Sunbird` was deleted manually, `phoenix.dll` is gone. Starting `Discord.exe` directly is stock Phoenix and will stop at the access gate unless that account/build is actually allowed through.
2. If a shortcut still points at `C:\Users\<you>\AppData\Local\Sunbird\sunbird.exe`, it silently fails once the launcher is deleted.
3. The official Windows uninstaller removes Sunbird but leaves `discord://` links pointing at the deleted `sunbird.exe` until Phoenix re-registers itself or the registry value is repaired.
4. The access-gate-only mode is still Sunbird: the **Sunbird (access gate only)** shortcut runs `sunbird.exe --no-runtime` (Windows) or `sunbird --no-runtime` (Linux). It opens the gate with no plugins. **macOS has no gate-only launcher.**

Removing Sunbird does not grant Phoenix access. If you remove Sunbird completely and your account is not allowed through Phoenix's gate, stock Phoenix will remain gated. The only options then are legitimate Phoenix access or keeping Sunbird installed and using its access-gate-only launcher. The cleanup scripts below deliberately do not try to patch or bypass the gate.

---

## What the official uninstallers remove and leave

Source basis: upstream `github.com/sunbird-tools/sunbird`, commit `f5d3c13b336d0e002cf5079dc3b22d51c22dd738` (`README.md`, `crates/inject/src/main.rs`, `crates/inject/src/shortcuts.rs`, `crates/ui-desktop/src/windows.rs`, `crates/ui-desktop/src/macos.rs`, `scripts/install-discord.sh`, `scripts/sunbird-linux.sh`, `scripts/sunbird-macos.sh`).

| OS | Official command | What it removes | What it leaves behind |
|---|---|---|---|
| Windows | `%LOCALAPPDATA%\Sunbird\sunbird.exe --uninstall` | `%LOCALAPPDATA%\Sunbird`; `Sunbird.lnk`, `Sunbird (access gate only).lnk` and Desktop `Sunbird.lnk`; `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Sunbird`; retargets direct Start Menu/Desktop/Taskbar shortcuts pointing at `sunbird.exe` back to Phoenix | Sunbird runtime data `%LOCALAPPDATA%\DiscordPhoenix\sunbird` (plugins, storage, `launcher.conf`, `debug-shell-token`); `HKCU\...\Explorer\StartupApproved\Run\Sunbird`; `HKCU\Software\Classes\discord\shell\open\command` if it still says `sunbird.exe`; nested shortcuts (uninstaller scans only direct children of the standard shortcut folders). Cannot run at all if `sunbird.exe` was already deleted. |
| Linux | `curl -fsSL https://assets.sunbird.tools/plugins/sunbird-linux.sh \| sh -s -- --uninstall` | `~/.local/share/sunbird`; `~/.local/bin/sunbird` only if it is Sunbird's symlink; `com.discord.libdiscord.desktop`, `sunbird.desktop`, `sunbird-gate-only.desktop`; Sunbird icon; `~/.config/autostart/sunbird.desktop` | Sunbird runtime data `${XDG_DATA_HOME:-~/.local/share}/discord-phoenix/sunbird`; stale `x-scheme-handler/discord` association in `mimeapps.list`; desktop database cache. The overwritten Discord menu entry is deleted, so Phoenix may have no app-menu entry. |
| macOS | `curl -fsSL https://assets.sunbird.tools/plugins/sunbird-macos.sh \| sh -s -- --uninstall` | `~/Library/Application Support/Sunbird`; `/Applications/Sunbird.app`; `~/Applications/Sunbird.app`; `~/Library/LaunchAgents/tools.sunbird.launcher.plist` | Sunbird runtime data `~/Library/Application Support/libdiscord/sunbird`; loaded LaunchAgent until logout (plist is deleted without `launchctl bootout`); LaunchServices registration; `/Applications/Sunbird.app` needs admin rights to remove. |

The upstream Discord Phoenix uninstaller (`install-discord.sh --uninstall`) removes the Phoenix app directory and keeps Discord data/login. On Windows that script has no Phoenix removal branch; on this PC the `DiscordPhoenix` Apps & features entry is orphaned because its `DiscordPhoenixSetup.exe` is missing.

---

## Recommended removal

The scripts in this folder are deterministic and work even when Sunbird's own uninstaller can no longer run. Run them from this folder, or use the hosted entry points above.

### Windows

Download the script once and run the audit first (no changes):

```powershell
irm https://krexizm.cc/uninstall.ps1 -OutFile .\Remove-Sunbird.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1
```

Close Discord Phoenix, then apply:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1 -Apply
```

Keep Sunbird runtime data (plugins/settings) instead:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1 -Apply -KeepRuntimeData
```

What `Remove-Sunbird.ps1 -Apply` does:

- Refuses to run if `sunbird.exe` or a Discord Phoenix process under `%LOCALAPPDATA%\DiscordPhoenix` / `%LOCALAPPDATA%\Sunbird` is running. Exit code 1, no changes made.
- Recursively scans user and all-users Start Menu, Desktop, and the Taskbar pinned folder for `.lnk` files.
  - Removes `Sunbird.lnk` and `Sunbird (access gate only).lnk`, and other `Sunbird*` shortcuts that target `sunbird.exe`.
  - Retargets other shortcuts targeting `%LOCALAPPDATA%\Sunbird\sunbird.exe` (for example `Discord Phoenix.lnk`) to the Phoenix executable, strips `--no-runtime` / `--gate-only`, fixes the working directory if it pointed at Sunbird, and fixes the icon if it referenced `sunbird.exe`.
- Removes `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Sunbird` only if it references `sunbird.exe`.
- Removes `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run\Sunbird`.
- If `HKCU\Software\Classes\discord\shell\open\command` references `sunbird.exe`, rewrites it to `"<Phoenix exe>" --url -- "%1"`. If it already points elsewhere, it is left alone.
- Deletes `%LOCALAPPDATA%\Sunbird`.
- Deletes Sunbird runtime directories, including `%LOCALAPPDATA%\DiscordPhoenix\sunbird` and any `<Discord install>\phoenix\sunbird` variants for Stable/PTB/Canary, unless `-KeepRuntimeData` is given.
- Never touches `%LOCALAPPDATA%\DiscordPhoenix\app`, `accounts`, `store`, `cache`, `logs`, `%APPDATA%\DiscordPhoenix`, or shortcuts not pointing at Sunbird.

Optional official-first route: if `%LOCALAPPDATA%\Sunbird\sunbird.exe` still exists, you can run `& "$env:LOCALAPPDATA\Sunbird\sunbird.exe" --uninstall` first, then run `Remove-Sunbird.ps1 -Apply` to clean what it leaves. Skip the official command if the file is already gone.

### Linux

Audit only:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh
```

Apply:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply
```

Keep runtime data:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply --keep-runtime
```

Local equivalent from this folder: `sh ./sunbird-uninstall.sh [--apply] [--keep-runtime]`.

What `sunbird-uninstall.sh --apply` does:

- Refuses to run when `pgrep` sees `sunbird`, `discord-phoenix` or `DiscordDevelopment`. Exit code 1, no changes made.
- Removes `~/.local/bin/sunbird` only when it is a symlink resolving to `${XDG_DATA_HOME:-~/.local/share}/sunbird/sunbird`; a foreign symlink is skipped, a regular file is reported.
- Removes `com.discord.libdiscord.desktop` only if its `Exec` points at Sunbird's launcher (`$SUNBIRD_HOME/sunbird`); a direct Phoenix desktop entry is preserved.
- Removes `sunbird.desktop`, `sunbird-gate-only.desktop`, `tools.sunbird.Sunbird.svg`, and `~/.config/autostart/sunbird.desktop`.
- Removes an exact single-handler `x-scheme-handler/discord=com.discord.libdiscord.desktop` line from `~/.config/mimeapps.list` or `$XDG_DATA_HOME/applications/mimeapps.list` when the overriding desktop entry is gone. Multi-handler associations are reported instead of edited.
- Deletes `${XDG_DATA_HOME:-~/.local/share}/sunbird`.
- Deletes `${LIBDISCORD_DATA_DIR:-${XDG_DATA_HOME:-~/.local/share}/discord-phoenix}/sunbird` unless `--keep-runtime` is given.
- Runs `update-desktop-database` if available.
- Never touches `~/.local/opt/discord-phoenix`, the Discord data directory outside `sunbird/`, or login credentials.

### macOS

Audit only:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh
```

Apply:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply
```

Keep runtime data:

```sh
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply --keep-runtime
```

Local equivalent from this folder: `sh ./sunbird-uninstall-macos.sh [--apply] [--keep-runtime]`.

What `sunbird-uninstall-macos.sh --apply` does:

- Refuses to run while a `sunbird` process or Sunbird's Phoenix copy is running. Exit code 1, no changes made.
- If the `tools.sunbird.launcher` LaunchAgent is loaded in `gui/$(id -u)`, stops it with `launchctl bootout` before deleting `~/Library/LaunchAgents/tools.sunbird.launcher.plist`.
- Deletes `/Applications/Sunbird.app` and `~/Applications/Sunbird.app`, and asks LaunchServices to unregister them.
- Deletes `~/Library/Application Support/Sunbird`.
- Deletes `~/Library/Application Support/libdiscord/sunbird` unless `--keep-runtime` is given.
- If `/Applications/Sunbird.app` cannot be removed for permission reasons, it reports the failure and prints the `sudo rm -rf` command to run manually.
- Never touches the original Phoenix app in `~/Applications`, `~/Library/Application Support/libdiscord` data, Keychain entries, or login credentials.

---

## If you also want Discord Phoenix removed

Do this only after deciding you do not want Phoenix at all. The scripts in this folder do not do this.

### Linux and macOS

Upstream `install-discord.sh --uninstall` removes the Phoenix app folder/bundle and keeps Discord data/login. On Linux it also invokes Sunbird's uninstaller when the Sunbird launcher points at the removed Phoenix directory; on macOS it prints the Sunbird uninstall command instead.

```sh
# Linux and macOS: remove the Phoenix app bundle/folder, keep data/login
curl -fsSL https://assets.sunbird.tools/plugins/install-discord.sh | sh -s -- --uninstall
# then clean Sunbird residues (works on either OS):
curl -fsSL https://krexizm.cc/uninstall | sh -s -- --apply
```

For a full data wipe as well, remove the Phoenix data directories manually after that. Linux keep-data directory is `${XDG_DATA_HOME:-~/.local/share}/discord-phoenix`; macOS is `~/Library/Application Support/libdiscord`. This logs you out and removes local settings.

### Windows

There is no upstream `install-discord.sh --uninstall` branch for Windows. Close Phoenix first, then manually remove only what you want to lose:

- `%LOCALAPPDATA%\DiscordPhoenix` (app and data; on this PC it is about 12.5 GB)
- `%APPDATA%\DiscordPhoenix` (accounts, prefs, session; about 0.2 MB)
- `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\DiscordPhoenix` (orphaned entry on this PC)
- `HKCU\Software\Classes\discord` (URI handler)
- Leftover Phoenix shortcuts and the `DiscordSystemHelperPhoenix` service if present

Warning for this PC: `%LOCALAPPDATA%\DiscordPhoenix\app` also contains your IDA analysis files (`Discord.exe.id0`, `Discord.exe.id1`, `Discord.exe.id2`, `Discord.exe.nam`, `DiscordDevelopment.exe.i64`). Move them out before deleting that folder. Also, `Desktop\discord phoenix` and the `DiscordPhoenixHelper` startup value are your separate local hook project, not Sunbird. Nothing in this folder's scripts touches either of them.

---

## Verify after removal

Windows (PowerShell, read-only):

```powershell
Test-Path "$env:LOCALAPPDATA\Sunbird"                      # expected: False
Test-Path "$env:LOCALAPPDATA\DiscordPhoenix\sunbird"       # expected: False
(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Sunbird   # expected: nothing
(Get-ItemProperty 'HKCU:\Software\Classes\discord\shell\open\command').'(default)'                              # expected: "...\Discord.exe" --url -- "%1"
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1                                       # expected: 0 pending, 0 failed
```

Then launch `%LOCALAPPDATA%\DiscordPhoenix\app\Discord.exe` directly (or the repaired `Discord Phoenix` shortcut) and test a `discord://` link. If Phoenix stops at the access gate, that is expected for stock Phoenix without access; this cleanup is not a gate bypass.

Linux/macOS:

```sh
sh ./sunbird-uninstall.sh                 # expected: 0 pending, 0 failed (Linux)
sh ./sunbird-uninstall-macos.sh           # expected: 0 pending, 0 failed (macOS)
command -v sunbird                        # expected: nothing (or an unrelated path)
```

Then start Phoenix directly: on Linux the binary under `~/.local/opt/discord-phoenix/bin/` (`discord-phoenix` or `DiscordDevelopment`); on macOS the original Phoenix app bundle in `~/Applications/` (not a `Sunbird.app`).

Machine-specific read-only audit results from the Windows PC that prompted this guide, including its expected removal footprint, are in [LOCAL-PC-AUDIT.md](LOCAL-PC-AUDIT.md). That file is kept separate so this guide can be shared without machine-specific details.

## Verification status of these tools

- `Remove-Sunbird.ps1`: PowerShell parser check passes (0 syntax errors); not executed against the live profile, by request (read-only constraint) and because it would modify HKCU if `-Apply` were passed.
- `sunbird-uninstall.sh`: `dash -n` and `bash -n` pass. Executed under `dash` against isolated temporary `HOME` / `XDG_*` fixtures in `%TEMP%`: audit made no changes, `--apply --keep-runtime` removed Sunbird files and kept runtime, plain `--apply` removed runtime and kept Phoenix/store, a foreign `~/.local/bin/sunbird` symlink and a direct-Phoenix desktop entry plus its MIME association were preserved. All assertions passed.
- `sunbird-uninstall-macos.sh`: `dash -n` and `bash -n` pass. Not executed on macOS; LaunchAgent/`launchctl`/LaunchServices behavior is based on upstream source and was not runtime-tested here.
- `uninstall` (hosted at `/uninstall` and `/uninstall.sh`): `dash -n` and `bash -n` pass. End-to-end tested against live `https://krexizm.cc/uninstall` under `dash` with a Linux-mocked `uname` and temporary `HOME` fixture: audit was read-only, `--apply` removed Sunbird and preserved Phoenix/store, temp files were cleaned up, unsupported OS was rejected, and `--help` worked. macOS dispatch was syntax-checked only.
- Hosted Worker: all seven endpoint URLs returned bytes identical (SHA-256) to the repository files with `Content-Type: text/plain; charset=utf-8`; `/uninstall` answered `HEAD` 200 and `POST` 405; unknown `/uninstall-nope` answered 404. The `krexizm.cc` portfolio page was unchanged except for Cloudflare's rotating challenge token.

Risk to know: the PowerShell script is unexecuted on this machine; inspect its audit output (`.\Remove-Sunbird.ps1`) before running `-Apply`. The macOS script's `/Applications/Sunbird.app` deletion may require `sudo`. If you keep Phoenix without Sunbird, expect its access gate unless your account has access.
