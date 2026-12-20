<#
.SYNOPSIS  Включить (утром) или выключить все VM стенда.
.EXAMPLE   .\start-stop.ps1 -SubscriptionId <id> -Action start
#>
param([Parameter(Mandatory)][string]$SubscriptionId, [ValidateSet('start','deallocate')][string]$Action = 'start')
az account set --subscription $SubscriptionId
$ids = az vm list --query "[?tags.course=='devops-basic'].id" -o tsv
if ($ids) { az vm $Action --ids ($ids -split "`n") --no-wait; Write-Host "$Action отправлено для $(@($ids -split "`n").Count) VM" }
