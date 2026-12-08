$ErrorActionPreference='Stop'
$target=Join-Path $env:LOCALAPPDATA 'LaunchControl\Launcher'
New-Item -ItemType Directory -Path "$target\App" -Force|Out-Null
Copy-Item "$PSScriptRoot\Start.ps1" $target -Force
Copy-Item "$PSScriptRoot\App\LaunchControl.ps1" "$target\App" -Force
$shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Launch Control TEST.lnk'))
$shortcut.TargetPath='powershell.exe';$shortcut.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$target+'\Start.ps1" -Channel test';$shortcut.WorkingDirectory=$target;$shortcut.Save()
'Geinstalleerd als afzonderlijke testversie. De bestaande Launch Control is ongewijzigd.'