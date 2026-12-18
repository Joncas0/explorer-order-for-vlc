# Checks that VLC really ends when it is closed, and that a VLC that hangs does not block the next video.
# Run: powershell -STA -ExecutionPolicy Bypass -File tests\close.tests.ps1
# Close VLC first. It takes about half a minute. Your VLC settings are not used.
param([string]$VlcFolder) # test another VLC version: the folder that holds its vlc.exe
. "$PSScriptRoot\isolated-vlc.ps1" $VlcFolder 'explorer_order', 'video_rotate', 'explorer_keys'
Add-Type -Namespace Native -Name User -MemberDefinition '[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr key, IntPtr info);'

function Wait-For([scriptblock]$condition, $seconds = 20) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt $seconds) { if (& $condition) { return $true }; Start-Sleep -Milliseconds 20 }
    $false
}
function Open($file) { # returns how long it took until VLC accepted the list
    $clock = [Diagnostics.Stopwatch]::StartNew()
    [void][Diagnostics.Process]::Start("$root\ExplorerOrder.exe", "`"$vlc`" `"$videos\$file`"")
    [void](Wait-For { Test-Path "$data\explorer-order.txt" } 5)
    [void](Wait-For { -not (Test-Path "$data\explorer-order.txt") })
    "      $file accepted after $($clock.ElapsedMilliseconds) ms" | Out-Host
}
function Playing($name) { Wait-For { (Ask 'get_title') -match $name } 10 }
function Vlcs { @(Get-Process vlc -ErrorAction SilentlyContinue | Where-Object Path -eq $vlc) }

New-Item "$root\Roaming" -ItemType Directory | Out-Null
New-Item "$root\Roaming\vlc" -ItemType Junction -Value $data | Out-Null
$env:APPDATA = "$root\Roaming" # where the launcher looks for VLC's settings
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe -r:Microsoft.VisualBasic.dll "-out:$root\ExplorerOrder.exe" "$repo\ExplorerOrder.cs"
foreach ($name in 'one', 'two') { # a minute of silence
    $ascii = [Text.Encoding]::ASCII
    $header = $ascii.GetBytes('RIFF') + [BitConverter]::GetBytes(480036) + $ascii.GetBytes('WAVEfmt ') + [BitConverter]::GetBytes(16) +
        [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes(8000) + [BitConverter]::GetBytes(8000) +
        [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]8) + $ascii.GetBytes('data') + [BitConverter]::GetBytes(480000)
    [IO.File]::WriteAllBytes("$videos\$name.avi", [byte[]]($header + (,[byte]128 * 480000)))
}
try {
    '--- closed while the 4 key is still being handled'
    Open 'one.avi'
    Check 'the video plays' (Playing 'one') 'True'
    $process = (Vlcs)[0]
    $window = $process.MainWindowHandle
    # The request file is taken by nobody here when the helper is not there, so the script is still waiting.
    [void][Native.User]::PostMessage($window, 0x100, [IntPtr]0x34, [IntPtr]1)
    [void][Native.User]::PostMessage($window, 0x101, [IntPtr]0x34, [IntPtr]1)
    Check 'the key was seen' (Wait-For { (Test-Path "$data\explorer-order-select.txt*") -or (Test-Path "$data\explorer-order-message.txt") } 5) 'True'
    [void]$process.CloseMainWindow()
    Check 'VLC ends' $process.WaitForExit(8000) 'True'
    Close-Vlc

    '--- a VLC that hangs after its window was closed'
    [IO.File]::WriteAllText("$data\lua\intf\hang.lua", 'while true do pcall(vlc.misc.mwait, vlc.misc.mdate() + 100000) end')
    Write-Vlcrc 'extraintf=oldrc:luaintf{intf=explorer_order}:luaintf{intf=hang}'
    Open 'one.avi'
    Check 'the video plays' (Playing 'one') 'True'
    $process = (Vlcs)[0]
    [void]$process.CloseMainWindow()
    [void](Wait-For { ((Get-Date) - $process.StartTime).TotalSeconds -gt 11 })
    Check 'it hangs, as this test needs' $process.HasExited 'False'
    Open 'two.avi'
    Check 'the next video plays' (Playing 'two') 'True'
    Check 'the one that hung is gone' $process.HasExited 'True'
    Check 'only one VLC is open' (Vlcs).Count 1
}
finally { Remove-IsolatedVlc }
"$script:failed failed."
exit $script:failed
