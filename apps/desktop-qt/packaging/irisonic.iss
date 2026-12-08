#ifndef MyAppVersion
  #define MyAppVersion "0.2.0-beta.4"
#endif
#ifndef MyAppNumericVersion
  #define MyAppNumericVersion "0.2.0.4"
#endif
#ifndef MyStageDir
  #define MyStageDir "..\build\stage"
#endif
#ifndef MyOutputDir
  #define MyOutputDir "..\..\..\dist"
#endif

[Setup]
; Permanent AppId — NEVER change across releases so Windows recognizes future installers as in-place upgrades
AppId={{7B4E2D9C-4A31-4E9B-8C55-91F2E6D0A3B7}
AppName=Irisonic
AppVersion={#MyAppVersion}
AppVerName=Irisonic {#MyAppVersion}
AppPublisher=Irisonic
AppPublisherURL=https://irisonic.novelver.xyz
AppSupportURL=https://irisonic.novelver.xyz
VersionInfoVersion={#MyAppNumericVersion}
VersionInfoProductName=Irisonic
VersionInfoProductVersion={#MyAppNumericVersion}
VersionInfoProductTextVersion={#MyAppVersion}
VersionInfoDescription=Irisonic Desktop Setup
DefaultDirName={autopf}\Irisonic
UsePreviousAppDir=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
AppMutex=Local\IrisonicQtSingleInstance
CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=yes
SetupIconFile={#MyStageDir}\assets\irisonic.ico
UninstallDisplayIcon={app}\irisonic_qt.exe
UninstallDisplayName=Irisonic
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#MyOutputDir}
OutputBaseFilename=irisonic-v{#MyAppVersion}-win-x64-setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#MyStageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Irisonic"; Filename: "{app}\irisonic_qt.exe"
Name: "{autodesktop}\Irisonic"; Filename: "{app}\irisonic_qt.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\irisonic_qt.exe"; Description: "{cm:LaunchProgram,Irisonic}"; Flags: nowait postinstall skipifsilent
