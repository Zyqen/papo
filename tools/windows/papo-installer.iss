; Instalador do Papo para Windows (Inno Setup 6). Gerado pelo GitHub Actions.
#define AppVersion GetEnv("PAPO_VERSION")
#if AppVersion == ""
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{8C3B6F2E-5D7A-4E1B-9A2C-3F4D5E6A7B8C}
AppName=Papo
AppVersion={#AppVersion}
AppPublisher=Papo
DefaultDirName={localappdata}\Programs\Papo
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=Papo-Instalador-Windows
SetupIconFile=..\..\app\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Papo.exe
UninstallDisplayName=Papo
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "Criar atalho na Área de Trabalho"; GroupDescription: "Atalhos:"

[Files]
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Papo"; Filename: "{app}\Papo.exe"
Name: "{autodesktop}\Papo"; Filename: "{app}\Papo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Papo.exe"; Description: "Abrir o Papo agora"; Flags: nowait postinstall skipifsilent
; Atualização feita pelo próprio app (instalação silenciosa): abre o Papo de novo sozinho.
Filename: "{app}\Papo.exe"; Flags: nowait; Check: WizardSilent
