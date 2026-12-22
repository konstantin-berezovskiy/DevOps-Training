"""Построитель слайдов курсов «DevOps для инженеров» (базовый и углублённый уровни)
на шаблоне AZ-401 (макеты, тема, фон берутся из шаблона).

Использование: см. module1.py. Требует python-pptx.
"""
import copy
import importlib.util
import os
import sys
from pptx import Presentation
from pptx.util import Inches, Pt, Emu
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.oxml.ns import qn

FOOTER = "DevOps для инженеров. Базовый уровень"
DARK = RGBColor(0x09, 0x1F, 0x2E)
MUTED = RGBColor(0x4A, 0x55, 0x60)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)
ACCENTS = [RGBColor(0x00, 0x78, 0xD4), RGBColor(0x86, 0x61, 0xC5), RGBColor(0x38, 0x9A, 0x91),
           RGBColor(0xBF, 0x3A, 0xC4), RGBColor(0x09, 0x1F, 0x2E)]
TINTS = [RGBColor(0xE8, 0xF2, 0xFC), RGBColor(0xF0, 0xEB, 0xFA), RGBColor(0xE6, 0xF5, 0xF3),
         RGBColor(0xF8, 0xE9, 0xF8), RGBColor(0xEC, 0xEF, 0xF2)]
CODE_BG = RGBColor(0x1B, 0x22, 0x30)
CODE_FG = RGBColor(0xE6, 0xED, 0xF3)
CODE_CMT = RGBColor(0x8B, 0xC3, 0x8B)
CODE_FONT = "Consolas"

L_TITLE, L_SECTION, L_AGENDA, L_CONTENT = 0, 1, 8, 17


class Deck:
    def __init__(self, template, module_label, footer=FOOTER):
        self.prs = Presentation(template)
        self.module_label = module_label
        self.footer = footer
        self._strip_slides()
        self._rebrand()
        self.W = self.prs.slide_width
        self.n = 0
        self.descs = {}       # {заголовок слайда: пояснение} — пояснение выводится полосой внизу слайда
        self._used = set()
        self._desc = None
        self.notes_map = self._load_notes()   # подробные комментарии докладчика: <скрипт>_notes.py
        self._notes_used = set()

    @staticmethod
    def _load_notes():
        """Комментарии докладчика лежат рядом со скриптом модуля: module1.py -> module1_notes.py (NOTES = {заголовок: текст})."""
        script = os.path.abspath(sys.argv[0])
        path = os.path.splitext(script)[0] + "_notes.py"
        if not os.path.exists(path):
            return {}
        spec = importlib.util.spec_from_file_location(os.path.basename(path)[:-3], path)
        mod = importlib.util.module_from_spec(spec); spec.loader.exec_module(mod)
        return mod.NOTES

    def _notes(self, title, short):
        """Подробный комментарий из файла; прежняя короткая заметка остаётся в конце."""
        # повторяющийся заголовок (раздел и слайд с тем же именем): второй — «Заголовок (2)»
        self._seen = getattr(self, "_seen", {})
        self._seen[title] = self._seen.get(title, 0) + 1
        key = title if self._seen[title] == 1 else f"{title} ({self._seen[title]})"
        detail = self.notes_map.get(key)
        if not detail:
            return short
        self._notes_used.add(key)
        return detail.strip() + (f"\n\nДополнительно: {short}" if short else "")

    # ---------- подготовка шаблона ----------
    def _strip_slides(self):
        sldIdLst = self.prs.slides._sldIdLst
        for sldId in list(sldIdLst):
            self.prs.part.drop_rel(sldId.rId)
            sldIdLst.remove(sldId)

    def _rebrand(self):
        """Убираем логотип и копирайт Microsoft из макетов: курс не является курсом Microsoft."""
        for layout in self.prs.slide_layouts:
            for sh in list(layout.shapes):
                if sh.shape_type == 13 and "logo" in sh.name.lower():
                    sh._element.getparent().remove(sh._element)
                elif sh.has_text_frame and ("Microsoft" in sh.text_frame.text):
                    for p in sh.text_frame.paragraphs:
                        for r in p.runs:
                            r.text = r.text.replace("© Copyright Microsoft Corporation. All rights reserved.", self.footer)\
                                           .replace("Microsoft confidential", "")
        for sh in self.prs.slide_master.shapes:
            if sh.has_text_frame and "Microsoft" in sh.text_frame.text:
                for p in sh.text_frame.paragraphs:
                    for r in p.runs:
                        r.text = r.text.replace("© Copyright Microsoft Corporation. All rights reserved.", self.footer)

    # ---------- низкоуровневые помощники ----------
    def _slide(self, layout_idx, notes=None):
        s = self.prs.slides.add_slide(self.prs.slide_layouts[layout_idx])
        self.n += 1
        if notes:
            ns = s.notes_slide
            tf = ns.notes_text_frame
            if tf is None:  # в мастере заметок шаблона нет области текста — добавляем
                from pptx.oxml import parse_xml
                sp = parse_xml(
                    '<p:sp xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
                    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
                    '<p:nvSpPr><p:cNvPr id="3" name="Notes Placeholder 2"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>'
                    '<p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>'
                    '<p:spPr><a:xfrm><a:off x="685800" y="4400550"/><a:ext cx="5486400" cy="3600450"/></a:xfrm></p:spPr>'
                    '<p:txBody><a:bodyPr/><a:lstStyle/><a:p/></p:txBody></p:sp>')
                ns.shapes._spTree.append(sp)
                tf = ns.notes_text_frame
            tf.text = notes
        return s

    def _ph(self, slide, idx):
        for ph in slide.placeholders:
            if ph.placeholder_format.idx == idx:
                return ph
        return None

    def _set(self, ph, text):
        if ph is not None:
            ph.text_frame.text = text

    def _clear_empty_ph(self, slide):
        for ph in list(slide.placeholders):
            if ph.has_text_frame and not ph.text_frame.text.strip():
                ph._element.getparent().remove(ph._element)

    def _footer(self, slide):
        tb = slide.shapes.add_textbox(Inches(0.63), Inches(7.0), Inches(8), Inches(0.25))
        tf = tb.text_frame; tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
        p = tf.paragraphs[0]; p.alignment = PP_ALIGN.LEFT
        r = p.add_run(); r.text = f"{self.footer} · {self.module_label}"
        r.font.size = Pt(9); r.font.color.rgb = MUTED
        tb2 = slide.shapes.add_textbox(Inches(12.2), Inches(7.0), Inches(0.5), Inches(0.25))
        tf2 = tb2.text_frame; tf2.margin_left = tf2.margin_right = tf2.margin_top = tf2.margin_bottom = 0
        p2 = tf2.paragraphs[0]; p2.alignment = PP_ALIGN.RIGHT
        r2 = p2.add_run(); r2.text = str(self.n); r2.font.size = Pt(9); r2.font.color.rgb = MUTED

    def text(self, slide, x, y, w, h, runs, size=16, color=DARK, bold=False, align=PP_ALIGN.LEFT,
             anchor=MSO_ANCHOR.TOP, font=None, bullets=False, spacing=6):
        """runs: str | list[str | (str, dict)] — каждый элемент списка = абзац."""
        tb = slide.shapes.add_textbox(x, y, w, h)
        tf = tb.text_frame; tf.word_wrap = True
        tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
        tf.vertical_anchor = anchor
        paras = runs if isinstance(runs, list) else [runs]
        for i, item in enumerate(paras):
            p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
            p.alignment = align
            p.space_after = Pt(spacing)
            segs = item if isinstance(item, tuple) and isinstance(item[0], list) else None
            txt, opt = (item, {}) if isinstance(item, str) else item
            if bullets:
                self._bullet(p)
            r = p.add_run(); r.text = txt
            f = r.font; f.size = Pt(opt.get("size", size)); f.bold = opt.get("bold", bold)
            f.color.rgb = opt.get("color", color)
            if opt.get("font", font): f.name = opt.get("font", font)
        return tb

    def _bullet(self, p):
        pPr = p._p.get_or_add_pPr()
        pPr.set("marL", str(Emu(Inches(0.22)))); pPr.set("indent", str(-Emu(Inches(0.22))))
        for tag in ("a:buNone", "a:buChar", "a:buAutoNum"):
            for el in pPr.findall(qn(tag)): pPr.remove(el)
        bu = pPr.makeelement(qn("a:buChar"), {"char": "•"})
        pPr.append(bu)

    def box(self, slide, x, y, w, h, fill, line=None, radius=0.08, shape=MSO_SHAPE.ROUNDED_RECTANGLE):
        s = slide.shapes.add_shape(shape, x, y, w, h)
        s.fill.solid(); s.fill.fore_color.rgb = fill
        if line is None: s.line.fill.background()
        else: s.line.color.rgb = line; s.line.width = Pt(1)
        s.shadow.inherit = False
        if shape == MSO_SHAPE.ROUNDED_RECTANGLE:
            s.adjustments[0] = radius
        s.text_frame.text = ""
        return s

    def circle_num(self, slide, x, y, d, label, color):
        c = slide.shapes.add_shape(MSO_SHAPE.OVAL, x, y, d, d)
        c.fill.solid(); c.fill.fore_color.rgb = color; c.line.fill.background(); c.shadow.inherit = False
        tf = c.text_frame; tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
        tf.vertical_anchor = MSO_ANCHOR.MIDDLE
        p = tf.paragraphs[0]; p.alignment = PP_ALIGN.CENTER
        r = p.add_run(); r.text = str(label); r.font.size = Pt(16 if len(str(label)) < 3 else 11)
        r.font.bold = True; r.font.color.rgb = WHITE
        return c

    def arrow(self, slide, x, y, w, h, color=MUTED):
        a = slide.shapes.add_shape(MSO_SHAPE.RIGHT_ARROW, x, y, w, h)
        a.fill.solid(); a.fill.fore_color.rgb = color; a.line.fill.background(); a.shadow.inherit = False
        return a

    def code_block(self, slide, x, y, w, h, code, size=None):
        lines_ = code.rstrip("\n").split("\n"); nlines = len(lines_)
        if size is None:  # крупнейший кегль, при котором код помещается в блок
            wpt = (w - Inches(0.5)) / 12700; hpt = (h - Inches(0.45)) / 12700
            maxlen = max(len(l) for l in lines_)
            size = int(min(16, wpt / (0.62 * maxlen), hpt / (1.45 * nlines)))
        h = min(h, Inches(0.45 + nlines * size * 1.45 / 72))  # высота по содержимому
        self.box(slide, x, y, w, h, CODE_BG, radius=0.03)
        tb = slide.shapes.add_textbox(x + Inches(0.25), y + Inches(0.2), w - Inches(0.5), h - Inches(0.4))
        tf = tb.text_frame; tf.word_wrap = True
        tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
        for i, line in enumerate(code.rstrip("\n").split("\n")):
            p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
            p.space_after = Pt(1)
            r = p.add_run(); r.text = line if line else " "
            r.font.name = CODE_FONT; r.font.size = Pt(size)
            r.font.color.rgb = CODE_CMT if line.lstrip().startswith("#") else CODE_FG
        return tb

    def _content(self, title, subtitle=None, notes=None):
        self._desc = self.descs.get(title)
        if self._desc: self._used.add(title)
        s = self._slide(L_CONTENT, self._notes(title, notes))
        s.shapes.title.text = title
        self._set(self._ph(s, 14), subtitle or "")
        self._clear_empty_ph(s)
        self._footer(s)
        return s

    DESC_TOP = Inches(5.85)

    def _desc_band(self, slide, y=None, x=None, w=None):
        """Полоса пояснения внизу слайда (или в заданной области справа)."""
        text = self._desc
        if not text: return
        if x is not None:  # колонка справа
            self.box(slide, x, y, w, Inches(6.8) - y, TINTS[4], radius=0.04)
            self.text(slide, x + Inches(0.2), y + Inches(0.2), w - Inches(0.4), Inches(6.6) - y, text, size=14, color=DARK)
            return
        y = y or self.DESC_TOP
        h = Inches(6.85) - y
        self.box(slide, Inches(0.64), y, Inches(12.05), h, TINTS[4], radius=0.06)
        bar = slide.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(0.64), y + Inches(0.12), Inches(0.07), h - Inches(0.24))
        bar.fill.solid(); bar.fill.fore_color.rgb = ACCENTS[0]; bar.line.fill.background(); bar.shadow.inherit = False
        self.text(slide, Inches(0.95), y, Inches(11.55), h, text, size=14, color=DARK, anchor=MSO_ANCHOR.MIDDLE, spacing=0)

    # ---------- типы слайдов ----------
    def title(self, title, subtitle, notes=None):
        s = self._slide(L_TITLE, self._notes(title, notes))
        s.shapes.title.text = title
        self._set(self._ph(s, 12), subtitle)
        self._clear_empty_ph(s)
        return s

    def section(self, title, subtitle=None, notes=None):
        s = self._slide(L_SECTION, self._notes(title, notes))
        s.shapes.title.text = title
        self._set(self._ph(s, 12), subtitle or "")
        self._clear_empty_ph(s)
        return s

    def objectives(self, title, lead, items, notes=None):
        s = self._content(title, lead, notes)
        top = Inches(2.0); step = Inches(min(0.95, 4.6 / max(len(items), 1)))
        for i, it in enumerate(items):
            y = top + step * i
            self.circle_num(s, Inches(0.9), y, Inches(0.5), i + 1, ACCENTS[i % 4])
            self.text(s, Inches(1.6), y, Inches(10.5), Inches(0.5), it, size=18, anchor=MSO_ANCHOR.MIDDLE)
        return s

    def bullets(self, title, subtitle, items, notes=None, visual=None):
        """visual: ('stat', big, caption) | ('code', code) | None"""
        s = self._content(title, subtitle, notes)
        d = bool(self._desc)
        w = Inches(6.6) if visual else Inches(11.8)
        self.text(s, Inches(0.64), Inches(2.0), w, Inches(3.7 if d else 4.8), items, size=17 if d else 18,
                  bullets=True, spacing=7 if d else 10)
        if visual and visual[0] == "stat":
            self.box(s, Inches(7.9), Inches(2.0), Inches(4.8), Inches(3.6 if d else 4.4), TINTS[0])
            self.text(s, Inches(8.1), Inches(2.2 if d else 2.4), Inches(4.4), Inches(1.8 if d else 2.0), visual[1], size=40, bold=True,
                      color=ACCENTS[0], align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
            self.text(s, Inches(8.2), Inches(4.1 if d else 4.7), Inches(4.2), Inches(1.3), visual[2], size=16,
                      color=MUTED, align=PP_ALIGN.CENTER)
        elif visual and visual[0] == "code":
            self.code_block(s, Inches(7.6), Inches(2.0), Inches(5.1), Inches(3.6 if d else 4.6), visual[1])
        self._desc_band(s)
        return s

    def cards(self, title, subtitle, items, notes=None, numbered=False):
        """items: [(заголовок, текст)] — 2..4 карточки в ряд, 5..6 — в две строки."""
        s = self._content(title, subtitle, notes)
        n = len(items); cols = n if n <= 4 else 3; rows = 1 if n <= 4 else 2
        gap = Inches(0.3); x0 = Inches(0.64); W = Inches(12.05)
        cw = int((W - gap * (cols - 1)) / cols)
        d = bool(self._desc)
        ch = Inches(3.2) if rows == 1 else (Inches(1.72) if d else Inches(2.25))
        for i, (head, body) in enumerate(items):
            r, c = divmod(i, cols)
            x = x0 + (cw + gap) * c; y = Inches(2.0) + (ch + gap) * r
            self.box(s, x, y, cw, ch, TINTS[i % 4])
            if numbered:
                self.circle_num(s, x + Inches(0.25), y + Inches(0.25), Inches(0.45), i + 1, ACCENTS[i % 4])
                hx = x + Inches(0.85)
            else:
                hx = x + Inches(0.25)
            self.text(s, hx, y + Inches(0.25), cw - (hx - x) - Inches(0.2), Inches(0.5), head, size=18, bold=True,
                      color=ACCENTS[i % 4], anchor=MSO_ANCHOR.MIDDLE)
            by = Inches(0.78) if (d and rows == 2) else Inches(0.9)
            self.text(s, x + Inches(0.25), y + by, cw - Inches(0.5), ch - by - Inches(0.15),
                      body if isinstance(body, list) else [body], size=(14 if (d and rows == 2) else (15 if cols >= 4 else 16)),
                      color=DARK, bullets=isinstance(body, list))
        self._desc_band(s)
        return s

    def two_col(self, title, subtitle, left, right, notes=None):
        """left/right: (заголовок, [пункты])"""
        s = self._content(title, subtitle, notes)
        for i, (head, items) in enumerate([left, right]):
            x = Inches(0.64) + Inches(6.2) * i
            d = bool(self._desc)
            self.box(s, x, Inches(2.0), Inches(5.85), Inches(3.65 if d else 4.6), TINTS[i])
            self.text(s, x + Inches(0.3), Inches(2.15 if d else 2.2), Inches(5.3), Inches(0.5), head, size=20, bold=True, color=ACCENTS[i])
            self.text(s, x + Inches(0.3), Inches(2.75 if d else 2.9), Inches(5.3), Inches(2.8 if d else 3.6), items,
                      size=15 if d else 16, bullets=True, spacing=6 if d else 8)
        self._desc_band(s)
        return s

    def code(self, title, subtitle, code, notes=None, side=None, size=None):
        """side: список пояснений справа (или None — код на всю ширину)"""
        s = self._content(title, subtitle, notes)
        d = bool(self._desc)
        cw = Inches(8.2) if (side or d) else Inches(12.05)
        if d:  # код по высоте до полосы пояснения, если кегль остаётся читаемым
            short = self._code_size(cw, Inches(3.75), code) if size is None else size
            full = self._code_size(cw, Inches(4.85), code) if size is None else size
            fits = self._code_h(code, short) <= Inches(3.75) and short >= min(full, 11)
        if side:
            if d and fits:
                self.code_block(s, Inches(0.64), Inches(1.95), cw, Inches(3.75), code, size=size or short)
                self.text(s, Inches(9.15), Inches(2.0), Inches(3.55), Inches(3.7), side, size=14, bullets=True, spacing=7)
                self._desc_band(s)
            elif d:  # длинный код: пояснение — над пунктами в правой колонке
                self.code_block(s, Inches(0.64), Inches(1.95), cw, Inches(4.85), code, size=size)
                lines = -(-len(self._desc) * 13 * 0.5 / 72 // 3.15)
                dh = Inches(0.3 + lines * 13 * 1.25 / 72)
                self.box(s, Inches(9.05), Inches(1.95), Inches(3.65), dh, TINTS[4], radius=0.05)
                self.text(s, Inches(9.2), Inches(2.1), Inches(3.35), dh - Inches(0.2), self._desc, size=13, spacing=0)
                self.text(s, Inches(9.15), Inches(1.95) + dh + Inches(0.2), Inches(3.55), Inches(4.6) - dh, side,
                          size=13, bullets=True, spacing=6)
            else:
                self.code_block(s, Inches(0.64), Inches(1.95), cw, Inches(4.85), code, size=size)
                self.text(s, Inches(9.15), Inches(2.0), Inches(3.55), Inches(4.8), side, size=15, bullets=True, spacing=10)
        elif d and fits:
            self.code_block(s, Inches(0.64), Inches(1.95), Inches(12.05), Inches(3.75), code, size=size)
            self._desc_band(s)
        elif d:
            self.code_block(s, Inches(0.64), Inches(1.95), cw, Inches(4.85), code, size=size)
            self._desc_band(s, y=Inches(1.95), x=Inches(9.15), w=Inches(3.55))
        else:
            self.code_block(s, Inches(0.64), Inches(1.95), Inches(12.05), Inches(4.85), code, size=size)
        return s

    @staticmethod
    def _code_size(w, h, code):
        lines_ = code.rstrip("\n").split("\n")
        wpt = (w - Inches(0.5)) / 12700; hpt = (h - Inches(0.45)) / 12700
        return int(min(16, wpt / (0.62 * max(len(l) for l in lines_)), hpt / (1.45 * len(lines_))))

    @staticmethod
    def _code_h(code, size):
        return Inches(0.45 + len(code.rstrip("\n").split("\n")) * size * 1.45 / 72)

    def table(self, title, subtitle, header, rows, notes=None, col_w=None, size=14):
        s = self._content(title, subtitle, notes)
        nr, nc = len(rows) + 1, len(header)
        h = Inches(0.5) * nr
        gt = s.shapes.add_table(nr, nc, Inches(0.64), Inches(2.0), Inches(12.05), h)
        tbl = gt.table
        tblPr = tbl._tbl.tblPr
        style = tblPr.find(qn("a:tableStyleId"))
        if style is None:
            style = tblPr.makeelement(qn("a:tableStyleId"), {}); tblPr.append(style)
        style.text = "{5940675A-B579-460E-94D1-54222C63F5DA}"  # No Style, Table Grid
        if col_w:
            for i, w in enumerate(col_w): tbl.columns[i].width = Inches(w)
        for r in range(nr):
            for c in range(nc):
                cell = tbl.cell(r, c)
                val = header[c] if r == 0 else rows[r - 1][c]
                cell.text = ""
                p = cell.text_frame.paragraphs[0]
                run = p.add_run(); run.text = val
                run.font.size = Pt(size); run.font.bold = (r == 0 or c == 0)
                run.font.color.rgb = WHITE if r == 0 else DARK
                if c == 0 and r > 0 and val.startswith(("FROM", "RUN", "COPY", "CMD", "ENTRY", "WORK", "ENV", "EXPOSE", "USER", "ARG", "ADD", "VOLUME", "HEALTH")):
                    run.font.name = CODE_FONT
                cell.fill.solid()
                cell.fill.fore_color.rgb = ACCENTS[0] if r == 0 else (TINTS[0] if r % 2 else WHITE)
                cell.margin_left = cell.margin_right = Inches(0.12)
                cell.margin_top = cell.margin_bottom = Inches(0.06)
                cell.vertical_anchor = MSO_ANCHOR.MIDDLE
        if self._desc:
            widths = [tbl.columns[i].width / 914400 for i in range(nc)]
            est = 0
            for r in range(nr):
                vals = header if r == 0 else rows[r - 1]
                lines = max(-(-len(v) * size * 0.52 / 72 // max(widths[c] - 0.24, 0.5)) or 1 for c, v in enumerate(vals))
                est += max(0.5, lines * size * 1.25 / 72 + 0.14)
            top = Inches(2.0 + est + 0.25)
            self._desc_band(s, y=max(self.DESC_TOP, top) if top <= Inches(6.0) else Inches(6.0))
        return s

    def process(self, title, subtitle, steps, notes=None, caption=None):
        """steps: [(заголовок, текст)] — горизонтальный поток со стрелками"""
        s = self._content(title, subtitle, notes)
        n = len(steps); gap = Inches(0.45); W = Inches(12.05)
        d = bool(self._desc)
        bw = int((W - gap * (n - 1)) / n); y = Inches(2.3)
        bh = Inches(2.45) if (d and caption) else Inches(3.0)
        for i, (head, body) in enumerate(steps):
            x = Inches(0.64) + (bw + gap) * i
            self.box(s, x, y, bw, bh, TINTS[i % 4])
            self.circle_num(s, x + int(bw / 2) - Inches(0.28), y - Inches(0.28), Inches(0.56), i + 1, ACCENTS[i % 4])
            self.text(s, x + Inches(0.15), y + Inches(0.45), bw - Inches(0.3), Inches(0.7), head, size=16, bold=True,
                      color=ACCENTS[i % 4], align=PP_ALIGN.CENTER, anchor=MSO_ANCHOR.MIDDLE)
            self.text(s, x + Inches(0.15), y + Inches(1.2), bw - Inches(0.3), bh - Inches(1.3), body, size=13,
                      align=PP_ALIGN.CENTER)
            if i < n - 1:
                self.arrow(s, x + bw + Inches(0.08), y + int(bh / 2) - Inches(0.15), gap - Inches(0.16), Inches(0.3))
        if caption:
            cy = Inches(4.95) if d else Inches(5.75)
            self.box(s, Inches(0.64), cy, W, Inches(0.7 if d else 0.8), TINTS[4])
            self.text(s, Inches(0.9), cy, W - Inches(0.5), Inches(0.7 if d else 0.8), caption, size=15,
                      anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
        self._desc_band(s)
        return s

    def stack(self, title, subtitle, left, right, notes=None):
        """Сравнение двух «стопок» слоёв: left/right = (подпись, [слои сверху вниз], [цвета-индексы])"""
        s = self._content(title, subtitle, notes)
        for k, (cap, layers, kinds) in enumerate([left, right]):
            x0 = Inches(0.9) + Inches(6.2) * k; w = Inches(5.3)
            self.text(s, x0, Inches(1.95), w, Inches(0.45), cap, size=18, bold=True, color=ACCENTS[k], align=PP_ALIGN.CENTER)
            y = Inches(2.5); lh = Inches(3.2 if self._desc else 4.2) / len(layers)
            for i, (layer, kind) in enumerate(zip(layers, kinds)):
                if isinstance(layer, list):  # несколько блоков в строке
                    bw = int((w - Inches(0.1) * (len(layer) - 1)) / len(layer))
                    for j, sub in enumerate(layer):
                        b = self.box(s, x0 + (bw + Inches(0.1)) * j, y, bw, lh - Inches(0.08), TINTS[kind], radius=0.12)
                        self._center_label(s, b, sub, ACCENTS[kind])
                else:
                    b = self.box(s, x0, y, w, lh - Inches(0.08), TINTS[kind], radius=0.12)
                    self._center_label(s, b, layer, ACCENTS[kind])
                y += lh
        self._desc_band(s)
        return s

    def _center_label(self, slide, shape, text, color):
        tf = shape.text_frame; tf.word_wrap = True
        tf.margin_left = tf.margin_right = Inches(0.05); tf.vertical_anchor = MSO_ANCHOR.MIDDLE
        p = tf.paragraphs[0]; p.alignment = PP_ALIGN.CENTER
        r = p.add_run(); r.text = text; r.font.size = Pt(13); r.font.bold = True; r.font.color.rgb = color

    def quiz(self, title, question, options, notes=None):
        s = self._content(title, "Выберите один ответ", notes)
        self.box(s, Inches(0.64), Inches(1.95), Inches(12.05), Inches(4.85), WHITE, line=RGBColor(0xD9, 0xDE, 0xE5))
        self.text(s, Inches(1.0), Inches(2.2), Inches(11.3), Inches(0.9), question, size=20, bold=True)
        for i, o in enumerate(options):
            y = Inches(3.3) + Inches(0.8) * i
            self.circle_num(s, Inches(1.0), y, Inches(0.45), "АБВГ"[i], ACCENTS[i % 4])
            self.text(s, Inches(1.7), y, Inches(10.6), Inches(0.45), o, size=17, anchor=MSO_ANCHOR.MIDDLE)
        return s

    def save(self, path):
        unused = set(self.descs) - self._used
        if unused:
            raise SystemExit(f"Пояснения без слайдов: {sorted(unused)}")
        unused = set(self.notes_map) - self._notes_used
        if unused:
            raise SystemExit(f"Комментарии без слайдов: {sorted(unused)}")
        self.prs.save(path)
