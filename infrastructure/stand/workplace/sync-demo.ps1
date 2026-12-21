<#
.SYNOPSIS
  Копирует на стенд материалы лабораторных: labs/ (файлы, решения, демо-скрипты) и описания
  (courseware/labs-site/docs). На стенде они появляются в ~/course/labs и ~/course/docs (каталог ~/labs, где работают «как слушатель», не трогается).
.EXAMPLE
  .\sync-demo.ps1                       # на стенд devops-t01
.EXAMPLE
  .\sync-demo.ps1 -SshHost devops-s01 -Clean
.EXAMPLE
  .\sync-demo.ps1 -Course advanced     # углублённый курс: advanced/labs и описания -> ~/course/advanced
#>
param(
    [string] $SshHost = 'devops-t01',
    [ValidateSet('basic', 'advanced')] [string] $Course = 'basic',
    [string] $RemoteDir,
    [switch] $Clean          # удалить старую копию перед распаковкой
)
if (-not $RemoteDir) { $RemoteDir = if ($Course -eq 'advanced') { 'course/advanced' } else { 'course' } }
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$tar = Join-Path $env:TEMP "devops-labs-$PID.tar"
try {
    # Файлы для Linux в рабочем дереве уже с LF (.gitattributes), поэтому копируем как есть
    $src = if ($Course -eq 'advanced') { Join-Path $root 'advanced' } else { $root }
    $excl = @('--exclude=.terraform', '--exclude=*.tfstate*', '--exclude=__pycache__', '--exclude=bin', '--exclude=obj', '--exclude=.venv')
    # Углублённый курс: файлы, которые создаёт слушатель (инвентарь от Terraform, переменные, пароли GitLab)
    if ($Course -eq 'advanced') { $excl += '--exclude=terraform.tfvars', '--exclude=lab2/ansible/inventory.ini', '--exclude=.env', '--exclude=state.hcl' }
    & "$env:SystemRoot\System32\tar.exe" -cf $tar -C $src @excl labs -C (Join-Path $src 'courseware\labs-site') docs
    if ($LASTEXITCODE) { throw 'tar завершился с ошибкой' }
    $prep = if ($Clean) { "rm -rf ~/$RemoteDir/labs ~/$RemoteDir/docs; " } else { '' }
    scp -q $tar "${SshHost}:/tmp/devops-labs.tar"
    if ($LASTEXITCODE) { throw "scp на $SshHost завершился с ошибкой" }
    ssh -o ClearAllForwardings=yes $SshHost "${prep}mkdir -p ~/$RemoteDir && tar -xf /tmp/devops-labs.tar -C ~/$RemoteDir && rm -f /tmp/devops-labs.tar && find ~/$RemoteDir/labs -name '*.sh' -exec chmod +x {} + && (chmod +x ~/$RemoteDir/labs/lab1/hooks/* 2>/dev/null; true) && du -sh ~/$RemoteDir/labs ~/$RemoteDir/docs"
    if ($LASTEXITCODE) { throw "ssh $SshHost завершился с ошибкой" }
    Write-Host "Готово: ${SshHost}:~/$RemoteDir/labs"
} finally { Remove-Item $tar -ErrorAction SilentlyContinue }
