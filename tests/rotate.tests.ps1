# Presses the rotate key in a private copy of your VLC and looks at the picture. Your VLC settings are not used.
# Run: powershell -STA -ExecutionPolicy Bypass -File tests\rotate.tests.ps1
# Close VLC first. It takes about one minute.
param([string]$VlcFolder) # test another VLC version: the folder that holds its vlc.exe
. "$PSScriptRoot\isolated-vlc.ps1" $VlcFolder 'explorer_order', 'video_rotate'
Add-Type -AssemblyName System.Drawing
Add-Type -Namespace Native -Name User -MemberDefinition '[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr key, IntPtr info);'

# A one-minute AVI. Its corners are Red, Green, Blue, Yellow, clockwise from the top left.
function New-Video($path, $width = 320, $height = 180, $frames = 300) {
    $picture = New-Object Drawing.Bitmap $width, $height, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $draw = [Drawing.Graphics]::FromImage($picture); $draw.Clear([Drawing.Color]::Gray)
    $w = $width / 4; $h = $height / 3
    $draw.FillRectangle([Drawing.Brushes]::Red, 0, 0, $w, $h); $draw.FillRectangle([Drawing.Brushes]::Lime, $width - $w, 0, $w, $h)
    $draw.FillRectangle([Drawing.Brushes]::Blue, $width - $w, $height - $h, $w, $h); $draw.FillRectangle([Drawing.Brushes]::Yellow, 0, $height - $h, $w, $h)
    $draw.Dispose()
    $picture.RotateFlip('RotateNoneFlipY') # AVI stores rows from the bottom up
    $bits = $picture.LockBits((New-Object Drawing.Rectangle 0, 0, $width, $height), 'ReadOnly', $picture.PixelFormat)
    $frame = New-Object byte[] ($bits.Stride * $height)
    [Runtime.InteropServices.Marshal]::Copy($bits.Scan0, $frame, 0, $frame.Length); $picture.UnlockBits($bits)

    $size = $frame.Length
    $out = New-Object IO.BinaryWriter ([IO.File]::Create($path))
    $tag = { param($text) $out.Write([Text.Encoding]::ASCII.GetBytes($text)) }
    $int = { foreach ($value in $args) { $out.Write([int]$value) } }
    & $tag 'RIFF'; & $int (4 + 200 + 12 + $frames * ($size + 8) + 8 + $frames * 16); & $tag 'AVI LIST'; & $int 192; & $tag 'hdrlavih'
    & $int 56 200000 ($size * 5) 0 16 $frames 0 1 $size $width $height 0 0 0 0
    & $tag 'LIST'; & $int 116; & $tag 'strlstrh'; & $int 56; & $tag 'vidsDIB '
    & $int 0 0 0 1 5 0 $frames $size -1 0 0 ($width + $height * 65536)
    & $tag 'strf'; & $int 40 40 $width $height (1 + 24 * 65536) 0 $size 0 0 0 0
    & $tag 'LIST'; & $int (4 + $frames * ($size + 8)); & $tag 'movi'
    for ($i = 0; $i -lt $frames; $i++) { & $tag '00db'; & $int $size; $out.Write($frame) }
    & $tag 'idx1'; & $int ($frames * 16)
    for ($i = 0; $i -lt $frames; $i++) { & $tag '00db'; & $int 16 (4 + $i * ($size + 8)) $size }
    $out.Close()
}
function Press($key, $wait = 700) { # what Windows sends to VLC when the key is pressed
    $window = (Get-Process vlc | Where-Object Path -eq $vlc).MainWindowHandle
    [void][Native.User]::PostMessage($window, 0x100, [IntPtr][int][char]$key, [IntPtr]1)
    [void][Native.User]::PostMessage($window, 0x101, [IntPtr][int][char]$key, [IntPtr]1)
    Start-Sleep -Milliseconds $wait
}
# The corner colors clockwise from the top left, and the shape of the picture.
function Look {
    Ask 'snapshot' | Out-Null
    $shot = $null
    foreach ($try in 1..20) { # VLC may still be writing the file
        Start-Sleep -Milliseconds 250
        $file = Get-ChildItem "$root\shots" -Filter *.png | Select-Object -First 1
        try { $shot = [Drawing.Image]::FromFile($file.FullName); break } catch { }
    }
    if (-not $shot) { return 'no picture' }
    $x = [int]($shot.Width / 12); $y = [int]($shot.Height / 12); $right = $shot.Width - $x; $bottom = $shot.Height - $y
    $colors = foreach ($point in @($x, $y), @($right, $y), @($right, $bottom), @($x, $bottom)) {
        $c = $shot.GetPixel($point[0], $point[1])
        if ($c.R -gt 150 -and $c.G -gt 150) { 'Y' } elseif ($c.R -gt 150) { 'R' } elseif ($c.G -gt 150) { 'G' } elseif ($c.B -gt 150) { 'B' } else { '?' }
    }
    $shape = if ($shot.Width -gt $shot.Height) { 'wide' } else { 'tall' }
    $shot.Dispose(); Remove-Item $file.FullName
    "$($colors -join '') $shape"
}
function Seconds { [int]([regex]::Matches((Ask 'get_time'), '(?m)^(\d+)\r?$') | Select-Object -Last 1).Value }
function Start-Vlc($file) {
    Start-Process $vlc "`"$videos\$file`""
    foreach ($try in 1..20) { if ((Seconds) -ge 1) { break } } # wait until it really plays
}

New-Item "$root\shots" -ItemType Directory | Out-Null
Add-Content "$data\vlcrc" "snapshot-path=$root\shots`r`nsnapshot-preview=0`r`nosd=0" -Encoding UTF8
New-Video "$videos\a.avi"; New-Video "$videos\b.avi"
$hash = (Get-FileHash "$videos\a.avi").Hash
try {
    Start-Vlc 'a.avi'
    Check 'the video starts unrotated' (Look) 'RGBY wide'
    '--- each press of 3 turns the picture 90 degrees clockwise'
    Press '3'; Check '1st press: 90' (Look) 'YRGB tall'
    Press '3'; Check '2nd press: 180' (Look) 'BYRG wide'
    Press '3'; Check '3rd press: 270' (Look) 'GBYR tall'
    Press '3'; Check '4th press: back to 0' (Look) 'RGBY wide'
    Press '4'; Check 'another key does nothing' (Look) 'RGBY wide'
    Press '3' 60; Press '3' 60; Press '3'
    Check 'three quick presses all count' (Look) 'GBYR tall'
    Press '3'

    '--- while paused, without losing the position'
    Ask 'seek 30' | Out-Null; Start-Sleep 1; Ask 'pause' | Out-Null; Start-Sleep 1
    $before = Seconds
    Press '3'
    Check 'the paused picture turns' (Look) 'YRGB tall'
    Check 'the position is the same' (Seconds) $before
    Ask 'pause' | Out-Null; Start-Sleep 2
    Check 'playback goes on from there' ((Seconds) -in ($before + 1)..($before + 5)) 'True'

    '--- fullscreen'
    Ask 'fullscreen on' | Out-Null; Start-Sleep 2
    Press '3'; Check 'turns in fullscreen' (Look) 'BYRG wide'
    Ask 'fullscreen off' | Out-Null; Start-Sleep 2
    Check 'stays turned in the window' (Look) 'BYRG wide'

    '--- the next video'
    Ask "enqueue $videos\b.avi" | Out-Null; Ask 'next' | Out-Null; Start-Sleep 3
    Check 'starts unrotated' (Look) 'RGBY wide'
    Check 'the file was not changed' (Get-FileHash "$videos\a.avi").Hash $hash
    Close-Vlc

    '--- another key, set in video-rotate-key.txt'
    [IO.File]::WriteAllText("$data\video-rotate-key.txt", "r`r`n")
    Start-Vlc 'a.avi'
    Press '3'; Check '3 no longer turns the picture' (Look) 'RGBY wide'
    Press 'R'; Check 'r turns it' (Look) 'YRGB tall'
    Close-Vlc

    '--- the user already has another video filter on (here: inverted colors)'
    Add-Content "$data\vlcrc" 'video-filter=invert' -Encoding UTF8
    Start-Vlc 'a.avi'
    Check 'their filter works' (Look) 'GRYB wide'
    Press 'R'; Check 'it stays on when the picture turns' (Look) 'BGRY tall'
}
finally { Remove-IsolatedVlc }
"$script:failed failed."
exit $script:failed
