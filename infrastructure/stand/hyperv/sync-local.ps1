<#
.SYNOPSIS
  С ПК преподавателя копирует материалы углублённого курса на рабочую VM локального стенда Hyper-V
  (~/course/advanced) и ставит инструменты ЛР 2 (setup-local.sh). Каталог ~/advanced слушателя не меняется.
.EXAMPLE
  .\sync-local.ps1 -Server 192.0.2.10 -Credential (Get-Credential)
#>
param(
    [Parameter(Mandatory)] [string] $Server,          # сервер Hyper-V слушателя (PowerShell Remoting)
    [Parameter(Mandatory)] [pscredential] $Credential,
    [string] $SshHost = 'local-ws'                    # имя рабочей VM в C:\DevOpsStand\ssh\config
)
$ErrorActionPreference = 'Stop'
$src = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\advanced')).Path
$tar = Join-Path $env:TEMP "devops-advanced-$PID.tar"
$s = New-PSSession -ComputerName $Server -Credential $Credential
try {
    $excl = '.terraform', '*.tfstate*', '__pycache__', '.venv', 'terraform.tfvars', 'ansible/inventory.ini', '.env', 'state.hcl' |
        ForEach-Object { "--exclude=$_" }
    & "$env:SystemRoot\System32\tar.exe" -cf $tar @excl -C $src labs -C (Join-Path $src 'courseware\labs-site') docs
    if ($LASTEXITCODE) { throw 'tar завершился с ошибкой' }
    Copy-Item $tar 'C:\DevOpsStand\advanced.tar' -ToSession $s
    Invoke-Command -Session $s -ArgumentList $SshHost {
        param($h)
        $ErrorActionPreference = 'Continue'            # ssh пишет сообщения в stderr
        $git = 'C:\Program Files\Git\usr\bin'; $cfg = 'C:/DevOpsStand/ssh/config'
        Set-Location C:\DevOpsStand                    # scp из Git принимает только относительный путь
        & "$git\scp.exe" -q -F $cfg advanced.tar "${h}:/tmp/advanced.tar" 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE) { throw 'scp завершился с ошибкой' }
        & "$git\ssh.exe" -F $cfg $h ('set -e; d=~/course/advanced; mkdir -p $d ~/advanced; rm -rf $d/labs $d/docs; ' +
            'tar -xf /tmp/advanced.tar -C $d 2>/dev/null; rm /tmp/advanced.tar; bash $d/labs/lab2-hyperv/setup-local.sh') 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE) { throw 'Установка на рабочей VM завершилась с ошибкой' }
        Remove-Item C:\DevOpsStand\advanced.tar
    }
} finally { Remove-PSSession $s; Remove-Item $tar -ErrorAction SilentlyContinue }
