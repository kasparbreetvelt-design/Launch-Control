param([switch]$SelfTest,[switch]$VisualTest,[switch]$Worker,[switch]$ZipTest)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$local=Join-Path $env:LOCALAPPDATA 'LaunchControl'

$script:appPath=$PSCommandPath
$bgFile=Join-Path $local 'background.json'
$bgStatusFile=Join-Path $local 'background-status.json'
$bgLogFile=Join-Path $local 'background.log'
function ReadBg{
 $v=@{zipEnabled=$false;capsEnabled=$false;watchFolder='';legacyFolder='';autoStart=$false}
 if(Test-Path $bgFile){$o=Get-Content $bgFile -Raw|ConvertFrom-Json;foreach($p in $o.PSObject.Properties){if($v.ContainsKey($p.Name)){$v[$p.Name]=$p.Value}}}
 return $v
}
function SaveBg($v){
 New-Item -ItemType Directory $local -Force|Out-Null
 $v|ConvertTo-Json|Set-Content "$bgFile.tmp" -Encoding UTF8
 Move-Item "$bgFile.tmp" $bgFile -Force
}
function BgLog($s){Add-Content -LiteralPath $bgLogFile -Value ("$(Get-Date -Format s) $s") -Encoding UTF8}
function ReadBgStatus($path){try{Get-Content $path -Raw|ConvertFrom-Json}catch{return $null}}
function BgAlive($st){try{return ($null -ne $st -and ((Get-Date)-[datetime]$st.heartbeat).TotalSeconds -lt 20 -and $null -ne (Get-Process -Id $st.pid -ErrorAction SilentlyContinue))}catch{return $false}}
function LegacyRunning{
 try{return [bool](@(Get-CimInstance Win32_Process -Filter "name='powershell.exe' OR name='pwsh.exe'"|Where-Object {$_.CommandLine -match '(?i)Multitool\.ps1' -and $_.CommandLine -match '(?i)\s-Background(?:\s|$)'}).Count)}catch{return $true}
}
function ExtractLCZip($zip,$watch){
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $out=Join-Path $watch 'Uitgepakt';$archive=Join-Path $watch 'ZIP-archief'
 foreach($dir in @($watch,$out,$archive)){
  if(Test-Path -LiteralPath $dir){if((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Map is een koppeling; verwerking geweigerd.'}}
 }
 New-Item -ItemType Directory $out,$archive -Force|Out-Null
 $dest=Join-Path $out $zip.BaseName;$arch=Join-Path $archive $zip.Name
 if((Test-Path -LiteralPath $dest) -or (Test-Path -LiteralPath $arch)){throw 'Doel of archief bestaat al; origineel niet gewijzigd.'}
 $stage=Join-Path $out ('.lc-stage-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory $stage|Out-Null
 try{
  $z=[IO.Compression.ZipFile]::OpenRead($zip.FullName)
  try{
   if($z.Entries.Count -gt 3000){throw 'ZIP bevat te veel bestanden (max. 3000).'}
   $total=0L;$prefix=[IO.Path]::GetFullPath($stage)+[IO.Path]::DirectorySeparatorChar
   foreach($entry in $z.Entries){
    $total+=$entry.Length
    if($total -gt 536870912){throw 'ZIP is te groot na uitpakken (max. 512 MB).'}
    $path=[IO.Path]::GetFullPath((Join-Path $stage $entry.FullName))
    if(!$path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or $entry.FullName.Contains(':')){throw 'Onveilig ZIP-pad.'}
   }
  }finally{$z.Dispose()}
  [IO.Compression.ZipFile]::ExtractToDirectory($zip.FullName,$stage)
  Move-Item -LiteralPath $stage -Destination $dest
  Move-Item -LiteralPath $zip.FullName -Destination $arch
 }finally{if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force}}
}
if($ZipTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('LC-ZipTest-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory "$dir\src","$dir\watch"|Out-Null
 try{
  'test'|Set-Content "$dir\src\voorbeeld.txt"
  Compress-Archive "$dir\src\*" "$dir\watch\voorbeeld.zip"
  ExtractLCZip (Get-Item "$dir\watch\voorbeeld.zip") "$dir\watch"
  if(!(Test-Path "$dir\watch\Uitgepakt\voorbeeld\voorbeeld.txt") -or !(Test-Path "$dir\watch\ZIP-archief\voorbeeld.zip")){throw 'ZIP test mislukt'}
  'ZIP_TEST_OK'
 }finally{Remove-Item $dir -Recurse -Force}
 return
}
if($Worker){
 $mutex=New-Object Threading.Mutex($false,'Local\LaunchControl-Public-Worker')
 $locked=$false
 try{
  try{$locked=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$locked=$true}
  if(!$locked){return}
  New-Item -ItemType Directory $local -Force|Out-Null
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class LCIdle {
 [StructLayout(LayoutKind.Sequential)] public struct Info { public uint cbSize; public uint dwTime; }
 [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref Info i);
 [DllImport("user32.dll")] static extern short GetKeyState(int k);
 [DllImport("user32.dll")] static extern void keybd_event(byte k,byte s,uint f,UIntPtr e);
 public static void Check(int seconds) { Info i=new Info(); i.cbSize=(uint)Marshal.SizeOf(typeof(Info)); if(GetLastInputInfo(ref i) && unchecked((uint)Environment.TickCount-i.dwTime)/1000.0>=seconds && (GetKeyState(20)&1)!=0){keybd_event(20,0,0,UIntPtr.Zero);keybd_event(20,0,2,UIntPtr.Zero);} }
}
'@
  $st=@{pid=$PID;heartbeat='';lastZipCheck='';lastZipArchived='';lastZipName='';lastZipAction='Nog geen ZIP verwerkt';lastError='';pending=0}
  $failed=@{};$next=[datetime]::MinValue
  BgLog 'Achtergrondproces gestart.'
  while($true){
   $v=ReadBg
   if($v.legacyFolder -or (!$v.zipEnabled -and !$v.capsEnabled)){break}
   try{
    if($v.capsEnabled){[LCIdle]::Check(10)}
    if($v.zipEnabled -and (Get-Date) -ge $next){
     $next=(Get-Date).AddSeconds(10);$st.lastZipCheck=(Get-Date).ToString('s')
     $items=@(Get-ChildItem -LiteralPath $v.watchFolder -Filter '*.zip' -File -ErrorAction Stop);$st.pending=$items.Count
     foreach($zip in $items){
      if($zip.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
      if(((Get-Date)-$zip.LastWriteTime).TotalSeconds -lt 20){continue}
      $key=$zip.FullName+'|'+$zip.Length+'|'+$zip.LastWriteTimeUtc.Ticks
      if($failed.ContainsKey($key)){continue}
      try{
       $probe=[IO.File]::Open($zip.FullName,'Open','Read','None');$probe.Dispose()
       ExtractLCZip $zip $v.watchFolder
       $st.pending=[Math]::Max(0,$st.pending-1);$st.lastZipArchived=(Get-Date).ToString('s');$st.lastZipName=$zip.Name;$st.lastZipAction='Uitgepakt en gearchiveerd: '+$zip.Name;$st.lastError='';BgLog $st.lastZipAction
      }catch{$st.lastError=$_.Exception.Message;$failed[$key]=$true;BgLog ('ZIP-fout: '+$st.lastError)}
      break
     }
    }
   }catch{$st.lastError=$_.Exception.Message;BgLog $st.lastError}
   $st.heartbeat=(Get-Date).ToString('o')
   $st|ConvertTo-Json|Set-Content "$bgStatusFile.tmp" -Encoding UTF8
   Move-Item "$bgStatusFile.tmp" $bgStatusFile -Force
   Start-Sleep -Seconds 2
  }
 }finally{if($locked){$mutex.ReleaseMutex()};$mutex.Dispose()}
 return
}

$cfgFile=Join-Path $local 'modules.json'
$version='2026.12.10.1'
$definitions=[ordered]@{
 dashboard=@{Name='Dashboard';Kind='extension'}
 extension=@{Name='Chrome-extensie';Kind='extension'}
 application=@{Name='Windows-app';Kind='application'}
 service=@{Name='Windows-service';Kind='service'}
 commander=@{Name='Desktop Commander';Kind='application'}
 github=@{Name='GitHub';Kind='link'}
 chatgpt=@{Name='ChatGPT';Kind='link'}
 photo=@{Name='Foto verkleiner';Kind='application'}
 sticker=@{Name='Stickerprinter';Kind='application'}
 trechter=@{Name='GitHub Sync / Trechter';Kind='application'}
 balie=@{Name='Baliedisplay';Kind='link'}
 autologin=@{Name='Portalen AutoLogin';Kind='extension'}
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
 'link' {try{$uri=[uri]$m.target;return ($uri.IsAbsoluteUri -and ($uri.Scheme -eq 'https' -or ($key -eq 'balie' -and $uri.Scheme -eq 'http')) -and !$uri.UserInfo)}catch{return $false}}
 }
}
if($SelfTest){if($definitions.Count -ne 12){exit 1};'SELFTEST_OK '+$version;exit 0}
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

$privateConfig=Join-Path $local 'private-source.json'
function GetPrivateSource{
 if(Test-Path -LiteralPath $privateConfig){try{return [string](Get-Content -LiteralPath $privateConfig -Raw|ConvertFrom-Json).repository}catch{}}
 return ''
}
function FindGh{
 $cmd=Get-Command gh.exe -CommandType Application -ErrorAction SilentlyContinue|Select-Object -First 1
 if($cmd){return $cmd.Source}
 foreach($path in @("$env:ProgramFiles\GitHub CLI\gh.exe","$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")){
  if(Test-Path -LiteralPath $path -PathType Leaf){return $path}
 }
 return ''
}
function GitHubConnected{
 $ErrorActionPreference='Continue';$gh=FindGh;if(!$gh){return $false}
 try{$who=ReadRoleApi 'user';return (![string]::IsNullOrWhiteSpace([string]$who.login))}catch{return $false}
}
# Admin authorization uses the authenticated GitHub account and server permissions,
# not the employee display name or a locally editable role setting.
$script:adminAllowed=$false
$adminOwner='kasparbreetvelt-design'
$adminRepo=$adminOwner+'/Archive'
function TestAdminGrant($login,$details){
 return ([string]$login -ceq $adminOwner -and $null -ne $details -and $details.private -eq $true -and $details.permissions.admin -eq $true -and [string]$details.full_name -ieq $adminRepo)
}
function ReadRoleApi($endpoint){
 $gh=FindGh;if(!$gh){return $null}
 $si=New-Object Diagnostics.ProcessStartInfo
 $si.FileName=$gh;$si.Arguments='api --hostname github.com '+$endpoint
 $si.UseShellExecute=$false;$si.CreateNoWindow=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
 $si.EnvironmentVariables['GH_PROMPT_DISABLED']='1'
 $p=New-Object Diagnostics.Process;$p.StartInfo=$si
 try{
  [void]$p.Start();$out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
  if(!$p.WaitForExit(6000)){try{$p.Kill()}catch{};return $null}
  if($p.ExitCode -ne 0){return $null}
  return ($out.GetAwaiter().GetResult()|ConvertFrom-Json)
 }catch{return $null}finally{$p.Dispose()}
}
function TestAdminAccess{
 if($VisualTest){return $false}
 $who=ReadRoleApi 'user'
 if([string]$who.login -cne $adminOwner){return $false}
 $details=ReadRoleApi ('repos/'+$adminRepo)
 return (TestAdminGrant $who.login $details)
}
function UpdateAdminRole{
 $script:adminAllowed=TestAdminAccess
 if($nav -and $nav.ContainsKey('admin')){
  $nav['admin'].Visible=$script:adminAllowed
  LayoutTopMenu
  if(!$script:adminAllowed -and $script:pageId -eq 'admin'){ShowPage 'apps'}
 }
}
function RequireAdmin{
 if(TestAdminAccess){return $true}
 $script:adminAllowed=$false
 if($nav -and $nav.ContainsKey('admin')){$nav['admin'].Visible=$false;LayoutTopMenu;if($script:pageId -eq 'admin'){ShowPage 'apps'}}
 Msg 'Alleen het geautoriseerde GitHub-beheeraccount met beheerrechten mag dit onderdeel gebruiken.'
 return $false
}
function OpenAdminArchive{
 if(!(RequireAdmin)){return}
 Start-Process ('https://github.com/'+$adminRepo+'/tree/main/Launch-Control-Local-Changes')
}
function NewImprovement{
 try{
  $description=(InputText 'Welke verbetering wil je voorstellen? Vermeld geen klantgegevens, wachtwoorden of andere gevoelige informatie.').Trim()
  if(!$description){return}
  if($description.Length -gt 2000){throw 'Maximaal 2000 tekens.'}
  $name='';$profileFile=Join-Path $local 'change-archive.json'
  if(Test-Path -LiteralPath $profileFile){
   $profile=Get-Content -LiteralPath $profileFile -Raw -Encoding UTF8|ConvertFrom-Json
   $name=([string]$profile.profileName).Trim()
   if($name -notmatch "^[\p{L}\p{M}][\p{L}\p{M} .'-]{0,59}$"){$name=''}
  }
  $dir=Join-Path $local 'LocalChanges\proposals'
  New-Item -ItemType Directory -Path $dir -Force|Out-Null
  $id=[guid]::NewGuid().ToString('N')
  $data=[ordered]@{schema=1;id=$id;registeredAt=[DateTimeOffset]::Now.ToString('o');pc=$env:COMPUTERNAME;profileName=$name;version=$version;description=$description;status='nieuw'}
  $data|ConvertTo-Json -Depth 4|Set-Content -LiteralPath (Join-Path $dir ($id+'.json')) -Encoding UTF8
  Feedback 'Verbeteringsvoorstel lokaal opgeslagen. Beheer kan het later ophalen.'
  Msg 'Voorstel opgeslagen op deze pc. Het is nog niet centraal verstuurd.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
}
function LoginPrivate{
 try{
  $gh=FindGh
  if(!$gh){
   if([Windows.Forms.MessageBox]::Show('GitHub CLI ontbreekt. Officiele GitHub CLI via WinGet installeren?','Launch Control','YesNo') -ne 'Yes'){return}
   $wg=Get-Command winget.exe -ErrorAction Stop
   Feedback 'GitHub CLI installeren...' 'busy'
   $p=Start-Process $wg.Source -ArgumentList 'install --id GitHub.cli --exact --source winget' -PassThru -Wait
   if($p.ExitCode -ne 0){throw "GitHub CLI installatiecode: $($p.ExitCode)"}
   $gh=FindGh;if(!$gh){throw 'GitHub CLI is geinstalleerd. Open Launch Control opnieuw als het programma nog niet gevonden wordt.'}
  }
  if(GitHubConnected){
   $who=ReadRoleApi 'user'
   if([Windows.Forms.MessageBox]::Show(('Aangemeld als '+$who.login+'. Wil je opnieuw aanmelden met een ander account of nieuwe rechten?'),'Launch Control','YesNo') -ne 'Yes'){Feedback 'GitHub is aangemeld.';RefreshPrivate;UpdateAdminRole;return}
  }
  Msg 'Log zelf in bij GitHub in het volgende venster. Launch Control leest of bewaart geen toegangstokens. Gebruik op een gedeelde pc bij voorkeur een apart account met beperkte toegang.'
  Feedback 'GitHub-aanmelding bezig...' 'busy'
  $p=Start-Process $gh -ArgumentList 'auth login --hostname github.com --web --git-protocol https' -Wait -PassThru
  if($p.ExitCode -ne 0 -or !(GitHubConnected)){throw 'GitHub-aanmelding niet bevestigd.'}
  Feedback 'GitHub-aanmelding bevestigd.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
 RefreshPrivate
 UpdateAdminRole
}
function ValidRepo($repo){return ($repo -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -and $repo -notmatch '(^|/)\.{1,2}($|/)')}
function SafeRepoPath($path){
 if(!$path -or $path -match '[:\\\x00-\x1f]' -or $path.StartsWith('/')){throw 'Ongeldig repositorypad.'}
 $parts=$path.Split('/')
 foreach($part in $parts){if(!$part -or $part -in @('.','..')){throw 'Ongeldig repositorypad.'}}
 return (($parts|ForEach-Object {[uri]::EscapeDataString($_)}) -join '/')
}
function GetGitHubFile($repo,$path,$ref,$output){
 if(!(ValidRepo $repo)){throw 'Ongeldige repository.'}
 $gh=FindGh;if(!$gh -or !(GitHubConnected)){throw 'Meld eerst aan bij GitHub.'}
 $endpoint='repos/'+$repo+'/contents/'+(SafeRepoPath $path)
 if($ref){if($ref -notmatch '^[0-9a-fA-F]{40}$'){throw 'Pakket moet aan een exacte commit gekoppeld zijn.'};$endpoint+='?ref='+$ref}
 $psi=New-Object Diagnostics.ProcessStartInfo
 $psi.FileName=$gh;$psi.Arguments='api --hostname github.com -H "Accept: application/vnd.github.raw+json" "'+$endpoint+'"'
 $psi.UseShellExecute=$false;$psi.CreateNoWindow=$true;$psi.RedirectStandardOutput=$true;$psi.RedirectStandardError=$true
 $p=New-Object Diagnostics.Process;$p.StartInfo=$psi
 $fs=$null
 try{
  [void]$p.Start();$err=$p.StandardError.ReadToEndAsync()
  $fs=[IO.File]::Open($output,[IO.FileMode]::CreateNew)
  $copy=$p.StandardOutput.BaseStream.CopyToAsync($fs)
  if(!$p.WaitForExit(180000)){try{$p.Kill()}catch{};throw 'GitHub-download duurde te lang.'}
  $copy.GetAwaiter().GetResult()
  if($p.ExitCode -ne 0){
   $detail=$err.GetAwaiter().GetResult()
   $status=if($detail -match '(?i)HTTP\s+401'){'401: aanmelding verlopen of ongeldig. Meld opnieuw aan bij Koppelingen.'}elseif($detail -match '(?i)HTTP\s+403'){'403: account of token heeft onvoldoende rechten, of GitHub beperkt de aanvraag.'}elseif($detail -match '(?i)HTTP\s+404'){'404: bestand niet gevonden of account heeft geen toegang tot deze priverepository.'}elseif($detail -match '(?i)HTTP\s+(\d{3})'){'HTTP '+$Matches[1]}else{'Download mislukt; controleer de verbinding en actieve GitHub-aanmelding.'}
   throw ('GitHub: '+$repo+'/'+$path+' - '+$status)
  }
 }finally{if($fs){$fs.Dispose()};$p.Dispose()}
}
function ReadPrivateCatalog($repo){
 $tmp=Join-Path ([IO.Path]::GetTempPath()) ('LC-catalog-'+[guid]::NewGuid().ToString('N')+'.json')
 try{
  GetGitHubFile $repo 'launch-control-apps.json' '' $tmp
  if((Get-Item -LiteralPath $tmp).Length -gt 262144){throw 'Catalogus te groot.'}
  $catalog=Get-Content -LiteralPath $tmp -Raw -Encoding UTF8|ConvertFrom-Json
  if($catalog.schema -ne 1 -or $null -eq $catalog.PSObject.Properties['apps']){throw 'Ongeldige appcatalogus (schema 1 vereist).'}
  return $catalog
 }finally{Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
}
function ConfigurePrivate{
 if(!(RequireAdmin)){return}
 try{
  $repo=(InputText 'Priverepository met launch-control-apps.json (eigenaar/repository). Leeg = behouden.' (GetPrivateSource)).Trim()
  if(!$repo){return}
  if(!(ValidRepo $repo)){throw 'Vul eigenaar/repository in.'}
  Feedback 'Prive-appcatalogus controleren...' 'busy'
  $cat=ReadPrivateCatalog $repo
  New-Item -ItemType Directory $local -Force|Out-Null
  @{repository=$repo}|ConvertTo-Json|Set-Content "$privateConfig.tmp" -Encoding UTF8
  Move-Item "$privateConfig.tmp" $privateConfig -Force
  Feedback ("Catalogus gekoppeld: "+@($cat.apps).Count+" app(s).")
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
 RefreshPrivate
}
function ClearPrivate{
 if(!(RequireAdmin)){return}
 if([Windows.Forms.MessageBox]::Show('De lokale cataloguskoppeling verwijderen? Je GitHub-aanmelding blijft behouden.','Launch Control','YesNo') -eq 'Yes'){
  Remove-Item -LiteralPath $privateConfig -Force -ErrorAction SilentlyContinue
  Feedback 'Cataloguskoppeling verwijderd.';RefreshPrivate
 }
}
function LocalPackagePath($root,$relative){
 [void](SafeRepoPath $relative.Replace('\','/'))
 $full=[IO.Path]::GetFullPath((Join-Path $root $relative))
 $prefix=[IO.Path]::GetFullPath($root).TrimEnd('\')+'\'
 if(!$full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Onveilig pakketpad.'}
 return $full
}
function FindDashboardCatalog{
 $repo='kasparbreetvelt-design/Diverse-Apps-scripts'
 $cat=ReadPrivateCatalog $repo
 if(@($cat.apps|Where-Object {$_.id -eq 'dashboard'}).Count -ne 1){throw 'Dashboard ontbreekt in de centrale appcatalogus.'}
 New-Item -ItemType Directory $local -Force|Out-Null
 @{repository=$repo}|ConvertTo-Json|Set-Content "$privateConfig.tmp" -Encoding UTF8
 Move-Item "$privateConfig.tmp" $privateConfig -Force
 RefreshPrivate
 return $repo
}
function TryPrivateSetup($key){
 if($key -eq 'dashboard' -and !(GitHubConnected)){LoginPrivate;if(!(GitHubConnected)){return 'cancel'}}
 $repo=GetPrivateSource
 if(!$repo -and $key -eq 'dashboard'){Feedback 'Dashboard-appbron zoeken in prive-GitHub...' 'busy';$repo=FindDashboardCatalog;if(!$repo){return 'cancel'}}
 if(!$repo){return 'none'}
 if($definitions[$key].Kind -notin @('application','extension')){return 'none'}
 Feedback 'Prive-appcatalogus ophalen...' 'busy'
 try{$cat=ReadPrivateCatalog $repo}catch{
  if($key -ne 'dashboard' -or $repo -eq 'kasparbreetvelt-design/Diverse-Apps-scripts'){throw}
  $repo=FindDashboardCatalog
  $cat=ReadPrivateCatalog $repo
 }
 $entries=@($cat.apps|Where-Object {$_.id -eq $key})
 if($key -eq 'dashboard' -and $entries.Count -eq 0 -and $repo -ne 'kasparbreetvelt-design/Diverse-Apps-scripts'){
  $repo=FindDashboardCatalog
  $cat=ReadPrivateCatalog $repo
  $entries=@($cat.apps|Where-Object {$_.id -eq $key})
 }
 if($entries.Count -eq 0){if($key -eq 'dashboard'){throw 'Dashboard ontbreekt in gekoppelde appcatalogus. Controleer de appbron bij Koppelingen.'};return 'none'}
 if($entries.Count -ne 1){throw 'Appcatalogus bevat meerdere versies voor dit onderdeel.'}
 $a=$entries[0]
 if(!(ValidRepo ([string]$a.repository)) -or $a.ref -notmatch '^[A-Fa-f0-9]{40}$' -or $a.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or $a.version -notmatch '^[A-Za-z0-9._-]{1,50}$'){throw 'Onvolledige pakketgegevens.'}
 [void](SafeRepoPath ([string]$a.path))
 $fileName=[IO.Path]::GetFileName([string]$a.path)
 if([IO.Path]::GetExtension($fileName) -notin @('.zip','.exe','.msi')){throw 'Alleen ZIP-, EXE- en MSI-pakketten worden ondersteund.'}
 if([Windows.Forms.MessageBox]::Show((@('Pakket ophalen uit prive-GitHub?',$definitions[$key].Name+' '+$a.version,$a.repository,$a.path) -join [Environment]::NewLine),'Launch Control','YesNo') -ne 'Yes'){return 'cancel'}
 $package=Join-Path $local ('packages\'+$key+'\'+$a.version+'-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory $package -Force|Out-Null
 $file=Join-Path $package $fileName
 Feedback ('Pakket downloaden: '+$a.version) 'busy'
 GetGitHubFile $a.repository $a.path $a.ref $file
 if((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $a.sha256){Remove-Item -LiteralPath $file -Force;throw 'SHA256-controle mislukt. Installatie afgebroken.'}
 $root=$package;$installer=$file
 if([IO.Path]::GetExtension($file) -eq '.zip'){
  Feedback 'Pakket gecontroleerd; uitpakken...' 'busy'
  ExtractLCZip (Get-Item -LiteralPath $file) $package
  $root=Join-Path (Join-Path $package 'Uitgepakt') ([IO.Path]::GetFileNameWithoutExtension($fileName))
  $installer=if($a.installer){LocalPackagePath $root ([string]$a.installer)}else{''}
 }
 if($definitions[$key].Kind -eq 'extension'){
  if(!$a.entry){throw 'Extensiemap ontbreekt in catalogus.'}
  $folder=LocalPackagePath $root ([string]$a.entry)
  if(!(Test-Path -LiteralPath (Join-Path $folder 'manifest.json') -PathType Leaf)){throw 'Chrome-manifest ontbreekt.'}
  $cfg[$key].target=$folder
  $chrome=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","$([Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")|Where-Object {Test-Path $_}|Select-Object -First 1
  if($chrome){Start-Process $chrome 'chrome://extensions/'}
  Msg ('Pakket gecontroleerd en uitgepakt. Open chrome://extensions en kies ontwikkelaarsmodus, Uitgepakte extensie laden: '+$folder)
  return 'done'
 }
 if($installer){
  if(!(Test-Path -LiteralPath $installer -PathType Leaf)){throw 'Installer ontbreekt in pakket.'}
  if([IO.Path]::GetExtension($installer) -notin @('.exe','.msi','.ps1','.cmd','.bat')){throw 'Onbekend installatietype.'}
  if([Windows.Forms.MessageBox]::Show(('Download en SHA256-controle gereed. Installatieprogramma nu uitvoeren?'+[Environment]::NewLine+[IO.Path]::GetFileName($installer)),'Launch Control','YesNo') -ne 'Yes'){return 'cancel'}
  Feedback 'Installatieprogramma actief...' 'busy'
  switch([IO.Path]::GetExtension($installer).ToLowerInvariant()){
   '.msi' {$proc=Start-Process msiexec.exe -ArgumentList ('/i "'+$installer+'"') -Wait -PassThru}
   '.ps1' {$proc=Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$installer+'"') -WorkingDirectory (Split-Path $installer) -Wait -PassThru}
   default {$proc=Start-Process -FilePath $installer -WorkingDirectory (Split-Path $installer) -Wait -PassThru}
  }
  if($proc.ExitCode -notin @(0,1641,3010)){throw "Installer exitcode $($proc.ExitCode)"}
 }
 $target=if($a.entry){LocalPackagePath $root ([string]$a.entry)}else{''}
 if(!$target -or !(Test-Path -LiteralPath $target -PathType Leaf)){$target=PickFile 'Selecteer het startbestand van de geinstalleerde app' 'Programma (*.exe;*.cmd;*.bat;*.lnk;*.ps1)|*.exe;*.cmd;*.bat;*.lnk;*.ps1'}
 if(!$target){Feedback 'Pakket opgehaald; startbestand nog niet gekoppeld.' 'busy';return 'cancel'}
 $cfg[$key].target=$target
 return 'done'
}

function SetupModule($key){
 if(!(ValidateTarget $key)){
  $fromPrivate=TryPrivateSetup $key
  if($fromPrivate -eq 'done'){return (ValidateTarget $key)}
  if($fromPrivate -eq 'cancel'){return $false}
   if($key -eq 'dashboard'){throw 'Dashboardpakket niet beschikbaar in prive-GitHub.'}
 }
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
  $m.target=PickFile 'Selecteer het startbestand van de app' 'Programma (*.exe;*.cmd;*.bat;*.lnk;*.ps1)|*.exe;*.cmd;*.bat;*.lnk;*.ps1'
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
  'link' {
  $prompt=if($key -eq 'balie'){'Vul de eigen lokale balie-URL in (HTTP of HTTPS). Geen wachtwoorden.'}else{'Vul je eigen HTTPS-koppeling in. Geen tokens of wachtwoorden.'}
  $m.target=InputText $prompt $m.target
 }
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
  'application' {
  if([IO.Path]::GetExtension($m.target) -eq '.ps1'){
   $script:owned[$key]=Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$m.target+'"') -PassThru
  }else{$script:owned[$key]=Start-Process -FilePath $m.target -PassThru}
 }
 'extension' {if($key -eq 'dashboard'){Msg ('Open chrome://extensions, zet ontwikkelaarsmodus aan en kies Uitgepakte extensie laden. Map: '+$m.target);$chrome=Get-Command chrome.exe -ErrorAction SilentlyContinue;if($chrome){Start-Process $chrome.Source 'chrome://extensions/'}else{foreach($p in @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")){if(Test-Path -LiteralPath $p){Start-Process $p 'chrome://extensions/';break}}}}else{Msg 'Beheer deze extensie in chrome://extensions/'}}
 'link' {Start-Process $m.target}
 }
}
function DisableModule($key){
 if($definitions[$key].Kind -eq 'service'){Stop-Service -Name $cfg[$key].target}
 # External app and browser sessions are not force-terminated.
}
Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
using System.Runtime.InteropServices;
public static class LCShape {
 public static GraphicsPath Round(float x,float y,float w,float h,float r){
  GraphicsPath p=new GraphicsPath();float d=Math.Min(2*r,Math.Min(w,h));
  if(d<=0){p.AddRectangle(new RectangleF(x,y,w,h));return p;}
  p.AddArc(x,y,d,d,180,90);p.AddArc(x+w-d,y,d,d,270,90);p.AddArc(x+w-d,y+h-d,d,d,0,90);p.AddArc(x,y+h-d,d,d,90,90);p.CloseFigure();return p;
 }
 public static void Apply(Control c,int r){if(c.Width<=0||c.Height<=0)return;Region old=c.Region;using(var p=Round(0,0,c.Width,c.Height,r)){c.Region=new Region(p);}if(old!=null)old.Dispose();}
}
public class LCButton : Button {
 public bool GoldOutline{get;set;}
 bool hover;
 public LCButton(){FlatStyle=FlatStyle.Flat;FlatAppearance.BorderSize=0;UseVisualStyleBackColor=false;Cursor=Cursors.Hand;SetStyle(ControlStyles.UserPaint|ControlStyles.AllPaintingInWmPaint|ControlStyles.OptimizedDoubleBuffer|ControlStyles.ResizeRedraw,true);}
 protected override void OnSizeChanged(EventArgs e){base.OnSizeChanged(e);LCShape.Apply(this,7);}
 protected override void OnMouseEnter(EventArgs e){base.OnMouseEnter(e);hover=true;Invalidate();}
 protected override void OnMouseLeave(EventArgs e){base.OnMouseLeave(e);hover=false;Invalidate();}
 protected override void OnGotFocus(EventArgs e){base.OnGotFocus(e);Invalidate();}
 protected override void OnLostFocus(EventArgs e){base.OnLostFocus(e);Invalidate();}
 protected override void OnPaint(PaintEventArgs e){
  if(Width<4||Height<4)return;
  Graphics g=e.Graphics;g.Clear(Parent==null?BackColor:Parent.BackColor);g.SmoothingMode=SmoothingMode.AntiAlias;
  using(var p=LCShape.Round(.75f,.75f,Width-1.5f,Height-1.5f,7)){
   Color fill=Enabled?(hover?ControlPaint.Light(BackColor,.18f):BackColor):Color.FromArgb(74,54,49);
   using(var b=new SolidBrush(fill)){g.FillPath(b,p);}
   if(GoldOutline||Focused){using(var pen=new Pen(Color.FromArgb(232,189,88),1.25f)){g.DrawPath(pen,p);}}
  }
  TextRenderer.DrawText(g,Text,Font,ClientRectangle,Enabled?ForeColor:Color.FromArgb(145,133,117),TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.EndEllipsis);
 }
}
public class LCWindow : Form {
 public LCWindow(){FormBorderStyle=FormBorderStyle.None;SetStyle(ControlStyles.ResizeRedraw,true);}
 protected override void OnPaint(PaintEventArgs e){base.OnPaint(e);if(Width<20||Height<20)return;e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;using(var pen=new Pen(Color.FromArgb(191,153,65),1.5f))using(var p=LCShape.Round(1,1,ClientSize.Width-3,ClientSize.Height-3,WindowState==FormWindowState.Maximized?0:9)){e.Graphics.DrawPath(pen,p);}}
 public void MaxArea(){MaximizedBounds=Screen.FromControl(this).WorkingArea;}
 protected override void OnSizeChanged(EventArgs e){
  base.OnSizeChanged(e);
  Region previous=Region;
  if(WindowState!=FormWindowState.Normal || Width<20 || Height<20){Region=null;}
  else{using(GraphicsPath p=new GraphicsPath()){int w=Width,h=Height,d=18;p.AddArc(0,0,d,d,180,90);p.AddArc(w-d,0,d,d,270,90);p.AddArc(w-d,h-d,d,d,0,90);p.AddArc(0,h-d,d,d,90,90);p.CloseFigure();Region=new Region(p);}}
  if(previous!=null)previous.Dispose();
 }
 protected override void WndProc(ref Message m){
  if(m.Msg==0x84 && WindowState==FormWindowState.Normal){
   base.WndProc(ref m);
   if(m.Result.ToInt32()==1){
    long v=m.LParam.ToInt64();Point p=PointToClient(new Point((short)(v&0xffff),(short)((v>>16)&0xffff)));
    bool l=p.X<6,r=p.X>=ClientSize.Width-6,t=p.Y<6,b=p.Y>=ClientSize.Height-6;
    m.Result=(IntPtr)(l?(t?13:b?16:10):r?(t?14:b?17:11):t?12:b?15:1);
   }return;
  }base.WndProc(ref m);
 }
 [DllImport("user32.dll")] static extern bool ReleaseCapture();
 [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h,int m,IntPtr w,IntPtr l);
 public void Drag(){if(WindowState==FormWindowState.Normal){ReleaseCapture();SendMessage(Handle,0xA1,(IntPtr)2,IntPtr.Zero);}}
}
'@
$f=New-Object LCWindow
$f.Text='Launch Control | '+$version+' TEST';$f.Size=New-Object Drawing.Size(860,665)
$lcIconBase64='AAABAAEAQEAAAAEAIAD6AQAAFgAAAIlQTkcNChoKAAAADUlIRFIAAABAAAAAQAgGAAAAqmlx3gAAAAFzUkdCAK7OHOkAAAAEZ0FNQQAAsY8L/GEFAAAACXBIWXMAAA7DAAAOwwHHb6hkAAABj0lEQVR4Xu2WMW7CQBREcwZXKSMqKg4ALRUFLZE4BB3XQJyCKhIX4AYchFssEECJ2T/fNna0zuwUr5p1pPdYiN/eiyLkzHeAr49hdiiAAigADvAYmUCOCuCNTCBHBfBGJpCjAngjE8hRAbyRCeSoAN7IBHJUAG9kAjkqgDcygRwVwBuZQI4K4I1MIMcOA4zC/rAIp8PnnWlYmecqmIzDsfR3yuyXxjM1QI79CVAh/uC4HtjPV4Ac+xFgOf31nA9fAFN+HraT+OxsPWcLMAjb3dO134yMc+1BjmkDRJ9+w9+NBiDHpAFWm/Kn/+r1rgNyTBjg+bz9ve8K5NijAH93/a8gRwXwxma0DZDdVyD+F/jqa24dkGPCAPF/gdNuHGbGuS5AjkkDmO//Wb0IXYhugfPs9ew/ehXGlCWM12EHwgA37JsQQxvgRsVtaPH7gBw7DNBvkKMCeCMTyFEBvJEJ5KgA3sgEclQAb2QCOSqANzKBHBXAG5lAjgrgjUwgRwWwxhxQAAVQgJ8AOZN5gCKcAbSCsdzvs0BaAAAAAElFTkSuQmCC'
$iconStream=New-Object IO.MemoryStream(,[Convert]::FromBase64String($lcIconBase64))
$lcIcon=New-Object Drawing.Icon($iconStream)
$f.Icon=$lcIcon;$f.ShowIcon=$true;$f.ShowInTaskbar=$true
$f.MinimumSize=New-Object Drawing.Size(860,665);$f.StartPosition='CenterScreen';$f.BackColor=$bg;$f.ForeColor=$white
$f.Font=New-Object Drawing.Font('Segoe UI',10)
function Label($parent,$text,$x,$y,$w,$h,$size=10){
 $l=New-Object Windows.Forms.Label;$l.Text=$text;$l.SetBounds($x,$y,$w,$h)
 $l.ForeColor=$gold;$l.Font=New-Object Drawing.Font('Segoe UI',$size);$parent.Controls.Add($l);return $l
}
function Button($parent,$text,$x,$y,$w,$h,$action){
 $b=New-Object LCButton;$b.Text=$text;$b.SetBounds($x,$y,$w,$h)
 $b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=0;$b.UseVisualStyleBackColor=$false;$b.BackColor=$red;$b.ForeColor=$white;$b.Add_Click($action);$parent.Controls.Add($b);return $b
}
$header=New-Object Windows.Forms.Panel
$header.SetBounds(4,4,($f.ClientSize.Width-8),139)
$header.Anchor='Top,Left,Right';$header.BackColor=[Drawing.ColorTranslator]::FromHtml('#1E1919')
$f.Controls.Add($header)
[void](Label $header 'KT  /  LAUNCH CONTROL' 22 8 500 20 9)
$headerTitle=Label $header 'Launch Control' 20 27 500 38 23
$headerTitle.ForeColor=$white
[void](Label $header ('V'+$version+' TEST | Lokale configuratie') 23 66 580 20 10)
$updateInfo='Updatecontrole: '+$env:LC_UPDATE_STATUS
[void](Label $header $updateInfo 23 85 580 17 9)
$refreshTop=Button $header 'Vernieuwen' ($header.ClientSize.Width-158) 29 136 34 {
 try{
  Refresh
  if($script:pageId -eq 'services'){RefreshBg}
  if($script:pageId -eq 'files'){RefreshFolders}
  Feedback 'Overzicht vernieuwd.'
 }catch{Feedback $_.Exception.Message 'error'}
}
$refreshTop.Anchor='Top,Right';$refreshTop.GoldOutline=$true;$refreshTop.Invalidate()
$refreshTop.Top=49
function ToggleMax{
 if($f.WindowState -eq 'Maximized'){$f.WindowState='Normal'}
 else{$f.MaxArea();$f.WindowState='Maximized'}
}
$chromeMin=Button $header ([string][char]0x2212) 0 5 35 32 {$f.Hide()}
$chromeMax=Button $header ([string][char]0x25A1) 0 5 35 32 {ToggleMax}
$chromeClose=Button $header ([string][char]0x2715) 0 5 35 32 {$f.Hide()}
$chromeMin.AccessibleName='Minimaliseren naar systeemvak'
$chromeMax.AccessibleName='Maximaliseren of herstellen'
$chromeClose.AccessibleName='Sluiten naar systeemvak'
foreach($b in @($chromeMin,$chromeMax,$chromeClose)){
 $b.Anchor='Top,Right';$b.BackColor=$header.BackColor;$b.ForeColor=$gold
 $b.Font=New-Object Drawing.Font('Segoe UI',12)
 $b.FlatAppearance.MouseOverBackColor=[Drawing.ColorTranslator]::FromHtml('#59472D')
 $b.Cursor=[Windows.Forms.Cursors]::Hand
}
$chromeClose.FlatAppearance.MouseOverBackColor=$red
function LayoutChrome{
 $w=$header.ClientSize.Width
 $chromeMin.SetBounds(($w-120),5,35,32)
 $chromeMax.SetBounds(($w-82),5,35,32)
 $chromeClose.SetBounds(($w-44),5,35,32)
 $refreshTop.SetBounds(($w-158),49,136,34)
 $chromeMax.Text=if($f.WindowState -eq 'Maximized'){[string][char]0x2750}else{[string][char]0x25A1}
}
$header.Add_Resize({LayoutChrome})
$f.Add_SizeChanged({LayoutChrome})
$drag={param($sender,$event)if($event.Button -eq 'Left'){$f.Drag()}}
$header.Add_MouseDown($drag)
$header.Add_DoubleClick({ToggleMax})
foreach($l in $header.Controls){if($l -is [Windows.Forms.Label]){$l.Add_MouseDown($drag);$l.Add_DoubleClick({ToggleMax})}}
LayoutChrome
$feedback=Label $f 'Gereed - kies een onderdeel.' 23 540 790 48 10
$feedback.ForeColor=$white;$feedback.Anchor='Bottom,Left,Right'
function Feedback($message,$kind='ready'){
 $feedback.Text=(Get-Date -Format 'HH:mm:ss')+' | '+$message
 $feedback.ForeColor=switch($kind){'error'{[Drawing.ColorTranslator]::FromHtml('#FF967D')};'busy'{$gold};default{[Drawing.ColorTranslator]::FromHtml('#83D6A4')}}
 $feedback.Refresh()
}

Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
public class LCSwitch : CheckBox {
 public LCSwitch(){AutoCheck=false;AutoSize=false;Cursor=Cursors.Hand;SetStyle(ControlStyles.UserPaint|ControlStyles.AllPaintingInWmPaint|ControlStyles.OptimizedDoubleBuffer,true);}
 protected override void OnPaint(PaintEventArgs e){
  e.Graphics.Clear(Parent.BackColor);e.Graphics.SmoothingMode=SmoothingMode.AntiAlias;
  int y=(Height-22)/2;Color track=Checked?Color.FromArgb(232,189,88):Color.FromArgb(94,71,63);
  using(var b=new SolidBrush(track)){e.Graphics.FillEllipse(b,1,y,22,22);e.Graphics.FillRectangle(b,12,y,20,22);e.Graphics.FillEllipse(b,21,y,22,22);}
  using(var b=new SolidBrush(Checked?Color.FromArgb(24,18,18):Color.FromArgb(232,189,88))){e.Graphics.FillEllipse(b,Checked?23:3,y+3,16,16);}
  TextRenderer.DrawText(e.Graphics,Text,Font,new Rectangle(50,0,Math.Max(1,Width-50),Height),ForeColor,TextFormatFlags.VerticalCenter|TextFormatFlags.Left);
  if(Focused){using(var pen=new Pen(Color.FromArgb(232,189,88),1)){e.Graphics.DrawRectangle(pen,0,0,Width-1,Height-1);}}
 }
}
'@
function SwitchButton($parent,$text,$x,$y,$w,$h,$action){
 $b=New-Object LCSwitch;$b.Text=$text;$b.SetBounds($x,$y,$w,$h);$b.ForeColor=$white;$b.BackColor=$panel;$b.Add_Click($action);$parent.Controls.Add($b);return $b
}
$pages=[ordered]@{}
$nav=@{}
$iNav=0
foreach($id in @('apps','services','links','files','admin')){
 $page=New-Object Windows.Forms.Panel
 $page.SetBounds(20,141,795,383);$page.Anchor='Top,Bottom,Left,Right';$page.AutoScroll=$true;$page.BackColor=$bg;$page.Visible=$false
 $f.Controls.Add($page);$pages[$id]=$page
 $name=switch($id){'apps'{'Launch Control'};'services'{'Achtergrondservices'};'links'{'Koppelingen'};'files'{'WP-bestanden'};'admin'{'Beheer'}}
 $btn=Button $header $name (20+195*$iNav) 105 185 30 {param($sender,$event)ShowPage ([string]$sender.Tag)}
 $btn.Tag=$id;$nav[$id]=$btn;$iNav++
}
function LayoutTopMenu{
 $gap=8;$left=20;$keys=@($pages.Keys|Where-Object {$_ -ne 'admin' -or $script:adminAllowed})
 $width=[int][Math]::Floor(($header.ClientSize.Width-40-($keys.Count-1)*$gap)/$keys.Count)
 $nav['admin'].Visible=$script:adminAllowed
 $i=0
 foreach($k in $keys){$nav[$k].SetBounds(($left+$i*($width+$gap)),105,$width,30);$i++}
}
$header.Add_Resize({LayoutTopMenu})
LayoutTopMenu
$script:pageId='apps'
function ShowPage($id){
 if($id -eq 'admin' -and !(RequireAdmin)){return}
 $script:pageId=$id
 foreach($k in $pages.Keys){$pages[$k].Visible=($k -eq $id);$nav[$k].BackColor=if($k -eq $id){$gold}else{[Drawing.ColorTranslator]::FromHtml('#59472D')};$nav[$k].ForeColor=if($k -eq $id){$bg}else{$white}}
 if($id -eq 'services'){RefreshBg}
 if($id -eq 'files'){RefreshFolders}
 if($id -eq 'links'){RefreshPrivate}
}
function ChooseFolder($description){
 $d=New-Object Windows.Forms.FolderBrowserDialog;$d.Description=$description
 try{if($d.ShowDialog() -eq 'OK'){return $d.SelectedPath}}finally{$d.Dispose()}
 return ''
}
$folderFile=Join-Path $local 'folders.json'
$folders=[ordered]@{work='';install='';logs='';archive=''}
if(Test-Path $folderFile){try{$o=Get-Content $folderFile -Raw|ConvertFrom-Json;foreach($p in $o.PSObject.Properties){if($folders.Contains($p.Name)){$folders[$p.Name]=$p.Value}}}catch{}}
function SaveFolders{
 New-Item -ItemType Directory $local -Force|Out-Null
 $folders|ConvertTo-Json|Set-Content "$folderFile.tmp" -Encoding UTF8
 Move-Item "$folderFile.tmp" $folderFile -Force
}
$folderLabels=@{}
$names=[ordered]@{work='Werkplaatsbestanden';install='Installatiebestanden';logs='Logboeken en herstel';archive='Archief'}
[void](Label $pages.files 'Kies de mappen van deze pc. Er worden geen bestanden gekopieerd.' 12 4 745 30 10)
$idx=0
foreach($key in $names.Keys){
 $y=40+82*$idx
 [void](Label $pages.files $names[$key] 12 $y 400 26 13)
 $folderLabels[$key]=Label $pages.files '' 12 ($y+28) 490 40 9
 $pick=Button $pages.files 'Map kiezen' 510 ($y+20) 112 32 {param($sender,$event)$k=[string]$sender.Tag;$path=ChooseFolder $names[$k];if($path){$folders[$k]=$path;SaveFolders;RefreshFolders;Feedback 'Map opgeslagen.'}}
 $pick.Tag=$key
 $openFolder=Button $pages.files 'Openen' 630 ($y+20) 112 32 {param($sender,$event)$path=$folders[[string]$sender.Tag];if($path -and (Test-Path -LiteralPath $path -PathType Container)){Start-Process explorer.exe -ArgumentList ('"'+$path+'"')}else{Msg 'Kies eerst een beschikbare map.'}}
 $openFolder.Tag=$key;$idx++
}
function RefreshFolders{foreach($key in $folders.Keys){$folderLabels[$key].Text=if($folders[$key]){$folders[$key]}else{'Nog niet ingesteld'}}}
$sp=$pages.services
$bgMode=Label $sp 'Achtergrondservices' 12 4 740 30 14
$zipSw=SwitchButton $sp 'ZIP uitpakken' 12 42 345 32 {ToggleBg 'zipEnabled'}
$capsSw=SwitchButton $sp 'Caps Lock-helper' 380 42 350 32 {ToggleBg 'capsEnabled'}
$bgInfo=Label $sp '' 12 80 742 125 10
$bgInfo.ForeColor=$white
[void](Button $sp 'ZIP-inbox' 12 211 135 30 {OpenBgFolder 'watchFolder'})
[void](Button $sp 'ZIP-archief' 157 211 135 30 {OpenBgFolder 'archiveFolder'})
[void](Button $sp 'Logboek' 302 211 135 30 {OpenBgLog})
[void](Button $sp 'Vernieuwen' 447 211 135 30 {RefreshBg})
[void](Button $sp 'Herstart worker' 592 211 150 30 {RestartBg})
[void](Button $sp 'ZIP-map instellen' 12 250 190 30 {SetBgFolder})
[void](Button $sp 'Bestaande worker koppelen' 214 250 248 30 {LinkLegacy})
$autoSw=SwitchButton $sp 'Starten met Windows' 474 250 270 30 {ToggleBgStartup}
$script:logView=$false
function GetBgView{
 $v=ReadBg
 if($v.legacyFolder){$conf=Get-Content (Join-Path $v.legacyFolder 'settings.json') -Raw|ConvertFrom-Json;return @{local=$v;config=$conf;status=(ReadBgStatus (Join-Path $v.legacyFolder 'status.json'));legacy=$true}}
 return @{local=$v;config=$v;status=(ReadBgStatus $bgStatusFile);legacy=$false}
}
function EnsureWorker{
 $v=ReadBg
 if($v.legacyFolder -or (!$v.zipEnabled -and !$v.capsEnabled)){return}
 if(BgAlive (ReadBgStatus $bgStatusFile)){return}
 if(LegacyRunning){throw 'Bestaande Multitool-worker actief. Koppel die eerst.'}
 Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$script:appPath+'" -Worker') -WindowStyle Hidden
}
function SetBgFolder{
 try{
  $v=ReadBg
  if($v.legacyFolder){Msg 'De gekoppelde worker gebruikt zijn bestaande mappen. Deze worden niet gewijzigd.';return}
  if($v.zipEnabled){Msg 'Schakel ZIP uitpakken eerst uit.';return}
  $folder=ChooseFolder 'Kies een lege, aparte ZIP-inbox. ZIPs worden na uitpakken verplaatst naar ZIP-archief.'
  if(!$folder){return}
  if(@(Get-ChildItem -LiteralPath $folder -Force).Count){throw 'Kies een lege map voor de eigen ZIP-helper.'}
  $v.watchFolder=$folder;SaveBg $v;Feedback 'ZIP-inbox opgeslagen.';RefreshBg
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
}
function LinkLegacy{
 try{
  $v=ReadBg
  if($v.legacyFolder){
   if([Windows.Forms.MessageBox]::Show('Koppeling verwijderen? De bestaande worker blijft ongewijzigd.','Launch Control','YesNo') -eq 'Yes'){$v.legacyFolder='';SaveBg $v}
  }else{
   if($v.zipEnabled -or $v.capsEnabled -or (BgAlive (ReadBgStatus $bgStatusFile))){throw 'Schakel eigen helpers eerst uit en wacht tot de worker gestopt is.'}
   $path=ChooseFolder 'Kies de lokale installatiemap van de bestaande Multitool.'
   if(!$path){return}
   $conf=Get-Content (Join-Path $path 'settings.json') -Raw|ConvertFrom-Json
   if(!(Test-Path (Join-Path $path 'Multitool.ps1')) -or $null -eq $conf.PSObject.Properties['zipEnabled'] -or $null -eq $conf.PSObject.Properties['capsEnabled']){throw 'Geen compatibele worker gevonden.'}
   if([Windows.Forms.MessageBox]::Show('Bestaande worker koppelen? Je kunt daarna zijn instellingen vanuit Launch Control wijzigen.','Launch Control','YesNo') -ne 'Yes'){return}
   $v.legacyFolder=$path;SaveBg $v
  }
  Feedback 'Worker-koppeling opgeslagen.';RefreshBg
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
}
function ToggleBg($key){
 try{
  $view=GetBgView;$v=$view.local;$conf=$view.config
  if($view.legacy){
   $path=Join-Path $v.legacyFolder 'settings.json'
   $conf.$key=!([bool]$conf.$key)
   Copy-Item $path "$path.lc.bak" -Force
   $conf|ConvertTo-Json -Depth 8|Set-Content "$path.lc.tmp" -Encoding UTF8;Move-Item "$path.lc.tmp" $path -Force
   if($conf.$key -and !(BgAlive $view.status)){Start-Process powershell.exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+(Join-Path $v.legacyFolder 'Multitool.ps1')+'" -Background') -WindowStyle Hidden}
  }else{
   if(!$v[$key] -and (LegacyRunning)){throw 'Er draait al een bestaande worker. Koppel die eerst.'}
   if($key -eq 'zipEnabled' -and !$v[$key] -and !$v.watchFolder){SetBgFolder;$v=ReadBg;if(!$v.watchFolder){return}}
   $v[$key]=!([bool]$v[$key]);SaveBg $v;EnsureWorker
  }
  Feedback 'Instelling opgeslagen; live-status wordt gecontroleerd.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
 RefreshBg
}
function OpenBgFolder($key){
 try{
  $view=GetBgView
  $path=if($view.legacy){$view.config.$key}elseif($key -eq 'archiveFolder' -and $view.config.watchFolder){Join-Path $view.config.watchFolder 'ZIP-archief'}else{$view.config.watchFolder}
  if(!$path -or !(Test-Path -LiteralPath $path)){throw 'Map is nog niet beschikbaar.'}
  Start-Process explorer.exe -ArgumentList ('"'+$path+'"')
 }catch{Msg $_.Exception.Message}
}
function OpenBgLog{
 try{$v=ReadBg;$path=if($v.legacyFolder){Join-Path $v.legacyFolder 'multitool.log'}else{$bgLogFile};if(!(Test-Path -LiteralPath $path)){throw 'Nog geen logboek.'};$script:logView=$true;$bgInfo.Text=(Get-Content -LiteralPath $path -Tail 6) -join [Environment]::NewLine;Feedback 'Laatste logregels weergegeven. Vernieuwen toont de status.'}catch{Msg $_.Exception.Message}
}
function ToggleBgStartup{
 try{
  $v=ReadBg;if($v.legacyFolder){Msg 'Windows-autostart van de gekoppelde worker blijft ongewijzigd.';return}
  $shortcut=Join-Path ([Environment]::GetFolderPath('Startup')) 'Launch Control TEST.lnk'
  if(Test-Path -LiteralPath $shortcut){Remove-Item -LiteralPath $shortcut;$v.autoStart=$false}
  else{
   $launcher=Join-Path $local 'Launcher\Start.ps1'
   if(!(Test-Path -LiteralPath $launcher)){throw 'Installeer Launch Control eerst via de installer.'}
   $lnk=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
   $lnk.TargetPath=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
   $lnk.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$launcher+'" -Channel test'
   $lnk.Save();$v.autoStart=$true
  }
  SaveBg $v;Feedback 'Windows-autostart bijgewerkt.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
 RefreshBg
}
function RestartBg{
 try{
  $view=GetBgView
  if($view.legacy){throw 'Herstart van een gekoppelde worker blijft voorlopig in de bestaande installatie.'}
  $v=$view.local
  if(!(BgAlive $view.status)){EnsureWorker;Feedback 'Startopdracht gegeven.';return}
  $off=$v.Clone();$off.zipEnabled=$false;$off.capsEnabled=$false;SaveBg $off
  try{
   $until=(Get-Date).AddSeconds(6)
   while((Get-Process -Id $view.status.pid -ErrorAction SilentlyContinue) -and (Get-Date) -lt $until){Start-Sleep -Milliseconds 250}
  }finally{SaveBg $v}
  EnsureWorker;Feedback 'Herstart aangevraagd.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
 RefreshBg
}
function RefreshBg([switch]$Timer){
 try{
  $view=GetBgView;$live=BgAlive $view.status;$conf=$view.config;$st=$view.status
  $bgMode.Text=$(if($view.legacy){'Gekoppelde worker'}else{'Eigen Launch Control-worker'})+' | '+$(if($live){'ACTIEF'}else{'NIET ACTIEF'})
  $zipSw.Checked=[bool]$conf.zipEnabled;$zipSw.Invalidate()
  $capsSw.Checked=[bool]$conf.capsEnabled;$capsSw.Invalidate()
  $autoSw.Checked=if($view.legacy){[bool]$conf.autoStart}else{Test-Path (Join-Path ([Environment]::GetFolderPath('Startup')) 'Launch Control TEST.lnk')}
  $autoSw.Invalidate()
  if(!$Timer){$script:logView=$false}
  if(!$script:logView){
   $bgInfo.Text=@("ZIP-inbox: $($conf.watchFolder)","Laatste controle: $($st.lastZipCheck)","Laatste archief: $($st.lastZipArchived) $($st.lastZipName)","Laatste actie: $($st.lastZipAction)","Wachtend: $($st.pending) | Fout: $($st.lastError)") -join [Environment]::NewLine
  }
 }catch{$bgMode.Text='Status niet beschikbaar';$bgInfo.Text=$_.Exception.Message}
}

$privatePanel=New-Object Windows.Forms.Panel
$privatePanel.SetBounds(5,278,765,105);$privatePanel.BackColor=$panel;$pages.links.Controls.Add($privatePanel)
[void](Label $privatePanel 'Prive-GitHub | appcatalogus' 12 7 725 26 14)
$privateState=Label $privatePanel '' 12 34 725 24 9
[void](Button $privatePanel 'GitHub aanmelden' 12 65 175 30 {LoginPrivate})
[void](Button $privatePanel 'Status controleren' 196 65 175 30 {RefreshPrivate;UpdateAdminRole})
[void](Button $privatePanel 'Verbetering voorstellen' 380 65 175 30 {NewImprovement})
[void](Button $privatePanel 'Mijn naam instellen' 564 65 187 30 {
 try{
  $profileFile=Join-Path $local 'change-archive.json'
  $profile=if(Test-Path -LiteralPath $profileFile){Get-Content -LiteralPath $profileFile -Raw -Encoding UTF8|ConvertFrom-Json}else{[pscustomobject]@{enabled=$true;repository=$adminRepo}}
  $name=(InputText 'Dezelfde naam of initialen als bij Snelle teksten; dit geeft geen beheerrechten.' ([string]$profile.profileName)).Trim()
  if(!$name){return}
  if($name -notmatch "^[\p{L}\p{M}][\p{L}\p{M} .'-]{0,59}$"){throw 'Gebruik een naam of initialen.'}
  $profile|Add-Member -NotePropertyName profileName -NotePropertyValue $name -Force
  New-Item -ItemType Directory -Path $local -Force|Out-Null
  $profile|ConvertTo-Json -Depth 4|Set-Content -LiteralPath ($profileFile+'.tmp') -Encoding UTF8
  Move-Item -LiteralPath ($profileFile+'.tmp') -Destination $profileFile -Force
  Feedback 'Naam opgeslagen voor registratie, zonder beheerrechten.'
 }catch{Feedback $_.Exception.Message 'error';Msg $_.Exception.Message}
})
$adminPanel=New-Object Windows.Forms.Panel
$adminPanel.SetBounds(5,5,765,240);$adminPanel.BackColor=$panel;$pages.admin.Controls.Add($adminPanel)
[void](Label $adminPanel 'Beheer | geautoriseerd GitHub-account' 12 10 725 28 15)
[void](Label $adminPanel 'Centraal archief en beoordeling - uitsluitend voor beheerders.' 12 44 725 28 10)
[void](Button $adminPanel 'Wijzigingenregister' 12 82 230 36 {OpenAdminArchive})
[void](Button $adminPanel 'Appbron instellen' 255 82 230 36 {ConfigurePrivate})
[void](Button $adminPanel 'Bron ontkoppelen' 498 82 230 36 {ClearPrivate})
[void](Button $adminPanel 'Lokale voorstellen' 12 130 230 36 {if(RequireAdmin){$p=Join-Path $local 'LocalChanges\proposals';if(Test-Path -LiteralPath $p){Start-Process explorer.exe -ArgumentList ('"'+$p+'"')}else{Msg 'Nog geen lokale voorstellen.'}}})
[void](Button $adminPanel 'Officiele versies' 255 130 230 36 {if(RequireAdmin){Start-Process ('https://github.com/'+$adminOwner+'/Launch-Control')}})
[void](Label $adminPanel 'Publiceren en goedkeuren gebeurt in GitHub; geen automatische samenvoeging.' 12 182 725 30 9)
function RefreshPrivate{
 $repo=GetPrivateSource
 $state=if(!(FindGh)){'GitHub CLI nog niet geinstalleerd'}elseif($VisualTest){'GitHub CLI beschikbaar'}elseif(GitHubConnected){'Aangemeld bij GitHub'}else{'Niet aangemeld'}
 $privateState.Text=$state+' | '+$(if($repo){$repo}else{'Geen prive-appcatalogus gekoppeld'})
}
RefreshPrivate
$cards=@{}
function Refresh{
 foreach($key in $definitions.Keys){
  $c=$cards[$key];if(!$c){continue}
  $c.state.Text=Status $key
  $c.toggle.Text=if($cfg[$key].enabled){'AAN'}else{'UIT'}
  $c.toggle.Checked=[bool]$cfg[$key].enabled;$c.toggle.Invalidate()
  $c.toggle.ForeColor=$white
  $c.open.Enabled=($key -eq 'dashboard' -or ($cfg[$key].enabled -and (ValidateTarget $key)))
 }
}
$indexes=@{apps=0;links=0;services=0}
foreach($key in $definitions.Keys){
 $p=New-Object Windows.Forms.Panel;$p.BackColor=$panel
 $group=if($key -eq 'service'){'services'}elseif($key -in @('github','chatgpt','balie')){'links'}else{'apps'}
 $i=$indexes[$group];$indexes[$group]++
 $offset=if($group -eq 'services'){296}else{0}
 $p.SetBounds((5+($i%2)*390),($offset+[Math]::Floor($i/2)*139),375,126);$pages[$group].Controls.Add($p)
 [void](Label $p $definitions[$key].Name 12 8 350 26 15)
 $state=Label $p '' 12 39 350 38 9
 $toggle=SwitchButton $p 'UIT' 12 82 90 30 {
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
   if($k -eq 'dashboard'){
    if(!(ValidateTarget $k)){if(!(SetupModule $k)){Feedback 'Dashboard - installatie niet afgerond.' 'busy';Refresh;return}}
    $cfg[$k].enabled=$true;Save
   }
   StartModule $k
   if($definitions[$k].Kind -eq 'extension'){Feedback "$name - handmatige actie in Chrome." 'busy'}
   elseif($definitions[$k].Kind -eq 'link'){Feedback "$name - browser geopend; aanmelding niet gecontroleerd."}
   else{Feedback "$name - startopdracht uitgevoerd. $(Status $k)"}
  }catch{Feedback "$name - fout: $($_.Exception.Message)" 'error';Msg $_.Exception.Message}
  Refresh
 }
 $open.Tag=$key
 if($key -eq 'dashboard'){$open.Text='Installeren / openen'}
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
 $cards[$key]=@{state=$state;toggle=$toggle;open=$open;panel=$p;group=$group};[LCShape]::Apply($p,9)
}
function LayoutAppCards{
 if($script:layoutBusy){return}
 $script:layoutBusy=$true
 try{
  $appPage=$pages.apps;$appPage.AutoScroll=$false
  $cols=[Math]::Max(1,[Math]::Min(3,[int][Math]::Floor(($appPage.ClientSize.Width-10)/390)))
  $items=@($definitions.Keys|Where-Object {$cards[$_].group -eq 'apps'})
  $need=[int][Math]::Ceiling($items.Count/$cols)*139
  if($need -gt $appPage.ClientSize.Height){$appPage.AutoScroll=$true;$cols=[Math]::Max(1,[Math]::Min(3,[int][Math]::Floor(($appPage.ClientSize.Width-27)/390)))}
  $i=0
  foreach($key in $items){$c=$cards[$key].panel;$pos=$appPage.AutoScrollPosition;$c.Location=New-Object Drawing.Point([int](5+($i%$cols)*390+$pos.X),[int]([Math]::Floor($i/$cols)*139+$pos.Y));$i++}
  foreach($id in @('services','links','files','admin')){
   $page=$pages[$id];$needW=0;$needH=0
   foreach($c in $page.Controls){$needW=[Math]::Max($needW,$c.Right-$page.AutoScrollPosition.X+5);$needH=[Math]::Max($needH,$c.Bottom-$page.AutoScrollPosition.Y+5)}
   $page.AutoScroll=($needW -gt $page.ClientSize.Width -or $needH -gt $page.ClientSize.Height)
  }
 }finally{$script:layoutBusy=$false}
}
function FitLC{
 if($f.WindowState -ne 'Normal'){return}
 $area=[Windows.Forms.Screen]::FromControl($f).WorkingArea
 $w=[Math]::Min(1280,$area.Width-24)
 $cols=[Math]::Max(1,[Math]::Min(3,[int][Math]::Floor(($w-75)/390)))
 $h=[Math]::Min($area.Height-24,[Math]::Max(720,([Math]::Ceiling($indexes.apps/$cols)*139+300)))
 $f.MinimumSize=New-Object Drawing.Size([Math]::Min(860,$w),[Math]::Min(665,$h))
 $f.Size=New-Object Drawing.Size([int]$w,[int]$h)
 $f.Location=New-Object Drawing.Point([int]($area.X+($area.Width-$w)/2),[int]($area.Y+($area.Height-$h)/2))
 LayoutAppCards
}
$pages.apps.Add_Resize({LayoutAppCards})
Refresh
UpdateAdminRole
ShowPage 'apps'
FitLC
if($VisualTest){$f.Show();[Windows.Forms.Application]::DoEvents();foreach($page in @($pages.Keys|Where-Object {$_ -ne 'admin'})){$nav[$page].PerformClick();[Windows.Forms.Application]::DoEvents();if($script:pageId -ne $page -or !$pages[$page].Visible -or $nav[$page].Parent -ne $header){throw "Menutest mislukt: $page"}};if(!(ValidRepo 'sample/private-apps') -or (ValidRepo '../apps')){throw 'Repo validatie mislukt'}
if((SafeRepoPath 'dir/test file.zip') -ne 'dir/test%20file.zip'){throw 'Pad encoding mislukt'}
$rejected=$false;try{[void](SafeRepoPath '../bad.zip')}catch{$rejected=$true}
if(!$rejected){throw 'Padcontrole mislukt'}
$nav['links'].PerformClick();if(!$privatePanel.Visible){throw 'Prive appbron niet zichtbaar'}
if($nav['admin'].Visible -or $pages.admin.Visible -or $script:adminAllowed){throw 'Medewerker ziet beheer'}
$testDetails=[pscustomobject]@{private=$true;permissions=[pscustomobject]@{admin=$true};full_name=$adminRepo}
if(!(TestAdminGrant $adminOwner $testDetails) -or (TestAdminGrant 'employee' $testDetails)){throw 'Rolcontrole mislukt'}
$testDetails.permissions.admin=$false
if(TestAdminGrant $adminOwner $testDetails){throw 'Beheer zonder rechten'}
$testDetails.permissions.admin=$true;$testDetails.private=$false
if(TestAdminGrant $adminOwner $testDetails){throw 'Publiek archief als beheerbron'}
Write-Output 'ROLE_TEST_OK'
$nav['apps'].PerformClick();$refreshTop.PerformClick();
if(!$cards['dashboard'].open.Enabled){throw 'Dashboard installatieknop niet beschikbaar'}
if($f.FormBorderStyle -ne 'None'){throw 'Eigen titelbalk ontbreekt'}
if(!$refreshTop.GoldOutline){throw 'Gouden knoprand ontbreekt'}
LayoutAppCards;[Windows.Forms.Application]::DoEvents();Write-Output ('SCROLL_APPS V='+$pages.apps.VerticalScroll.Visible+' H='+$pages.apps.HorizontalScroll.Visible+' size='+$f.Size+' page='+$pages.apps.ClientSize)
foreach($b in @($chromeMin,$chromeMax,$chromeClose)){if(!$b.Visible -or $b.Right -gt $header.ClientSize.Width -or $b.Left -lt 0){throw 'Vensterknop niet zichtbaar'}}
$chromeMax.PerformClick();[Windows.Forms.Application]::DoEvents()
if($f.WindowState -ne 'Maximized'){throw 'Maximaliseren mislukt'}
$chromeMax.PerformClick();[Windows.Forms.Application]::DoEvents()
if($f.WindowState -ne 'Normal'){throw 'Herstellen mislukt'}
$chromeMin.PerformClick();if($f.Visible){throw 'Minimaliseren mislukt'}
$f.Show();[Windows.Forms.Application]::DoEvents()
$chromeClose.PerformClick();if($f.Visible){throw 'Sluiten naar systeemvak mislukt'}
$f.Close();$f.Dispose();Write-Output "UI_TEST_OK";return}
$uiMutex=New-Object Threading.Mutex($false,'Local\LaunchControl-Public-UI')
$uiLock=$false
try{$uiLock=$uiMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$uiLock=$true}
if(!$uiLock){
 try{$event=[Threading.EventWaitHandle]::OpenExisting('Local\LaunchControl-Public-Show');[void]$event.Set();$event.Dispose();if($env:LC_READY_FILE){[IO.File]::WriteAllText($env:LC_READY_FILE,'bestaande instantie')}}catch{}
 $uiMutex.Dispose();$f.Dispose();return
}
$uiSignal=New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::AutoReset,'Local\LaunchControl-Public-Show')
$script:quit=$false
$tray=New-Object Windows.Forms.NotifyIcon
$tray.Icon=$lcIcon;$tray.Text='Launch Control TEST'
$menu=New-Object Windows.Forms.ContextMenuStrip
function ShowLC{
 UpdateAdminRole
 $f.Show();if($f.WindowState -eq 'Minimized'){$f.WindowState='Normal'};FitLC;$f.TopMost=$true;$f.Activate();$f.TopMost=$false
}
[void]$menu.Items.Add('Launch Control openen',$null,{ShowLC})
[void]$menu.Items.Add('Afsluiten',$null,{$script:quit=$true;$f.Close()})
$menu.BackColor=$bg;$menu.ForeColor=$gold;$menu.ShowImageMargin=$false;foreach($item in $menu.Items){$item.BackColor=$bg;$item.ForeColor=$gold}
$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({ShowLC})
$f.Add_FormClosing({param($sender,$event)if(!$script:quit -and $event.CloseReason -eq 'UserClosing'){$event.Cancel=$true;$f.Hide();$tray.ShowBalloonTip(2000,'Launch Control','Launch Control blijft actief in het systeemvak.','Info')}})
$f.Add_Shown({
 ShowLC
 Feedback "Launch Control $version - gereed."
 try{EnsureWorker}catch{Feedback $_.Exception.Message 'error'}
 if($env:LC_READY_FILE){try{[IO.File]::WriteAllText($env:LC_READY_FILE,$version)}catch{}}
 $tray.ShowBalloonTip(2000,'Launch Control','Gereed - programma is geopend.','Info')
})
$timer=New-Object Windows.Forms.Timer;$timer.Interval=5000;$timer.Add_Tick({Refresh;if($script:pageId -eq 'services'){RefreshBg -Timer};if($uiSignal.WaitOne(0)){ShowLC}});$timer.Start()
try{$tray.Visible=$true;[Windows.Forms.Application]::Run($f)}finally{$timer.Dispose();$tray.Visible=$false;$tray.Dispose();$menu.Dispose();$f.Dispose();$lcIcon.Dispose();$iconStream.Dispose();$uiSignal.Dispose();$uiMutex.ReleaseMutex();$uiMutex.Dispose()}