; Inno Setup Script for Rayhum (Windows x64)
; Build with: iscc /DAppVersion=1.0.0 /DStageDir=dist\Rayhum packaging\windows\rayhum.iss

#ifndef AppVersion
  #define AppVersion "1.0.1"
#endif
#ifndef StageDir
  #define StageDir "..\..\dist\Rayhum"
#endif

[Setup]
AppId={{8D6B4F3A-2F58-4D9A-9D1C-5E4A2F019C71}
AppName=Rayhum
AppVersion={#AppVersion}
AppVerName=Rayhum {#AppVersion}
AppPublisher=Rayhum
DefaultDirName={autopf}\Rayhum
DefaultGroupName=Rayhum
AllowNoIcons=yes
LicenseFile=..\..\LICENSE
OutputDir=..\..\dist
OutputBaseFilename=Rayhum-{#AppVersion}-Setup-x64
SetupIconFile=rayhum.ico
UninstallDisplayIcon={app}\rayhum.exe
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequiredOverridesAllowed=dialog
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "associate"; Description: "Register Rayhum in Windows ""Open with"" menu for video and audio files"; GroupDescription: "File Integration:"

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Rayhum"; Filename: "{app}\rayhum.exe"
Name: "{group}\Uninstall Rayhum"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Rayhum"; Filename: "{app}\rayhum.exe"; Tasks: desktopicon

[Registry]
; Register Rayhum cleanly in Windows "Open with" menu without forcibly hijacking existing defaults
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Rayhum"; Flags: uninsdeletekey; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\DefaultIcon"; ValueType: string; ValueData: """{app}\rayhum.exe"",0"; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\shell\open\command"; ValueType: string; ValueData: """{app}\rayhum.exe"" ""%1"""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".mp4"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".mkv"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".webm"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".mov"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".avi"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".m4v"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".mp3"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".flac"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".m4a"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".opus"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".ogg"; ValueData: ""; Tasks: associate
Root: HKA; Subkey: "Software\Classes\Applications\rayhum.exe\SupportedTypes"; ValueType: string; ValueName: ".wav"; ValueData: ""; Tasks: associate

[Run]
Filename: "{app}\rayhum.exe"; Description: "{cm:LaunchProgram,Rayhum}"; Flags: nowait postinstall skipifsilent
