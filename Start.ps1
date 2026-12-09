param([ValidateSet('stable','test')][string]$Channel='stable',[switch]$NoUpdate,[switch]$SelfTest,[switch]$ArchiveSelfTest,[switch]$ArchiveProfile)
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

# Only the versioned launcher source is archived; never settings, logs or user files.
$archiveRoot=Join-Path $local 'LocalChanges'
$archiveConfig=Join-Path $local 'change-archive.json'
$utf8=New-Object System.Text.UTF8Encoding($false)
function ArchiveNote($message){LogStart ('LocalChanges: '+$message)}
function FindArchiveCommand($name){
 $c=Get-Command $name -CommandType Application -ErrorAction SilentlyContinue|Select-Object -First 1
 if($c){return $c.Source}
 if($name -eq 'gh.exe'){foreach($p in @("$env:ProgramFiles\GitHub CLI\gh.exe","$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")){if(Test-Path -LiteralPath $p){return $p}}}
 return ''
}
function InvokeArchiveTool($exe,$arguments,$dir,$timeout=10000){
 $si=New-Object Diagnostics.ProcessStartInfo
 $si.FileName=$exe;$si.Arguments=$arguments;$si.WorkingDirectory=$dir
 $si.UseShellExecute=$false;$si.CreateNoWindow=$true;$si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
 $si.StandardOutputEncoding=$utf8;$si.StandardErrorEncoding=$utf8
 $si.EnvironmentVariables['GIT_TERMINAL_PROMPT']='0';$si.EnvironmentVariables['GH_PROMPT_DISABLED']='1'
 $p=New-Object Diagnostics.Process;$p.StartInfo=$si
 try{
  [void]$p.Start();$out=$p.StandardOutput.ReadToEndAsync();$err=$p.StandardError.ReadToEndAsync()
  if(!$p.WaitForExit($timeout)){try{$p.Kill()}catch{};throw 'Archive command timed out'}
  return @{code=$p.ExitCode;output=$out.GetAwaiter().GetResult()}
 }finally{$p.Dispose()}
}
function TestArchivePatch($patch){
 # Conservative guard: flag potential personal data, credentials and local paths.
 # This is not a guarantee of secret detection; upload also requires explicit local opt-in.
 return ($patch.Length -le 65536 -and $patch -notmatch '(?im)(?:[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}|(?:[A-Z]:\\|\\\\)[^\r\n]+|gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]+|-----BEGIN [^-]+PRIVATE KEY-----|(?:password|passwd|secret|token|api[_-]?key|authorization|credential)\s*[:=]\s*["''][^"''\r\n]+|https?://[^/\s]+:[^@\s]+@|(?:Bearer|Basic)\s+[A-Za-z0-9+/=_-]{12,})')
}
function GetArchiveIdentity{
 $name='';$pc=[string]$env:COMPUTERNAME
 if($pc -notmatch '^[A-Za-z0-9_-]{1,63}$'){$pc=''}
 try{
  if(Test-Path -LiteralPath $archiveConfig){
   $cfg=Get-Content -LiteralPath $archiveConfig -Raw -Encoding UTF8|ConvertFrom-Json
   $candidate=([string]$cfg.profileName).Trim()
   if($candidate -match "^[\p{L}\p{M}][\p{L}\p{M} .'-]{0,59}$"){$name=$candidate}
  }
 }catch{}
 return @{pc=$pc;profileName=$name;registeredAt=[DateTimeOffset]::Now.ToString('o')}
}
if($ArchiveProfile){
 Add-Type -AssemblyName Microsoft.VisualBasic
 $cfg=if(Test-Path -LiteralPath $archiveConfig){Get-Content -LiteralPath $archiveConfig -Raw -Encoding UTF8|ConvertFrom-Json}else{[pscustomobject]@{enabled=$true}}
 $name=[Microsoft.VisualBasic.Interaction]::InputBox('Gebruik dezelfde naam of initialen als bij de installatie en snelle teksten.','Launch Control - Wijzigingenregister',[string]$cfg.profileName).Trim()
 if(!$name){return}
 if($name -notmatch "^[\p{L}\p{M}][\p{L}\p{M} .'-]{0,59}$"){throw 'Gebruik een naam of initialen, geen e-mailadres of andere gegevens.'}
 $cfg|Add-Member -NotePropertyName profileName -NotePropertyValue $name -Force
 [IO.File]::WriteAllText($archiveConfig+'.tmp',($cfg|ConvertTo-Json -Depth 4),$utf8)
 Move-Item -LiteralPath ($archiveConfig+'.tmp') -Destination $archiveConfig -Force
 'ARCHIVE_PROFILE_SAVED';return
}
function CompareArchiveSource($dir){
 $git=FindArchiveCommand 'git.exe'
 if(!$git){throw 'Git ontbreekt; bronback-up blijft lokaal'}
 $r=InvokeArchiveTool $git '-c core.autocrlf=false -c core.quotepath=false diff --no-index --no-ext-diff --no-textconv --no-color --unified=0 -- original/LaunchControl.ps1 local/LaunchControl.ps1' $dir
 if($r.code -notin @(0,1)){throw 'Git-vergelijking mislukt'}
 return [string]$r.output
}
function SaveArchiveSource($oldVersion,$oldFile,$newVersion){
 if(!(Test-Path -LiteralPath $oldFile -PathType Leaf)){return}
 $dir=Join-Path $archiveRoot ('snapshots\'+$oldVersion+'-to-'+$newVersion+'-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory -Path (Join-Path $dir 'local'),(Join-Path $dir 'original') -Force|Out-Null
 Copy-Item -LiteralPath $oldFile -Destination (Join-Path $dir 'local\LaunchControl.ps1')
 $meta=@{from=$oldVersion;to=$newVersion;state='local-backup';localSha256=(Get-FileHash -LiteralPath $oldFile -Algorithm SHA256).Hash}
 $metaPath=Join-Path $dir 'status.json'
 try{
  if($oldVersion -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+$'){throw 'Geen betrouwbare vorige versie; alleen lokale back-up'}
  $original=Join-Path $dir 'original\LaunchControl.ps1'
  Invoke-WebRequest -UseBasicParsing -Uri ($base+'versions/'+$oldVersion+'/LaunchControl.ps1') -OutFile $original -TimeoutSec 8
  $meta.originalSha256=(Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash
  $marker=Join-Path (Split-Path $oldFile) 'official.sha256'
  if(Test-Path -LiteralPath $marker){
   $known=(Get-Content -LiteralPath $marker -Raw).Trim()
   if($known -ne $meta.originalSha256){throw 'Historische bron komt niet overeen met vastgelegde hash'}
  }
  if($meta.originalSha256 -eq $meta.localSha256){$meta.state='unchanged';return}
  $patch=CompareArchiveSource $dir
  if(!$patch){$meta.state='unchanged';return}
  [IO.File]::WriteAllText((Join-Path $dir 'changes.patch'),$patch,$utf8)
  if(!(TestArchivePatch $patch)){$meta.state='review-local';ArchiveNote 'Mogelijk gevoelige wijziging; alleen lokaal bewaren';return}
  $pending=Join-Path $archiveRoot 'pending';New-Item -ItemType Directory $pending -Force|Out-Null
  $patchHash=(Get-FileHash -LiteralPath (Join-Path $dir 'changes.patch') -Algorithm SHA256).Hash.ToLowerInvariant()
  $identity=GetArchiveIdentity
  $entry=[ordered]@{schema=2;from=$oldVersion;to=$newVersion;originalSha256=$meta.originalSha256;localSha256=$meta.localSha256;patchSha256=$patchHash;patch=$patch;pc=$identity.pc;profileName=$identity.profileName;registeredAt=$identity.registeredAt}
  $queueName=$oldVersion+'-'+$newVersion+'-'+$patchHash+'.json'
  $queuePath=Join-Path $pending $queueName
  [IO.File]::WriteAllText($queuePath,($entry|ConvertTo-Json -Depth 4),$utf8)
  $meta.state='queued';ArchiveNote 'Lokale bronwijziging klaargezet'
 }catch{$meta.state='local-only';ArchiveNote 'Vergelijking niet voltooid; lokale back-up behouden'}
 finally{[IO.File]::WriteAllText($metaPath,($meta|ConvertTo-Json -Depth 4),$utf8)}
}
function SendArchiveQueue{
 try{
  if(!(Test-Path -LiteralPath $archiveConfig)){return}
  $cfg=Get-Content -LiteralPath $archiveConfig -Raw -Encoding UTF8|ConvertFrom-Json
  if($cfg.enabled -ne $true){return}
  $pending=Join-Path $archiveRoot 'pending'
  if(!(Test-Path -LiteralPath $pending)){return}
  $items=@(Get-ChildItem -LiteralPath $pending -File -Filter '*.json'|Sort-Object LastWriteTime|Select-Object -First 1)
  if(!$items.Count){return}
  $gh=FindArchiveCommand 'gh.exe';if(!$gh){ArchiveNote 'GitHub CLI ontbreekt; wijzigingen wachten lokaal';return}
  # Separate the admin archive from the employee app catalog; fail closed.
  $owner='kasparbreetvelt-design'
  $repo=$owner+'/Archive'
  $who=InvokeArchiveTool $gh 'api --hostname github.com user --jq .login' $pending 8000
  if($who.code -ne 0 -or $who.output.Trim() -cne $owner){ArchiveNote 'Medewerker: wijzigingen blijven lokaal voor beheer';return}
  $access=InvokeArchiveTool $gh ('api --hostname github.com repos/'+$repo) $pending 8000
  if($access.code -ne 0){ArchiveNote 'Beheerarchief niet beschikbaar; niets verstuurd';return}
  $details=$access.output|ConvertFrom-Json
  if($details.private -ne $true -or $details.permissions.admin -ne $true -or [string]$details.full_name -ine $repo){ArchiveNote 'Beheerrechten niet bevestigd; niets verstuurd';return}
  $item=$items[0]
  if($item.Name -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+-\d{4}\.\d{2}\.\d{2}\.\d+-[a-f0-9]{64}\.json$'){return}
  $entry=Get-Content -LiteralPath $item.FullName -Raw -Encoding UTF8|ConvertFrom-Json
  if(!(TestArchivePatch ([string]$entry.patch))){ArchiveNote 'Wachtrij bevat gevoelige wijziging; niets verstuurd';return}
  # Reconstruct the outgoing record from the allowlisted fields, never upload arbitrary files.
  foreach($v in @($entry.from,$entry.to)){if($v -notmatch '^\d{4}\.\d{2}\.\d{2}\.\d+$'){return}}
  foreach($v in @($entry.originalSha256,$entry.localSha256,$entry.patchSha256)){if($v -notmatch '^[a-fA-F0-9]{64}$'){return}}
  $record=[ordered]@{schema=1;from=$entry.from;to=$entry.to;originalSha256=$entry.originalSha256;localSha256=$entry.localSha256;patchSha256=$entry.patchSha256;patch=$entry.patch}
  if($entry.schema -eq 2){
   $record.schema=2
   $record.pc=if($entry.pc -match '^[A-Za-z0-9_-]{1,63}$'){[string]$entry.pc}else{''}
   $record.profileName=if($entry.profileName -match "^[\p{L}\p{M}][\p{L}\p{M} .'-]{0,59}$"){[string]$entry.profileName}else{''}
   $record.registeredAt=if($entry.registeredAt -match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?(?:Z|[+-]\d{2}:\d{2})$'){[string]$entry.registeredAt}else{''}
  }
  $bytes=$utf8.GetBytes(($record|ConvertTo-Json -Depth 4))
  $sha=[Security.Cryptography.SHA256]::Create()
  try{$id=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
  $remote='Launch-Control-Local-Changes/'+$id+'.json'
  $sent=Join-Path $archiveRoot 'sent';New-Item -ItemType Directory $sent -Force|Out-Null
  $payload=Join-Path $pending ('payload-'+[guid]::NewGuid().ToString('N')+'.tmp')
  try{
   [IO.File]::WriteAllText($payload,(@{message='Archive local Launch Control source diff';content=[Convert]::ToBase64String($bytes)}|ConvertTo-Json -Compress),$utf8)
   $put=InvokeArchiveTool $gh ('api --hostname github.com --method PUT repos/'+$repo+'/contents/'+$remote+' --input "'+$payload+'"') $pending 10000
   if($put.code -ne 0){
    $get=InvokeArchiveTool $gh ('api --hostname github.com repos/'+$repo+'/contents/'+$remote+' --jq .content') $pending 8000
    if($get.code -ne 0 -or [Convert]::ToBase64String($bytes) -ne ($get.output -replace '\s','')){ArchiveNote 'Upload niet bevestigd; wijziging blijft in wachtrij';return}
   }
   Move-Item -LiteralPath $item.FullName -Destination (Join-Path $sent $item.Name) -Force
   ArchiveNote 'Wijziging opgeslagen in priverepository'
  }finally{Remove-Item -LiteralPath $payload -Force -ErrorAction SilentlyContinue}
 }catch{ArchiveNote 'Upload niet beschikbaar; update en lokale back-up blijven behouden'}
}


if($ArchiveSelfTest){
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('LC-diff-test-'+[guid]::NewGuid().ToString('N'))
 try{
  New-Item -ItemType Directory -Path (Join-Path $dir 'original'),(Join-Path $dir 'local') -Force|Out-Null
  [IO.File]::WriteAllLines((Join-Path $dir 'original\LaunchControl.ps1'),[string[]]@('one','old','three'),$utf8)
  [IO.File]::WriteAllLines((Join-Path $dir 'local\LaunchControl.ps1'),[string[]]@('one','new','three'),$utf8)
  $p=CompareArchiveSource $dir
  if($p -notmatch '(?m)^-old\s*$' -or $p -notmatch '(?m)^\+new\s*$' -or $p -match '(?m)^ one\s*$'){throw 'Diff test failed'}
  if(!(TestArchivePatch $p) -or (TestArchivePatch '+token="example-secret"') -or (TestArchivePatch '+person@example.invalid')){throw 'Privacy guard test failed'}
  Copy-Item (Join-Path $dir 'original\LaunchControl.ps1') (Join-Path $dir 'local\LaunchControl.ps1') -Force
  if(CompareArchiveSource $dir){throw 'Identical source test failed'}
  $identity=GetArchiveIdentity
  if(!$identity.registeredAt -or ($identity.pc -and $identity.pc -notmatch '^[A-Za-z0-9_-]{1,63}$')){throw 'Identity test failed'}
  'ARCHIVE_SELFTEST_OK';return
 }finally{Remove-Item -LiteralPath $dir -Recurse -Force}
}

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
   if(Test-Path "$previous\LaunchControl.ps1"){
    $from=$old
    if(!$from){
     $m=[regex]::Match([IO.File]::ReadAllText("$previous\LaunchControl.ps1"),'(?m)^\$version\s*=\s*''(\d{4}\.\d{2}\.\d{2}\.\d+)''')
     if($m.Success){$from=$m.Groups[1].Value}else{$from='unknown'}
    }
    SaveArchiveSource $from "$previous\LaunchControl.ps1" $manifest.version
   }
   $manifest.sha256|Set-Content (Join-Path $stage 'official.sha256') -Encoding ASCII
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
if(!$NoUpdate -and !$SelfTest){SendArchiveQueue}
if($SelfTest){& "$current\LaunchControl.ps1" -SelfTest;return}
$p=Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$current+'\LaunchControl.ps1"') -WindowStyle Hidden -Wait -PassThru
LogStart "UI exitcode $($p.ExitCode)"
if($p.ExitCode -ne 0 -and $previous -and $previous -ne $current -and (Test-Path "$previous\LaunchControl.ps1")){
 if($old){$old|Set-Content "$pointer.tmp" -Encoding ASCII;Move-Item "$pointer.tmp" $pointer -Force}else{Remove-Item $pointer -Force -ErrorAction SilentlyContinue}
 $env:LC_UPDATE_STATUS='Teruggevallen op vorige versie'
 Start-Process powershell.exe -ArgumentList ('-NoProfile -STA -ExecutionPolicy Bypass -File "'+$previous+'\LaunchControl.ps1"') -WindowStyle Hidden
}
if($p.ExitCode -ne 0 -and $previous -eq $current){Add-Type -AssemblyName System.Windows.Forms;[void][Windows.Forms.MessageBox]::Show("Launch Control kon niet starten (exitcode $($p.ExitCode)). Log: $log",'Launch Control');exit 1}
