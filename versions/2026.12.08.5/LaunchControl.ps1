param([switch]$SelfTest,[switch]$VisualTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$local=Join-Path $env:LOCALAPPDATA 'LaunchControl'
$cfgFile=Join-Path $local 'modules.json'
$version='2026.12.08.5'
$definitions=[ordered]@{
 extension=@{Name='Chrome-extensie';Kind='extension'}
 application=@{Name='Windows-app';Kind='application'}
 service=@{Name='Windows-service';Kind='service'}
 commander=@{Name='Desktop Commander';Kind='application'}
 github=@{Name='GitHub';Kind='link'}
 chatgpt=@{Name='ChatGPT';Kind='link'}
}
$cfg=@{}
foreach($key in $definitions.Keys){$cfg[$key]=@{enabled=$false;target='';installer=''}}
if(Test-Path $cfgFile){
 $obj=Get-Content $cfgFile -Raw|ConvertFrom-Json
 foreach($prop in $obj.PSObject.Properties){if($cfg.ContainsKey($prop.Name)){foreach($field in $prop.Value.PSObject.Properties){if($cfg[$prop.Name].ContainsKey($field.Name)){$cfg[$prop.Name][$field.Name]=$field.Value}}}}
}
function Save{
 New-Item -ItemType Directory -Path $local -Force|Out-Null
 $cfg|ConvertTo-Json -Depth 6|Set-Content "$cfgFile.tmp" -Encoding UTF8
 Move-Item "$cfgFile.tmp" $cfgFile -Force
}
function ValidateTarget($key){
 $m=$cfg[$key];$kind=$definitions[$key].Kind
 if(!$m.target){return $false}
 switch($kind){
 'extension' {return (Test-Path (Join-Path $m.target 'manifest.json') -PathType Leaf)}
 'application' {return (Test-Path -LiteralPath $m.target -PathType Leaf)}
 'service' {return ($null -ne (Get-Service -Name $m.target -ErrorAction SilentlyContinue))}
 'link' {try{$uri=[uri]$m.target;return ($uri.IsAbsoluteUri -and $uri.Scheme -eq 'https' -and !$uri.UserInfo)}catch{return $false}}
 }
}
if($SelfTest){if($definitions.Count -ne 6){exit 1};'SELFTEST_OK '+$version;exit 0}
[Windows.Forms.Application]::EnableVisualStyles()
$bg=[Drawing.ColorTranslator]::FromHtml('#151313')
$gold=[Drawing.ColorTranslator]::FromHtml('#E8BD58')
$red=[Drawing.ColorTranslator]::FromHtml('#AD2028')
$white=[Drawing.ColorTranslator]::FromHtml('#FFF4DF')
$panel=[Drawing.ColorTranslator]::FromHtml('#282323')
function Msg($s){[void][Windows.Forms.MessageBox]::Show($s,'Launch Control')}
function InputText($label,$default=''){
 Add-Type -AssemblyName Microsoft.VisualBasic
 return [Microsoft.VisualBasic.Interaction]::InputBox($label,'Launch Control',$default)
}
function PickFile($label,$filter){
 $d=New-Object Windows.Forms.OpenFileDialog;$d.Title=$label;$d.Filter=$filter
 try{if($d.ShowDialog() -eq 'OK'){return $d.FileName}}finally{$d.Dispose()}
 return ''
}
function SetupModule($key){
 $m=$cfg[$key];$kind=$definitions[$key].Kind
 switch($kind){
 'extension' {
  $d=New-Object Windows.Forms.FolderBrowserDialog;$d.Description='Selecteer de uitgepakte extensiemap met manifest.json'
  try{if($d.ShowDialog() -ne 'OK'){return $false};$m.target=$d.SelectedPath}finally{$d.Dispose()}
  if(!(ValidateTarget $key)){Msg 'Geen manifest.json gevonden.';return $false}
  $chrome=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","$([Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")|Where-Object {Test-Path $_}|Select-Object -First 1
  if(!$chrome){Msg 'Installeer Chrome eerst via de officiele website.';return $false}
  Start-Process $chrome 'chrome://extensions/'
  Msg ('Zet ontwikkelaarsmodus aan en kies Uitgepakte extensie laden. Selecteer: '+$m.target+'. De browserinstallatie wordt niet automatisch bevestigd.')
 }
 'application' {
  $choice=[Windows.Forms.MessageBox]::Show('Wil je eerst een lokaal installatieprogramma uitvoeren? Kies Nee om een bestaande app te selecteren.','Launch Control','YesNoCancel')
  if($choice -eq 'Cancel'){return $false}
  if($choice -eq 'Yes'){
   $installer=PickFile 'Selecteer een vertrouwd installatieprogramma' 'Installatie (*.exe;*.msi)|*.exe;*.msi'
   if(!$installer){return $false}
   if([IO.Path]::GetExtension($installer) -eq '.msi'){$p=Start-Process msiexec.exe -ArgumentList ('/i "'+$installer+'"') -Wait -PassThru}else{$p=Start-Process $installer -Wait -PassThru}
   if($p.ExitCode -notin @(0,1641,3010)){Msg ('Installer exitcode '+$p.ExitCode);return $false}
  }
  $m.target=PickFile 'Selecteer het startbestand van de app' 'Programma (*.exe;*.cmd;*.bat;*.lnk)|*.exe;*.cmd;*.bat;*.lnk'
 }
 'service' {
  $choice=[Windows.Forms.MessageBox]::Show('Eerst een lokaal installatieprogramma uitvoeren? Nee: kies een bestaande Windows-service.','Launch Control','YesNoCancel')
  if($choice -eq 'Cancel'){return $false}
  if($choice -eq 'Yes'){
   $installer=PickFile 'Selecteer een vertrouwde service-installer' 'Installatie (*.exe;*.msi)|*.exe;*.msi'
   if(!$installer){return $false}
   if([IO.Path]::GetExtension($installer) -eq '.msi'){$p=Start-Process msiexec.exe -ArgumentList ('/i "'+$installer+'"') -Wait -PassThru}else{$p=Start-Process $installer -Wait -PassThru}
   if($p.ExitCode -notin @(0,1641,3010)){Msg ('Installer exitcode '+$p.ExitCode);return $false}
  }
  $m.target=InputText 'Vul de exacte Windows-servicenaam in (services.msc).' $m.target
 }
 'link' {$m.target=InputText 'Vul je eigen HTTPS-koppeling in. Geen tokens of wachtwoorden.' $m.target}
 }
 if(!(ValidateTarget $key)){Msg 'Onderdeel niet gevonden of ongeldig. Schuif blijft uit.';return $false}
 return $true
}
$script:owned=@{}
function Status($key){
 if(!(ValidateTarget $key)){return 'Niet geconfigureerd'}
 $m=$cfg[$key]
 switch($definitions[$key].Kind){
 'service' {return 'Service: '+(Get-Service -Name $m.target).Status}
 'application' {
  if($script:owned.ContainsKey($key) -and !$script:owned[$key].HasExited){return 'Gestart door Launch Control'}
  return 'Startbestand beschikbaar (proces niet bevestigd)'
 }
 'extension' {return 'Extensiemap beschikbaar (Chrome-status niet bevestigd)'}
 'link' {return 'Lokale koppeling ingesteld'}
 }
}
function StartModule($key){
 $m=$cfg[$key]
 switch($definitions[$key].Kind){
 'service' {Start-Service -Name $m.target}
 'application' {$script:owned[$key]=Start-Process -FilePath $m.target -PassThru}
 'extension' {Msg 'Beheer deze extensie in chrome://extensions/'}
 'link' {Start-Process $m.target}
 }
}
function DisableModule($key){
 if($definitions[$key].Kind -eq 'service'){Stop-Service -Name $cfg[$key].target}
 # External app and browser sessions are not force-terminated.
}
$f=New-Object Windows.Forms.Form
$f.Text='Launch Control | '+$version+' TEST';$f.Size=New-Object Drawing.Size(840,635)
$lcIconBase64='AAABAAEAQEAAAAEAIAD6AQAAFgAAAIlQTkcNChoKAAAADUlIRFIAAABAAAAAQAgGAAAAqmlx3gAAAAFzUkdCAK7OHOkAAAAEZ0FNQQAAsY8L/GEFAAAACXBIWXMAAA7DAAAOwwHHb6hkAAABj0lEQVR4Xu2WMW7CQBREcwZXKSMqKg4ALRUFLZE4BB3XQJyCKhIX4AYchFssEECJ2T/fNna0zuwUr5p1pPdYiN/eiyLkzHeAr49hdiiAAigADvAYmUCOCuCNTCBHBfBGJpCjAngjE8hRAbyRCeSoAN7IBHJUAG9kAjkqgDcygRwVwBuZQI4K4I1MIMcOA4zC/rAIp8PnnWlYmecqmIzDsfR3yuyXxjM1QI79CVAh/uC4HtjPV4Ac+xFgOf31nA9fAFN+HraT+OxsPWcLMAjb3dO134yMc+1BjmkDRJ9+w9+NBiDHpAFWm/Kn/+r1rgNyTBjg+bz9ve8K5NijAH93/a8gRwXwxma0DZDdVyD+F/jqa24dkGPCAPF/gdNuHGbGuS5AjkkDmO//Wb0IXYhugfPs9ew/ehXGlCWM12EHwgA37JsQQxvgRsVtaPH7gBw7DNBvkKMCeCMTyFEBvJEJ5KgA3sgEclQAb2QCOSqANzKBHBXAG5lAjgrgjUwgRwWwxhxQAAVQgJ8AOZN5gCKcAbSCsdzvs0BaAAAAAElFTkSuQmCC'
$iconStream=New-Object IO.MemoryStream(,[Convert]::FromBase64String($lcIconBase64))
$lcIcon=New-Object Drawing.Icon($iconStream)
$f.Icon=$lcIcon;$f.ShowIcon=$true;$f.ShowInTaskbar=$true
$f.StartPosition='CenterScreen';$f.BackColor=$bg;$f.ForeColor=$white
$f.Font=New-Object Drawing.Font('Segoe UI',10)
function Label($parent,$text,$x,$y,$w,$h,$size=10){
 $l=New-Object Windows.Forms.Label;$l.Text=$text;$l.SetBounds($x,$y,$w,$h)
 $l.ForeColor=$gold;$l.Font=New-Object Drawing.Font('Segoe UI',$size);$parent.Controls.Add($l);return $l
}
function Button($parent,$text,$x,$y,$w,$h,$action){
 $b=New-Object Windows.Forms.Button;$b.Text=$text;$b.SetBounds($x,$y,$w,$h)
 $b.FlatStyle='Flat';$b.BackColor=$red;$b.ForeColor=$white;$b.Add_Click($action);$parent.Controls.Add($b);return $b
}
[void](Label $f 'Launch Control' 20 12 600 42 23)
[void](Label $f ('V'+$version+' TEST | Lokale configuratie') 23 54 760 25)
$updateInfo='Updatecontrole: '+$env:LC_UPDATE_STATUS
[void](Label $f $updateInfo 23 79 760 24 9)
$feedback=Label $f 'Gereed - kies een onderdeel.' 23 532 765 48 10
$feedback.ForeColor=$white
function Feedback($message,$kind='ready'){
 $feedback.Text=(Get-Date -Format 'HH:mm:ss')+' | '+$message
 $feedback.ForeColor=switch($kind){'error'{[Drawing.ColorTranslator]::FromHtml('#FF967D')};'busy'{$gold};default{[Drawing.ColorTranslator]::FromHtml('#83D6A4')}}
 $feedback.Refresh()
}
$cards=@{}
function Refresh{
 foreach($key in $definitions.Keys){
  $c=$cards[$key];if(!$c){continue}
  $c.state.Text=Status $key
  $c.toggle.Text=if($cfg[$key].enabled){'AAN'}else{'UIT'}
  $c.toggle.BackColor=if($cfg[$key].enabled){$gold}else{$red}
  $c.toggle.ForeColor=if($cfg[$key].enabled){$bg}else{$white}
  $c.open.Enabled=($cfg[$key].enabled -and (ValidateTarget $key))
 }
}
$i=0
foreach($key in $definitions.Keys){
 $p=New-Object Windows.Forms.Panel;$p.BackColor=$panel
 $p.SetBounds((20+($i%2)*395),(110+[Math]::Floor($i/2)*139),380,126);$f.Controls.Add($p)
 [void](Label $p $definitions[$key].Name 12 8 350 26 15)
 $state=Label $p '' 12 39 350 38 9
 $toggle=Button $p 'UIT' 12 82 90 30 {
  param($sender,$event)
  $k=[string]$sender.Tag
  $name=$definitions[$k].Name
  Feedback "$name - bezig..." 'busy'
  try{
   if($cfg[$k].enabled){
    DisableModule $k;$cfg[$k].enabled=$false;Save
    Feedback "$name - uitgeschakeld in Launch Control."
   }else{
    if(!(ValidateTarget $k)){if(!(SetupModule $k)){Feedback "$name - installatie niet afgerond." 'busy';Refresh;return}}
    $cfg[$k].enabled=$true
    if($definitions[$k].Kind -eq 'service'){StartModule $k}
    Save
    if($definitions[$k].Kind -eq 'extension'){Feedback "$name - map ingesteld; afronden in Chrome." 'busy'}
    else{Feedback "$name - instellingen opgeslagen. $(Status $k)"}
   }
  }catch{Feedback "$name - fout: $($_.Exception.Message)" 'error';Msg $_.Exception.Message;$cfg[$k].enabled=$false}
  Refresh
 }
 $toggle.Tag=$key
 $open=Button $p 'Openen / starten' 110 82 135 30 {
  param($sender,$event)
  $k=[string]$sender.Tag;$name=$definitions[$k].Name
  Feedback "$name - start aangevraagd..." 'busy'
  try{
   StartModule $k
   if($definitions[$k].Kind -eq 'extension'){Feedback "$name - handmatige actie in Chrome." 'busy'}
   elseif($definitions[$k].Kind -eq 'link'){Feedback "$name - browser geopend; aanmelding niet gecontroleerd."}
   else{Feedback "$name - startopdracht uitgevoerd. $(Status $k)"}
  }catch{Feedback "$name - fout: $($_.Exception.Message)" 'error';Msg $_.Exception.Message}
  Refresh
 }
 $open.Tag=$key
 $settings=Button $p 'Instellen' 253 82 113 30 {
  param($sender,$event)
  $k=[string]$sender.Tag;$name=$definitions[$k].Name
  Feedback "$name - instellingen openen..." 'busy'
  try{
   if(SetupModule $k){
    Save
    if($definitions[$k].Kind -eq 'extension'){Feedback "$name - map ingesteld; afronden in Chrome." 'busy'}
    else{Feedback "$name - instellingen opgeslagen."}
   }else{Feedback "$name - niet afgerond." 'busy'}
  }catch{Feedback "$name - fout: $($_.Exception.Message)" 'error';Msg $_.Exception.Message}
  Refresh
 }
 $settings.Tag=$key
 $cards[$key]=@{state=$state;toggle=$toggle;open=$open}
 $i++
}
Refresh
if($VisualTest){$f.Show();[Windows.Forms.Application]::DoEvents();$f.Close();$f.Dispose();Write-Output "UI_TEST_OK";return}
$script:quit=$false
$tray=New-Object Windows.Forms.NotifyIcon
$tray.Icon=$lcIcon;$tray.Text='Launch Control TEST'
$menu=New-Object Windows.Forms.ContextMenuStrip
function ShowLC{
 $f.Show();$f.WindowState='Normal';$f.TopMost=$true;$f.Activate();$f.TopMost=$false
}
[void]$menu.Items.Add('Launch Control openen',$null,{ShowLC})
[void]$menu.Items.Add('Afsluiten',$null,{$script:quit=$true;$f.Close()})
$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({ShowLC})
$f.Add_FormClosing({param($sender,$event)if(!$script:quit -and $event.CloseReason -eq 'UserClosing'){$event.Cancel=$true;$f.Hide();$tray.ShowBalloonTip(2000,'Launch Control','Launch Control blijft actief in het systeemvak.','Info')}})
$f.Add_Shown({
 ShowLC
 Feedback "Launch Control $version - gereed."
 if($env:LC_READY_FILE){try{[IO.File]::WriteAllText($env:LC_READY_FILE,$version)}catch{}}
 $tray.ShowBalloonTip(2000,'Launch Control','Gereed - programma is geopend.','Info')
})
$timer=New-Object Windows.Forms.Timer;$timer.Interval=5000;$timer.Add_Tick({Refresh});$timer.Start()
try{$tray.Visible=$true;[Windows.Forms.Application]::Run($f)}finally{$timer.Dispose();$tray.Visible=$false;$tray.Dispose();$menu.Dispose();$f.Dispose();$lcIcon.Dispose();$iconStream.Dispose()}