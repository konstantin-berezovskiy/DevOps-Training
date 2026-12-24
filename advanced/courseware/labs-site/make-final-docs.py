#!/usr/bin/env python3
"""Итоговая работа: final.tpl.md -> docs/labs/final.md (Azure) и docs/labs/final-hyperv.md (Hyper-V).

Разметка шаблона: [[azure:текст]] и [[hyperv:текст]], текст может занимать несколько строк.
"""
import re
from pathlib import Path

HERE = Path(__file__).parent
src = (HERE / "final.tpl.md").read_text(encoding="utf-8")
for variant, name in (("azure", "final.md"), ("hyperv", "final-hyperv.md")):
    text = re.sub(r"\[\[(azure|hyperv):(.*?)\]\](?!\()", lambda m: m[2] if m[1] == variant else "\0", src, flags=re.DOTALL)
    text = re.sub(r"(?m)^\0+\n", "", text).replace("\0", "")      # строка была целиком для другого варианта
    if "[[azure" in text or "[[hyperv" in text:
        raise SystemExit(f"{name}: не раскрыта разметка")
    (HERE / "docs" / "labs" / name).write_text(text, encoding="utf-8", newline="\n")
print("OK")
