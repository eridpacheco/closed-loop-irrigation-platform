"""Horizontal extent of the axis boxes in a vector PDF written by MATLAB.

Prints the page width of each file and, for every drawn path wider than half the
page and taller than 20 bp, its x0-x1 and y0-y1 in bp. The widest rectangle of
each panel is its axis box.

The article prints virtual_sensors_evolution above the lower panel of
theta_h_evolution_hourly at the same width, so their time axes line up only when
the two files have the same page width and the same x0-x1 of the axis box
(481 bp and 33.75-478.5 bp for A0 on 25-11-2026). Run it on both files every
time they are redrawn, before copying them to the article.

Needs PyMuPDF (import fitz).
Usage: python materials/axes_box.py file.pdf [file.pdf ...]
"""
import sys
import fitz

for f in sys.argv[1:]:
    doc = fitz.open(f)
    p = doc[0]
    W = p.rect.width
    print(f'{f}\n  page {W:.2f} x {p.rect.height:.2f} bp')
    boxes = set()
    for d in p.get_drawings():
        r = d['rect']
        if r.width > 0.5 * W and r.height > 20:
            boxes.add((round(r.x0, 2), round(r.x1, 2), round(r.y0, 2), round(r.y1, 2)))
    for b in sorted(boxes, key=lambda b: (b[2], b[0])):
        print(f'  x {b[0]:7.2f} - {b[1]:7.2f}   y {b[2]:7.2f} - {b[3]:7.2f}')
