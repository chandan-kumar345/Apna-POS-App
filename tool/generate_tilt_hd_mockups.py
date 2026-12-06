import base64
import io
import zipfile
from pathlib import Path
from typing import List, Tuple

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from playwright.sync_api import sync_playwright

USER_UPLOAD_DIR = Path(
    r"C:\Users\Chandan Yaduvanshi\.gemini\antigravity\brain\9ec093fd-7631-4ba6-80ce-0c2275e23f86\.user_uploaded"
)
EXPORT_DIR = Path(
    r"c:\Users\Chandan Yaduvanshi\OneDrive\Documents\Apna POS app\apna_pos\exports\Apna-POS-Tilt-HD"
)
PHONES_DIR = EXPORT_DIR / "Phones"
ARTIFACT_DIR = Path(
    r"C:\Users\Chandan Yaduvanshi\.gemini\antigravity\brain\9ec093fd-7631-4ba6-80ce-0c2275e23f86"
)

SCREENS = [
    ("01-pos.png", "media_1796566037419_d4c8b960.png", "POS Billing"),
    ("02-tables.png", "media_1796566037480_70819c01.jpg", "Tables & Floor"),
    ("03-orders.png", "media_1796566037497_6926f152.png", "My Orders"),
    ("04-dashboard.png", "media_1796566037432_a5176e2a.png", "Dashboard"),
    ("05-sales.png", "media_1796566037452_8c796adc.png", "Sales Report"),
    ("06-loyalty.png", "media_1796566037459_02d718a2.png", "Loyalty Program"),
    ("07-campaigns.png", "media_1796566037473_bd9499ec.png", "Campaigns"),
    ("08-crm.png", "media_1796566037493_d3c3e070.png", "CRM Leads"),
    ("09-cashback.png", "media_1796566037473_6c0506fb.jpg", "Cashback Analytics"),
    ("10-campaign-performance.png", "media_1796566037455_d2e2e62f.png", "Campaign Performance"),
    ("11-staff-profile.png", "media_1796566037484_9dca8de9.png", "Staff Profile ID"),
    ("12-navigation-drawer.png", "media_1796566037487_f9e2112b.png", "Workspace Menu"),
    ("13-table-qr.png", "media_1796566037487_e78d8e99.jpg", "Table QR Standee"),
    ("14-ai-chat-agent.png", "media_1796566037498_5ff99f31.png", "AI Chat Agent"),
    ("15-whatsapp-business.png", "media_1796566037498_82bff5c8.png", "WhatsApp Business"),
]


CHROME_CANDIDATES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
]


def enhance_screenshot_to_hd(src_path: Path) -> Tuple[str, str, str]:
    """
    Edge-preserving progressive super-resolution and luminance text crispness.
    Returns (base64_png_data_uri, top_strip_data_uri, fallback_bg_hex).
    """
    bgr = cv2.imread(str(src_path), cv2.IMREAD_COLOR)
    if bgr is None:
        raise FileNotFoundError(f"Could not read {src_path}")

    # Sample fallback background color
    top_med = np.median(bgr[1:4, 8:-8].reshape(-1, 3), axis=0).astype(np.uint8)
    top_hex = f"#{int(top_med[2]):02x}{int(top_med[1]):02x}{int(top_med[0]):02x}"

    # 1. Gentle JPEG deblocking / card smoothing while preserving thin font strokes
    is_jpg = src_path.suffix.lower() in {".jpg", ".jpeg"}
    if is_jpg:
        bgr = cv2.bilateralFilter(bgr, d=5, sigmaColor=14, sigmaSpace=14)
    else:
        bgr = cv2.bilateralFilter(bgr, d=3, sigmaColor=8, sigmaSpace=8)

    # 2. Progressive 2x + 2x Lanczos super-resolution (~1180x2380)
    h, w = bgr.shape[:2]
    stage1 = cv2.resize(bgr, (w * 2, h * 2), interpolation=cv2.INTER_LANCZOS4)
    lab1 = cv2.cvtColor(stage1, cv2.COLOR_BGR2LAB)
    l1, a1, b1 = cv2.split(lab1)
    blur1 = cv2.GaussianBlur(l1, (0, 0), sigmaX=1.1)
    l1_sharp = np.clip(
        l1.astype(np.float32) + 0.55 * (l1.astype(np.float32) - blur1.astype(np.float32)),
        0,
        255,
    ).astype(np.uint8)
    stage1 = cv2.cvtColor(cv2.merge([l1_sharp, a1, b1]), cv2.COLOR_LAB2BGR)

    stage2 = cv2.resize(stage1, (w * 4, h * 4), interpolation=cv2.INTER_LANCZOS4)
    lab2 = cv2.cvtColor(stage2, cv2.COLOR_BGR2LAB)
    l2, a2, b2 = cv2.split(lab2)

    # Multi-scale unsharp mask on L-channel only (no color fringing)
    blur2 = cv2.GaussianBlur(l2, (0, 0), sigmaX=1.45)
    detail = l2.astype(np.float32) - blur2.astype(np.float32)
    l2_sharp = np.clip(l2.astype(np.float32) + 0.65 * detail, 0, 255)

    # Subtle dark-ink glyph clarity boost
    l_norm = l2_sharp / 255.0
    contrast = l_norm - 0.03 * np.sin(2.0 * np.pi * l_norm)
    l2_final = np.clip(contrast * 255.0, 0, 255).astype(np.uint8)

    final_bgr = cv2.cvtColor(cv2.merge([l2_final, a2, b2]), cv2.COLOR_LAB2BGR)
    final_rgb = cv2.cvtColor(final_bgr, cv2.COLOR_BGR2RGB)

    # Create seamless 1px-tall top strip from row 2..5 median so even split drawers extend smoothly
    top_row = np.median(final_rgb[3:8, :, :], axis=0).astype(np.uint8)[np.newaxis, :, :]
    strip_pil = Image.fromarray(top_row).resize((final_rgb.shape[1], 12), Image.Resampling.BILINEAR)
    strip_buf = io.BytesIO()
    strip_pil.save(strip_buf, format="PNG")
    strip_uri = "data:image/png;base64," + base64.b64encode(strip_buf.getvalue()).decode("ascii")

    pil_img = Image.fromarray(final_rgb)
    buf = io.BytesIO()
    pil_img.save(buf, format="PNG", optimize=True)
    b64 = base64.b64encode(buf.getvalue()).decode("ascii")
    return f"data:image/png;base64,{b64}", strip_uri, top_hex


SHARED_PHONE_CSS = """
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: 100%;
    height: 100%;
    overflow: hidden;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    -webkit-font-smoothing: antialiased;
  }

  .phone-scene {
    position: relative;
    transform-style: preserve-3d;
  }

  /* 3D Titanium Chassis with sculpted double-chamfer rim + multi-step metallic left depth */
  .iphone {
    position: relative;
    width: var(--phone-w, 340px);
    height: var(--phone-h, 710px);
    border-radius: var(--bezel-r, 54px);
    padding: var(--bezel-pad, 10px);
    background: linear-gradient(
      145deg,
      #eef1f6 0%,
      #adb5c4 12%,
      #343944 35%,
      #1a1d24 58%,
      #7c8494 82%,
      #dfe4ee 100%
    );
    box-shadow:
      /* Bright inner chamfer silver rim on front face */
      inset 0 0 0 1.4px rgba(255, 255, 255, 0.58),
      inset 0 0 6px rgba(0, 0, 0, 0.55),
      /* Sculpted multi-layer 3D extruded titanium side chassis */
      calc(var(--edge-dir, -1) * 1.5px) 0 0 0 #d4dae6,
      calc(var(--edge-dir, -1) * 3px) 0.5px 0 0 #707787,
      calc(var(--edge-dir, -1) * 4.5px) 0.8px 0 0 #3f4450,
      calc(var(--edge-dir, -1) * 6px) 1.0px 0 0 #262a33,
      calc(var(--edge-dir, -1) * 8px) 1.3px 0 0 #1f222a,
      calc(var(--edge-dir, -1) * 10px) 1.6px 0 0 #2d313b,
      calc(var(--edge-dir, -1) * 12px) 1.8px 0 0 #1b1e25,
      calc(var(--edge-dir, -1) * 14px) 2.1px 0 0 #2b2f39,
      calc(var(--edge-dir, -1) * 16px) 2.3px 0 0 #5b6270,
      calc(var(--edge-dir, -1) * 17.5px) 2.5px 0 0 #b7becb,
      calc(var(--edge-dir, -1) * 18.8px) 2.8px 0 0 #12141a,
      /* Deep ambient cast shadow onto purple studio tabletop */
      calc(var(--edge-dir, -1) * -14px) 28px 54px rgba(18, 7, 46, 0.52),
      calc(var(--edge-dir, -1) * -6px) 10px 20px rgba(20, 8, 52, 0.36);
    transform-style: preserve-3d;
  }

  /* Inner dark glass OLED frame */
  .iphone-inner {
    position: relative;
    width: 100%;
    height: 100%;
    border-radius: calc(var(--bezel-r, 54px) - 9px);
    background: #0b0d13;
    padding: 5px;
    box-shadow:
      inset 0 0 0 1.2px rgba(255, 255, 255, 0.14),
      inset 0 0 6px rgba(0, 0, 0, 0.9);
  }

  /* Screen Display */
  .screen {
    position: relative;
    width: 100%;
    height: 100%;
    border-radius: calc(var(--bezel-r, 54px) - 14px);
    overflow: hidden;
    display: flex;
    flex-direction: column;
    background: var(--top-bg, #eef4fb);
  }

  /* Crisp iOS Status Bar + Dynamic Island Safe Area (never covers app UI) */
  .status-bar {
    position: relative;
    height: var(--status-h, 30px);
    width: 100%;
    flex-shrink: 0;
    background-color: var(--top-bg, #eef4fb);
    background-image: var(--top-strip);
    background-size: 100% 100%;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 4px 18px 0 18px;
    z-index: 5;
  }

  .status-time {
    font-size: var(--status-fs, 10.5px);
    font-weight: 700;
    color: #0f172a;
    letter-spacing: -0.2px;
  }

  .dynamic-island {
    position: absolute;
    left: 50%;
    top: 53%;
    transform: translate(-50%, -50%);
    width: var(--di-w, 76px);
    height: var(--di-h, 21px);
    border-radius: 999px;
    background: #06070a;
    box-shadow:
      inset 0 0 0 0.8px rgba(255, 255, 255, 0.12),
      0 1px 2px rgba(0, 0, 0, 0.25);
    display: flex;
    align-items: center;
    justify-content: flex-end;
    padding-right: 7px;
  }

  .di-lens {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: radial-gradient(circle at 35% 35%, #2f4378, #0c1224 65%, #05070d 100%);
    box-shadow: inset 0 0 1px rgba(125, 175, 255, 0.45);
  }

  .status-icons {
    display: flex;
    align-items: center;
    gap: 4px;
  }

  .screen-img-wrap {
    position: relative;
    flex: 1;
    width: 100%;
    overflow: hidden;
    background: var(--bot-bg, #f4f7fc);
  }

  .screen-img {
    width: 100%;
    height: 100%;
    object-fit: cover;
    object-position: top center;
    display: block;
    image-rendering: -webkit-optimize-contrast;
  }

  .home-bar-float {
    position: absolute;
    left: 0;
    right: 0;
    bottom: 5px;
    display: flex;
    justify-content: center;
    pointer-events: none;
    z-index: 7;
  }

  .home-indicator {
    width: 32%;
    height: 3.2px;
    border-radius: 999px;
    background: rgba(15, 23, 42, 0.22);
    box-shadow: 0 0 3px rgba(255, 255, 255, 0.45);
  }

  /* Subtle OLED glass diagonal reflection */
  .glass-sheen {
    position: absolute;
    inset: 0;
    pointer-events: none;
    background: linear-gradient(
      118deg,
      rgba(255, 255, 255, 0.16) 0%,
      rgba(255, 255, 255, 0.04) 26%,
      rgba(255, 255, 255, 0.0) 45%,
      rgba(255, 255, 255, 0.03) 100%
    );
    z-index: 8;
  }

  /* Machined side hardware buttons seated along the left titanium rail */
  .btn-side {
    position: absolute;
    width: 4px;
    border-radius: 2.5px;
    background: linear-gradient(180deg, #9aa2b2 0%, #2b303a 45%, #555c6b 80%, #1c1f27 100%);
    box-shadow: inset 0 0 0 0.7px rgba(255, 255, 255, 0.35), -1px 0 2px rgba(0,0,0,0.45);
    z-index: 2;
  }
"""

STATUS_ICONS_SVG = """
<svg width="42" height="10" viewBox="0 0 54 13" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="0" y="7" width="2.6" height="4.5" rx="0.8" fill="#0F172A"/>
  <rect x="4" y="5" width="2.6" height="6.5" rx="0.8" fill="#0F172A"/>
  <rect x="8" y="3" width="2.6" height="8.5" rx="0.8" fill="#0F172A"/>
  <rect x="12" y="1" width="2.6" height="10.5" rx="0.8" fill="#0F172A"/>
  <path d="M21 3.5C23.6 1.2 27.4 1.2 30 3.5M23 6C24.5 4.6 26.5 4.6 28 6M25.5 8.8L25.5 8.9" stroke="#0F172A" stroke-width="1.6" stroke-linecap="round"/>
  <rect x="34" y="2" width="16" height="9" rx="2.4" stroke="#0F172A" stroke-width="1.3"/>
  <rect x="36" y="3.8" width="12" height="5.4" rx="1.1" fill="#0F172A"/>
  <rect x="51" y="4.5" width="1.8" height="4" rx="0.8" fill="#0F172A" opacity="0.55"/>
</svg>
"""


def build_phone_markup(
    data_uri: str,
    top_strip_uri: str,
    top_hex: str,
    edge_dir: int = -1,
    extra_style: str = "",
) -> str:
    # Buttons sit flush directly on top of the 18.8px extruded Titanium side rail
    buttons_html = ""
    if edge_dir < 0:
        buttons_html = """
      <div class="btn-side" style="left:-17px;top:18%;height:26px;"></div>
      <div class="btn-side" style="left:-17px;top:25%;height:46px;"></div>
      <div class="btn-side" style="left:-17px;top:33.5%;height:46px;"></div>
        """
    elif edge_dir > 0:
        buttons_html = """
      <div class="btn-side" style="right:-17px;top:27%;height:62px;"></div>
        """
    return f"""
    <div class="iphone" style="--top-bg:{top_hex};--top-strip:url('{top_strip_uri}');--edge-dir:{edge_dir};{extra_style}">
      {buttons_html}
      <div class="iphone-inner">
        <div class="screen">
          <div class="status-bar">
            <span class="status-time">9:41</span>
            <div class="dynamic-island"><span class="di-lens"></span></div>
            <div class="status-icons">{STATUS_ICONS_SVG}</div>
          </div>
          <div class="screen-img-wrap">
            <img class="screen-img" src="{data_uri}" />
          </div>
          <div class="home-bar-float"><div class="home-indicator"></div></div>
          <div class="glass-sheen"></div>
        </div>
      </div>
    </div>
    """


def render_single_tilted_phone(
    page,
    out_path: Path,
    data_uri: str,
    top_strip_uri: str,
    top_hex: str,
):
    # Matches exact signature studio angle: facing slightly right with sculpted left titanium rail
    ry, rx, rz = 21.5, 2.5, -0.6
    phone_html = build_phone_markup(data_uri, top_strip_uri, top_hex, edge_dir=-1)
    reflected_html = build_phone_markup(
        data_uri,
        top_strip_uri,
        top_hex,
        edge_dir=-1,
        extra_style="box-shadow: inset 0 0 0 1px rgba(255,255,255,0.2);",
    )

    html = f"""<!DOCTYPE html>
<html>
<head>
<style>
{SHARED_PHONE_CSS}
body {{
  width: 540px;
  height: 960px;
  display: flex;
  align-items: center;
  justify-content: center;
  background:
    radial-gradient(ellipse 90% 55% at 58% 45%, #5632ac 0%, #44278d 42%, #372572 78%, #312361 100%);
}}
.studio-glow {{
  position: absolute;
  width: 520px;
  height: 620px;
  left: 52%;
  top: 45%;
  transform: translate(-50%, -50%);
  border-radius: 50%;
  background: radial-gradient(circle, rgba(139, 92, 246, 0.28) 0%, rgba(91, 33, 182, 0.0) 70%);
  pointer-events: none;
}}
/* Signature lighter lavender reflective tabletop surface at bottom ~19% */
.floor-plane {{
  position: absolute;
  bottom: 0;
  left: 0;
  right: 0;
  height: 185px;
  background: linear-gradient(
    180deg,
    rgba(116, 97, 163, 0.0) 0%,
    rgba(116, 97, 163, 0.85) 14%,
    #715fa3 45%,
    #7965ac 100%
  );
}}
.floor-horizon-sheen {{
  position: absolute;
  bottom: 158px;
  left: 0;
  right: 0;
  height: 18px;
  background: linear-gradient(180deg, rgba(167, 139, 250, 0.0), rgba(196, 181, 253, 0.14), rgba(116, 97, 163, 0.0));
  pointer-events: none;
}}
.floor-shadow {{
  position: absolute;
  bottom: 42px;
  left: 51%;
  transform: translateX(-50%);
  width: 400px;
  height: 44px;
  border-radius: 50%;
  background: radial-gradient(ellipse, rgba(24, 11, 56, 0.45) 0%, rgba(24, 11, 56, 0.0) 72%);
}}
/* Tight hero framing filling ~90% portrait height */
.stage {{
  position: relative;
  margin-left: 16px;
  margin-top: -46px;
  transform-style: preserve-3d;
  --phone-w: 406px;
  --phone-h: 858px;
  --bezel-r: 62px;
  --bezel-pad: 10px;
  --status-h: 34px;
  --status-fs: 12px;
  --di-w: 88px;
  --di-h: 24px;
}}
.hero-tilt {{
  transform: perspective(1550px) rotateY({ry}deg) rotateX({rx}deg) rotateZ({rz}deg);
}}
.reflection-wrap {{
  position: absolute;
  top: 866px;
  left: 0;
  width: 406px;
  height: 858px;
  transform: perspective(1550px) scaleY(-1) rotateY({ry}deg) rotateX({-rx}deg) rotateZ({-rz}deg);
  opacity: 0.20;
  filter: blur(2.2px);
  -webkit-mask-image: linear-gradient(to top, rgba(0,0,0,0.8) 0%, rgba(0,0,0,0.0) 14%);
  mask-image: linear-gradient(to top, rgba(0,0,0,0.8) 0%, rgba(0,0,0,0.0) 14%);
  pointer-events: none;
}}
</style>
</head>
<body>
  <div class="studio-glow"></div>
  <div class="floor-plane"></div>
  <div class="floor-horizon-sheen"></div>
  <div class="floor-shadow"></div>
  <div class="stage">
    <div class="hero-tilt">{phone_html}</div>
    <div class="reflection-wrap">{reflected_html}</div>
  </div>
</body>
</html>"""
    page.set_viewport_size({"width": 540, "height": 960})
    page.set_content(html, wait_until="load")
    page.screenshot(path=str(out_path))


def render_isometric_grid_4k(page, out_path: Path, encoded_screens: List[Tuple[str, str, str, str]]):
    """
    Renders a crisp 3840x2160 (1920x1080 CSS @ 2x DPR) diagonal isometric 3D showcase
    displaying ALL 15 screens tiled in angled perspective rows.
    """
    # Order screens diagonally so key flagship screens sit right in the visual sweet spot:
    # 3 staggered columns/rows tiled at -24deg diagonal tilt + 3D perspective
    rows = [
        [encoded_screens[3], encoded_screens[0], encoded_screens[1], encoded_screens[2], encoded_screens[12]],
        [encoded_screens[4], encoded_screens[5], encoded_screens[13], encoded_screens[6], encoded_screens[9]],
        [encoded_screens[7], encoded_screens[8], encoded_screens[14], encoded_screens[10], encoded_screens[11]],
    ]

    rows_html = []
    for r_idx, row in enumerate(rows):
        offset_x = (r_idx - 1) * 145
        cards_html = []
        for idx, (fname, data_uri, top_strip_uri, top_hex) in enumerate(row):
            z_lift = 10 if (r_idx == 1 and idx in (1, 2)) else 0
            cards_html.append(
                f'<div class="tile" style="transform: translateZ({z_lift}px);">'
                + build_phone_markup(
                    data_uri,
                    top_strip_uri,
                    top_hex,
                    edge_dir=-1,
                )
                + "</div>"
            )
        rows_html.append(
            f'<div class="iso-row" style="transform: translateX({offset_x}px);">{"".join(cards_html)}</div>'
        )

    html = f"""<!DOCTYPE html>
<html>
<head>
<style>
{SHARED_PHONE_CSS}
body {{
  width: 1920px;
  height: 1080px;
  overflow: hidden;
  display: flex;
  align-items: center;
  justify-content: center;
  background:
    radial-gradient(ellipse 75% 75% at 50% 48%, #7330d9 0%, #3d1680 44%, #180838 84%, #0d0421 100%);
}}
.ambient-orb-1 {{
  position: absolute;
  width: 1100px;
  height: 1100px;
  left: -180px;
  top: -260px;
  border-radius: 50%;
  background: radial-gradient(circle, rgba(168, 85, 247, 0.34), transparent 70%);
}}
.ambient-orb-2 {{
  position: absolute;
  width: 1000px;
  height: 1000px;
  right: -180px;
  bottom: -300px;
  border-radius: 50%;
  background: radial-gradient(circle, rgba(59, 130, 246, 0.28), transparent 70%);
}}
.iso-plane {{
  --phone-w: 288px;
  --phone-h: 604px;
  --bezel-r: 46px;
  --bezel-pad: 9px;
  --status-h: 25px;
  --status-fs: 9px;
  --di-w: 64px;
  --di-h: 17px;
  --home-h: 13px;
  display: flex;
  flex-direction: column;
  gap: 36px;
  transform: perspective(2200px) rotateX(22deg) rotateY(-18deg) rotateZ(-14deg) scale(1.03);
  transform-style: preserve-3d;
}}
.iso-row {{
  display: flex;
  flex-direction: row;
  gap: 34px;
  transform-style: preserve-3d;
}}
.tile {{
  transform-style: preserve-3d;
}}
</style>
</head>
<body>
  <div class="ambient-orb-1"></div>
  <div class="ambient-orb-2"></div>
  <div class="iso-plane">
    {"".join(rows_html)}
  </div>
</body>
</html>"""
    page.set_viewport_size({"width": 1920, "height": 1080})
    page.set_content(html, wait_until="load")
    page.screenshot(path=str(out_path))


def render_fanned_hero_4k(
    page,
    out_path: Path,
    selected_screens: List[Tuple[str, str, str, str]],
    bg_css: str,
):
    """
    Renders a 3840x2160 5-phone or 7-phone symmetric 3D fanned hero showcase.
    """
    n = len(selected_screens)
    mid = n // 2
    phones_markup = []
    for i, (_, data_uri, top_strip_uri, top_hex) in enumerate(selected_screens):
        offset = i - mid
        dist = abs(offset)
        tx = offset * (238 if n == 5 else 192)
        ty = dist * 24
        tz = -dist * 95
        ry = -offset * (14 if n == 5 else 11)
        rx = 5.0
        rz = offset * 1.4
        scale = 1.0 - dist * 0.06
        z_index = 20 - dist
        edge_dir = -1 if offset < 0 else (1 if offset > 0 else 0)

        inner = build_phone_markup(
            data_uri, top_strip_uri, top_hex, edge_dir=edge_dir
        )
        phones_markup.append(
            f"""
            <div class="fan-slot" style="
              z-index:{z_index};
              transform: translate3d({tx}px, {ty}px, {tz}px) perspective(2100px) rotateY({ry}deg) rotateX({rx}deg) rotateZ({rz}deg) scale({scale});
            ">{inner}</div>
            """
        )

    html = f"""<!DOCTYPE html>
<html>
<head>
<style>
{SHARED_PHONE_CSS}
body {{
  width: 1920px;
  height: 1080px;
  display: flex;
  align-items: center;
  justify-content: center;
  overflow: hidden;
  background: {bg_css};
}}
.floor-glow {{
  position: absolute;
  bottom: 0;
  left: 0;
  right: 0;
  height: 175px;
  background: linear-gradient(180deg, rgba(167, 110, 255, 0.0) 0%, rgba(124, 58, 237, 0.14) 24%, rgba(20, 8, 48, 0.88) 58%, #0a0319 100%);
}}
.fan-stage {{
  position: relative;
  width: 1920px;
  height: 920px;
  margin-top: -35px;
  display: flex;
  align-items: center;
  justify-content: center;
  transform-style: preserve-3d;
  --phone-w: 365px;
  --phone-h: 765px;
  --bezel-r: 56px;
  --bezel-pad: 11px;
  --status-h: 32px;
  --status-fs: 11px;
  --di-w: 80px;
  --di-h: 22px;
  --home-h: 16px;
}}
.fan-slot {{
  position: absolute;
  transform-style: preserve-3d;
}}
</style>
</head>
<body>
  <div class="floor-glow"></div>
  <div class="fan-stage">
    {"".join(phones_markup)}
  </div>
</body>
</html>"""
    page.set_viewport_size({"width": 1920, "height": 1080})
    page.set_content(html, wait_until="load")
    page.screenshot(path=str(out_path))


def build_contact_sheet(phone_paths: List[Tuple[Path, str]], out_path: Path):
    """Builds a 3000x1920 (5 cols x 3 rows) HD preview collage of all 15 tilted phones."""
    cols, rows = 5, 3
    tile_w, tile_h = 560, 620
    pad = 24
    canvas_w = cols * tile_w + (cols + 1) * pad
    canvas_h = rows * tile_h + (rows + 1) * pad
    sheet = Image.new("RGB", (canvas_w, canvas_h), (24, 9, 54))
    draw = ImageDraw.Draw(sheet)

    try:
        font = ImageFont.truetype(r"C:\Windows\Fonts\segoeuib.ttf", 26)
    except Exception:
        font = ImageFont.load_default()

    for idx, (p_path, label) in enumerate(phone_paths):
        r, c = divmod(idx, cols)
        x = pad + c * (tile_w + pad)
        y = pad + r * (tile_h + pad)
        img = Image.open(p_path).convert("RGB")
        img.thumbnail((tile_w, tile_h - 42), Image.Resampling.LANCZOS)
        paste_x = x + (tile_w - img.width) // 2
        paste_y = y + (tile_h - 42 - img.height) // 2
        sheet.paste(img, (paste_x, paste_y))
        text_bbox = draw.textbbox((0, 0), label, font=font)
        tw = text_bbox[2] - text_bbox[0]
        draw.text(
            (x + (tile_w - tw) // 2, y + tile_h - 36),
            label,
            fill=(235, 228, 255),
            font=font,
        )

    sheet.save(out_path, "JPEG", quality=95)


def main():
    PHONES_DIR.mkdir(parents=True, exist_ok=True)
    ARTIFACT_DIR.mkdir(parents=True, exist_ok=True)

    print("1/4 Enhancing all 15 screenshots to HD crispness...")
    encoded: List[Tuple[str, str, str, str]] = []
    for out_name, upload_name, label in SCREENS:
        src = USER_UPLOAD_DIR / upload_name
        uri, strip_uri, top_hex = enhance_screenshot_to_hd(src)
        encoded.append((out_name, uri, strip_uri, top_hex))
        print(f"   Enhanced {out_name} <- {upload_name} ({top_hex})")

    exe_path = next((c for c in CHROME_CANDIDATES if Path(c).exists()), None)
    with sync_playwright() as p:
        launch_kwargs = {"headless": True}
        if exe_path:
            launch_kwargs["executable_path"] = exe_path
        browser = p.chromium.launch(**launch_kwargs)
        # 3x DPR for crisp 1620x2880 (2.5K/HD+) individual separate phones
        phone_context = browser.new_context(device_scale_factor=3)
        phone_page = phone_context.new_page()

        print("2/4 Rendering 15 separate HD (1620x2880) tilted Titanium phones...")
        phone_outputs: List[Tuple[Path, str]] = []
        for idx, (out_name, _, label) in enumerate(SCREENS):
            _, uri, strip_uri, top_hex = encoded[idx]
            dst = PHONES_DIR / out_name
            render_single_tilted_phone(phone_page, dst, uri, strip_uri, top_hex)
            phone_outputs.append((dst, label))
            print(f"   Rendered {dst.name}")
        phone_context.close()

        # 2x DPR at 1920x1080 = 3840x2160 4K UHD hero banners
        context = browser.new_context(device_scale_factor=2)
        page = context.new_page()

        print("3/4 Rendering 4K UHD Isometric Tilt Showcase (3840x2160)...")
        hero_iso = EXPORT_DIR / "Hero-Isometric-Tilt-Grid-4K.png"
        render_isometric_grid_4k(page, hero_iso, encoded)

        print("4/4 Rendering 4K UHD Fanned 3D Hero Mockups (3840x2160)...")
        hero_fan_flagship = EXPORT_DIR / "Hero-Fanned-Flagship-4K.png"
        flagship_picks = [
            encoded[2],   # My Orders
            encoded[1],   # Tables
            encoded[3],   # Dashboard
            encoded[0],   # POS Billing (Center!)
            encoded[5],   # Loyalty
            encoded[12],  # Table QR
            encoded[13],  # AI Chat Agent
        ]
        render_fanned_hero_4k(
            page,
            hero_fan_flagship,
            flagship_picks,
            "radial-gradient(ellipse 90% 70% at 50% 40%, #863df0 0%, #4b1d95 48%, #1d093f 85%, #0d0322 100%)",
        )

        hero_fan_growth = EXPORT_DIR / "Hero-Growth-WhatsApp-QR-4K.png"
        growth_picks = [
            encoded[6],   # Campaigns
            encoded[14],  # WhatsApp Meta Partner
            encoded[12],  # Table QR (Center!)
            encoded[13],  # AI Chat Agent
            encoded[8],   # Cashback
        ]
        render_fanned_hero_4k(
            page,
            hero_fan_growth,
            growth_picks,
            "radial-gradient(ellipse 90% 70% at 50% 40%, #1d4ed8 0%, #312e81 48%, #160c3d 84%, #09051f 100%)",
        )

        browser.close()

    preview_path = EXPORT_DIR / "Preview-All-15-HD.jpg"
    build_contact_sheet(phone_outputs, preview_path)

    zip_path = EXPORT_DIR / "Apna-POS-Tilt-HD.zip"
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
        for f in [hero_iso, hero_fan_flagship, hero_fan_growth, preview_path]:
            zf.write(f, f.name)
        for p_out, _ in phone_outputs:
            zf.write(p_out, f"Phones/{p_out.name}")

    # Copy all 15 separate phone renders + hero showcases to Artifact directory for user review
    for asset in [hero_iso, hero_fan_flagship, hero_fan_growth, preview_path, *(p_out for p_out, _ in phone_outputs)]:
        target = ARTIFACT_DIR / f"tilt_hd_{asset.name}"
        target.write_bytes(asset.read_bytes())

    print("DONE! Exports saved to:", EXPORT_DIR)


if __name__ == "__main__":
    main()
