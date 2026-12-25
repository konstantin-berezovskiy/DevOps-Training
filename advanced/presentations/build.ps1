<#
.SYNOPSIS
  Собирает презентации углублённого курса из moduleN.py (python-pptx) на основе шаблона AZ-401.
.EXAMPLE
  .\build.ps1
.EXAMPLE
  .\build.ps1 -Template D:\templates\AZ-401T00A-ENU-PowerPoint_01.pptx
#>
param(
    [string] $Template = 'C:\MicrosoftILT\AZ-401T00 Design and Implement Microsoft Agentic DevOps Solutions\AZ-401T00A-ENU-PowerPoint\AZ-401T00A-ENU-PowerPoint_01.pptx'
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Template)) { throw "Нет шаблона: $Template (параметр -Template)" }
python -c "import pptx" 2>$null; if ($LASTEXITCODE) { python -m pip install -q python-pptx }
$decks = [ordered]@{
    'module1.py' = 'Модуль 1 - Инструменты DevOps и Git.pptx'
    'module2.py' = 'Модуль 2 - Terraform и Ansible.pptx'
    'module3.py' = 'Модуль 3 - GitLab CI-CD.pptx'
    'module4.py' = 'Модуль 4 - Мониторинг и журналы.pptx'
    'module5.py' = 'Модуль 5 - Kubernetes.pptx'
    'final.py'   = 'Итоговая работа.pptx'
}
Push-Location $PSScriptRoot
try {
    foreach ($k in $decks.Keys) {
        Write-Host "$k -> $($decks[$k])"
        python $k $Template $decks[$k]
        if ($LASTEXITCODE) { throw "$k завершился с ошибкой" }
    }
} finally { Pop-Location }
