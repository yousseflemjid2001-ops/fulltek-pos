import base64
import io
import os
import subprocess
import sys
from PIL import Image

ROOT = r"d:\_Documents\Bureau\caissamrr"
MENU_DIR = os.path.join(ROOT, "apps", "fulltek_pos", "assets", "images", "menu")
PROP_DIR = os.path.join(ROOT, "assets", "proposal_qr_delivery")
LOGO_DIR = os.path.join(ROOT, "Logos_Full-Tek", "Modele_11_Pilules")

HTML_PATH = os.path.join(ROOT, "Proposition_Menu_QR_Commande_En_Ligne_Full-Tek_Resto.html")
PDF_PATH = os.path.join(ROOT, "Proposition_Menu_QR_Commande_En_Ligne_Full-Tek_Resto.pdf")


def img_uri(path: str, max_w: int = 800, quality: int = 84) -> str:
    """Resize and optimize JPEG in-memory so PDF stays crisp yet lightweight for WhatsApp."""
    with Image.open(path) as im:
        im = im.convert("RGB")
        if im.width > max_w:
            ratio = max_w / float(im.width)
            im = im.resize((max_w, int(im.height * ratio)), Image.Resampling.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, format="JPEG", quality=quality, optimize=True)
        b64 = base64.b64encode(buf.getvalue()).decode("ascii")
    return f"data:image/jpeg;base64,{b64}"


def bake_cover_a4_uri(path: str, out_w: int = 1240, out_h: int = 1754) -> str:
    """Crop hero cover to exact A4 portrait (object-position 64% center) and bake
    the dark obsidian-emerald gradient scrim directly into RGB pixels so NO PDF viewer
    can misrender transparent CSS gradient SMasks (no pink/magenta artifact)."""
    with Image.open(path) as src:
        src = src.convert("RGBA")
        # Cover-crop to exact A4 aspect ratio (out_w / out_h) with 64% horizontal focus
        target_ratio = out_w / float(out_h)
        src_ratio = src.width / float(src.height)
        if src_ratio > target_ratio:
            crop_h = src.height
            crop_w = int(crop_h * target_ratio)
            max_x = src.width - crop_w
            left = int(max_x * 0.64)
            box = (left, 0, left + crop_w, crop_h)
        else:
            crop_w = src.width
            crop_h = int(crop_w / target_ratio)
            top = (src.height - crop_h) // 2
            box = (0, top, crop_w, top + crop_h)
        base = src.crop(box).resize((out_w, out_h), Image.Resampling.LANCZOS)

        # Build horizontal left scrim (dark emerald-obsidian #061418 -> subtle dark right)
        overlay = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
        px = overlay.load()
        for x in range(out_w):
            t = x / float(out_w - 1)
            if t <= 0.42:
                a = 0.96 - (t / 0.42) * 0.04  # 0.96 -> 0.92
            elif t <= 0.68:
                u = (t - 0.42) / 0.26
                a = 0.92 - u * 0.48           # 0.92 -> 0.44
            else:
                u = (t - 0.68) / 0.32
                a = 0.44 - u * 0.14           # 0.44 -> 0.30
            alpha_x = int(max(0.0, min(1.0, a)) * 255)
            # Bottom fade combined cleanly
            for y in range(out_h):
                ty = y / float(out_h - 1)
                if ty >= 0.56:
                    uy = (ty - 0.56) / 0.44
                    ay = int((uy ** 1.35) * 0.96 * 255)
                else:
                    ay = 0
                final_a = max(alpha_x, ay)
                px[x, y] = (7, 16, 24, final_a)

        composed = Image.alpha_composite(base, overlay).convert("RGB")
        buf = io.BytesIO()
        composed.save(buf, format="JPEG", quality=86, optimize=True)
        b64 = base64.b64encode(buf.getvalue()).decode("ascii")
    return f"data:image/jpeg;base64,{b64}"


def bake_bottom_scrim_uri(path: str, max_w: int = 1100) -> str:
    """Bake a smooth dark bottom scrim directly into RGB pixels for Page 3 lifestyle card."""
    with Image.open(path) as src:
        src = src.convert("RGBA")
        if src.width > max_w:
            ratio = max_w / float(src.width)
            src = src.resize((max_w, int(src.height * ratio)), Image.Resampling.LANCZOS)
        w, h = src.size
        overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        px = overlay.load()
        for y in range(h):
            ty = y / float(h - 1)
            if ty >= 0.52:
                u = (ty - 0.52) / 0.48
                a = int((u ** 1.25) * 0.94 * 255)
                for x in range(w):
                    px[x, y] = (11, 18, 32, a)
        composed = Image.alpha_composite(src, overlay).convert("RGB")
        buf = io.BytesIO()
        composed.save(buf, format="JPEG", quality=85, optimize=True)
        b64 = base64.b64encode(buf.getvalue()).decode("ascii")
    return f"data:image/jpeg;base64,{b64}"


def read_text(path: str) -> str:
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


# Load optimized studio & real dish photography (with baked RGB scrims — zero PDF pink-mask bug!)
hero_cover = bake_cover_a4_uri(os.path.join(PROP_DIR, "hero_qr_cover.jpg"))
qr_lifestyle = bake_bottom_scrim_uri(os.path.join(PROP_DIR, "qr_table_lifestyle.jpg"))

img_mix_grill = img_uri(os.path.join(MENU_DIR, "mix_grill.jpg"), max_w=640, quality=83)
img_chawarma = img_uri(os.path.join(MENU_DIR, "chawarma.jpg"), max_w=640, quality=83)
img_mechoui = img_uri(os.path.join(MENU_DIR, "resto_mechoui.jpg"), max_w=640, quality=83)
img_poisson = img_uri(os.path.join(MENU_DIR, "poisson_braise.jpg"), max_w=640, quality=83)
img_couscous = img_uri(os.path.join(MENU_DIR, "couscous.jpg"), max_w=640, quality=83)
img_fattouch = img_uri(os.path.join(MENU_DIR, "salade_fattouch.jpg"), max_w=640, quality=83)
img_tiramisu = img_uri(os.path.join(MENU_DIR, "tiramisu.jpg"), max_w=640, quality=83)
img_atay = img_uri(os.path.join(MENU_DIR, "resto_atay.jpg"), max_w=640, quality=83)
img_bissap = img_uri(os.path.join(MENU_DIR, "jus_bissap.jpg"), max_w=640, quality=83)

logo_dark_svg = read_text(os.path.join(LOGO_DIR, "Full-Tek_Resto_sombre.svg"))
logo_light_svg = read_text(os.path.join(LOGO_DIR, "Full-Tek_Resto.svg"))

qr_svg_mini = """<svg viewBox="0 0 64 64" width="44" height="44" xmlns="http://www.w3.org/2000/svg">
  <rect width="64" height="64" rx="6" fill="#FFFFFF"/>
  <rect x="6" y="6" width="18" height="18" rx="2" fill="none" stroke="#0B1220" stroke-width="3.5"/>
  <rect x="11" y="11" width="8" height="8" rx="1" fill="#0B1220"/>
  <rect x="40" y="6" width="18" height="18" rx="2" fill="none" stroke="#0B1220" stroke-width="3.5"/>
  <rect x="45" y="11" width="8" height="8" rx="1" fill="#0B1220"/>
  <rect x="6" y="40" width="18" height="18" rx="2" fill="none" stroke="#0B1220" stroke-width="3.5"/>
  <rect x="11" y="45" width="8" height="8" rx="1" fill="#0B1220"/>
  <rect x="28" y="8" width="5" height="5" fill="#0B1220"/><rect x="28" y="17" width="5" height="5" fill="#E4572E"/>
  <rect x="28" y="28" width="8" height="8" rx="1.5" fill="#E4572E"/>
  <rect x="8" y="28" width="5" height="5" fill="#0B1220"/><rect x="17" y="28" width="6" height="5" fill="#0B1220"/>
  <rect x="40" y="28" width="6" height="5" fill="#0B1220"/><rect x="51" y="28" width="6" height="6" fill="#0B1220"/>
  <rect x="29" y="41" width="6" height="5" fill="#0B1220"/><rect x="39" y="40" width="7" height="7" fill="#0B1220"/>
  <rect x="50" y="40" width="7" height="5" fill="#0B1220"/><rect x="29" y="51" width="7" height="6" fill="#0B1220"/>
  <rect x="41" y="51" width="5" height="6" fill="#0B1220"/><rect x="50" y="50" width="7" height="7" fill="#10B981"/>
</svg>"""


def page_header(section_num: str, section_title: str, tag: str) -> str:
    return f"""
    <div class="p-header">
      <div class="p-header-left">
        <div class="p-logo-sm">{logo_light_svg}</div>
        <div class="p-header-sep"></div>
        <div class="p-header-sec">
          <span class="p-sec-num">{section_num}</span>
          <span class="p-sec-title">{section_title}</span>
        </div>
      </div>
      <div class="p-tag">{tag}</div>
    </div>"""


def page_footer(page_num: int, total: int = 10) -> str:
    return f"""
    <div class="p-footer">
      <div class="p-footer-left">
        <span class="dot-accent"></span>
        <span><strong>Full·Tek Resto</strong> &mdash; Proposition Commerciale &amp; Opérationnelle · Menu QR &amp; Commande en Ligne (Mauritanie)</span>
      </div>
      <div class="p-footer-right">
        <span class="p-url">app.full-tek.com</span>
        <span class="p-num">Page {page_num:02d} / {total:02d}</span>
      </div>
    </div>"""


html = f"""<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="UTF-8">
<title>Proposition Premium — Menu Digital QR, Commande à Table &amp; Livraison en Ligne | Full-Tek Resto</title>
<style>
  @import url('https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@400;500;600;700;800&family=Playfair+Display:ital,wght@0,600;0,700;1,600&family=Inter:wght@400;500;600;700&family=Cairo:wght@600;700;800&family=JetBrains+Mono:wght@500;600;700&display=swap');

  :root {{
    --obsidian: #0B1220;
    --obsidian-2: #131E33;
    --emerald-deep: #06281E;
    --emerald-mid: #0D4232;
    --emerald: #10B981;
    --emerald-soft: #ECFDF5;
    --resto: #E4572E;
    --resto-soft: #FFF3EE;
    --gold: #E9A23B;
    --gold-dark: #B45309;
    --gold-soft: #FFFBEB;
    --blue: #2563EB;
    --blue-soft: #EFF6FF;
    --ink: #0F172A;
    --ink-2: #334155;
    --muted: #64748B;
    --line: #E2E8F0;
    --paper: #FFFFFF;
    --tint: #F8FAFC;
    --warm: #FDFBF7;
  }}

  @page {{
    size: A4 portrait;
    margin: 0mm;
  }}

  * {{
    box-sizing: border-box;
    -webkit-print-color-adjust: exact !important;
    print-color-adjust: exact !important;
  }}

  body {{
    margin: 0;
    padding: 0;
    background: #FFFFFF;
    color: var(--ink-2);
    font-family: 'Inter', -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    font-size: 8.7pt;
    line-height: 1.44;
  }}

  h1, h2, h3, h4, .h-font {{
    font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif;
    margin: 0;
    letter-spacing: -0.02em;
  }}

  .serif {{
    font-family: 'Playfair Display', Georgia, serif;
  }}

  .ar {{
    font-family: 'Cairo', 'Segoe UI', sans-serif;
    direction: rtl;
  }}

  .mono {{
    font-family: 'JetBrains Mono', Consolas, monospace;
  }}

  /* FIXED A4 PAGE */
  .page {{
    width: 210mm;
    height: 297mm;
    position: relative;
    overflow: hidden;
    page-break-after: always;
    background: var(--paper);
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    padding: 10mm 13mm 9mm 13mm;
  }}
  .page:last-child {{
    page-break-after: auto;
  }}

  .page-cover {{
    padding: 0;
    background: var(--obsidian);
    color: #FFFFFF;
  }}

  /* HEADER & FOOTER */
  .p-header {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-bottom: 7px;
    border-bottom: 1.5px solid var(--line);
    margin-bottom: 11px;
    flex-shrink: 0;
  }}
  .p-header-left {{
    display: flex;
    align-items: center;
    gap: 10px;
  }}
  .p-logo-sm svg {{
    height: 24px;
    width: auto;
    display: block;
  }}
  .p-header-sep {{
    width: 1px;
    height: 18px;
    background: var(--line);
  }}
  .p-header-sec {{
    display: flex;
    align-items: center;
    gap: 6px;
  }}
  .p-sec-num {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 8pt;
    font-weight: 800;
    color: var(--resto);
    background: var(--resto-soft);
    padding: 2px 6px;
    border-radius: 5px;
  }}
  .p-sec-title {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 8.6pt;
    font-weight: 700;
    color: var(--ink);
    text-transform: uppercase;
    letter-spacing: 0.04em;
  }}
  .p-tag {{
    font-size: 7.2pt;
    font-weight: 700;
    letter-spacing: 0.06em;
    text-transform: uppercase;
    color: var(--emerald-deep);
    background: var(--emerald-soft);
    border: 1px solid #A7F3D0;
    padding: 3px 9px;
    border-radius: 999px;
  }}

  .p-body {{
    flex: 1;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 10px;
    min-height: 0;
  }}

  .p-footer {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding-top: 6px;
    border-top: 1px solid var(--line);
    margin-top: 9px;
    font-size: 7.2pt;
    color: var(--muted);
    flex-shrink: 0;
  }}
  .p-footer-left {{
    display: flex;
    align-items: center;
    gap: 6px;
  }}
  .dot-accent {{
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--resto);
    display: inline-block;
  }}
  .p-footer-right {{
    display: flex;
    align-items: center;
    gap: 8px;
  }}
  .p-url {{
    font-family: 'JetBrains Mono', monospace;
    font-size: 7pt;
    color: var(--ink-2);
    font-weight: 600;
  }}
  .p-num {{
    background: var(--obsidian);
    color: #FFFFFF;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 700;
    font-size: 7.2pt;
    padding: 2px 8px;
    border-radius: 999px;
  }}

  /* SECTION INTRO */
  .hero-lead {{
    margin-bottom: 0;
  }}
  .eyebrow {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 7.4pt;
    font-weight: 800;
    text-transform: uppercase;
    letter-spacing: 0.1em;
    color: var(--resto);
    margin-bottom: 3px;
  }}
  .page-h1 {{
    font-size: 16.5pt;
    font-weight: 800;
    color: var(--ink);
    line-height: 1.18;
    margin-bottom: 4px;
  }}
  .page-sub {{
    font-size: 8.8pt;
    color: var(--muted);
    margin: 0;
    line-height: 1.44;
  }}

  /* GRIDS */
  .g2 {{ display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }}
  .g3 {{ display: grid; grid-template-columns: 1fr 1fr 1fr; gap: 9px; }}
  .g4 {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; }}
  .g-12-8 {{ display: grid; grid-template-columns: 1.24fr 0.96fr; gap: 11px; }}

  /* CARDS */
  .card {{
    background: #FFFFFF;
    border: 1px solid var(--line);
    border-radius: 11px;
    padding: 11px 13px;
  }}
  .card-tint {{
    background: var(--tint);
    border: 1px solid var(--line);
    border-radius: 11px;
    padding: 10px 12px;
  }}
  .card-dark {{
    background: linear-gradient(135deg, #0B1220 0%, #0D2922 100%);
    color: #FFFFFF;
    border-radius: 12px;
    padding: 12px 14px;
    border: 1px solid rgba(255,255,255,0.1);
  }}
  .card-emerald {{
    background: linear-gradient(135deg, #06281E 0%, #0C3B2E 100%);
    color: #FFFFFF;
    border-radius: 12px;
    padding: 12px 14px;
    border: 1px solid rgba(233,162,59,0.38);
  }}
  .card-warm {{
    background: linear-gradient(135deg, #FFFBF5 0%, #FFF3EE 100%);
    border: 1px solid #FCD9BD;
    border-radius: 11px;
    padding: 10px 12px;
  }}

  .pill {{
    display: inline-flex;
    align-items: center;
    gap: 4px;
    font-size: 7pt;
    font-weight: 700;
    padding: 2.5px 7.5px;
    border-radius: 999px;
    line-height: 1.15;
  }}
  .pill-green {{ background: #DCFCE7; color: #166534; }}
  .pill-orange {{ background: #FFEDD5; color: #9A3412; }}
  .pill-gold {{ background: #FEF3C7; color: #92400E; }}
  .pill-blue {{ background: #DBEAFE; color: #1E40AF; }}
  .pill-dark {{ background: #0F172A; color: #FFFFFF; }}

  /* TABLES */
  table.clean {{
    width: 100%;
    border-collapse: collapse;
    font-size: 8.2pt;
  }}
  table.clean th {{
    background: var(--obsidian);
    color: #FFFFFF;
    text-align: left;
    padding: 7px 9px;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 700;
    font-size: 7.8pt;
    letter-spacing: 0.02em;
  }}
  table.clean th:first-child {{ border-radius: 8px 0 0 0; }}
  table.clean th:last-child {{ border-radius: 0 8px 0 0; }}
  table.clean td {{
    padding: 6.8px 9px;
    border-bottom: 1px solid var(--line);
    vertical-align: middle;
  }}
  table.clean tr:nth-child(even) td {{ background: #FAFBFD; }}

  /* ========================== COVER PAGE ========================== */
  .cover-bg {{
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: center;
  }}
  .cover-content {{
    position: relative;
    z-index: 2;
    height: 100%;
    padding: 15mm 15mm 13mm 15mm;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }}
  .cover-top {{
    display: flex;
    justify-content: space-between;
    align-items: center;
  }}
  .cover-logo svg {{
    height: 40px;
    width: auto;
    display: block;
  }}
  .cover-badge {{
    background: rgba(11, 18, 32, 0.72);
    border: 1px solid rgba(233, 162, 59, 0.65);
    color: #FDE68A;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 7.6pt;
    font-weight: 700;
    letter-spacing: 0.12em;
    text-transform: uppercase;
    padding: 6px 13px;
    border-radius: 999px;
  }}
  .cover-main {{
    max-width: 102mm;
    margin-top: 6mm;
  }}
  .cover-kicker {{
    display: inline-flex;
    align-items: center;
    gap: 8px;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 8.1pt;
    font-weight: 800;
    text-transform: uppercase;
    letter-spacing: 0.13em;
    color: var(--gold);
    margin-bottom: 12px;
  }}
  .cover-kicker::before {{
    content: "";
    width: 24px;
    height: 2.5px;
    background: var(--resto);
    border-radius: 2px;
  }}
  .cover-title {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 27.5pt;
    font-weight: 800;
    line-height: 1.1;
    color: #FFFFFF;
    margin-bottom: 14px;
    letter-spacing: -0.03em;
  }}
  .cover-title .accent {{ color: #FBBF24; }}
  .cover-title .resto-hl {{ color: #FF7851; }}
  .cover-desc {{
    font-size: 10pt;
    line-height: 1.56;
    color: #E2E8F0;
    margin: 0 0 18px 0;
  }}
  .cover-tags {{
    display: flex;
    flex-wrap: wrap;
    gap: 7px;
  }}
  .cover-chip {{
    background: rgba(16, 185, 129, 0.2);
    border: 1px solid rgba(52, 211, 153, 0.5);
    color: #D1FAE5;
    font-size: 7.8pt;
    font-weight: 600;
    padding: 5px 10px;
    border-radius: 8px;
  }}
  .cover-kpis {{
    display: grid;
    grid-template-columns: repeat(4, 1fr);
    gap: 10px;
    margin-bottom: 14px;
  }}
  .cover-kpi {{
    background: rgba(11, 18, 32, 0.85);
    border: 1px solid rgba(255,255,255,0.16);
    border-top: 2.5px solid var(--gold);
    border-radius: 12px;
    padding: 11px 12px;
  }}
  .cover-kpi.em {{ border-top-color: var(--emerald); }}
  .cover-kpi.or {{ border-top-color: var(--resto); }}
  .cover-kpi-val {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 16pt;
    font-weight: 800;
    color: #FFFFFF;
    line-height: 1.1;
    margin-bottom: 4px;
  }}
  .cover-kpi-lbl {{
    font-size: 7.4pt;
    color: #CBD5E1;
    line-height: 1.34;
  }}
  .cover-meta {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    border-top: 1px solid rgba(255,255,255,0.16);
    padding-top: 10px;
    font-size: 8pt;
    color: #94A3B8;
  }}
  .cover-meta strong {{ color: #FFFFFF; }}

  /* ========================== PHONE MOCKUPS ========================== */
  .phone-frame {{
    background: #0B1220;
    border-radius: 22px;
    padding: 6px;
    box-shadow: 0 12px 26px rgba(11, 18, 32, 0.22);
    border: 1.5px solid #334155;
  }}
  .phone-screen {{
    background: #0F172A;
    border-radius: 17px;
    overflow: hidden;
    color: #FFFFFF;
    position: relative;
  }}
  .phone-screen.light {{
    background: #F8FAFC;
    color: #0F172A;
  }}
  .phone-notch {{
    width: 56px;
    height: 10px;
    background: #0B1220;
    border-radius: 0 0 8px 8px;
    margin: 0 auto 5px auto;
  }}

  /* ========================== POS & RECEIPT MOCKUPS ========================== */
  .pos-shell {{
    background: #0B1220;
    border-radius: 13px;
    border: 1.5px solid #1E293B;
    color: #E2E8F0;
    overflow: hidden;
    box-shadow: 0 10px 24px rgba(11, 18, 32, 0.16);
  }}
  .pos-topbar {{
    background: #131C2E;
    padding: 7px 11px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    border-bottom: 1px solid rgba(255,255,255,0.08);
    font-size: 7.5pt;
  }}
  .receipt-paper {{
    background: #FFFFFF;
    border: 1px solid #CBD5E1;
    border-top: 4px solid var(--obsidian);
    border-radius: 4px 4px 0 0;
    padding: 11px 12px;
    font-family: 'JetBrains Mono', Consolas, monospace;
    font-size: 7.2pt;
    line-height: 1.42;
    color: #0F172A;
    box-shadow: 0 8px 18px rgba(15, 23, 42, 0.08);
    position: relative;
  }}
  .receipt-dash {{
    border-top: 1px dashed #94A3B8;
    margin: 6px 0;
  }}
  .receipt-row {{
    display: flex;
    justify-content: space-between;
    gap: 6px;
  }}

  /* ========================== STEP / FLOW ========================== */
  .step-num {{
    width: 24px;
    height: 24px;
    border-radius: 8px;
    background: var(--obsidian);
    color: #FFFFFF;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-weight: 800;
    font-size: 9pt;
    display: flex;
    align-items: center;
    justify-content: center;
    flex-shrink: 0;
  }}
  .step-num.em {{ background: var(--emerald); }}
  .step-num.or {{ background: var(--resto); }}
  .step-num.gd {{ background: var(--gold); color: var(--obsidian); }}

  /* ========================== FOOD GALLERY ========================== */
  .dish-card {{
    background: #FFFFFF;
    border: 1px solid var(--line);
    border-radius: 11px;
    overflow: hidden;
    display: flex;
    flex-direction: column;
  }}
  .dish-img-wrap {{
    position: relative;
    height: 114px;
    overflow: hidden;
    background: #0F172A;
  }}
  .dish-img-wrap img {{
    width: 100%;
    height: 100%;
    object-fit: cover;
    display: block;
  }}
  .dish-badge {{
    position: absolute;
    top: 6px;
    left: 6px;
    font-size: 6.5pt;
    font-weight: 800;
    padding: 2.5px 6.5px;
    border-radius: 999px;
    background: rgba(11, 18, 32, 0.86);
    color: #FDE68A;
    border: 1px solid rgba(251, 191, 36, 0.45);
  }}
  .dish-price {{
    position: absolute;
    bottom: 6px;
    right: 6px;
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 7.6pt;
    font-weight: 800;
    padding: 2.5px 7px;
    border-radius: 6px;
    background: var(--emerald);
    color: #FFFFFF;
  }}
  .dish-info {{
    padding: 7.5px 9px;
  }}
  .dish-name {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 8.3pt;
    font-weight: 800;
    color: var(--ink);
    line-height: 1.2;
  }}
  .dish-ar {{
    font-family: 'Cairo', sans-serif;
    font-size: 7.8pt;
    font-weight: 700;
    color: var(--resto);
    line-height: 1.25;
  }}
  .dish-desc {{
    font-size: 7.1pt;
    color: var(--muted);
    margin-top: 2.5px;
    line-height: 1.3;
  }}

  /* ========================== FEATURE CARDS (PAGE 8) ========================== */
  .wow-card {{
    background: #FFFFFF;
    border: 1px solid var(--line);
    border-top: 3px solid var(--emerald);
    border-radius: 11px;
    padding: 10px 11px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
    gap: 6px;
  }}
  .wow-card.or {{ border-top-color: var(--resto); }}
  .wow-card.gd {{ border-top-color: var(--gold); }}
  .wow-card.bl {{ border-top-color: var(--blue); }}
  .wow-head {{
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 6px;
  }}
  .wow-icon {{
    width: 26px;
    height: 26px;
    border-radius: 8px;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 11.5pt;
    background: var(--tint);
    border: 1px solid var(--line);
    flex-shrink: 0;
  }}
  .wow-title {{
    font-family: 'Plus Jakarta Sans', sans-serif;
    font-size: 8.8pt;
    font-weight: 800;
    color: var(--ink);
    line-height: 1.2;
    flex: 1;
  }}
  .wow-impact {{
    font-size: 6.8pt;
    font-weight: 800;
    padding: 2.5px 7px;
    border-radius: 999px;
    background: var(--emerald-soft);
    color: #065F46;
    white-space: nowrap;
  }}
  .wow-text {{
    font-size: 7.9pt;
    color: var(--ink-2);
    line-height: 1.42;
    margin: 0;
  }}
  .wow-proof {{
    background: var(--tint);
    border: 1px solid var(--line);
    border-radius: 7px;
    padding: 5px 8px;
    font-size: 7.2pt;
    color: var(--ink);
  }}
  .wow-proof strong {{ color: var(--emerald-deep); }}

  /* ========================== PACK CARDS (PAGE 10) ========================== */
  .pack-card {{
    background: #FFFFFF;
    border: 1.5px solid var(--line);
    border-radius: 13px;
    padding: 13px 13px;
    display: flex;
    flex-direction: column;
    justify-content: space-between;
  }}
  .pack-card.featured {{
    background: linear-gradient(180deg, #06281E 0%, #0B1220 100%);
    color: #FFFFFF;
    border: 2px solid var(--gold);
    box-shadow: 0 12px 26px rgba(6, 40, 30, 0.22);
  }}
  .pack-list {{
    list-style: none;
    padding: 0;
    margin: 9px 0;
    display: flex;
    flex-direction: column;
    gap: 6px;
    font-size: 7.9pt;
  }}
  .pack-list li {{
    display: flex;
    align-items: flex-start;
    gap: 6px;
    line-height: 1.35;
  }}
  .chk {{ color: var(--emerald); font-weight: 900; }}
  .pack-card.featured .chk {{ color: #FBBF24; }}
</style>
</head>
<body>

<!-- =========================================================================
     PAGE 1 : COUVERTURE PRESTIGE
========================================================================= -->
<div class="page page-cover">
  <img class="cover-bg" src="{hero_cover}" alt="Menu Digital QR Full-Tek Resto">

  <div class="cover-content">
    <div class="cover-top">
      <div class="cover-logo">{logo_dark_svg}</div>
      <div class="cover-badge">PROPOSITION DIGITALE PREMIUM · 2026</div>
    </div>

    <div class="cover-main">
      <div class="cover-kicker">Extension Connectée à votre Caisse POS</div>
      <h1 class="cover-title">
        Menu Digital <span class="accent">QR</span>,<br>
        Commande à Table &amp;<br>
        <span class="resto-hl">Livraison en Ligne</span>
      </h1>
      <p class="cover-desc">
        Offrez à vos clients une expérience digne des plus grandes enseignes : scannez sur table ou commandez depuis la maison, payez en ligne via <strong>Bankily, Masrvi, Sedad</strong> et transmettez instantanément la commande et le reçu de paiement directement à votre <strong>Caisse Full·Tek Resto</strong> et à votre <strong>Cuisine</strong>.
      </p>
      <div class="cover-tags">
        <span class="cover-chip">✓ 0% Commission sur vos ventes</span>
        <span class="cover-chip">✓ Bilingue FR / عربي (RTL) / EN</span>
        <span class="cover-chip">✓ Reçu de paiement vérifié en Caisse</span>
        <span class="cover-chip">✓ Livraison GPS Nouakchott</span>
      </div>
    </div>

    <div>
      <div class="cover-kpis">
        <div class="cover-kpi em">
          <div class="cover-kpi-val">+24 %</div>
          <div class="cover-kpi-lbl">Hausse moyenne du panier client grâce aux photos HD &amp; suggestions</div>
        </div>
        <div class="cover-kpi">
          <div class="cover-kpi-val">0 %</div>
          <div class="cover-kpi-lbl">Commission sur vos commandes (vs 20–30 % chez les plateformes tierces)</div>
        </div>
        <div class="cover-kpi or">
          <div class="cover-kpi-val">&lt; 3 sec</div>
          <div class="cover-kpi-lbl">Réception directe en Caisse POS, écran KDS Cuisine &amp; imprimante 80 mm</div>
        </div>
        <div class="cover-kpi em">
          <div class="cover-kpi-val">16 Wallets</div>
          <div class="cover-kpi-lbl">Bankily, Masrvi, Sedad, BIM-Bank, Click, Amanty &amp; paiement espèces</div>
        </div>
      </div>

      <div class="cover-meta">
        <div>Conçu par <strong>Full·Tek Solutions Mauritanie</strong> &nbsp;·&nbsp; Écosystème live : <strong>app.full-tek.com</strong></div>
        <div>Document commercial &amp; opérationnel · <strong>10 Pages</strong></div>
      </div>
    </div>
  </div>
</div>

<!-- =========================================================================
     PAGE 2 : VISION, PREUVES & RENTABILITÉ (ROI EN MRU)
========================================================================= -->
<div class="page">
  {page_header("01", "Vision &amp; Preuves de Rentabilité", "ROI &amp; Impact Business")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Pourquoi passer à la commande digitale intégrée dès maintenant ?</div>
      <h1 class="page-h1">Transformez chaque table et chaque foyer en un canal de vente rentable</h1>
      <p class="page-sub">
        Votre restaurant dispose déjà du socle le plus puissant du marché (<strong>Full·Tek Resto POS</strong> : Plan de salle interactif, KDS Cuisine/Café, 16 Wallets, Clôture Z anti-fraude). En y connectant le <strong>Menu QR à Table</strong> et la <strong>Commande à Domicile</strong>, vous encaissez plus vite, vous éliminez les erreurs et vous gardez <strong>100 % de vos marges</strong>.
      </p>
    </div>

    <!-- Avant / Après Table -->
    <div class="card" style="padding:10px 12px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:8px;">
        <h3 style="font-size:9.8pt; color:var(--ink);">Preuve Opérationnelle : Gestion Classique vs Full·Tek QR &amp; En Ligne</h3>
        <span class="pill pill-green">Gains mesurés en restauration</span>
      </div>
      <table class="clean">
        <thead>
          <tr>
            <th style="width:27%;">Indicateur Opérationnel</th>
            <th style="width:28%;">Fonctionnement Classique</th>
            <th style="width:31%;">Avec Full·Tek QR + Livraison</th>
            <th style="width:14%;">Gain Direct</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td><strong>Prise de commande en rush</strong></td>
            <td style="color:#64748B;">8 à 12 min d'attente serveur</td>
            <td><strong>30 secondes</strong> par scan QR sur table</td>
            <td><span class="pill pill-green">×15 plus rapide</span></td>
          </tr>
          <tr>
            <td><strong>Erreurs plats &amp; commentaires</strong></td>
            <td style="color:#64748B;">6–9 % d'erreurs orales / papier</td>
            <td><strong>&lt; 0,5 %</strong> (saisie client directe → Cuisine)</td>
            <td><span class="pill pill-green">-92 % pertes</span></td>
          </tr>
          <tr>
            <td><strong>Panier moyen par client</strong></td>
            <td style="color:#64748B;">Menu texte sans photo ni upsell</td>
            <td><strong>Photos HD + combos suggérés</strong></td>
            <td><span class="pill pill-gold">+20 à +30 %</span></td>
          </tr>
          <tr>
            <td><strong>Commandes à domicile</strong></td>
            <td style="color:#64748B;">Appels longs, adresses floues, impayés</td>
            <td><strong>Panier payé d'avance + Pin GPS exact</strong></td>
            <td><span class="pill pill-blue">0 faux appel</span></td>
          </tr>
          <tr>
            <td><strong>Contrôle des paiements mobile</strong></td>
            <td style="color:#64748B;">Captures WhatsApp mélangées</td>
            <td><strong>Reçu attaché au ticket + ID unique</strong></td>
            <td><span class="pill pill-orange">Anti-fraude</span></td>
          </tr>
          <tr>
            <td><strong>Mise à jour prix &amp; ruptures</strong></td>
            <td style="color:#64748B;">Réimpression coûteuse de menus</td>
            <td><strong>Instantanée en 1 clic</strong> depuis la caisse</td>
            <td><span class="pill pill-green">0 MRU papier</span></td>
          </tr>
        </tbody>
      </table>
    </div>

    <!-- ROI Simulation Block -->
    <div class="g-12-8">
      <div class="card-emerald" style="display:flex; flex-direction:column; justify-content:space-between;">
        <div>
          <div style="display:flex; justify-content:space-between; align-items:flex-start; margin-bottom:10px; gap:8px;">
            <div>
              <div style="font-size:7pt; font-weight:800; letter-spacing:0.1em; text-transform:uppercase; color:#FBBF24;">Simulation Financière Réaliste (Nouakchott)</div>
              <h3 style="font-size:10.8pt; color:#FFFFFF; margin-top:2px;">Projection de Croissance sur 30 Jours</h3>
            </div>
            <span class="pill pill-gold" style="flex-shrink:0;">Rentabilisé dès le 1er mois</span>
          </div>

          <div style="display:flex; flex-direction:column; gap:10px; margin-bottom:12px;">
            <div>
              <div style="display:flex; justify-content:space-between; font-size:7.8pt; margin-bottom:4px;">
                <span style="color:#CBD5E1;">Situation actuelle (60 tickets/j × 450 MRU)</span>
                <strong style="color:#FFFFFF;">810 000 MRU / mois</strong>
              </div>
              <div style="height:11px; background:rgba(255,255,255,0.14); border-radius:999px; overflow:hidden;">
                <div style="width:65%; height:100%; background:#94A3B8; border-radius:999px;"></div>
              </div>
            </div>

            <div>
              <div style="display:flex; justify-content:space-between; font-size:7.8pt; margin-bottom:4px;">
                <span style="color:#A7F3D0;">+ Effet Menu Visuel QR (+18 % panier sur place)</span>
                <strong style="color:#34D399;">+145 800 MRU / mois</strong>
              </div>
              <div style="height:11px; background:rgba(255,255,255,0.14); border-radius:999px; overflow:hidden;">
                <div style="width:78%; height:100%; background:linear-gradient(90deg, #10B981, #34D399); border-radius:999px;"></div>
              </div>
            </div>

            <div>
              <div style="display:flex; justify-content:space-between; font-size:7.8pt; margin-bottom:4px;">
                <span style="color:#FDE68A;">+ Canal Livraison Directe (15 cmd/j × 600 MRU)</span>
                <strong style="color:#FBBF24;">+270 000 MRU / mois</strong>
              </div>
              <div style="height:11px; background:rgba(255,255,255,0.14); border-radius:999px; overflow:hidden;">
                <div style="width:100%; height:100%; background:linear-gradient(90deg, #E4572E, #F59E0B); border-radius:999px;"></div>
              </div>
            </div>
          </div>
        </div>

        <div style="background:rgba(255,255,255,0.08); border:1px solid rgba(251,191,36,0.38); border-radius:10px; padding:10px 12px; display:flex; justify-content:space-between; align-items:center;">
          <div>
            <div style="font-size:7.4pt; color:#A7F3D0;">Chiffre d'affaires additionnel estimé</div>
            <div style="font-size:13.5pt; font-weight:800; color:#FBBF24; font-family:'Plus Jakarta Sans',sans-serif;">+415 800 MRU / mois</div>
          </div>
          <div style="text-align:right;">
            <div style="font-size:7.4pt; color:#CBD5E1;">Commissions économisées</div>
            <div style="font-size:11pt; font-weight:800; color:#34D399; font-family:'Plus Jakarta Sans',sans-serif;">0 % à vie</div>
          </div>
        </div>
      </div>

      <!-- Proof of Live Platform -->
      <div class="card-warm" style="display:flex; flex-direction:column; justify-content:space-between;">
        <div>
          <div class="eyebrow" style="margin-bottom:4px;">Preuve Technique Déjà En Production</div>
          <h3 style="font-size:10pt; color:var(--ink); margin-bottom:6px;">Un système éprouvé, pas une promesse</h3>
          <p style="font-size:8pt; color:var(--ink-2); margin:0 0 9px 0;">
            Contrairement aux agences qui livrent un simple menu PDF non connecté, votre Menu QR et votre Livraison se branchent nativement sur votre <strong>Full·Tek Resto POS</strong> déjà actif :
          </p>
          <div style="display:flex; flex-direction:column; gap:6px; font-size:7.9pt;">
            <div style="display:flex; gap:6px;"><span style="color:var(--emerald); font-weight:900;">●</span><span><strong>Caisse POS Web &amp; Tactile</strong> live sur <span class="mono">app.full-tek.com</span></span></div>
            <div style="display:flex; gap:6px;"><span style="color:var(--emerald); font-weight:900;">●</span><span><strong>Plan de salle visuel</strong> multi-zones avec drag &amp; drop</span></div>
            <div style="display:flex; gap:6px;"><span style="color:var(--emerald); font-weight:900;">●</span><span><strong>Écran Cuisine (KDS)</strong> &amp; commentaires séparés Cuisine / Café</span></div>
            <div style="display:flex; gap:6px;"><span style="color:var(--emerald); font-weight:900;">●</span><span><strong>16 Wallets mauritaniens</strong> + Clôture X/Z + Imprimante 80 mm</span></div>
          </div>
        </div>
        <div style="background:#FFFFFF; border:1px solid #FCD9BD; border-radius:8px; padding:8px 10px; margin-top:10px; font-size:7.7pt;">
          <strong style="color:var(--resto);">Résultat garanti :</strong> Zéro ressaisie manuelle par le caissier. Un seul catalogue, un seul stock, une seule comptabilité.
        </div>
      </div>
    </div>

    <!-- Bottom Executive Quote -->
    <div class="card-tint" style="display:flex; align-items:center; justify-content:space-between; gap:14px; padding:10px 14px;">
      <div style="font-size:8.6pt; color:var(--ink); font-style:italic;" class="serif">
        « Les restaurants leaders ne perdent plus de clients à cause de l'attente au comptoir : ils permettent au client de scanner, commander et payer en 30 secondes — sur place comme depuis son salon. »
      </div>
      <div style="flex-shrink:0; text-align:right;">
        <span class="pill pill-dark">Architecture 100 % Unifiée</span>
      </div>
    </div>
  </div>

  {page_footer(2)}
</div>

<!-- =========================================================================
     PAGE 3 : EXPÉRIENCE 1 — MENU DIGITAL QR & COMMANDE À TABLE
========================================================================= -->
<div class="page">
  {page_header("02", "Menu Digital QR &amp; Commande à Table", "Expérience Sur Place")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Module 1 · Digitalisation de la Salle &amp; des Salons VIP</div>
      <h1 class="page-h1">Le client scanne, choisit, commande et paie directement depuis sa table</h1>
      <p class="page-sub">
        Aucune application à télécharger : un simple scan avec la caméra iPhone ou Android ouvre instantanément votre carte interactive haute définition, déjà liée au <strong>numéro exact de la table</strong>.
      </p>
    </div>

    <!-- Top Visual Spread: Real Lifestyle Photo + Crisp Interactive Phone Mockup -->
    <div class="g-12-8" style="align-items:stretch;">
      <div style="position:relative; border-radius:13px; overflow:hidden; border:1px solid var(--line); min-height:298px; display:flex; flex-direction:column;">
        <img src="{qr_lifestyle}" alt="Client scannant le menu QR à table" style="width:100%; height:100%; object-fit:cover; display:block; flex:1;">
        <div style="position:absolute; left:0; right:0; bottom:0; padding:13px 14px; color:#FFFFFF;">
          <div style="display:flex; justify-content:space-between; align-items:flex-end; gap:10px;">
            <div>
              <span class="pill pill-gold" style="margin-bottom:5px;">Chevalet QR Table Gravé</span>
              <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:10.2pt; font-weight:800; line-height:1.2;">Une expérience fluide, élégante et instantanée</div>
              <div style="font-size:7.7pt; color:#CBD5E1; margin-top:3px;">Chaque table (Salle, Terrasse, Roof Top, Khaima VIP) possède son propre QR unique relié à votre Plan de Salle.</div>
            </div>
            <div style="background:#FFFFFF; padding:4px; border-radius:8px; flex-shrink:0;">{qr_svg_mini}</div>
          </div>
        </div>
      </div>

      <!-- Crisp Vector/HTML iPhone 16 Pro Digital Menu Mockup -->
      <div class="phone-frame" style="display:flex; flex-direction:column;">
        <div class="phone-screen" style="flex:1; padding:0 10px 10px 10px; display:flex; flex-direction:column; justify-content:space-between;">
          <div>
            <div class="phone-notch"></div>
            <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:7px;">
              <div>
                <div style="font-size:6.5pt; color:#34D399; font-weight:800; letter-spacing:0.06em;">● TABLE 07 · TERRASSE</div>
                <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:9.6pt; font-weight:800; color:#FFFFFF;">Menu Digital Resto</div>
              </div>
              <div style="display:flex; gap:3px;">
                <span style="background:#10B981; color:#06281E; font-size:6.3pt; font-weight:800; padding:2px 6px; border-radius:4px;">FR</span>
                <span class="ar" style="background:rgba(255,255,255,0.12); color:#CBD5E1; font-size:6.5pt; font-weight:700; padding:2px 6px; border-radius:4px;">عربي</span>
              </div>
            </div>
            <div style="display:flex; gap:4px; margin-bottom:8px;">
              <span style="background:#E4572E; color:#FFF; font-size:6.4pt; font-weight:700; padding:3px 7px; border-radius:999px;">🔥 Grillades</span>
              <span style="background:#1E293B; color:#94A3B8; font-size:6.4pt; font-weight:600; padding:3px 7px; border-radius:999px;">Plats</span>
              <span style="background:#1E293B; color:#94A3B8; font-size:6.4pt; font-weight:600; padding:3px 7px; border-radius:999px;">Boissons</span>
              <span style="background:#1E293B; color:#94A3B8; font-size:6.4pt; font-weight:600; padding:3px 7px; border-radius:999px;">Desserts</span>
            </div>
            <div style="display:flex; flex-direction:column; gap:6px;">
              <div style="display:flex; gap:7px; background:#162033; border:1px solid rgba(255,255,255,0.08); border-radius:9px; padding:5.5px; align-items:center;">
                <img src="{img_mix_grill}" style="width:43px; height:43px; border-radius:7px; object-fit:cover; flex-shrink:0;">
                <div style="flex:1; min-width:0;">
                  <div style="font-size:7.6pt; font-weight:800; color:#FFF;">Mix Grill Royal</div>
                  <div class="ar" style="font-size:6.9pt; color:#FBBF24;">مشويات مشكلة ملكية</div>
                  <div style="font-size:6.4pt; color:#94A3B8;">Note : Bien cuit, sans piment</div>
                </div>
                <div style="text-align:right;">
                  <div style="font-size:7.6pt; font-weight:800; color:#34D399;">950 MRU</div>
                  <span style="background:#10B981; color:#06281E; font-size:6.5pt; font-weight:900; padding:1px 6px; border-radius:5px;">× 1</span>
                </div>
              </div>

              <div style="display:flex; gap:7px; background:#162033; border:1px solid rgba(255,255,255,0.08); border-radius:9px; padding:5.5px; align-items:center;">
                <img src="{img_chawarma}" style="width:43px; height:43px; border-radius:7px; object-fit:cover; flex-shrink:0;">
                <div style="flex:1; min-width:0;">
                  <div style="font-size:7.6pt; font-weight:800; color:#FFF;">Chawarma Poulet</div>
                  <div class="ar" style="font-size:6.9pt; color:#FBBF24;">شاورما دجاج خاصة</div>
                  <div style="font-size:6.4pt; color:#94A3B8;">+ Sauce ail à part</div>
                </div>
                <div style="text-align:right;">
                  <div style="font-size:7.6pt; font-weight:800; color:#34D399;">350 MRU</div>
                  <span style="background:#10B981; color:#06281E; font-size:6.5pt; font-weight:900; padding:1px 6px; border-radius:5px;">× 1</span>
                </div>
              </div>

              <div style="display:flex; gap:7px; background:#162033; border:1px solid rgba(255,255,255,0.08); border-radius:9px; padding:5.5px; align-items:center;">
                <img src="{img_bissap}" style="width:43px; height:43px; border-radius:7px; object-fit:cover; flex-shrink:0;">
                <div style="flex:1; min-width:0;">
                  <div style="font-size:7.6pt; font-weight:800; color:#FFF;">Jus de Bissap Frais</div>
                  <div class="ar" style="font-size:6.9pt; color:#FBBF24;">عصير كركديه طازج</div>
                  <div style="font-size:6.4pt; color:#94A3B8;">Sans glaçons · Menthe</div>
                </div>
                <div style="text-align:right;">
                  <div style="font-size:7.6pt; font-weight:800; color:#34D399;">150 MRU</div>
                  <span style="background:#10B981; color:#06281E; font-size:6.5pt; font-weight:900; padding:1px 6px; border-radius:5px;">× 1</span>
                </div>
              </div>

              <div style="display:flex; gap:7px; background:#162033; border:1px solid rgba(255,255,255,0.08); border-radius:9px; padding:5.5px; align-items:center;">
                <img src="{img_atay}" style="width:43px; height:43px; border-radius:7px; object-fit:cover; flex-shrink:0;">
                <div style="flex:1; min-width:0;">
                  <div style="font-size:7.6pt; font-weight:800; color:#FFF;">Atay à la Menthe</div>
                  <div class="ar" style="font-size:6.9pt; color:#FBBF24;">أتاي موريتاني بالنعناع</div>
                  <div style="font-size:6.4pt; color:#94A3B8;">☕ Bar · Peu sucré</div>
                </div>
                <div style="text-align:right;">
                  <div style="font-size:7.6pt; font-weight:800; color:#34D399;">150 MRU</div>
                  <span style="background:rgba(255,255,255,0.12); color:#FFF; font-size:6.5pt; font-weight:800; padding:1px 6px; border-radius:5px;">+ Ajouter</span>
                </div>
              </div>
            </div>
          </div>

          <div style="margin-top:8px;">
            <div style="display:flex; justify-content:space-between; font-size:6.7pt; color:#94A3B8; margin-bottom:4px;">
              <span>Paiement : <strong style="color:#FBBF24;">Bankily / Masrvi / Sedad</strong></span>
              <span>3 articles</span>
            </div>
            <div style="background:linear-gradient(90deg, #10B981, #059669); color:#FFFFFF; text-align:center; padding:8px; border-radius:9px; font-family:'Plus Jakarta Sans',sans-serif; font-size:8.2pt; font-weight:800;">
              ✓ Commander &amp; Payer · 1 450 MRU
            </div>
          </div>
        </div>
      </div>
    </div>

    <!-- 4-Step Client Journey -->
    <div class="g4">
      <div class="card-tint" style="padding:11px 11px;">
        <div style="display:flex; align-items:center; gap:7px; margin-bottom:6px;">
          <div class="step-num">1</div>
          <h4 style="font-size:8.6pt; color:var(--ink);">Scan Instantané</h4>
        </div>
        <p style="margin:0; font-size:7.7pt; color:var(--ink-2);">
          Le client scanne le QR posé sur sa table. La page web s'ouvre en <strong>1 seconde</strong>, sans téléchargement ni inscription obligatoire.
        </p>
      </div>
      <div class="card-tint" style="padding:11px 11px;">
        <div style="display:flex; align-items:center; gap:7px; margin-bottom:6px;">
          <div class="step-num or">2</div>
          <h4 style="font-size:8.6pt; color:var(--ink);">Choix &amp; Notes</h4>
        </div>
        <p style="margin:0; font-size:7.7pt; color:var(--ink-2);">
          Photos HD, langue <strong>FR / عربي / EN</strong>, choix de cuisson, suppléments et commentaires (<em>sans piment, café peu sucré</em>).
        </p>
      </div>
      <div class="card-tint" style="padding:11px 11px;">
        <div style="display:flex; align-items:center; gap:7px; margin-bottom:6px;">
          <div class="step-num em">3</div>
          <h4 style="font-size:8.6pt; color:var(--ink);">Paiement en Ligne</h4>
        </div>
        <p style="margin:0; font-size:7.7pt; color:var(--ink-2);">
          Règlement direct via <strong>Bankily, Masrvi, Sedad, Click, BIM-Bank</strong> avec envoi du reçu/ID, ou option <em>« Payer au comptoir »</em>.
        </p>
      </div>
      <div class="card-tint" style="padding:11px 11px;">
        <div style="display:flex; align-items:center; gap:7px; margin-bottom:6px;">
          <div class="step-num gd">4</div>
          <h4 style="font-size:8.6pt; color:var(--ink);">Service Express</h4>
        </div>
        <p style="margin:0; font-size:7.7pt; color:var(--ink-2);">
          La commande tombe directement sur la <strong>Caisse POS</strong> avec le reçu joint et part en <strong>Cuisine KDS</strong> dès validation.
        </p>
      </div>
    </div>

    <!-- Bottom Advantage Strip + Speed Proof -->
    <div class="card-dark" style="display:grid; grid-template-columns:1fr 1fr 1fr; gap:13px; padding:12px 15px;">
      <div>
        <div style="font-size:7.3pt; color:#FBBF24; font-weight:800; text-transform:uppercase;">Synchronisation Stock 86</div>
        <div style="font-size:7.9pt; color:#E2E8F0; margin-top:3px;">Un plat marqué <strong>Épuisé</strong> en caisse est masqué du Menu QR dans la seconde — zéro déception client et zéro retour cuisine.</div>
      </div>
      <div style="border-left:1px solid rgba(255,255,255,0.12); padding-left:13px;">
        <div style="font-size:7.3pt; color:#34D399; font-weight:800; text-transform:uppercase;">Re-Commande en 2 Clics</div>
        <div style="font-size:7.9pt; color:#E2E8F0; margin-top:3px;">Un client souhaite un second café, de l'eau ou un dessert ? Il commande sans attendre le serveur (<strong>+30 % de ventes additionnelles</strong>).</div>
      </div>
      <div style="border-left:1px solid rgba(255,255,255,0.12); padding-left:13px;">
        <div style="font-size:7.3pt; color:#FF7851; font-weight:800; text-transform:uppercase;">Salons VIP &amp; Khaima</div>
        <div style="font-size:7.9pt; color:#E2E8F0; margin-top:3px;">Intimité totale pour les familles et groupes VIP : commande discrète depuis le salon + bouton <em>Appeler serveur</em> intégré.</div>
      </div>
    </div>

    <div class="card-warm" style="display:flex; justify-content:space-between; align-items:center; padding:9px 13px;">
      <div style="font-size:8pt; color:var(--ink);">
        <strong>Flexibilité totale :</strong> Vous décidez à tout moment par zone si le paiement en ligne est <strong>obligatoire avant préparation</strong> ou <strong>au choix (En ligne / Au comptoir)</strong>.
      </div>
      <span class="pill pill-orange" style="flex-shrink:0;">100 % Paramétrable</span>
    </div>
  </div>

  {page_footer(3)}
</div>

<!-- =========================================================================
     PAGE 4 : PREUVE OPÉRATIONNELLE — REÇU DE PAIEMENT & COMMANDE EN CAISSE
========================================================================= -->
<div class="page">
  {page_header("03", "Réception Caisse POS &amp; Preuve de Paiement", "Sécurité &amp; Traçabilité")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Cœur du Système · Contrôle Caissier &amp; Anti-Fraude</div>
      <h1 class="page-h1">Le caissier reçoit la commande ET la preuve de paiement en temps réel</h1>
      <p class="page-sub">
        Dès qu'un client valide et règle sa commande (sur table ou à domicile), une alerte sonore et visuelle apparaît sur votre écran <strong>Full·Tek Resto POS</strong> avec le détail complet des plats et le reçu de paiement attaché.
      </p>
    </div>

    <!-- 4-Step Real-time Pipeline -->
    <div style="display:grid; grid-template-columns:1fr auto 1fr auto 1fr auto 1fr; align-items:center; gap:6px; background:var(--tint); border:1px solid var(--line); border-radius:11px; padding:10px 12px;">
      <div style="text-align:center;">
        <div style="font-size:13pt;">📱</div>
        <div style="font-size:7.8pt; font-weight:800; color:var(--ink);">1. Client paie</div>
        <div style="font-size:7pt; color:var(--muted);">Bankily / Masrvi + reçu</div>
      </div>
      <div style="font-weight:900; color:var(--resto); font-size:12pt;">➜</div>
      <div style="text-align:center;">
        <div style="font-size:13pt;">☁️</div>
        <div style="font-size:7.8pt; font-weight:800; color:var(--ink);">2. Vérification API</div>
        <div style="font-size:7pt; color:var(--muted);">Anti-doublon ID (&lt;1 s)</div>
      </div>
      <div style="font-weight:900; color:var(--resto); font-size:12pt;">➜</div>
      <div style="text-align:center;">
        <div style="font-size:13pt;">🖥️</div>
        <div style="font-size:7.8pt; font-weight:800; color:var(--ink);">3. Alerte Caissier</div>
        <div style="font-size:7pt; color:var(--muted);">Popup + aperçu reçu</div>
      </div>
      <div style="font-weight:900; color:var(--resto); font-size:12pt;">➜</div>
      <div style="text-align:center;">
        <div style="font-size:13pt;">🍳</div>
        <div style="font-size:7.8pt; font-weight:800; color:var(--ink);">4. Cuisine &amp; 80 mm</div>
        <div style="font-size:7pt; color:var(--muted);">KDS + Ticket + Clôture Z</div>
      </div>
    </div>

    <!-- SIDE-BY-SIDE PROOF MOCKUPS: POS CASHIER POPUP + 80MM THERMAL TICKET -->
    <div class="g-12-8" style="align-items:stretch;">
      <div class="pos-shell" style="display:flex; flex-direction:column; justify-content:space-between;">
        <div>
          <div class="pos-topbar">
            <div style="display:flex; align-items:center; gap:7px;">
              <span style="width:8px; height:8px; border-radius:50%; background:#10B981; display:inline-block;"></span>
              <strong style="color:#FFFFFF;">Full·Tek POS · Écran Caissier</strong>
            </div>
            <span style="background:#E4572E; color:#FFFFFF; font-weight:800; font-size:6.9pt; padding:2.5px 8px; border-radius:999px;">🔔 NOUVELLE COMMANDE QR</span>
          </div>

          <div style="padding:12px 13px;">
            <div style="display:flex; justify-content:space-between; align-items:flex-start; margin-bottom:9px;">
              <div>
                <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:11pt; font-weight:800; color:#FFFFFF;">Commande #QR-042 · Table 07</div>
                <div style="font-size:7.4pt; color:#94A3B8; margin-top:1px;">Zone : Terrasse &nbsp;·&nbsp; Reçue à 20:14:08 &nbsp;·&nbsp; Client : Ahmed O.</div>
              </div>
              <span style="background:rgba(16,185,129,0.2); border:1px solid #10B981; color:#34D399; font-size:7.2pt; font-weight:800; padding:3.5px 9px; border-radius:6px;">✓ PAYÉ EN LIGNE</span>
            </div>

            <div style="background:#131C2E; border:1px solid rgba(255,255,255,0.08); border-radius:9px; padding:9px 10px; margin-bottom:10px; font-size:7.7pt;">
              <div style="display:flex; justify-content:space-between; padding-bottom:5px; border-bottom:1px solid rgba(255,255,255,0.06);">
                <span><strong>1× Mix Grill Royal</strong> <em style="color:#FBBF24;">(Bien cuit, sans piment)</em></span>
                <strong>950 MRU</strong>
              </div>
              <div style="display:flex; justify-content:space-between; padding:5px 0; border-bottom:1px solid rgba(255,255,255,0.06);">
                <span><strong>1× Chawarma Poulet</strong> <em style="color:#FBBF24;">(Sauce ail à part)</em></span>
                <strong>350 MRU</strong>
              </div>
              <div style="display:flex; justify-content:space-between; padding-top:5px;">
                <span><strong>1× Jus de Bissap Frais</strong> <em style="color:#38BDF8;">(☕ Bar · Sans glaçons)</em></span>
                <strong>150 MRU</strong>
              </div>
            </div>

            <div style="background:#0B2D25; border:1px solid #10B981; border-radius:10px; padding:10px 11px; margin-bottom:10px;">
              <div style="display:flex; justify-content:space-between; align-items:center; gap:10px;">
                <div style="flex:1;">
                  <div style="font-size:6.9pt; font-weight:800; color:#34D399; text-transform:uppercase; letter-spacing:0.06em;">Reçu de Paiement Reçu · Bankily</div>
                  <div class="mono" style="font-size:9pt; font-weight:700; color:#FFFFFF; margin-top:2px;">TX #BK-904821 · 1 450 MRU</div>
                  <div style="font-size:7.1pt; color:#CBD5E1; margin-top:3px;">Émetteur : +222 46 •• •• 82 · ID unique vérifié (0 doublon)</div>
                </div>
                <div style="background:#FFFFFF; color:#0B1220; border-radius:8px; padding:6px 8px; text-align:center; min-width:78px;">
                  <div style="font-size:6.3pt; font-weight:800; color:#059669;">REÇU JOINT</div>
                  <div class="mono" style="font-size:6.9pt; font-weight:700;">1 450 MRU</div>
                  <div style="font-size:6.2pt; background:#0F172A; color:#FFF; border-radius:4px; padding:2px 5px; margin-top:3px;">🔍 Agrandir</div>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div style="padding:0 13px 12px 13px; display:grid; grid-template-columns:1.3fr 1fr; gap:8px;">
          <div style="background:#10B981; color:#06281E; text-align:center; padding:8px; border-radius:8px; font-family:'Plus Jakarta Sans',sans-serif; font-size:8pt; font-weight:800;">
            ✓ Valider &amp; Lancer Cuisine
          </div>
          <div style="background:#1E293B; border:1px solid #334155; color:#FFFFFF; text-align:center; padding:8px; border-radius:8px; font-family:'Plus Jakarta Sans',sans-serif; font-size:7.8pt; font-weight:700;">
            🖨️ Imprimer Reçu 80mm
          </div>
        </div>
      </div>

      <!-- Right: Authentic 80mm Thermal Receipt Proof -->
      <div class="receipt-paper" style="display:flex; flex-direction:column; justify-content:space-between;">
        <div>
          <div style="text-align:center;">
            <div style="font-weight:800; font-size:9.8pt; letter-spacing:0.05em;">FULL·TEK RESTO</div>
            <div style="font-size:6.8pt; color:#475569;">Nouakchott · Tevragh-Zeina · +222 XX XX XX</div>
            <div style="margin-top:4px; background:#0B1220; color:#FFFFFF; font-weight:700; font-size:6.9pt; padding:2.5px 7px; display:inline-block;">REÇU PAIEMENT &amp; COMMANDE QR</div>
          </div>
          <div class="receipt-dash"></div>
          <div class="receipt-row"><span>Ticket   : <strong>#QR-042</strong></span><span>20:14</span></div>
          <div class="receipt-row"><span>Table    : <strong>T07 (Terrasse)</strong></span><span>QR Table</span></div>
          <div class="receipt-row"><span>Caissier : <strong>Karim</strong></span><span>Vérifié ✓</span></div>
          <div class="receipt-dash"></div>
          <div class="receipt-row"><strong>1x Mix Grill Royal</strong><strong>950</strong></div>
          <div style="font-size:6.6pt; color:#B45309; padding-left:6px;">&gt; NOTE: Bien cuit, sans piment</div>
          <div class="receipt-row" style="margin-top:3px;"><strong>1x Chawarma Poulet</strong><strong>350</strong></div>
          <div style="font-size:6.6pt; color:#B45309; padding-left:6px;">&gt; NOTE: Sauce ail à part</div>
          <div class="receipt-row" style="margin-top:3px;"><strong>1x Jus de Bissap Frais</strong><strong>150</strong></div>
          <div style="font-size:6.6pt; color:#1E40AF; padding-left:6px;">&gt; BAR: Sans glaçons</div>
          <div class="receipt-dash"></div>
          <div class="receipt-row" style="font-size:8.8pt; font-weight:800;">
            <span>TOTAL PAYÉ</span><span>1 450 MRU</span>
          </div>
          <div class="receipt-dash"></div>
          <div style="background:#ECFDF5; border:1px solid #6EE7B7; border-radius:5px; padding:5px 7px; font-size:6.8pt;">
            <div style="font-weight:800; color:#065F46;">✓ PAIEMENT CONFIRMÉ EN LIGNE</div>
            <div>Mode : <strong>BANKILY</strong> · Réf : <strong>#BK-904821</strong></div>
            <div>Intégré automatiquement en Clôture Z</div>
          </div>
        </div>
        <div style="text-align:center; margin-top:8px; padding-top:6px; border-top:1px dashed #94A3B8; font-size:6.7pt; color:#64748B;">
          Merci de votre visite ! · شكراً لزيارتكم<br>
          <strong>Propulsé par Full·Tek Resto</strong>
        </div>
      </div>
    </div>

    <!-- Anti-Fraud & Accounting Guarantee -->
    <div class="g2">
      <div class="card-warm" style="padding:11px 12px;">
        <div style="display:flex; align-items:center; gap:6px; margin-bottom:5px;">
          <span class="pill pill-orange">Sécurité Anti-Fraude</span>
          <h4 style="font-size:8.8pt; color:var(--ink);">Protection 100 % contre les faux reçus</h4>
        </div>
        <p style="margin:0; font-size:7.9pt; color:var(--ink-2);">
          <strong>1. Contrôle anti-doublon :</strong> Chaque numéro de transaction est vérifié automatiquement — impossible d'utiliser deux fois le même reçu.<br>
          <strong>2. Validation caissier en 1 clic :</strong> Le caissier compare la capture/ID reçue avec sa notification SMS marchande avant d'appuyer sur <em>Valider</em> (compatible API automatique Bankily/Masrvi/Sedad).
        </p>
      </div>
      <div class="card" style="padding:11px 12px; border-left:3.5px solid var(--emerald);">
        <div style="display:flex; align-items:center; gap:6px; margin-bottom:5px;">
          <span class="pill pill-green">Comptabilité Automatique</span>
          <h4 style="font-size:8.8pt; color:var(--ink);">Tout remonte dans le Rapport X &amp; Clôture Z</h4>
        </div>
        <p style="margin:0; font-size:7.9pt; color:var(--ink-2);">
          En fin de journée, votre <strong>Clôture Z</strong> sépare automatiquement les ventes <strong>Sur place (QR)</strong>, <strong>Livraison en ligne</strong> et <strong>Comptoir</strong>, ventilées par mode de règlement (Espèces, Bankily, Masrvi, Sedad, Click…) avec l'archive complète de chaque reçu vérifié.
        </p>
      </div>
    </div>

    <!-- 3-Column Financial Audit Proofs -->
    <div class="g3">
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:7.2pt; font-weight:800; color:var(--emerald-deep); text-transform:uppercase;">📁 Archivage Reçus 12 Mois</div>
        <div style="font-size:7.5pt; color:var(--ink-2); margin-top:3px;">Chaque preuve de paiement Bankily / Masrvi reste consultable dans l'historique du ticket en cas de contrôle.</div>
      </div>
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:7.2pt; font-weight:800; color:var(--resto); text-transform:uppercase;">🔐 Anti-Annulation Manager</div>
        <div style="font-size:7.5pt; color:var(--ink-2); margin-top:3px;">Aucune commande payée ne peut être supprimée sans code <strong>PIN Propriétaire</strong> et motif obligatoire tracé.</div>
      </div>
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:7.2pt; font-weight:800; color:var(--blue); text-transform:uppercase;">📊 Zéro Écart de Caisse</div>
        <div style="font-size:7.5pt; color:var(--ink-2); margin-top:3px;">Le caissier n'a plus à recopier les montants à la main : la réconciliation Wallet / Cash est 100 % automatique.</div>
      </div>
    </div>
  </div>

  {page_footer(4)}
</div>

<!-- =========================================================================
     PAGE 5 : EXPÉRIENCE 2 — COMMANDE À DOMICILE & LIVRAISON GPS
========================================================================= -->
<div class="page">
  {page_header("04", "Commande en Ligne à Domicile &amp; Livraison", "Vente Directe 0 % Commission")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Module 2 · Votre Boutique de Commande &amp; Livraison 24h/24</div>
      <h1 class="page-h1">Vos clients commandent depuis chez eux, paient en ligne et reçoivent leur repas</h1>
      <p class="page-sub">
        Fini les appels téléphoniques interminables, les erreurs d'adresse et les commandes annulées à la porte : vos clients commandent via votre lien officiel, partagent leur <strong>position GPS exacte</strong> et paient en ligne avant départ cuisine.
      </p>
    </div>

    <div class="g-12-8" style="align-items:stretch;">
      <!-- LEFT: TWO ULTRA-CRISP PHONE MOCKUPS SIDE BY SIDE -->
      <div class="g2" style="gap:9px;">
        <!-- Phone 1: Delivery Address, GPS Pin & Payment Choice -->
        <div class="phone-frame" style="display:flex; flex-direction:column;">
          <div class="phone-screen light" style="flex:1; padding:0 8px 9px 8px; display:flex; flex-direction:column; justify-content:space-between;">
            <div>
              <div class="phone-notch"></div>
              <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:5px;">
                <strong style="font-size:7.8pt; color:var(--ink);">🛵 Livraison Maison</strong>
                <span class="pill pill-green" style="font-size:6pt;">Ouvert · 25 min</span>
              </div>

              <!-- Vector GPS Map Mockup -->
              <div style="position:relative; height:98px; border-radius:10px; overflow:hidden; border:1px solid #CBD5E1; margin-bottom:6px; background:#E2E8F0;">
                <svg viewBox="0 0 220 110" width="100%" height="100%" xmlns="http://www.w3.org/2000/svg">
                  <rect width="220" height="110" fill="#EEF4F8"/>
                  <rect x="12" y="10" width="46" height="32" rx="4" fill="#DCE7EE"/>
                  <rect x="74" y="10" width="58" height="28" rx="4" fill="#DCE7EE"/>
                  <rect x="148" y="10" width="60" height="36" rx="4" fill="#D5E8DC"/>
                  <rect x="12" y="56" width="54" height="42" rx="4" fill="#DCE7EE"/>
                  <rect x="82" y="52" width="52" height="46" rx="4" fill="#DCE7EE"/>
                  <rect x="150" y="60" width="58" height="38" rx="4" fill="#DCE7EE"/>
                  <path d="M0 46 H220 M66 0 V110 M140 0 V110" stroke="#FFFFFF" stroke-width="6"/>
                  <path d="M44 26 L66 26 L66 46 L140 46 L140 76 L176 76" fill="none" stroke="#10B981" stroke-width="3.2" stroke-dasharray="5 3" stroke-linecap="round"/>
                  <circle cx="44" cy="26" r="9" fill="#0B1220"/>
                  <text x="44" y="29" text-anchor="middle" fill="#FBBF24" font-size="8" font-weight="800">R</text>
                  <circle cx="176" cy="76" r="10" fill="#E4572E"/>
                  <circle cx="176" cy="76" r="15" fill="#E4572E" fill-opacity="0.22"/>
                  <text x="176" y="79" text-anchor="middle" fill="#FFFFFF" font-size="8" font-weight="800">★</text>
                  <rect x="84" y="8" width="96" height="14" rx="7" fill="#0B1220" fill-opacity="0.88"/>
                  <text x="132" y="17.5" text-anchor="middle" fill="#FFFFFF" font-size="6.4" font-family="Inter,sans-serif" font-weight="700">Tevragh-Zeina · 2,4 km</text>
                </svg>
              </div>

              <!-- Zone & Address Inputs -->
              <div style="background:#FFFFFF; border:1px solid #E2E8F0; border-radius:8px; padding:5.5px 7px; margin-bottom:5px; font-size:6.8pt;">
                <div style="color:#64748B; font-size:5.9pt; font-weight:700;">QUARTIER &amp; POSITION GPS</div>
                <div style="font-weight:800; color:#0F172A; margin-top:1px;">📍 Tevragh-Zeina — Ilot K, Villa 42</div>
                <div style="color:#10B981; font-weight:700; margin-top:2px;">✓ Coordonnées GPS verrouillées</div>
              </div>

              <!-- Free delivery progress -->
              <div style="background:#ECFDF5; border:1px solid #A7F3D0; border-radius:7px; padding:5px 7px; margin-bottom:5px;">
                <div style="display:flex; justify-content:space-between; font-size:6.3pt; font-weight:800; color:#065F46;">
                  <span>🎉 Livraison GRATUITE débloquée !</span>
                  <span>0 MRU</span>
                </div>
                <div style="height:4px; background:#D1FAE5; border-radius:99px; margin-top:3px;">
                  <div style="width:100%; height:100%; background:#10B981; border-radius:99px;"></div>
                </div>
              </div>

              <!-- Mini Order Summary + Wallet Picker -->
              <div style="background:#FFFFFF; border:1px solid #E2E8F0; border-radius:8px; padding:5.5px 7px; margin-bottom:6px; font-size:6.5pt;">
                <div style="display:flex; justify-content:space-between;"><span>1× Mix Grill + 2× Chawarma</span><strong>1 650 MRU</strong></div>
                <div style="display:flex; justify-content:space-between; color:#64748B;"><span>2× Jus de Bissap Frais</span><strong>200 MRU</strong></div>
                <div style="display:flex; gap:3px; margin-top:5px;">
                  <span style="flex:1; text-align:center; background:#06281E; color:#34D399; font-weight:800; padding:2.5px 3px; border-radius:5px;">Bankily ✓</span>
                  <span style="flex:1; text-align:center; background:#F1F5F9; color:#334155; font-weight:700; padding:2.5px 3px; border-radius:5px;">Masrvi</span>
                  <span style="flex:1; text-align:center; background:#F1F5F9; color:#334155; font-weight:700; padding:2.5px 3px; border-radius:5px;">Sedad</span>
                </div>
              </div>
            </div>

            <div style="background:#0B1220; color:#FFFFFF; text-align:center; padding:7px; border-radius:8px; font-size:7.3pt; font-weight:800;">
              ✓ Payer &amp; Commander · 1 850 MRU
            </div>
          </div>
        </div>

        <!-- Phone 2: Live Delivery Tracking -->
        <div class="phone-frame" style="display:flex; flex-direction:column;">
          <div class="phone-screen" style="flex:1; padding:0 8px 9px 8px; display:flex; flex-direction:column; justify-content:space-between;">
            <div>
              <div class="phone-notch"></div>
              <div style="text-align:center; margin-bottom:8px;">
                <span style="background:rgba(16,185,129,0.2); color:#34D399; font-size:6.3pt; font-weight:800; padding:2.5px 8px; border-radius:999px;">COMMANDE #LIV-108</span>
                <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:9.2pt; font-weight:800; margin-top:4px;">Livreur en route !</div>
                <div style="font-size:6.8pt; color:#94A3B8;">Arrivée estimée : <strong style="color:#FBBF24;">dans 8 minutes</strong></div>
              </div>

              <!-- Stepper Timeline -->
              <div style="background:#162033; border:1px solid rgba(255,255,255,0.08); border-radius:10px; padding:8px 9px; display:flex; flex-direction:column; gap:8px; font-size:7pt; margin-bottom:8px;">
                <div style="display:flex; align-items:center; gap:7px;">
                  <span style="width:17px; height:17px; border-radius:50%; background:#10B981; color:#06281E; font-weight:900; display:flex; align-items:center; justify-content:center; font-size:7.2pt; flex-shrink:0;">✓</span>
                  <div><strong style="color:#FFF;">Paiement Bankily confirmé</strong><div style="font-size:6.1pt; color:#94A3B8;">20:02 · Reçu #BK-882410</div></div>
                </div>
                <div style="display:flex; align-items:center; gap:7px;">
                  <span style="width:17px; height:17px; border-radius:50%; background:#10B981; color:#06281E; font-weight:900; display:flex; align-items:center; justify-content:center; font-size:7.2pt; flex-shrink:0;">✓</span>
                  <div><strong style="color:#FFF;">Préparé en cuisine (KDS)</strong><div style="font-size:6.1pt; color:#94A3B8;">20:14 · Emballé chaud</div></div>
                </div>
                <div style="display:flex; align-items:center; gap:7px;">
                  <span style="width:17px; height:17px; border-radius:50%; background:#F59E0B; color:#0B1220; font-weight:900; display:flex; align-items:center; justify-content:center; font-size:7.2pt; flex-shrink:0;">🛵</span>
                  <div><strong style="color:#FDE68A;">En cours de livraison</strong><div style="font-size:6.1pt; color:#CBD5E1;">Livreur Sidi · En approche</div></div>
                </div>
                <div style="display:flex; align-items:center; gap:7px; opacity:0.5;">
                  <span style="width:17px; height:17px; border-radius:50%; border:1.5px solid #94A3B8; display:flex; align-items:center; justify-content:center; font-size:6.5pt; flex-shrink:0;">4</span>
                  <div><strong style="color:#FFF;">Livré à votre porte</strong></div>
                </div>
              </div>

              <!-- Driver Card -->
              <div style="background:rgba(255,255,255,0.07); border:1px solid rgba(255,255,255,0.14); border-radius:9px; padding:7px 9px; display:flex; justify-content:space-between; align-items:center;">
                <div>
                  <div style="font-size:6pt; color:#94A3B8;">VOTRE LIVREUR</div>
                  <div style="font-size:7.6pt; font-weight:800; color:#FFF;">Sidi Mohamed</div>
                  <div style="font-size:6.2pt; color:#34D399;">Statut : Payé · 0 MRU à régler</div>
                </div>
                <span style="background:#10B981; color:#06281E; font-size:6.5pt; font-weight:800; padding:4px 8px; border-radius:6px;">📞 Appeler</span>
              </div>
            </div>

            <div style="margin-top:7px; background:rgba(16,185,129,0.14); border:1px solid rgba(52,211,153,0.35); border-radius:7px; padding:5px; text-align:center; font-size:6.4pt; color:#A7F3D0; font-weight:700;">
              💬 Lien de suivi envoyé sur WhatsApp
            </div>
          </div>
        </div>
      </div>

      <!-- RIGHT: HOW TO MANAGE HOME DELIVERY -->
      <div style="display:flex; flex-direction:column; justify-content:space-between; gap:9px;">
        <div class="card" style="padding:11px 12px; flex:1; display:flex; flex-direction:column; justify-content:space-between;">
          <div>
            <div class="eyebrow">Gestion Livraison Simplifiée</div>
            <h3 style="font-size:10pt; color:var(--ink); margin-bottom:8px;">Comment gérer les commandes maison ?</h3>
            <div style="display:flex; flex-direction:column; gap:8px; font-size:7.9pt;">
              <div style="display:flex; gap:8px;">
                <div class="step-num or" style="width:22px; height:22px; font-size:8pt;">1</div>
                <div><strong>Lien unique partout :</strong> Partagez votre boutique (<span class="mono">menu.votre-resto.com</span>) sur WhatsApp, Instagram, Facebook, TikTok et sur vos emballages.</div>
              </div>
              <div style="display:flex; gap:8px;">
                <div class="step-num" style="width:22px; height:22px; font-size:8pt;">2</div>
                <div><strong>Zones &amp; Frais automatiques :</strong> Tevragh-Zeina, Ksar, Arafat, Teyarett, Sebkha… chaque zone a son tarif + seuil de livraison gratuite (ex. ≥ 1 500 MRU).</div>
              </div>
              <div style="display:flex; gap:8px;">
                <div class="step-num em" style="width:22px; height:22px; font-size:8pt;">3</div>
                <div><strong>Pré-paiement anti-annulation :</strong> Le client règle par Bankily/Masrvi avant départ cuisine — fini les fausses commandes non récupérées.</div>
              </div>
              <div style="display:flex; gap:8px;">
                <div class="step-num gd" style="width:22px; height:22px; font-size:8pt;">4</div>
                <div><strong>Dispatch Livreur en 1 clic :</strong> Depuis Full·Tek POS, le caissier affecte un livreur qui reçoit nom, téléphone, lien <strong>Google Maps</strong> et bon 80 mm !</div>
              </div>
            </div>
          </div>
        </div>

        <div class="card-emerald" style="padding:10px 12px;">
          <div style="font-size:7pt; font-weight:800; color:#FBBF24; text-transform:uppercase;">Atout Stratégique Majeur</div>
          <div style="font-size:9pt; font-weight:800; color:#FFFFFF; margin:2px 0 4px 0;">Votre propre base de données clients !</div>
          <p style="margin:0; font-size:7.7pt; color:#D1FAE5; line-height:1.4;">
            Chaque commande enregistre le <strong>nom, numéro WhatsApp, quartier et plats favoris</strong> du client. Relancez vos meilleurs clients le week-end ou pour le Ramadan gratuitement !
          </p>
        </div>
      </div>
    </div>

    <!-- Nouakchott Zones Strip -->
    <div class="card-tint" style="display:flex; justify-content:space-between; align-items:center; padding:9px 13px; gap:10px;">
      <div style="font-size:8pt;"><strong>Zones Nouakchott pré-configurées :</strong></div>
      <div style="display:flex; gap:6px; flex-wrap:wrap;">
        <span class="pill pill-green">Tevragh-Zeina</span>
        <span class="pill pill-blue">Ksar / Centre</span>
        <span class="pill pill-orange">Ilot K / Soukouk</span>
        <span class="pill pill-gold">Teyarett / Arafat</span>
        <span class="pill pill-dark">+ Zones personnalisables</span>
      </div>
    </div>

    <!-- Bottom 3-Card Delivery Operations Proof -->
    <div class="g3">
      <div class="card" style="padding:9px 11px; border-top:3px solid var(--emerald);">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">📍 Zéro Erreur d'Adresse</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:3px;">Le livreur ouvre directement le point GPS dans Google Maps en 1 clic depuis son smartphone — livraison 2× plus rapide.</div>
      </div>
      <div class="card" style="padding:9px 11px; border-top:3px solid var(--resto);">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">📦 Ticket Livreur 80 mm</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:3px;">L'imprimante sort automatiquement un bon agrafé au sac : nom client, quartier, tél., livreur assigné et mention <strong>PAYÉ</strong> ou <strong>À ENCAISSER</strong>.</div>
      </div>
      <div class="card" style="padding:9px 11px; border-top:3px solid var(--gold);">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">🛍️ Click &amp; Collect Inclus</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:3px;">Le client pressé peut aussi commander &amp; payer en ligne puis passer récupérer son sac chaud sans faire la queue.</div>
      </div>
    </div>
  </div>

  {page_footer(5)}
</div>

<!-- =========================================================================
     PAGE 6 : COMMENT GÉRER TOUTE L'ACTIVITÉ AU QUOTIDIEN
========================================================================= -->
<div class="page">
  {page_header("05", "Comment Gérer Toute l'Activité au Quotidien", "Organisation &amp; Pilotage")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Guide Opérationnel Clé en Main · Zéro Stress pour Votre Équipe</div>
      <h1 class="page-h1">Une organisation limpide : chaque membre sait exactement quoi faire</h1>
      <p class="page-sub">
        La grande force de Full·Tek Resto est que <strong>tout est centralisé</strong>. Pas besoin de 3 logiciels ni de 3 tablettes différentes : les commandes Sur Place, QR Table, Emporter et Livraison convergent dans un seul flux maîtrisé.
      </p>
    </div>

    <!-- 4 Role Cards -->
    <div class="g2">
      <div class="card" style="border-top:3.5px solid var(--obsidian); padding:11px 13px;">
        <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:6px;">
          <h3 style="font-size:9.6pt; color:var(--ink);">1. Le Caissier (Tour de Contrôle)</h3>
          <span class="pill pill-dark">Full·Tek POS</span>
        </div>
        <ul class="pack-list" style="margin:0; font-size:7.8pt;">
          <li><span class="chk">✓</span><span>Reçoit une <strong>alerte sonore</strong> dès qu'une commande QR ou Livraison arrive.</span></li>
          <li><span class="chk">✓</span><span>Vérifie en 1 coup d'œil la <strong>preuve de paiement</strong> (Bankily/Masrvi/Sedad) et clique sur <em>Valider</em>.</span></li>
          <li><span class="chk">✓</span><span>Assigne le livreur en 1 clic et imprime automatiquement le bon de livraison 80 mm.</span></li>
          <li><span class="chk">✓</span><span>Effectue sa <strong>Clôture X / Z</strong> en fin de service : tout est déjà réconcilié au MRU près.</span></li>
        </ul>
      </div>

      <div class="card" style="border-top:3.5px solid var(--resto); padding:11px 13px;">
        <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:6px;">
          <h3 style="font-size:9.6pt; color:var(--ink);">2. La Cuisine &amp; le Café / Bar</h3>
          <span class="pill pill-orange">Écran KDS + 80 mm</span>
        </div>
        <ul class="pack-list" style="margin:0; font-size:7.8pt;">
          <li><span class="chk">✓</span><span><strong>Routage intelligent :</strong> les plats partent en Cuisine, les cafés/jus partent au Bar.</span></li>
          <li><span class="chk">✓</span><span>Affiche clairement le canal (<strong>TABLE 07</strong>, <strong>EMPORTER</strong> ou <strong>LIVRAISON</strong>) et les notes clients en gros.</span></li>
          <li><span class="chk">✓</span><span>Chrono visuel anti-retard : Vert (&lt;10 min), Orange (10–20 min), Rouge (&gt;20 min).</span></li>
          <li><span class="chk">✓</span><span>Un clic sur <em>« Prêt »</em> notifie instantanément le serveur, le caissier et le client !</span></li>
        </ul>
      </div>

      <div class="card" style="border-top:3.5px solid var(--emerald); padding:11px 13px;">
        <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:6px;">
          <h3 style="font-size:9.6pt; color:var(--ink);">3. Serveurs en Salle &amp; Livreurs</h3>
          <span class="pill pill-green">Terrain &amp; Service</span>
        </div>
        <ul class="pack-list" style="margin:0; font-size:7.8pt;">
          <li><span class="chk">✓</span><span><strong>En salle :</strong> les serveurs ne perdent plus de temps à noter les commandes simples — ils se concentrent sur l'accueil VIP et la rapidité du service.</span></li>
          <li><span class="chk">✓</span><span>Reçoivent les demandes <em>« Appeler serveur »</em> directement sur le Plan de salle.</span></li>
          <li><span class="chk">✓</span><span><strong>En livraison :</strong> itinéraire GPS direct + statut payé/à encaisser + suivi de tournée clair.</span></li>
        </ul>
      </div>

      <div class="card" style="border-top:3.5px solid var(--gold); padding:11px 13px;">
        <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:6px;">
          <h3 style="font-size:9.6pt; color:var(--ink);">4. Le Propriétaire / Gérant</h3>
          <span class="pill pill-gold">Full·Tek Boss</span>
        </div>
        <ul class="pack-list" style="margin:0; font-size:7.8pt;">
          <li><span class="chk">✓</span><span>Modifie les prix, photos, promos ou met un plat en <strong>Rupture 86</strong> en 5 secondes.</span></li>
          <li><span class="chk">✓</span><span>Suit le chiffre d'affaires en direct sur smartphone : <strong>Salle vs QR vs Livraison</strong>.</span></li>
          <li><span class="chk">✓</span><span>Contrôle strict des annulations (PIN Manager obligatoire + motif enregistré).</span></li>
          <li><span class="chk">✓</span><span>Analyse les plats les plus vendus, les meilleurs créneaux et la performance des livreurs.</span></li>
        </ul>
      </div>
    </div>

    <!-- Owner Live KPI Preview Strip -->
    <div class="card-tint" style="padding:10px 13px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:7px;">
        <h4 style="font-size:8.8pt; color:var(--ink);">Tableau de Bord Propriétaire — Pilotage en Temps Réel (Exemple d'une soirée)</h4>
        <span class="pill pill-blue">Suivi Smartphone &amp; PC</span>
      </div>
      <div class="g4" style="gap:8px;">
        <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:8px; padding:7px 9px;">
          <div style="font-size:6.8pt; color:var(--muted); font-weight:700;">CA QR À TABLE</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:11pt; font-weight:800; color:var(--emerald-deep);">18 450 MRU</div>
          <div style="font-size:6.6pt; color:var(--emerald); font-weight:700;">▲ +22 % panier moyen</div>
        </div>
        <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:8px; padding:7px 9px;">
          <div style="font-size:6.8pt; color:var(--muted); font-weight:700;">CA LIVRAISON EN LIGNE</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:11pt; font-weight:800; color:var(--resto);">14 200 MRU</div>
          <div style="font-size:6.6pt; color:var(--muted);">19 commandes · 0 % comm.</div>
        </div>
        <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:8px; padding:7px 9px;">
          <div style="font-size:6.8pt; color:var(--muted); font-weight:700;">TEMPS MOYEN CUISINE</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:11pt; font-weight:800; color:var(--ink);">11 min 20 s</div>
          <div style="font-size:6.6pt; color:var(--emerald); font-weight:700;">✓ 96 % à l'heure</div>
        </div>
        <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:8px; padding:7px 9px;">
          <div style="font-size:6.8pt; color:var(--muted); font-weight:700;">PAIEMENTS WALLETS</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:11pt; font-weight:800; color:var(--blue);">74 % Digital</div>
          <div style="font-size:6.6pt; color:var(--muted);">Bankily · Masrvi · Sedad</div>
        </div>
      </div>
    </div>

    <!-- Daily Routine Timeline -->
    <div class="card-dark" style="padding:12px 14px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:9px;">
        <div>
          <div style="font-size:7pt; color:#FBBF24; font-weight:800; text-transform:uppercase; letter-spacing:0.08em;">Journée Type · Maîtrise Totale</div>
          <h3 style="font-size:10.2pt; color:#FFFFFF;">Le rythme d'une journée fluide avec Full·Tek Resto</h3>
        </div>
        <span class="pill pill-green">Automatisé de 08h à 00h</span>
      </div>
      <div class="g4" style="gap:9px;">
        <div style="background:rgba(255,255,255,0.06); border:1px solid rgba(255,255,255,0.1); border-radius:9px; padding:9px 10px;">
          <div class="mono" style="color:#34D399; font-weight:800; font-size:8.4pt;">08:30 · OUVERTURE</div>
          <div style="font-size:7.5pt; color:#E2E8F0; margin-top:4px;">Activation des plats du jour &amp; stock. Le Menu QR et la boutique Livraison passent automatiquement en mode <strong>Ouvert</strong>.</div>
        </div>
        <div style="background:rgba(255,255,255,0.06); border:1px solid rgba(255,255,255,0.1); border-radius:9px; padding:9px 10px;">
          <div class="mono" style="color:#FBBF24; font-weight:800; font-size:8.4pt;">12:30 · RUSH MIDI</div>
          <div style="font-size:7.5pt; color:#E2E8F0; margin-top:4px;">Les clients en salle scannent &amp; commandent sans attente. Les bureaux commandent en livraison prépayée.</div>
        </div>
        <div style="background:rgba(255,255,255,0.06); border:1px solid rgba(255,255,255,0.1); border-radius:9px; padding:9px 10px;">
          <div class="mono" style="color:#FF7851; font-weight:800; font-size:8.4pt;">20:00 · SERVICE SOIR</div>
          <div style="font-size:7.5pt; color:#E2E8F0; margin-top:4px;">Les familles commandent depuis chez elles (GPS) et les tables VIP recommandent desserts &amp; thés en 2 clics.</div>
        </div>
        <div style="background:rgba(255,255,255,0.06); border:1px solid rgba(255,255,255,0.1); border-radius:9px; padding:9px 10px;">
          <div class="mono" style="color:#38BDF8; font-weight:800; font-size:8.4pt;">00:00 · CLÔTURE Z</div>
          <div style="font-size:7.5pt; color:#E2E8F0; margin-top:4px;">Clôture Z aveugle anti-fraude : totaux Cash, Bankily, Masrvi, Sedad + commission livreurs vérifiés en 1 minute.</div>
        </div>
      </div>
    </div>

    <div class="card-warm" style="display:flex; align-items:center; justify-content:space-between; padding:9px 13px; gap:12px;">
      <div style="font-size:8.1pt; color:var(--ink);">
        <strong>Formation incluse :</strong> Nous formons votre caissier, vos serveurs et votre responsable en <strong>moins de 2 heures</strong> grâce à notre interface intuitive bilingue FR / عربي.
      </div>
      <span class="pill pill-orange" style="flex-shrink:0;">Prise en main immédiate</span>
    </div>
  </div>

  {page_footer(6)}
</div>

<!-- =========================================================================
     PAGE 7 : GALERIE CULINAIRE HD & PSYCHOLOGIE DES VENTES (+30 % PANIER)
========================================================================= -->
<div class="page">
  {page_header("06", "Vitrine Culinaire HD &amp; Boost du Panier Moyen", "Design &amp; Merchandising")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">L'Art de Vendre par l'Image · On Mange D'abord avec les Yeux</div>
      <h1 class="page-h1">Un menu digital appétissant qui déclenche naturellement plus de commandes</h1>
      <p class="page-sub">
        Aperçu réel du rendu de votre carte sur smartphone : photographie culinaire haute définition, double libellé <strong>Français / Arabe</strong>, badges <em>Best-Seller</em> et <strong>suggestions automatiques de combos</strong>.
      </p>
    </div>

    <!-- 8-Dish Real Photo Showcase Grid (4 cols x 2 rows) -->
    <div class="g4" style="gap:9px;">
      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_mix_grill}" alt="Mix Grill Royal">
          <span class="dish-badge">🔥 Best-Seller</span>
          <span class="dish-price">950 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Mix Grill Royal</div>
          <div class="dish-ar">مشويات مشكلة ملكية</div>
          <div class="dish-desc">Brochettes bœuf, poulet mariné, côtelettes &amp; riz safrané</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_mechoui}" alt="Méchoui Traditionnel">
          <span class="dish-badge">⭐ Spécialité VIP</span>
          <span class="dish-price">1 600 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Méchoui Agneau</div>
          <div class="dish-ar">مشوي لحم خروف</div>
          <div class="dish-desc">Épaule confite au feu doux, épices mauritaniennes</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_chawarma}" alt="Chawarma Poulet">
          <span class="dish-badge">⚡ Rapide 8 min</span>
          <span class="dish-price">350 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Chawarma Maison</div>
          <div class="dish-ar">شاورما دجاج خاصة</div>
          <div class="dish-desc">Pain libanais toasté, sauce ail maison &amp; pickles</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_poisson}" alt="Poisson Braisé">
          <span class="dish-badge">🐟 Pêche du jour</span>
          <span class="dish-price">850 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Poisson Braisé</div>
          <div class="dish-ar">سمك مشوي طازج</div>
          <div class="dish-desc">Dorade fraîche de Nouakchott, marinade citron-herbes</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_couscous}" alt="Couscous Royal">
          <span class="dish-badge">👑 Chef</span>
          <span class="dish-price">750 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Couscous Royal</div>
          <div class="dish-ar">كسكس ملكي باللحم</div>
          <div class="dish-desc">Semoule fine, légumes fondants &amp; bouillon parfumé</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_fattouch}" alt="Salade Fattouch">
          <span class="dish-badge">🥗 Frais</span>
          <span class="dish-price">280 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Salade Fattouch</div>
          <div class="dish-ar">سلطة فتوش لبنانية</div>
          <div class="dish-desc">Crudités croquantes, pain doré &amp; mélasse de grenade</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_tiramisu}" alt="Tiramisu Maison">
          <span class="dish-badge">🍰 Dessert</span>
          <span class="dish-price">300 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Tiramisu Maison</div>
          <div class="dish-ar">تيراميسو منزلي</div>
          <div class="dish-desc">Mascarpone onctueux, café espresso &amp; cacao pur</div>
        </div>
      </div>

      <div class="dish-card">
        <div class="dish-img-wrap">
          <img src="{img_atay}" alt="Thé Atay Mauritanien">
          <span class="dish-badge">☕ Tradition</span>
          <span class="dish-price">150 MRU</span>
        </div>
        <div class="dish-info">
          <div class="dish-name">Atay à la Menthe</div>
          <div class="dish-ar">أتاي موريتاني بالنعناع</div>
          <div class="dish-desc">Servi chaud avec mousse généreuse &amp; menthe fraîche</div>
        </div>
      </div>
    </div>

    <!-- Upsell Smart Combo Proof Box -->
    <div class="card-dark" style="display:grid; grid-template-columns:1.25fr 1fr; gap:14px; align-items:center; padding:12px 15px;">
      <div>
        <div style="font-size:7pt; color:#FBBF24; font-weight:800; text-transform:uppercase; letter-spacing:0.08em;">Preuve Commerciale · Vente Additionnelle Automatique</div>
        <h3 style="font-size:10.6pt; color:#FFFFFF; margin:3px 0 6px 0;">Votre serveur silencieux qui ne rate jamais un upsell</h3>
        <p style="margin:0; font-size:7.9pt; color:#CBD5E1; line-height:1.44;">
          En salle, un serveur pressé oublie souvent de proposer un supplément, une boisson fraîche ou un dessert. Votre <strong>Menu Digital Full·Tek</strong> le propose systématiquement au bon moment, avec une photo irrésistible : <strong>1 client sur 3 ajoute au moins un extra !</strong>
        </p>
      </div>
      <div style="background:#131E33; border:1px solid rgba(52,211,153,0.45); border-radius:10px; padding:10px 11px;">
        <div style="font-size:7.4pt; font-weight:800; color:#34D399; margin-bottom:6px;">✨ Complétez votre commande en 1 clic :</div>
        <div style="display:flex; flex-direction:column; gap:5.5px;">
          <div style="display:flex; justify-content:space-between; align-items:center; background:rgba(255,255,255,0.06); padding:5.5px 8px; border-radius:7px; font-size:7.5pt;">
            <span>🥤 <strong>Jus de Bissap Frais</strong></span>
            <span style="background:#10B981; color:#06281E; font-weight:800; padding:1.5px 7px; border-radius:5px;">+ 150 MRU</span>
          </div>
          <div style="display:flex; justify-content:space-between; align-items:center; background:rgba(255,255,255,0.06); padding:5.5px 8px; border-radius:7px; font-size:7.5pt;">
            <span>🍰 <strong>Tiramisu Maison</strong></span>
            <span style="background:#10B981; color:#06281E; font-weight:800; padding:1.5px 7px; border-radius:5px;">+ 300 MRU</span>
          </div>
          <div style="display:flex; justify-content:space-between; align-items:center; background:rgba(255,255,255,0.06); padding:5.5px 8px; border-radius:7px; font-size:7.5pt;">
            <span>🍟 <strong>Frites Maison + Sauce</strong></span>
            <span style="background:#10B981; color:#06281E; font-weight:800; padding:1.5px 7px; border-radius:5px;">+ 120 MRU</span>
          </div>
        </div>
      </div>
    </div>

    <!-- 3 Golden Merchandising Rules -->
    <div class="g3">
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">📸 Impact Visuel (+28 % clics)</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:2px;">Les plats illustrés par des photos nettes se vendent presque <strong>2× mieux</strong> que les lignes texte classiques.</div>
      </div>
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">🌍 Trilingue FR / عربي / EN</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:2px;">Parfait pour la clientèle locale, les familles, les ambassades, ONG et visiteurs internationaux à Nouakchott.</div>
      </div>
      <div class="card-tint" style="padding:9px 11px;">
        <div style="font-size:8pt; font-weight:800; color:var(--ink);">🏷️ Mise en Avant Marges</div>
        <div style="font-size:7.4pt; color:var(--ink-2); margin-top:2px;">Placez vos plats les plus rentables en tête de carte avec les badges <em>Choix du Chef</em> et <em>Best-Seller</em>.</div>
      </div>
    </div>
  </div>

  {page_footer(7)}
</div>

<!-- =========================================================================
     PAGE 8 : 8 AMÉLIORATIONS ATTIRANTES & INNOVATIONS EXCLUSIVES ("WOW")
========================================================================= -->
<div class="page">
  {page_header("07", "8 Améliorations Attirantes &amp; Innovations Exclusives", "Facteur Différenciant")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Aller Plus Loin que la Concurrence · Valeur Ajoutée Immédiate</div>
      <h1 class="page-h1">8 fonctionnalités intelligentes pour séduire et fidéliser vos clients</h1>
      <p class="page-sub">
        Au-delà du menu QR et de la livraison, nous proposons des améliorations concrètes, pensées spécifiquement pour le marché mauritanien, qui font la différence dès le premier jour.
      </p>
    </div>

    <!-- 2x4 Grid of 8 High-Impact Innovations with concrete proof bar inside each card -->
    <div class="g2" style="gap:9px; flex:1;">
      <div class="wow-card em">
        <div>
          <div class="wow-head">
            <div class="wow-icon">🤖</div>
            <div class="wow-title">1. Suggestions &amp; Combos Intelligents</div>
            <span class="wow-impact">+20 % Panier</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Recommandation automatique d'accompagnements, boissons fraîches et desserts au moment de valider le panier (<em>« Les clients qui prennent ce plat adorent aussi… »</em>).
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> +120 à +250 MRU ajoutés automatiquement par ticket.</div>
      </div>

      <div class="wow-card or">
        <div>
          <div class="wow-head">
            <div class="wow-icon">💬</div>
            <div class="wow-title">2. Confirmations WhatsApp Automatiques</div>
            <span class="wow-impact">Confiance 100 %</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Envoi instantané du reçu de commande, des alertes <em>« En cuisine »</em> / <em>« Livreur en route »</em> directement sur le WhatsApp du client — le canal n°1 en Mauritanie.
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Zéro appel client anxieux <em>« où est ma commande ? »</em>.</div>
      </div>

      <div class="wow-card gd">
        <div>
          <div class="wow-head">
            <div class="wow-icon">🎁</div>
            <div class="wow-title">3. Fidélité Digitale &amp; Codes Promo</div>
            <span class="wow-impact">×2 Rétention</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Cumul automatique de points liés au numéro de téléphone (ex. <em>10 commandes = 1 plat offert</em>) + coupons promotionnels (<span class="mono">RAMADAN15</span>, <em>Happy Hour</em>).
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Transforme un client occasionnel en habitué fidèle.</div>
      </div>

      <div class="wow-card bl">
        <div>
          <div class="wow-head">
            <div class="wow-icon">🔔</div>
            <div class="wow-title">4. Bouton « Appeler Serveur » &amp; « Addition »</div>
            <span class="wow-impact">Service VIP</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            En 1 tap depuis son téléphone, le client demande un serveur, de l'eau ou la note. Une notification lumineuse clignote immédiatement sur le Plan de salle de votre POS !
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Parfait pour les Terrasses, Roof Top et Salons Khaima VIP.</div>
      </div>

      <div class="wow-card em">
        <div>
          <div class="wow-head">
            <div class="wow-icon">⭐</div>
            <div class="wow-title">5. Booster d'Avis Google Maps Intelligent</div>
            <span class="wow-impact">#1 sur Google</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Après dégustation : si le client note <strong>4 ou 5 ★</strong>, il est guidé vers votre fiche Google Maps ; si <strong>1 à 3 ★</strong>, son message reste <strong>privé</strong> vers le gérant !
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Plus d'avis 5 étoiles publics et zéro mauvaise surprise.</div>
      </div>

      <div class="wow-card or">
        <div>
          <div class="wow-head">
            <div class="wow-icon">🧾</div>
            <div class="wow-title">6. Partage d'Addition à Table (Split Bill)</div>
            <span class="wow-impact">Idéal Groupes</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Sur une table d'amis ou de collègues, chacun scanne le QR de la table, coche ses propres plats et paie sa part individuellement par Bankily/Masrvi.
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Fini les files d'attente et calculs compliqués au comptoir.</div>
      </div>

      <div class="wow-card gd">
        <div>
          <div class="wow-head">
            <div class="wow-icon">⏱️</div>
            <div class="wow-title">7. Mode « Rush / Affluence » en 1 Clic</div>
            <span class="wow-impact">Zéro Débordement</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Un soir de très forte affluence, le gérant peut d'un seul clic ajuster le délai estimé (<em>+15 min</em>) ou mettre en pause la livraison tout en gardant la salle 100 % fluide.
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Qualité culinaire préservée même les soirs de plein rush.</div>
      </div>

      <div class="wow-card bl">
        <div>
          <div class="wow-head">
            <div class="wow-icon">🎨</div>
            <div class="wow-title">8. 100 % À Votre Marque (Marque Blanche)</div>
            <span class="wow-impact">Image Luxe</span>
          </div>
          <p class="wow-text" style="margin-top:6px;">
            Votre propre logo, vos couleurs, votre nom de domaine et votre ambiance (Mode Sombre Prestige ou Clair Moderne) — vous construisez <strong>VOTRE marque</strong>.
          </p>
        </div>
        <div class="wow-proof"><strong>Impact concret :</strong> Prestige immédiat face à tous les restaurants concurrents.</div>
      </div>
    </div>

    <!-- Highlight Banner -->
    <div class="card-emerald" style="display:flex; justify-content:space-between; align-items:center; gap:14px; padding:11px 14px;">
      <div>
        <div style="font-size:7.1pt; color:#FBBF24; font-weight:800; text-transform:uppercase;">Bonus Inclus : Supports Physiques Prêts à Imprimer</div>
        <div style="font-size:8.7pt; font-weight:700; color:#FFFFFF; margin-top:2px;">Nous concevons les fichiers graphiques HD de vos chevalets QR de tables + autocollants vitrine &amp; sacs livraison.</div>
      </div>
      <span class="pill pill-gold" style="flex-shrink:0; font-size:7.8pt; padding:5px 11px;">Design Offert</span>
    </div>
  </div>

  {page_footer(8)}
</div>

<!-- =========================================================================
     PAGE 9 : ARCHITECTURE TECHNIQUE, 16 WALLETS & PLANNING 3 SEMAINES
========================================================================= -->
<div class="page">
  {page_header("08", "Intégration Native, Paiements &amp; Déploiement", "Feuille de Route")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Fiabilité Industrielle · Zéro Interruption de Votre Service Actuel</div>
      <h1 class="page-h1">Une intégration 100 % native avec votre Full·Tek Resto en 3 semaines</h1>
      <p class="page-sub">
        Tout repose sur l'infrastructure Cloud sécurisée de <strong>Full·Tek</strong> déjà déployée (<span class="mono">api.full-tek.com</span> &amp; <span class="mono">app.full-tek.com</span>), sans perturber votre caisse actuelle une seule minute.
      </p>
    </div>

    <!-- Unified Architecture Visual -->
    <div class="card" style="padding:11px 13px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:9px;">
        <h3 style="font-size:9.6pt; color:var(--ink);">Écosystème Unifié : 1 Catalogue · 1 Stock · 1 Comptabilité</h3>
        <span class="pill pill-blue">Synchronisation Temps Réel</span>
      </div>
      <div style="display:grid; grid-template-columns:1fr auto 1.18fr auto 1fr; align-items:center; gap:8px;">
        <div style="background:var(--tint); border:1px solid var(--line); border-radius:9px; padding:9px 10px;">
          <div style="font-size:7pt; font-weight:800; color:var(--resto); text-transform:uppercase;">Canaux Clients</div>
          <div style="font-size:7.8pt; margin-top:4px; display:flex; flex-direction:column; gap:4px;">
            <div>📱 <strong>Menu QR Tables</strong> (Salle/VIP)</div>
            <div>🛵 <strong>Boutique Livraison</strong> (Web/GPS)</div>
            <div>🛍️ <strong>Click &amp; Collect</strong> (Emporter)</div>
          </div>
        </div>
        <div style="font-size:14pt; font-weight:900; color:var(--emerald);">⇄</div>
        <div style="background:linear-gradient(135deg,#0B1220,#06281E); color:#FFF; border-radius:10px; padding:11px 12px; text-align:center;">
          <div style="font-size:6.9pt; color:#FBBF24; font-weight:800; letter-spacing:0.08em;">CŒUR CLOUD FULL·TEK</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:9.6pt; font-weight:800; margin:3px 0;">API Temps Réel &amp; Sécurité SSL</div>
          <div style="font-size:7.2pt; color:#A7F3D0;">Anti-doublon reçus · Stock 86 · Sauvegardes auto</div>
        </div>
        <div style="font-size:14pt; font-weight:900; color:var(--emerald);">⇄</div>
        <div style="background:var(--tint); border:1px solid var(--line); border-radius:9px; padding:9px 10px;">
          <div style="font-size:7pt; font-weight:800; color:var(--emerald-deep); text-transform:uppercase;">Votre Restaurant</div>
          <div style="font-size:7.8pt; margin-top:4px; display:flex; flex-direction:column; gap:4px;">
            <div>🖥️ <strong>Caisse Full·Tek POS</strong></div>
            <div>🍳 <strong>Écran Cuisine &amp; Café KDS</strong></div>
            <div>🖨️ <strong>Imprimantes 80 mm &amp; Z</strong></div>
          </div>
        </div>
      </div>
    </div>

    <!-- 16 Mauritanian Wallets Compatibility Strip -->
    <div class="card-tint" style="padding:10px 13px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:7px;">
        <h4 style="font-size:8.8pt; color:var(--ink);">Compatibilité Native — Les 16 Wallets &amp; Paiements de Mauritanie</h4>
        <span class="pill pill-green">100 % Local &amp; Évolutif</span>
      </div>
      <div style="display:flex; flex-wrap:wrap; gap:5.5px;">
        <span class="pill pill-dark">Bankily</span>
        <span class="pill pill-dark">Masrvi</span>
        <span class="pill pill-dark">Sedad</span>
        <span class="pill pill-blue">BIM-Bank</span>
        <span class="pill pill-blue">Click</span>
        <span class="pill pill-blue">BCI-Pay</span>
        <span class="pill pill-green">Amanty</span>
        <span class="pill pill-green">BAMIS Digital</span>
        <span class="pill pill-green">Moov Money</span>
        <span class="pill pill-orange">Mattel Money</span>
        <span class="pill pill-orange">BaridCash</span>
        <span class="pill pill-orange">GazaPay</span>
        <span class="pill pill-gold">Rassidy</span>
        <span class="pill pill-gold">Chinguitty Mobile</span>
        <span class="pill pill-gold">Cashily</span>
        <span class="pill pill-gold">Attijari ePAY</span>
        <span class="pill pill-green">+ Espèces à la livraison</span>
      </div>
    </div>

    <!-- 3-Week Turnkey Roadmap -->
    <div class="card" style="padding:11px 13px;">
      <div style="display:flex; justify-content:space-between; align-items:center; margin-bottom:9px;">
        <h3 style="font-size:9.8pt; color:var(--ink);">Plan de Déploiement Clé en Main (Livraison Rapide en 3 Semaines)</h3>
        <span class="pill pill-orange">Mise en ligne sans coupure</span>
      </div>
      <div class="g3" style="gap:9px;">
        <div style="background:var(--tint); border:1px solid var(--line); border-top:3.5px solid var(--obsidian); border-radius:10px; padding:10px 11px; display:flex; flex-direction:column; justify-content:space-between; gap:8px;">
          <div>
            <div style="font-size:7pt; font-weight:800; color:var(--resto); text-transform:uppercase;">Semaine 1 · Design &amp; Menu QR</div>
            <h4 style="font-size:8.8pt; color:var(--ink); margin:3px 0 7px 0;">Identité &amp; Catalogue Visuel</h4>
            <ul class="pack-list" style="margin:0; font-size:7.6pt;">
              <li><span class="chk">✓</span><span>Design aux couleurs &amp; logo du restaurant.</span></li>
              <li><span class="chk">✓</span><span>Intégration plats HD, prix MRU, options &amp; bilingue FR / عربي.</span></li>
              <li><span class="chk">✓</span><span>Génération des QR uniques par table + maquettes chevalets prêtes à imprimer.</span></li>
            </ul>
          </div>
          <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:6px; padding:5px 7px; font-size:7pt; font-weight:700; color:var(--ink);">
            🎯 Livrable : Menu QR consultable live
          </div>
        </div>

        <div style="background:var(--tint); border:1px solid var(--line); border-top:3.5px solid var(--emerald); border-radius:10px; padding:10px 11px; display:flex; flex-direction:column; justify-content:space-between; gap:8px;">
          <div>
            <div style="font-size:7pt; font-weight:800; color:var(--emerald-deep); text-transform:uppercase;">Semaine 2 · Commande &amp; Paiement</div>
            <h4 style="font-size:8.8pt; color:var(--ink); margin:3px 0 7px 0;">Connexion POS, Reçus &amp; Cuisine</h4>
            <ul class="pack-list" style="margin:0; font-size:7.6pt;">
              <li><span class="chk">✓</span><span>Commande directe à table + paiement mobile + upload reçu / ID unique.</span></li>
              <li><span class="chk">✓</span><span>Alertes sonores &amp; popup vérification reçu sur votre Caisse Full·Tek POS.</span></li>
              <li><span class="chk">✓</span><span>Envoi automatique vers KDS Cuisine/Café &amp; tickets 80 mm.</span></li>
            </ul>
          </div>
          <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:6px; padding:5px 7px; font-size:7pt; font-weight:700; color:var(--emerald-deep);">
            🎯 Livrable : Flux Table → POS → KDS validé
          </div>
        </div>

        <div style="background:var(--tint); border:1px solid var(--line); border-top:3.5px solid var(--gold); border-radius:10px; padding:10px 11px; display:flex; flex-direction:column; justify-content:space-between; gap:8px;">
          <div>
            <div style="font-size:7pt; font-weight:800; color:var(--gold-dark); text-transform:uppercase;">Semaine 3 · Livraison &amp; Lancement</div>
            <h4 style="font-size:8.8pt; color:var(--ink); margin:3px 0 7px 0;">Domicile GPS, Tests &amp; Formation</h4>
            <ul class="pack-list" style="margin:0; font-size:7.6pt;">
              <li><span class="chk">✓</span><span>Activation commande à domicile + carte GPS + zones/frais Nouakchott.</span></li>
              <li><span class="chk">✓</span><span>Suivi live client, notifications WhatsApp &amp; fiche livreur.</span></li>
              <li><span class="chk">✓</span><span>Tests réels en salle, formation équipe &amp; ouverture publique !</span></li>
            </ul>
          </div>
          <div style="background:#FFFFFF; border:1px solid var(--line); border-radius:6px; padding:5px 7px; font-size:7pt; font-weight:700; color:var(--gold-dark);">
            🎯 Livrable : Lancement officiel 100 % prêt
          </div>
        </div>
      </div>
    </div>

    <!-- Engineering & Security Guarantees Strip -->
    <div class="card-dark" style="display:grid; grid-template-columns:1fr 1fr 1fr; gap:13px; padding:12px 15px;">
      <div>
        <div style="font-size:7.2pt; color:#34D399; font-weight:800; text-transform:uppercase;">⚡ Ultra-Rapide sur 4G</div>
        <div style="font-size:7.6pt; color:#E2E8F0; margin-top:3px;">Images optimisées automatiquement et hébergement Edge mondial Cloudflare : chargement en <strong>&lt; 1,2 seconde</strong> sur tout smartphone.</div>
      </div>
      <div style="border-left:1px solid rgba(255,255,255,0.12); padding-left:13px;">
        <div style="font-size:7.2pt; color:#FBBF24; font-weight:800; text-transform:uppercase;">🔒 Sécurité &amp; Sauvegardes</div>
        <div style="font-size:7.6pt; color:#E2E8F0; margin-top:3px;">Chiffrement SSL/HTTPS de bout en bout, sauvegardes quotidiennes automatiques et isolation stricte des données de votre restaurant.</div>
      </div>
      <div style="border-left:1px solid rgba(255,255,255,0.12); padding-left:13px;">
        <div style="font-size:7.2pt; color:#FF7851; font-weight:800; text-transform:uppercase;">🚀 Prêt pour l'API Bancaire</div>
        <div style="font-size:7.6pt; color:#E2E8F0; margin-top:3px;">Architecture prête pour connecter directement les APIs marchands <strong>Bankily / Masrvi / Sedad</strong> dès que votre contrat marchand est activé.</div>
      </div>
    </div>
  </div>

  {page_footer(9)}
</div>

<!-- =========================================================================
     PAGE 10 : FORMULES CLÉ EN MAIN, GARANTIES & VALIDATION PROJET
========================================================================= -->
<div class="page">
  {page_header("09", "Offres Clé en Main, Garanties &amp; Accord", "Validation Projet")}

  <div class="p-body">
    <div class="hero-lead">
      <div class="eyebrow">Choisissez la Formule Adaptée à Votre Ambition</div>
      <h1 class="page-h1">Des solutions évolutives, 0 % commission et prêtes à performer</h1>
      <p class="page-sub">
        Toutes nos formules incluent l'intégration native à votre caisse <strong>Full·Tek Resto</strong>, le design sur-mesure à votre image, la formation de votre équipe et un accompagnement dédié.
      </p>
    </div>

    <!-- 3 Packages -->
    <div class="g3" style="gap:9px;">
      <!-- Pack 1 -->
      <div class="pack-card">
        <div>
          <span class="pill pill-blue">Formule 01</span>
          <h3 style="font-size:10.6pt; color:var(--ink); margin-top:6px;">Pack QR Table</h3>
          <div style="font-size:7.5pt; color:var(--muted); margin-top:2px;">Digitalisez la salle &amp; accélérez le service</div>
          <ul class="pack-list">
            <li><span class="chk">✓</span><span>Menu Digital HD bilingue <strong>FR / عربي / EN</strong></span></li>
            <li><span class="chk">✓</span><span>QR codes uniques par table + design chevalets</span></li>
            <li><span class="chk">✓</span><span>Commande directe à table + commentaires</span></li>
            <li><span class="chk">✓</span><span>Paiement mobile (Bankily, Masrvi, Sedad…) + preuve reçue en Caisse POS</span></li>
            <li><span class="chk">✓</span><span>Synchronisation Stock 86 &amp; KDS Cuisine</span></li>
            <li><span class="chk">✓</span><span>Bouton <em>Appeler serveur</em> &amp; <em>Addition</em></span></li>
          </ul>
        </div>
        <div style="background:var(--tint); border:1px solid var(--line); border-radius:8px; padding:8px 9px; text-align:center;">
          <div style="font-size:6.8pt; color:var(--muted); font-weight:700; text-transform:uppercase;">Idéal pour démarrer en salle</div>
          <div style="font-size:8.8pt; font-weight:800; color:var(--ink); margin-top:2px;">Sur devis personnalisé</div>
        </div>
      </div>

      <!-- Pack 2 (RECOMMENDED) -->
      <div class="pack-card featured">
        <div>
          <div style="display:flex; justify-content:space-between; align-items:center;">
            <span class="pill pill-gold">★ RECOMMANDÉ</span>
            <span style="font-size:6.9pt; color:#34D399; font-weight:800;">0 % Commission</span>
          </div>
          <h3 style="font-size:11pt; color:#FFFFFF; margin-top:6px;">Pack Complet QR + Livraison</h3>
          <div style="font-size:7.5pt; color:#A7F3D0; margin-top:2px;">Tout votre restaurant connecté : Salle + Domicile</div>
          <ul class="pack-list" style="color:#E2E8F0;">
            <li><span class="chk">✓</span><span><strong>Tout le Pack QR Table inclus</strong></span></li>
            <li><span class="chk">✓</span><span><strong>Site de Commande à Domicile</strong> à votre marque</span></li>
            <li><span class="chk">✓</span><span>Localisation <strong>GPS exacte</strong> + Zones &amp; tarifs auto</span></li>
            <li><span class="chk">✓</span><span>Paiement en ligne + Reçu vérifié en Caisse</span></li>
            <li><span class="chk">✓</span><span><strong>Suivi de livraison en direct</strong> + Fiche Livreur</span></li>
            <li><span class="chk">✓</span><span><strong>Upsell Combos</strong> automatique (+24 % panier)</span></li>
            <li><span class="chk">✓</span><span>Mode Rush &amp; Base clients automatique</span></li>
          </ul>
        </div>
        <div style="background:rgba(251,191,36,0.16); border:1px solid rgba(251,191,36,0.55); border-radius:8px; padding:8px 9px; text-align:center;">
          <div style="font-size:6.8pt; color:#FDE68A; font-weight:800; text-transform:uppercase;">Meilleur Retour sur Investissement</div>
          <div style="font-size:8.8pt; font-weight:800; color:#FFFFFF; margin-top:2px;">Livraison complète en 3 semaines</div>
        </div>
      </div>

      <!-- Pack 3 -->
      <div class="pack-card">
        <div>
          <span class="pill pill-orange">Formule 03 · VIP</span>
          <h3 style="font-size:10.6pt; color:var(--ink); margin-top:6px;">Pack Prestige &amp; Croissance</h3>
          <div style="font-size:7.5pt; color:var(--muted); margin-top:2px;">Fidélisation maximale &amp; marketing automatisé</div>
          <ul class="pack-list">
            <li><span class="chk">✓</span><span><strong>Tout le Pack Complet QR + Livraison</strong></span></li>
            <li><span class="chk">✓</span><span><strong>Notifications WhatsApp</strong> client automatiques</span></li>
            <li><span class="chk">✓</span><span><strong>Programme Fidélité</strong> points + Codes promo</span></li>
            <li><span class="chk">✓</span><span><strong>Partage d'addition</strong> à table (Split Bill)</span></li>
            <li><span class="chk">✓</span><span><strong>Booster d'avis Google Maps</strong> intelligent</span></li>
            <li><span class="chk">✓</span><span>Support prioritaire 7j/7 &amp; coaching lancement</span></li>
          </ul>
        </div>
        <div style="background:var(--resto-soft); border:1px solid #FCD9BD; border-radius:8px; padding:8px 9px; text-align:center;">
          <div style="font-size:6.8pt; color:var(--resto); font-weight:800; text-transform:uppercase;">Expérience Signature #1</div>
          <div style="font-size:8.8pt; font-weight:800; color:var(--ink); margin-top:2px;">Accompagnement VIP inclus</div>
        </div>
      </div>
    </div>

    <!-- 4 Guarantees -->
    <div class="g4" style="gap:8px;">
      <div class="card-tint" style="padding:9px 10px; text-align:center;">
        <div style="font-size:12.5pt;">💎</div>
        <div style="font-size:7.9pt; font-weight:800; color:var(--ink); margin-top:2px;">0 % Commission</div>
        <div style="font-size:7pt; color:var(--muted); margin-top:2px;">Vous conservez 100 % de chaque MRU encaissé.</div>
      </div>
      <div class="card-tint" style="padding:9px 10px; text-align:center;">
        <div style="font-size:12.5pt;">🎨</div>
        <div style="font-size:7.9pt; font-weight:800; color:var(--ink); margin-top:2px;">QR Chevalets Offerts</div>
        <div style="font-size:7pt; color:var(--muted); margin-top:2px;">Maquettes prêtes à imprimer pour toutes vos tables.</div>
      </div>
      <div class="card-tint" style="padding:9px 10px; text-align:center;">
        <div style="font-size:12.5pt;">🎓</div>
        <div style="font-size:7.9pt; font-weight:800; color:var(--ink); margin-top:2px;">Formation Équipe</div>
        <div style="font-size:7pt; color:var(--muted); margin-top:2px;">Caissier, cuisine, serveurs &amp; livreurs formés.</div>
      </div>
      <div class="card-tint" style="padding:9px 10px; text-align:center;">
        <div style="font-size:12.5pt;">🛡️</div>
        <div style="font-size:7.9pt; font-weight:800; color:var(--ink); margin-top:2px;">Support Réactif</div>
        <div style="font-size:7pt; color:var(--muted); margin-top:2px;">Assistance WhatsApp dédiée + mises à jour.</div>
      </div>
    </div>

    <!-- Decisive Q&A Reassurance Box -->
    <div class="card" style="padding:10px 13px;">
      <div style="font-size:7.4pt; font-weight:800; color:var(--resto); text-transform:uppercase; letter-spacing:0.08em; margin-bottom:5px;">Réponses Rapides aux Questions Fréquentes</div>
      <div class="g2" style="gap:10px; font-size:7.5pt;">
        <div>
          <strong style="color:var(--ink);">Faut-il acheter du nouveau matériel ?</strong><br>
          <span style="color:var(--ink-2);">Non : votre caisse tactile et votre imprimante 80 mm actuelles fonctionnent immédiatement.</span>
        </div>
        <div>
          <strong style="color:var(--ink);">Qui peut modifier les prix ou ajouter un plat ?</strong><br>
          <span style="color:var(--ink-2);">Vous-même depuis votre POS en 5 secondes — la mise à jour est immédiate sur tous les QR.</span>
        </div>
      </div>
    </div>

    <!-- Signature & Approval Box -->
    <div style="border:2px solid var(--obsidian); border-radius:12px; padding:12px 15px; background:linear-gradient(135deg, #FFFFFF 0%, #ECFDF5 100%);">
      <div style="display:flex; justify-content:space-between; align-items:center; border-bottom:1px solid #CBD5E1; padding-bottom:8px; margin-bottom:9px;">
        <div>
          <div style="font-size:7.1pt; font-weight:800; text-transform:uppercase; letter-spacing:0.1em; color:var(--emerald-deep);">Bon pour Accord &amp; Démarrage Immédiat</div>
          <div style="font-family:'Plus Jakarta Sans',sans-serif; font-size:10.8pt; font-weight:800; color:var(--ink);">Validation de la Proposition Digitale Full·Tek Resto</div>
        </div>
        <div style="display:flex; gap:9px; font-size:7.6pt; font-weight:700; color:var(--ink);">
          <span>☐ Pack QR Table</span>
          <span>☐ Pack Complet</span>
          <span>☐ Pack Prestige</span>
        </div>
      </div>

      <div class="g2" style="gap:11px;">
        <div style="background:#FFFFFF; border:1px dashed #94A3B8; border-radius:9px; padding:9px 12px; height:68px; display:flex; flex-direction:column; justify-content:space-between;">
          <div style="font-size:7.4pt; font-weight:800; color:var(--ink);">DIRECTION DU RESTAURANT (CLIENT)</div>
          <div style="font-size:7.2pt; color:var(--muted);">Nom, Cachet &amp; Signature : ............................................................</div>
          <div style="font-size:7.1pt; color:var(--muted);">Date : ........ / ........ / 2026 &nbsp;&nbsp;&nbsp; Montant convenu : ...................... MRU</div>
        </div>
        <div style="background:#FFFFFF; border:1px dashed #94A3B8; border-radius:9px; padding:9px 12px; height:68px; display:flex; flex-direction:column; justify-content:space-between;">
          <div style="font-size:7.4pt; font-weight:800; color:var(--emerald-deep);">FULL·TEK SOLUTIONS MAURITANIE</div>
          <div style="font-size:7.6pt; font-weight:700; color:var(--resto);">Déploiement Clé en Main · app.full-tek.com</div>
          <div style="font-size:7.1pt; color:var(--muted);">Date &amp; Signature : ........................................................................</div>
        </div>
      </div>
    </div>
  </div>

  {page_footer(10)}
</div>

</body>
</html>
"""

with open(HTML_PATH, "w", encoding="utf-8") as f:
    f.write(html)
print(f"HTML written: {HTML_PATH} ({os.path.getsize(HTML_PATH):,} bytes)")

chrome_candidates = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]
browser = next((p for p in chrome_candidates if os.path.exists(p)), None)
if not browser:
    print("ERROR: No Chrome/Edge executable found!", file=sys.stderr)
    sys.exit(1)

cmd = [
    browser,
    "--headless=new",
    "--disable-gpu",
    "--no-sandbox",
    "--virtual-time-budget=8000",
    "--no-pdf-header-footer",
    "--print-to-pdf-no-header",
    f"--print-to-pdf={PDF_PATH}",
    f"file:///{HTML_PATH.replace(os.sep, '/')}",
]
print(f"Rendering PDF with: {browser}")
subprocess.run(cmd, check=True)
print(f"PDF generated: {PDF_PATH} ({os.path.getsize(PDF_PATH):,} bytes)")

# Render every page to PNG for strict visual QA
import fitz

qa_dir = os.path.join(PROP_DIR, "pdf_qa_pages")
os.makedirs(qa_dir, exist_ok=True)
doc = fitz.open(PDF_PATH)
print(f"PDF page count: {len(doc)}")
for i, page in enumerate(doc):
    pix = page.get_pixmap(dpi=130)
    out = os.path.join(qa_dir, f"page_{i+1:02d}.png")
    pix.save(out)
print(f"QA PNGs written to: {qa_dir}")
