<#
.SYNOPSIS
  Рабочая область VS Code и ярлык для углублённого курса на локальном стенде Hyper-V (узел local-ws).
  Запускать на сервере слушателя от имени его пользователя. Настройки VS Code и ssh не меняет.
  Описания и файлы на рабочую VM копирует sync-local.ps1 (~/course/advanced).
.EXAMPLE
  .\add-local-practice.ps1
#>
param(
    [string] $ProjectPath = 'C:\Projects\DevOps\DevOps-Training',
    [string] $SshHost     = 'local-ws',
    [string] $StandUser   = 'student'
)
$ErrorActionPreference = 'Stop'
$base = "vscode-remote://ssh-remote+$SshHost/home/$StandUser"
$file = Join-Path $ProjectPath 'Практика углублённый локальный стенд.local.code-workspace'
$ws = [ordered]@{
    folders  = @(
        [ordered]@{ name = 'Локальный стенд (~/advanced)'; uri = "$base/advanced" },
        [ordered]@{ name = 'Описания ЛР (углублённый)'; uri = "$base/course/advanced/docs" },
        [ordered]@{ name = 'Файлы и решения ЛР (углублённый)'; uri = "$base/course/advanced/labs" })
    remoteAuthority = "ssh-remote+$SshHost"
    settings = [ordered]@{
        'terminal.integrated.cwd' = "/home/$StandUser/advanced"; 'files.eol' = "`n"
        'markdown.preview.breaks' = $true
        'workbench.editorAssociations' = @{ '**/course/advanced/docs/**/*.md' = 'vscode.markdown.preview.editor' }
    }
}
[IO.File]::WriteAllText($file, ($ws | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
$lnk = (New-Object -ComObject WScript.Shell).CreateShortcut(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'DevOps углублённый — локальный стенд (Hyper-V).lnk'))
$lnk.TargetPath = Join-Path $env:ProgramFiles 'Microsoft VS Code\Code.exe'
$lnk.Arguments = "`"$file`""; $lnk.WorkingDirectory = $ProjectPath; $lnk.Save()
Write-Host "Готово: $file"
