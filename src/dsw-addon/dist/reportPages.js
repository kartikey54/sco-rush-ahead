"use strict";
/***
 * Report pages: PDF reports from the widgets of a dashboard
 *
 * InterSystems Ideas Portal DPI-I-282, "PDF reports for IRIS BI":
 * "organize widgets on a list or several, and then print this view in a PDF file".
 *
 * Add a widget of type portlet `DSW.Addons.reportPages` to a dashboard. It shows the other
 * widgets of the dashboard. Put them on one list or several, set their order and width,
 * then press "Save PDF". Each list starts a new page. Charts are printed as DSW draws them
 * on screen, pivot tables as text tables, with the filters and drills of the moment.
 *
 * The arrangement is kept with the other widget settings of the dashboard (DSW storage).
 * A default arrangement can be given in the widget property `Data` as JSON:
 * {"title": "Monday pack", "lists": [{"title": "Orders", "widgets": ["w1", {"name": "w2", "size": "half"}]}]}
 *
 * The PDF file is written by this addon in the browser. No library, no server call.
 */
Object.defineProperty(exports, "__esModule", { value: true });
exports.ReportPages = void 0;
const tslib_1 = require("tslib");
const core_1 = require("@angular/core");
const base_widget_class_1 = require("../app/components/widgets/base-widget.class");
// Widths of Helvetica glyphs for characters 32..126, in 1/1000 of the font size
const HELVETICA = [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556,
    556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278,
    500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, 333,
    556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722,
    500, 500, 500, 334, 260, 334, 584];
// Characters of Windows-1252 that are not in Latin-1
const CP1252 = {
    '\u20ac': 128, '\u201a': 130, '\u0192': 131, '\u201e': 132, '\u2026': 133, '\u2020': 134, '\u2021': 135,
    '\u02c6': 136, '\u2030': 137, '\u0160': 138, '\u2039': 139, '\u0152': 140, '\u017d': 142, '\u2018': 145,
    '\u2019': 146, '\u201c': 147, '\u201d': 148, '\u2022': 149, '\u2013': 150, '\u2014': 151, '\u02dc': 152,
    '\u2122': 153, '\u0161': 154, '\u203a': 155, '\u0153': 156, '\u017e': 158, '\u0178': 159
};
/**
 * Converts text to the single byte characters of the PDF standard fonts (WinAnsi)
 */
function winAnsi(text) {
    let out = '';
    for (const ch of String(text === undefined || text === null ? '' : text)) {
        const code = ch.charCodeAt(0);
        if (ch === '\u00a0' || ch === '\u202f' || ch === '\u2009') {
            out += ' ';
        }
        else if (code < 32) {
            out += ' ';
        }
        else if (code < 127 || (code > 160 && code < 256 && ch.length === 1)) {
            out += ch;
        }
        else if (CP1252[ch]) {
            out += String.fromCharCode(CP1252[ch]);
        }
        else if (ch === '\u2212') {
            out += '-';
        }
        else {
            out += '?';
        }
    }
    return out;
}
function textWidth(text, size, bold = false) {
    let w = 0;
    for (let i = 0; i < text.length; i++) {
        const code = text.charCodeAt(i);
        w += (code >= 32 && code <= 126) ? HELVETICA[code - 32] : 556;
    }
    return w * size / 1000 * (bold ? 1.07 : 1);
}
/**
 * Cuts text so it fits the width, with "..." at the end
 */
function fit(text, width, size, bold = false) {
    if (textWidth(text, size, bold) <= width) {
        return text;
    }
    let s = text;
    while (s.length > 1 && textWidth(s + '...', size, bold) > width) {
        s = s.substring(0, s.length - 1);
    }
    return s.replace(/\s+$/, '') + '...';
}
function num(v) {
    return (Math.round(v * 100) / 100).toString();
}
/**
 * A small PDF writer: pages, two standard fonts, lines, boxes and JPEG pictures
 */
class PdfFile {
    constructor(width, height) {
        this.pages = [];
        this.pictures = [];
        this.width = width;
        this.height = height;
    }
    get pageCount() {
        return this.pages.length;
    }
    addPage() {
        this.pages.push({ ops: [], pictures: [] });
    }
    /**
     * Text with the baseline at y, measured from the top of the page
     */
    text(text, x, y, size, bold = false, gray = 0, align = 'left', page = -1) {
        const t = winAnsi(text);
        if (!t) {
            return;
        }
        if (align === 'right') {
            x -= textWidth(t, size, bold);
        }
        else if (align === 'center') {
            x -= textWidth(t, size, bold) / 2;
        }
        const esc = t.replace(/\\/g, '\\\\').replace(/\(/g, '\\(').replace(/\)/g, '\\)');
        this.op(`BT ${num(gray)} g /${bold ? 'F2' : 'F1'} ${num(size)} Tf ${num(x)} ${num(this.height - y)} Td (${esc}) Tj ET`, page);
    }
    line(x1, y1, x2, y2, gray = 0.75, width = 0.5) {
        this.op(`${num(gray)} G ${num(width)} w ${num(x1)} ${num(this.height - y1)} m ${num(x2)} ${num(this.height - y2)} l S`);
    }
    box(x, y, w, h, gray) {
        this.op(`${num(gray)} g ${num(x)} ${num(this.height - y - h)} ${num(w)} ${num(h)} re f`);
    }
    picture(p, x, y, w, h) {
        let idx = this.pictures.indexOf(p);
        if (idx === -1) {
            idx = this.pictures.push(p) - 1;
        }
        const page = this.pages[this.pages.length - 1];
        if (page.pictures.indexOf(idx) === -1) {
            page.pictures.push(idx);
        }
        this.op(`q ${num(w)} 0 0 ${num(h)} ${num(x)} ${num(this.height - y - h)} cm /Im${idx} Do Q`);
    }
    /**
     * Builds the file
     */
    save(title) {
        const parts = [];
        const offsets = [];
        let length = 0;
        const put = (p) => {
            parts.push(p);
            length += p.length;
        };
        const obj = (id, body, stream) => {
            offsets[id] = length;
            put(`${id} 0 obj\n${body}\n`);
            if (stream !== undefined) {
                put('stream\n');
                put(stream);
                put('\nendstream\n');
            }
            put('endobj\n');
        };
        // Object numbers: 1 catalog, 2 page tree, 3 and 4 fonts, 5 info, then pictures, then pages with contents
        const firstPicture = 6;
        const firstPage = firstPicture + this.pictures.length;
        const count = firstPage + this.pages.length * 2;
        put('%PDF-1.4\n%\u00e2\u00e3\u00cf\u00d3\n');
        obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
        const kids = this.pages.map((p, i) => `${firstPage + i * 2} 0 R`).join(' ');
        obj(2, `<< /Type /Pages /Count ${this.pages.length} /Kids [${kids}] >>`);
        obj(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
        obj(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
        const safeTitle = winAnsi(title).replace(/[\\()]/g, ' ');
        obj(5, `<< /Title (${safeTitle}) /Producer (DeepSee Web addon reportPages) >>`);
        this.pictures.forEach((p, i) => {
            obj(firstPicture + i, `<< /Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} ` +
                `/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.jpeg.length} >>`, p.jpeg);
        });
        this.pages.forEach((p, i) => {
            const xo = p.pictures.map(n => `/Im${n} ${firstPicture + n} 0 R`).join(' ');
            const content = p.ops.join('\n');
            obj(firstPage + i * 2, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${num(this.width)} ${num(this.height)}] ` +
                `/Resources << /Font << /F1 3 0 R /F2 4 0 R >> /XObject << ${xo} >> >> /Contents ${firstPage + i * 2 + 1} 0 R >>`);
            obj(firstPage + i * 2 + 1, `<< /Length ${content.length} >>`, content);
        });
        const xref = length;
        let table = `xref\n0 ${count}\n0000000000 65535 f \n`;
        for (let id = 1; id < count; id++) {
            table += ('0000000000' + offsets[id]).slice(-10) + ' 00000 n \n';
        }
        put(table);
        put(`trailer\n<< /Size ${count} /Root 1 0 R /Info 5 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
        const bytes = new Uint8Array(length);
        let pos = 0;
        for (const p of parts) {
            if (typeof p === 'string') {
                for (let i = 0; i < p.length; i++) {
                    bytes[pos++] = p.charCodeAt(i) & 255;
                }
            }
            else {
                bytes.set(p, pos);
                pos += p.length;
            }
        }
        return bytes;
    }
    op(s, page = -1) {
        this.pages[page === -1 ? this.pages.length - 1 : page].ops.push(s);
    }
}
let ReportPages = class ReportPages extends base_widget_class_1.BaseWidget {
    constructor() {
        super(...arguments);
        this.isSpinner = false;
        this.report = { title: '', paper: 'a4', landscape: false, lists: [] };
        this.status = '';
        this.busy = false;
        // True while the lists are the automatic ones (nothing saved, no default, no change by the user)
        this.auto = false;
    }
    static { this.AddonInfo = {
        // Version of addon system, should be specified manually as number, not reference
        version: 1,
        type: 'custom'
    }; }
    ngOnInit() {
        super.ngOnInit();
        // Fill the widget under its header and scroll inside
        const host = this.el.nativeElement;
        host.style.display = 'block';
        host.style.flex = '1 1 auto';
        host.style.minHeight = '0';
        host.style.width = '100%';
        host.style.overflow = 'auto';
        this.report = this.loadReport();
    }
    ngAfterViewInit() {
        this.root = this.el.nativeElement.querySelector('.dsw-rp');
        this.render();
        // The dashboard fills its widget list while widgets are created: draw again when all are there
        setTimeout(() => {
            this.report = this.auto ? this.clean(undefined, true) : this.clean(this.report);
            this.render();
        }, 800);
    }
    /**
     * This widget has no query
     */
    requestData() {
        this.isSpinner = false;
        this.hideLoading();
    }
    onResize() {
    }
    ngOnDestroy() {
        this.root = undefined;
        super.ngOnDestroy();
    }
    /**
     * Widgets of the dashboard that can be printed: all but this one and empty places
     */
    getPrintable() {
        const all = (this.dbs.getWidgets() || []);
        return all.filter(w => w && w.name !== this.widget.name && (w.type || '').toLowerCase().indexOf('emptyportlet') === -1);
    }
    /**
     * Makes the PDF file from the lists as they are now
     */
    async buildPdf() {
        const r = this.report;
        const size = r.paper === 'letter' ? [612, 792] : [595.28, 841.89];
        const pdf = new PdfFile(r.landscape ? size[1] : size[0], r.landscape ? size[0] : size[1]);
        const printable = this.getPrintable();
        const margin = 36;
        const top = 70;
        const bottom = pdf.height - 44;
        const width = pdf.width - margin * 2;
        const gap = 14;
        const dashboardTitle = this.getDashboardTitle();
        const lists = r.lists.filter(l => l.items.length);
        let y = top;
        let listTitle = '';
        const newPage = (continued) => {
            pdf.addPage();
            pdf.text(fit(winAnsi(listTitle + (continued ? ' (continued)' : '')), width, 16, true), margin, 48, 16, true);
            pdf.line(margin, 56, margin + width, 56, 0.3, 0.8);
            y = top;
        };
        if (!lists.length) {
            listTitle = r.title || dashboardTitle;
            newPage(false);
            pdf.text('No widgets on the lists.', margin, y + 10, 10, false, 0.4);
        }
        for (let li = 0; li < lists.length; li++) {
            const list = lists[li];
            listTitle = list.title || ('List ' + (li + 1));
            newPage(false);
            // Take the widgets as they are on screen now
            const blocks = [];
            for (const item of list.items) {
                const w = printable.find(p => p.name === item.name);
                if (!w) {
                    continue;
                }
                blocks.push({ title: w.title || w.name, size: item.size, capture: await this.capture(w) });
            }
            // Rows: two half width widgets in a row share it
            let i = 0;
            while (i < blocks.length) {
                const row = [blocks[i]];
                if (blocks[i].size === 'half' && blocks[i + 1] && blocks[i + 1].size === 'half') {
                    row.push(blocks[i + 1]);
                }
                i += row.length;
                const w = blocks[i - 1].size === 'half' ? (width - gap) / 2 : width;
                const need = Math.max(...row.map(b => this.blockHeight(b, w, bottom - top)));
                if (y + Math.min(need, 150) > bottom || (y + need > bottom && y > top && need <= bottom - top)) {
                    newPage(true);
                }
                let used = 0;
                for (let c = 0; c < row.length; c++) {
                    const x = margin + c * (w + gap);
                    if (row.length === 1 && row[0].size === 'full' && row[0].capture.kind === 'table') {
                        // A full width table can go on over pages
                        y = this.drawLongTable(pdf, row[0], x, y, w, bottom, () => {
                            newPage(true);
                            return y;
                        });
                        used = 0;
                    }
                    else {
                        used = Math.max(used, this.drawBlock(pdf, row[c], x, y, w, bottom - y, bottom - top));
                    }
                }
                y += used + (used ? 18 : 0);
            }
        }
        // Footer on every page
        const stamp = new Date().toLocaleString();
        for (let p = 0; p < pdf.pageCount; p++) {
            const fy = pdf.height - 24;
            const left = [r.title, dashboardTitle !== r.title ? dashboardTitle : '', stamp].filter(s => !!s).join('  |  ');
            pdf.text(fit(winAnsi(left), width - 80, 8), margin, fy, 8, false, 0.45, 'left', p);
            pdf.text(`Page ${p + 1} of ${pdf.pageCount}`, margin + width, fy, 8, false, 0.45, 'right', p);
        }
        return pdf.save(r.title || dashboardTitle);
    }
    /**
     * Button "Save PDF"
     */
    async savePdf() {
        if (this.busy) {
            return;
        }
        this.busy = true;
        this.setStatus('Making the PDF...');
        try {
            const bytes = await this.buildPdf();
            const name = (this.report.title || this.getDashboardTitle() || 'report').replace(/[\\/:*?"<>|]+/g, ' ').trim() + '.pdf';
            const blob = new Blob([bytes], { type: 'application/pdf' });
            const a = document.createElement('a');
            a.href = URL.createObjectURL(blob);
            a.download = name;
            document.body.appendChild(a);
            a.click();
            document.body.removeChild(a);
            setTimeout(() => URL.revokeObjectURL(a.href), 60000);
            this.setStatus(`Saved ${name} (${Math.max(1, Math.round(bytes.length / 1024))} KB)`);
        }
        catch (e) {
            console.error(e);
            this.setStatus('The PDF was not made: ' + (e?.message || e));
        }
        this.busy = false;
    }
    /**
     * Height a widget needs on the page
     */
    blockHeight(b, w, pageSpace) {
        const c = b.capture;
        const head = 18;
        if (c.kind === 'picture') {
            // A picture takes at most 62% of the page height
            return head + Math.min(w * c.height / c.width, pageSpace * 0.62);
        }
        if (c.kind === 'table') {
            return head + (c.head.length + c.body.length) * 13 + 4;
        }
        return head + c.lines.length * 12 + 4;
    }
    drawTitle(pdf, title, x, y, w) {
        pdf.text(fit(winAnsi(title), w, 10.5, true), x, y + 10, 10.5, true, 0.1);
        pdf.line(x, y + 14, x + w, y + 14, 0.8, 0.5);
    }
    /**
     * Draws a widget in the space given, returns the height used
     */
    drawBlock(pdf, b, x, y, w, space, pageSpace) {
        const c = b.capture;
        const head = 18;
        this.drawTitle(pdf, b.title, x, y, w);
        if (c.kind === 'picture') {
            let pw = w;
            let ph = w * c.height / c.width;
            const max = Math.max(60, Math.min(space - head, pageSpace * 0.62));
            if (ph > max) {
                ph = max;
                pw = ph * c.width / c.height;
            }
            pdf.picture(c, x + (w - pw) / 2, y + head, pw, ph);
            return head + ph;
        }
        if (c.kind === 'table') {
            const rows = Math.max(1, Math.floor((space - head - 4) / 13) - c.head.length);
            const shown = c.body.length > rows ? rows - 1 : c.body.length;
            let h = this.drawTable(pdf, c, 0, Math.max(0, shown), x, y + head, w);
            if (shown < c.body.length) {
                pdf.text(`+ ${c.body.length - shown} more rows (set this widget to full width to print them all)`, x, y + head + h + 10, 8, false, 0.45);
                h += 13;
            }
            return head + h;
        }
        let ty = y + head + 10;
        for (const line of c.lines) {
            if (ty > y + space) {
                break;
            }
            pdf.text(fit(winAnsi(line), w, 9), x, ty, 9, false, 0.2);
            ty += 12;
        }
        return ty - y - 6;
    }
    /**
     * Draws a table over as many pages as it needs, returns the new y
     */
    drawLongTable(pdf, b, x, y, w, bottom, nextPage) {
        const c = b.capture;
        const head = 18;
        let from = 0;
        let first = true;
        do {
            const rows = Math.floor((bottom - y - head - 4) / 13) - c.head.length;
            if (rows < 2 && c.body.length - from > 0) {
                y = nextPage();
                continue;
            }
            this.drawTitle(pdf, b.title + (first ? '' : ' (continued)'), x, y, w);
            const to = Math.min(c.body.length, from + Math.max(rows, 0));
            const h = this.drawTable(pdf, c, from, to, x, y + head, w);
            y += head + h + 18;
            from = to;
            first = false;
            if (from < c.body.length) {
                y = nextPage();
            }
        } while (from < c.body.length);
        return y;
    }
    /**
     * Draws header rows and body rows from..to of a table, returns the height
     */
    drawTable(pdf, t, from, to, x, y, w) {
        const size = 8.5;
        const rowH = 13;
        const pad = 4;
        const cols = Math.max(0, ...t.head.map(r => r.length), ...t.body.map(r => r.length));
        if (!cols) {
            pdf.text('No data', x, y + 10, size, false, 0.45);
            return rowH;
        }
        // Column widths from the text, scaled to the space
        const want = [];
        for (let c = 0; c < cols; c++) {
            let m = 24;
            for (const r of t.head) {
                m = Math.max(m, textWidth(winAnsi(r[c] || ''), size, true) + pad * 2);
            }
            for (const r of t.body) {
                m = Math.max(m, textWidth(winAnsi(r[c] || ''), size) + pad * 2);
            }
            want.push(Math.min(m, c < t.labels ? 260 : 130));
        }
        const total = want.reduce((a, b) => a + b, 0);
        const k = total > w ? w / total : 1;
        const widths = want.map(v => v * k);
        const tableW = Math.min(w, total);
        const isNumber = (s) => /^[\s$\u20ac\u00a3(+-]*[\d.,\s]*\d[\d.,\s]*[%)]?$/.test(s);
        let cy = y;
        if (t.head.length) {
            pdf.box(x, cy, tableW, rowH * t.head.length, 0.92);
        }
        const drawRow = (r, bold) => {
            let cx = x;
            for (let c = 0; c < cols; c++) {
                const s = fit(winAnsi(r[c] || ''), widths[c] - pad * 2, size, bold);
                if (c >= t.labels && (bold || isNumber(s))) {
                    pdf.text(s, cx + widths[c] - pad, cy + 9.5, size, bold, 0.1, 'right');
                }
                else {
                    pdf.text(s, cx + pad, cy + 9.5, size, bold, 0.1);
                }
                cx += widths[c];
            }
            cy += rowH;
            pdf.line(x, cy, x + tableW, cy, 0.85, 0.4);
        };
        t.head.forEach(r => drawRow(r, true));
        for (let i = from; i < to; i++) {
            drawRow(t.body[i], false);
        }
        return cy - y;
    }
    /**
     * Takes a widget as it is on screen: a chart as a picture, a pivot table as a table
     */
    async capture(w) {
        const el = this.findElement(w);
        if (!el) {
            return { kind: 'note', lines: ['This widget is not on the screen.'] };
        }
        try {
            const table = this.captureTable(el);
            if (table) {
                return table;
            }
            const svg = this.findChart(el);
            if (svg) {
                return await this.captureSvg(svg);
            }
            const canvas = el.querySelector('canvas');
            if (canvas && canvas.width && canvas.height) {
                return this.captureCanvas(canvas);
            }
        }
        catch (e) {
            console.warn('reportPages: widget ' + w.name + ' is printed as text', e);
        }
        return this.captureText(el);
    }
    /**
     * Element of a widget on the dashboard
     */
    findElement(w) {
        const all = Array.from(document.querySelectorAll('dsw-widget'));
        const list = (this.dbs.getWidgets() || []);
        const titleOf = (e) => (e.querySelector('.title-text')?.textContent || '').trim();
        const idx = list.indexOf(w);
        if (idx !== -1 && all.length === list.length && (!w.title || titleOf(all[idx]) === w.title.trim())) {
            return all[idx];
        }
        if (w.title) {
            const same = all.filter(e => titleOf(e) === w.title.trim());
            if (same.length === 1) {
                return same[0];
            }
        }
        return (idx !== -1 && all.length === list.length) ? all[idx] : null;
    }
    findChart(el) {
        const chart = el.querySelector('svg.highcharts-root');
        if (chart) {
            return chart;
        }
        // The largest drawing that is not an icon
        let best = null;
        let area = 60 * 60;
        el.querySelectorAll('svg').forEach(s => {
            if (s.closest('dsw-widget-header') || s.closest('dsw-widget-filter')) {
                return;
            }
            const r = s.getBoundingClientRect();
            if (r.width * r.height > area) {
                area = r.width * r.height;
                best = s;
            }
        });
        return best;
    }
    /**
     * Pivot table (Light Pivot Table) as rows of text, the way it is shown: labels, formats, drills
     */
    captureTable(el) {
        const lpt = el.querySelector('.lpt');
        if (!lpt) {
            return null;
        }
        const grid = (sel) => {
            const table = lpt.querySelector(sel + ' table');
            return table ? this.tableGrid(table) : [];
        };
        const top = grid('.lpt-topHeader');
        const left = grid('.lpt-leftHeader');
        const body = grid('.lpt-tableBlock');
        const cornerEl = lpt.querySelector('.lpt-header')?.cloneNode(true);
        cornerEl?.querySelectorAll('.lpt-ctxMenuBtn').forEach(e => e.remove());
        const corner = (cornerEl?.textContent || '').trim();
        if (!top.length && !left.length && !body.length) {
            return null;
        }
        const labels = Math.max(0, ...left.map(r => r.length));
        const rows = Math.max(left.length, body.length);
        const head = top.map((r, i) => {
            const lead = [];
            for (let c = 0; c < labels; c++) {
                lead.push(i === top.length - 1 && c === 0 ? corner : '');
            }
            return lead.concat(r);
        });
        const out = [];
        for (let i = 0; i < rows; i++) {
            const lead = (left[i] || []).slice();
            while (lead.length < labels) {
                lead.push('');
            }
            out.push(lead.concat(body[i] || []));
        }
        return { kind: 'table', head, body: out, labels };
    }
    /**
     * Text of the cells of an html table, with merged cells repeated in their first place only
     */
    tableGrid(table) {
        const out = [];
        const taken = {};
        const rows = Array.from(table.rows);
        rows.forEach((tr, r) => {
            if (!out[r]) {
                out[r] = [];
            }
            let c = 0;
            Array.from(tr.cells).forEach(cell => {
                while (taken[r + ':' + c]) {
                    c++;
                }
                const cs = cell.colSpan || 1;
                const rs = cell.rowSpan || 1;
                for (let dr = 0; dr < rs; dr++) {
                    for (let dc = 0; dc < cs; dc++) {
                        taken[(r + dr) + ':' + (c + dc)] = true;
                        if (!out[r + dr]) {
                            out[r + dr] = [];
                        }
                        out[r + dr][c + dc] = (dr === 0 && dc === 0) ? (cell.textContent || '').replace(/\s+/g, ' ').trim() : '';
                    }
                }
                c += cs;
            });
        });
        const cols = Math.max(0, ...out.map(r => r.length));
        return out.slice(0, rows.length).map(r => {
            const row = [];
            for (let c = 0; c < cols; c++) {
                row.push(r[c] || '');
            }
            return row;
        });
    }
    /**
     * Chart drawn by DSW (svg) as a picture
     */
    captureSvg(svg) {
        const rect = svg.getBoundingClientRect();
        const w = Math.max(1, Math.round(rect.width || svg.clientWidth || 600));
        const h = Math.max(1, Math.round(rect.height || svg.clientHeight || 400));
        const copy = svg.cloneNode(true);
        copy.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
        copy.setAttribute('xmlns:xlink', 'http://www.w3.org/1999/xlink');
        copy.setAttribute('width', String(w));
        copy.setAttribute('height', String(h));
        if (!copy.getAttribute('viewBox')) {
            copy.setAttribute('viewBox', `0 0 ${w} ${h}`);
        }
        // Text colour and font come from the page styles: write them into the copy
        const style = getComputedStyle(svg);
        copy.style.fontFamily = style.fontFamily;
        copy.style.fontSize = style.fontSize;
        const xml = new XMLSerializer().serializeToString(copy);
        const scale = Math.min(3, Math.max(1.5, 1600 / w));
        return new Promise((resolve, reject) => {
            const img = new Image();
            img.onload = () => {
                try {
                    const canvas = document.createElement('canvas');
                    canvas.width = Math.round(w * scale);
                    canvas.height = Math.round(h * scale);
                    const ctx = canvas.getContext('2d');
                    ctx.fillStyle = '#ffffff';
                    ctx.fillRect(0, 0, canvas.width, canvas.height);
                    ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
                    resolve(this.captureCanvas(canvas, true));
                }
                catch (e) {
                    reject(e);
                }
            };
            img.onerror = () => reject(new Error('the chart could not be drawn'));
            img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(xml);
        });
    }
    captureCanvas(source, opaque = false) {
        let canvas = source;
        if (!opaque) {
            // JPEG has no transparency: put the drawing on white
            canvas = document.createElement('canvas');
            canvas.width = source.width;
            canvas.height = source.height;
            const ctx = canvas.getContext('2d');
            ctx.fillStyle = '#ffffff';
            ctx.fillRect(0, 0, canvas.width, canvas.height);
            ctx.drawImage(source, 0, 0);
        }
        const data = canvas.toDataURL('image/jpeg', 0.92);
        const bin = atob(data.substring(data.indexOf(',') + 1));
        const jpeg = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) {
            jpeg[i] = bin.charCodeAt(i);
        }
        return { kind: 'picture', jpeg, width: canvas.width, height: canvas.height };
    }
    /**
     * Other widgets (meters, text): their text, line by line
     */
    captureText(el) {
        const copy = el.cloneNode(true);
        copy.querySelectorAll('dsw-widget-header, dsw-widget-filter, .spinner, script, style').forEach(e => e.remove());
        const text = copy.innerText !== undefined && document.body.contains(el) ? (el.innerText || '') : (copy.textContent || '');
        const title = (el.querySelector('.title-text')?.textContent || '').trim();
        const lines = text.split(/\n+/).map(s => s.replace(/\s+/g, ' ').trim()).filter(s => !!s && s !== title);
        return { kind: 'note', lines: lines.length ? lines.slice(0, 60) : ['Nothing to print for this widget.'] };
    }
    getDashboardTitle() {
        const d = this.dbs.dashboard?.value;
        const path = (this.widget.dashboard || this.dbs.current?.value || '').split('/').pop() || '';
        return (d?.info?.title || path.replace(/\.dashboard$/i, '') || '').trim();
    }
    /**
     * Saved arrangement, or the default from widget property "Data", or all widgets on one list
     */
    loadReport() {
        let raw;
        try {
            const saved = this.ss.getWidgetsSettings(this.widget.dashboard) || {};
            raw = saved[this.widget.name]?.reportPages;
        }
        catch {
        }
        if (!raw) {
            try {
                const data = this.widget.properties?.Data;
                raw = data ? (typeof data === 'string' ? JSON.parse(data) : data) : undefined;
            }
            catch {
                raw = undefined;
            }
        }
        this.auto = !raw;
        return this.clean(raw, true);
    }
    /**
     * Checks an arrangement against the widgets of the dashboard
     */
    clean(raw, first = false) {
        const printable = this.getPrintable();
        const names = printable.map(w => w.name);
        const known = names.length > 0;
        const r = {
            title: String(raw?.title || this.getDashboardTitle() || 'Report'),
            paper: raw?.paper === 'letter' ? 'letter' : 'a4',
            landscape: !!raw?.landscape,
            lists: []
        };
        const seen = {};
        const lists = Array.isArray(raw?.lists) ? raw.lists : [];
        for (const l of lists) {
            const list = { title: String(l?.title || ''), items: [] };
            const items = Array.isArray(l?.items) ? l.items : (Array.isArray(l?.widgets) ? l.widgets : []);
            for (const it of items) {
                const name = typeof it === 'string' ? it : String(it?.name || '');
                if (!name || seen[name] || (known && names.indexOf(name) === -1)) {
                    continue;
                }
                seen[name] = true;
                list.items.push({ name, size: it?.size === 'half' ? 'half' : 'full' });
            }
            r.lists.push(list);
        }
        if (!r.lists.length) {
            r.lists.push({ title: 'List 1', items: (first || !raw) ? names.map(name => ({ name, size: 'full' })) : [] });
        }
        return r;
    }
    saveReport() {
        this.auto = false;
        try {
            const all = this.ss.getWidgetsSettings(this.widget.dashboard) || {};
            if (!all[this.widget.name]) {
                all[this.widget.name] = {};
            }
            all[this.widget.name].reportPages = this.report;
            this.ss.setWidgetsSettings(all, this.widget.dashboard);
        }
        catch (e) {
            console.warn('reportPages: the arrangement was not saved', e);
        }
    }
    changed() {
        this.saveReport();
        this.render();
    }
    setStatus(text) {
        this.status = text;
        const s = this.root?.querySelector('.dsw-rp-status');
        if (s) {
            s.textContent = text;
        }
    }
    /**
     * Draws the lists
     */
    render() {
        const root = this.root;
        if (!root) {
            return;
        }
        const r = this.report;
        const printable = this.getPrintable();
        const make = (tag, cls = '', text = '') => {
            const e = document.createElement(tag);
            if (cls) {
                e.className = cls;
            }
            if (text) {
                e.textContent = text;
            }
            return e;
        };
        const button = (text, title, click, disabled = false) => {
            const b = make('button', '', text);
            b.type = 'button';
            b.title = title;
            b.disabled = disabled;
            b.addEventListener('click', click);
            return b;
        };
        const select = (options, value, title, change) => {
            const s = make('select');
            s.title = title;
            options.forEach(o => {
                const op = make('option', '', o[1]);
                op.value = o[0];
                s.appendChild(op);
            });
            s.value = value;
            s.addEventListener('change', () => change(s.value));
            return s;
        };
        root.textContent = '';
        // Top bar
        const bar = make('div', 'dsw-rp-bar');
        const title = make('input', 'dsw-rp-title');
        title.type = 'text';
        title.value = r.title;
        title.title = 'Report title';
        title.placeholder = 'Report title';
        title.addEventListener('change', () => {
            r.title = title.value;
            this.saveReport();
        });
        bar.appendChild(title);
        bar.appendChild(select([['a4', 'A4'], ['letter', 'Letter']], r.paper, 'Paper', v => {
            r.paper = v === 'letter' ? 'letter' : 'a4';
            this.saveReport();
        }));
        bar.appendChild(select([['p', 'Portrait'], ['l', 'Landscape']], r.landscape ? 'l' : 'p', 'Orientation', v => {
            r.landscape = v === 'l';
            this.saveReport();
        }));
        bar.appendChild(button('+ List', 'Add a list: each list starts a new page', () => {
            r.lists.push({ title: 'List ' + (r.lists.length + 1), items: [] });
            this.changed();
        }));
        const save = button('Save PDF', 'Print the lists in a PDF file', () => void this.savePdf());
        save.className = 'dsw-rp-main';
        bar.appendChild(save);
        bar.appendChild(make('span', 'dsw-rp-status', this.status));
        root.appendChild(bar);
        // Lists
        const lists = make('div', 'dsw-rp-lists');
        r.lists.forEach((list, li) => {
            const box = make('div', 'dsw-rp-list');
            const head = make('div', 'dsw-rp-head');
            const name = make('input');
            name.type = 'text';
            name.value = list.title;
            name.title = 'List title, printed at the top of its page';
            name.placeholder = 'List ' + (li + 1);
            name.addEventListener('change', () => {
                list.title = name.value;
                this.saveReport();
            });
            head.appendChild(name);
            head.appendChild(make('span', 'dsw-rp-kind', 'page ' + (li + 1)));
            head.appendChild(button('\u2715', 'Remove this list', () => {
                r.lists.splice(li, 1);
                if (!r.lists.length) {
                    r.lists.push({ title: 'List 1', items: [] });
                }
                this.changed();
            }, r.lists.length === 1 && !list.items.length));
            box.appendChild(head);
            list.items.forEach((item, ii) => {
                const w = printable.find(p => p.name === item.name);
                const row = make('div', 'dsw-rp-item');
                const label = make('span', 'dsw-rp-name', w ? (w.title || w.name) : item.name);
                label.title = item.name;
                row.appendChild(label);
                row.appendChild(button('\u2191', 'Up', () => {
                    list.items.splice(ii - 1, 0, list.items.splice(ii, 1)[0]);
                    this.changed();
                }, ii === 0));
                row.appendChild(button('\u2193', 'Down', () => {
                    list.items.splice(ii + 1, 0, list.items.splice(ii, 1)[0]);
                    this.changed();
                }, ii === list.items.length - 1));
                row.appendChild(select([['full', 'Full width'], ['half', 'Half width']], item.size, 'Width on the page', v => {
                    item.size = v === 'half' ? 'half' : 'full';
                    this.saveReport();
                }));
                if (r.lists.length > 1) {
                    const options = r.lists.map((l, n) => [String(n), l.title || ('List ' + (n + 1))]);
                    row.appendChild(select(options, String(li), 'Move to another list', v => {
                        const target = r.lists[parseInt(v, 10)];
                        if (target && target !== list) {
                            target.items.push(list.items.splice(ii, 1)[0]);
                            this.changed();
                        }
                    }));
                }
                row.appendChild(button('\u2715', 'Take off the report', () => {
                    list.items.splice(ii, 1);
                    this.changed();
                }));
                box.appendChild(row);
            });
            if (!list.items.length) {
                box.appendChild(make('div', 'dsw-rp-empty', 'No widgets on this list yet.'));
            }
            lists.appendChild(box);
        });
        root.appendChild(lists);
        // Widgets that are on no list
        const used = {};
        r.lists.forEach(l => l.items.forEach(i => used[i.name] = true));
        const free = printable.filter(w => !used[w.name]);
        const pool = make('div', 'dsw-rp-pool');
        if (free.length) {
            pool.appendChild(make('span', 'dsw-rp-hint', 'Not in the report:'));
            free.forEach(w => {
                pool.appendChild(button('+ ' + (w.title || w.name), 'Add to the last list', () => {
                    r.lists[r.lists.length - 1].items.push({ name: w.name, size: 'full' });
                    this.changed();
                }));
            });
        }
        else {
            pool.appendChild(make('span', 'dsw-rp-hint', 'Each list starts a new page of the PDF. Charts and tables are printed as they are on screen now.'));
        }
        root.appendChild(pool);
    }
};
exports.ReportPages = ReportPages;
exports.ReportPages = ReportPages = tslib_1.__decorate([
    (0, core_1.Component)({
        standalone: true,
        encapsulation: core_1.ViewEncapsulation.None,
        template: '<div class="dsw-rp"></div>',
        styles: [`
    .dsw-rp {
      width: 100%;
      padding: 4px 0 0 0;
      box-sizing: border-box;
      font-size: 13px;
      line-height: 1.3;
    }

    .dsw-rp * {
      box-sizing: border-box;
    }

    .dsw-rp-bar, .dsw-rp-head, .dsw-rp-item, .dsw-rp-pool {
      display: flex;
      align-items: center;
      gap: 6px;
      flex-wrap: wrap;
    }

    .dsw-rp-bar {
      margin-bottom: 8px;
    }

    div.dsw-rp input[type=text], div.dsw-rp select, div.dsw-rp button {
      font: inherit;
      width: auto !important;
      min-width: 0;
      max-width: 100%;
      height: 26px !important;
      margin: 0 !important;
      padding: 0 6px !important;
      border: 1px solid rgba(128, 128, 128, 0.55);
      border-radius: 3px;
      background-color: transparent;
      color: inherit;
      flex: 0 0 auto;
    }

    div.dsw-rp input.dsw-rp-title {
      flex: 1 1 160px;
      min-width: 120px;
      font-weight: 600;
    }

    div.dsw-rp .dsw-rp-head input[type=text] {
      flex: 1 1 100px;
    }

    .dsw-rp select option {
      color: #222;
    }

    .dsw-rp button {
      cursor: pointer;
    }

    .dsw-rp button:disabled {
      opacity: 0.35;
      cursor: default;
    }

    div.dsw-rp button.dsw-rp-main {
      background-color: #2a6fdb;
      border-color: #2a6fdb;
      color: #fff;
      font-weight: 600;
      padding: 0 12px !important;
    }

    .dsw-rp-lists {
      display: flex;
      gap: 8px;
      align-items: flex-start;
      flex-wrap: wrap;
    }

    .dsw-rp-list {
      flex: 1 1 300px;
      min-width: 260px;
      border: 1px solid rgba(128, 128, 128, 0.4);
      border-radius: 4px;
      padding: 6px;
    }

    .dsw-rp-head {
      margin-bottom: 4px;
    }

    .dsw-rp-item {
      flex-wrap: nowrap;
      padding: 3px 0;
      border-top: 1px solid rgba(128, 128, 128, 0.2);
    }

    .dsw-rp-name {
      flex: 1 1 auto;
      min-width: 0;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
    }

    .dsw-rp-kind {
      opacity: 0.6;
      font-size: 11px;
    }

    div.dsw-rp .dsw-rp-item button {
      min-width: 26px;
      padding: 0 4px !important;
    }

    .dsw-rp-empty, .dsw-rp-hint, .dsw-rp-status {
      opacity: 0.7;
      font-size: 12px;
    }

    .dsw-rp-pool {
      margin-top: 8px;
    }
  `]
    })
], ReportPages);
