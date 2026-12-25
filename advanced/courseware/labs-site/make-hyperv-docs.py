#!/usr/bin/env python3
"""Локальные варианты ЛР 1, 3, 4, 5 (стенд Hyper-V) из описаний для стенда Azure.

Правьте docs/labs/labN.md, затем: python make-hyperv-docs.py
Каждая замена обязана сработать, иначе скрипт остановится: так варианты не расходятся незаметно.
ЛР 2 отличается по содержанию и ведётся вручную (docs/labs/lab2-hyperv.md).
"""
import re
import sys
from pathlib import Path

LABS = Path(__file__).parent / "docs" / "labs"
HOST = "192.168.56.10"

# (было, стало) — в дополнение к общим заменам адресов
EDITS = {
    1: [
        ("**Стенд:** `workstation`, `node1` (удалённый репозиторий)",
         "**Стенд:** локальные VM Hyper-V: `workstation`, `node1` (удалённый репозиторий)"),
    ],
    3: [
        ("**Стенд:** `workstation` (GitLab", "**Стенд:** локальные VM Hyper-V: `workstation` (GitLab"),
        (" Браузер (ваш ПК) ──►", " Браузер на сервере ──►"),
        ("Откройте GitLab в браузере на своём ПК:", "Откройте GitLab в браузере на сервере 214 / 223:"),
        ("GitLab занимает 4-5 ГБ ОЗУ.", "GitLab занимает 4-5 ГБ ОЗУ из 12 ГБ рабочей VM."),
    ],
    4: [
        ("**Стенд:** `workstation` (Prometheus", "**Стенд:** локальные VM Hyper-V: `workstation` (Prometheus"),
        ("открываются в браузере на вашем ПК по адресу", "открываются в браузере на сервере 214 / 223 по адресу"),
        ("Нет сетевого доступа (NSG, файрвол узла)", "Нет сетевого доступа: узел выключен (`Get-VM devops-*` на сервере) или мешает файрвол узла"),
    ],
    5: [
        ("**Стенд:** `node1`, `node2` (кластер kubeadm)", "**Стенд:** локальные VM Hyper-V: `node1`, `node2` (кластер kubeadm)"),
        ("(Minikube, 4 vCPU / 8 ГБ)", "(Minikube, 4 vCPU / 7 ГБ)"),
        ("--cpus=4 --memory=8g            # 2-3 минуты", "--cpus=4 --memory=7g            # 2-3 минуты"),
        ("без `--cpus=4 --memory=8g`", "без `--cpus=4 --memory=7g`"),
        ("Порт 18080 открыт в NSG для класса — откройте", "Чтобы открыть приложение в браузере на сервере, зайдите на"),
        (" в браузере, запустив проброс с адресом `0.0.0.0`:", ", запустив проброс с адресом `0.0.0.0`:"),
        (" (если порт открыт) или через ssh -L", ""),
    ],
}

VCPU = '''### 1.0. Второй процессор для узлов

kubeadm требует для control plane не меньше 2 vCPU, а у локальных узлов по умолчанию 1. Проверьте с рабочей VM:

```bash
ssh node1 nproc; ssh node2 nproc
```

Если выводится `1`, на **сервере** 214 / 223 откройте PowerShell **от имени администратора** (узлы перезагрузятся, это около минуты):

```powershell
Stop-VM devops-node1, devops-node2
Set-VMProcessor devops-node1, devops-node2 -Count 2
Start-VM devops-node1, devops-node2
```

Рабочую VM выключать не нужно. Повторите проверку: оба узла выводят `2`.

'''


def build(n: int) -> str:
    src = (LABS / f"lab{n}.md").read_text(encoding="utf-8").replace("\r\n", "\n")
    text = src
    if n == 5:  # у локальных узлов по умолчанию один vCPU
        mark = "### 1.1. Подготовка узлов\n"
        assert text.count(mark) == 1, mark
        text = text.replace(mark, VCPU + mark)
    for old, new in EDITS[n]:
        if text.count(old) != 1:
            sys.exit(f"ЛР {n}: замена найдена {text.count(old)} раз: {old!r}")
        text = text.replace(old, new)
    text = text.replace("10.10.1.", "192.168.56.").replace("<IP стенда>", HOST)
    text = re.sub(r"^# ЛР (\d)\.", r"# ЛР \1 (Hyper-V).", text, count=1)
    intro = (f"\n!!! info \"Локальный стенд\"\n"
             f"    Вариант [ЛР {n}](lab{n}.md) для VM Hyper-V на серверах 214 и 223: `workstation` ({HOST}), `node1` (.11), `node2` (.12). "
             f"Azure не нужен. Подключение, адреса и память — на странице [Локальный стенд Hyper-V](../stand-hyperv.md).\n")
    text = re.sub(r"^!!! tip \"Без Azure\"\n(?:    .*\n)+\n", "", text, count=1, flags=re.M)
    text = text.replace("\n## Цели\n", intro + "\n## Цели\n", 1)
    for bad in ("10.10.1.", "<IP стенда>", "NSG", "Azure CLI", "devops-s0"):
        assert bad not in text, f"ЛР {n}: осталось {bad}"
    return text


for n in EDITS:
    (LABS / f"lab{n}-hyperv.md").write_text(build(n), encoding="utf-8", newline="\n")
    print(f"docs/labs/lab{n}-hyperv.md")
