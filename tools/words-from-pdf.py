#!/usr/bin/env python3
"""Turn a text PDF into the word records the importer consumes.

On the device PDFKit hands the app every word on a page and its rect; here
poppler does the same job so the parsers can be tested on Linux. Nothing is
grouped into lines on purpose — that is the importer's own job, and doing it
here instead would mean the tested code and the shipped code disagree about
what a line is.

    pdftotext -bbox paper.pdf paper.xml
    python3 tools/words-from-pdf.py paper.xml > paper.words.tsv

Output is tab-separated, one word per row: page, x, right edge, y, bottom edge,
text. The bottom edge is what lets a question's crop include the descenders and
the table rule under its last line instead of cutting through them.
"""
import re, sys, xml.etree.ElementTree as ET


def main(path):
    root = ET.parse(path).getroot()
    # poppler writes XHTML, so every tag name carries the namespace.
    ns = re.match(r'\{.*\}', root.tag).group(0) if root.tag.startswith('{') else ''
    rows = []
    for number, page in enumerate(root.iter(ns + 'page'), start=1):
        for w in page.iter(ns + 'word'):
            text = (w.text or '').strip()
            if not text:
                continue
            rows.append('%d\t%.1f\t%.1f\t%.1f\t%.1f\t%s' % (
                number, float(w.get('xMin')), float(w.get('xMax')),
                float(w.get('yMin')), float(w.get('yMax')), text))
    print('\n'.join(rows))


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('usage: words-from-pdf.py <bbox.xml>')
    main(sys.argv[1])
