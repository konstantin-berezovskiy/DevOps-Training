<#
.SYNOPSIS
  Развёртывание лабораторного стенда курса «DevOps для инженеров. Базовый уровень» в Azure
  средствами Azure CLI (без Terraform). Работает в PowerShell 5.1/7 на Windows, в pwsh на Linux/macOS
  и в Azure Cloud Shell.

.DESCRIPTION
  На каждого слушателя создаётся:
    <prefix>-<логин>-stand-rg : VNet 10.10.0.0/16, NSG, рабочая VM (Docker, Minikube, Ansible, Terraform, az)
                                с публичным IP и 2 управляемых узла node1/node2 (только внутренний IP)
    <prefix>-<логин>-lab-rg   : песочница; managed identity рабочей VM получает на неё роль Contributor
  Установка ПО — cloud-init + ..\scripts\install-workstation.sh / install-node.sh.

.EXAMPLE
  az login
  .\deploy-stand.ps1 -SubscriptionId <id> -Students s01,s02 -AllowedSourceCidr 203.0.113.10/32
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]   $SubscriptionId,
    [Parameter(Mandatory)] [string[]] $Students,
    [Parameter(Mandatory)] [string[]] $AllowedSourceCidr,
    [string] $Location        = 'westeurope',
    [string] $Prefix          = 'devops',
    [string] $AdminUser       = 'student',
    [string] $WorkstationSize = 'Standard_D4s_v5',
    [string] $NodeSize        = 'Standard_B2s',
    [int]    $NodeCount       = 2,
    [string] $ShutdownUtc     = '1430',          # HHMM в UTC; пусто — без автоотключения
    [string[]] $InstructorKeyPath = @(Get-ChildItem (Join-Path $PSScriptRoot 'keys') -Filter *.pub -ErrorAction SilentlyContinue | ForEach-Object FullName),  # открытые ключи преподавателя и рабочих мест (.pub), по умолчанию azcli\keys\*.pub
    [string] $OutDir          = (Join-Path $PSScriptRoot 'out')
)
$ErrorActionPreference = 'Stop'
$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)   # .NET-методы не знают текущий каталог PowerShell
$Image   = 'Canonical:ubuntu-24_04-lts:server:latest'
$Scripts = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts'
$Utf8    = New-Object System.Text.UTF8Encoding($false)   # без BOM: важно для cloud-init

function Invoke-Az {
    # Запуск az с проверкой кода возврата; вывод JSON разбирается в объект
    # Повтор при сбоях сети/DNS (все вызовы идемпотентны, кроме vm create — у него свой повтор)
    for ($n = 1; $n -le 8; $n++) {
        $out = & az @args --only-show-errors
        if ($LASTEXITCODE -eq 0 -or ($args[0] -eq 'vm' -and $args[1] -eq 'create')) { break }
        Start-Sleep 20
    }
    if ($LASTEXITCODE -ne 0) {
        # Секреты (пароль, custom-data) в сообщение об ошибке не выводим
        $shown = for ($i = 0; $i -lt $args.Count; $i++) {
            if ($i -gt 0 -and "$($args[$i-1])" -in @('--admin-password', '--custom-data')) { '***' } else { $args[$i] }
        }
        throw "az $($shown -join ' ') завершилась с кодом $LASTEXITCODE"
    }
    if ($out) { try { return ($out | Out-String | ConvertFrom-Json) } catch { return $out } }
}
function New-VmWithRetry([string]$rg, [string]$name, [string[]]$azArgs) {
    # Azure иногда отвечает троттлингом при массовом создании дисков из образа
    # (RequestsLimitReached): удаляем недосозданную VM и её диск, ждём и повторяем
    for ($try = 1; ; $try++) {
        try { return (Invoke-Az vm create -g $rg -n $name @azArgs) }
        catch {
            if ($try -ge 3) { throw }
            Write-Warning "Создание $name не удалось (попытка $try), повтор через 60 с"
            & az vm delete -g $rg -n $name --yes --only-show-errors 2>$null
            $disks = & az disk list -g $rg --query "[?starts_with(name,'$name')].id" -o tsv
            if ($disks) { & az disk delete --ids ($disks -split "`n") --yes --only-show-errors }
            Start-Sleep 60
        }
    }
}
function New-Password {
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#%+-='
    $chars = foreach ($s in $sets) { 1..3 | ForEach-Object { $s[(Get-Random -Maximum $s.Length)] } }
    $all = -join $sets
    $chars += 1..4 | ForEach-Object { $all[(Get-Random -Maximum $all.Length)] }
    -join ($chars | Sort-Object { Get-Random })
}
function Read-Lf([string]$path) { ([IO.File]::ReadAllText($path)) -replace "`r`n", "`n" }
function Indent([string]$text, [int]$n) { ($text.TrimEnd("`n") -split "`n" | ForEach-Object { (' ' * $n) + $_ }) -join "`n" }
function B64([string]$text) { [Convert]::ToBase64String($Utf8.GetBytes($text)) }

foreach ($s in $Students) { if ($s -notmatch '^[a-z0-9]{1,10}$') { throw "Логин '$s': только строчные латинские буквы и цифры, до 10 символов" } }
if (-not (Get-Command ssh-keygen -ErrorAction SilentlyContinue)) { throw 'Нужен ssh-keygen (OpenSSH Client)' }

Invoke-Az account set --subscription $SubscriptionId | Out-Null
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$wsScript   = Read-Lf (Join-Path $Scripts 'install-workstation.sh')
$nodeScript = Read-Lf (Join-Path $Scripts 'install-node.sh')
foreach ($p in $InstructorKeyPath) { if (-not (Test-Path $p)) { throw "Нет файла ключа $p" } }
$access = @('student;ssh;password;workstation_ip;fqdn;nodes;lab_resource_group')

# Поставщики ресурсов для ЛР (ACR, Storage для состояния Terraform). Удостоверения слушателей
# имеют права только на свои группы и зарегистрировать их не могут — делаем это заранее.
foreach ($ns in 'Microsoft.Compute', 'Microsoft.Network', 'Microsoft.Storage', 'Microsoft.ContainerRegistry') {
    Invoke-Az provider register --namespace $ns | Out-Null
}

foreach ($s in $Students) {
    $base   = "$Prefix-$s"
    $rg     = "$base-stand-rg"
    $labRg  = "$base-lab-rg"
    $tags   = @('course=devops-basic', "student=$s")
    $nodeIps = 1..$NodeCount | ForEach-Object { "10.10.1.$(10 + $_)" }
    Write-Host "`n=== Слушатель $s ===" -ForegroundColor Cyan

    # --- Ключ для Ansible (рабочая VM -> узлы) и пароль ----------------------
    $keyDir = Join-Path $OutDir $s
    New-Item -ItemType Directory -Force -Path $keyDir | Out-Null
    $key = Join-Path $keyDir 'id_ed25519'
    if (-not (Test-Path $key)) {
        # Пустая парольная фраза: в PowerShell 5.1 пустая строка не передаётся программе, нужно '""'
        $empty = if ($PSVersionTable.PSVersion -ge [version]'7.3') { '' } else { '""' }
        & ssh-keygen -q -t ed25519 -N $empty -C "devops-$s" -f $key | Out-Null
    }
    $priv = Read-Lf $key; $pub = (Read-Lf "$key.pub").Trim()
    $password = New-Password

    # --- Группы ресурсов, сеть ----------------------------------------------
    Write-Host 'Группы ресурсов и сеть...'
    Invoke-Az group create -n $rg -l $Location --tags @tags | Out-Null
    $lab = Invoke-Az group create -n $labRg -l $Location --tags @tags
    Invoke-Az network nsg create -g $rg -n "$base-nsg" --tags @tags | Out-Null
    Invoke-Az network nsg rule create -g $rg --nsg-name "$base-nsg" -n ssh-from-classroom --priority 100 `
        --access Allow --protocol Tcp --direction Inbound --destination-port-ranges 22 `
        --source-address-prefixes @AllowedSourceCidr | Out-Null
    Invoke-Az network nsg rule create -g $rg --nsg-name "$base-nsg" -n web-from-classroom --priority 110 `
        --access Allow --protocol Tcp --direction Inbound --destination-port-ranges 80 8080 5000 5106 5200 `
        --source-address-prefixes @AllowedSourceCidr | Out-Null
    Invoke-Az network vnet create -g $rg -n "$base-vnet" --address-prefixes 10.10.0.0/16 `
        --subnet-name lab --subnet-prefixes 10.10.1.0/24 --network-security-group "$base-nsg" --tags @tags | Out-Null
    # Новые VNet в Azure (с 31.03.2026) создаются с приватными подсетями без исходящего интернета.
    # Узлам без публичного IP он нужен (apt, Docker в ЛР 3) — даём его через NAT Gateway.
    Invoke-Az network public-ip create -g $rg -n "$base-nat-ip" --sku Standard --tags @tags | Out-Null
    Invoke-Az network nat gateway create -g $rg -n "$base-nat" --public-ip-addresses "$base-nat-ip" `
        --idle-timeout 10 --tags @tags | Out-Null
    Invoke-Az network vnet subnet update -g $rg --vnet-name "$base-vnet" -n lab --nat-gateway "$base-nat" | Out-Null

    # --- cloud-init -----------------------------------------------------------
    $inventory = "# Инвентарь ЛР 3 (сгенерирован стендом)`n[web]`n" +
        (($nodeIps | ForEach-Object -Begin { $i = 0 } -Process { $i++; "node$i ansible_host=$_" }) -join "`n") +
        "`n`n[all:vars]`nansible_user=$AdminUser`nansible_ssh_private_key_file=~/.ssh/id_ed25519`nansible_python_interpreter=/usr/bin/python3`n"
    $hosts = ($nodeIps | ForEach-Object -Begin { $i = 0 } -Process { $i++; "$_ node$i" }) -join "`n"
    $wsCloudInit = @"
#cloud-config
hostname: workstation
write_files:
  - path: /home/$AdminUser/.ssh/id_ed25519
    permissions: "0600"
    defer: true
    owner: ${AdminUser}:${AdminUser}
    encoding: b64
    content: $(B64 $priv)
  - path: /home/$AdminUser/.ssh/id_ed25519.pub
    permissions: "0644"
    defer: true
    owner: ${AdminUser}:${AdminUser}
    content: $pub
  - path: /home/$AdminUser/labs/lab3/inventory.ini
    defer: true
    owner: ${AdminUser}:${AdminUser}
    encoding: b64
    content: $(B64 $inventory)
  - path: /home/$AdminUser/.ssh/config
    permissions: "0600"
    defer: true
    owner: ${AdminUser}:${AdminUser}
    content: |
      Host node* 10.10.1.*
        StrictHostKeyChecking accept-new
  - path: /etc/hosts
    append: true
    content: |
$(Indent $hosts 6)
  - path: /etc/profile.d/devops-lab-env.sh
    content: |
      export LAB_RESOURCE_GROUP="$labRg"
      export ARM_USE_MSI=true
      export ARM_SUBSCRIPTION_ID="$SubscriptionId"
  - path: /opt/devops-course/install-workstation.sh
    permissions: "0755"
    encoding: b64
    content: $(B64 $wsScript)
runcmd:
  - [bash, -c, "/opt/devops-course/install-workstation.sh $AdminUser > /var/log/devops-course-install.log 2>&1"]
  - [bash, -c, "chown -R ${AdminUser}:${AdminUser} /home/$AdminUser"]
"@ -replace "`r`n", "`n"
    $nodeCloudInit = @"
#cloud-config
write_files:
  - path: /opt/devops-course/install-node.sh
    permissions: "0755"
    encoding: b64
    content: $(B64 $nodeScript)
runcmd:
  - [bash, -c, "/opt/devops-course/install-node.sh $AdminUser > /var/log/devops-course-install.log 2>&1"]
"@ -replace "`r`n", "`n"
    $wsCi = Join-Path $keyDir 'workstation.cloud-init.yaml'; [IO.File]::WriteAllText($wsCi, $wsCloudInit, $Utf8)
    $ndCi = Join-Path $keyDir 'node.cloud-init.yaml';        [IO.File]::WriteAllText($ndCi, $nodeCloudInit, $Utf8)
    $keys = @("$key.pub") + @($InstructorKeyPath)

    # --- Рабочая VM ----------------------------------------------------------
    Write-Host 'Рабочая VM workstation (3-5 мин)...'
    $label = "$base-ws-" + -join ((48..57) + (97..122) | Get-Random -Count 5 | ForEach-Object { [char]$_ })
    Invoke-Az network public-ip create -g $rg -n "$base-ws-pip" --sku Standard --allocation-method Static `
        --dns-name $label --tags @tags | Out-Null
    Invoke-Az network nic create -g $rg -n "$base-ws-nic" --vnet-name "$base-vnet" --subnet lab `
        --private-ip-address 10.10.1.10 --public-ip-address "$base-ws-pip" --tags @tags | Out-Null
    $wsArgs = @('--computer-name', 'workstation', '--image', $Image, '--size', $WorkstationSize,
        '--nics', "$base-ws-nic", '--admin-username', $AdminUser, '--admin-password', $password,
        '--authentication-type', 'all', '--ssh-key-values') + $keys + @('--custom-data', $wsCi, '--assign-identity',
        '--os-disk-size-gb', '64', '--storage-sku', 'Premium_LRS', '--tags') + $tags
    $ws = New-VmWithRetry $rg "$base-ws" $wsArgs
    $principal = (Invoke-Az vm show -g $rg -n "$base-ws" --query identity.principalId -o json)
    for ($try = 1; ; $try++) {   # удостоверение реплицируется в Entra ID не мгновенно
        try {
            Invoke-Az role assignment create --assignee-object-id $principal --assignee-principal-type ServicePrincipal `
                --role Contributor --scope $lab.id | Out-Null; break
        } catch { if ($try -ge 6) { throw }; Write-Host "  назначение роли: повтор через 20 с ($try)"; Start-Sleep 20 }
    }

    # --- Узлы -----------------------------------------------------------------
    for ($i = 1; $i -le $NodeCount; $i++) {
        Write-Host "Узел node$i..."
        Invoke-Az network nic create -g $rg -n "$base-node$i-nic" --vnet-name "$base-vnet" --subnet lab `
            --private-ip-address $nodeIps[$i - 1] --tags @tags | Out-Null
        $nodeArgs = @('--computer-name', "node$i", '--image', $Image, '--size', $NodeSize,
            '--nics', "$base-node$i-nic", '--admin-username', $AdminUser, '--authentication-type', 'ssh',
            '--ssh-key-values', "$key.pub", '--custom-data', $ndCi, '--storage-sku', 'StandardSSD_LRS', '--tags') + $tags
        New-VmWithRetry $rg "$base-node$i" $nodeArgs | Out-Null
    }

    # --- Автоотключение ---------------------------------------------------------
    if ($ShutdownUtc) {
        foreach ($vm in @("$base-ws") + (1..$NodeCount | ForEach-Object { "$base-node$_" })) {
            Invoke-Az vm auto-shutdown -g $rg -n $vm --time $ShutdownUtc | Out-Null
        }
    }

    $fqdn = Invoke-Az network public-ip show -g $rg -n "$base-ws-pip" --query dnsSettings.fqdn -o json
    $access += "$s;ssh $AdminUser@$($ws.publicIpAddress);$password;$($ws.publicIpAddress);$fqdn;$($nodeIps -join ',');$labRg"
    Remove-Item $wsCi, $ndCi   # содержат закрытый ключ
    Write-Host "Готово: $($ws.publicIpAddress)  ($fqdn)" -ForegroundColor Green
}

$csv = Join-Path $OutDir 'access.csv'
[IO.File]::WriteAllText($csv, ($access -join "`n") + "`n", $Utf8)
Write-Host "`nКарточки доступа: $csv  (содержат пароли, не публикуйте)" -ForegroundColor Yellow
Write-Host 'Установка ПО на VM идёт 8-12 минут после создания. Проверка: ssh student@<ip> cat /var/lib/devops-course-ready'
