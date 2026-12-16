#define Ver "2026.12.10.1"
#define Args "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """"{app}\Start.ps1"""" -Channel test"
[Setup]
AppId=KasparTown.LaunchControl.Test
AppName=Launch Control (Test)
AppPublisher=KasparTown
AppVersion={#Ver}
VersionInfoVersion=2026.12.16.4
DefaultDirName={localappdata}\LaunchControl\Launcher
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
WizardStyle=modern
WizardSizePercent=150,150
WizardResizable=no
DisableWelcomePage=no
SetupIconFile=lc.ico
UninstallDisplayIcon={app}\lc.ico
OutputDir=Output
OutputBaseFilename=LaunchControl-Setup-2026.12.16.4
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
Source: "Fotoverkleiner.ps1"; Flags: dontcopy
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
var
 ZipPage: TInputDirWizardPage;
 Offer, Apps: TWizardPage;
 LocalChoice, Extra: TNewRadioButton;
 Info, Note: TNewStaticText;
 Checks: array[0..13] of TNewCheckBox;
 Actions: array[0..13] of TNewComboBox;
 States, Updates: array[0..13] of TNewStaticText;
 Keys: array[0..13] of String;
 Count: Integer;
 Loaded, PrivateList, Extracted: Boolean;

function Txt(P: TWizardPage; X,Y,W,H: Integer; S: String): TNewStaticText;
begin
 Result := TNewStaticText.Create(P);
 Result.Parent := P.Surface;
 Result.AutoSize := False;
 Result.WordWrap := True;
 Result.SetBounds(X,Y,W,H);
 Result.Caption := S;
end;

function Choice(Y: Integer; S: String): TNewRadioButton;
begin
 Result := TNewRadioButton.Create(Offer);
 Result.Parent := Offer.Surface;
 Result.SetBounds(0,Y,Offer.SurfaceWidth,ScaleY(24));
 Result.Caption := S;
end;

procedure Changed(Sender: TObject);
var I: Integer;
begin
 for I := 0 to Count-1 do
  if Sender = Actions[I] then Checks[I].Checked := True;
end;

procedure RemoveClick(Sender: TObject);
var E: Integer;
begin
 ShellExec('open','ms-settings:appsfeatures','','',SW_SHOWNORMAL,ewNoWait,E);
end;

procedure InitializeWizard;
var I,W,H,Y,A,B,C: Integer; Btn: TNewButton;
begin
 Offer := CreateCustomPage(wpWelcome,'Openbaar aanbod','Launch Control is beschikbaar zonder GitHub-account.');
 W := Offer.SurfaceWidth;
 Txt(Offer,0,0,W,ScaleY(24),'Launch Control (Test)     |     Versie in deze installer: {#Ver}').Font.Style := [fsBold];
 Info := Txt(Offer,0,ScaleY(31),W,ScaleY(60),'');
 Txt(Offer,0,ScaleY(100),W,ScaleY(24),'Ook openbaar: Fotoverkleiner, Caps Lock-helper en ZIP-uitpakker').Font.Style := [fsBold];
 LocalChoice := Choice(ScaleY(130),'Openbare en lokale onderdelen bekijken zonder account');
 LocalChoice.Checked := True;
 Extra := Choice(ScaleY(160),'Meer apps via GitHub bekijken (aanmelden indien nodig)');
 Txt(Offer,0,ScaleY(201),W,ScaleY(58),'Kies straks de gewenste onderdelen. De Caps Lock-helper schakelt Caps Lock uit na 10 seconden inactiviteit. Voor Dashboard is toegang tot de privécatalogus nodig.');
 Btn := TNewButton.Create(Offer);
 Btn.Parent := Offer.Surface;
 Btn.SetBounds(0,Offer.SurfaceHeight-ScaleY(34),ScaleX(245),ScaleY(29));
 Btn.Caption := 'Verwijderen via Windows...';
 Btn.OnClick := @RemoveClick;
 Apps := CreateCustomPage(Offer.ID,'Apps en koppelingen','Vink alleen aan wat je wilt wijzigen. Kies de gewenste actie per onderdeel.');
 ZipPage := CreateInputDirPage(Apps.ID,'ZIP-uitpakker','Kies een aparte, lege map voor binnenkomende ZIP-bestanden.',
  'Launch Control controleert de map elke 10 seconden. Uitgepakte bestanden komen in de submap Uitgepakt. De oorspronkelijke ZIP-bestanden worden verplaatst naar ZIP-archief.',False,'');
 ZipPage.Add('Map voor ZIP-bestanden:');
 ZipPage.Values[0] := ExpandConstant('{userdocs}\Launch Control\ZIP-inbox');
 W := Apps.SurfaceWidth;
 A := W*27 div 100; B := W*52 div 100; C := W*73 div 100;
 H := (Apps.SurfaceHeight-ScaleY(78)) div 14;
 Txt(Apps,0,0,A,ScaleY(22),'Onderdeel').Font.Style := [fsBold];
 Txt(Apps,A,0,B-A,ScaleY(22),'Op deze pc').Font.Style := [fsBold];
 Txt(Apps,B,0,C-B,ScaleY(22),'Update').Font.Style := [fsBold];
 Txt(Apps,C,0,W-C,ScaleY(22),'Actie').Font.Style := [fsBold];
 for I := 0 to 13 do begin
  Y := ScaleY(24)+I*H;
  Checks[I] := TNewCheckBox.Create(Apps);
  Checks[I].Parent := Apps.Surface;
  Checks[I].SetBounds(0,Y,A-ScaleX(4),ScaleY(22));
  States[I] := Txt(Apps,A,Y+ScaleY(3),B-A-ScaleX(3),H-ScaleY(3),'');
  Updates[I] := Txt(Apps,B,Y+ScaleY(3),C-B-ScaleX(3),H-ScaleY(3),'');
  Actions[I] := TNewComboBox.Create(Apps);
  Actions[I].Parent := Apps.Surface;
  Actions[I].Style := csDropDownList;
  Actions[I].SetBounds(C,Y,W-C,ScaleY(22));
  Actions[I].OnChange := @Changed;
 end;
 Note := Txt(Apps,0,Apps.SurfaceHeight-ScaleY(46),W,ScaleY(46),'Bij Onbekend kon de versie niet worden gecontroleerd. Beheer extensies ook in Chrome. Loskoppelen laat de bestanden op je pc staan.');
end;

function RunManager(Mode: String): Boolean;
var E: Integer;
begin
 if not Extracted then begin
  ExtractTemporaryFile('Appbeheer.ps1');
  ExtractTemporaryFile('Fotoverkleiner.ps1');
  Extracted := True;
 end;
 Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
  ExpandConstant('-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "{tmp}\Appbeheer.ps1" ')+Mode,
  '', SW_HIDE, ewWaitUntilTerminated,E) and (E=0);
 if not Result and (E<>2) then MsgBox('Appbeheer kon deze stap niet afronden.',mbError,MB_OK);
end;

function FillApps: Boolean;
var I,J: Integer; F,R,S,M: String;
begin
 Result := False;
 if Extra.Checked then M := 'Private' else M := 'Local';
 if not RunManager(M) then exit;
 F := ExpandConstant('{tmp}\apps.ini');
 Count := GetIniInt('list','count',0,0,14,F);
 if Count=0 then exit;
 for I := 0 to 13 do begin
  Checks[I].Visible := I<Count;
  States[I].Visible := I<Count;
  Updates[I].Visible := I<Count;
  Actions[I].Visible := I<Count;
  if I<Count then begin
   R := 'row'+IntToStr(I);
   Keys[I] := GetIniString(R,'key','',F);
   Checks[I].Caption := GetIniString(R,'name','',F);
   States[I].Caption := GetIniString(R,'state','',F);
   Updates[I].Caption := GetIniString(R,'update','',F);
   S := GetIniString(R,'actions','',F)+'|';
   Actions[I].Items.Clear;
   while S<>'' do begin
    J := Pos('|',S);
    Actions[I].Items.Add(Copy(S,1,J-1));
    Delete(S,1,J);
   end;
   Actions[I].ItemIndex := 0;
   Checks[I].Checked := False;
  end;
 end;
 Loaded := True;
 PrivateList := Extra.Checked;
 Result := True;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
var I: Integer;
begin
 Result := PageID=ZipPage.ID;
 if Result then for I := 0 to Count-1 do
  if (Keys[I]='zip') and Checks[I].Checked then
   Result := (Actions[I].Text<>'Inschakelen') and (Actions[I].Text<>'Map wijzigen');
end;

function SaveZipFolder: Boolean;
var Path: String; Lines: TArrayOfString; Rec: TFindRec;
begin
 Result := False;
 Path := Trim(ZipPage.Values[0]);
 if (Path<>'') and not DirExists(Path) then ForceDirectories(Path);
 if (Path='') or not DirExists(Path) then begin
  MsgBox('Maak een lege map met Bladeren of kies een bestaande lege map.',mbError,MB_OK);
  exit;
 end;
 if FindFirst(AddBackslash(Path)+'*',Rec) then begin
  try
   repeat
    if (Rec.Name<>'.') and (Rec.Name<>'..') then begin
     MsgBox('Kies een lege map om te voorkomen dat bestaande bestanden worden verwerkt.',mbInformation,MB_OK);
     exit;
    end;
   until not FindNext(Rec);
  finally
   FindClose(Rec);
  end;
 end;
 SetArrayLength(Lines,1);
 Lines[0] := Path;
 Result := SaveStringsToUTF8File(ExpandConstant('{tmp}\zip-folder.txt'),Lines,False);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var F,S,Old: String; I: Integer; Any: Boolean;
begin
 Result := True;
 if WizardSilent then exit;
 if CurPageID=ZipPage.ID then begin Result := SaveZipFolder; exit; end;
 if (CurPageID<>wpWelcome) and (CurPageID<>Offer.ID) and (CurPageID<>Apps.ID) then exit;
 Old := WizardForm.NextButton.Caption;
 WizardForm.NextButton.Enabled := False;
 WizardForm.NextButton.Caption := 'Even geduld';
 try
  if CurPageID=wpWelcome then begin
   Result := RunManager('Public');
   F := ExpandConstant('{tmp}\core.ini');
   Info.Caption := 'Op deze pc: '+GetIniString('core','local','Onbekend',F)+'     |     GitHub: '+GetIniString('core','online','Onbekend',F)+'     |     '+GetIniString('core','status','',F);
  end else if CurPageID=Offer.ID then begin
   if not Loaded or (PrivateList<>Extra.Checked) then Result := FillApps;
  end else begin
   F := ExpandConstant('{tmp}\keuze.json');
   DeleteFile(F);
   Any := False;
   S := '{"privateAccess":';
   if PrivateList then S := S+'true' else S := S+'false';
   for I := 0 to Count-1 do if Checks[I].Checked then begin
    Any := True;
    S := S+',"'+Keys[I]+'":"'+Actions[I].Text+'"';
   end;
   if Any then begin
    Result := RunManager('Guard');
    if Result then Result := SaveStringToFile(F,S+'}',False);
   end;
  end;
 finally
  WizardForm.NextButton.Caption := Old;
  WizardForm.NextButton.Enabled := True;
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







