<#
.SYNOPSIS
  Копирует материалы лабораторных работ (папка labs/ проекта) на стенд для демонстрации.
  На стенде они появляются в ~/course/labs (каталог ~/labs, где работают «как слушатель», не трогается).
.EXAMPLE
  .\sync-demo.ps1                       # на стенд devops-t01
.EXAMPLE
  .\sync-demo.ps1 -SshHost devops-s01 -Clean
#>
param(
    [string] $SshHost = 'devops-t01',
    [string] $RemoteDir = 'course',
    [switch] $Clean          # удалить старую копию перед распаковкой
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$tar = Join-Path $env:TEMP "devops-labs-$PID.tar"
try {
    # Файлы для Linux в рабочем дереве уже с LF (.gitattributes), поэтому копируем как есть
    & "$env:SystemRoot\System32\tar.exe" -cf $tar -C $root `
        --exclude=.terraform --exclude='*.tfstate*' --exclude=__pycache__ --exclude=bin --exclude=obj labs
    if ($LASTEXITCODE) { throw 'tar завершился с ошибкой' }
    $prep = if ($Clean) { "rm -rf ~/$RemoteDir/labs; " } else { '' }
    scp -q $tar "${SshHost}:/tmp/devops-labs.tar"
    if ($LASTEXITCODE) { throw "scp на $SshHost завершился с ошибкой" }
    ssh $SshHost "${prep}mkdir -p ~/$RemoteDir && tar -xf /tmp/devops-labs.tar -C ~/$RemoteDir && rm -f /tmp/devops-labs.tar && find ~/$RemoteDir/labs -name '*.sh' -exec chmod +x {} + && du -sh ~/$RemoteDir/labs"
    if ($LASTEXITCODE) { throw "ssh $SshHost завершился с ошибкой" }
    Write-Host "Готово: ${SshHost}:~/$RemoteDir/labs"
} finally { Remove-Item $tar -ErrorAction SilentlyContinue }
