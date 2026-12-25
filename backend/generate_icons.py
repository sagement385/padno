"""
Padno Concept-A Brand Icon Generator.
Generates all 26 platform icons (iOS 15 sizes, Android mipmaps + Adaptive Icon, Web PWA + favicon + docs icon)
using the original Padno emblem: folded warm ivory sheet + precision fountain pen nib + true tapered calligraphic
ink sweep on a calm midnight-slate studio backdrop. Zero 4-point star/sparkle motifs.
"""

import math
import os
from pathlib import Path
import pymupdf as fitz

ROOT = str(Path(__file__).resolve().parent.parent)


def _pt_along(ox: float, oy: float, t: float, w: float) -> tuple[float, float]:
    """Compute coordinates along a -45 deg axis (up-right) with perpendicular offset w."""
    inv_sqrt2 = 0.70710678
    ux, uy = inv_sqrt2, -inv_sqrt2
    nx, ny = inv_sqrt2, inv_sqrt2
    return (ox + ux * t + nx * w, oy + uy * t + ny * w)


def _fmt(p: tuple[float, float]) -> str:
    return f"{p[0]:.1f} {p[1]:.1f}"


def _tapered_ink_ribbon_path(tx: float, ty: float) -> str:
    """Builds an analytical smooth tapered calligraphic ink curve entering the nib tip."""
    # Sample cubic Bezier S-curve from graceful left entry into exact nib tip (tx, ty)
    # Segment 1: (272, 706) -> (426, 658) with smooth upward arch
    # Segment 2: (426, 658) -> (tx, ty) sweeping cleanly into the nib point
    def cubic(p0, p1, p2, p3, u):
        m = 1.0 - u
        x = (m**3) * p0[0] + 3 * (m**2) * u * p1[0] + 3 * m * (u**2) * p2[0] + (u**3) * p3[0]
        y = (m**3) * p0[1] + 3 * (m**2) * u * p1[1] + 3 * m * (u**2) * p2[1] + (u**3) * p3[1]
        return (x, y)

    pts: list[tuple[float, float]] = []
    # Single C1-smooth calligraphic S-sweep flowing organically straight into the fountain nib tip
    p0 = (268.0, 704.0)
    p1 = (352.0, 758.0)
    p2 = (412.0, 580.0)
    p3 = (tx, ty)

    steps = 64
    for i in range(steps + 1):
        pts.append(cubic(p0, p1, p2, p3, i / steps))

    # Build tapered left & right ribbon edges (wide-radius safe, zero self-intersection)
    total = len(pts)
    left_edge: list[tuple[float, float]] = []
    right_edge: list[tuple[float, float]] = []
    for i, (x, y) in enumerate(pts):
        t = i / (total - 1)
        # Smooth bell-curve calligraphic swell peaking at t=0.45 and tapering cleanly to nib tip
        swell = math.sin(math.pi * (t ** 0.88))
        r = 3.2 + 12.8 * (swell ** 0.85)
        if t > 0.82:
            u = (t - 0.82) / 0.18
            r = max(3.6, r * (1.0 - 0.35 * u))

        p_prev = pts[max(0, i - 1)]
        p_next = pts[min(total - 1, i + 1)]
        dx = p_next[0] - p_prev[0]
        dy = p_next[1] - p_prev[1]
        d = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / d, dx / d
        left_edge.append((x + nx * r, y + ny * r))
        right_edge.append((x - nx * r, y - ny * r))

    poly = left_edge + list(reversed(right_edge))
    cmds = [f"M {poly[0][0]:.1f} {poly[0][1]:.1f}"]
    for px, py in poly[1:]:
        cmds.append(f"L {px:.1f} {py:.1f}")
    cmds.append("Z")
    return " ".join(cmds)


def _build_padno_svg_inner() -> str:
    # Nib tip rests cleanly at the exact tip of the tapered cobalt ink curve
    tx, ty = 532.0, 602.0

    # Nib geometry (classic symmetrical diamond fountain nib)
    nib_l_sh = _pt_along(tx, ty, 118, -50)
    nib_r_sh = _pt_along(tx, ty, 118, 50)
    nib_l_base = _pt_along(tx, ty, 186, -40)
    nib_r_base = _pt_along(tx, ty, 186, 40)
    nib_c_base = _pt_along(tx, ty, 186, 0)
    breather = _pt_along(tx, ty, 94, 0)

    # Metallic champagne-gold collar ring
    col_l1 = _pt_along(tx, ty, 186, -42)
    col_r1 = _pt_along(tx, ty, 186, 42)
    col_l2 = _pt_along(tx, ty, 218, -44)
    col_r2 = _pt_along(tx, ty, 218, 44)
    col_c1 = _pt_along(tx, ty, 186, 0)
    col_c2 = _pt_along(tx, ty, 218, 0)

    # Sleek anodized graphite-slate pen barrel (dual-faceted)
    bar_l1 = _pt_along(tx, ty, 218, -45)
    bar_r1 = _pt_along(tx, ty, 218, 45)
    bar_c1 = _pt_along(tx, ty, 218, 0)
    bar_l2 = _pt_along(tx, ty, 386, -45)
    bar_r2 = _pt_along(tx, ty, 386, 45)
    bar_c2 = _pt_along(tx, ty, 386, 0)
    cap_c = _pt_along(tx, ty, 386, 0)

    # Soft paper-clipped cast shadow right beneath the nib & lower barrel
    sh_dx, sh_dy = 12.0, 22.0
    sh_tip = (tx + sh_dx, ty + sh_dy)
    sh_l1 = (nib_l_sh[0] + sh_dx, nib_l_sh[1] + sh_dy)
    sh_r1 = (nib_r_sh[0] + sh_dx, nib_r_sh[1] + sh_dy)
    sh_l2 = (bar_l2[0] + sh_dx, bar_l2[1] + sh_dy)
    sh_r2 = (bar_r2[0] + sh_dx, bar_r2[1] + sh_dy)

    ink_ribbon_d = _tapered_ink_ribbon_path(tx, ty)

    return f"""
  <defs>
    <clipPath id="padnoSheetClip">
      <path d="M 206 244
               Q 206 192 258 192
               L 606 192
               L 752 338
               L 752 770
               Q 752 822 700 822
               L 258 822
               Q 206 822 206 770 Z"/>
    </clipPath>
  </defs>

  <!-- Subtle editorial studio sheet shadow -->
  <path d="M 218 262
           Q 218 210 270 210
           L 618 210
           L 764 356
           L 764 786
           Q 764 838 712 838
           L 270 838
           Q 218 838 218 786 Z"
        fill="#050911" fill-opacity="0.44"/>

  <!-- Main Folded Warm Ivory Notebook Sheet -->
  <path d="M 206 244
           Q 206 192 258 192
           L 606 192
           L 752 338
           L 752 770
           Q 752 822 700 822
           L 258 822
           Q 206 822 206 770 Z"
        fill="#FAF7F0"/>

  <!-- Crisp Folded Dog-Ear Crease Shadow & Flap -->
  <path d="M 606 192 L 606 310 Q 606 346 642 346 L 752 346 L 752 338 Z"
        fill="#CBD5E1" fill-opacity="0.52"/>
  <path d="M 606 192 L 606 302 Q 606 338 642 338 L 752 338 Z"
        fill="#E6DFD1"/>

  <!-- Minimalist Notebook Ruled Lines -->
  <line x1="286" y1="320" x2="524" y2="320"
        stroke="#CBD5E1" stroke-width="13" stroke-linecap="round"/>
  <line x1="286" y1="396" x2="486" y2="396"
        stroke="#DCE3EC" stroke-width="13" stroke-linecap="round"/>
  <line x1="286" y1="472" x2="430" y2="472"
        stroke="#E5EAF1" stroke-width="13" stroke-linecap="round"/>

  <!-- True Tapered Calligraphic Cobalt Ink Sweep -->
  <path d="{ink_ribbon_d}" fill="#2563EB"/>

  <!-- Paper-clipped Pen Cast Shadow (cleanly confined to sheet!) -->
  <g clip-path="url(#padnoSheetClip)">
    <polygon points="{_fmt(sh_tip)} {_fmt(sh_l1)} {_fmt(sh_l2)} {_fmt(sh_r2)} {_fmt(sh_r1)}"
             fill="#0F172A" fill-opacity="0.16"/>
  </g>

  <!-- Sleek Dual-Facet Graphite Barrel + Rounded Cap -->
  <circle cx="{cap_c[0]:.1f}" cy="{cap_c[1]:.1f}" r="45" fill="#1E293B"/>
  <path d="M {_fmt(bar_l2)} A 45 45 0 0 1 {_fmt(bar_r2)} L {_fmt(bar_l2)} Z" fill="#334155"/>
  <polygon points="{_fmt(bar_l1)} {_fmt(bar_c1)} {_fmt(bar_c2)} {_fmt(bar_l2)}" fill="#334155"/>
  <polygon points="{_fmt(bar_c1)} {_fmt(bar_r1)} {_fmt(bar_r2)} {_fmt(bar_c2)}" fill="#1E293B"/>

  <!-- Warm Champagne-Gold Studio Collar Band -->
  <polygon points="{_fmt(col_l1)} {_fmt(col_c1)} {_fmt(col_c2)} {_fmt(col_l2)}" fill="#F59E0B"/>
  <polygon points="{_fmt(col_c1)} {_fmt(col_r1)} {_fmt(col_r2)} {_fmt(col_c2)}" fill="#D97706"/>

  <!-- Classic Diamond Fountain Pen Nib (Platinum Left / Brushed Steel Right) -->
  <polygon points="{_fmt((tx, ty))} {_fmt(nib_l_sh)} {_fmt(nib_l_base)} {_fmt(nib_c_base)}"
           fill="#F8FAFC" stroke="#0F172A" stroke-opacity="0.08" stroke-width="2"/>
  <polygon points="{_fmt((tx, ty))} {_fmt(nib_c_base)} {_fmt(nib_r_base)} {_fmt(nib_r_sh)}"
           fill="#CBD5E1" stroke="#0F172A" stroke-opacity="0.08" stroke-width="2"/>

  <!-- Nib Ink Slit & Breather Hole -->
  <line x1="{tx:.1f}" y1="{ty:.1f}" x2="{breather[0]:.1f}" y2="{breather[1]:.1f}"
        stroke="#0F172A" stroke-width="10" stroke-linecap="round"/>
  <circle cx="{breather[0]:.1f}" cy="{breather[1]:.1f}" r="14" fill="#0F172A"/>
  <circle cx="{tx:.1f}" cy="{ty:.1f}" r="6.5" fill="#2563EB"/>
"""


def _lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def build_background_pixmap(res: int = 256) -> fitz.Pixmap:
    """Calm midnight-slate editorial backdrop (#111827 -> #1E293B with subtle cobalt sheen)."""
    buf = bytearray(res * res * 3)
    idx = 0
    for y in range(res):
        ny = y / (res - 1)
        for x in range(res):
            nx = x / (res - 1)
            t = max(0.0, min(1.0, 0.52 * nx + 0.48 * ny))
            r = _lerp(17, 30, t)
            g = _lerp(24, 41, t)
            b = _lerp(39, 59, t)

            dx1 = nx - 0.80
            dy1 = ny - 0.20
            glow = math.exp(-(dx1 * dx1 + dy1 * dy1) / 0.22)
            r += glow * 14
            g += glow * 26
            b += glow * 52

            buf[idx] = max(0, min(255, int(r)))
            buf[idx + 1] = max(0, min(255, int(g)))
            buf[idx + 2] = max(0, min(255, int(b)))
            idx += 3
    return fitz.Pixmap(fitz.csRGB, res, res, bytes(buf), False)


def build_master_pdf() -> fitz.Document:
    bg_pix = build_background_pixmap(256)
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
        + _build_padno_svg_inner()
        + "</svg>"
    )
    svg_doc = fitz.open(stream=svg.encode("utf-8"), filetype="svg")
    svg_pdf = fitz.open("pdf", svg_doc.convert_to_pdf())
    svg_doc.close()

    master = fitz.open()
    page = master.new_page(width=1024, height=1024)
    page.insert_image(page.rect, pixmap=bg_pix)
    page.show_pdf_page(page.rect, svg_pdf, 0)
    svg_pdf.close()
    return master


def build_adaptive_foreground_pdf() -> fitz.Document:
    adaptive_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
        '<g transform="translate(154, 154) scale(0.70)">'
        + _build_padno_svg_inner()
        + "</g></svg>"
    )
    svg_doc = fitz.open(stream=adaptive_svg.encode("utf-8"), filetype="svg")
    svg_pdf = fitz.open("pdf", svg_doc.convert_to_pdf())
    svg_doc.close()
    return svg_pdf


def render_png(master: fitz.Document, size: int, out_path: str, alpha: bool = False) -> None:
    page = master[0]
    scale = size / 1024.0
    pix = page.get_pixmap(matrix=fitz.Matrix(scale, scale), alpha=alpha)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    pix.save(out_path)


def main() -> None:
    master = build_master_pdf()

    android_sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, sz in android_sizes.items():
        render_png(
            master,
            sz,
            os.path.join(ROOT, "android", "app", "src", "main", "res", folder, "ic_launcher.png"),
        )

    bg_doc = fitz.open()
    bg_page = bg_doc.new_page(width=1024, height=1024)
    bg_page.insert_image(bg_page.rect, pixmap=build_background_pixmap(256))
    render_png(
        bg_doc,
        432,
        os.path.join(
            ROOT, "android", "app", "src", "main", "res", "drawable-nodpi", "ic_launcher_background.png"
        ),
        alpha=False,
    )
    bg_doc.close()

    fg_doc = build_adaptive_foreground_pdf()
    render_png(
        fg_doc,
        432,
        os.path.join(
            ROOT, "android", "app", "src", "main", "res", "drawable-nodpi", "ic_launcher_foreground.png"
        ),
        alpha=True,
    )
    fg_doc.close()

    ios_dir = os.path.join(ROOT, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
    ios_icons = {
        "Icon-App-20x20@1x.png": 20,
        "Icon-App-20x20@2x.png": 40,
        "Icon-App-20x20@3x.png": 60,
        "Icon-App-29x29@1x.png": 29,
        "Icon-App-29x29@2x.png": 58,
        "Icon-App-29x29@3x.png": 87,
        "Icon-App-40x40@1x.png": 40,
        "Icon-App-40x40@2x.png": 80,
        "Icon-App-40x40@3x.png": 120,
        "Icon-App-60x60@2x.png": 120,
        "Icon-App-60x60@3x.png": 180,
        "Icon-App-76x76@1x.png": 76,
        "Icon-App-76x76@2x.png": 152,
        "Icon-App-83.5x83.5@2x.png": 167,
        "Icon-App-1024x1024@1x.png": 1024,
    }
    for fname, sz in ios_icons.items():
        render_png(master, sz, os.path.join(ios_dir, fname))

    render_png(master, 192, os.path.join(ROOT, "web", "icons", "Icon-192.png"))
    render_png(master, 512, os.path.join(ROOT, "web", "icons", "Icon-512.png"))
    render_png(master, 192, os.path.join(ROOT, "web", "icons", "Icon-maskable-192.png"))
    render_png(master, 512, os.path.join(ROOT, "web", "icons", "Icon-maskable-512.png"))
    render_png(master, 64, os.path.join(ROOT, "web", "favicon.png"))
    render_png(master, 256, os.path.join(ROOT, "docs", "assets", "padno-icon.png"))
    master.close()
    print("PADNO_CONCEPT_A_POLISHED_ICONS=OK")


if __name__ == "__main__":
    main()
