# Plays files in a private copy of your VLC with its own clean settings. Your VLC settings are not used.
# Run: powershell -STA -ExecutionPolicy Bypass -File tests\play.tests.ps1
# Close VLC first, and do not use the keyboard or mouse while it runs (about one minute).
param([string]$VlcFolder) # test another VLC version: the folder that holds its vlc.exe
. "$PSScriptRoot\isolated-vlc.ps1" $VlcFolder 'explorer_order', 'video_rotate'

function Short($text) { ([regex]::Matches($text, 'clip (\w+)') | ForEach-Object { $_.Groups[1].Value }) -join ' ' }
function Playlist { Short ((Ask 'playlist') -split "`n" -match '^\|' -join "`n") }
function Playing { Short ((Ask 'get_title') -split "`n" | Where-Object { $_ -match 'clip' } | Select-Object -Last 1) }
function Open($file) { # not Start-Process -Wait: that would also wait for VLC to close
    [Diagnostics.Process]::Start("$root\ExplorerOrder.exe", "`"$vlc`" `"$videos\$file`"").WaitForExit()
    Start-Sleep -Milliseconds 1500
}
# The launcher looks for VLC's settings in %APPDATA%\vlc.
New-Item "$root\Roaming" -ItemType Directory | Out-Null
New-Item "$root\Roaming\vlc" -ItemType Junction -Value $data | Out-Null
$env:APPDATA = "$root\Roaming"
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe -r:Microsoft.VisualBasic.dll "-out:$root\ExplorerOrder.exe" "$repo\ExplorerOrder.cs"

# One minute of silence each. Names with characters that are special in web addresses; sizes differ.
foreach ($f in @('clip 1.avi', 61), @('clip 2 #5.avi', 90), @("clip 3 $([char]0x65E5) & 50%.avi", 70), @('clip 10.avi', 80), @('notes.txt', 60)) {
    $length = $f[1] * 8000; $ascii = [Text.Encoding]::ASCII
    $header = $ascii.GetBytes('RIFF') + [BitConverter]::GetBytes([int]($length + 36)) + $ascii.GetBytes('WAVEfmt ') +
        [BitConverter]::GetBytes(16) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes(8000) +
        [BitConverter]::GetBytes(8000) + [BitConverter]::GetBytes([int16]1) + [BitConverter]::GetBytes([int16]8) + $ascii.GetBytes('data') + [BitConverter]::GetBytes([int]$length)
    $sound = New-Object byte[] $length; for ($i = 0; $i -lt $length; $i++) { $sound[$i] = 128 }
    [IO.File]::WriteAllBytes("$videos\$($f[0])", [byte[]]($header + $sound))
}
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
    Write-Vlcrc 'extraintf=oldrc'
    Open "clip 3 $([char]0x65E5) & 50%.avi"
    Check 'the video still plays' (Playing) '3'
}
finally {
    Close-Vlc
    (Get-Item "$root\Roaming\vlc").Delete() # the link only, not what it points to
    Remove-IsolatedVlc
}
"$script:failed failed."
exit $script:failed
