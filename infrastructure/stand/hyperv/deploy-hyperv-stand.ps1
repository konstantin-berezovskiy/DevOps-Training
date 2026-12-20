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

$wsScriptB64   = 'IyEvdXNyL2Jpbi9lbnYgYmFzaAojINCj0YHRgtCw0L3QvtCy0LrQsCDQuNC90YHRgtGA0YPQvNC10L3RgtC+0LIg0YDQsNCx0L7Rh9C10Lkg0YHRgtCw0L3RhtC40Lgg0YHQu9GD0YjQsNGC0LXQu9GPINC60YPRgNGB0LAKIyDCq0Rldk9wcyDQtNC70Y8g0LjQvdC20LXQvdC10YDQvtCyLiDQkdCw0LfQvtCy0YvQuSDRg9GA0L7QstC10L3RjMK7LgojINCe0KE6IFVidW50dSAyNC4wNCBMVFMuINCX0LDQv9GD0YHQujogc3VkbyBiYXNoIGluc3RhbGwtd29ya3N0YXRpb24uc2ggWzzQv9C+0LvRjNC30L7QstCw0YLQtdC70Yw+XQojINCY0YHQv9C+0LvRjNC30YPQtdGC0YHRjyDQuCDQsiBBenVyZSAoY2xvdWQtaW5pdCksINC4INC70L7QutCw0LvRjNC90L4gKFZhZ3JhbnQpLgpzZXQgLWV1byBwaXBlZmFpbAoKU1RVREVOVF9VU0VSPSIkezE6LSR7U1VET19VU0VSOi1zdHVkZW50fX0iCmV4cG9ydCBERUJJQU5fRlJPTlRFTkQ9bm9uaW50ZXJhY3RpdmUKQVJDSD0iJChkcGtnIC0tcHJpbnQtYXJjaGl0ZWN0dXJlKSIKQ09ERU5BTUU9IiQoLiAvZXRjL29zLXJlbGVhc2UgJiYgZWNobyAiJFZFUlNJT05fQ09ERU5BTUUiKSIKbG9nKCkgeyBlY2hvIC1lICJcbj09PSAkKiA9PT0iOyB9Cgpsb2cgItCR0LDQt9C+0LLRi9C1INC/0LDQutC10YLRiyIKYXB0LWdldCB1cGRhdGUgLXkKYXB0LWdldCBpbnN0YWxsIC15IGNhLWNlcnRpZmljYXRlcyBjdXJsIGdudXBnIGxzYi1yZWxlYXNlIGFwdC10cmFuc3BvcnQtaHR0cHMgXAogIHNvZnR3YXJlLXByb3BlcnRpZXMtY29tbW9uIGdpdCBqcSB0cmVlIHVuemlwIG1ha2UgdmltIG5hbm8gaHRvcCBcCiAgcHl0aG9uMyBweXRob24zLXBpcCBweXRob24zLXZlbnYgc3NocGFzcyBiYXNoLWNvbXBsZXRpb24gY29ubnRyYWNrCmluc3RhbGwgLW0gMDc1NSAtZCAvZXRjL2FwdC9rZXlyaW5ncwoKbG9nICJEb2NrZXIgRW5naW5lICsgQ29tcG9zZSBwbHVnaW4iCmN1cmwgLWZzU0wgaHR0cHM6Ly9kb3dubG9hZC5kb2NrZXIuY29tL2xpbnV4L3VidW50dS9ncGcgLW8gL2V0Yy9hcHQva2V5cmluZ3MvZG9ja2VyLmFzYwpjaG1vZCBhK3IgL2V0Yy9hcHQva2V5cmluZ3MvZG9ja2VyLmFzYwplY2hvICJkZWIgW2FyY2g9JHtBUkNIfSBzaWduZWQtYnk9L2V0Yy9hcHQva2V5cmluZ3MvZG9ja2VyLmFzY10gaHR0cHM6Ly9kb3dubG9hZC5kb2NrZXIuY29tL2xpbnV4L3VidW50dSAke0NPREVOQU1FfSBzdGFibGUiIFwKICA+IC9ldGMvYXB0L3NvdXJjZXMubGlzdC5kL2RvY2tlci5saXN0Cgpsb2cgIkF6dXJlIENMSSIKY3VybCAtZnNTTCBodHRwczovL3BhY2thZ2VzLm1pY3Jvc29mdC5jb20va2V5cy9taWNyb3NvZnQuYXNjIHwgZ3BnIC0tZGVhcm1vciAtLXllcyAtbyAvZXRjL2FwdC9rZXlyaW5ncy9taWNyb3NvZnQuZ3BnCmVjaG8gImRlYiBbYXJjaD0ke0FSQ0h9IHNpZ25lZC1ieT0vZXRjL2FwdC9rZXlyaW5ncy9taWNyb3NvZnQuZ3BnXSBodHRwczovL3BhY2thZ2VzLm1pY3Jvc29mdC5jb20vcmVwb3MvYXp1cmUtY2xpLyAke0NPREVOQU1FfSBtYWluIiBcCiAgPiAvZXRjL2FwdC9zb3VyY2VzLmxpc3QuZC9henVyZS1jbGkubGlzdAoKbG9nICJLdWJlcm5ldGVzIChrdWJlY3RsKSwg0L/QvtGB0LvQtdC00L3Rj9GPINGB0YLQsNCx0LjQu9GM0L3QsNGPINC80LjQvdC+0YDQvdCw0Y8g0LLQtdGA0YHQuNGPIgpLOFNfTUlOT1I9IiQoY3VybCAtZnNTTCBodHRwczovL2RsLms4cy5pby9yZWxlYXNlL3N0YWJsZS50eHQgfCBjdXQgLWQuIC1mMSwyKSIKY3VybCAtZnNTTCAiaHR0cHM6Ly9wa2dzLms4cy5pby9jb3JlOi9zdGFibGU6LyR7SzhTX01JTk9SfS9kZWIvUmVsZWFzZS5rZXkiIHwgZ3BnIC0tZGVhcm1vciAtLXllcyAtbyAvZXRjL2FwdC9rZXlyaW5ncy9rdWJlcm5ldGVzLmdwZwplY2hvICJkZWIgW3NpZ25lZC1ieT0vZXRjL2FwdC9rZXlyaW5ncy9rdWJlcm5ldGVzLmdwZ10gaHR0cHM6Ly9wa2dzLms4cy5pby9jb3JlOi9zdGFibGU6LyR7SzhTX01JTk9SfS9kZWIvIC8iIFwKICA+IC9ldGMvYXB0L3NvdXJjZXMubGlzdC5kL2t1YmVybmV0ZXMubGlzdAoKbG9nICJBbnNpYmxlIChQUEEpIgphZGQtYXB0LXJlcG9zaXRvcnkgLXkgcHBhOmFuc2libGUvYW5zaWJsZQoKYXB0LWdldCB1cGRhdGUgLXkKYXB0LWdldCBpbnN0YWxsIC15IGRvY2tlci1jZSBkb2NrZXItY2UtY2xpIGNvbnRhaW5lcmQuaW8gZG9ja2VyLWJ1aWxkeC1wbHVnaW4gZG9ja2VyLWNvbXBvc2UtcGx1Z2luIFwKICBhenVyZS1jbGkga3ViZWN0bCBhbnNpYmxlCgpsb2cgIk1pbmlrdWJlIgpjdXJsIC1mc1NMbyAvdG1wL21pbmlrdWJlICJodHRwczovL3N0b3JhZ2UuZ29vZ2xlYXBpcy5jb20vbWluaWt1YmUvcmVsZWFzZXMvbGF0ZXN0L21pbmlrdWJlLWxpbnV4LSR7QVJDSH0iCmluc3RhbGwgLW0gMDc1NSAvdG1wL21pbmlrdWJlIC91c3IvbG9jYWwvYmluL21pbmlrdWJlICYmIHJtIC1mIC90bXAvbWluaWt1YmUKCmxvZyAiSGVsbSAo0LTQu9GPINC00L7Qv9C+0LvQvdC40YLQtdC70YzQvdGL0YUg0LfQsNC00LDQvdC40LkpIgpjdXJsIC1mc1NMIGh0dHBzOi8vcmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbS9oZWxtL2hlbG0vbWFpbi9zY3JpcHRzL2dldC1oZWxtLTMgfCBiYXNoCgpsb2cgItCf0L7Qu9GM0LfQvtCy0LDRgtC10LvRjCAke1NUVURFTlRfVVNFUn06INCz0YDRg9C/0L/QsCBkb2NrZXIsINCw0LLRgtC+0LTQvtC/0L7Qu9C90LXQvdC40LUiCmlkICIke1NUVURFTlRfVVNFUn0iID4vZGV2L251bGwgMj4mMSB8fCB1c2VyYWRkIC1tIC1zIC9iaW4vYmFzaCAiJHtTVFVERU5UX1VTRVJ9Igp1c2VybW9kIC1hRyBkb2NrZXIgIiR7U1RVREVOVF9VU0VSfSIKU1RVREVOVF9IT01FPSIkKGdldGVudCBwYXNzd2QgIiR7U1RVREVOVF9VU0VSfSIgfCBjdXQgLWQ6IC1mNikiCmNhdCA+IC9ldGMvcHJvZmlsZS5kL2Rldm9wcy1jb3Vyc2Uuc2ggPDwnUFJPRklMRScKc291cmNlIDwoa3ViZWN0bCBjb21wbGV0aW9uIGJhc2gpIDI+L2Rldi9udWxsCnNvdXJjZSA8KG1pbmlrdWJlIGNvbXBsZXRpb24gYmFzaCkgMj4vZGV2L251bGwKYWxpYXMgaz1rdWJlY3RsCmNvbXBsZXRlIC1vIGRlZmF1bHQgLUYgX19zdGFydF9rdWJlY3RsIGsKUFJPRklMRQpzdWRvIC11ICIke1NUVURFTlRfVVNFUn0iIG1rZGlyIC1wICIke1NUVURFTlRfSE9NRX0vbGFicyIKCmxvZyAi0J/RgNC10LTQt9Cw0LPRgNGD0LfQutCwINC+0LHRgNCw0LfQvtCyICjRjdC60L7QvdC+0LzQuNGCINCy0YDQtdC80Y8g0L3QsCDQt9Cw0L3Rj9GC0LjQuCkiCmZvciBpbWcgaW4gbmdpbng6YWxwaW5lIHB5dGhvbjozLjEyLXNsaW0gbWNyLm1pY3Jvc29mdC5jb20vZG90bmV0L3NkazoxMS4wIG1jci5taWNyb3NvZnQuY29tL2RvdG5ldC9hc3BuZXQ6MTEuMDsgZG8KICBmb3IgdHJ5IGluIDEgMiAzOyBkbyBkb2NrZXIgcHVsbCAtcSAiJGltZyIgJiYgYnJlYWs7IGVjaG8gIldBUk46INC/0L7Qv9GL0YLQutCwICR0cnkg0LfQsNCz0YDRg9C30LjRgtGMICRpbWcg0L3QtSDRg9C00LDQu9Cw0YHRjCI7IHNsZWVwIDIwOyBkb25lCmRvbmUKCmxvZyAi0JLQtdGA0YHQuNC4Igpkb2NrZXIgLS12ZXJzaW9uOyBkb2NrZXIgY29tcG9zZSB2ZXJzaW9uOyBrdWJlY3RsIHZlcnNpb24gLS1jbGllbnQ7IG1pbmlrdWJlIHZlcnNpb24gLS1zaG9ydAphbnNpYmxlIC0tdmVyc2lvbiB8IGhlYWQgLTE7IGF6IHZlcnNpb24gLW8gdHN2IDI+L2Rldi9udWxsIHwgaGVhZCAtMSB8fCB0cnVlCmVjaG8gIlJFQURZIiA+IC92YXIvbGliL2Rldm9wcy1jb3Vyc2UtcmVhZHkKbG9nICLQk9C+0YLQvtCy0L4uINCf0LXRgNC10LvQvtCz0LjQvdGM0YLQtdGB0YwsINGH0YLQvtCx0Ysg0LPRgNGD0L/Qv9CwIGRvY2tlciDQv9GA0LjQvNC10L3QuNC70LDRgdGMLiIK'
$nodeScriptB64 = 'IyEvdXNyL2Jpbi9lbnYgYmFzaAojINCf0L7QtNCz0L7RgtC+0LLQutCwINGD0L/RgNCw0LLQu9GP0LXQvNC+0LPQviDRg9C30LvQsCDQtNC70Y8g0JvQoCAzIChBbnNpYmxlKTogbm9kZTEsIG5vZGUyLgojINCe0KE6IFVidW50dSAyNC4wNCBMVFMuINCX0LDQv9GD0YHQujogc3VkbyBiYXNoIGluc3RhbGwtbm9kZS5zaCBbPNC/0L7Qu9GM0LfQvtCy0LDRgtC10LvRjD5dCiMg0KPQt9C10Lsg0L3QsNC80LXRgNC10L3QvdC+IMKr0L/Rg9GB0YLQvtC5wrs6IERvY2tlciwgbmdpbngg0Lgg0YIu0L8uINGB0YLQsNCy0Y/RgiDRgdC70YPRiNCw0YLQtdC70Lgg0YfQtdGA0LXQtyBBbnNpYmxlLgpzZXQgLWV1byBwaXBlZmFpbApOT0RFX1VTRVI9IiR7MTotJHtTVURPX1VTRVI6LXN0dWRlbnR9fSIKZXhwb3J0IERFQklBTl9GUk9OVEVORD1ub25pbnRlcmFjdGl2ZQphcHQtZ2V0IHVwZGF0ZSAteQphcHQtZ2V0IGluc3RhbGwgLXkgcHl0aG9uMyBweXRob24zLWFwdCBvcGVuc3NoLXNlcnZlciBzdWRvCmlkICIke05PREVfVVNFUn0iID4vZGV2L251bGwgMj4mMSB8fCB1c2VyYWRkIC1tIC1zIC9iaW4vYmFzaCAiJHtOT0RFX1VTRVJ9IgplY2hvICIke05PREVfVVNFUn0gQUxMPShBTEwpIE5PUEFTU1dEOkFMTCIgPiAiL2V0Yy9zdWRvZXJzLmQvOTAtJHtOT0RFX1VTRVJ9IgpjaG1vZCAwNDQwICIvZXRjL3N1ZG9lcnMuZC85MC0ke05PREVfVVNFUn0iCmVjaG8gIlJFQURZIiA+IC92YXIvbGliL2Rldm9wcy1jb3Vyc2UtcmVhZHkK'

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
