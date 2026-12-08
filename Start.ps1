param([ValidateSet('stable','test')][string]$Channel='stable',[switch]$NoUpdate,[switch]$SelfTest)
$ErrorActionPreference='Stop'
$log=Join-Path $env:LOCALAPPDATA 'LaunchControl\startup.log'
New-Item -ItemType Directory -Force (Split-Path $log)|Out-Null
function LogStart($s){Add-Content -LiteralPath $log -Value ("$(Get-Date -Format s) $s")}
$base='https://raw.githubusercontent.com/kasparbreetvelt-design/Launch-Control/main/'
$local=Join-Path $env:LOCALAPPDATA 'LaunchControl'
$releases=Join-Path $local 'releases'
New-Item -ItemType Directory -Path $releases -Force|Out-Null
$pointer=Join-Path $local ('current-'+$Channel+'.txt')
$old=if(Test-Path $pointer){(Get-Content $pointer -Raw).Trim()}else{''}
if($old -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+$'){$old=''}
$current=if($old){Join-Path $releases $old}else{''}
$previous=$current
if(!$previous -or !(Test-Path "$previous\LaunchControl.ps1")){$previous=Join-Path $PSScriptRoot 'App'}
$env:LC_UPDATE_STATUS='Lokale versie'
LogStart "Start $Channel"
if(!$NoUpdate){
 $stage=$null
 try{
  $manifest=Invoke-RestMethod ($base+'channels/'+$Channel+'.json') -TimeoutSec 6
  if($manifest.version -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+$'){throw 'Ongeldige versie'}
  if($manifest.sha256 -notmatch '^[A-Fa-f0-9]{64}$'){throw 'Ongeldige hash'}
  if(!$old -or [version]$manifest.version -gt [version]$old -or !(Test-Path "$current\LaunchControl.ps1")){
   $stage=Join-Path $releases ('stage-'+[guid]::NewGuid().ToString('N'))
   New-Item -ItemType Directory $stage|Out-Null
   $file=Join-Path $stage 'LaunchControl.ps1'
   Invoke-WebRequest -UseBasicParsing -Uri ($base+'versions/'+$manifest.version+'/LaunchControl.ps1') -OutFile $file -TimeoutSec 12
   if((Get-FileHash $file -Algorithm SHA256).Hash -ne $manifest.sha256){throw 'Hashcontrole mislukt'}
   Unblock-File -LiteralPath $file
   $p=Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$file+'" -SelfTest') -Wait -PassThru -WindowStyle Hidden
   if($p.ExitCode -ne 0){throw 'Zelftest mislukt'}
   $target=Join-Path $releases $manifest.version
   if(Test-Path $target){throw 'Versiemap bestaat al; geen overschrijving'}
   Move-Item $stage $target
   $manifest.version|Set-Content "$pointer.tmp" -Encoding ASCII
   Move-Item "$pointer.tmp" $pointer -Force
   $current=$target;$env:LC_UPDATE_STATUS='Nieuwe versie geverifieerd'
  }else{$env:LC_UPDATE_STATUS='Up-to-date'}
 }catch{$env:LC_UPDATE_STATUS='Update niet beschikbaar; lokale versie behouden'}
 finally{if($stage -and (Test-Path $stage)){Remove-Item -LiteralPath $stage -Recurse -Force}}
}
if(!$current -or !(Test-Path "$current\LaunchControl.ps1")){
 $current=Join-Path $PSScriptRoot 'App'
}
if($SelfTest){& "$current\LaunchControl.ps1" -SelfTest;return}
$p=Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$current+'\LaunchControl.ps1"') -WindowStyle Hidden -Wait -PassThru
LogStart "UI exitcode $($p.ExitCode)"
if($p.ExitCode -ne 0 -and $previous -and $previous -ne $current -and (Test-Path "$previous\LaunchControl.ps1")){
 if($old){$old|Set-Content "$pointer.tmp" -Encoding ASCII;Move-Item "$pointer.tmp" $pointer -Force}else{Remove-Item $pointer -Force -ErrorAction SilentlyContinue}
 $env:LC_UPDATE_STATUS='Teruggevallen op vorige versie'
 Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$previous+'\LaunchControl.ps1"') -WindowStyle Hidden
}
if($p.ExitCode -ne 0 -and $previous -eq $current){Add-Type -AssemblyName System.Windows.Forms;[void][Windows.Forms.MessageBox]::Show("Launch Control kon niet starten (exitcode $($p.ExitCode)). Log: $log",'Launch Control');exit 1}
