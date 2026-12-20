#Requires -RunAsAdministrator
<#
  Подготовка сервера Windows Server 2019 слушателя к запуску стенда курса
  «DevOps для инженеров. Базовый уровень» (Vagrant + Hyper-V).

  Создаёт внутренний коммутатор LabNAT с NAT в Интернет и DHCP-сервер
  с резервированием IP по MAC-адресам из Vagrantfile:
    workstation 192.168.56.10, node1 .11, node2 .12, node3 .13, node4 .14

  Запуск (PowerShell от администратора):
    .\setup-hyperv-host.ps1 -DnsServer 8.8.8.8
  Первый запуск может потребовать перезагрузку (установка ролей) — затем запустите скрипт ещё раз.
#>
param(
    [string]$SwitchName = 'LabNAT',
    [string]$Prefix     = '192.168.56',
    [string[]]$DnsServer = @('8.8.8.8', '1.1.1.1')
)
$ErrorActionPreference = 'Stop'

# 1. Роли Hyper-V и DHCP
$features = 'Hyper-V', 'Hyper-V-PowerShell', 'RSAT-Hyper-V-Tools', 'DHCP', 'RSAT-DHCP'
$res = Install-WindowsFeature -Name $features -IncludeManagementTools
if ($res.RestartNeeded -eq 'Yes') {
    Write-Warning 'Роли установлены. Перезагрузите сервер и запустите скрипт повторно.'
    return
}

# 2. Внутренний коммутатор + NAT
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name $SwitchName -SwitchType Internal | Out-Null
}
$ifAlias = "vEthernet ($SwitchName)"
if (-not (Get-NetIPAddress -InterfaceAlias $ifAlias -IPAddress "$Prefix.1" -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias $ifAlias -IPAddress "$Prefix.1" -PrefixLength 24 | Out-Null
}
if (-not (Get-NetNat -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-NetNat -Name $SwitchName -InternalIPInterfaceAddressPrefix "$Prefix.0/24" | Out-Null
}

# 3. DHCP только на интерфейсе LabNAT
Set-DhcpServerv4Binding -InterfaceAlias $ifAlias -BindingState $true
Get-NetAdapter | Where-Object Name -ne $ifAlias | ForEach-Object {
    Set-DhcpServerv4Binding -InterfaceAlias $_.Name -BindingState $false -ErrorAction SilentlyContinue
}
$scopeId = "$Prefix.0"
if (-not (Get-DhcpServerv4Scope -ScopeId $scopeId -ErrorAction SilentlyContinue)) {
    Add-DhcpServerv4Scope -Name 'DevOps Lab' -StartRange "$Prefix.100" -EndRange "$Prefix.200" `
        -SubnetMask 255.255.255.0 -LeaseDuration 1.00:00:00
}
Set-DhcpServerv4OptionValue -ScopeId $scopeId -Router "$Prefix.1" -DnsServer $DnsServer -Force

# Резервирования: MAC совпадают с hv.mac в Vagrantfile
$reservations = [ordered]@{
    workstation = @{ Ip = "$Prefix.10"; Mac = '00-15-5D-38-01-00' }
    node1       = @{ Ip = "$Prefix.11"; Mac = '00-15-5D-38-01-01' }
    node2       = @{ Ip = "$Prefix.12"; Mac = '00-15-5D-38-01-02' }
    node3       = @{ Ip = "$Prefix.13"; Mac = '00-15-5D-38-01-03' }
    node4       = @{ Ip = "$Prefix.14"; Mac = '00-15-5D-38-01-04' }
}
foreach ($name in $reservations.Keys) {
    $r = $reservations[$name]
    if (-not (Get-DhcpServerv4Reservation -ScopeId $scopeId -ErrorAction SilentlyContinue | Where-Object IPAddress -eq $r.Ip)) {
        Add-DhcpServerv4Reservation -ScopeId $scopeId -IPAddress $r.Ip -ClientId $r.Mac -Name $name
    }
}
Restart-Service DHCPServer

Write-Host "Готово: коммутатор $SwitchName, NAT $Prefix.0/24, DHCP с резервированием .10-.14" -ForegroundColor Green
Write-Host 'Далее: cd <папка stand\local>; $env:WS_MEMORY=12288; $env:NODE_MEMORY=2048; vagrant up --provider=hyperv'
