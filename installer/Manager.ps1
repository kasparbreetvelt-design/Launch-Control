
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
 if($mode -eq 'PrivateCheck'){$available=@{photo='2026.12.08.1';dashboard='7.22-TEST'}}
 elseif($privateAccess -and !$offline){
  try{
   $repo=GetPrivateSource
   if(!$repo){$repo='kasparbreetvelt-design/Diverse-Apps-scripts'}
   foreach($a in (ReadPrivateCatalog $repo).apps){$available[$a.id]=$a.version}
  }catch{throw ('Privécatalogus niet beschikbaar. '+$_.Exception.Message)}
 }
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
  [pscustomobject]@{key=$k;name=$(if($available[$k]){"Privé  |  "+$definitions[$k].Name}else{$definitions[$k].Name});state=$state;update=$update;options=$opts;found=$found}
 }
}
function ApplyLC($row,$action){
 $saved=$false;$k=$row.key;$old=$cfg[$k].Clone()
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
    if($action -in 'Updaten','Pakket ophalen','Installeren'){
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
function ControlLC($type,$x,$y,$w,$h,$caption){
 $c=New-Object ("Windows.Forms."+$type)
 $c.SetBounds($x,$y,$w,$h);$c.Text=$caption
 $form.Controls.Add($c)
 return $c
}
try{
 $privateAccess=$false
 $current='Niet gevonden'
 $pointer="$local\current-test.txt"
 if(Test-Path $pointer){$current=(gc $pointer -Raw).Trim()}
 elseif(Test-Path "$local\Launcher\Start.ps1"){$current='Launcher aanwezig'}
 $latest='Onbekend'
 if($mode -eq 'Select'){
  try{$latest=(Invoke-RestMethod 'https://raw.githubusercontent.com/kasparbreetvelt-design/Launch-Control/main/channels/test.json' -TimeoutSec 5).version}catch{}
  $form=New-Object Windows.Forms.Form
  $form.Text='KasparTown  |  Openbaar aanbod'
  $form.Font=New-Object Drawing.Font('Segoe UI',10)
  $form.ClientSize=New-Object Drawing.Size(720,322)
  $form.StartPosition='CenterScreen';$form.BackColor=$bg;$form.ForeColor=$white
  (ControlLC Label 22 17 660 28 'OPENBAAR OP GITHUB    /    Geen account nodig').ForeColor=$gold
  $core=ControlLC CheckBox 22 49 665 34 "Launch Control (Test)     |     Inbegrepen: $version     |     GitHub: $latest"
  $core.Checked=$true;$core.AutoCheck=$false
  $status=if($current -match '^\d+\.\d+\.\d+\.\d+$' -and $latest -match '^\d+\.\d+\.\d+\.\d+$'){CompareLC $current $latest}else{'Installeren / herstellen'}
  [void](ControlLC Label 24 90 675 46 "Op deze pc: $current    |    $status. Launch Control is de basis en controleert bij het openen opnieuw op updates.")
  [void](ControlLC Label 24 139 675 58 "Bekijk lokale apps en koppelingen zonder account. Kies voor extra pakketten de privé-catalogus. Je meldt je dan zo nodig aan via GitHub.")
  $public=ControlLC Button 22 210 310 44 'Verder zonder account'
  $public.BackColor=$panel;$public.DialogResult='OK'
  $more=ControlLC Button 346 210 350 44 'Meer apps via GitHub  |  Inloggen'
  $more.BackColor=$red
  $more.Add_Click({
   try{
    if(!(GitHubConnected)){LoginPrivate}
    if(!(GitHubConnected)){return}
    $script:privateAccess=$true
    $script:loaded=@(Inventory)
    $form.DialogResult='Yes'
   }catch{$script:privateAccess=$false;Msg $_.Exception.Message}
  })
  $remove=ControlLC Button 22 267 310 37 'Verwijderen via Windows...'
  $remove.BackColor=$panel
  $remove.Add_Click({Start-Process 'ms-settings:appsfeatures';$form.DialogResult='Cancel'})
  $back=ControlLC Button 545 267 151 37 'Terug'
  $back.BackColor=$panel;$back.DialogResult='Cancel'
  $answer=$form.ShowDialog();$form.Dispose()
  if($answer -eq 'Cancel'){exit 2}
 }
 if($mode -eq 'Apply'){
  if(!(Test-Path $planFile)){exit 0}
  $plan=Get-Content $planFile -Raw|ConvertFrom-Json
  $privateAccess=($plan.privateAccess -eq $true)
 }
 $rows=if($loaded){$loaded}else{@(Inventory)}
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
 $form=New-Object Windows.Forms.Form
 $form.Text='KasparTown  |  Launch Control - Appbeheer'
 $form.Font=New-Object Drawing.Font('Segoe UI',10)
 $form.ClientSize=New-Object Drawing.Size(884,592)
 $form.StartPosition='CenterScreen';$form.AutoScroll=$true
 $form.BackColor=$bg;$form.ForeColor=$white
 (ControlLC Label 18 12 850 26 "Launch Control    |    Lokaal: $current    |    Setup: $version    |    GitHub: $latest").ForeColor=$gold
 [void](ControlLC Label 18 40 850 26 'Vink alleen aan wat je wilt wijzigen. De overige onderdelen blijven zoals ze zijn.')
 $x=16
 foreach($title in 'Onderdeel','Op deze pc','Update','Actie'){
  (ControlLC Label $x 74 190 24 $title).ForeColor=$gold
  $x+=@(222,215,179,210)[@('Onderdeel','Op deze pc','Update','Actie').IndexOf($title)]
 }
 $y=100
 foreach($r in $rows){
  $box=ControlLC CheckBox 18 $y 215 27 $r.name
  [void](ControlLC Label 238 ($y+3) 212 24 $r.state)
  $u=ControlLC Label 453 ($y+3) 175 24 $r.update
  if($r.update -like 'Update *'){$u.ForeColor=$gold}
  $choice=ControlLC ComboBox 632 $y 235 28 ''
  $choice.DropDownStyle='DropDownList';$choice.Items.AddRange([object[]]$r.options);$choice.SelectedIndex=0
  $choice.Tag=$box;$choice.Add_SelectionChangeCommitted({$this.Tag.Checked=$true})
  $r|Add-Member NoteProperty box $box
  $r|Add-Member NoteProperty choice $choice
  $y+=31
 }
 [void](ControlLC Label 18 480 850 52 "Onbekend betekent dat er geen versiecontrole mogelijk was. Voor privépakketten is GitHub-toegang nodig. Een gekoppelde extensiemap moet je in Chrome zelf activeren of verwijderen.")
 $next=ControlLC Button 690 540 175 38 'Verder'
 $next.BackColor=$red;$next.DialogResult='OK'
 $cancel=ControlLC Button 504 540 170 38 'Terug'
 $cancel.BackColor=$panel;$cancel.DialogResult='Cancel'
 $form.CancelButton=$cancel
 if($mode -in 'Check','PrivateCheck'){
  $form.Show();$form.Hide()
  if($rows.Count -ne $(if($mode -eq 'Check'){10}else{12}) -or @($rows|?{$_.box.Checked -or !$_.choice.SelectedItem}).Count -or (CompareLC '7.21-TEST' '7.22-TEST') -ne 'Update 7.22-TEST'){throw 'UI check'}
  "UI_OK $($rows.Count)";exit 0
 }
 if($form.ShowDialog() -ne 'OK'){exit 2}
 $plan=@{privateAccess=$privateAccess}
 foreach($r in $rows){if($r.box.Checked){$plan[$r.key]=[string]$r.choice.SelectedItem}}
 if($plan.Count -gt 1){
  $guard=New-Object Threading.Mutex($false,'Local\LaunchControl-Public-UI')
  while(!$guard.WaitOne(0)){
   if([Windows.Forms.MessageBox]::Show('Sluit Launch Control via het systeemvak om wijzigingen op te slaan. Klik daarna op Opnieuw.','Launch Control','RetryCancel') -ne 'Retry'){exit 2}
  }
  $guard.ReleaseMutex();$guard.Dispose()
 }
 $plan|ConvertTo-Json|Set-Content $planFile -Encoding UTF8
 exit 0
}catch{
 if($offline){throw}
 Msg $_.Exception.Message
 exit 1
}

