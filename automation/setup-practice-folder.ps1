<#
.SYNOPSIS
  Собирает папку practice/ («DevOps — практика» в рабочей области DevOps-Training):
  ссылки (junction, права администратора не нужны) на описания лабораторных работ,
  файлы и решения, демо-скрипты. Повторный запуск безопасен.
#>
param([string] $RootPath = (Join-Path $PSScriptRoot '..'))
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $RootPath).Path
$practice = Join-Path $root 'practice'
New-Item -ItemType Directory -Force $practice | Out-Null
$links = [ordered]@{
    '1. Описания лабораторных работ' = 'courseware\labs-site\docs'
    '2. Демо-скрипты'                = 'labs\demo'
    '3. Файлы и решения'             = 'labs'
}
foreach ($name in $links.Keys) {
    $link = Join-Path $practice $name
    $target = Join-Path $root $links[$name]
    if (Test-Path $link) { continue }
    New-Item -ItemType Junction -Path $link -Target $target | Out-Null
    Write-Host "$name -> $($links[$name])"
}
