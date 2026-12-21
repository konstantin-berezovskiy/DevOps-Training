<#
.SYNOPSIS  Включить (утром) или выключить VM стендов.
.EXAMPLE   .\start-stop.ps1 -SubscriptionId <id> -Action start                     # все стенды курса
.EXAMPLE   .\start-stop.ps1 -SubscriptionId <id> -Action start -Students s01,s02   # только стенды слушателей
.EXAMPLE   .\start-stop.ps1 -SubscriptionId <id> -Action deallocate -Students t01  # демонстрационный стенд
#>
param([Parameter(Mandatory)][string]$SubscriptionId,
      [ValidateSet('start','deallocate')][string]$Action = 'start',
      [string[]]$Students)
az account set --subscription $SubscriptionId
$filter = "tags.course=='devops-basic'"
$Students = @($Students | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
if ($Students) { $filter += ' && (' + (($Students | ForEach-Object { "tags.student=='$_'" }) -join ' || ') + ')' }
$ids = az vm list --query "[?$filter].id" -o tsv
if ($ids) { az vm $Action --ids ($ids -split "`n") --no-wait; Write-Host "$Action отправлено для $(@($ids -split "`n").Count) VM" }
else { Write-Warning 'VM не найдены' }
