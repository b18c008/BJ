[Setup]
AppId=BulletJournal.b18c008.BJ
AppName=Bullet Journal
AppVersion=@@VERSION@@
AppPublisher=b18c008
DefaultDirName={localappdata}\Programs\BulletJournal
DefaultGroupName=Bullet Journal
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
RestartApplications=no
Compression=lzma2
SolidCompression=yes
OutputDir=.
OutputBaseFilename=BulletJournal-Windows-Setup
UninstallDisplayIcon={app}\@@EXE@@

[Files]
Source: "win_bundle\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Bullet Journal"; Filename: "{app}\@@EXE@@"
Name: "{userdesktop}\Bullet Journal"; Filename: "{app}\@@EXE@@"

[Run]
Filename: "{app}\@@EXE@@"; Description: "Launch Bullet Journal"; Flags: nowait
