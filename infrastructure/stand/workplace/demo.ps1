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
#>
param(
    [Parameter(Mandatory)][ValidateSet('1', '2', '3', '4')][string] $Module,
    [string] $Steps = '',
    [string] $SshHost = 'devops-t01',
    [switch] $NoSync
)
$ErrorActionPreference = 'Stop'
$scripts = @{ '1' = 'm1-docker.sh'; '2' = 'm2-kubernetes.sh'; '3' = 'm3-ansible.sh'; '4' = 'm4-terraform.sh' }
if (-not $NoSync) { & (Join-Path $PSScriptRoot 'sync-demo.ps1') -SshHost $SshHost | Out-Null }
$extra = ($Steps -split '\s+' | Where-Object { $_ -match '^(-[al]|\d+(-\d+)?)$' }) -join ' '
ssh -t $SshHost "bash ~/course/labs/demo/$($scripts[$Module]) $extra"
