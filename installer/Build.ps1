$ErrorActionPreference='Stop'
Set-Location $PSScriptRoot
$src=Get-Content ..\versions\2026.12.10.1\LaunchControl.ps1 -Raw -Encoding UTF8
$stop=$src.IndexOf('$script:owned=@{}')
if($stop -lt 1){throw 'Module boundary missing'}
$prefix=$src.Substring(0,$stop) -replace '^param\([^\r\n]*\)', 'param([string]$mode="Select")'
$prefix=$prefix.Replace('  $fromPrivate=TryPrivateSetup $key','  $fromPrivate=if($privateAccess){TryPrivateSetup $key}else{"none"}')
$prefix+"`r`n"+(Get-Content Manager.ps1 -Raw -Encoding UTF8)|Set-Content Appbeheer.ps1 -Encoding UTF8

