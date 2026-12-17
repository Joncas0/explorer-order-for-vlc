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

$folder  = "$env:LOCALAPPDATA\ExplorerOrder"
$exe     = "$folder\ExplorerOrder.exe"
$vlcrc   = "$env:APPDATA\vlc\vlcrc"
$keyFile = "$env:APPDATA\vlc\video-rotate-key.txt"
$scripts = "$env:APPDATA\vlc\lua\intf"
$ours    = 'explorer_order', 'video_rotate', 'explorer_keys'
$entries = $ours | ForEach-Object { "luaintf{intf=$_}" } # how VLC's "extraintf" setting names a script

# VLC's settings file has one "name=value" per line, or "#name=" when the default is used.
$settings = if (Test-Path $vlcrc) { [IO.File]::ReadAllText($vlcrc) } else { '' }
$others = @([regex]::Match($settings, '(?m)^extraintf=([^\r\n]*)').Groups[1].Value -split ':' | Where-Object { $_ -and $_ -notin $entries })
function Save-Interfaces($list) { # changes only the "extraintf" line
    $line = if ($list) { "extraintf=$($list -join ':')" } else { '#extraintf=' }
    $old = [regex]::Match($settings, '(?m)^#?extraintf=[^\r\n]*')
    $new = if ($old.Success) { $settings.Remove($old.Index, $old.Length).Insert($old.Index, $line) } else { "$settings$line`r`n" }
    [IO.File]::WriteAllText($vlcrc, $new, (New-Object Text.UTF8Encoding $true))
}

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

    # 2. VLC settings: take out our scripts and keep everything else.
    if ($settings) { Save-Interfaces $others }

    # 3. Files.
    @($ours | ForEach-Object { "$scripts\$_.lua" }) + $keyFile + $folder | Where-Object { Test-Path $_ } | Remove-Item -Recurse -Force
    Get-ChildItem "$env:APPDATA\vlc" -Filter 'explorer-order-*' | Remove-Item # requests that were never carried out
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
if ($ansi.GetString($ansi.GetBytes($scripts)) -cne $scripts) {
    throw "VLC cannot load scripts from $scripts, because the path has characters outside your Windows language."
}

# 1. Program files. Compiled here, from the source you can read, with the compiler that is part of Windows.
New-Item $folder, $scripts -ItemType Directory -Force | Out-Null
if ($PSScriptRoot -ne $folder) { # to repair or uninstall after the download is deleted
    Copy-Item "$PSScriptRoot\install.ps1", "$PSScriptRoot\ExplorerOrder.cs" $folder
    $ours | ForEach-Object { Copy-Item "$PSScriptRoot\$_.lua" $folder }
}
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe -optimize+ -r:Microsoft.VisualBasic.dll "-out:$exe" "$folder\ExplorerOrder.cs"
if ($LASTEXITCODE) { throw 'Compiling ExplorerOrder.cs failed.' }
$ours | ForEach-Object { Copy-Item "$folder\$_.lua" $scripts }

# 2. VLC settings: load our scripts, next to any other interface the user has turned on.
Save-Interfaces ($others + $entries)

# The key that rotates the video. It stays as it is when the user has chosen another one.
if (-not (Test-Path $keyFile)) { Set-Content $keyFile '3' }
$key = "$(Get-Content $keyFile -TotalCount 1)".Trim()
$users = [regex]::Matches($settings, '(?m)^#?(?:global-)?key-([^=\r\n]+)=([^\r\n]*)') |
    Where-Object { $_.Groups[2].Value -split "`t" -contains $key } | ForEach-Object { $_.Groups[1].Value }
if ($users) { Write-Warning "VLC already uses the key '$key' for: $($users -join ', '). Both will happen. Write another key in $keyFile." }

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
