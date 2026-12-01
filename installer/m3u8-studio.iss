; Inno Setup script for m3u8 studio (machine-wide, app name "m3u8 studio").
;
; Build locally:
;   ISCC.exe /DMyAppVersion=1.3.3 installer\m3u8-studio.iss
;
; CI overrides the binary location with:
;   /DMyAppBinary=<repo>\target\<triple>\release\m3u8-studio.exe
;
; Installs into C:\Program Files\m3u8 studio (x64 edition; admin rights).
; Ships a read-only, version-stamped `extension` folder; user data falls back
; to a writable folder because C:\Program Files is read-only for normal users.
; After install it can automatically open the browser to install the extension
; (see `postinstall-extension.ps1` + tasks).

#define MyAppName "m3u8 studio"
#define MyAppPublisher "faroukserk"
#define MyAppURL "https://github.com/faroukserk/m3u8-studio"
#define MyAppExeName "m3u8-studio.exe"

#ifndef MyAppVersion
  #define MyAppVersion "0.0.0-dev"
#endif

; CI builds into target/<triple>/release, so the caller can override the source.
#ifndef MyAppBinary
  #define MyAppBinary "..\target\release\m3u8-studio.exe"
#endif

[Setup]
; Keep this AppId stable: it is how Windows recognises upgrades of the app.
AppId={{7C4A1E3B-9D6F-4A2C-8B1E-5F3D2A9C7E41}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; Machine-wide install into C:\Program Files\m3u8 studio (x64 edition of
; Program Files on 64-bit Windows). Requires administrator rights. The install
; folder holds the executable, license, README and read-only `extension`;
; user data (settings, downloads) lands in a writable folder — `%APPDATA%\m3u8-studio`
; for normal users — because Program Files is read-only.
PrivilegesRequired=admin
OutputDir=..
OutputBaseFilename=m3u8-studio-{#MyAppVersion}-windows-x86_64-setup
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#MyAppExeName}
CloseApplications=force
RestartApplications=no
SetupLogging=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "extensioninstall"; Description: "Open my browser to install the bundled extension (recommended)"; GroupDescription: "Browser extension:"
Name: "extensionautoload"; Description: "Also load it automatically in a separate browser profile (Chromium --load-extension)"; GroupDescription: "Browser extension:"; Flags: unchecked
Name: "extensionpolicy"; Description: "Silently force-install a SIGNED store-published extension via enterprise policy (admin + managed + restart)"; GroupDescription: "Browser extension:"; Flags: unchecked

[Files]
Source: "{#MyAppBinary}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\extension\*"; DestDir: "{app}\extension"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: ".installed-version"
Source: "..\installer\postinstall-extension.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\installer\install-extension-policy.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
; Automated browser-extension step: reveal the ready-to-load folder + open the
; browser's extensions page (and optionally --load-extension). Runs as the
; original user so we don't launch a browser elevated. See postinstall-extension.ps1.
Filename: "{win}\System32\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\postinstall-extension.ps1"" -AppDir ""{app}"""; Description: "Open my browser to install the extension"; Tasks: extensioninstall; Flags: nowait postinstall runasoriginaluser
Filename: "{win}\System32\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\postinstall-extension.ps1"" -AppDir ""{app}"" -AutoLoad"; Description: "Load the extension in a separate browser profile"; Tasks: extensionautoload; Flags: nowait postinstall runasoriginaluser
; Optional silent force-install via enterprise policy. Needs a SIGNED
; store-published extension + store IDs / signed XPI + managed device + admin.
; We run as admin for policy, but never launch a browser elevated. See PUBLISHING.md.
Filename: "{win}\System32\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\install-extension-policy.ps1"" -AppDir ""{app}"""; Description: "Silently force-install a signed store-published extension"; Tasks: extensionpolicy; Flags: nowait postinstall

[UninstallRun]
; The app hides to the system tray on window-close and won't quit itself;
; force-close it before removing files so nothing keeps running in background.
Filename: "{sys}\taskkill.exe"; Parameters: "/f /im {#MyAppExeName}"; Flags: runhidden waituntilterminated; RunOnceId: "m3u8-studio-kill-before-uninstall"
Filename: "{win}\System32\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\install-extension-policy.ps1"" -AppDir ""{app}"" -Remove"; Flags: nowait; RunOnceId: "m3u8-studio-remove-extension-policy"

[UninstallDelete]
; Runtime data that can be regenerated. Downloads are user content: the
; uninstaller asks before touching them (see [Code] below).
Type: filesandordirs; Name: "{app}\extension"
Type: filesandordirs; Name: "{app}\data"

[Code]
// Ship a version-stamped extension so the app uses it read-only from
// C:\Program Files without needing write access.
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    SaveStringToFile(ExpandConstant('{app}\extension\.installed-version'), '{#MyAppVersion}', False);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DownloadsDir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    DownloadsDir := ExpandConstant('{app}\downloads');
    if DirExists(DownloadsDir) and (not UninstallSilent) then
    begin
      if MsgBox('Also delete the downloaded videos in:' + #13#10 + DownloadsDir + '?',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(DownloadsDir, True, True, True);
    end;
  end;
end;
