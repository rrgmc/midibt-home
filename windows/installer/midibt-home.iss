; Windows installer for MIDIBT Home (Inno Setup 6). Built by the release workflow through
; build.ps1, which also puts the VC++ runtime next to the app (docs/release.md).
;
; It installs for the current user only (no administrator prompt), into
; %LOCALAPPDATA%\Programs\MIDIBT Home, with a Start menu entry and an uninstaller. An update installs
; over the previous version and keeps the settings; the uninstaller also removes the
; start-at-sign-in entry the app may have added.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\installer"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "midibt-home-v" + AppVersion + "-windows-x64-setup"
#endif

[Setup]
; Never change AppId: Windows uses it to recognise an update of the same app.
AppId={{39861057-4907-4F2F-9717-289B2125E639}
AppName=MIDIBT Home
AppVersion={#AppVersion}
AppVerName=MIDIBT Home {#AppVersion}
AppPublisher=rrgmc
DefaultDirName={autopf}\MIDIBT Home
DefaultGroupName=MIDIBT Home
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\midibt_home.exe
UninstallDisplayName=MIDIBT Home
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; The app closes to the tray and ignores a polite close, so an update has to end it.
CloseApplications=force

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\MIDIBT Home"; Filename: "{app}\midibt_home.exe"
Name: "{autodesktop}\MIDIBT Home"; Filename: "{app}\midibt_home.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\midibt_home.exe"; Description: "{cm:LaunchProgram,MIDIBT Home}"; Flags: nowait postinstall skipifsilent

[Code]
// The app writes its own start-at-sign-in entry (windows/runner/tray_shell.cpp); the installer
// never does, so the uninstaller removes it here.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
    RegDeleteValue(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Run', 'MIDIBT Home');
end;
