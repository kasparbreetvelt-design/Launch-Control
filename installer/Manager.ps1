
function Feedback($message,$kind){}
function RefreshPrivate{}
function UpdateAdminRole{}
function ConfirmLC($text){return [Windows.Forms.MessageBox]::Show($text,'Launch Control','YesNo','Question','Button2') -eq 'Yes'}
function CompareLC($a,$b){
 if(!$a -or !$b){return 'Onbekend'}
 if($a -eq $b){return 'Actueel'}
 if($a -match '^(\d+(\.\d+){1,3})(-TEST)?$'){
  $v=[version]$Matches[1];$suffix=$Matches[3]
  if($b -match '^(\d+(\.\d+){1,3})(-TEST)?$' -and $suffix -eq $Matches[3]){
   if([version]$Matches[1] -gt $v){return "Update $b"}
   return 'Lokaal nieuwer'
  }
 }
 return "Beschikbaar $b"
}
function ManagedDir($k){
 if($k -notin 'photo','dashboard' -or !$cfg[$k].target){return}
 $base=[IO.Path]::GetFullPath("$local\packages\$k\")
 $full=[IO.Path]::GetFullPath($cfg[$k].target)
 if(!$full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)){return}
 $rel=$full.Substring($base.Length)
 if($rel -match '^([a-zA-Z0-9._-]{1,50}-[a-fA-F0-9]{32})\\Uitgepakt\\'){
  return Join-Path $base $Matches[1]
 }
}
function Inventory{
 $known=@{commander="$env:LOCALAPPDATA\DesktopCommander\Remote\DesktopCommander-Remote.cmd";trechter="$env:LOCALAPPDATA\GitHubTrechterV2\App\START_GITHUB_TRECHTER.cmd"}
 $available=@{}
 if($mode -eq 'PrivateCheck'){$available=@{photo='2026.12.08.1';dashboard='7.28.23-TEST'}}
 elseif($privateAccess -and !$offline){
  try{
   $repo=GetPrivateSource
   if(!$repo){$repo='kasparbreetvelt-design/Diverse-Apps-scripts'}
   foreach($a in (ReadPrivateCatalog $repo).apps){$available[$a.id]=$a.version}
  }catch{throw ('Privécatalogus niet beschikbaar. '+$_.Exception.Message)}
 }
 $available.photo='2026.12.16.1'
 $v=ReadBg
 $legacy=$v.legacyFolder -or (LegacyRunning)
 $state=if($legacy){'Multitool aanwezig'}elseif($v.capsEnabled){'Ingeschakeld'}else{'Uitgeschakeld'}
 $opt=if($legacy){'Behouden'}elseif($v.capsEnabled){'Uitschakelen'}else{'Inschakelen'}
 [pscustomobject]@{key='caps';name='Caps Lock-helper';state=$state;update='Ingebouwd';options=@($opt);found=''}
 $zipState=if($legacy){'Multitool aanwezig'}elseif($v.zipEnabled){'Ingeschakeld'}else{'Uitgeschakeld'}
 $zipActions=if($legacy){'Behouden'}elseif($v.zipEnabled){'Uitschakelen','Map wijzigen'}else{'Inschakelen'}
 [pscustomobject]@{key='zip';name='ZIP-uitpakker';state=$zipState;update='Ingebouwd';options=@($zipActions);found=''}
 foreach($k in $definitions.Keys){
  $kind=$definitions[$k].Kind
  $valid=ValidateTarget $k
  $found='';$ver='';$dir=ManagedDir $k
  if($valid -and $dir){$ver=(Split-Path $dir -Leaf) -replace '-[a-f0-9]{32}$',''}
  if(!$valid -and $known[$k] -and (Test-Path -LiteralPath $known[$k] -PathType Leaf)){$found=$known[$k]}
  if($k -in 'photo','dashboard' -and !$available[$k] -and !$cfg[$k].target){continue}
  $state=if($valid){
   if($kind -eq 'extension'){"Map gekoppeld $ver"}elseif($ver){"Geinstalleerd $ver"}else{'Gekoppeld'}
  }elseif($found){'Gevonden op pc'}elseif($cfg[$k].target){'Doel ontbreekt'}elseif($kind -eq 'link'){'Niet gekoppeld'}else{'Niet gevonden'}
  $update=if($kind -eq 'link'){'-'}elseif(!$ver -and $available[$k]){"Pakket "+$available[$k]}else{CompareLC $ver $available[$k]}
  $opts=@()
  if($found){$opts+='Koppelen'}
  if($update -like 'Update *'){$opts+='Updaten'}
  if($valid){$opts+='Aanpassen'}elseif($kind -eq 'link'){$opts+='Instellen'}elseif($available[$k]){$opts+='Installeren'}else{$opts+='Installeren / kiezen'}
  if($valid -and $available[$k]){$opts+='Pakket ophalen'}
  if($cfg[$k].target){$opts+='Loskoppelen'}
  if($valid -and $dir){$opts+='Pakket verwijderen'}
  elseif(($valid -or $found) -and $kind -in 'application','service'){$opts+='Verwijderen via Windows'}
  if($kind -eq 'extension' -and $valid){$opts+='Beheren in Chrome'}
  [pscustomobject]@{key=$k;name=$(if($k -eq 'photo'){'Fotoverkleiner'}elseif($available[$k]){"Privé  |  "+$definitions[$k].Name}else{$definitions[$k].Name});state=$state;update=$update;options=$opts;found=$found}
 }
}
function ApplyLC($row,$action){
 $saved=$false;$k=$row.key
 if($k -eq 'zip'){
  if($action -notin $row.options){return 'Status gewijzigd, controleer opnieuw'}
  $v=ReadBg
  if($action -eq 'Behouden' -or $v.legacyFolder -or (LegacyRunning)){return 'Bestaande Multitool behouden'}
  if($action -eq 'Uitschakelen'){
   $v.zipEnabled=$false
   SaveBg $v
   return 'Uitgeschakeld. Bestanden blijven staan.'
  }
  $path=(Get-Content -LiteralPath "$PSScriptRoot\zip-folder.txt" -Raw -Encoding UTF8).Trim()
  if(!$path -or !(Test-Path -LiteralPath $path -PathType Container)){throw 'De gekozen ZIP-map is niet beschikbaar.'}
  $folder=Get-Item -LiteralPath $path -Force
  if($folder.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Kies een gewone map zonder omleiding.'}
  if(@(Get-ChildItem -LiteralPath $path -Force).Count){throw 'De ZIP-map is niet meer leeg. Instellingen behouden.'}
  $v.watchFolder=$folder.FullName
  $v.zipEnabled=$true
  SaveBg $v
  return ('Actief na starten van Launch Control in '+$v.watchFolder)
 }
 if($k -eq 'caps'){
  if($action -notin $row.options){return 'Status gewijzigd, controleer opnieuw'}
  $v=ReadBg
  if($action -eq 'Behouden' -or $v.legacyFolder -or (LegacyRunning)){return 'Bestaande Multitool behouden'}
  $v.capsEnabled=($action -eq 'Inschakelen')
  SaveBg $v
  return 'Opgeslagen. Actief na starten van Launch Control.'
 }
 $old=$cfg[$k].Clone()
 if($action -notin $row.options){return 'Status gewijzigd, controleer opnieuw'}
 try{
  switch($action){
   'Verwijderen via Windows' {Start-Process 'ms-settings:appsfeatures';return 'Verwijder zelf via Windows, controleer daarna opnieuw'}
   'Beheren in Chrome' {Start-Process chrome.exe 'chrome://extensions/';return 'Controleer in Chrome'}
   'Pakket verwijderen' {
    $dir=ManagedDir $k
    if(!$dir -or !(ConfirmLC "Het hele pakket inclusief lokale wijzigingen naar de Prullenbak verplaatsen? Verwijder een geladen extensie ook in Chrome.$([Environment]::NewLine)$dir")){return 'Overgeslagen'}
    for($p=$dir;$p -ne $env:LOCALAPPDATA;$p=Split-Path $p){if((Get-Item -LiteralPath $p).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Map is een koppeling'}}
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dir,'OnlyErrorDialogs','SendToRecycleBin','ThrowException')
    $cfg[$k]=@{target='';enabled=$false;installer=''}
   }
   'Loskoppelen' {
    if(!(ConfirmLC ($row.name+' loskoppelen? Bestanden blijven staan.'))){return 'Overgeslagen'}
    $cfg[$k]=@{target='';enabled=$false;installer=''}
   }
   'Koppelen' {$cfg[$k].target=$row.found;$cfg[$k].enabled=$true}
   default {
    if($k -eq 'photo' -and $action -in 'Updaten','Pakket ophalen','Installeren'){
     $dir=Join-Path $local ('packages\photo\2026.12.16.1-'+[guid]::NewGuid().ToString('N')+'\Uitgepakt\Fotoverkleiner')
     New-Item -ItemType Directory -Path $dir -Force|Out-Null
     $target=Join-Path $dir 'Fotoverkleiner.ps1'
     Copy-Item -LiteralPath "$PSScriptRoot\Fotoverkleiner.ps1" -Destination $target
     if((Get-FileHash -LiteralPath $target).Hash -ne '4D4F0B841B472AD3649DCB49329048249E4139FFF5AFC27456D2DED4E81E9957'){throw 'Fotoverkleiner: bestandscontrole mislukt'}
     $cfg[$k].target=$target
    }elseif($action -in 'Updaten','Pakket ophalen','Installeren'){
     if(!(GitHubConnected)){LoginPrivate;if(!(GitHubConnected)){return 'Geen aanmelding'}}
     if(!(GetPrivateSource)){[void](FindDashboardCatalog)}
     if((TryPrivateSetup $k) -ne 'done'){return 'Pakket niet opgehaald'}
    }elseif(!(SetupModule $k)){return 'Overgeslagen'}
    if(!(ValidateTarget $k)){throw 'Ongeldig doel'}
    $cfg[$k].enabled=$true
   }
  }
  Save
  $saved=$true
  if($definitions[$k].Kind -eq 'extension' -and $cfg[$k].target){return 'Map gekoppeld, controleer in Chrome'}
  return 'Gereed'
 }finally{if(!$saved){$cfg[$k]=$old}}
}

$planFile=Join-Path $PSScriptRoot 'keuze.json'
$offline=$mode -in 'Check','Probe','PrivateCheck'
try{
 $privateAccess=$false
 $current='Niet gevonden'
 $pointer="$local\current-test.txt"
 if(Test-Path $pointer){$current=(gc $pointer -Raw).Trim()}
 elseif(Test-Path "$local\Launcher\Start.ps1"){$current='Launcher aanwezig'}
 $latest='Onbekend'
if($mode -eq 'Public'){
 $latest='Onbekend'
 try{$latest=(Invoke-RestMethod 'https://raw.githubusercontent.com/kasparbreetvelt-design/Launch-Control/main/channels/test.json' -TimeoutSec 5).version}catch{}
 @('[core]',"local=$current","online=$latest","status=$(CompareLC $current $latest)") | Set-Content "$PSScriptRoot\core.ini" -Encoding Unicode
 exit 0
}
if($mode -eq 'Private'){
 if(!(GitHubConnected)){LoginPrivate}
 if(!(GitHubConnected)){exit 2}
 $privateAccess=$true
}
if($mode -eq 'Guard'){
 $guard=New-Object Threading.Mutex($false,'Local\LaunchControl-Public-UI')
 if(!$guard.WaitOne(0)){throw 'Sluit Launch Control ook via het systeemvak en klik opnieuw op Volgende.'}
 $guard.ReleaseMutex();$guard.Dispose();exit 0
}
if($mode -eq 'Apply'){
 if(!(Test-Path $planFile)){exit 0}
 $plan=Get-Content $planFile -Raw -Encoding UTF8|ConvertFrom-Json
 $privateAccess=($plan.privateAccess -eq $true)
}
$rows=@(Inventory)
if($mode -in 'Local','Private','Check','PrivateCheck'){
 if($rows.Count -gt 14){throw 'Te veel onderdelen'}
 $lines=@('[list]',"count=$($rows.Count)")
 $i=0
 foreach($r in $rows){
  $lines+="[row$i]";$i++
  foreach($field in 'key','name','state','update'){
   $lines+="$field="+([string]$r.$field -replace '[\r\n]',' ')
  }
  $lines+='actions='+($r.options -join '|')
 }
 $lines|Set-Content "$PSScriptRoot\apps.ini" -Encoding Unicode
 exit 0
}
 if($mode -eq 'Probe'){$rows|ft name,state,update;exit 0}
 if($mode -eq 'Apply'){
  if(!(Test-Path $planFile)){exit 0}
  $plan=Get-Content $planFile -Raw|ConvertFrom-Json
  if(@($plan.PSObject.Properties|Where-Object Name -ne 'privateAccess').Count -eq 0){exit 0}
  $mutex=New-Object Threading.Mutex($false,'Local\LaunchControl-Public-UI')
  if(!$mutex.WaitOne(0)){throw 'Sluit Launch Control ook via het systeemvak en start de installer opnieuw.'}
  try{
   $summary=foreach($r in $rows){
    $action=$plan.($r.key)
    if($action){
     try{$result=ApplyLC $r $action}catch{$result=$_.Exception.Message}
     $r.name+' - '+$result
    }
   }
   if($summary){Msg ($summary -join [Environment]::NewLine)}
  }finally{$mutex.ReleaseMutex();$mutex.Dispose()}
  exit 0
 }
}catch{
 if($offline){throw}
 Msg $_.Exception.Message
 exit 1
}


