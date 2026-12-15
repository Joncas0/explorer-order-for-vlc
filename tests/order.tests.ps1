# Opens a temporary folder in Explorer and checks that the launcher reads the order Explorer was told to use.
# Run: powershell -STA -ExecutionPolicy Bypass -File tests\order.tests.ps1     (VLC is not needed)
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:TEMP "explorer-order-test-$PID"
New-Item $dir -ItemType Directory | Out-Null
& "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319\csc.exe" -nologo -target:winexe -r:Microsoft.VisualBasic.dll "-out:$dir\test.exe" "$(Split-Path $PSScriptRoot)\ExplorerOrder.cs"
[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes("$dir\test.exe"))
Remove-Item "$dir\test.exe"
$script:failed = 0
function Check($name, $actual, $expected) {
    if ("$actual" -ceq "$expected") { "PASS  $name" }
    else { $script:failed++; "FAIL  $name`n        expected [$expected]`n        actual   [$actual]" }
}
function Order($file) { ([ExplorerOrder]::FilesInExplorerOrder("$dir\$file") | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) }) -join ' ' }
function Select-File($file, $flags = 13) { $window.Document.SelectItem($window.Document.Folder.ParseName($file), $flags) } # 13 = only this one, 1 = add

# name, size in KB, age in days
foreach ($f in @('1.mp4', 10, 3), @('2.mkv', 50, 9), @('10.MP4', 30, 1), @('3.avi', 20, 7), @('notes.txt', 40, 5)) {
    [IO.File]::WriteAllBytes("$dir\$($f[0])", (New-Object byte[] ($f[1] * 1KB)))
    (Get-Item "$dir\$($f[0])").LastWriteTime = (Get-Date).AddDays(-$f[2])
}
Check 'folder not open in Explorer: by name' (Order '2.mkv') '1 2 3 10'

$shell = New-Object -ComObject Shell.Application
$shell.Open($dir); Start-Sleep 3
$window = @($shell.Windows() | Where-Object { try { $_.Document.Folder.Self.Path -eq $dir } catch { } })[0]
try {
    foreach ($case in @('+System.ItemNameDisplay', '1 2 3 10'), @('-System.ItemNameDisplay', '10 3 2 1'),
                      @('+System.DateModified', '2 3 1 10'), @('-System.DateModified', '10 1 3 2'),
                      @('+System.Size', '1 3 10 2'), @('-System.Size', '2 10 3 1')) {
        $window.Document.SortColumns = "prop:$($case[0]);"; Start-Sleep 1
        Select-File '1.mp4'
        Check "sorted by $($case[0])" (Order '1.mp4') $case[1]
    }
    Select-File '10.MP4' 1; Select-File 'notes.txt' 1
    Check 'several selected, first one: only the selected videos' (Order '10.MP4') '10 1'
    Check 'several selected, another one: nothing to do' (Order '1.mp4') ''
}
finally {
    $window.Quit(); Start-Sleep 1
    Remove-Item $dir -Recurse
}
"$script:failed failed."
exit $script:failed
