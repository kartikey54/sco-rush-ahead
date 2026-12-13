"""A small, dependency-free PDF writer for printing IRIS BI widgets.

Only what a printed report needs: Helvetica text, filled rectangles and lines,
automatic page breaks. Output is plain PDF 1.4 that any viewer opens.
"""

import os

PAGE_W, PAGE_H = 612, 792          # US Letter, points
MARGIN = 40
INK = (0.11, 0.13, 0.17)
MUTED = (0.42, 0.45, 0.50)
ACCENT = (0.73, 0.16, 0.16)        # cranberry
ACCENT2 = (0.11, 0.42, 0.33)       # pine
RULE = (0.85, 0.86, 0.88)


def _esc(s):
    s = str(s).replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    s = s.replace("–", "-").replace("—", "-").replace("’", "'").replace("‘", "'")
    s = s.replace("“", '"').replace("”", '"').replace("…", "...")
    return s.encode("latin-1", "replace").decode("latin-1")


# Helvetica advance widths (per 1000 em) for ASCII 32..126, to measure and fit text
_HW = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556,
       556, 556, 556, 278, 278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833,
       722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556,
       556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334,
       260, 334, 584]


def text_width(s, size, bold=False):
    w = 0
    for ch in str(s):
        o = ord(ch)
        w += _HW[o - 32] if 32 <= o <= 126 else 556
    return w * size / 1000.0 * (1.06 if bold else 1.0)


def fit(s, size, width, bold=False):
    s = str(s)
    if text_width(s, size, bold) <= width:
        return s
    while s and text_width(s + "...", size, bold) > width:
        s = s[:-1]
    return s + "..."


class Doc:
    def __init__(self, title="Report"):
        self.title = title
        self.pages = []
        self.ops = None
        self.y = 0
        self.new_page()

    # ------------------------------------------------------------ primitives
    def new_page(self):
        self.ops = []
        self.pages.append(self.ops)
        self.y = PAGE_H - MARGIN

    def color(self, rgb, stroke=False):
        self.ops.append("%.3f %.3f %.3f %s" % (rgb[0], rgb[1], rgb[2], "RG" if stroke else "rg"))

    def text(self, x, y, s, size=10, bold=False, rgb=INK):
        self.color(rgb)
        self.ops.append("BT /%s %.1f Tf %.2f %.2f Td (%s) Tj ET" % ("F2" if bold else "F1", size, x, y, _esc(s)))

    def text_right(self, xr, y, s, size=10, bold=False, rgb=INK):
        self.text(xr - text_width(s, size, bold), y, s, size, bold, rgb)

    def rect(self, x, y, w, h, rgb):
        self.color(rgb)
        self.ops.append("%.2f %.2f %.2f %.2f re f" % (x, y, w, h))

    def line(self, x1, y1, x2, y2, rgb=RULE, width=0.6):
        self.color(rgb, stroke=True)
        self.ops.append("%.2f w %.2f %.2f m %.2f %.2f l S" % (width, x1, y1, x2, y2))

    def need(self, h):
        if self.y - h < MARGIN + 20:
            self.new_page()

    # --------------------------------------------------------------- blocks
    def heading(self, title, subtitle=None):
        self.need(60)
        self.rect(MARGIN, self.y - 4, 28, 4, ACCENT)
        self.y -= 26
        self.text(MARGIN, self.y, title, 20, True)
        if subtitle:
            self.y -= 16
            self.text(MARGIN, self.y, subtitle, 10, False, MUTED)
        self.y -= 18

    def tiles(self, items):
        """items: [(label, value, note)] in one row of up to 4 tiles."""
        self.need(70)
        n = max(1, len(items))
        gap = 10
        w = (PAGE_W - 2 * MARGIN - gap * (n - 1)) / n
        top = self.y
        for i, (label, value, note) in enumerate(items):
            x = MARGIN + i * (w + gap)
            self.rect(x, top - 58, w, 58, (0.965, 0.96, 0.95))
            self.text(x + 10, top - 16, fit(label, 8, w - 20), 8, True, MUTED)
            self.text(x + 10, top - 36, fit(value, 16, w - 20, True), 16, True)
            if note:
                self.text(x + 10, top - 50, fit(note, 7.5, w - 20), 7.5, False, MUTED)
        self.y = top - 72

    def widget(self, title, columns, rows, caption=None, bar_col=1, max_rows=14, money_cols=()):
        """A printed pivot: title, table, and a bar for the first measure column."""
        rows = rows[:max_rows]
        h = 34 + 15 * (len(rows) + 1) + (12 if caption else 0)
        self.need(min(h, PAGE_H - 2 * MARGIN - 40))
        self.text(MARGIN, self.y, title, 12, True)
        self.y -= 6
        if caption:
            self.y -= 10
            self.text(MARGIN, self.y, fit(caption, 8, PAGE_W - 2 * MARGIN), 8, False, MUTED)
        self.y -= 16
        width = PAGE_W - 2 * MARGIN
        label_w = width * 0.36
        bar_w = width * 0.22
        ncol = max(1, len(columns) - 1)
        col_w = (width - label_w - bar_w) / ncol
        # header
        self.text(MARGIN, self.y, fit(columns[0] if columns else "", 8, label_w - 6), 8, True, MUTED)
        for j, c in enumerate(columns[1:]):
            self.text_right(MARGIN + label_w + (j + 1) * col_w - 4, self.y, fit(c, 8, col_w - 6), 8, True, MUTED)
        self.y -= 5
        self.line(MARGIN, self.y, MARGIN + width, self.y)
        nums = []
        for r in rows:
            try:
                nums.append(abs(float(r[bar_col])))
            except (TypeError, ValueError, IndexError):
                nums.append(0.0)
        top = max(nums) if nums and max(nums) > 0 else 1.0
        for i, r in enumerate(rows):
            if self.y < MARGIN + 30:
                self.new_page()
            self.y -= 13
            self.text(MARGIN, self.y, fit(r[0], 9, label_w - 6), 9)
            for j, v in enumerate(r[1:]):
                self.text_right(MARGIN + label_w + (j + 1) * col_w - 4, self.y, fmt(v, (j + 1) in money_cols), 9)
            bw = (bar_w - 8) * nums[i] / top
            self.rect(MARGIN + width - bar_w + 8, self.y - 1, max(bw, 0.5), 8, ACCENT if i == 0 else ACCENT2)
            self.y -= 2
            self.line(MARGIN, self.y, MARGIN + width, self.y, (0.93, 0.93, 0.94), 0.4)
        self.y -= 18

    def paragraph(self, s, size=9, rgb=INK, width=None):
        width = width or PAGE_W - 2 * MARGIN
        words = str(s).split()
        line = ""
        for w in words:
            trial = (line + " " + w).strip()
            if text_width(trial, size) > width and line:
                self.need(size + 4)
                self.text(MARGIN, self.y, line, size, False, rgb)
                self.y -= size + 3
                line = w
            else:
                line = trial
        if line:
            self.need(size + 4)
            self.text(MARGIN, self.y, line, size, False, rgb)
            self.y -= size + 3
        self.y -= 4

    # ------------------------------------------------- report pages (DSW)
    def page_title(self, title, subtitle=None):
        """Start a new report page (unless the current one is still empty) with a title."""
        if self.ops:
            self.new_page()
        self.rect(MARGIN, self.y - 4, 28, 4, ACCENT)
        self.y -= 24
        self.text(MARGIN, self.y, fit(title, 18, PAGE_W - 2 * MARGIN, True), 18, True)
        if subtitle:
            self.y -= 15
            self.text(MARGIN, self.y, fit(subtitle, 9.5, PAGE_W - 2 * MARGIN), 9.5, False, MUTED)
        self.y -= 16

    def grid(self, widgets, gap=14):
        """Lay widgets out on the page the way they were organised: size "full" takes a row,
        two "half" widgets share one. Each widget is drawn as its DSW type (chart or table)."""
        width = PAGE_W - 2 * MARGIN
        half = (width - gap) / 2
        i = 0
        while i < len(widgets):
            w = widgets[i]
            pair = w.get("size") == "half" and i + 1 < len(widgets) and widgets[i + 1].get("size") == "half"
            h = float(w.get("height") or (230 if w.get("size") == "half" else 250))
            if not pair and w.get("size") != "half" and chart_kind(w.get("type")) == "table":
                h = min(h, 52 + 13 * (len(w.get("rows") or []) + 1))
            if not pair and (w.get("error") or w.get("skipped")):
                h = 44
            if pair:
                h = max(h, float(widgets[i + 1].get("height") or 230))
            if self.y - h < MARGIN + 20:
                self.new_page()
            if pair:
                self.box(MARGIN, self.y, half, h, w)
                self.box(MARGIN + half + gap, self.y, half, h, widgets[i + 1])
                i += 2
            else:
                self.box(MARGIN, self.y, half if w.get("size") == "half" else width, h, w)
                i += 1
            self.y -= h + gap

    def box(self, x, top, w, h, wd):
        """One widget in a box: title, caption, then its chart or table."""
        self.line(x, top, x + w, top, INK, 0.8)
        self.text(x, top - 14, fit(wd.get("title") or wd.get("name") or "", 11, w, True), 11, True)
        y = top - 26
        cap = wd.get("caption") or ""
        if wd.get("totalRows", 0) > len(wd.get("rows") or []):
            cap = (cap + " (first %d of %d)" % (len(wd["rows"]), wd["totalRows"])).strip()
        if cap:
            self.text(x, y, fit(cap, 7.5, w), 7.5, False, MUTED)
            y -= 12
        if wd.get("error") or wd.get("skipped"):
            self.text(x, y - 4, fit(wd.get("error") or wd.get("skipped"), 8, w), 8, False, MUTED)
            return
        rows = wd.get("rows") or []
        cols = wd.get("columns") or [""]
        if not rows:
            self.text(x, y - 4, "Nothing to show.", 8, False, MUTED)
            return
        kind = chart_kind(wd.get("type"))
        bottom = top - h
        money = tuple(i for i, c in enumerate(cols) if "$" in str(c) or "value" in str(c).lower())
        if kind == "table":
            self.table(x, y, w, bottom, cols, rows, money)
        elif kind == "pie":
            self.pie(x, y, w, bottom, cols, rows, 1 in money)
        elif kind in ("bar",):
            self.hbars(x, y, w, bottom, cols, rows, 1 in money)
        else:
            self.vchart(x, y, w, bottom, cols, rows, 1 in money, kind)

    def table(self, x, y, w, bottom, cols, rows, money=()):
        ncol = len(cols) - 1
        label_w = w * (0.42 if ncol > 1 else 0.6)
        keep = max(1, min(ncol, int((w - label_w) // 56)))
        col_w = (w - label_w) / keep
        self.text(x, y - 8, fit(cols[0], 7.5, label_w - 4), 7.5, True, MUTED)
        for j in range(keep):
            self.text_right(x + label_w + (j + 1) * col_w - 2, y - 8, fit(cols[j + 1], 7.5, col_w - 4), 7.5, True, MUTED)
        y -= 12
        self.line(x, y, x + w, y)
        for r in rows:
            if y - 12 < bottom:
                break
            y -= 11
            self.text(x, y, fit(r[0], 8, label_w - 4), 8)
            for j in range(keep):
                v = r[j + 1] if j + 1 < len(r) else ""
                self.text_right(x + label_w + (j + 1) * col_w - 2, y, fmt(v, (j + 1) in money), 8)
            y -= 2
            self.line(x, y, x + w, y, (0.93, 0.93, 0.94), 0.4)

    def hbars(self, x, y, w, bottom, cols, rows, money):
        self.text(x, y - 8, fit(cols[1] if len(cols) > 1 else "", 7.5, w), 7.5, True, MUTED)
        y -= 14
        vals = [_num(r[1] if len(r) > 1 else 0) for r in rows]
        top = max([abs(v) for v in vals] + [1e-9])
        label_w = w * 0.38
        bar_w = w - label_w - 50
        step = min(16, max(10, (y - bottom) / max(1, len(rows))))
        for i, r in enumerate(rows):
            if y - step < bottom:
                break
            y -= step
            self.text(x, y + 1, fit(r[0], 7.5, label_w - 4), 7.5)
            bw = bar_w * abs(vals[i]) / top
            self.rect(x + label_w, y, max(bw, 0.5), step * 0.6, ACCENT if i == 0 else ACCENT2)
            self.text(x + label_w + bw + 4, y + 1, fmt(vals[i], money), 7.5, False, MUTED)

    def vchart(self, x, y, w, bottom, cols, rows, money, kind="column"):
        """Column, line or area chart of the first measure (DSW columnChart / lineChart / areaChart)."""
        self.text(x, y - 8, fit(cols[1] if len(cols) > 1 else "", 7.5, w), 7.5, True, MUTED)
        y -= 14
        vals = [_num(r[1] if len(r) > 1 else 0) for r in rows]
        top = max(vals + [1e-9])
        ax_l, ax_b, ax_t = x + 8, bottom + 22, y - 10
        ax_r = x + w - 4
        hgt = max(10, ax_t - ax_b)
        self.line(ax_l, ax_b, ax_r, ax_b, MUTED, 0.6)
        self.text(ax_l, ax_t + 2, fmt(top, money), 7, False, MUTED)
        self.line(ax_l, ax_t, ax_r, ax_t, (0.93, 0.93, 0.94), 0.4)
        n = len(rows)
        slot = (ax_r - ax_l) / max(1, n)
        # drop a prefix every label shares ("Week of ...") so the axis shows what differs
        labels = [str(r[0]) for r in rows]
        pre = os.path.commonprefix(labels) if n > 1 else ""
        pre = pre[:pre.rfind(" ") + 1] if " " in pre else ""
        if pre:
            labels = [l[len(pre):] for l in labels]
            self.text(ax_r - text_width(pre.strip(), 6.5), ax_b - 19, pre.strip(), 6.5, False, MUTED)
        pts = []
        for i, r in enumerate(rows):
            cx = ax_l + slot * (i + 0.5)
            vh = hgt * max(vals[i], 0) / top
            pts.append((cx, ax_b + vh))
            if kind == "column":
                bw = min(28, slot * 0.7)
                self.rect(cx - bw / 2, ax_b, bw, max(vh, 0.5), ACCENT if i == 0 else ACCENT2)
            if n <= 12 or i % max(1, n // 8) == 0:
                self.text(cx - min(slot, 60) / 2, ax_b - 10, fit(labels[i], 6.5, min(slot, 60) - 2), 6.5, False, MUTED)
        if kind in ("line", "area") and pts:
            if kind == "area" and len(pts) > 1:
                path = "%.2f %.2f m " % (pts[0][0], ax_b) + " ".join("%.2f %.2f l" % p for p in pts) + " %.2f %.2f l h f" % (pts[-1][0], ax_b)
                self.color((0.85, 0.92, 0.89))
                self.ops.append(path)
            self.color(ACCENT2, stroke=True)
            self.ops.append("1.6 w " + "%.2f %.2f m " % pts[0] + " ".join("%.2f %.2f l" % p for p in pts[1:]) + " S")
            for p in pts:
                self.rect(p[0] - 1.6, p[1] - 1.6, 3.2, 3.2, ACCENT2)

    def pie(self, x, y, w, bottom, cols, rows, money):
        import math
        vals = [max(_num(r[1] if len(r) > 1 else 0), 0) for r in rows]
        tot = sum(vals) or 1.0
        r_ = max(20, min((y - bottom) / 2 - 8, w * 0.22))
        cx, cy = x + r_ + 6, y - r_ - 8
        palette = [ACCENT, ACCENT2, (0.72, 0.47, 0.12), (0.35, 0.40, 0.55), (0.55, 0.55, 0.58), (0.80, 0.55, 0.50), (0.45, 0.65, 0.58)]
        a0 = math.pi / 2
        ly = y - 10
        for i, v in enumerate(vals):
            a1 = a0 - 2 * math.pi * v / tot
            col = palette[i % len(palette)]
            segs = max(2, int(abs(a1 - a0) / 0.1))
            path = "%.2f %.2f m " % (cx, cy)
            for k in range(segs + 1):
                a = a0 + (a1 - a0) * k / segs
                path += "%.2f %.2f l " % (cx + r_ * math.cos(a), cy + r_ * math.sin(a))
            self.color(col)
            self.ops.append(path + "h f")
            a0 = a1
            if ly - 10 > bottom:
                lx = cx + r_ + 16
                self.rect(lx, ly, 7, 7, col)
                self.text(lx + 11, ly, fit("%s  %s (%d%%)" % (r_label(rows[i]), fmt(v, money), round(100 * v / tot)), 7.5, x + w - lx - 12), 7.5)
                ly -= 11

    # ---------------------------------------------------------------- output
    def render(self, footer=None):
        objs = []

        def add(b):
            objs.append(b)
            return len(objs)

        f1 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
        f2 = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
        pages_id = len(objs) + 1
        objs.append(None)  # placeholder for Pages
        kids = []
        total = len(self.pages)
        for n, ops in enumerate(self.pages):
            foot = []
            if footer:
                foot.append("%.3f %.3f %.3f rg BT /F1 7.5 Tf %d %d Td (%s) Tj ET" % (MUTED + (MARGIN, 24, _esc(footer))))
            foot.append("%.3f %.3f %.3f rg BT /F1 7.5 Tf %d %d Td (%s) Tj ET" % (MUTED + (PAGE_W - MARGIN - 40, 24, "Page %d of %d" % (n + 1, total))))
            stream = "\n".join(ops + foot).encode("latin-1", "replace")
            c = add(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream")
            p = add(("<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] /Resources << /Font << /F1 %d 0 R /F2 %d 0 R >> >> /Contents %d 0 R >>"
                     % (pages_id, PAGE_W, PAGE_H, f1, f2, c)).encode())
            kids.append(p)
        objs[pages_id - 1] = ("<< /Type /Pages /Kids [%s] /Count %d >>" % (" ".join("%d 0 R" % k for k in kids), len(kids))).encode()
        info = add(("<< /Title (%s) /Producer (Rush Ahead for SCO) >>" % _esc(self.title)).encode("latin-1", "replace"))
        catalog = add(("<< /Type /Catalog /Pages %d 0 R >>" % pages_id).encode())
        out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
        offsets = []
        for i, b in enumerate(objs):
            offsets.append(len(out))
            out += b"%d 0 obj\n" % (i + 1) + b + b"\nendobj\n"
        xref = len(out)
        out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
        for o in offsets:
            out += b"%010d 00000 n \n" % o
        out += b"trailer\n<< /Size %d /Root %d 0 R /Info %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, catalog, info, xref)
        return bytes(out)


def fmt(v, money=False):
    if v is None or v == "":
        return ""
    try:
        f = float(v)
    except (TypeError, ValueError):
        return str(v)
    if money:
        return "$" + format(int(round(f)), ",")
    if abs(f - round(f)) < 1e-9:
        return format(int(round(f)), ",")
    return format(round(f, 1), ",")


def _num(v):
    try:
        return float(v)
    except (TypeError, ValueError):
        return 0.0


def r_label(row):
    return str(row[0]) if row else ""


# DSW widget types (lower-case IRIS BI subtypes, as DeepSeeWeb's widget-type.service maps them)
_KINDS = {
    "barchart": "bar", "barchartstacked": "bar", "hilowchart": "bar",
    "columnchart": "column", "columnchartstacked": "column", "columnchart3d": "column", "combochart": "column",
    "linechart": "line", "linechartmarkers": "line", "timechart": "line",
    "areachart": "area",
    "piechart": "pie", "donutchart": "pie", "donutchart3d": "pie", "piechart3d": "pie",
}


def chart_kind(dsw_type):
    """Map a DSW widget type to what the PDF draws: bar, column, line, area, pie or table."""
    return _KINDS.get(str(dsw_type or "").lower().replace("_", ""), "table")
