"""
Zero-dependency OOXML (.xlsx) workbook writer for TruckLink AI QA Reports.
Generates valid Excel 2007+ workbooks with styled headers, frozen top row,
auto-sized columns, wrapped text, and conditional status fill colors.
"""

from __future__ import annotations

import os
import zipfile
from typing import Iterable, Sequence
from xml.sax.saxutils import escape


def _col_letter(idx_one_based: int) -> str:
    letters = []
    n = idx_one_based
    while n > 0:
        n, rem = divmod(n - 1, 26)
        letters.append(chr(65 + rem))
    return "".join(reversed(letters))


def _style_index(value: str, row_idx: int) -> int:
    # Styles defined in _STYLES_XML:
    # 0 = default wrapped left
    # 1 = header (navy #1E3A5F fill, white bold, wrapped)
    # 2 = zebra row (#F8FAFC fill, wrapped)
    # 3 = status PASS / COMPLETE (#DCFCE7 fill, #166534 bold, centered)
    # 4 = status FAIL (#FEE2E2 fill, #991B1B bold, centered)
    # 5 = status BLOCKED / WARN (#FEF3C7 fill, #92400E bold, centered)
    if row_idx == 1:
        return 1
    norm = value.strip().upper()
    if norm in {"PASS", "PASSED", "COMPLETE", "VERIFIED", "ACTIVE"}:
        return 3
    if norm in {"FAIL", "FAILED", "ERROR"}:
        return 4
    if norm in {"BLOCKED", "PARTIAL", "N/A"}:
        return 5
    return 2 if row_idx % 2 == 1 else 0


_CONTENT_TYPES_HEADER = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
  <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
"""

_ROOT_RELS = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>
"""

_STYLES_XML = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <fonts count="5">
    <font><sz val="10"/><color rgb="FF111827"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF166534"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF991B1B"/><name val="Calibri"/></font>
    <font><b/><sz val="10"/><color rgb="FF92400E"/><name val="Calibri"/></font>
  </fonts>
  <fills count="7">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="gray125"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FF1E3A5F"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFF8FAFC"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFDCFCE7"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEE2E2"/></patternFill></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFFEF3C7"/></patternFill></fill>
  </fills>
  <borders count="2">
    <border><left/><right/><top/><bottom/><diagonal/></border>
    <border>
      <left style="thin"><color rgb="FFD1D5DB"/></left>
      <right style="thin"><color rgb="FFD1D5DB"/></right>
      <top style="thin"><color rgb="FFD1D5DB"/></top>
      <bottom style="thin"><color rgb="FFD1D5DB"/></bottom>
      <diagonal/>
    </border>
  </borders>
  <cellStyleXfs count="1">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
  </cellStyleXfs>
  <cellXfs count="6">
    <xf numFmtId="0" fontId="0" fillId="0" borderId="1" applyFont="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="1" fillId="2" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="0" fillId="3" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="2" fillId="4" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="3" fillId="5" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
    <xf numFmtId="0" fontId="4" fillId="6" borderId="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
  </cellXfs>
  <cellStyles count="1">
    <cellStyle name="Normal" xfId="0" builtinId="0"/>
  </cellStyles>
</styleSheet>
"""


def _build_sheet_xml(rows: Sequence[Sequence[object]], col_widths: Sequence[float] | None = None) -> str:
    max_cols = max((len(r) for r in rows), default=1)
    computed_widths = [14.0] * max_cols
    for r in rows:
        for ci, cell in enumerate(r):
            s = str(cell if cell is not None else "")
            longest_line = max((len(line) for line in s.splitlines()), default=0)
            computed_widths[ci] = min(max(computed_widths[ci], longest_line + 4.0), 54.0)
    if col_widths:
        for ci, w in enumerate(col_widths[:max_cols]):
            computed_widths[ci] = float(w)

    parts = [
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
        '  <sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>',
        '  <sheetFormatPr defaultRowHeight="18"/>',
        "  <cols>",
    ]
    for ci, w in enumerate(computed_widths, start=1):
        parts.append(f'    <col min="{ci}" max="{ci}" width="{w:.1f}" customWidth="1"/>')
    parts.append("  </cols>")
    parts.append("  <sheetData>")

    for ri, row in enumerate(rows, start=1):
        max_lines = 1
        for cell in row:
            txt = str(cell if cell is not None else "")
            max_lines = max(max_lines, txt.count("\n") + 1)
        row_ht = 24 if ri == 1 else max(20, min(14 * max_lines + 6, 120))
        parts.append(f'    <row r="{ri}" ht="{row_ht}" customHeight="1">')
        for ci, cell in enumerate(row, start=1):
            ref = f"{_col_letter(ci)}{ri}"
            val_str = str(cell if cell is not None else "")
            style_id = _style_index(val_str, ri)
            parts.append(
                f'      <c r="{ref}" t="inlineStr" s="{style_id}"><is><t xml:space="preserve">{escape(val_str)}</t></is></c>'
            )
        parts.append("    </row>")

    parts.append("  </sheetData>")
    parts.append("</worksheet>")
    return "\n".join(parts)


def write_xlsx(
    output_path: str,
    sheets: Sequence[tuple[str, Sequence[Sequence[object]], Sequence[float] | None]],
) -> None:
    """
    Write one or more sheets to `output_path`.
    `sheets` is a sequence of (sheet_name, rows_2d, optional_col_widths).
    """
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)

    ct_lines = [_CONTENT_TYPES_HEADER]
    wb_sheets = []
    wb_rels = []

    for idx, (sheet_name, _, _) in enumerate(sheets, start=1):
        safe_name = escape(sheet_name[:31])
        ct_lines.append(
            f'  <Override PartName="/xl/worksheets/sheet{idx}.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        )
        wb_sheets.append(f'    <sheet name="{safe_name}" sheetId="{idx}" r:id="rId{idx}"/>')
        wb_rels.append(
            f'  <Relationship Id="rId{idx}" '
            'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
            f'Target="worksheets/sheet{idx}.xml"/>'
        )
    ct_lines.append("</Types>")
    style_rid = f"rId{len(sheets) + 1}"
    wb_rels.append(
        f'  <Relationship Id="{style_rid}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
        'Target="styles.xml"/>'
    )

    workbook_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\n'
        "  <sheets>\n"
        + "\n".join(wb_sheets)
        + "\n  </sheets>\n</workbook>\n"
    )
    wb_rels_xml = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\n'
        + "\n".join(wb_rels)
        + "\n</Relationships>\n"
    )

    with zipfile.ZipFile(output_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", "\n".join(ct_lines))
        zf.writestr("_rels/.rels", _ROOT_RELS)
        zf.writestr("xl/workbook.xml", workbook_xml)
        zf.writestr("xl/_rels/workbook.xml.rels", wb_rels_xml)
        zf.writestr("xl/styles.xml", _STYLES_XML)
        for idx, (_, rows, widths) in enumerate(sheets, start=1):
            zf.writestr(f"xl/worksheets/sheet{idx}.xml", _build_sheet_xml(rows, widths))
