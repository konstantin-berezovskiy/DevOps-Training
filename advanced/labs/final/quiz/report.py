"""PDF с результатом теста. Шрифт DejaVu нужен для кириллицы (в образ ставится пакетом fonts-dejavu-core)."""
import os

from fpdf import FPDF
from fpdf.enums import XPos, YPos

FONTS = os.getenv("FONT_DIR", "/usr/share/fonts/truetype/dejavu")
GREEN, RED, GREY = (46, 125, 50), (176, 0, 32), (110, 110, 110)


class Report(FPDF):
    def footer(self):
        self.set_y(-12)
        self.set_font("dejavu", size=8)
        self.set_text_color(*GREY)
        self.cell(0, 6, f"Страница {self.page_no()} из {{nb}}", align="C")


def build(r, with_answers):
    p = Report()
    p.add_font("dejavu", "", f"{FONTS}/DejaVuSans.ttf")
    p.add_font("dejavu", "B", f"{FONTS}/DejaVuSans-Bold.ttf")
    p.set_title("Итоговый тест курса DevOps")
    p.set_auto_page_break(True, 16)
    p.add_page()

    def line(text, size=10, style="", color=(30, 30, 30), h=5.5):
        p.set_font("dejavu", style, size)
        p.set_text_color(*color)
        p.multi_cell(0, h, text, align="L", new_x=XPos.LMARGIN, new_y=YPos.NEXT)

    line("Итоговый тест курса «DevOps для инженеров»", 15, "B", h=9)
    line(f"Слушатель: {r['name']}" + (f", группа: {r['team']}" if r["team"] else ""), 11, h=7)
    line(f"Завершён: {r['date']} (МСК), время: {r['minutes']} мин. Попытка {r['id'][:8]}", 9, color=GREY)
    p.ln(2)
    line(f"Результат: {r['score']} из {r['total']} ({r['percent']} %) — {'зачёт' if r['passed'] else 'незачёт'}",
         14, "B", GREEN if r["passed"] else RED, 9)
    line(f"Проходной балл: {r['pass_percent']} %", 9, color=GREY)
    p.ln(3)

    p.set_font("dejavu", size=10)
    p.set_text_color(30, 30, 30)
    with p.table(col_widths=(70, 30), width=110, align="LEFT", text_align=("LEFT", "CENTER")) as table:
        table.row(("Тема", "Верно"))
        for topic, (ok, total) in r["topics"].items():
            table.row((topic, f"{ok} из {total}"))
    p.ln(4)

    line("Ответы", 12, "B", h=8)
    for q in r["rows"]:
        if p.will_page_break(26):
            p.add_page()
        line(f"{q['n']}. {q['text']}", 9.5, "B")
        line(f"{'Верно' if q['ok'] else 'Неверно'}: {q['answer']}", 9.5, color=GREEN if q["ok"] else RED)
        if with_answers and not q["ok"]:
            line(f"Правильный ответ: {q['right']}", 9.5)
        if with_answers:
            line(q["why"], 8.5, color=GREY, h=4.8)
        p.ln(1.5)
    return bytes(p.output())
