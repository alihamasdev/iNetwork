; iNetwork Windows 11 Smart Installer (Inno Setup 6)
; Option 1: Framework-dependent (~25-30 MB compressed); auto-downloads .NET 8 Desktop Runtime only if missing.
; Registers the on-demand Manual Windows Service `iNetworkUsageHelper` so Current Usage works with zero UAC prompts.

#define MyAppName "iNetwork"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef MyNumericVersion
  #define MyNumericVersion "1.0.0.0"
#endif
#define MyAppPublisher "iNetwork"
#define MyAppExeName "iNetwork.exe"
#define PublishDir "..\bin\x64\Release\net8.0-windows10.0.22621.0\win-x64\publish"

[Setup]
AppId={{8D6E4E42-9C7C-4A89-9E7C-2B7E8A5E1B01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
VersionInfoVersion={#MyNumericVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=iNetwork-Setup-{#MyAppVersion}-x64
SetupIconFile=..\assets\app-icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
MinVersion=10.0.22000

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\assets\app-icon.ico"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\assets\app-icon.ico"; Tasks: desktopicon

[Run]
; Install .NET 8 Desktop Runtime only if it was downloaded because it was missing
Filename: "{tmp}\windowsdesktop-runtime-8-x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing .NET 8 Desktop Runtime..."; Check: NeedsDotNet8Install; Flags: waituntilterminated

; Register on-demand Manual Windows Service for UAC-free Current Usage monitoring
Filename: "{sys}\sc.exe"; Parameters: "stop iNetworkUsageHelper"; Flags: runhidden; StatusMsg: "Configuring bandwidth monitor service..."
Filename: "{sys}\sc.exe"; Parameters: "delete iNetworkUsageHelper"; Flags: runhidden
Filename: "{sys}\sc.exe"; Parameters: "create iNetworkUsageHelper binPath= ""\""{app}\{#MyAppExeName}\"" --usage-service"" start= demand DisplayName= ""iNetwork Bandwidth Monitor Helper"""; Flags: runhidden
Filename: "{sys}\sc.exe"; Parameters: "description iNetworkUsageHelper ""On-demand per-app network bandwidth helper for iNetwork."""; Flags: runhidden
Filename: "{sys}\sc.exe"; Parameters: "sdset iNetworkUsageHelper D:(A;;CCLCSWRPWPDTLOCRRC;;;SY)(A;;CCDCLCSWRPWPDTLOCRSDRCWDWO;;;BA)(A;;CCLCSWLOCRRC;;;IU)(A;;CCLCSWLOCRRC;;;SU)(A;;RPWPLCLO;;;AU)"; Flags: runhidden

; Launch iNetwork as the standard logged-in user after setup finishes
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent runasoriginaluser

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/IM {#MyAppExeName} /F"; Flags: runhidden; RunOnceId: "KillApp"
Filename: "{sys}\sc.exe"; Parameters: "stop iNetworkUsageHelper"; Flags: runhidden; RunOnceId: "StopSvc"
Filename: "{sys}\sc.exe"; Parameters: "delete iNetworkUsageHelper"; Flags: runhidden; RunOnceId: "DeleteSvc"
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""iNetwork Background Monitor"" /F"; Flags: runhidden; RunOnceId: "DeleteBgTask"

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Registry]
; Clean up per-user Startup entry on uninstall
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "iNetwork"; Flags: deletevalue uninsdeletevalue

[Code]
var
  DownloadPage: TDownloadWizardPage;
  DotNet8Missing: Boolean;

function IsDotNet8DesktopInstalled: Boolean;
var
  Names: TArrayOfString;
  I: Integer;
begin
  Result := False;
  if RegGetValueNames(HKLM, 'SOFTWARE\dotnet\Setup\InstalledVersions\x64\sharedfx\Microsoft.WindowsDesktop.App', Names) then
  begin
    for I := 0 to GetArrayLength(Names) - 1 do
    begin
      if Pos('8.', Names[I]) = 1 then
      begin
        Result := True;
        Exit;
      end;
    end;
  end;
end;

function NeedsDotNet8Install: Boolean;
begin
  Result := DotNet8Missing;
end;

procedure InitializeWizard;
begin
  DotNet8Missing := not IsDotNet8DesktopInstalled;
  DownloadPage := CreateDownloadPage(
    'Downloading Runtime',
    'iNetwork requires the Microsoft .NET 8 Desktop Runtime, which is being downloaded automatically.',
    nil);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (CurPageID = wpReady) and DotNet8Missing then
  begin
    DownloadPage.Clear;
    DownloadPage.Add('https://aka.ms/dotnet/8.0/windowsdesktop-runtime-win-x64.exe', 'windowsdesktop-runtime-8-x64.exe', '');
    DownloadPage.Show;
    try
      try
        DownloadPage.Download;
        Result := True;
      except
        if DownloadPage.AbortedByUser then
          Log('Runtime download aborted by user.')
        else
          SuppressibleMsgBox(AddPeriod(GetExceptionMessage), mbCriticalError, MB_OK, IDOK);
        Result := False;
      end;
    finally
      DownloadPage.Hide;
    end;
  end;
end;
