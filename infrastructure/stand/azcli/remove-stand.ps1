<#
.SYNOPSIS  Удаление стенда курса: все группы ресурсов с тегом course=devops-basic (или только указанных слушателей).
.EXAMPLE   .\remove-stand.ps1 -SubscriptionId <id>            # все слушатели
           .\remove-stand.ps1 -SubscriptionId <id> -Students s01
#>
param([Parameter(Mandatory)][string]$SubscriptionId, [string[]]$Students, [switch]$NoWait)
$ErrorActionPreference = 'Stop'
az account set --subscription $SubscriptionId
$query = "[?tags.course=='devops-basic'].{name:name, student:tags.student}"
$groups = az group list --query $query -o json | ConvertFrom-Json
if ($Students) { $groups = $groups | Where-Object { $Students -contains $_.student } }
if (-not $groups) { Write-Host 'Групп стенда не найдено.'; return }
$groups | ForEach-Object { Write-Host "Удаляю $($_.name)" }
foreach ($g in $groups) {
    if ($NoWait) { az group delete -n $g.name --yes --no-wait } else { az group delete -n $g.name --yes }
}
Write-Host 'Готово. Проверка:' ; az group list --query $query -o table
