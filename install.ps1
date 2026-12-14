# Explorer Order for VLC - installer. Copyright (C) 2026 Joncas0
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Install:    powershell -ExecutionPolicy Bypass -File install.ps1
# Uninstall:  powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall
#
# Changes only the current user's files and registry. Does not need administrator rights.
#Requires -PSEdition Desktop
param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'

$folder   = "$env:LOCALAPPDATA\ExplorerOrder"
$exe      = "$folder\ExplorerOrder.exe"
$vlcrc    = "$env:APPDATA\vlc\vlcrc"
$original = "$folder\vlcrc.original" # the settings as they were before the first install
$script   = "$env:APPDATA\vlc\lua\intf\explorer_order.lua"

# --- VLC settings file: one "name=value" per line, "#name=" when the default is used ---
function Read-Settings($path) { if (Test-Path $path) { [IO.File]::ReadAllText($path) } else { '' } }
function Get-Line($text, $name) { [regex]::Match($text, "(?m)^#?$name=[^\r\n]*").Value }
function Get-Value($text, $name) { [regex]::Match($text, "(?m)^$name=([^\r\n]*)").Groups[1].Value }
function Set-Line($text, $name, $line) {
    $old = [regex]::Match($text, "(?m)^#?$name=[^\r\n]*(\r?\n)?")
    if (-not $old.Success) { return $(if ($line) { "$text$line`r`n" } else { $text }) }
    if ($line) { $line += $old.Groups[1].Value }
    $text.Remove($old.Index, $old.Length).Insert($old.Index, $line)
}
function Save-Settings($text) { [IO.File]::WriteAllText($vlcrc, $text, (New-Object Text.UTF8Encoding $true)) }

$session = (Get-Process -Id $PID).SessionId
if (Get-Process vlc -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session) {
    throw 'Close VLC first, then run this again.'
}

if ($Uninstall) {
    # 1. Registry: touch only the commands that still point to us.
    $names = @(Get-ChildItem HKCU:\Software\Classes | Where-Object PSChildName -like 'VLC.*' | ForEach-Object PSChildName) + 'Applications\vlc.exe'
    foreach ($name in $names) {
        $command = "HKCU:\Software\Classes\$name\shell\Open\command"
        $values = Get-ItemProperty $command -ErrorAction SilentlyContinue
        if ($values.'(default)' -notlike '*\ExplorerOrder.exe"*') { continue }
        if ($values.BeforeExplorerOrder) {
            Set-Item $command $values.BeforeExplorerOrder
            Remove-ItemProperty $command BeforeExplorerOrder
            continue
        }
        # We created this command. Remove it, and its parents while they are empty.
        for ($key = $command; $key -like "*\$name*"; $key = Split-Path $key) {
            $item = Get-Item $key
            if ($key -ne $command -and ($item.SubKeyCount -or $item.ValueCount)) { break }
            Remove-Item $key
        }
    }

    # 2. VLC settings: undo our two values and keep everything else the user changed since.
    $now = Read-Settings $vlcrc
    $before = Read-Settings $original
    $text = $now
    if ((Get-Value $now 'lua-intf') -eq 'explorer_order') { $text = Set-Line $text 'lua-intf' (Get-Line $before 'lua-intf') }
    if ((Get-Value $before 'extraintf') -split ':' -notcontains 'luaintf') {
        $others = ((Get-Value $now 'extraintf') -split ':' | Where-Object { $_ -and $_ -ne 'luaintf' }) -join ':'
        $text = Set-Line $text 'extraintf' $(if ($others) { "extraintf=$others" } else { Get-Line $before 'extraintf' })
    }
    if ($text -cne $now) { Save-Settings $text }

    # 3. Files.
    $script, $folder | Where-Object { Test-Path $_ } | Remove-Item -Recurse -Force
    'Uninstalled. VLC opens videos the normal way again.'
    return
}

# --- Install ---
$vlc = 'HKLM:\SOFTWARE\VideoLAN\VLC', 'HKLM:\SOFTWARE\WOW6432Node\VideoLAN\VLC' |
    ForEach-Object { (Get-ItemProperty $_ -ErrorAction SilentlyContinue).'(default)' } |
    Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $vlc) { throw 'VLC was not found. Install the desktop version from videolan.org first (not the portable or Microsoft Store version).' }
$info = (Get-Item $vlc).VersionInfo
$version = [version]('{0}.{1}.{2}' -f $info.ProductMajorPart, $info.ProductMinorPart, $info.ProductBuildPart)
if ($version -lt '3.0.2' -or $version -ge '4.0') { throw "VLC $version is not supported. Use VLC 3.0.2 or a newer 3.x version." }

$ansi = [Text.Encoding]::Default # the Windows language's own character set, the only one VLC uses for script paths
if ($ansi.GetString($ansi.GetBytes($script)) -cne $script) {
    throw "VLC cannot load scripts from $script, because the path has characters outside your Windows language."
}

# 1. Program files. Compiled here, from the source you can read, with the compiler that is part of Windows.
New-Item $folder, (Split-Path $script) -ItemType Directory -Force | Out-Null
if ($PSScriptRoot -ne $folder) { # to repair or uninstall after the download is deleted
    Copy-Item "$PSScriptRoot\install.ps1", "$PSScriptRoot\ExplorerOrder.cs", "$PSScriptRoot\explorer_order.lua" $folder
}
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe -optimize+ "-out:$exe" "$folder\ExplorerOrder.cs"
if ($LASTEXITCODE) { throw 'Compiling ExplorerOrder.cs failed.' }
Copy-Item "$folder\explorer_order.lua" $script

# 2. VLC settings: load our script, next to any other interface the user has turned on.
$text = Read-Settings $vlcrc
if (-not (Test-Path $original)) { [IO.File]::WriteAllText($original, $text) }
$replaced = Get-Value $text 'lua-intf'
$interfaces = @((Get-Value $text 'extraintf') -split ':' | Where-Object { $_ })
if ($interfaces -notcontains 'luaintf') { $interfaces += 'luaintf' }
$text = Set-Line $text 'extraintf' "extraintf=$($interfaces -join ':')"
$text = Set-Line $text 'lua-intf' 'lua-intf=explorer_order'
Save-Settings $text
if ($replaced -and $replaced -ne 'explorer_order') {
    Write-Warning "VLC can load only one script this way. '$replaced' is off until you uninstall this."
}

# 3. Registry: a per-user command that takes priority over VLC's own, which stays as it is.
#    Applications\vlc.exe is the "VLC media player" entry in the Open with list.
$types = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($exe)).GetType('ExplorerOrder').GetField('VideoTypes').GetValue($null)
foreach ($name in @($types | ForEach-Object { "VLC$_" }) + 'Applications\vlc.exe') {
    $command = "HKCU:\Software\Classes\$name\shell\Open\command"
    if (Test-Path $command) {
        $old = (Get-ItemProperty $command).'(default)'
        if ($old -and $old -notlike '*\ExplorerOrder.exe"*') { Set-ItemProperty $command BeforeExplorerOrder $old }
    }
    else { New-Item $command -Force | Out-Null }
    Set-Item $command "`"$exe`" `"$vlc`" `"%1`""
}
"Installed for VLC $version."
