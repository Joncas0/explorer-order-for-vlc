# Plays files in a private copy of your VLC with its own clean settings. Your VLC settings are not used.
# Run: powershell -STA -ExecutionPolicy Bypass -File tests\play.tests.ps1
# Close VLC first, and do not use the keyboard or mouse while it runs (about one minute).
param([string]$VlcFolder) # test another VLC version: the folder that holds its vlc.exe
$ErrorActionPreference = 'Stop'
if (Get-Process vlc -ErrorAction SilentlyContinue) { throw 'Close VLC first.' }
if (-not $VlcFolder) { $VlcFolder = Split-Path (Get-ItemProperty HKLM:\SOFTWARE\VideoLAN\VLC).'(default)' }
$repo = Split-Path $PSScriptRoot
$port = 42999
$script:failed = 0
# The folder name has a letter outside English, like many Windows user names.
$root = Join-Path $env:TEMP "explorer-order-play-test-$([char]0xF1)-$PID"
$vlc = "$root\vlc\vlc.exe"
$data = "$root\vlc\portable" # VLC keeps its settings here when this folder exists
$videos = "$root\videos"

function Check($name, $actual, $expected) {
    if ("$actual" -ceq "$expected") { "PASS  $name" }
    else { $script:failed++; "FAIL  $name`n        expected [$expected]`n        actual   [$actual]" }
}
# Asks VLC itself, through its remote control interface.
function Ask($command) {
    $client = New-Object Net.Sockets.TcpClient
    foreach ($try in 1..40) { try { $client.Connect('127.0.0.1', $port); break } catch { Start-Sleep -Milliseconds 250 } }
    $stream = $client.GetStream(); $stream.ReadTimeout = 800
    $bytes = [Text.Encoding]::UTF8.GetBytes("$command`n"); $stream.Write($bytes, 0, $bytes.Length)
    $buffer = New-Object byte[] 65536; $reply = New-Object IO.MemoryStream
    try { while (($n = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) { $reply.Write($buffer, 0, $n) } } catch { }
    $client.Close()
    [Text.Encoding]::UTF8.GetString($reply.ToArray())
}
function Short($text) { ([regex]::Matches($text, 'clip (\w+)') | ForEach-Object { $_.Groups[1].Value }) -join ' ' }
function Playlist { Short ((Ask 'playlist') -split "`n" -match '^\|' -join "`n") }
function Playing { Short ((Ask 'get_title') -split "`n" | Where-Object { $_ -match 'clip' } | Select-Object -Last 1) }
function Open($file) { # not Start-Process -Wait: that would also wait for VLC to close
    [Diagnostics.Process]::Start("$root\ExplorerOrder.exe", "`"$vlc`" `"$videos\$file`"").WaitForExit()
    Start-Sleep -Milliseconds 1500
}
function Close-Vlc { Get-Process vlc -ErrorAction SilentlyContinue | Where-Object Path -eq $vlc | Stop-Process; Start-Sleep 1 }

New-Item $videos, "$data\lua\intf", "$root\Roaming" -ItemType Directory -Force | Out-Null
Copy-Item "$VlcFolder\*" "$root\vlc" -Recurse -Force
New-Item "$root\Roaming\vlc" -ItemType Junction -Value $data | Out-Null
$env:APPDATA = "$root\Roaming"
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe "-out:$root\ExplorerOrder.exe" "$repo\ExplorerOrder.cs"
Copy-Item "$repo\explorer_order.lua" "$data\lua\intf"
[IO.File]::WriteAllText("$data\vlcrc", "qt-privacy-ask=0`r`nrc-host=127.0.0.1:$port`r`nrc-quiet=1`r`nextraintf=oldrc:luaintf`r`nlua-intf=explorer_order`r`n")

# One minute of silence each. Names with characters that are special in web addresses; sizes differ.
foreach ($f in @('clip 1.avi', 61), @('clip 2 #5.avi', 90), @("clip 3 $([char]0x65E5) & 50%.avi", 70), @('clip 10.avi', 80), @('notes.txt', 60)) {
    $length = $f[1] * 8000; $ascii = [Text.Encoding]::ASCII
    $header = $ascii.GetBytes('RIFF') + [BitConverter]::GetBytes([int]($length + 36)) + $ascii.GetBytes('WAVEfmt ') +
        [BitConverter]::GetBytes(16) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes(8000) +
        [BitConverter]::GetBytes(8000) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]8) + $ascii.GetBytes('data') + [BitConverter]::GetBytes([int]$length)
    $sound = New-Object byte[] $length; for ($i = 0; $i -lt $length; $i++) { $sound[$i] = 128 }
    [IO.File]::WriteAllBytes("$videos\$($f[0])", [byte[]]($header + $sound))
}
"VLC $((Get-Item $vlc).VersionInfo.ProductVersion)"
try {
    '--- VLC closed, no Explorer window: by name, the way Explorer sorts names'
    Open 'clip 2 #5.avi'
    Check 'the list is in order' (Playlist) '1 2 3 10'
    Check 'the opened video plays, not the first one' (Playing) '2'

    '--- VLC already open, Explorer sorted by size, largest first'
    $shell = New-Object -ComObject Shell.Application
    $shell.Open($videos); Start-Sleep 3
    $window = @($shell.Windows() | Where-Object { try { $_.Document.Folder.Self.Path -eq $videos } catch { } })[0]
    $window.Document.SortColumns = 'prop:-System.Size;'; Start-Sleep 1
    $window.Document.SelectItem($window.Document.Folder.ParseName('clip 10.avi'), 13)
    Open 'clip 10.avi'
    Check 'the new list replaces the old one' (Playlist) '2 10 3 1'
    Check 'the opened video plays' (Playing) '10'
    Ask 'next' | Out-Null; Start-Sleep 1
    Check 'Next plays the file below it' (Playing) '3'
    Ask 'prev' | Out-Null; Start-Sleep 1; Ask 'prev' | Out-Null; Start-Sleep 1
    Check 'Previous plays the file above it' (Playing) '2'
    Check 'only one VLC is open' @(Get-Process vlc).Count 1

    '--- several files selected: only those play'
    $window.Document.SelectItem($window.Document.Folder.ParseName('clip 1.avi'), 1)
    Open 'clip 1.avi'  # Windows starts one launcher per file; only the first file's launcher acts
    Open 'clip 10.avi'
    Check 'the list has only the selected files' (Playlist) '10 1'
    Check 'the first one plays' (Playing) '10'
    $window.Quit()
    Close-Vlc

    '--- preferences were reset, so the script is off'
    [IO.File]::WriteAllText("$data\vlcrc", "qt-privacy-ask=0`r`nrc-host=127.0.0.1:$port`r`nrc-quiet=1`r`nextraintf=oldrc`r`n")
    Open "clip 3 $([char]0x65E5) & 50%.avi"
    Check 'the video still plays' (Playing) '3'
}
finally {
    Close-Vlc
    (Get-Item "$root\Roaming\vlc").Delete() # the link only, not what it points to
    Remove-Item $root -Recurse -Force
}
"$script:failed failed."
exit $script:failed
