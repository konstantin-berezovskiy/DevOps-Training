<#
.SYNOPSIS
  Развёртывание стендов курса из Bicep. Настройки — ..\stands.tfvars.json (те же, что у Terraform).

.DESCRIPTION
  Для каждого стенда создаёт (или берёт из out\<логин>) ключ «рабочая VM -> узлы» и пароль слушателя
  и запускает main.bicep. Карточки доступа: out\access.csv. Каталог out не попадает в Git.
  На существующей VM пароль, ключ и cloud-init не меняются: для переустановки сначала удалите стенд (..\azcli\remove-stand.ps1).

.EXAMPLE
  .\deploy.ps1 -SubscriptionId <id>                   # все стенды из файла
.EXAMPLE
  .\deploy.ps1 -SubscriptionId <id> -Students s01 -WhatIf   # только показать изменения
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $SubscriptionId,
    [string]   $ConfigPath = (Join-Path $PSScriptRoot '..\stands.tfvars.json'),
    [string[]] $Students,
    [string]   $OutDir = (Join-Path $PSScriptRoot 'out'),
    [string]   $TemplateFile = (Join-Path $PSScriptRoot 'main.bicep'),   # можно указать собранный ARM JSON (az bicep build)
    [switch]   $WhatIf
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not (Test-Path $ConfigPath)) { throw "Нет $ConfigPath. Скопируйте stands.example.tfvars.json и укажите свои адреса." }
$cfg = [IO.File]::ReadAllText((Resolve-Path $ConfigPath).Path) | ConvertFrom-Json
$names = @($cfg.stands.PSObject.Properties.Name)
if ($Students) {
    $Students = $Students -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
    foreach ($s in $Students) { if ($names -notcontains $s) { throw "Стенда $s нет в $ConfigPath" } }
    $names = $Students
}
foreach ($s in $names) { if ($s -cnotmatch '^[a-z0-9]{1,10}$') { throw "Логин '$s': строчные латинские буквы и цифры, до 10 символов" } }
$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
$instructorKeys = @(Get-ChildItem (Join-Path $PSScriptRoot '..\azcli\keys') -Filter *.pub | ForEach-Object { [IO.File]::ReadAllText($_.FullName).Trim() })

function New-Password {
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $pick = { param($set) $b = New-Object byte[] 4; $rng.GetBytes($b); $set[[int]([BitConverter]::ToUInt32($b, 0) % $set.Length)] }
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#%+-='
    $chars = @(foreach ($s in $sets) { 1..3 | ForEach-Object { & $pick $s } }) + @(1..4 | ForEach-Object { & $pick (-join $sets) })
    -join ($chars | Sort-Object { $b = New-Object byte[] 4; $rng.GetBytes($b); [BitConverter]::ToUInt32($b, 0) })
}

if (-not $WhatIf) {
    # Нужны лабораторным: у слушателей нет прав регистрировать поставщиков самим
    foreach ($ns in 'Microsoft.Compute', 'Microsoft.Network', 'Microsoft.Storage', 'Microsoft.ContainerRegistry', 'Microsoft.DevTestLab') {
        az provider register --namespace $ns --subscription $SubscriptionId --only-show-errors
        if ($LASTEXITCODE) { throw "Не удалось зарегистрировать $ns" }
    }
}

$access = @('student;ssh;password;workstation_ip;fqdn;nodes;lab_resource_group')
foreach ($s in $names) {
    Write-Host "`n=== $s ===" -ForegroundColor Cyan
    $st = $cfg.stands.$s
    $dir = Join-Path $OutDir $s
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $key = Join-Path $dir 'id_ed25519'
    if (-not (Test-Path $key)) {
        $empty = if ($PSVersionTable.PSVersion -ge [version]'7.3') { '' } else { '""' }
        & ssh-keygen -q -t ed25519 -N $empty -C "devops-$s" -f $key
        if ($LASTEXITCODE) { throw 'ssh-keygen завершился с ошибкой' }
    }
    $pwFile = Join-Path $dir 'password.txt'
    if (-not (Test-Path $pwFile)) { [IO.File]::WriteAllText($pwFile, (New-Password), $utf8) }
    $password = [IO.File]::ReadAllText($pwFile).Trim()
    $privateKey = [IO.File]::ReadAllText($key) -replace "`r`n", "`n"

    $values = @{
        student            = $s
        location           = $st.location
        allowedSourceCidrs = @(if ($st.allowed_source_cidrs) { $st.allowed_source_cidrs } else { $cfg.allowed_source_cidrs })
        quizSourceCidrs    = @(if ($st.quiz_source_cidrs) { $st.quiz_source_cidrs })
        instructorKeys     = $instructorKeys
        adminPassword      = $password
        nodePrivateKeyB64  = [Convert]::ToBase64String($utf8.GetBytes($privateKey))
        nodePublicKey      = [IO.File]::ReadAllText("$key.pub").Trim()
    }
    # Необязательные общие настройки: имена как в Terraform
    $map = @{ prefix = 'prefix'; admin_username = 'adminUsername'; workstation_size = 'workstationSize'; node_size = 'nodeSize'; node_count = 'nodeCount'
              web_ports = 'webPorts'; shutdown_time = 'shutdownTime'; shutdown_timezone = 'shutdownTimezone'; advanced = 'advanced'; tags = 'tags' }
    foreach ($k in $map.Keys) { if ($cfg.PSObject.Properties[$k]) { $values[$map[$k]] = $cfg.$k } }
    $parameters = @{}
    foreach ($k in $values.Keys) { $parameters[$k] = @{ value = $values[$k] } }
    $file = Join-Path $dir 'parameters.tmp.json'      # содержит секреты, удаляется сразу после запуска
    try {
        [IO.File]::WriteAllText($file, (@{
            '$schema' = 'https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#'
            contentVersion = '1.0.0.0'; parameters = $parameters } | ConvertTo-Json -Depth 10), $utf8)
        $common = @('--subscription', $SubscriptionId, '--location', $st.location, '--name', "devops-stand-$s",
                    '--template-file', $TemplateFile, '--parameters', "@$file", '--only-show-errors')
        if ($WhatIf) { az deployment sub what-if @common; if ($LASTEXITCODE) { throw "what-if для $s завершился с ошибкой" }; continue }
        $out = az deployment sub create @common --query properties.outputs -o json
        if ($LASTEXITCODE) { throw "Развёртывание $s завершилось с ошибкой (подробности выше и в портале: Подписка -> Развёртывания)" }
    } finally { Remove-Item $file -ErrorAction SilentlyContinue }
    $o = ($out | Out-String | ConvertFrom-Json)
    $ip = $o.workstationIp.value
    $user = if ($cfg.PSObject.Properties['admin_username']) { $cfg.admin_username } else { 'student' }
    $access += "$s;ssh $user@$ip;$password;$ip;$($o.workstationFqdn.value);$($o.nodeIps.value -join ',');$($o.labResourceGroup.value)"
    Write-Host "Готово: $ip ($($o.workstationFqdn.value))" -ForegroundColor Green
}
if (-not $WhatIf) {
    $csv = Join-Path $OutDir 'access.csv'
    [IO.File]::WriteAllText($csv, ($access -join "`n") + "`n", $utf8)
    Write-Host "`nКарточки доступа: $csv (содержат пароли, не публикуйте)" -ForegroundColor Yellow
    Write-Host 'ПО ставится ещё 20-30 минут. Проверка на рабочей VM: cat /var/lib/devops-course-ready /var/lib/devops-advanced-ready'
}
