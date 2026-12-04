; Установщик «Улучшенного запрета» для Inno Setup 6.
; Собирается файлом build-installer.bat из этой папки; результат — Output\Улучшенный запрет - установка.exe.
; В установщик попадает вся папка программы, кроме личных файлов (настройки, журнал, свои списки, данные прокси).

#ifndef AppVer
  #define AppVer "1.0"
#endif
#define AppName "Улучшенный запрет"
#define Src AddBackslash(SourcePath) + ".."

[Setup]
AppId={{6B0E4C2A-7F1D-4B8E-9C33-2A5D7E1F9A10}
AppName={#AppName}
AppVersion={#AppVer}
AppVerName={#AppName} {#AppVer}
AppPublisher=на основе zapret-discord-youtube (Flowseal)
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=admin
; только настоящий x64: на Windows для ARM драйвер WinDivert не загрузится (x64compatible пустил бы и туда)
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
OutputDir={#SourcePath}\Output
OutputBaseFilename={#AppName} - установка
SetupIconFile={#Src}\improved\app.ico
UninstallDisplayIcon={app}\improved\app.ico
UninstallDisplayName={#AppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=no
RestartApplications=no

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
Source: "{#Src}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion; \
  Excludes: "\installer\Output,\backup,\backup-app,\Улучшенный запрет.exe,*.old,*.zip,\improved\settings.json,\improved\settings.json.bak,\improved\settings.json.tmp,\improved\journal.log,\improved\last-autopick.txt,\improved\autopick.lock,\lists\*-user.txt,\tgproxy\TgWsProxy_data"

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\improved\setup.ps1"" -Silent"; \
  StatusMsg: "Настраиваю программу..."; Flags: runhidden waituntilterminated
Filename: "{app}\{#AppName}.exe"; Description: "Открыть «{#AppName}»"; Flags: postinstall nowait skipifsilent skipifdoesntexist

[UninstallRun]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\improved\uninstall.ps1"" -Silent"; \
  Flags: runhidden waituntilterminated; RunOnceId: "ZapretCleanup"

[UninstallDelete]
Type: filesandordirs; Name: "{app}"

[Code]
// Перед заменой файлов останавливаем обход и окно программы: иначе winws/winws2 и драйвер держат файлы.
// После копирования setup.ps1 -Silent включает обход снова, если он был включён.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\sc.exe'), 'stop zapret', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM winws.exe /IM winws2.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\sc.exe'), 'stop WinDivert', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\sc.exe'), 'stop WinDivert14', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM TgWsProxy_windows.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM "{#AppName}.exe"', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name=''powershell.exe''\" | Where-Object { $_.CommandLine -like ''*\improved\app.ps1*'' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"',
    '', SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;
