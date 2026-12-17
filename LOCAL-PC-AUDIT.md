# Local Windows PC audit

Machine-specific read-only findings from the Windows 11 PC that prompted this guide. Nothing in the scripts was applied to the real profile.

## Read-only audit of this PC

Collected with read-only inspection only. No uninstall command, cleanup script or `-Apply` / `--apply` run was executed against the real profile.

Observed Sunbird footprint:

| Location | Finding |
|---|---|
| `%LOCALAPPDATA%\Sunbird` | 35.3 MB, 4 files: `sunbird.exe` 0.8.4.0, `phoenix.dll` (36,024,320 bytes), `discord.txt` pointing to `%LOCALAPPDATA%\DiscordPhoenix\app`, `version.txt` = `2026.12.15.0340-de415958b`, empty `discord\` staging directory. |
| `%LOCALAPPDATA%\DiscordPhoenix\sunbird` | 53.3 MB, 162 files: `plugins` (18 `.wasm` plugins), `native`, `storage`, `cache`, `launcher.conf` (`auto_start=true`, `auto_update=true`, `patch_build_expiry=true`, `developer_mode=true`, `channel=stable`), `debug-shell-token` (not read), etc. |
| Shortcuts | Start Menu: `Sunbird.lnk`, `Sunbird (access gate only).lnk`, `Discord Phoenix.lnk` (all targeting `sunbird.exe`). Desktop: `Sunbird.lnk`. Icons point at `Discord.exe`. No Taskbar pinned match. |
| Registry autostart | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\Sunbird` = `C:\Users\<user>\AppData\Local\Sunbird\sunbird.exe`; also `StartupApproved\Run\Sunbird`. |
| Registry URI handler | `HKCU\Software\Classes\discord\shell\open\command` = `"C:\Users\<user>\AppData\Local\Sunbird\sunbird.exe" -- --url -- "%1"`. |
| Other | No Sunbird Apps & features entry, service, scheduled task or matching environment variable found. `DiscordSystemHelperPhoenix` service binaries live under `Program Files\Common Files\Discord` and belong to Discord, not Sunbird. |

Unrelated items found and preserved by the scripts:

- `HKCU\...\Run\DiscordPhoenixHelper` points to `Desktop\discord phoenix\hook\phoenix.exe` (your local hook project, 3.8 GB). Not Sunbird.
- `DiscordPhoenix` Apps & features entry (version 2.0.35785.0) with missing `DiscordPhoenixSetup.exe`. Left alone because it is Phoenix metadata.
- `%LOCALAPPDATA%\DiscordPhoenix\app` (12.1 GB, including your IDA databases) and `%APPDATA%\DiscordPhoenix` (login/account data). Left alone.
- Other Discord installations: `Discord`, `DiscordPTB`, `DiscordCanary`, `DiscordBotClient`.

Filtered log check (`discord-desktop.log`, `libdiscord.log`) showed recent signed-in Phoenix startups and no Sunbird/gate fatal lines in the filtered lines. That does not prove the gate was not shown; the gate is visual/remote-side and logs are incomplete. The local cause of the lockout is consistent with the loader having been deleted while stock Phoenix enforces the access gate.

---

## Expected result on this PC and verification

After `Remove-Sunbird.ps1 -Apply` on this PC, expect about 88.6 MB of Sunbird files removed (35.3 MB launcher + 53.3 MB runtime), the listed shortcuts and registry values removed, `Discord Phoenix.lnk` retargeted to `%LOCALAPPDATA%\DiscordPhoenix\app\Discord.exe`, and `discord://` rewritten to `"C:\Users\<user>\AppData\Local\DiscordPhoenix\app\Discord.exe" --url -- "%1"`. The 12.5 GB `DiscordPhoenix` directory and your IDA files stay untouched.

Read-only checks after applying on Windows:

```powershell
Test-Path "$env:LOCALAPPDATA\Sunbird"                      # expected: False
Test-Path "$env:LOCALAPPDATA\DiscordPhoenix\sunbird"       # expected: False
(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Sunbird   # expected: nothing
(Get-ItemProperty 'HKCU:\Software\Classes\discord\shell\open\command').'(default)'                              # expected: "...\Discord.exe" --url -- "%1"
powershell -NoProfile -ExecutionPolicy Bypass -File .\Remove-Sunbird.ps1                                       # expected: 0 pending, 0 failed
```

Then start `%LOCALAPPDATA%\DiscordPhoenix\app\Discord.exe` directly (or the repaired `Discord Phoenix` shortcut) and test a `discord://` link. If Phoenix stops at the access gate, that is expected for stock Phoenix without access; this cleanup is not a gate bypass.

Linux/macOS checks after applying:

```sh
sh ./sunbird-uninstall.sh                 # expected: 0 pending, 0 failed
command -v sunbird                        # expected: nothing (or an unrelated path)
sh ./sunbird-uninstall-macos.sh           # expected: 0 pending, 0 failed (macOS)
```

Then start Phoenix directly: on Linux the binary under `~/.local/opt/discord-phoenix/bin/` (`discord-phoenix` or `DiscordDevelopment`); on macOS the original Phoenix app bundle in `~/Applications/` (not a `Sunbird.app`).

---