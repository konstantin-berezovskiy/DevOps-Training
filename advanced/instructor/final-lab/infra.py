#!/usr/bin/env python3
"""Эталонное решение задания А: маршрут шлюза на произвольный адрес.   python3 infra.py ~/final/infra"""
import sys
from pathlib import Path

root = Path(sys.argv[1]).expanduser()


def edit(path, *pairs):
    text = (root / path).read_text(encoding="utf-8")
    for old, new in pairs:
        if old not in text:
            sys.exit(f"{path}: не найдено: {old}")
        text = text.replace(old, new)
    (root / path).write_text(text, encoding="utf-8", newline="\n")


TYPE = "map(object({ port = number, node_port = number }))"
NEW = "map(object({ port = number, node_port = optional(number), target = optional(string) }))"
edit("modules/gateway/main.tf", (TYPE, NEW))
edit("modules/gateway/gateway.conf.tftpl",
     ("%{ for n in nodes ~}\n", "%{ for t in r.target != null ? [r.target] : [for n in nodes : \"${n}:${r.node_port}\"] ~}\n"),
     ("    server ${n}:${r.node_port} max", "    server ${t} max"))
for variant in ("azure", "hyperv"):
    edit(f"{variant}/variables.tf", (TYPE, NEW))
    edit(f"{variant}/main.tf", ("  routes        = var.routes\n",
         '  routes        = merge(var.routes, { grafana = { port = 8003, target = "${var.workstation}:3000" } })\n'))
