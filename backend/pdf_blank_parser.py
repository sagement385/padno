"""
Padno PDF Blank-Slot Parser (PyMuPDF).
Extracts underline blanks, equation derivation gaps, blank worked examples, and glossary terms.
"""

from __future__ import annotations

import base64
import re
from collections import Counter
from typing import Any

import pymupdf as fitz  # PyMuPDF

LOGICAL_WIDTH = 1000.0
LOGICAL_HEIGHT = 680.0

ANCHOR_CUE_RE = re.compile(
    r"(:|\breduces to\b|\bbecomes\b|\bwe get\b|\brespectively\b|\bwhere\b|\bis\s*$|\bare\s*$|\(\d+\))",
    re.IGNORECASE,
)
UNDERSCORE_RE = re.compile(r"_{4,}")
STOPWORDS = {
    "the", "and", "for", "with", "that", "this", "from", "are", "was", "were",
    "have", "has", "been", "into", "using", "each", "when", "where", "which",
    "will", "also", "such", "may", "can", "per", "unit", "given", "found",
    "between", "only", "same", "some", "rest", "here", "take", "thus", "far",
}


def _scale_rect(rect: fitz.Rect, page_w: float, page_h: float) -> tuple[float, float, float, float]:
    sx = LOGICAL_WIDTH / max(page_w, 1.0)
    sy = LOGICAL_HEIGHT / max(page_h, 1.0)
    x = max(12.0, min(LOGICAL_WIDTH - 80.0, rect.x0 * sx))
    y = max(12.0, min(LOGICAL_HEIGHT - 40.0, rect.y0 * sy))
    w = max(80.0, min(LOGICAL_WIDTH - x - 12.0, rect.width * sx))
    h = max(32.0, min(LOGICAL_HEIGHT - y - 12.0, rect.height * sy))
    return round(x, 1), round(y, 1), round(w, 1), round(h, 1)


def _extract_keywords(text: str) -> list[str]:
    tokens = re.findall(r"[A-Za-z][A-Za-z0-9_\-]{2,}|[가-힣]{2,}", text)
    out: list[str] = []
    seen: set[str] = set()
    for t in tokens:
        low = t.lower()
        if low in STOPWORDS or low in seen:
            continue
        seen.add(low)
        out.append(t)
        if len(out) >= 8:
            break
    return out


def parse_pdf_bytes(
    pdf_bytes: bytes,
    *,
    max_pages: int = 40,
    include_rasters: bool = True,
    raster_dpi: int = 125,
) -> dict[str, Any]:
    doc = fitz.open(stream=pdf_bytes, filetype="pdf")
    try:
        return _parse_open_pdf_doc(
            doc,
            max_pages=max_pages,
            include_rasters=include_rasters,
            raster_dpi=raster_dpi,
        )
    finally:
        doc.close()


def _parse_open_pdf_doc(
    doc: fitz.Document,
    *,
    max_pages: int,
    include_rasters: bool,
    raster_dpi: int,
) -> dict[str, Any]:
    pages_out: list[dict[str, Any]] = []
    glossary_counter: Counter[str] = Counter()

    total_pages = len(doc)
    limit = min(total_pages, max_pages)

    for page_idx in range(limit):
        page = doc[page_idx]
        pw, ph = float(page.rect.width), float(page.rect.height)
        text_dict = page.get_text("dict")
        blocks = text_dict.get("blocks", [])

        # Collect text lines and image boxes
        text_lines: list[dict[str, Any]] = []
        image_rects: list[fitz.Rect] = []
        page_text_parts: list[str] = []

        for b in blocks:
            btype = b.get("type", 0)
            if btype == 1:
                image_rects.append(fitz.Rect(b["bbox"]))
                continue
            for line in b.get("lines", []):
                spans = line.get("spans", [])
                line_text = "".join(s.get("text", "") for s in spans).strip()
                if not line_text:
                    continue
                bbox = fitz.Rect(line["bbox"])
                max_font = max((float(s.get("size", 12)) for s in spans), default=12.0)
                text_lines.append({
                    "text": line_text,
                    "rect": bbox,
                    "font_size": max_font,
                })
                page_text_parts.append(line_text)
                for tok in re.findall(r"\b[A-Za-z][A-Za-z\-]{3,}\b", line_text):
                    if tok.lower() not in STOPWORDS:
                        glossary_counter[tok] += 1

        text_lines.sort(key=lambda item: (item["rect"].y0, item["rect"].x0))

        # Determine slide title (topmost / largest font text line)
        title = f"Slide {page_idx + 1}"
        if text_lines:
            top_candidates = [t for t in text_lines if t["rect"].y0 < ph * 0.28]
            if top_candidates:
                title = max(top_candidates, key=lambda t: t["font_size"])["text"]
            else:
                title = text_lines[0]["text"]

        detected_slots: list[dict[str, Any]] = []
        slot_seq = 0

        # ------------------------------------------------------------------
        # 1. Detect Horizontal Underline Blanks (`underlineBlank`)
        #    a) Vector drawing horizontal lines (width >= 48pt, height <= 3.5pt)
        #       ignoring title underlines near top of slide
        # ------------------------------------------------------------------
        try:
            drawings = page.get_drawings()
        except Exception:
            drawings = []

        underline_rects: list[fitz.Rect] = []
        for d in drawings:
            r = fitz.Rect(d.get("rect", (0, 0, 0, 0)))
            if r.width >= 48.0 and r.height <= 3.5 and (ph * 0.16) < r.y0 < (ph * 0.92):
                # Skip if it's purely underlining the main title
                is_title_underline = any(
                    abs(r.y0 - t["rect"].y1) <= 6.0 and t["text"] == title
                    for t in text_lines
                )
                if not is_title_underline:
                    underline_rects.append(fitz.Rect(r.x0, max(0, r.y0 - 24), r.x1, r.y1 + 6))

        #    b) Text-based underscore runs (`_______`)
        for t in text_lines:
            if UNDERSCORE_RE.search(t["text"]):
                r = t["rect"]
                # Avoid duplicating vector underline already on the same line
                if not any(abs(u.y1 - r.y1) < 16 and u.intersects(r) for u in underline_rects):
                    underline_rects.append(fitz.Rect(r.x0 + r.width * 0.25, r.y0 - 4, r.x1, r.y1 + 4))

        for ur in underline_rects[:6]:
            # Find nearest text line for context label
            ctx_text = title
            for t in text_lines:
                if abs(t["rect"].y0 - ur.y0) < 28:
                    ctx_text = t["text"]
                    break
            sx, sy, sw, sh = _scale_rect(ur, pw, ph)
            slot_seq += 1
            detected_slots.append({
                "id": f"p{page_idx + 1}_blank_{slot_seq}",
                "label": f"밑줄 빈칸 #{slot_seq}",
                "kind": "underlineBlank",
                "x": sx,
                "y": sy,
                "width": sw,
                "height": max(sh, 38.0),
                "expectedHandwriting": f"[{title}] 강의 중 빈칸 자동 기입 대기",
                "keywords": _extract_keywords(ctx_text + " " + title),
            })

        # ------------------------------------------------------------------
        # 2. Detect Blank Worked-Example / Summary Slides (`workedExample`)
        #    (Only header text in top 24%, almost zero content below!)
        # ------------------------------------------------------------------
        body_lines = [t for t in text_lines if t["rect"].y0 >= ph * 0.24]
        if len(body_lines) <= 1 and len(image_rects) == 0 and len(detected_slots) == 0:
            slot_seq += 1
            detected_slots.append({
                "id": f"p{page_idx + 1}_example_{slot_seq}",
                "label": "백지 예제 풀이 공간",
                "kind": "workedExample",
                "x": 56.0,
                "y": 156.0,
                "width": 888.0,
                "height": 460.0,
                "expectedHandwriting": f"[{title}] 단계별 풀이·유도 Ghost Ink 영역",
                "keywords": _extract_keywords(title),
            })
        else:
            # --------------------------------------------------------------
            # 3. Detect Equation Derivation Whitespace Gaps (`equationGap`)
            #    Look for cue lines followed by >= 55pt vertical open space
            # --------------------------------------------------------------
            occupied = [t["rect"] for t in text_lines] + image_rects
            for idx_l, t in enumerate(text_lines):
                if t["rect"].y0 < ph * 0.14 or t["rect"].y1 > ph * 0.86:
                    continue
                if not ANCHOR_CUE_RE.search(t["text"]):
                    continue

                gap_top = t["rect"].y1 + 6.0
                # Find the closest occupied box below this cue line that overlaps horizontally
                next_y = ph * 0.90
                for occ in occupied:
                    if occ.y0 > gap_top + 4.0 and occ.x0 < pw * 0.72:
                        if occ.y0 < next_y:
                            next_y = occ.y0

                gap_height = next_y - gap_top
                if gap_height >= 54.0:
                    gap_rect = fitz.Rect(
                        max(t["rect"].x0, pw * 0.08),
                        gap_top,
                        min(pw * 0.68, max(t["rect"].x1 + 120.0, pw * 0.56)),
                        min(next_y - 6.0, gap_top + 110.0),
                    )
                    # Ensure no overlap with images/diagrams or existing underline slots
                    if any(gap_rect.intersects(ir) for ir in image_rects):
                        continue
                    sx, sy, sw, sh = _scale_rect(gap_rect, pw, ph)
                    slot_seq += 1
                    detected_slots.append({
                        "id": f"p{page_idx + 1}_eq_{slot_seq}",
                        "label": f"수식 유도 공백 #{slot_seq}",
                        "kind": "equationGap",
                        "x": sx,
                        "y": sy,
                        "width": sw,
                        "height": max(sh, 54.0),
                        "expectedHandwriting": f"[{title}] 수식 유도 Ghost Ink 대기",
                        "keywords": _extract_keywords(t["text"] + " " + title),
                    })
                    if slot_seq >= 6:
                        break

        raster_b64: str | None = None
        if include_rasters:
            pix = page.get_pixmap(dpi=raster_dpi, alpha=False)
            raster_b64 = base64.b64encode(pix.tobytes("png")).decode("ascii")

        pages_out.append({
            "pageIndex": page_idx,
            "slideNumber": page_idx + 1,
            "title": title,
            "extractedText": "\n".join(page_text_parts[:20]),
            "blankSlots": detected_slots,
            "isBlankSolutionSlide": any(s["kind"] == "workedExample" for s in detected_slots),
            "pdfRasterBase64": raster_b64,
        })

    glossary = [word for word, _ in glossary_counter.most_common(60)]
    total_slots = sum(len(p["blankSlots"]) for p in pages_out)

    return {
        "totalPages": total_pages,
        "parsedPages": len(pages_out),
        "totalBlankSlots": total_slots,
        "glossary": glossary,
        "pages": pages_out,
    }
