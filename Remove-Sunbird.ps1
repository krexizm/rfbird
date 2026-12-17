#Requires -Version 5.1
<#
Removes the Sunbird launcher, its runtime data and the leftovers the official
uninstaller leaves behind on Windows. Discord Phoenix and Discord login data
are not removed.

.DESCRIPTION
Read-only audit by default. Nothing is changed unless -Apply is passed.

  .\Remove-Sunbird.ps1
  .\Remove-Sunbird.ps1 -Apply
  .\Remove-Sunbird.ps1 -Apply -KeepRuntimeData

Close Discord Phoenix and Sunbird before using -Apply. The script refuses to
run -Apply while a Sunbird process or a Discord Phoenix process is running.
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$KeepRuntimeData
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Mode = if ($Apply) { 'apply' } else { 'audit' }
$script:Changed = 0
$script:Failed = 0

function Write-Item {
    param([string]$Tag, [string]$Message)
    Write-Host ("[{0}] {1}" -f $Tag, $Message)
}

function Add-Failure {
    param([string]$Message)
    $script:Failed++
    Write-Item 'FAIL' $Message
}

function Invoke-Change {
    param(
        [string]$What,
        [scriptblock]$Action
    )
    if (-not $Apply) {
        $script:Changed++
        Write-Item 'WOULD' $What
        return
    }
    try {
        & $Action
        $script:Changed++
        Write-Item 'DONE' $What
    } catch {
        Add-Failure ("{0}: {1}" -f $What, $_.Exception.Message)
    }
}

function Remove-RegValue {
    param(
        [string]$Key,
        [string]$Name,
        [string]$ExpectedPattern,
        [string]$Label
    )
    if (-not (Test-Path -LiteralPath $Key)) { return }
    $item = Get-ItemProperty -LiteralPath $Key
    $prop = $item.PSObject.Properties[$Name]
    if (-not $prop) { return }
    $value = [string]$prop.Value
    if ($ExpectedPattern -and ($value -notmatch $ExpectedPattern)) {
        Write-Item 'SKIP' ("{0} exists but does not look like Sunbird: {1}" -f $Label, $value)
        return
    }
    Invoke-Change ("Remove registry value {0}" -f $Label) {
        Remove-ItemProperty -LiteralPath $Key -Name $Name
    }
}

function Resolve-PhoenixExe {
    param([string]$AppDir)
    if (-not (Test-Path -LiteralPath $AppDir -PathType Container)) { return $null }
    $fromPackaging = $null
    $packaging = Join-Path $AppDir 'discord-packaging.json'
    if (Test-Path -LiteralPath $packaging -PathType Leaf) {
        try {
            $json = Get-Content -LiteralPath $packaging -Raw | ConvertFrom-Json
            $p = $json.PSObject.Properties['runtime_executable']
            if ($p -and $p.Value) {
                $candidate = Join-Path $AppDir ([string]$p.Value)
                if (Test-Path -LiteralPath $candidate -PathType Leaf) { $fromPackaging = $candidate }
            }
        } catch { }
    }
    if ($fromPackaging) { return $fromPackaging }
    foreach ($name in @('Discord.exe', 'DiscordDevelopment.exe', 'DiscordCanary.exe', 'DiscordPTB.exe')) {
        $candidate = Join-Path $AppDir $name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    return $null
}

$localAppData = [Environment]::GetFolderPath('LocalApplicationData')
$roamingAppData = [Environment]::GetFolderPath('ApplicationData')
if (-not $localAppData) { $localAppData = $env:LOCALAPPDATA }
if (-not $roamingAppData) { $roamingAppData = $env:APPDATA }

$sunbirdHome = Join-Path $localAppData 'Sunbird'
$sunbirdExe = Join-Path $sunbirdHome 'sunbird.exe'
$phoenixRoot = Join-Path $localAppData 'DiscordPhoenix'
$phoenixApp = Join-Path $phoenixRoot 'app'
$phoenixExe = Resolve-PhoenixExe -AppDir $phoenixApp

$runtimeDirs = @(
    (Join-Path $phoenixRoot 'sunbird'),
    (Join-Path $localAppData 'Discord\phoenix\sunbird'),
    (Join-Path $localAppData 'DiscordPTB\phoenix\sunbird'),
    (Join-Path $localAppData 'DiscordCanary\phoenix\sunbird')
)

Write-Host "Sunbird removal for Windows ($($script:Mode) mode)"
Write-Host "Sunbird home: $sunbirdHome"
if ($phoenixExe) {
    Write-Host "Discord Phoenix executable: $phoenixExe"
} else {
    Write-Host 'Discord Phoenix executable: not found (shortcut and discord:// repair will be limited)'
}
Write-Host ''

# 1. Refuse to change anything while processes hold Sunbird files open.
$running = @()
foreach ($proc in @(Get-Process -ErrorAction SilentlyContinue)) {
    $name = $proc.ProcessName
    if ($name -notmatch '^(sunbird|Discord|DiscordDevelopment|DiscordCanary|DiscordPTB)$') { continue }
    $path = $null
    try { $path = $proc.Path } catch { }
    if ($name -ieq 'sunbird') {
        $running += ("{0} (PID {1})" -f $name, $proc.Id)
        continue
    }
    if ($path) {
        $inSunbird = $path.StartsWith($sunbirdHome + '\', [StringComparison]::OrdinalIgnoreCase)
        $inPhoenix = $path.StartsWith($phoenixRoot + '\', [StringComparison]::OrdinalIgnoreCase)
        if ($inSunbird -or $inPhoenix) {
            $running += ("{0} (PID {1}, {2})" -f $name, $proc.Id, $path)
        }
    }
}
if ($running.Count -gt 0) {
    Write-Item 'BLOCK' 'Sunbird or Discord Phoenix is running. Exit it first:'
    foreach ($r in $running) { Write-Host "        $r" }
    if ($Apply) {
        Write-Host 'No changes made.'
        exit 1
    }
    Write-Host 'Audit continues; -Apply would stop here.'
}
Write-Host ''

# 2. Shortcuts: remove Sunbird shortcuts, retarget Discord shortcuts to Phoenix.
$shortcutDirs = @(
    [Environment]::GetFolderPath('Programs'),
    [Environment]::GetFolderPath('CommonPrograms'),
    [Environment]::GetFolderPath('Desktop'),
    [Environment]::GetFolderPath('CommonDesktopDirectory'),
    (Join-Path $roamingAppData 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar')
)
$seenDirs = @{}
$shell = $null
try {
    $shell = New-Object -ComObject WScript.Shell
} catch {
    Add-Failure ("WScript.Shell unavailable: {0}" -f $_.Exception.Message)
}
foreach ($dir in $shortcutDirs) {
    if (-not $dir) { continue }
    $full = [IO.Path]::GetFullPath($dir)
    if ($seenDirs.ContainsKey($full.ToLowerInvariant())) { continue }
    $seenDirs[$full.ToLowerInvariant()] = $true
    if (-not (Test-Path -LiteralPath $full -PathType Container)) { continue }
    $links = @(Get-ChildItem -LiteralPath $full -Filter '*.lnk' -File -Recurse -Force -ErrorAction SilentlyContinue)
    foreach ($link in $links) {
        if (-not $shell) { break }
        $sc = $null
        try {
            $sc = $shell.CreateShortcut($link.FullName)
            $target = ''
            if ($sc.TargetPath) { $target = ([string]$sc.TargetPath).Trim().Trim('"') }
            $isLauncher = $false
            if ($target) {
                try {
                    $isLauncher = [string]::Equals([IO.Path]::GetFullPath($target), $sunbirdExe, [StringComparison]::OrdinalIgnoreCase)
                } catch {
                    $isLauncher = [string]::Equals($target, $sunbirdExe, [StringComparison]::OrdinalIgnoreCase)
                }
            }
            $name = $link.Name
            $isExactSunbirdName = ($name -ieq 'Sunbird.lnk') -or ($name -ieq 'Sunbird (access gate only).lnk')
            $isSunbirdNamed = ($link.BaseName -like 'Sunbird*') -and $isLauncher
            if ($isExactSunbirdName -or $isSunbirdNamed) {
                $rel = $link.FullName
                Invoke-Change ("Remove shortcut {0}" -f $rel) {
                    Remove-Item -LiteralPath $link.FullName -Force
                }
            } elseif ($isLauncher) {
                if (-not $phoenixExe) {
                    Write-Item 'WARN' ("Shortcut {0} points to Sunbird, but no Phoenix executable was found; left unchanged" -f $link.FullName)
                    continue
                }
                $newArgs = [string]$sc.Arguments
                $newArgs = [regex]::Replace($newArgs, '(?i)(^|\s)--(no-runtime|gate-only)(?=\s|$)', ' ').Trim()
                $newIcon = [string]$sc.IconLocation
                if ((-not $newIcon) -or ($newIcon -match '(?i)sunbird\.exe')) {
                    $newIcon = "$phoenixExe,0"
                }
                $newWorkDir = [string]$sc.WorkingDirectory
                if ((-not $newWorkDir) -or [string]::Equals($newWorkDir.TrimEnd('\'), $sunbirdHome, [StringComparison]::OrdinalIgnoreCase)) {
                    $newWorkDir = Split-Path -Parent $phoenixExe
                }
                $newTarget = $phoenixExe
                $linkPath = $link.FullName
                Invoke-Change ("Retarget shortcut {0} -> {1}" -f $linkPath, $newTarget) {
                    $sc.TargetPath = $newTarget
                    $sc.Arguments = $newArgs
                    $sc.IconLocation = $newIcon
                    $sc.WorkingDirectory = $newWorkDir
                    $sc.Save()
                }
            }
        } catch {
            Add-Failure ("Shortcut {0}: {1}" -f $link.FullName, $_.Exception.Message)
        } finally {
            if ($sc) {
                try { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($sc) } catch { }
            }
        }
    }
}
if ($shell) {
    try { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell) } catch { }
}

# 3. Registry: autostart entry, StartupApproved leftover, discord:// handler.
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$startupApprovedKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$protocolKey = 'HKCU:\Software\Classes\discord\shell\open\command'

Remove-RegValue -Key $runKey -Name 'Sunbird' -ExpectedPattern '(?i)sunbird\.exe' -Label 'HKCU Run\Sunbird'
Remove-RegValue -Key $startupApprovedKey -Name 'Sunbird' -ExpectedPattern '' -Label 'StartupApproved\Run\Sunbird'

if (Test-Path -LiteralPath $protocolKey) {
    $protoItem = Get-ItemProperty -LiteralPath $protocolKey
    $defaultProp = $protoItem.PSObject.Properties['(default)']
    if ($defaultProp) {
        $currentCmd = [string]$defaultProp.Value
        if ($currentCmd -match '(?i)sunbird\.exe') {
            if ($phoenixExe) {
                $fixedCmd = '"{0}" --url -- "%1"' -f $phoenixExe
                Invoke-Change ("Repair discord:// handler -> {0}" -f $fixedCmd) {
                    Set-ItemProperty -LiteralPath $protocolKey -Name '(default)' -Value $fixedCmd
                }
            } else {
                Write-Item 'WARN' 'discord:// handler still points to Sunbird and no Phoenix executable was found; launch or reinstall Phoenix to re-register it'
            }
        } else {
            Write-Item 'OK' 'discord:// handler does not point to Sunbird; left unchanged'
        }
    }
} else {
    Write-Item 'OK' 'No HKCU discord:// protocol handler found'
}

# 4. Directories: launcher home and Sunbird runtime data.
if (Test-Path -LiteralPath $sunbirdHome -PathType Container) {
    Invoke-Change ("Remove directory {0}" -f $sunbirdHome) {
        Remove-Item -LiteralPath $sunbirdHome -Recurse -Force
    }
} else {
    Write-Item 'OK' ("Nothing at {0}" -f $sunbirdHome)
}

foreach ($dir in $runtimeDirs) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
    if ($KeepRuntimeData) {
        Write-Item 'SKIP' ("Runtime data kept: {0}" -f $dir)
        continue
    }
    Invoke-Change ("Remove Sunbird runtime data {0}" -f $dir) {
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
}

Write-Host ''
$label = if ($Apply) { 'changes applied' } else { 'changes pending' }
Write-Host ("Summary: {0} {1}, {2} failed" -f $script:Changed, $label, $script:Failed)
Write-Host 'Not touched: Discord Phoenix app, accounts, cache, store, login data, and your own Discord shortcuts.'
if (-not $Apply) {
    Write-Host 'No changes made (audit mode). Re-run with -Apply to perform the removal.'
} elseif ($script:Failed -gt 0) {
    exit 1
}
