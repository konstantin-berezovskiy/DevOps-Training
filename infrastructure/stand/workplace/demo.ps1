<#
.SYNOPSIS
  Запуск демонстрации модуля на стенде с ноутбука преподавателя: копирует свежие labs/ на стенд
  и открывает скрипт labs/demo/mN-*.sh в интерактивном ssh-сеансе.
.EXAMPLE
  .\demo.ps1 -Module 1               # все шаги модуля 1 на devops-t01
.EXAMPLE
  .\demo.ps1 -Module 2 -Steps 3-4    # шаги 3–4 модуля 2
.EXAMPLE
  .\demo.ps1 -Module 1 -Steps '-l' -NoSync   # список шагов
.EXAMPLE
  .\demo.ps1 -Course advanced -Module 5      # углублённый курс: advanced/labs/demo/m5-kubernetes.sh
#>
param(
    [Parameter(Mandatory)][ValidateSet('1', '2', '3', '4', '5')][string] $Module,
    [ValidateSet('basic', 'advanced')][string] $Course = 'basic',
    [string] $Steps = '',
    [string] $SshHost = 'devops-t01',
    [switch] $NoSync
)
$ErrorActionPreference = 'Stop'
if ($Course -eq 'advanced') {
    $scripts = @{ '1' = 'm1-git.sh'; '2' = 'm2-iac.sh'; '3' = 'm3-gitlab-ci.sh'; '4' = 'm4-monitoring.sh'; '5' = 'm5-kubernetes.sh' }
    $dir = 'course/advanced/labs/demo'
} else {
    $scripts = @{ '1' = 'm1-docker.sh'; '2' = 'm2-kubernetes.sh'; '3' = 'm3-ansible.sh'; '4' = 'm4-terraform.sh' }
    $dir = 'course/labs/demo'
}
if (-not $scripts.ContainsKey($Module)) { throw "В курсе $Course нет модуля $Module" }
if (-not $NoSync) { & (Join-Path $PSScriptRoot 'sync-demo.ps1') -SshHost $SshHost -Course $Course | Out-Null }
$extra = ($Steps -split '\s+' | Where-Object { $_ -match '^(-[al]|\d+(-\d+)?)$' }) -join ' '
ssh -t -o ClearAllForwardings=yes $SshHost "bash ~/$dir/$($scripts[$Module]) $extra"
