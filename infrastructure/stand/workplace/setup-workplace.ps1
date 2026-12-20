<#
.SYNOPSIS
  Настройка рабочего места слушателя (Windows Server 2016+/Windows 10+): SSH к стендам,
  VS Code (настройки, расширения для Remote-SSH), Workspace курса и ярлыки на рабочем столе.
  Запускать от имени пользователя, под которым работает слушатель (Администратор).

.PARAMETER Stands
  Хэш-таблица: имя хоста -> IP рабочей VM стенда, например @{ 'devops-s01'='20.1.2.3'; 'devops-s02'='4.5.6.7' }.
.PARAMETER MyStand
  Имя «своего» стенда: для него создаётся ярлык «DevOps — практика».
.PARAMETER ProjectPath
  Папка проекта DevOps-Training на рабочем месте.
.EXAMPLE
  .\setup-workplace.ps1 -Stands @{ 'devops-s01'='20.1.2.3' } -MyStand devops-s01
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [hashtable] $Stands,
    [Parameter(Mandatory)] [string]    $MyStand,
    [string] $ProjectPath = 'C:\Projects\DevOps\DevOps-Training',
    [string] $StandUser   = 'student',
    [string] $LocalStandKey = 'C:\DevOpsStand\keys\stand'   # ключ локального стенда Hyper-V, если он есть
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$sshDir = Join-Path $env:USERPROFILE '.ssh'
New-Item -ItemType Directory -Force $sshDir | Out-Null
$key = Join-Path $sshDir 'id_ed25519'
if (-not (Test-Path $key)) { & ssh-keygen.exe -q -t ed25519 -N '""' -C "student@$env:COMPUTERNAME" -f $key | Out-Null }

# --- ~/.ssh/config ----------------------------------------------------------
$cfg = @('# Создано setup-workplace.ps1 (курс DevOps). Стенды в Azure:')
foreach ($h in ($Stands.Keys | Sort-Object)) {
    $cfg += "Host $h", "    HostName $($Stands[$h])", "    User $StandUser", "    IdentityFile ~/.ssh/id_ed25519",
            '    StrictHostKeyChecking accept-new', '    ServerAliveInterval 30', ''
}
if (Test-Path $LocalStandKey) {
    $cfg += '# Резервный стенд на этом сервере (Hyper-V)', 'Host local-ws', '    HostName 192.168.56.10',
            "    User $StandUser", "    IdentityFile $LocalStandKey", '    StrictHostKeyChecking accept-new', ''
}
[IO.File]::WriteAllText((Join-Path $sshDir 'config'), ($cfg -join "`n") + "`n", $utf8)

# --- VS Code: язык, настройки, расширения -----------------------------------
$code = Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd'
if (-not (Test-Path $code)) { throw 'VS Code не установлен (нужна системная установка в Program Files)' }
$argv = Join-Path $env:USERPROFILE '.vscode\argv.json'
New-Item -ItemType Directory -Force (Split-Path $argv) | Out-Null
[IO.File]::WriteAllText($argv, "{`n  `"locale`": `"ru`"`n}`n", $utf8)

$local  = 'ms-ceintl.vscode-language-pack-ru', 'ms-vscode-remote.remote-ssh', 'ms-vscode-remote.remote-ssh-edit',
          'ms-vscode.remote-explorer', 'ms-vscode.powershell', 'davidanson.vscode-markdownlint', 'redhat.vscode-yaml',
          'ms-azuretools.vscode-containers', 'ms-kubernetes-tools.vscode-kubernetes-tools', 'redhat.ansible',
          'hashicorp.terraform', 'ms-python.python', 'ms-vscode.azurecli', 'github.vscode-github-actions'
# Расширения, которые VS Code сам ставит на стенд при подключении по Remote-SSH
$remote = 'ms-azuretools.vscode-containers', 'ms-kubernetes-tools.vscode-kubernetes-tools', 'redhat.vscode-yaml',
          'redhat.ansible', 'hashicorp.terraform', 'ms-python.python', 'ms-vscode.azurecli', 'ms-vscode.powershell'
foreach ($e in $local) { & $code --install-extension $e 2>&1 | Out-Null }

$settingsPath = Join-Path $env:APPDATA 'Code\User\settings.json'
New-Item -ItemType Directory -Force (Split-Path $settingsPath) | Out-Null
$platforms = [ordered]@{}; foreach ($h in $Stands.Keys) { $platforms[$h] = 'linux' }; $platforms['local-ws'] = 'linux'
$settings = [ordered]@{
    'remote.SSH.remotePlatform'      = $platforms
    'remote.SSH.defaultExtensions'   = $remote
    'remote.SSH.useLocalServer'      = $false
    'remote.SSH.connectTimeout'      = 60
    'security.workspace.trust.enabled' = $false
    'telemetry.telemetryLevel'       = 'off'
    'update.mode'                    = 'manual'
    'extensions.autoUpdate'          = $false
    'workbench.startupEditor'        = 'none'
    'terminal.integrated.defaultProfile.windows' = 'PowerShell'
    'redhat.telemetry.enabled'       = $false
}
[IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 5), $utf8)

# --- Workspace практики: папка ~/labs на своём стенде -------------------------
$practice = Join-Path $ProjectPath "Практика $MyStand.local.code-workspace"
$pw = [ordered]@{
    folders  = @(@{ name = "Стенд $MyStand (~/labs)"; uri = "vscode-remote://ssh-remote+$MyStand/home/$StandUser/labs" })
    remoteAuthority = "ssh-remote+$MyStand"
    settings = [ordered]@{ 'terminal.integrated.cwd' = "/home/$StandUser/labs"; 'files.eol' = "`n" }
}
[IO.File]::WriteAllText($practice, ($pw | ConvertTo-Json -Depth 5), $utf8)

# --- Ярлыки -------------------------------------------------------------------
$shell = New-Object -ComObject WScript.Shell
$desk  = [Environment]::GetFolderPath('Desktop')
$exe   = Join-Path $env:ProgramFiles 'Microsoft VS Code\Code.exe'
foreach ($s in @(
    @{ n = 'DevOps — материалы курса'; a = "`"$ProjectPath\DevOps-Training.code-workspace`"" },
    @{ n = "DevOps — практика ($MyStand)"; a = "`"$practice`"" })) {
    $lnk = $shell.CreateShortcut((Join-Path $desk "$($s.n).lnk"))
    $lnk.TargetPath = $exe; $lnk.Arguments = $s.a; $lnk.WorkingDirectory = $ProjectPath; $lnk.Save()
}
Write-Host "Готово. Ключ рабочего места: $key.pub (добавьте его на стенды)." -ForegroundColor Green
