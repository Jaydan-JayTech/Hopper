; Hopper – Windows installer (Inno Setup 6)
; Build:  ISCC /DAppVersion=1.0.0 installer\windows\hopper.iss
; Expects the Flutter release build in build\windows\x64\runner\Release

#define AppName "Hopper"
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define SourceDir "..\..\build\windows\x64\runner\Release"
#define Art "..\..\assets\branding"

[Setup]
AppId={{9C1B6E2A-4F2D-4C7E-9B8A-1F3E5D7A2C10}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Hopper
AppComments=Safe camera card offload for media rooms
VersionInfoVersion={#AppVersion}
VersionInfoDescription=Hopper Setup
DefaultDirName={autopf}\Hopper
DefaultGroupName=Hopper
DisableProgramGroupPage=yes
DisableWelcomePage=no
OutputDir=..\..\dist
OutputBaseFilename=Hopper-Setup-{#AppVersion}
SetupIconFile={#Art}\app_icon.ico
UninstallDisplayIcon={app}\hopper.exe
UninstallDisplayName=Hopper
WizardStyle=modern
WizardSizePercent=110
WizardImageFile={#Art}\wizard_164.bmp,{#Art}\wizard_246.bmp,{#Art}\wizard_328.bmp
WizardSmallImageFile={#Art}\wizard_small_55.bmp,{#Art}\wizard_small_83.bmp,{#Art}\wizard_small_110.bmp
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
WelcomeLabel1=Welcome to Hopper
WelcomeLabel2=Hopper copies camera cards the safe way.%n%n  1.  Plug in a card (any camera)%n  2.  Choose where it goes%n  3.  Press the big orange button%n%nIt copies to two drives at once, checks every single file and tells you when the card is safe to format.%n%nClick Next to install Hopper {#AppVersion}.
FinishedHeadingLabel=Hopper is ready to go
FinishedLabel=Plug in a camera card and open Hopper.%n%nTip: Easy mode is on by default. Staff can switch to Pro at the top of the window.
ClickFinish=Click Finish to close Setup.

[Tasks]
Name: "desktopicon"; Description: "Put a Hopper shortcut on the desktop"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Hopper"; Filename: "{app}\hopper.exe"; Comment: "Copy camera cards safely"
Name: "{autodesktop}\Hopper"; Filename: "{app}\hopper.exe"; Tasks: desktopicon; Comment: "Copy camera cards safely"

[Run]
Filename: "{app}\hopper.exe"; Description: "Open Hopper now"; Flags: nowait postinstall skipifsilent
; After an automatic update (silent install), reopen Hopper by itself.
Filename: "{app}\hopper.exe"; Flags: nowait; Check: WizardSilent
