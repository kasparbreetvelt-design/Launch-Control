param([switch]$Offline,[switch]$VerifyOnly)
$ErrorActionPreference='Stop'
$repo='kasparbreetvelt-design/Launch-Control'
$stage=Join-Path ([IO.Path]::GetTempPath()) ('LaunchControl-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory "$stage\App" -Force|Out-Null
try{
 Write-Host "[1/4] Installatiebestanden ophalen..."
 if($Offline){
  $manifest=Get-Content "$PSScriptRoot\bootstrap-test.json" -Raw|ConvertFrom-Json
  foreach($name in @('Start.ps1','App/LaunchControl.ps1')){Copy-Item (Join-Path $PSScriptRoot $name) (Join-Path $stage $name)}
 }else{
  $headers=@{'User-Agent'='LaunchControl-Installer'}
  $commit=(Invoke-RestMethod "https://api.github.com/repos/$repo/commits/main" -Headers $headers -TimeoutSec 15).sha
  if($commit -notmatch '^[0-9a-f]{40}$'){throw 'GitHub commit ongeldig'}
  $base="https://raw.githubusercontent.com/$repo/$commit/"
  $manifest=Invoke-RestMethod ($base+'bootstrap-test.json') -TimeoutSec 15
  foreach($name in @('Start.ps1','App/LaunchControl.ps1')){Invoke-WebRequest -UseBasicParsing -Uri ($base+$name) -OutFile (Join-Path $stage $name) -TimeoutSec 30}
 }
 Write-Host "[2/4] Bestanden controleren..."
 if($manifest.version -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+$'){throw 'Versienummer ongeldig'}
 foreach($name in @('Start.ps1','App/LaunchControl.ps1')){
  $hash=$manifest.files.PSObject.Properties[$name].Value
  if($hash -notmatch '^[A-Fa-f0-9]{64}$' -or (Get-FileHash (Join-Path $stage $name) -Algorithm SHA256).Hash -ne $hash){throw "Hashcontrole mislukt: $name"}
  Unblock-File -LiteralPath (Join-Path $stage $name)
  $tokens=$null;$errs=$null;[void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $stage $name),[ref]$tokens,[ref]$errs)
  if($errs.Count){throw "Syntaxcontrole mislukt: $name"}
 }
 & "$stage\App\LaunchControl.ps1" -SelfTest
 if($VerifyOnly){'VERIFIED '+$manifest.version;return}
 Write-Host "[3/4] Installeren en snelkoppeling maken..."
 $target=Join-Path $env:LOCALAPPDATA 'LaunchControl\Launcher'
 $backup=Join-Path $env:LOCALAPPDATA ('LaunchControl\Backups\'+(Get-Date -Format yyyyMMdd-HHmmss)+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
 if(Test-Path $target){New-Item -ItemType Directory (Split-Path $backup) -Force|Out-Null;Copy-Item $target $backup -Recurse -Force}
 try{
  New-Item -ItemType Directory "$target\App" -Force|Out-Null
  Copy-Item "$stage\Start.ps1" $target -Force
  Copy-Item "$stage\App\LaunchControl.ps1" "$target\App" -Force
  $shortcut=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Launch Control TEST.lnk'))
  $shortcut.TargetPath=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $shortcut.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$target+'\Start.ps1" -Channel test'
  $iconMatch=[regex]::Match([IO.File]::ReadAllText("$target\App\LaunchControl.ps1"),'(?m)^\$lcIconBase64=''([A-Za-z0-9+/=]+)''')
 if($iconMatch.Success){
  $iconPath=Join-Path $target 'LaunchControl.ico'
  [IO.File]::WriteAllBytes($iconPath,[Convert]::FromBase64String($iconMatch.Groups[1].Value))
  $shortcut.IconLocation=$iconPath+',0'
 }
 $shortcut.WorkingDirectory=$target;$shortcut.Save()
 }catch{
  if(Test-Path $backup){Copy-Item "$backup\*" $target -Recurse -Force};throw
 }
 'Launch Control TEST geïnstalleerd. Bestaande lokale configuratie blijft behouden.'
 Write-Host "[4/4] Launch Control openen..."
 $ready=Join-Path ([IO.Path]::GetTempPath()) ('LC-ready-'+[guid]::NewGuid().ToString('N')+'.txt')
 $env:LC_READY_FILE=$ready
 try{
  $launch=Start-Process $shortcut.TargetPath -ArgumentList $shortcut.Arguments -PassThru
  $until=(Get-Date).AddSeconds(45)
  while(!(Test-Path $ready) -and (Get-Date) -lt $until -and !$launch.HasExited){Start-Sleep -Milliseconds 500}
  if(Test-Path $ready){Write-Host ('GEREED - Launch Control '+(Get-Content $ready -Raw)+' is geopend.') -ForegroundColor Green}
  elseif($launch.HasExited -and $launch.ExitCode -ne 0){throw "Launch Control opstartfout: $($launch.ExitCode)"}
  else{Write-Warning 'Installatie klaar, maar het openen van het venster is nog niet bevestigd. Controleer het bureaublad of startup.log.'}
 }finally{Remove-Item Env:\LC_READY_FILE -ErrorAction SilentlyContinue;Remove-Item $ready -ErrorAction SilentlyContinue}
}catch{Write-Host ('Installatie afgebroken: '+$_.Exception.Message) -ForegroundColor Red;throw}
finally{if(Test-Path $stage){Remove-Item $stage -Recurse -Force}}