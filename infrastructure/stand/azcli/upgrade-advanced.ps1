<#
.SYNOPSIS
  Перевод существующих стендов базового курса на углублённый курс «DevOps для инженеров. Углублённый уровень».

.DESCRIPTION
  Для каждого стенда (VM должны быть включены):
    1. NSG: к портам для класса добавляются 3000 (Grafana), 5601 (Kibana), 8000-8003 (приложения),
       8929 (GitLab), 9090 (Prometheus), 9093 (Alertmanager), 18080 (Istio ingress), 20001 (Kiali) — через port-forward;
    2. /etc/profile.d/devops-lab-env.sh: STAND_PUBLIC_IP (адрес GitLab и ссылок в браузере);
    3. на рабочую VM копируется и запускается ..\scripts\install-advanced.sh (≈ 10-15 мин, лог /var/log/devops-advanced-install.log):
       Helm 4, Kustomize, istioctl, предзагрузка образов, Docker на node1/node2;
    4. материалы курса копируются в ~/course/advanced (sync-demo.ps1 -Course advanced).
  Повторный запуск безопасен. ВНИМАНИЕ: install-advanced.sh один раз перезапускает Docker на рабочей VM
  (останавливается Minikube) — не запускайте во время занятия.

.EXAMPLE
  .\upgrade-advanced.ps1 -Students t01
.EXAMPLE
  .\upgrade-advanced.ps1 -Students s01,s02 -Wait
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string[]] $Students,
    [string] $Prefix = 'devops',
    [switch] $Wait           # дождаться окончания установки и вывести итог
)
$ErrorActionPreference = 'Stop'
$Students = $Students -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }   # pwsh -File передаёт 's01,s02' одной строкой
$scripts = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts'
$ports = '80', '8080', '5000', '5106', '5200', '3000', '5601', '8000', '8001', '8002', '8003', '8929', '9090', '9093', '18080', '20001'

foreach ($s in $Students) {
    $rg = "$Prefix-$s-stand-rg"; $hostAlias = "$Prefix-$s"
    Write-Host "`n=== $s ===" -ForegroundColor Cyan
    $ip = az network public-ip show -g $rg -n "$Prefix-$s-ws-pip" --query ipAddress -o tsv --only-show-errors
    if (-not $ip) { throw "Нет публичного IP $Prefix-$s-ws-pip в $rg" }
    Write-Host "NSG: порты $($ports -join ', ')"
    az network nsg rule update -g $rg --nsg-name "$Prefix-$s-nsg" -n web-from-classroom `
        --destination-port-ranges @ports --only-show-errors -o none
    if ($LASTEXITCODE) { throw "Не удалось обновить NSG $Prefix-$s-nsg" }

    Write-Host "Скрипты установки на $hostAlias ($ip)"
    scp -q (Join-Path $scripts 'install-advanced.sh') (Join-Path $scripts 'advanced-nodes.yml') "${hostAlias}:/tmp/"
    if ($LASTEXITCODE) { throw "scp на $hostAlias не удался (VM включена? ssh-алиас $hostAlias в ~/.ssh/config?)" }
    $remote = "sudo mkdir -p /opt/devops-course && sudo mv /tmp/install-advanced.sh /tmp/advanced-nodes.yml /opt/devops-course/ && " +
              "sudo chmod +x /opt/devops-course/install-advanced.sh && " +
              "(grep -q STAND_PUBLIC_IP /etc/profile.d/devops-lab-env.sh && sudo sed -i 's/^export STAND_PUBLIC_IP=.*/export STAND_PUBLIC_IP=$ip/' /etc/profile.d/devops-lab-env.sh || echo 'export STAND_PUBLIC_IP=$ip' | sudo tee -a /etc/profile.d/devops-lab-env.sh >/dev/null) && " +
              "sudo rm -f /var/lib/devops-advanced-ready && " +
              "(sudo nohup bash /opt/devops-course/install-advanced.sh student > /tmp/devops-advanced-install.log 2>&1; sudo mv /tmp/devops-advanced-install.log /var/log/) > /dev/null 2>&1 &"
    ssh -o ClearAllForwardings=yes $hostAlias $remote
    if ($LASTEXITCODE) { throw "Запуск установки на $hostAlias не удался" }

    & (Join-Path $PSScriptRoot '..\workplace\sync-demo.ps1') -SshHost $hostAlias -Course advanced | Out-Null
    Write-Host "Установка запущена; материалы в ~/course/advanced" -ForegroundColor Green
}

if ($Wait) {
    foreach ($s in $Students) {
        $hostAlias = "$Prefix-$s"
        Write-Host "Ожидание $hostAlias..." -NoNewline
        for ($i = 0; $i -lt 90; $i++) {
            $r = ssh -o ClearAllForwardings=yes $hostAlias 'cat /var/lib/devops-advanced-ready 2>/dev/null'
            if ($r -match 'READY') { break }
            Start-Sleep 20; Write-Host '.' -NoNewline
        }
        Write-Host " $r"
        ssh -o ClearAllForwardings=yes $hostAlias 'helm version --short; kustomize version; istioctl version --remote=false; ssh node1 docker --version'
    }
}
