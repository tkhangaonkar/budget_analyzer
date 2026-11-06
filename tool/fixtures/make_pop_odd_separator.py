"""Generates test/fixtures/pop_upi_nul_sep.pdf: a synthetic POP UPI statement whose date "/" decodes to U+0000.

Some POP UPI exports (Skia/PDF, 2026-11) draw the "/" of dates with a glyph whose ToUnicode entry is <0000>
and the ":" of times as U+2236 (RATIO). This script lays out fake rows with reportlab, then rewrites the
ToUnicode CMap so "/" extracts as U+0000, like those exports. All names and VPAs are made up.

Run: python3 tool/fixtures/make_pop_odd_separator.py   (needs reportlab)
"""

import re
import sys
from pathlib import Path

from reportlab.lib.pagesizes import A4, landscape
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

OUT = Path(__file__).resolve().parents[2] / "test" / "fixtures" / "pop_upi_nul_sep.pdf"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"

# date, time, payer VPA, payee VPA, payee name, amount, type, status, remarks
ROWS = [
    ("05/11/2026", "18:34", "9000000001@pop", "q100200300@ybl", "CHAI POINT", "₹15.00", "send", "success", "UPI"),
    ("05/11/2026", "12:29", "9000000001@pop", "landlord.flat12@okax…", "ASHA HOUSING", "₹6300.00", "send", "success", "room rent"),
    ("05/11/2026", "09:37", "9000000001@pop", "q555666777@ybl", "SUNRISE TIFFIN CENT…", "₹30.00", "send", "success", "breakfast"),
    ("04/11/2026", "20:15", "9000000001@pop", "q555666777@ybl", "SUNRISE TIFFIN CENT…", "₹45.00", "send", "failed", "dinner"),
    ("04/11/2026", "19:02", "friend.k@okicici", "9000000001@pop", "RAVI KUMAR", "₹250.00", "receive", "success", "movie share"),
    ("03/11/2026", "08:10", "9000000001@pop", "metro.card@paytm", "CITY METRO", "₹60.00", "send", "pending", "UPI"),
    ("02/11/2026", "13:45", "9000000001@pop", "q999888777@ybl", "GREEN LEAF MESS", "₹90.00", "send", "success", "lunch"),
]
COLS = [39, 89, 130, 237, 354, 471, 540, 600, 691]
HEADER = [(62, "Date"), (146, "Payer VPA"), (256, "Payee VPA"), (362, "Payee Name"), (463, "Amount"),
          (536, "Type"), (597, "Status"), (688, "Remarks")]


def main() -> None:
    pdfmetrics.registerFont(TTFont("Sans", FONT))
    w, h = landscape(A4)
    c = canvas.Canvas(str(OUT), pagesize=(w, h), pageCompression=0, invariant=1)
    c.setFont("Sans", 11)
    c.drawString(152, h - 34, "POP UPI - Transaction Statement")
    c.drawString(753, h - 38, "Page 1 of 1")
    c.drawString(152, h - 55, "Date Range: 02/11/2026 to 06/11/2026")
    c.setFont("Sans", 8)
    for x, label in HEADER:
        c.drawString(x, h - 98, label)
    c.setFont("Sans", 7)
    y = h - 128
    for row in ROWS:
        for x, cell in zip(COLS, row):
            c.drawString(x, y, cell.replace(":", "∶") if x == COLS[1] else cell)
        y -= 30
    c.drawString(345, 40, "Generated on 06 Nov 2026, 10∶24 am")
    c.save()
    data = OUT.read_bytes()
    # "/" in every ToUnicode CMap -> U+0000, as in the real exports
    patched, n = re.subn(rb"(<[0-9A-Fa-f]{2,4}> )<002[Ff]>", rb"\1<0000>", data)
    if n == 0:
        sys.exit("no '/' entry found in ToUnicode")
    # keep xref offsets valid: replacement has the same length
    assert len(patched) == len(data)
    OUT.write_bytes(patched)
    print(f"wrote {OUT} ({n} ToUnicode entries patched)")


if __name__ == "__main__":
    main()
