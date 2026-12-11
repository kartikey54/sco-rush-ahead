"""A small, dependency-free PDF writer for printing IRIS BI widgets.

Only what a printed report needs: Helvetica text, filled rectangles and lines,
automatic page breaks. Output is plain PDF 1.4 that any viewer opens.
"""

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
