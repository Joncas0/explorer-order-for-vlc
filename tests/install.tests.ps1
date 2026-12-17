# Installs and uninstalls into a throwaway profile and registry key, never into your real VLC settings.
# Run: powershell -ExecutionPolicy Bypass -File tests\install.tests.ps1     (VLC must be installed and closed)
param([string]$Source = (Split-Path $PSScriptRoot))
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:TEMP "explorer-order-install-test-$PID"
$key = "HKEY_CURRENT_USER\Software\ExplorerOrderTest$PID"
$script:failed = 0

function Check($name, $actual, $expected) {
    if ("$actual" -ceq "$expected") { "PASS  $name" }
    else { $script:failed++; "FAIL  $name`n        expected [$expected]`n        actual   [$actual]" }
}
function Reset($vlcrc) {
    if (Test-Path $root) { Remove-Item $root -Recurse -Force }
    if (Test-Path HKCU:\) { Get-ChildItem HKCU:\ | Remove-Item -Recurse -Force }
    New-Item "$env:APPDATA\vlc", $env:LOCALAPPDATA, "$root\download" -ItemType Directory -Force | Out-Null
    New-Item HKCU:\Software\Classes -Force | Out-Null
    Copy-Item "$Source\*" "$root\download" -Include *.ps1, *.cs, *.lua
    if ($null -ne $vlcrc) { [IO.File]::WriteAllText("$env:APPDATA\vlc\vlcrc", $vlcrc) }
}
function Installer([switch]$Uninstall) {
    $script:message = try { & "$root\download\install.ps1" -Uninstall:$Uninstall 3>&1 | Out-String } catch { "ERROR: $_" }
}
function Settings { if (Test-Path "$env:APPDATA\vlc\vlcrc") { [IO.File]::ReadAllText("$env:APPDATA\vlc\vlcrc") } }
function Option($name) { [regex]::Match("$(Settings)", "(?m)^$name=([^\r\n]*)").Groups[1].Value }
function Command($name) { (Get-ItemProperty "HKCU:\Software\Classes\$name\shell\Open\command" -ErrorAction SilentlyContinue).'(default)' }
function Hooks { @(Get-ChildItem HKCU:\Software\Classes -Recurse | Where-Object { $_.GetValue('') -like '*ExplorerOrder.exe*' }).Count }

$ours = 'luaintf{intf=explorer_order}:luaintf{intf=video_rotate}:luaintf{intf=explorer_keys}'
$env:APPDATA = "$root\Roaming"; $env:LOCALAPPDATA = "$root\Local"
New-Item "Registry::$key" -Force | Out-Null
Remove-PSDrive HKCU
New-PSDrive HKCU Registry $key -Scope Global | Out-Null
try {
    '--- VLC was installed but never opened (no settings file yet)'
    Reset $null
    Installer
    Check 'VLC loads our scripts' (Option extraintf) $ours
    Check 'the rotate key is 3' (Get-Content "$env:APPDATA\vlc\video-rotate-key.txt") '3'
    Check 'no warning' ($script:message -match 'already') 'False'
    Check 'every video type and the Open with entry are hooked' (Hooks) 58
    Installer -Uninstall
    Check 'uninstall removes every hook' (Hooks) 0
    Check 'uninstall leaves no files' (@(Get-ChildItem $env:APPDATA, $env:LOCALAPPDATA -Recurse -File | Where-Object Name -ne 'vlcrc').Count) 0
    Check 'uninstall turns the scripts off' (Option extraintf) ''

    '--- the user already has a web interface and a Lua script of their own'
    $mine = "# comment`r`nextraintf=http:luaintf`r`nlua-intf=my_script`r`nkey-next=2`r`n"
    Reset $mine
    Installer
    Check 'the web interface stays on' (Option extraintf) "http:luaintf:$ours"
    Check 'their own script stays on' (Option lua-intf) 'my_script'
    Check 'unrelated settings stay' (Option key-next) '2'
    Installer # a second install must not lose the original values
    Installer -Uninstall
    Check 'uninstall restores the exact settings' (Settings) $mine

    '--- default settings file, as VLC writes it'
    $default = "[lua] # Lua interpreter`n#lua-intf=dummy`n[core]`n#extraintf=`n"
    Reset $default
    Installer; Installer -Uninstall
    Check 'uninstall restores the exact settings' (Settings) $default

    '--- the rotate key'
    Reset "#key-prev=p`r`nkey-next=Media Next Track`t3`r`n#extraintf=`r`n"
    Installer
    Check 'a warning names the VLC shortcut that already uses 3' ($script:message -match "already.*next") 'True'
    Set-Content "$env:APPDATA\vlc\video-rotate-key.txt" 'Ctrl+r'
    Installer
    Check 'installing again keeps the key the user chose' (Get-Content "$env:APPDATA\vlc\video-rotate-key.txt") 'Ctrl+r'
    Check 'no warning for a free key' ($script:message -match 'already') 'False'

    '--- the user already customized how VLC opens files'
    Reset $default
    New-Item HKCU:\Software\Classes\VLC.mp4\shell\Open\command, HKCU:\Software\Classes\VLC.mp4\DefaultIcon -Force | Out-Null
    Set-Item HKCU:\Software\Classes\VLC.mp4\shell\Open\command '"C:\mine.exe" "%1"'
    Set-Item HKCU:\Software\Classes\VLC.mp4\DefaultIcon 'mine.ico'
    Installer; Installer
    Check 'the custom command is replaced while installed' ((Command VLC.mp4) -like '*\ExplorerOrder.exe" "*\vlc.exe" "%1"') 'True'
    Installer -Uninstall
    Check 'uninstall restores the custom command' (Command VLC.mp4) '"C:\mine.exe" "%1"'
    Check 'uninstall keeps the custom icon' (Get-ItemProperty HKCU:\Software\Classes\VLC.mp4\DefaultIcon -ErrorAction SilentlyContinue).'(default)' 'mine.ico'

    '--- the Windows user name has characters that VLC cannot load scripts from'
    $normal = $env:APPDATA
    $env:APPDATA = "$root\Roaming $([char]::ConvertFromUtf32(0x1F3AC))"
    Reset $default
    Installer
    Check 'the installer refuses' ($script:message -like 'ERROR: VLC cannot load scripts from*') 'True'
    Check 'nothing was changed' "$(Hooks) $((Settings) -ceq $default)" '0 True'
    $env:APPDATA = $normal

    '--- the downloaded folder is deleted after installing'
    Reset $default
    Installer
    $exe = [regex]::Match((Command VLC.mp4), '^"([^"]+)"').Groups[1].Value
    Remove-Item "$root\download" -Recurse -Force
    Check 'the program still exists' (Test-Path $exe) 'True'
    [IO.File]::WriteAllText("$env:APPDATA\vlc\vlcrc", $default) # VLC preferences were reset
    $script:message = try { & "$(Split-Path $exe)\install.ps1" } catch { "ERROR: $_" }
    Check 'the installed copy can repair itself' (Option extraintf) $ours
    $script:message = try { & "$(Split-Path $exe)\install.ps1" -Uninstall } catch { "ERROR: $_" }
    Check 'the installed copy can uninstall itself' (Hooks) 0
}
finally {
    Remove-PSDrive HKCU
    Remove-Item "Registry::$key" -Recurse -Force
    if (Test-Path $root) { Remove-Item $root -Recurse -Force }
}
"$script:failed failed. Last installer message: $script:message"
exit $script:failed
