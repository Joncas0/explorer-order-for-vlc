# Shared by the tests that need a real VLC: a private copy of VLC with its own clean settings.
param([string]$VlcFolder, [string[]]$Scripts)
$ErrorActionPreference = 'Stop'
if (Get-Process vlc -ErrorAction SilentlyContinue) { throw 'Close VLC first.' }
if (-not $VlcFolder) { $VlcFolder = Split-Path (Get-ItemProperty HKLM:\SOFTWARE\VideoLAN\VLC).'(default)' }
$repo = Split-Path $PSScriptRoot
$port = 42999
$script:failed = 0
# The folder name has a letter outside English, like many Windows user names.
$root = Join-Path $env:TEMP "explorer-order-vlc-test-$([char]0xF1)-$PID"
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
function Close-Vlc { Get-Process vlc -ErrorAction SilentlyContinue | Where-Object Path -eq $vlc | Stop-Process; Start-Sleep 1 }
function Write-Vlcrc([string[]]$lines) {
    $all = @('qt-privacy-ask=0', "rc-host=127.0.0.1:$port", 'rc-quiet=1') + $lines
    [IO.File]::WriteAllLines("$data\vlcrc", $all)
}
function Remove-IsolatedVlc { Close-Vlc; Remove-Item $root -Recurse -Force }

New-Item $videos, "$data\lua\intf" -ItemType Directory -Force | Out-Null
Copy-Item "$VlcFolder\*" "$root\vlc" -Recurse -Force
Copy-Item "$repo\*.lua" "$data\lua\intf"
Write-Vlcrc ("extraintf=oldrc:" + (($Scripts | ForEach-Object { "luaintf{intf=$_}" }) -join ':'))
"VLC $((Get-Item $vlc).VersionInfo.ProductVersion)"
