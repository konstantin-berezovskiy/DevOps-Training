#Requires -RunAsAdministrator
<#
  Стенд курса «DevOps для инженеров. Базовый уровень» на Windows Server 2016/2019 с Hyper-V
  БЕЗ Vagrant и Terraform: VM Ubuntu 24.04 из официального cloud-образа + cloud-init (NoCloud).

  Создаёт:
    - коммутатор LabNAT (192.168.56.0/24) с NAT в Интернет; IP в VM статические (cloud-init network-config);
    - workstation 192.168.56.10 (Docker, kubectl, Minikube, Ansible, Helm, Azure CLI);
    - node1..nodeN 192.168.56.11.. (пустые узлы для Ansible).
  Доступ: с этого сервера  ssh -i <Root>\keys\stand student@192.168.56.10
  Реквизиты записываются в <Root>\access.txt (читать могут только администраторы).

  Запуск: PowerShell от администратора
    .\deploy-hyperv-stand.ps1 [-ExtraPubKey 'ssh-ed25519 AAAA... me@pc'] [-NodeCount 2]
  Повторный запуск безопасен: существующие VM не пересоздаются (удалить стенд: -Remove).
#>
param(
    [string]$Root        = 'C:\DevOpsStand',
    [string]$SwitchName  = 'LabNAT',
    [string]$Prefix      = '192.168.56',
    [string[]]$DnsServer = @('8.8.8.8', '1.1.1.1'),
    [int]$NodeCount      = 2,
    [int]$WsCpu          = 4,
    [int]$WsMemoryGB     = 12,
    [int]$WsDiskGB       = 64,
    [int]$NodeMemoryGB   = 2,
    [int]$NodeDiskGB     = 20,
    [string]$User        = 'student',
    [string]$ExtraPubKey = '',
    [string]$ImageUrl    = 'https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img',
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Write-Lf([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, ($Text -replace "`r`n", "`n"), $utf8) }
function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }

$vmNames = @('workstation') + (1..$NodeCount | ForEach-Object { "node$_" })
$prefixVm = 'devops-'

if ($Remove) {
    foreach ($n in $vmNames) {
        $vm = Get-VM -Name "$prefixVm$n" -ErrorAction SilentlyContinue
        if ($vm) { Stop-VM $vm -TurnOff -Force -ErrorAction SilentlyContinue; Remove-VM $vm -Force }
    }
    Remove-Item "$Root\vms" -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'VM стенда удалены (сеть LabNAT, NAT, образ и ключи оставлены).'
    return
}

# ---------- 1. Сеть: LabNAT + NAT (статические IP в VM, роль DHCP не нужна) ----------
Step 'Сеть LabNAT и NAT'
if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) { New-VMSwitch -Name $SwitchName -SwitchType Internal | Out-Null }
$ifAlias = "vEthernet ($SwitchName)"
if (-not (Get-NetIPAddress -InterfaceAlias $ifAlias -IPAddress "$Prefix.1" -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceAlias $ifAlias -IPAddress "$Prefix.1" -PrefixLength 24 | Out-Null
}
if (-not (Get-NetNat -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-NetNat -Name $SwitchName -InternalIPInterfaceAddressPrefix "$Prefix.0/24" | Out-Null
}
$macs = @{}; $ips = @{}
for ($i = 0; $i -lt $vmNames.Count; $i++) {
    $n = $vmNames[$i]; $macs[$n] = ('00155D3801{0:X2}' -f $i); $ips[$n] = "$Prefix.$(10 + $i)"
}

# ---------- 2. Инструменты, образ, ключи ----------
Step 'qemu-img и образ Ubuntu 24.04'
New-Item -ItemType Directory -Force "$Root\image", "$Root\keys", "$Root\vms" | Out-Null
$qemu = Get-ChildItem 'C:\Program Files\qemu*', 'C:\ProgramData\chocolatey\lib\qemu-img*' -Recurse -Filter qemu-img.exe -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $qemu) {
    & C:\ProgramData\chocolatey\bin\choco.exe install qemu-img -y --no-progress | Out-Host
    $qemu = Get-ChildItem 'C:\Program Files\qemu*', 'C:\ProgramData\chocolatey\lib\qemu-img*' -Recurse -Filter qemu-img.exe -ErrorAction SilentlyContinue | Select-Object -First 1
}
if (-not $qemu) { throw 'qemu-img.exe не найден после установки (choco install qemu-img)' }
$img = "$Root\image\" + (Split-Path $ImageUrl -Leaf)
$sums = (New-Object Net.WebClient).DownloadString(($ImageUrl -replace '[^/]+$', 'SHA256SUMS'))
$expected = (($sums -split "`n") | Where-Object { $_ -match [regex]::Escape((Split-Path $ImageUrl -Leaf)) + '$' } | Select-Object -First 1) -split '\s+' | Select-Object -First 1
if (-not (Test-Path $img) -or (Get-FileHash $img).Hash -ne $expected.ToUpper()) {
    Write-Host "Скачиваю $ImageUrl ..."
    (New-Object Net.WebClient).DownloadFile($ImageUrl, $img)
    if ((Get-FileHash $img).Hash -ne $expected.ToUpper()) { throw 'SHA256 образа не совпадает с SHA256SUMS' }
}
Write-Host "Образ проверен: $img"

$key = "$Root\keys\stand"
if (-not (Test-Path $key)) {
    $sshKeygen = (Get-Command ssh-keygen -ErrorAction SilentlyContinue).Source
    if (-not $sshKeygen) { $sshKeygen = 'C:\Program Files\OpenSSH-Win64\ssh-keygen.exe' }
    & $sshKeygen -q -t ed25519 -N '""' -C 'devops-stand' -f $key
    if (-not (Test-Path $key)) { & $sshKeygen -q -t ed25519 -N '' -C 'devops-stand' -f $key }
}
$pub = (Get-Content "$key.pub" -Raw).Trim()
$priv = (Get-Content $key -Raw).Trim()
$authKeys = @($pub); if ($ExtraPubKey) { $authKeys += $ExtraPubKey.Trim() }

$accessFile = "$Root\access.txt"
if (Test-Path $accessFile) { $password = ((Get-Content $accessFile | Where-Object { $_ -like 'password=*' }) -replace '^password=', '') }
if (-not $password) {
    $chars = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789'.ToCharArray()
    $password = -join (1..14 | ForEach-Object { $chars | Get-Random })
}

$wsScriptB64   = '__WS_B64__'
$nodeScriptB64 = '__NODE_B64__'

# ---------- 3. VM ----------
$nodeHosts = (1..$NodeCount | ForEach-Object { "      $($ips["node$_"]) node$_" }) -join "`n"
$inventory = "[web]`n" + ((1..$NodeCount | ForEach-Object { "node$_ ansible_host=$($ips["node$_"])" }) -join "`n") +
    "`n`n[all:vars]`nansible_user=$User`nansible_ssh_private_key_file=~/.ssh/id_ed25519`nansible_python_interpreter=/usr/bin/python3"
function Indent([string]$t, [int]$n) { ($t -split "`r?`n" | ForEach-Object { (' ' * $n) + $_ }) -join "`n" }
$keysYaml = ($authKeys | ForEach-Object { "      - $_" }) -join "`n"
$userBlock = @"
users:
  - name: $User
    groups: [sudo]
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
    ssh_authorized_keys:
$keysYaml
chpasswd:
  expire: false
  users:
    - {name: $User, password: "$password", type: text}
ssh_pwauth: true
"@

foreach ($n in $vmNames) {
    $vmName = "$prefixVm$n"
    if (Get-VM -Name $vmName -ErrorAction SilentlyContinue) { Write-Host "$vmName уже есть, пропускаю"; continue }
    Step "VM $vmName ($($ips[$n]))"
    $dir = "$Root\vms\$n"; New-Item -ItemType Directory -Force $dir | Out-Null
    $disk = "$dir\$n.vhdx"; $seed = "$dir\seed.vhdx"
    & $qemu.FullName convert -p -O vhdx -o subformat=dynamic $img $disk | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "qemu-img convert: код $LASTEXITCODE" }
    & fsutil.exe sparse setflag $disk 0 | Out-Null
    $isWs = $n -eq 'workstation'
    Resize-VHD -Path $disk -SizeBytes ([int64]($(if ($isWs) { $WsDiskGB } else { $NodeDiskGB })) * 1GB)

    if ($isWs) {
        $userData = @"
#cloud-config
hostname: workstation
$userBlock
write_files:
  - path: /home/$User/.ssh/id_ed25519
    permissions: "0600"
    defer: true
    owner: ${User}:${User}
    content: |
$(Indent $priv 6)
  - path: /home/$User/.ssh/id_ed25519.pub
    permissions: "0644"
    defer: true
    owner: ${User}:${User}
    content: |
      $pub
  - path: /home/$User/labs/lab3/inventory.ini
    defer: true
    owner: ${User}:${User}
    content: |
$(Indent $inventory 6)
  - path: /home/$User/.ssh/config
    permissions: "0600"
    defer: true
    owner: ${User}:${User}
    content: |
      Host node* $Prefix.*
        StrictHostKeyChecking accept-new
  - path: /etc/hosts
    append: true
    content: |
$nodeHosts
  - path: /opt/devops-course/install-workstation.sh
    permissions: "0755"
    encoding: b64
    content: $wsScriptB64
runcmd:
  - [bash, -c, "/opt/devops-course/install-workstation.sh $User > /var/log/devops-course-install.log 2>&1"]
  - [bash, -c, "chown -R ${User}:${User} /home/$User"]
"@
    } else {
        $userData = @"
#cloud-config
hostname: $n
$userBlock
write_files:
  - path: /opt/devops-course/install-node.sh
    permissions: "0755"
    encoding: b64
    content: $nodeScriptB64
runcmd:
  - [bash, -c, "/opt/devops-course/install-node.sh $User > /var/log/devops-course-install.log 2>&1"]
"@
    }

    # NoCloud seed: маленький VHDX с FAT-разделом и меткой cidata
    New-VHD -Path $seed -SizeBytes 64MB -Dynamic | Out-Null
    $d = Mount-VHD -Path $seed -Passthru | Get-Disk
    Initialize-Disk -Number $d.Number -PartitionStyle MBR
    $p = New-Partition -DiskNumber $d.Number -UseMaximumSize -AssignDriveLetter
    Format-Volume -Partition $p -FileSystem FAT -NewFileSystemLabel cidata -Confirm:$false | Out-Null
    $drv = (Get-Partition -DiskNumber $d.Number | Where-Object DriveLetter | Select-Object -First 1).DriveLetter
    Write-Lf "${drv}:\meta-data" "instance-id: $vmName-$(Get-Date -Format yyyyMMddHHmmss)`nlocal-hostname: $n`n"
    Write-Lf "${drv}:\user-data" $userData
    $macColon = ($macs[$n] -replace '(..)(?!$)', '$1:').ToLower()
    $dnsList = ($DnsServer | ForEach-Object { $_ }) -join ', '
    Write-Lf "${drv}:\network-config" @"
version: 2
ethernets:
  eth0:
    match:
      macaddress: "$macColon"
    set-name: eth0
    dhcp4: false
    addresses: [$($ips[$n])/24]
    routes:
      - to: default
        via: $Prefix.1
    nameservers:
      addresses: [$dnsList]
"@
    Dismount-VHD -Path $seed

    $mem = [int64]($(if ($isWs) { $WsMemoryGB } else { $NodeMemoryGB })) * 1GB
    $vm = New-VM -Name $vmName -Generation 2 -MemoryStartupBytes $mem -VHDPath $disk -SwitchName $SwitchName -Path $dir
    Set-VM -VM $vm -StaticMemory -ProcessorCount $(if ($isWs) { $WsCpu } else { 1 }) -AutomaticStartAction Start -AutomaticStopAction ShutDown -ErrorAction SilentlyContinue
    Set-VMFirmware -VM $vm -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
    Add-VMHardDiskDrive -VM $vm -Path $seed
    Set-VMNetworkAdapter -VM $vm -StaticMacAddress $macs[$n]
    Start-VM -VM $vm
}

$lines = @("user=$User", "password=$password", "key=$key",
    "workstation: ssh -i $key $User@$($ips['workstation'])") + (1..$NodeCount | ForEach-Object { "node${_}: $($ips["node$_"])" })
Set-Content -Path $accessFile -Value $lines -Encoding ascii
icacls $accessFile /inheritance:r /grant '*S-1-5-32-544:F' /grant 'SYSTEM:F' | Out-Null
icacls $key /inheritance:r /grant '*S-1-5-32-544:F' /grant 'SYSTEM:F' | Out-Null

Step 'Готово'
Get-VM -Name "$prefixVm*" | Format-Table Name, State, @{n='MemGB';e={$_.MemoryStartup/1GB}}, ProcessorCount
Write-Host "Установка ПО в VM идёт 10-15 минут после старта (лог: /var/log/devops-course-install.log)."
Write-Host "Проверка: ssh -i $key $User@$($ips['workstation']) cat /var/lib/devops-course-ready"
Write-Host "Реквизиты: $accessFile"
