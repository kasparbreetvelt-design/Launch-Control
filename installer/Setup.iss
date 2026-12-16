#define Ver "2026.12.10.1"
#define Args "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """"{app}\Start.ps1"""" -Channel test"
[Setup]
AppId=KasparTown.LaunchControl.Test
AppName=Launch Control (Test)
AppPublisher=KasparTown
AppVersion={#Ver}
VersionInfoVersion=2026.12.16.1
DefaultDirName={localappdata}\LaunchControl\Launcher
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
WizardStyle=modern
DisableWelcomePage=no
SetupIconFile=lc.ico
UninstallDisplayIcon={app}\lc.ico
OutputDir=Output
OutputBaseFilename=LaunchControl-Setup-2026.12.16.1
Compression=lzma2
SolidCompression=yes
CloseApplications=no
[Languages]
Name: "nl"; MessagesFile: "compiler:Languages\Dutch.isl"
[Messages]
WelcomeLabel1=Welkom bij Launch Control
WelcomeLabel2=Je installeert de testversie van KasparTown Launch Control voor je eigen Windows-account.%n%nDe app controleert bij het openen op updates via GitHub. Bestaande testinstellingen blijven behouden en worden opnieuw gebruikt.%n%nSluit Launch Control ook in het systeemvak. Klik op Volgende voor de appcontrole. Setup installeert of herstelt Launch Control en verwerkt daarna je keuzes.
[Tasks]
Name: desktopicon; Description: "Snelkoppeling op het bureaublad maken"
[Files]
Source: "Appbeheer.ps1"; Flags: dontcopy
Source: "..\Start.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\versions\{#Ver}\LaunchControl.ps1"; DestDir: "{app}\App"; Flags: ignoreversion
Source: "lc.ico"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{userprograms}\Launch Control (Test)"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "{#Args}"; WorkingDir: "{app}"; IconFilename: "{app}\lc.ico"; Flags: runminimized
Name: "{userdesktop}\Launch Control (Test)"; Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "{#Args}"; WorkingDir: "{app}"; IconFilename: "{app}\lc.ico"; Tasks: desktopicon; Flags: runminimized
[Run]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File ""{tmp}\Appbeheer.ps1"" Apply"; Flags: runhidden waituntilterminated skipifsilent; Check: HasPlan; StatusMsg: "Gekozen onderdelen verwerken..."
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "{#Args}"; WorkingDir: "{app}"; Description: "Launch Control openen"; Flags: nowait postinstall skipifsilent runhidden
[Code]
function NextButtonClick(CurPageID: Integer): Boolean;
var ExitCode: Integer;
begin
 Result := True;
 if (CurPageID = wpWelcome) and not WizardSilent then begin
  ExtractTemporaryFile('Appbeheer.ps1');
  WizardForm.NextButton.Enabled := False;
  WizardForm.WelcomeLabel2.Caption := 'Apps en updates controleren...';
  try
   Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    ExpandConstant('-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{tmp}\Appbeheer.ps1" Select'),
    '', SW_HIDE, ewWaitUntilTerminated, ExitCode) and (ExitCode = 0);
   if not Result and (ExitCode <> 2) then MsgBox('Appbeheer kon niet worden voltooid.',mbError,MB_OK);
  finally
   WizardForm.NextButton.Enabled := True;
   WizardForm.WelcomeLabel2.Caption := SetupMessage(msgWelcomeLabel2);
  end;
 end;
end;
function HasPlan: Boolean;
begin
 Result := FileExists(ExpandConstant('{tmp}\keuze.json'));
end;


function Preserve(Name: String): Boolean;
var F: String;
begin
 F := ExpandConstant('{app}\') + Name;
 Result := True;
 if FileExists(F) and not FileExists(F + '.voor-setup') then
   Result := CopyFile(F, F + '.voor-setup', True);
end;
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
 Result := '';
 if not RegKeyExists(HKCU,'Software\Microsoft\Windows\CurrentVersion\Uninstall\KasparTown.LaunchControl.Test_is1') then
   if not (Preserve('Start.ps1') and Preserve('App\LaunchControl.ps1') and Preserve('lc.ico')) then
     Result := 'De reservekopie is mislukt. De installatie is gestopt.';
end;
procedure Restore(Name: String);
var F: String;
begin
 F := ExpandConstant('{app}\') + Name;
 if FileExists(F + '.voor-setup') then
   if not RenameFile(F + '.voor-setup', F) then Log('Reservekopie bewaard bij ' + F);
end;
procedure CurUninstallStepChanged(Step: TUninstallStep);
begin
 if Step = usPostUninstall then begin
   Restore('Start.ps1');
   Restore('App\LaunchControl.ps1');
   Restore('lc.ico');
 end;
end;


