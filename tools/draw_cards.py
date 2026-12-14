"""Draws the card art: writes art/cards/<spirit>/*.svg (each card's scene with that spirit's figure), one frame
per element (art/cards/frame_*.svg) and the select-screen portraits (art/spirits/*.svg).
    python3 tools/draw_cards.py art/cards && sh tools/bake_cards.sh && godot --headless --import
The text (name, cost, rules, flavor, number) is drawn by the HUD over the frame; nothing here is card rules."""
import math, os, random, subprocess, sys

OUT = sys.argv[1]
FIG = sys.argv[2] if len(sys.argv) > 2 else "moss"  # whose figure the scenes show
W, H = 264, 208  # art window, in frame units (baked at 2x)

DEFS = f"""
<filter id="barkTex" x="-10%" y="-10%" width="120%" height="120%">
  <feTurbulence type="fractalNoise" baseFrequency="0.55 0.03" numOctaves="4" seed="5" result="n"/>
  <feDiffuseLighting in="n" surfaceScale="2.6" lighting-color="#ffffff" result="l"><feDistantLight azimuth="300" elevation="38"/></feDiffuseLighting>
  <feComposite in="l" in2="SourceGraphic" operator="arithmetic" k1="1.35" k2="0" k3="0" k4="0" result="m"/>
  <feComposite in="m" in2="SourceGraphic" operator="in"/></filter>
<filter id="mossTex" x="-10%" y="-10%" width="120%" height="120%">
  <feTurbulence type="fractalNoise" baseFrequency="0.4" numOctaves="3" seed="8" result="n"/>
  <feDiffuseLighting in="n" surfaceScale="2" lighting-color="#ffffff" result="l"><feDistantLight azimuth="300" elevation="50"/></feDiffuseLighting>
  <feComposite in="l" in2="SourceGraphic" operator="arithmetic" k1="1.3" k2="0" k3="0" k4="0" result="m"/>
  <feComposite in="m" in2="SourceGraphic" operator="in"/></filter>
<filter id="rockTex" x="-5%" y="-5%" width="110%" height="110%">
  <feTurbulence type="fractalNoise" baseFrequency="0.09" numOctaves="5" seed="12" result="n"/>
  <feDiffuseLighting in="n" surfaceScale="3.5" lighting-color="#ffffff" result="l"><feDistantLight azimuth="20" elevation="35"/></feDiffuseLighting>
  <feComposite in="l" in2="SourceGraphic" operator="arithmetic" k1="1.25" k2="0" k3="0" k4="0" result="m"/>
  <feComposite in="m" in2="SourceGraphic" operator="in"/></filter>
<filter id="grassTex" x="0" y="0" width="100%" height="100%">
  <feTurbulence type="fractalNoise" baseFrequency="0.25 0.9" numOctaves="3" seed="15" result="n"/>
  <feDiffuseLighting in="n" surfaceScale="1.8" lighting-color="#ffffff" result="l"><feDistantLight azimuth="270" elevation="55"/></feDiffuseLighting>
  <feComposite in="l" in2="SourceGraphic" operator="arithmetic" k1="1.2" k2="0" k3="0" k4="0" result="m"/>
  <feComposite in="m" in2="SourceGraphic" operator="in"/></filter>
<filter id="soilTex" x="0" y="0" width="100%" height="100%">
  <feTurbulence type="fractalNoise" baseFrequency="0.15 0.3" numOctaves="4" seed="17" result="n"/>
  <feDiffuseLighting in="n" surfaceScale="2.4" lighting-color="#ffffff" result="l"><feDistantLight azimuth="270" elevation="45"/></feDiffuseLighting>
  <feComposite in="l" in2="SourceGraphic" operator="arithmetic" k1="1.3" k2="0" k3="0" k4="0" result="m"/>
  <feComposite in="m" in2="SourceGraphic" operator="in"/></filter>
<filter id="ripple" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.012 0.16" numOctaves="3" seed="11" result="n"/>
  <feColorMatrix in="n" type="matrix" values="0 0 0 0 0.82  0 0 0 0 0.92  0 0 0 0 1  2.2 0 0 0 -1.25" result="w"/>
  <feComposite in="w" in2="SourceGraphic" operator="in"/></filter>
<filter id="foam" x="-20%" y="-50%" width="140%" height="200%"><feTurbulence type="fractalNoise" baseFrequency="0.18" numOctaves="3" seed="4" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="7" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="wobble" x="-30%" y="-10%" width="160%" height="120%"><feTurbulence type="fractalNoise" baseFrequency="0.05" numOctaves="2" seed="6" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="5" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="pour" x="-30%" y="-10%" width="160%" height="120%"><feTurbulence type="fractalNoise" baseFrequency="0.035 0.08" numOctaves="2" seed="9" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="10" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="paint" x="-10%" y="-10%" width="120%" height="120%"><feTurbulence type="fractalNoise" baseFrequency="0.06" numOctaves="3" seed="2" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="2.5" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="fog" x="-30%" y="-60%" width="160%" height="220%"><feTurbulence type="fractalNoise" baseFrequency="0.02 0.06" numOctaves="4" seed="7" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="26" xChannelSelector="R" yChannelSelector="G" result="d"/><feGaussianBlur in="d" stdDeviation="4"/></filter>
<filter id="dust" x="-40%" y="-60%" width="180%" height="220%"><feTurbulence type="fractalNoise" baseFrequency="0.05" numOctaves="4" seed="19" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="16" xChannelSelector="R" yChannelSelector="G" result="d"/><feGaussianBlur in="d" stdDeviation="2.5"/></filter>
<filter id="grain"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed="3"/>
  <feColorMatrix values="0 0 0 0 0.5  0 0 0 0 0.5  0 0 0 0 0.5  0 0 0 0.10 0"/></filter>
<filter id="glow" x="-200%" y="-200%" width="500%" height="500%"><feGaussianBlur stdDeviation="2.2"/></filter>
<filter id="glowBig" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="7"/></filter>
<filter id="blur1" x="-5%" y="-5%" width="110%" height="110%"><feGaussianBlur stdDeviation="1.1"/></filter>
<filter id="haze" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="3"/></filter>
<radialGradient id="vignette" cx="0.5" cy="0.45" r="0.75"><stop offset="0.55" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity="0.6"/></radialGradient>
<linearGradient id="bark" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#1d1410"/><stop offset="0.5" stop-color="#5a3f2d"/><stop offset="0.8" stop-color="#6c5240"/><stop offset="1" stop-color="#3b2b20"/></linearGradient>
"""

R = random.Random(7)


def rnd(a, b):
    return R.uniform(a, b)


# --- the spirit -------------------------------------------------------------------------------

ARMS = {  # shoulders at (+-26, -100); each pose: left arm path, left hand, right arm path, right hand
    "down": ("M-26 -100 C-44 -90 -54 -66 -58 -32 L-48 -30 C-44 -60 -36 -80 -20 -90Z", (-54, -28),
             "M26 -100 C44 -90 54 -66 58 -32 L48 -30 C44 -60 36 -80 20 -90Z", (54, -28)),
    "cup": ("M-26 -100 C-44 -98 -56 -108 -62 -122 L-54 -126 C-48 -114 -38 -108 -22 -110Z", (-60, -128),
            "M26 -100 C44 -98 56 -108 62 -122 L54 -126 C48 -114 38 -108 22 -110Z", (60, -128)),
    "raise": ("M-26 -102 C-40 -116 -48 -136 -50 -160 L-40 -162 C-38 -140 -31 -122 -18 -110Z", (-45, -161),
              "M26 -102 C40 -116 48 -136 50 -160 L40 -162 C38 -140 31 -122 18 -110Z", (45, -161)),
    "reach": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
              "M26 -102 C46 -104 66 -100 86 -94 L86 -84 C66 -88 46 -90 22 -90Z", (90, -89)),
    "touch": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
              "M26 -100 C40 -82 48 -50 52 -12 L44 -10 C40 -48 34 -76 20 -90Z", (49, -8)),
    "rest": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
             "M26 -100 C36 -86 40 -68 40 -50 L32 -50 C32 -66 28 -82 20 -92Z", (36, -47)),
}
TORSO = "M-24 0 C-20 -20 -17 -40 -19 -60 C-22 -80 -33 -94 -33 -104 C-31 -110 -21 -113 -14 -114 L14 -114 C21 -113 31 -110 33 -104 C33 -94 22 -80 19 -60 C17 -40 20 -20 24 0Z"
RIM = "M32 -98 C31 -92 22 -80 19 -60 C17 -40 20 -20 24 0"  # the right edge; mirrored for light from the left
RUNES = {
    "water": '<path d="M0 -92 C4 -86 6 -82 6 -78 C6 -74 3 -71 0 -71 C-3 -71 -6 -74 -6 -78 C-6 -82 -4 -86 0 -92Z M-3 -78 C-1 -75 1 -75 3 -78"/>',
    "growth": '<path d="M0 -70 C-8 -76 -8 -86 0 -93 C8 -86 8 -76 0 -70Z M0 -70 L0 -90"/>',
    "stone": '<path d="M-6 -90 L-1 -84 L-4 -79 L2 -73 M5 -90 L1 -84"/><circle cx="0" cy="-81" r="11"/>',
    "bloom": '<circle cx="0" cy="-81" r="2.2"/><path d="M0 -84 C-3 -92 3 -92 0 -84 M3 -81 C11 -84 11 -78 3 -81 M0 -78 C3 -70 -3 -70 0 -78 M-3 -81 C-11 -78 -11 -84 -3 -81"/>',
    "mist": '<path d="M-7 -84 C-7 -90 3 -91 5 -85 C7 -79 -1 -76 -3 -80 C-4 -83 0 -85 1 -82 M-8 -74 C-2 -71 4 -71 9 -75"/>',
}


def spirit(*a, **k):
    """The figure of the spirit the cards are drawn for (FIG)."""
    return {"moss": moss, "tide": tide, "cairn": cairn}[FIG](*a, **k)


def _shade(light, rim):
    """A left-to-right shading gradient for a figure lit from `light` with a `rim` colour: (id, svg)."""
    sh = {"right": ("0.55", "0", "0.12", "0.55"), "left": ("0.55", "0", "0.12", "0.55"), "back": ("0.45", "0.15", "0", "0.25")}[light]
    flip = ' gradientTransform="translate(1 0) scale(-1 1)"' if light == "left" else ''
    gid = f"shade{R.randint(0, 1 << 30)}"  # one draw from R per figure, so the scene around it is the same for every spirit
    return gid, (f'<linearGradient id="{gid}" x1="0" y1="0" x2="1" y2="0"{flip}><stop offset="0" stop-color="#000" stop-opacity="{sh[0]}"/>'
                 f'<stop offset="0.45" stop-color="#000" stop-opacity="{sh[1]}"/><stop offset="0.8" stop-color="{rim}" stop-opacity="{sh[2]}"/>'
                 f'<stop offset="1" stop-color="{rim}" stop-opacity="{sh[3]}"/></linearGradient>')


def _arm_at(arm, t):
    """The point at t along an ARMS arm's first curve (its outer edge, from the shoulder)."""
    n = [float(v) for v in arm.replace("M", " ").replace("C", " ").split()[:8]]
    p = [(n[0], n[1]), (n[2], n[3]), (n[4], n[5]), (n[6], n[7])]
    u = 1 - t
    return tuple(u**3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t**3 * d for a, b, c, d in zip(*p))


def _rune(element, rune_col, y=-81):
    return (f'<circle cx="0" cy="{y}" r="12" fill="{rune_col}" opacity="0.55" filter="url(#glowBig)"/>'
            f'<g transform="translate(0 {y + 81})" fill="none" stroke="#fffbea" stroke-width="1.3" stroke-linecap="round" opacity="0.95">{RUNES[element]}</g>')


def tide(x, y, s, pose, element, eyes=1.0, light="right", rim="#d8eeff", rune_col="#9fe0ff", ident=""):
    """Tide: a figure of moving water, a wave curling over its head, foam at the shoulders, eyes like sea
    light, drips from its hands and a swirl of water for feet; same poses and lighting as Moss's."""
    la, lh, ra, rh = ARMS[pose]
    q = random.Random(f"tide{x}{y}{pose}")
    g = f'<g transform="translate({x} {y}) scale({s})"' + (f' id="{ident}"' if ident else '') + '>'
    gid, grad = _shade(light, rim)
    g += grad + ('<linearGradient id="tideBody" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#c4ecff"/>'
                 '<stop offset="0.35" stop-color="#4c9fd2"/><stop offset="1" stop-color="#174c78"/></linearGradient>')
    lit_x = -1 if light == "left" else 1
    # the swirl it stands in
    g += '<ellipse cx="0" cy="4" rx="50" ry="8" fill="#5fb4e6" opacity="0.45"/>'
    g += '<path filter="url(#foam)" fill="none" stroke="#eaf8ff" stroke-width="2" stroke-linecap="round" opacity="0.8" d="M-46 5 C-30 -2 -14 10 0 3 C14 -4 30 10 46 3 M-28 10 C-14 6 -4 13 10 9"/>'
    for arm in (la, ra):
        g += f'<path d="{arm}" fill="url(#tideBody)" filter="url(#pour)" opacity="0.92"/><path d="{arm}" fill="url(#{gid})" opacity="0.6"/>'
        g += f'<path d="{arm}" fill="#fff" filter="url(#ripple)" opacity="0.2"/>'
    g += f'<path d="{TORSO}" fill="url(#tideBody)" filter="url(#pour)" opacity="0.94"/><path d="{TORSO}" fill="url(#{gid})"/>'
    g += f'<path d="{TORSO}" fill="#fff" filter="url(#ripple)" opacity="0.22"/>'
    # water pouring out of its base into the swirl
    g += '<path fill="url(#tideBody)" filter="url(#pour)" opacity="0.9" d="M-22 -14 C-26 -4 -36 2 -50 4 C-38 8 -24 8 -14 2 C-6 6 6 6 14 2 C24 8 38 8 50 4 C36 2 26 -4 22 -14Z"/>'
    g += '<path filter="url(#foam)" fill="none" stroke="#f2fbff" stroke-width="1.4" opacity="0.75" d="M-46 4 C-34 1 -26 -3 -21 -10 M46 4 C34 1 26 -3 21 -10"/>'
    # currents rising through the body
    g += '<path fill="none" stroke="#e6f7ff" stroke-width="1.2" stroke-linecap="round" opacity="0.55" d="M-10 -4 C-14 -30 -4 -50 -10 -76 C-13 -90 -8 -100 -12 -108 M6 -6 C10 -34 2 -56 8 -80 C10 -92 6 -100 10 -110 M-2 -30 C2 -46 -2 -60 1 -70"/>'
    sides = ["right", "left"] if light == "back" else [light]
    for side in sides:
        m = "" if side == "right" else ' transform="scale(-1 1)"'
        g += f'<path d="{RIM}"{m} fill="none" stroke="{rim}" stroke-width="1.6" opacity="{0.55 if light == "back" else 0.9}"/>'
    # spray and drips from the hands
    for hx, hy in (lh, rh):
        g += f'<circle cx="{hx}" cy="{hy}" r="7" fill="#bfe9ff" opacity="0.5" filter="url(#glow)"/>'
        for k in range(4):
            dx, dy = q.uniform(-7, 7), q.uniform(6, 26)
            g += f'<path d="M{hx+dx:.1f} {hy+dy-3:.1f} c1.6 2 2.2 3 2.2 4 a2.2 2.2 0 0 1 -4.4 0 c0 -1 .6 -2 2.2 -4z" fill="#d8f3ff" opacity="{q.uniform(0.5, 0.9):.2f}"/>'
        for k in range(3):
            a = q.uniform(0, 2 * math.pi)
            g += f'<circle cx="{hx + 9*math.cos(a):.1f}" cy="{hy + 9*math.sin(a):.1f}" r="1.4" fill="#f2fbff" opacity="0.8"/>'
    # foam collar
    g += '<path filter="url(#foam)" fill="#eef9ff" opacity="0.85" d="M-32 -92 C-28 -112 -12 -118 0 -116 C12 -118 28 -112 32 -92 C24 -100 14 -103 0 -102 C-14 -103 -24 -100 -32 -92Z"/>'
    # kelp hanging from the collar
    for kx, ky, l in ((-28, -96, 22), (-18, -102, 30), (-8, -103, 18), (9, -103, 24), (19, -101, 32), (28, -96, 20)):
        g += f'<path d="M{kx} {ky} c3 {l*0.3:.1f} -3 {l*0.6:.1f} 1 {l}" fill="none" stroke="#4f7a3a" stroke-width="2" stroke-linecap="round" opacity="0.9"/>'
    # the wave curling over its head
    g += f'<g transform="scale({lit_x} 1)"><path fill="url(#tideBody)" filter="url(#wobble)" d="M-16 -140 C-24 -166 -6 -192 20 -186 C36 -182 40 -166 30 -160 C22 -156 16 -163 21 -168 C12 -172 2 -164 4 -144Z"/>'
    g += '<path filter="url(#foam)" fill="none" stroke="#f4fcff" stroke-width="2.4" stroke-linecap="round" d="M-18 -160 C-14 -180 6 -190 22 -186 C34 -182 38 -168 31 -161"/>'
    g += '<path fill="none" stroke="#ffffff" stroke-width="1" opacity="0.7" d="M-10 -150 C-10 -166 2 -178 16 -178"/></g>'
    # hood, face, eyes
    g += '<path fill="#123a5e" d="M-19 -108 C-25 -128 -15 -148 0 -151 C15 -148 25 -128 19 -108Z"/>'
    g += f'<path transform="scale({lit_x} 1)" fill="none" stroke="{rim}" stroke-width="1.1" opacity="0.8" d="M3 -150 C15 -147 25 -128 19 -108"/>'
    g += '<path fill="#2e6f9e" d="M-9 -129 C-8 -138 8 -138 9 -129 C10 -121 5 -115 0 -113 C-5 -115 -10 -121 -9 -129Z"/>'
    g += f'<path transform="scale({-lit_x} 1)" fill="#000" opacity="0.3" d="M-9 -129 C-8 -138 0 -138 0 -138 L0 -113 C-5 -115 -10 -121 -9 -129Z"/>'
    for ex in (-4.6, 4.6):
        g += f'<circle cx="{ex}" cy="-127" r="{4+2*eyes}" fill="#7fe6ff" opacity="0.85" filter="url(#glow)"/><circle cx="{ex}" cy="-127" r="{1.5+0.5*eyes}" fill="#f4feff"/>'
    return g + _rune(element, rune_col) + '</g>'


def cairn(x, y, s, pose, element, eyes=1.0, light="right", rim="#d8eeff", rune_col="#9fe0ff", ident=""):
    """Cairn: a figure of stacked stone, moss on its ledges, embers glowing in the seams, a crown of
    balanced pebbles and a slit of light for a face; same poses and lighting as Moss's."""
    la, lh, ra, rh = ARMS[pose]
    q = random.Random(f"cairn{x}{y}{pose}")
    g = f'<g transform="translate({x} {y}) scale({s})"' + (f' id="{ident}"' if ident else '') + '>'
    gid, grad = _shade(light, rim)
    g += grad + ('<radialGradient id="stone" cx="0.4" cy="0.3" r="0.8"><stop offset="0" stop-color="#9c938a"/>'
                 '<stop offset="0.6" stop-color="#6b625a"/><stop offset="1" stop-color="#3a342f"/></radialGradient>')
    lit_x = -1 if light == "left" else 1

    def stone(cx, cy, rx, ry, rot=0.0, moss=False):
        t = f' transform="rotate({rot:.1f} {cx:.1f} {cy:.1f})"'
        out = f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx:.1f}" ry="{ry:.1f}"{t} fill="url(#stone)" filter="url(#rockTex)"/>'
        out += f'<ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx:.1f}" ry="{ry:.1f}"{t} fill="url(#{gid})" opacity="0.8"/>'
        out += f'<path d="M{cx - rx*0.8:.1f} {cy + ry*0.55:.1f} Q{cx:.1f} {cy + ry*1.05:.1f} {cx + rx*0.8:.1f} {cy + ry*0.55:.1f}"{t} fill="none" stroke="#1a1512" stroke-width="1.2" opacity="0.6"/>'
        if moss:
            out += f'<path{t} filter="url(#mossTex)" fill="#55753c" d="M{cx - rx*0.7:.1f} {cy - ry*0.55:.1f} Q{cx:.1f} {cy - ry*1.25:.1f} {cx + rx*0.6:.1f} {cy - ry*0.6:.1f} Q{cx:.1f} {cy - ry*0.75:.1f} {cx - rx*0.7:.1f} {cy - ry*0.55:.1f}Z"/>'
        return out

    def seam(cy, w):
        return (f'<path d="M{-w} {cy} Q0 {cy + 3} {w} {cy}" fill="none" stroke="#ffb347" stroke-width="3" opacity="0.7" filter="url(#glow)"/>'
                f'<path d="M{-w} {cy} Q0 {cy + 3} {w} {cy}" fill="none" stroke="#ffe2a8" stroke-width="0.9"/>')

    # the boulder it stands on, and pebbles
    g += '<ellipse cx="0" cy="3" rx="44" ry="6" fill="#000" opacity="0.3"/>'
    for px, py, r in ((-40, 4, 4), (-30, 7, 3), (36, 5, 4.5), (46, 8, 2.5)):
        g += stone(px, py, r * 1.3, r)
    # arms: stones along each arm, a fist of pebbles at the hand
    for arm, (hx, hy) in ((la, lh), (ra, rh)):
        for t, r in ((0.15, 10), (0.45, 8.5), (0.75, 7.5)):
            ax, ay = _arm_at(arm, t)
            g += stone(ax, ay, r, r * 0.8, q.uniform(-30, 30), moss=(t == 0.15))
        g += stone(hx, hy, 7, 6, q.uniform(-20, 20))
        for k in range(3):
            a = math.atan2(hy + 100, hx - (26 if hx > 0 else -26)) + (k - 1) * 0.55
            g += stone(hx + 8 * math.cos(a), hy + 8 * math.sin(a), 2.6, 2.1)
    # the stack
    for cx, cy, rx, ry, rot, m in ((0, -12, 27, 13, 3, False), (-2, -36, 23, 12, -4, True), (1, -59, 20, 12, 5, False),
                                   (0, -84, 25, 14, -2, True), (0, -104, 31, 9, 2, True)):
        g += stone(cx, cy, rx, ry, rot, m)
    for cy, w in ((-25, 16), (-48, 13), (-71, 13), (-96, 17)):
        g += seam(cy, w)
    sides = ["right", "left"] if light == "back" else [light]
    for side in sides:
        m = "" if side == "right" else ' transform="scale(-1 1)"'
        g += f'<path{m} fill="none" stroke="{rim}" stroke-width="1.5" opacity="{0.5 if light == "back" else 0.85}" d="M26 -16 C27 -10 25 -4 22 -1 M24 -40 C24 -34 22 -28 19 -26 M20 -63 C21 -57 19 -51 16 -49 M25 -88 C25 -82 23 -76 20 -73 M30 -106 C31 -102 29 -99 26 -97"/>'
    # the head stone, its slit face, and a crown of balanced pebbles
    g += stone(0, -128, 15, 17, 0)
    g += '<path d="M-10 -128 Q0 -122 10 -128 L10 -125 Q0 -119 -10 -125Z" fill="#1a1210"/>'
    for ex in (-4.6, 4.6):
        g += f'<ellipse cx="{ex}" cy="-126" rx="{3.5+1.5*eyes}" ry="{1.6+0.6*eyes}" fill="#ffb347" opacity="0.85" filter="url(#glow)"/><ellipse cx="{ex}" cy="-126" rx="{1.8+0.4*eyes}" ry="0.9" fill="#fff6d0"/>'
    g += f'<path transform="scale({lit_x} 1)" fill="none" stroke="{rim}" stroke-width="1.1" opacity="0.8" d="M8 -143 C14 -139 16 -130 14 -120"/>'
    for cx, cy, rx, ry, rot in ((1, -150, 9, 5, -6), (-1, -160, 6.5, 4, 8), (1, -168, 4.5, 3, -4)):
        g += stone(cx, cy, rx, ry, rot, moss=(cy == -150))
    g += '<path d="M-3 -171 q1 -6 3 -8 M2 -171 q1 -5 4 -6" stroke="#7fae52" stroke-width="1.4" fill="none" stroke-linecap="round"/>'
    return g + _rune(element, rune_col, -84) + '</g>'


def moss(x, y, s, pose, element, eyes=1.0, light="right", rim="#d8eeff", rune_col="#9fe0ff", ident=""):
    """Moss, the island spirit: bark body with a moss mantle, leafy antlers, ember eyes, a glowing rune of the
    card's element on its chest; lit from `light` (right, left, back) with a `rim` colour."""
    la, lh, ra, rh = ARMS[pose]
    g = f'<g transform="translate({x} {y}) scale({s})"' + (f' id="{ident}"' if ident else '') + '>'
    sh = {"right": ("0.55", "0", "0.12", "0.55"), "left": ("0.55", "0", "0.12", "0.55"), "back": ("0.45", "0.15", "0", "0.25")}[light]
    flip = ' gradientTransform="translate(1 0) scale(-1 1)"' if light == "left" else ''
    gid = f"shade{R.randint(0, 1 << 30)}"
    g += (f'<linearGradient id="{gid}" x1="0" y1="0" x2="1" y2="0"{flip}><stop offset="0" stop-color="#000" stop-opacity="{sh[0]}"/>'
          f'<stop offset="0.45" stop-color="#000" stop-opacity="{sh[1]}"/><stop offset="0.8" stop-color="{rim}" stop-opacity="{sh[2]}"/>'
          f'<stop offset="1" stop-color="{rim}" stop-opacity="{sh[3]}"/></linearGradient>')
    for arm in (la, ra):
        g += f'<path d="{arm}" fill="url(#bark)" filter="url(#barkTex)"/><path d="{arm}" fill="url(#{gid})" opacity="0.7"/>'
    g += f'<path d="{TORSO}" fill="url(#bark)" filter="url(#barkTex)"/><path d="{TORSO}" fill="url(#{gid})"/>'
    g += '<path fill="none" stroke="#120c08" stroke-width="1.1" opacity="0.5" d="M-8 -6 C-10 -40 -9 -70 -14 -104 M6 -4 C8 -40 8 -70 12 -104 M-1 -20 C0 -50 -1 -80 1 -108"/>'
    sides = ["right", "left"] if light == "back" else [light]
    for side in sides:
        m = "" if side == "right" else ' transform="scale(-1 1)"'
        g += f'<path d="{RIM}"{m} fill="none" stroke="{rim}" stroke-width="1.6" opacity="{0.55 if light == "back" else 0.9}"/>'
    # roots for feet
    g += '<path fill="none" stroke="#2e2118" stroke-width="3.2" stroke-linecap="round" d="M-18 -3 C-30 0 -42 4 -54 9 M-12 -2 C-18 4 -24 9 -30 14 M18 -3 C30 0 44 4 56 9 M12 -2 C18 4 26 9 32 14"/>'
    # twig fingers, spread along the arm's direction
    for (sx, sy), (hx, hy) in (((-26, -100), lh), ((26, -100), rh)):
        a = math.atan2(hy - sy, hx - sx)
        g += '<g fill="none" stroke="#3a2a1f" stroke-width="2.2" stroke-linecap="round">'
        for d, l in ((-0.5, 9), (0, 11), (0.5, 9)):
            g += f'<path d="M{hx} {hy} l{l*math.cos(a+d):.1f} {l*math.sin(a+d):.1f}"/>'
        g += '</g>'
    # moss mantle and hanging moss
    g += '<path filter="url(#mossTex)" fill="#4f6d3a" d="M-32 -92 C-28 -112 -12 -118 0 -116 C12 -118 28 -112 32 -92 C24 -100 14 -103 0 -102 C-14 -103 -24 -100 -32 -92Z"/>'
    lit_x = -1 if light == "left" else 1
    g += f'<path fill="#8db35e" opacity="0.6" transform="scale({lit_x} 1)" d="M14 -114 C22 -112 28 -106 30 -98 C24 -104 18 -107 12 -108Z"/>'
    for mx, my in [(-30, -90), (-26, -84), (30, -90), (27, -83), (-12, -101), (10, -100)]:
        g += f'<path d="M{mx} {my} q1 7 -1 13" stroke="#5a7a3e" stroke-width="1.3" fill="none" opacity="0.9"/>'
    # antlers with leaves
    g += '<g fill="none" stroke="#3a2a1f" stroke-width="3.6" stroke-linecap="round">'
    g += '<path d="M-7 -142 C-14 -158 -26 -166 -40 -176 M-22 -161 C-30 -161 -36 -158 -40 -151 M-31 -169 C-33 -176 -32 -182 -28 -188"/>'
    g += '<path d="M7 -142 C14 -158 26 -166 40 -176 M22 -161 C30 -161 36 -158 40 -151 M31 -169 C33 -176 32 -182 28 -188"/></g>'
    g += f'<path transform="scale({lit_x} 1)" fill="none" stroke="{rim}" stroke-width="1" opacity="0.6" d="M8 -143 C15 -158 27 -166 40 -175"/>'
    for lx, ly, r in [(-40, -176, 30), (-40, -151, -20), (-28, -188, 60), (40, -176, -30), (40, -151, 20), (28, -188, -60), (-34, -170, 80), (35, -168, -70)]:
        g += f'<ellipse cx="{lx}" cy="{ly}" rx="4.2" ry="2" transform="rotate({r} {lx} {ly})" fill="#7fae52"/>'
    # hood, face, eyes
    g += '<path fill="#271b14" d="M-19 -108 C-25 -128 -15 -148 0 -151 C15 -148 25 -128 19 -108Z"/>'
    g += f'<path transform="scale({lit_x} 1)" fill="none" stroke="{rim}" stroke-width="1.1" opacity="0.8" d="M3 -150 C15 -147 25 -128 19 -108"/>'
    g += '<path fill="#76593d" filter="url(#barkTex)" d="M-9 -129 C-8 -138 8 -138 9 -129 C10 -121 5 -115 0 -113 C-5 -115 -10 -121 -9 -129Z"/>'
    g += f'<path transform="scale({-lit_x} 1)" fill="#000" opacity="0.35" d="M-9 -129 C-8 -138 0 -138 0 -138 L0 -113 C-5 -115 -10 -121 -9 -129Z"/>'
    for ex in (-4.6, 4.6):
        g += f'<circle cx="{ex}" cy="-127" r="{4+2*eyes}" fill="#ffb347" opacity="0.8" filter="url(#glow)"/><circle cx="{ex}" cy="-127" r="{1.5+0.5*eyes}" fill="#fff6d0"/>'
    g += f'<circle cx="0" cy="-81" r="12" fill="{rune_col}" opacity="0.55" filter="url(#glowBig)"/>'
    g += f'<g fill="none" stroke="#fffbea" stroke-width="1.3" stroke-linecap="round" opacity="0.95">{RUNES[element]}</g>'
    return g + '</g>'


# --- scenery ----------------------------------------------------------------------------------

def sky(stops, gid="sky"):
    s = f'<linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1">' + "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in stops) + '</linearGradient>'
    return s + f'<rect width="{W}" height="{H}" fill="url(#{gid})"/>'


def clouds(dark, lit, seed, h=130, freq="0.006 0.022", lit_op=0.55, cover=-1.05):
    d = [int(dark[i:i+2], 16) / 255 for i in (1, 3, 5)]
    l = [int(lit[i:i+2], 16) / 255 for i in (1, 3, 5)]
    return (f'<filter id="cl{seed}" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="{freq}" numOctaves="5" seed="{seed}"/>'
            f'<feColorMatrix type="matrix" values="0 0 0 0 {d[0]:.3f}  0 0 0 0 {d[1]:.3f}  0 0 0 0 {d[2]:.3f}  2.8 0 0 0 {cover}"/></filter>'
            f'<filter id="cll{seed}" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="{freq}" numOctaves="5" seed="{seed}"/>'
            f'<feColorMatrix type="matrix" values="0 0 0 0 {l[0]:.3f}  0 0 0 0 {l[1]:.3f}  0 0 0 0 {l[2]:.3f}  3.2 0 0 0 {cover-0.5}"/><feOffset dx="1" dy="-2.5"/><feGaussianBlur stdDeviation="0.6"/></filter>'
            f'<linearGradient id="cf{seed}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset="0.7" stop-color="#fff" stop-opacity="0.6"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>'
            f'<mask id="cm{seed}"><rect width="{W}" height="{h}" fill="url(#cf{seed})"/></mask>'
            f'<g mask="url(#cm{seed})"><rect width="{W}" height="{h}" filter="url(#cl{seed})"/><rect width="{W}" height="{h}" filter="url(#cll{seed})" opacity="{lit_op}"/></g>')


def orb(x, y, r, col, halo=60, halo_op=0.9):
    gid = f"orb{x}{y}"
    return (f'<radialGradient id="{gid}"><stop offset="0" stop-color="{col}" stop-opacity="{halo_op}"/><stop offset="0.25" stop-color="{col}" stop-opacity="{halo_op*0.45:.2f}"/>'
            f'<stop offset="1" stop-color="{col}" stop-opacity="0"/></radialGradient><circle cx="{x}" cy="{y}" r="{halo}" fill="url(#{gid})"/>'
            f'<circle cx="{x}" cy="{y}" r="{r}" fill="{col}"/>')


def rays(x, y, col, spans, op=0.16):
    return f'<g opacity="{op}" fill="{col}" filter="url(#haze)">' + "".join(f'<path d="M{x} {y} L{a} {H+4} L{b} {H+4}Z"/>' for a, b in spans) + '</g>'


def pine(x, y, s, col):
    h, w = 30 * s, 9 * s
    return f'<path fill="{col}" d="M{x:.1f} {y-h:.1f} L{x+w*0.5:.1f} {y-h*0.55:.1f} L{x+w*0.3:.1f} {y-h*0.55:.1f} L{x+w:.1f} {y:.1f} L{x-w:.1f} {y:.1f} L{x-w*0.3:.1f} {y-h*0.55:.1f} L{x-w*0.5:.1f} {y-h*0.55:.1f}Z"/>'


def pines(xs, base, size, col, jitter=5):
    return "".join(pine(x, base + R.uniform(0, jitter), size * R.uniform(0.8, 1.2), col) for x in xs)


def oak(x, y, s, col, light):
    return (f'<rect x="{x-2*s}" y="{y-14*s}" width="{4*s}" height="{14*s}" fill="#2e2118"/>'
            f'<g filter="url(#paint)"><circle cx="{x}" cy="{y-22*s}" r="{12*s}" fill="{col}"/><circle cx="{x-8*s}" cy="{y-16*s}" r="{8*s}" fill="{col}"/>'
            f'<circle cx="{x+8*s}" cy="{y-17*s}" r="{8*s}" fill="{col}"/><circle cx="{x+4*s}" cy="{y-27*s}" r="{6*s}" fill="{light}" opacity="0.7"/></g>')


def house(x, y, s, rot=0, roof="#9c3a2c", lit=True):
    win = "#ffcf7a" if lit else "#3a2a20"
    g = (f'<g filter="url(#paint)" transform="rotate({rot} {x} {y})">'
         f'<rect x="{x-8*s}" y="{y-10*s}" width="{16*s}" height="{10*s}" fill="#cbbd9e"/>'
         f'<rect x="{x}" y="{y-10*s}" width="{8*s}" height="{10*s}" fill="#9a8d74"/>'
         f'<rect x="{x-5*s}" y="{y-7*s}" width="{3*s}" height="{3*s}" fill="{win}"/>'
         f'<path d="M{x-10*s} {y-9*s} L{x-2*s} {y-19*s} L{x+10*s} {y-19*s} L{x+10*s} {y-9*s}Z" fill="{roof}"/>'
         f'<path d="M{x-2*s} {y-19*s} L{x+10*s} {y-19*s} L{x+10*s} {y-9*s} L{x+5*s} {y-9*s}Z" fill="#000" opacity="0.25"/></g>')
    if lit:
        g += f'<circle cx="{x-3.5*s}" cy="{y-5.5*s}" r="{5*s}" fill="#ffb347" opacity="0.35" filter="url(#glow)"/>'
    return g


def motes(pts, col, core="#fffbe8"):
    return "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r*1.8:.1f}" fill="{col}" opacity="0.55" filter="url(#glow)"/><circle cx="{x:.1f}" cy="{y:.1f}" r="{r*0.6:.1f}" fill="{core}"/>' for x, y, r in pts)


def rain(n, col="#d6e8ff"):
    g = f'<g stroke="{col}" stroke-linecap="round">'
    for _ in range(n):
        x, y, l = rnd(-10, W + 6), rnd(-10, H - 8), rnd(6, 13)
        g += f'<path d="M{x:.1f} {y:.1f} l{-l*0.22:.1f} {l:.1f}" stroke-width="{rnd(0.35, 0.7):.2f}" opacity="{rnd(0.12, 0.32):.2f}"/>'
    return g + '</g>'


def blades(x0, x1, y0, y1, n, cols):
    g = '<g fill="none" stroke-linecap="round">'
    for _ in range(n):
        x, y = rnd(x0, x1), rnd(y0, y1)
        h = rnd(4, 9) * (0.6 + (y - y0) / max(1, y1 - y0))
        g += f'<path d="M{x:.1f} {y:.1f} q{rnd(-2, 2):.1f} {-h/2:.1f} {rnd(-3, 3):.1f} {-h:.1f}" stroke="{R.choice(cols)}" stroke-width="{rnd(0.6, 1.2):.2f}"/>'
    return g + '</g>'


def finish():
    return f'<rect width="{W}" height="{H}" fill="url(#vignette)"/><rect width="{W}" height="{H}" filter="url(#grain)"/>'


SCENES = {}

# Gather: a twilight meadow; light streams in from the forest into the spirit's cupped hands.
SCENES["gather"] = (
    sky([(0, "#141a36"), (0.4, "#3c3466"), (0.72, "#a8687a"), (1, "#f0b27a")])
    + clouds("#2a2346", "#ffc9a0", 31, h=110, lit_op=0.6)
    + orb(132, 118, 16, "#ffe2a6", halo=90, halo_op=0.85)
    + rays(132, 118, "#ffd9a0", [(60, 90), (120, 144), (176, 204)], op=0.14)
    + '<g filter="url(#blur1)"><path fill="#6a5478" d="M-5 128 C30 112 70 110 100 120 C130 128 160 112 200 114 C230 116 250 120 270 118 V160 H-5Z"/>'
    + pines(range(2, 262, 8), 124, 0.5, "#4f3f60") + '</g>'
    + '<rect y="108" width="264" height="40" fill="#e8a07a" opacity="0.18" filter="url(#haze)"/>'
    + '<path fill="#2f4a32" filter="url(#grassTex)" d="M-5 150 C40 140 90 142 132 146 C176 142 220 138 270 146 V215 H-5Z"/>'
    + '<path fill="#e8b07a" opacity="0.18" d="M60 146 C100 142 164 142 204 146 L220 160 L44 160Z" filter="url(#haze)"/>'
    + pines([4, 14, 24, 34, 44], 150, 1.2, "#1a2a20") + pines([220, 230, 240, 250, 260], 150, 1.2, "#1a2a20")
    + spirit(132, 180, 0.86, "cup", "growth", light="back", rim="#ffd38a", rune_col="#ffe08a")
    + '<path fill="#22382a" d="M-5 176 C60 170 200 170 270 176 V215 H-5Z"/>'
    + blades(-5, 270, 168, 206, 260, ["#3d6a3a", "#55803f", "#2c4a2e", "#6e9a4a"])
    + "".join(f'<path d="{d}" fill="none" stroke="#ffc864" stroke-width="9" opacity="0.22" filter="url(#glowBig)"/><path d="{d}" fill="none" stroke="#ffe6a8" stroke-width="2.2" opacity="0.55" filter="url(#wobble)"/>'
              f'<path d="{d}" fill="none" stroke="#fffaf0" stroke-width="1" stroke-dasharray="3 9" stroke-linecap="round" opacity="0.9"/>'
              for d in ["M20 146 C10 110 48 112 56 92 C62 78 70 72 80 70", "M244 146 C254 110 216 112 208 92 C202 78 194 72 184 70", "M96 200 C60 170 86 130 70 104 C64 92 72 78 80 72", "M168 200 C204 170 178 130 194 104 C200 92 192 78 184 72"])
    + motes([(30, 138, 2.2), (40, 116, 1.8), (56, 96, 2.4), (68, 84, 2), (236, 138, 2.2), (224, 116, 1.8), (208, 96, 2.4), (196, 84, 2),
             (62, 160, 1.6), (70, 128, 1.6), (202, 160, 1.6), (194, 128, 1.6), (126, 140, 1.6), (112, 100, 1.8), (132, 36, 3.6), (90, 70, 2.4), (174, 70, 2.4)], "#ffd98a")
    + motes([(rnd(0, 264), rnd(166, 204), rnd(0.8, 1.4)) for _ in range(18)], "#d8ff9a", "#f6ffe0")
    + finish())

# Awaken: an ancient forest in god rays; the spirit's eyes blaze open as leaves unfurl around it.
SCENES["awaken"] = (
    sky([(0, "#0d1a1c"), (0.5, "#1f3a36"), (1, "#2f4e3e")])
    + rays(150, -20, "#d8f0a8", [(20, 60), (96, 120), (150, 176), (210, 250)], op=0.22)
    + '<g filter="url(#haze)" opacity="0.75">' + "".join(f'<rect x="{x}" y="-5" width="{w}" height="220" fill="#1a2c28"/>' for x, w in [(8, 14), (60, 10), (196, 12), (244, 16)]) + '</g>'
    + '<g filter="url(#blur1)">' + "".join(f'<path d="M{x} 215 C{x+4} 150 {x-2} 80 {x+3} -5 L{x+w+3} -5 C{x+w} 80 {x+w+5} 150 {x+w+2} 215Z" fill="url(#bark)" filter="url(#barkTex)"/>' for x, w in [(-4, 26), (232, 30)]) + '</g>'
    + '<path fill="#1c3226" filter="url(#mossTex)" d="M-5 180 C40 168 90 172 132 170 C180 168 220 172 270 178 V215 H-5Z"/>'
    + '<circle cx="132" cy="96" r="70" fill="#a8e07a" opacity="0.18" filter="url(#glowBig)"/>'
    + spirit(132, 318, 1.6, "rest", "growth", eyes=2.6, light="back", rim="#c8f08a", rune_col="#c8f08a")
    + "".join(f'<g transform="translate({x} {y}) rotate({r}) scale({s})"><path d="M0 0 C6 -6 14 -6 20 0 C14 6 6 6 0 0Z" fill="{c}"/><path d="M0 0 L18 0" stroke="#2e4a20" stroke-width="0.6"/></g>'
              for x, y, r, s, c in [(56, 60, -30, 1.0, "#7fae52"), (196, 54, 210, 1.1, "#8fc05a"), (40, 120, 20, 0.9, "#6a9a44"), (214, 118, 160, 0.9, "#7fae52"),
                                    (88, 28, -60, 0.8, "#a6d070"), (176, 26, 240, 0.8, "#a6d070"), (30, 86, -10, 0.7, "#5a8a3e"), (230, 86, 190, 0.7, "#5a8a3e")])
    + motes([(rnd(20, 244), rnd(20, 180), rnd(0.8, 1.8)) for _ in range(24)], "#c8f08a", "#f4ffe0")
    + "".join(f'<path d="M{x} 212 C{x-4} 196 {x-14} 186 {x-22} 184 M{x} 212 C{x+2} 194 {x+10} 184 {x+20} 182 M{x} 212 C{x-1} 192 {x+1} 180 {x+3} 170" fill="none" stroke="#0e1c14" stroke-width="5" stroke-linecap="round"/>' for x in (24, 236))
    + finish())

# Spread: golden hour; the ground is cut away to show glowing roots running out and sprouting.
SCENES["spread"] = (
    sky([(0, "#24305a"), (0.45, "#7a6a8a"), (0.8, "#e8a86a"), (1, "#f6cf8a")])
    + clouds("#4a4a6a", "#ffd8a0", 41, h=100, lit_op=0.7)
    + orb(214, 92, 14, "#fff0c0", halo=70, halo_op=0.9)
    + '<g filter="url(#blur1)"><path fill="#7d7488" d="M-5 110 C40 96 90 100 130 106 C170 100 220 96 270 104 V140 H-5Z"/>'
    + "".join(oak(x, 112 + R.uniform(0, 4), 0.6, "#5d6a5a", "#7d8a6a") for x in (20, 44, 160, 186, 240)) + '</g>'
    + '<path fill="#6f8a4a" filter="url(#grassTex)" d="M-5 128 C60 118 150 120 270 126 V140 H-5Z"/>'
    + '<path fill="#86a055" filter="url(#grassTex)" d="M-5 140 C60 134 170 134 270 138 V150 H-5Z"/>'
    + spirit(62, 146, 0.72, "touch", "growth", light="right", rim="#ffd38a", rune_col="#ffe08a")
    + blades(-5, 270, 132, 150, 140, ["#6f9a3a", "#8aae4a", "#5a7a30"])
    # the cut: soil layers with stones
    + '<path fill="#4a3424" filter="url(#soilTex)" d="M-5 148 C60 144 170 144 270 147 V215 H-5Z"/>'
    + '<path fill="#3a281c" filter="url(#soilTex)" d="M-5 176 C70 172 180 174 270 178 V215 H-5Z"/>'
    + '<path fill="#2a1c14" d="M-5 196 C80 192 190 194 270 198 V215 H-5Z"/>'
    + "".join(f'<ellipse cx="{rnd(0, 264):.0f}" cy="{rnd(156, 204):.0f}" rx="{rnd(3, 7):.1f}" ry="{rnd(2, 4):.1f}" fill="#6a5a4a" filter="url(#rockTex)"/>' for _ in range(14))
    + '<path d="M-5 147 C60 143 170 143 270 146" fill="none" stroke="#2a1c14" stroke-width="1.4"/>'
    + "".join(f'<path d="{d}" fill="none" stroke="#ffb347" stroke-width="5" opacity="0.5" filter="url(#glow)"/><path d="{d}" fill="none" stroke="#fff0c0" stroke-width="1.3" stroke-linecap="round"/>'
              for d in ["M97 150 C110 162 128 166 150 164 C176 162 196 172 228 170", "M97 150 C104 172 120 186 150 190 C170 192 186 186 200 182",
                        "M150 164 C158 156 164 150 172 146", "M228 170 C236 160 240 152 244 146", "M200 182 C212 176 226 186 248 190",
                        "M120 170 C126 160 128 154 128 147", "M97 150 C80 168 60 176 40 182"])
    + "".join(f'<g><path d="M{x} {y} L{x} {y-9}" stroke="#4a6a2a" stroke-width="1.6"/><ellipse cx="{x-3}" cy="{y-8}" rx="3.6" ry="2" fill="#a6d060"/><ellipse cx="{x+3}" cy="{y-10}" rx="3.6" ry="2" fill="#bde070"/>'
              f'<circle cx="{x}" cy="{y-6}" r="6" fill="#ffe08a" opacity="0.4" filter="url(#glow)"/></g>' for x, y in [(172, 146), (244, 146), (128, 147)])
    + motes([(172, 136, 1.6), (244, 136, 1.6), (128, 138, 1.4), (150, 164, 1.6), (228, 170, 1.6), (200, 182, 1.6)], "#ffd98a")
    + finish())

# Tremor: mountains at dusk; the spirit stamps and amber cracks race to a tilting town.
SCENES["tremor"] = (
    sky([(0, "#1c1f3e"), (0.45, "#5a3e66"), (0.8, "#d0745a"), (1, "#f0a65f")])
    + clouds("#3a2a4a", "#ffb08a", 51, h=90, lit_op=0.65)
    + orb(214, 112, 13, "#ffd0a0", halo=60, halo_op=0.8)
    + '<g filter="url(#blur1)"><path fill="#6a4f6e" d="M-5 126 L20 96 L44 112 L70 80 L96 112 L120 98 L150 118 L176 90 L200 110 L230 84 L270 112 V150 H-5Z"/></g>'
    + '<path fill="#5a4a5e" filter="url(#rockTex)" d="M-5 150 L24 90 L44 104 L74 52 L104 108 L130 96 L160 60 L196 112 L222 86 L270 126 V170 H-5Z"/>'
    + '<path fill="#ff9a5a" opacity="0.35" d="M74 52 L104 108 L94 108 L80 70Z M160 60 L196 112 L186 112 L166 74Z M222 86 L270 126 L260 126 L228 94Z"/>'
    + '<path fill="#efe4ea" opacity="0.9" filter="url(#paint)" d="M66 66 L74 52 L84 70 L77 66 L71 72Z M152 74 L160 60 L170 76 L163 72 L157 78Z"/>'
    + '<rect y="120" width="264" height="40" fill="#d0745a" opacity="0.15" filter="url(#haze)"/>'
    + spirit(116, 178, 0.9, "down", "stone", light="right", rim="#ffc08a", rune_col="#ffb347")
    + '<path fill="#5c4a34" filter="url(#soilTex)" d="M-5 168 C40 160 90 166 116 174 C150 166 210 160 270 168 V215 H-5Z"/>'
    + "".join(f'<polygon points="{x},{y} {x+rnd(4, 9):.0f},{y+rnd(-3, 3):.0f} {x+rnd(2, 6):.0f},{y+rnd(4, 9):.0f}" fill="#7a6a5a" filter="url(#rockTex)" transform="rotate({rnd(0, 90):.0f} {x} {y})"/>'
              for x, y in [(70, 140), (84, 128), (150, 136), (164, 124), (60, 154), (176, 150), (98, 120)])
    + '<g fill="none" stroke-linejoin="round">'
    + "".join(f'<path d="{d}" stroke="#ff8a2a" stroke-width="7" opacity="0.45" filter="url(#glow)"/><path d="{d}" stroke="#ffcf7a" stroke-width="2.4"/><path d="{d}" stroke="#fff6d0" stroke-width="0.8"/>'
              for d in ["M116 176 L106 186 L112 194 L98 206", "M116 176 L134 184 L130 192 L152 196 L170 190 L190 196 L206 188",
                        "M116 176 L94 180 L80 174 L60 182 L40 178", "M170 190 L176 200 L170 212", "M60 182 L54 196"])
    + '</g>'
    + house(206, 186, 1.2, -14) + house(230, 182, 0.95, 10, "#7d3a2c") + house(252, 188, 1.0, -6)
    + '<g filter="url(#dust)" fill="#d8b08a" opacity="0.55"><ellipse cx="90" cy="172" rx="34" ry="9"/><ellipse cx="146" cy="172" rx="30" ry="8"/><ellipse cx="226" cy="182" rx="40" ry="10"/></g>'
    + finish())

# Overgrow: a fenced farm; vines and blossoms burst through the furrows as the spirit reaches out.
SCENES["overgrow"] = (
    sky([(0, "#22305a"), (0.5, "#6a6a8e"), (0.85, "#d8a07e"), (1, "#eab48a")])
    + clouds("#4a4a6e", "#ffd0b8", 61, h=100, lit_op=0.6)
    + orb(40, 70, 12, "#ffe8c8", halo=50, halo_op=0.75)
    + '<g filter="url(#blur1)"><path fill="#6e7a68" d="M-5 112 C40 100 100 104 150 108 C200 102 240 100 270 106 V140 H-5Z"/>'
    + "".join(oak(x, 110 + R.uniform(0, 3), 0.55, "#4f6248", "#6f8460") for x in (16, 100, 130, 250)) + '</g>'
    + '<path fill="#5f7a44" filter="url(#grassTex)" d="M-5 120 C60 112 160 114 270 120 V215 H-5Z"/>'
    + '<path fill="#c8a45e" filter="url(#soilTex)" d="M96 134 L270 126 L270 215 L70 215Z"/>'
    + "".join(f'<path d="M{96 - i*4} {136 + i*9} L270 {128 + i*10}" stroke="#8a6a38" stroke-width="{1.4 + i*0.25:.2f}" fill="none"/>' for i in range(9))
    + '<g stroke="#4a3526" stroke-width="2.2"><path d="M100 142 L250 136"/>' + "".join(f'<path d="M{x} {150 - (x-100)*0.04:.0f} L{x} {136 - (x-100)*0.04:.0f}"/>' for x in range(106, 252, 24)) + '</g>'
    + house(238, 128, 1.0, 0, "#9c3a2c")
    + spirit(50, 172, 0.86, "reach", "bloom", light="left", rim="#ffd8e0", rune_col="#f6a8c8")
    + '<g fill="none" stroke-linecap="round">'
    + "".join(f'<path d="{d}" stroke="#2a4a1e" stroke-width="5.5"/><path d="{d}" stroke="#4f7a32" stroke-width="3.2"/><path d="{d}" stroke="#8ab85a" stroke-width="0.9" opacity="0.8"/>'
              for d in ["M126 212 C122 186 142 172 132 152 C126 140 138 130 148 132", "M166 212 C172 188 158 170 172 154 C180 144 192 148 196 138",
                        "M212 212 C204 186 222 168 214 152 C208 140 220 130 232 128", "M98 210 C108 196 100 180 114 170", "M248 212 C252 196 244 180 254 168 C258 160 252 150 246 144"])
    + '</g>'
    + "".join(f'<g transform="translate({x} {y}) rotate({r})"><path d="M0 0 C4 -5 10 -5 14 0 C10 5 4 5 0 0Z" fill="#5f9a3a"/></g>' for x, y, r in
              [(130, 170, -30), (146, 186, 20), (160, 160, 200), (180, 176, -20), (204, 166, 210), (222, 184, 30), (116, 184, 160), (240, 160, -40), (196, 196, 10), (138, 150, 220)])
    + "".join(f'<g filter="url(#paint)"><circle cx="{x}" cy="{y}" r="{r*1.6:.1f}" fill="{c}" opacity="0.35" filter="url(#glow)"/>'
              + "".join(f'<ellipse cx="{x + r*math.cos(k*1.2566):.1f}" cy="{y + r*math.sin(k*1.2566):.1f}" rx="{r*0.8:.1f}" ry="{r*0.55:.1f}" transform="rotate({k*72} {x + r*math.cos(k*1.2566):.1f} {y + r*math.sin(k*1.2566):.1f})" fill="{c}"/>' for k in range(5))
              + f'<circle cx="{x}" cy="{y}" r="{r*0.5:.1f}" fill="#ffe680"/></g>'
              for x, y, r, c in [(148, 132, 3.2, "#f0a0c8"), (196, 138, 3, "#ffffff"), (232, 128, 3.2, "#f0a0c8"), (114, 170, 2.8, "#ffffff"), (172, 154, 3, "#f0a0c8"),
                                 (138, 180, 2.6, "#ffffff"), (214, 152, 3, "#f0a0c8"), (246, 144, 2.8, "#ffffff"), (186, 194, 2.6, "#f0a0c8"), (226, 198, 2.4, "#ffffff")])
    + '<g fill="none" stroke="#f6c8dc" stroke-width="1.4" opacity="0.8" filter="url(#glow)"><path d="M128 90 C140 104 146 120 148 132"/><path d="M128 90 C160 98 186 118 196 138"/><path d="M128 90 C170 92 214 108 232 128"/></g>'
    + "".join(f'<ellipse cx="{x:.0f}" cy="{y:.0f}" rx="2.2" ry="1.2" transform="rotate({rnd(0, 180):.0f} {x:.0f} {y:.0f})" fill="#f6b8d4" opacity="0.85"/>' for x, y in [(rnd(110, 260), rnd(60, 130)) for _ in range(14)])
    + finish())

# Mist: a moonlit village swallowed by fog; the spirit half dissolved in it.
SCENES["mist"] = (
    sky([(0, "#0f1428"), (0.5, "#2c3352"), (1, "#5a627e")])
    + clouds("#1a1f36", "#b8c2e6", 71, h=110, lit_op=0.5, cover=-1.15)
    + orb(202, 42, 12, "#f2f4ff", halo=64, halo_op=0.85)
    + '<g filter="url(#blur1)"><path fill="#3c4562" d="M-5 120 C30 104 60 100 92 110 C126 120 170 100 210 104 C240 108 256 112 270 110 V150 H-5Z"/>'
    + pines(range(100, 270, 8), 114, 0.55, "#2c3450") + '</g>'
    + '<path fill="#2e3a3e" d="M-5 150 C60 142 160 140 270 146 V215 H-5Z"/>'
    + house(150, 164, 1.15) + house(176, 158, 0.95, 0, "#7d3a2c") + house(204, 166, 1.2) + house(232, 158, 0.9, 0, "#7d3a2c") + house(250, 172, 1.0)
    + spirit(66, 182, 0.95, "cup", "mist", light="right", rim="#e6e8ff", rune_col="#c8ccff")
    + '<linearGradient id="fogUp" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d8dcf0" stop-opacity="0"/><stop offset="0.5" stop-color="#d8dcf0" stop-opacity="0.75"/><stop offset="1" stop-color="#d8dcf0" stop-opacity="0.95"/></linearGradient>'
    + '<rect x="10" y="110" width="116" height="100" fill="url(#fogUp)" filter="url(#fog)"/>'
    + '<g filter="url(#fog)" fill="#dde2f4">'
    + '<path opacity="0.55" d="M20 70 C60 56 100 72 140 86 C180 100 220 98 270 106 L270 128 C220 124 180 120 140 112 C100 100 60 86 24 80Z"/>'
    + '<path opacity="0.75" d="M100 140 C140 128 200 138 270 130 L270 178 C200 186 150 180 96 172Z"/>'
    + '<path opacity="0.6" d="M-10 172 C40 162 120 166 180 174 C210 178 240 176 270 174 L270 215 H-10Z"/></g>'
    + '<g fill="none" stroke="#f4f6ff" stroke-width="1.4" opacity="0.6"><path d="M140 120 C164 114 190 118 214 126"/><path d="M150 132 C178 128 208 134 240 140"/><path d="M8 150 C22 144 36 146 48 150"/></g>'
    + "".join(f'<circle cx="{x}" cy="{y}" r="5" fill="#ffcf7a" opacity="0.4" filter="url(#glow)"/>' for x, y in [(146, 158), (200, 160), (247, 166)])
    + finish())

# Flood: the river rises to the spirit's hands and swallows the farms (the approved mock).
SCENES["flood"] = (
    '<linearGradient id="water" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5f8fb4"/><stop offset="0.25" stop-color="#2f6390"/><stop offset="1" stop-color="#0f2d4a"/></linearGradient>'
    '<linearGradient id="ribbon" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="#3f86c0"/><stop offset="1" stop-color="#d8f1ff"/></linearGradient>'
    '<clipPath id="waterClip"><path d="M-5 154 C30 150 60 156 92 152 C120 148 150 156 180 151 C210 147 240 154 270 150 V215 H-5Z"/></clipPath>'
    + sky([(0, "#0b1427"), (0.45, "#22385a"), (0.75, "#5d7290"), (1, "#8b97a6")])
    + orb(196, 40, 11, "#eef4ff", halo=60, halo_op=0.85)
    + rays(196, 40, "#dbe8ff", [(120, 150), (200, 222), (60, 78)])
    + clouds("#141d30", "#9eb4d0", 21, h=140)
    + '<g filter="url(#blur1)"><path fill="#4f647c" d="M-5 118 C20 104 46 98 70 106 C96 114 120 100 150 102 C180 104 210 94 270 108 V150 H-5Z"/>'
    + pines([x for x in range(4, 260, 9) if not 110 < x < 160], 116, 0.5, "#3f546c") + '</g>'
    + '<rect y="96" width="264" height="40" fill="#8b97a6" opacity="0.3" filter="url(#haze)"/>'
    + '<path fill="#2f4a45" d="M-5 140 C30 128 60 126 90 134 L120 140 L150 136 C180 128 220 126 270 136 V170 H-5Z"/>'
    + pines(list(range(2, 92, 7)) + list(range(176, 266, 7)), 138, 0.7, "#20362f")
    + '<g filter="url(#paint)"><path d="M-5 150 L80 144 L92 162 L-5 166Z" fill="#a88c4e"/><path d="M178 146 L270 142 L270 164 L168 162Z" fill="#a88c4e"/></g>'
    + "".join(f'<path d="M{a} {y} L{b} {y-3}" stroke="#7a6438" stroke-width="1.4"/>' for a, b, y in [(-5, 80, 150), (-5, 84, 154), (-5, 88, 158), (178, 270, 150), (174, 270, 154), (172, 270, 158)])
    + house(30, 152, 1.0, -8) + house(52, 150, 0.8, 6, "#7d3a2c") + house(222, 152, 1.05, 10) + house(244, 148, 0.75, -4, "#7d3a2c")
    + spirit(132, 176, 0.9, "raise", "water", light="right", rim="#d8eeff", rune_col="#6fd0ff", ident="floodSpirit")
    + '<path fill="url(#water)" opacity="0.94" d="M-5 154 C30 150 60 156 92 152 C120 148 150 156 180 151 C210 147 240 154 270 150 V215 H-5Z"/>'
    + '<g clip-path="url(#waterClip)" opacity="0.28" filter="url(#blur1)"><g transform="translate(0 328) scale(1 -1)"><use href="#floodSpirit"/></g></g>'
    + '<g clip-path="url(#waterClip)"><rect y="150" width="264" height="60" fill="#fff" filter="url(#ripple)" opacity="0.55"/>'
    + '<path d="M180 156 L212 156 L206 210 L186 210Z" fill="#dfeaff" opacity="0.18" filter="url(#haze)"/></g>'
    + '<ellipse cx="132" cy="160" rx="60" ry="10" fill="#6fd0ff" opacity="0.35" filter="url(#glowBig)"/>'
    + '<g filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-linecap="round"><ellipse cx="132" cy="157" rx="30" ry="5" stroke-width="2.2" opacity="0.85"/><ellipse cx="132" cy="159" rx="44" ry="7.5" stroke-width="1.2" opacity="0.5"/></g>'
    + "".join(f'<path d="{d}" fill="none" stroke="#5fb0e8" stroke-width="16" opacity="0.28" filter="url(#glowBig)"/>'
              f'<path d="{d}" fill="none" stroke="#2f78b4" stroke-width="9" stroke-linecap="round" opacity="0.55" filter="url(#wobble)"/>'
              f'<path d="{d}" fill="none" stroke="url(#ribbon)" stroke-width="5" stroke-linecap="round" opacity="0.9" filter="url(#wobble)"/>'
              f'<path d="{d}" fill="none" stroke="#f2fbff" stroke-width="1.6" stroke-linecap="round" stroke-dasharray="14 6 30 5" opacity="0.85" filter="url(#wobble)"/>'
              for d in ["M74 160 C52 140 52 118 66 98 C76 82 84 56 91 34", "M190 160 C212 140 212 118 198 98 C188 82 180 56 173 34"])
    + '<g fill="#e6f6ff">' + "".join(f'<circle cx="{x}" cy="{y}" r="{r}" opacity="0.85"/>' for x, y, r in [(84, 26, 1.6), (96, 24, 1.2), (90, 18, 1), (100, 30, 0.9), (180, 26, 1.6), (168, 24, 1.2), (174, 18, 1), (164, 30, 0.9), (78, 34, 1), (186, 34, 1)]) + '</g>'
    + '<g filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-linecap="round" stroke-width="1.8"><path d="M62 160 C68 152 78 152 84 158"/><path d="M180 158 C186 152 196 152 202 160"/></g>'
    + motes([(80, 60, 1.6), (64, 96, 1.3), (44, 124, 1.8), (186, 66, 1.5), (204, 100, 1.4), (226, 130, 1.7)], "#9fdcff", "#f4fcff")
    + rain(140)
    + '<path fill="#0b2338" opacity="0.75" d="M-6 210 V186 C30 180 70 188 110 184 C150 180 200 188 270 182 V210Z"/>'
    + '<g filter="url(#foam)" fill="none" stroke="#dff2ff" stroke-linecap="round"><path d="M-6 186 C30 180 70 188 110 184" stroke-width="1.8" opacity="0.8"/><path d="M150 182 C190 180 220 188 270 182" stroke-width="1.6" opacity="0.7"/></g>'
    + finish())


# Thicket: a dusk forest edge; thorny brambles rise across the settlers' track as the spirit lifts its arms.
def _thorns(d, n, seed):
    rr = random.Random(seed)
    out = ""
    pts = []
    # sample points along the path's control points (rough: use the numbers in d)
    nums = [float(v) for v in d.replace("M", " ").replace("C", " ").split()]
    xy = list(zip(nums[0::2], nums[1::2]))
    for i in range(n):
        a, b = xy[i % (len(xy) - 1)], xy[i % (len(xy) - 1) + 1]
        t = rr.uniform(0.1, 0.9)
        x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
        ang = rr.uniform(0, 6.28)
        px, py = -math.sin(ang) * 1.8, math.cos(ang) * 1.8
        out += f'<path d="M{x+px:.1f} {y+py:.1f} L{x+6*math.cos(ang):.1f} {y+6*math.sin(ang):.1f} L{x-px:.1f} {y-py:.1f}Z" fill="#20160f"/><path d="M{x:.1f} {y:.1f} L{x+5*math.cos(ang):.1f} {y+5*math.sin(ang):.1f}" stroke="#c8a890" stroke-width="0.5" opacity="0.6"/>'
    return out


BRAMBLES = ["M100 214 C104 186 128 178 122 156 C118 140 132 128 146 134", "M140 214 C150 190 136 170 156 152 C170 140 184 146 188 132",
            "M180 214 C172 190 196 176 190 158 C186 144 200 132 214 136", "M214 214 C226 192 212 172 232 160 C244 152 256 156 262 146",
            "M120 214 C140 200 170 196 196 204 C220 210 246 200 270 204", "M96 196 C120 180 150 182 176 176 C204 170 236 178 270 170",
            "M156 214 C160 196 176 186 170 170 C166 158 176 148 190 150", "M246 214 C240 196 254 184 250 168"]
SCENES["thicket"] = (
    sky([(0, "#1d2340"), (0.5, "#4e4a6e"), (0.85, "#b8806e"), (1, "#d89a74")])
    + clouds("#33304e", "#f0b8a0", 81, h=96, lit_op=0.6)
    + orb(216, 64, 11, "#ffe0c0", halo=54, halo_op=0.8)
    + '<g filter="url(#blur1)"><path fill="#3e4a52" d="M-5 120 C40 106 90 108 140 114 C190 106 230 104 270 110 V150 H-5Z"/>'
    + pines(range(0, 270, 8), 118, 0.6, "#2a3640") + '</g>'
    + '<path fill="#45603a" filter="url(#grassTex)" d="M-5 132 C60 124 160 126 270 132 V215 H-5Z"/>'
    + '<path fill="#9a7a52" filter="url(#soilTex)" d="M150 132 C170 140 196 160 206 215 L262 215 C236 168 196 142 166 130Z"/>'
    + '<g filter="url(#paint)"><path d="M196 140 L238 136 L240 152 L198 156Z" fill="#7a5a3a"/><path d="M196 140 L238 136 L232 126 L204 128Z" fill="#d8ccb0"/>'
    + '<circle cx="204" cy="156" r="6" fill="none" stroke="#3a2a1f" stroke-width="2"/><circle cx="234" cy="152" r="6" fill="none" stroke="#3a2a1f" stroke-width="2"/></g>'
    + spirit(56, 180, 0.9, "raise", "bloom", light="right", rim="#ffd8e0", rune_col="#f6a8c8")
    + '<g fill="none" stroke-linecap="round">'
    + "".join(f'<path d="{d}" stroke="#0e0906" stroke-width="8"/><path d="{d}" stroke="#3a2620" stroke-width="5"/><path d="{d}" stroke="#8a6250" stroke-width="1.1" opacity="0.7"/>' + _thorns(d, 14, i)
              for i, d in enumerate(BRAMBLES))
    + '</g>'
    + "".join(f'<g transform="translate({x} {y}) rotate({r})"><path d="M0 0 C3 -4 8 -4 11 0 C8 4 3 4 0 0Z" fill="#3f6a2e"/></g>' for x, y, r in
              [(124, 160, -30), (152, 150, 200), (190, 140, -20), (232, 162, 30), (180, 196, 160), (246, 176, -40), (110, 186, 10)])
    + "".join(f'<circle cx="{x}" cy="{y}" r="2.2" fill="#5a1838"/><circle cx="{x-0.6}" cy="{y-0.6}" r="0.7" fill="#d88aa8"/>' for x, y in [(146, 136), (214, 138), (262, 148), (188, 134), (160, 178)])
    + "".join(f'<g><circle cx="{x}" cy="{y}" r="4" fill="#f6c8dc" opacity="0.35" filter="url(#glow)"/>' + "".join(f'<circle cx="{x+2.2*math.cos(k*1.2566):.1f}" cy="{y+2.2*math.sin(k*1.2566):.1f}" r="1.5" fill="#fff4f8"/>' for k in range(5)) + '</g>'
              for x, y in [(122, 156), (156, 152), (196, 204), (232, 160)])
    + '<g fill="none" stroke="#f6c8dc" stroke-width="1.2" opacity="0.7" filter="url(#glow)"><path d="M14 22 C30 40 60 70 100 120"/><path d="M98 20 C104 50 110 90 120 130"/></g>'
    + finish())

# Undertow: a dark shore; a landing boat is dragged back by a current the spirit pulls from the sea.
SCENES["undertow"] = (
    sky([(0, "#081428"), (0.5, "#1c3a5a"), (0.85, "#4e7090"), (1, "#7a92a8")])
    + clouds("#0e1c30", "#8ab0d0", 91, h=110)
    + orb(60, 46, 10, "#eef6ff", halo=56, halo_op=0.8)
    + '<linearGradient id="sea" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4a7898"/><stop offset="0.3" stop-color="#1f4a6e"/><stop offset="1" stop-color="#081c30"/></linearGradient>'
    + '<path fill="url(#sea)" d="M-5 118 C60 114 180 116 270 112 V215 H-5Z"/>'
    + '<rect y="116" width="264" height="100" fill="#fff" filter="url(#ripple)" opacity="0.35"/>'
    + '<g fill="none" stroke-linecap="round" filter="url(#wobble)">'
    + "".join(f'<path d="{d}" stroke="#062038" stroke-width="{w}" opacity="0.7"/><path d="{d}" stroke="#3f86c0" stroke-width="{w*0.4:.1f}" opacity="0.8"/><path d="{d}" stroke="#d8f1ff" stroke-width="0.8" stroke-dasharray="10 6 22 5" opacity="0.8"/>'
              for d, w in [("M90 168 C120 150 170 150 200 140 C220 132 230 124 214 118 C196 112 184 128 196 134", 7),
                           ("M100 184 C140 172 190 170 228 156 C250 146 252 130 236 126", 6), ("M84 156 C110 140 150 132 186 130", 4)])
    + '</g>'
    + '<g transform="translate(206 128) rotate(-14)" filter="url(#paint)"><path d="M-22 0 L22 0 L16 8 L-16 8Z" fill="#5a3a22"/><path d="M-1 0 L-1 -30" stroke="#3a2a1f" stroke-width="1.6"/>'
    + '<path d="M0 -29 L18 -6 L0 -4Z" fill="#d8ccb0"/><path d="M-2 -26 L-16 -6 L-2 -5Z" fill="#b8ac90"/><circle cx="-8" cy="-2" r="2.2" fill="#2a1a12"/><circle cx="6" cy="-2" r="2.2" fill="#2a1a12"/></g>'
    + '<g filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-linecap="round" stroke-width="1.6"><path d="M184 138 C196 132 214 132 228 136"/><path d="M190 142 C200 140 212 140 222 142" opacity="0.6"/></g>'
    + '<path fill="#c8b48a" filter="url(#soilTex)" d="M-5 170 C30 160 70 164 100 176 C120 186 130 200 140 215 H-5Z"/>'
    + '<g filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-width="2" opacity="0.8"><path d="M96 174 C110 182 124 196 134 212"/></g>'
    + spirit(52, 192, 0.86, "reach", "water", light="left", rim="#d8eeff", rune_col="#6fd0ff")
    + '<path d="M130 103 C150 118 170 130 196 134" fill="none" stroke="#9fdcff" stroke-width="1.2" opacity="0.7" filter="url(#glow)"/>'
    + motes([(150, 150, 1.5), (176, 160, 1.3), (210, 150, 1.6), (130, 170, 1.4)], "#9fdcff", "#f4fcff")
    + rain(60)
    + finish())

# Rockslide: the spirit touches the hillside and boulders crash down onto a farm below.
SCENES["rockslide"] = (
    sky([(0, "#1e1c36"), (0.45, "#56405e"), (0.8, "#c07858"), (1, "#e6a068")])
    + clouds("#3a2a44", "#ffb890", 101, h=90, lit_op=0.6)
    + orb(222, 46, 11, "#ffd8b0", halo=56, halo_op=0.8)
    + '<g filter="url(#blur1)"><path fill="#6a5468" d="M-5 110 L30 84 L60 96 L100 70 L140 100 L180 88 L220 104 L270 92 V150 H-5Z"/></g>'
    + '<path fill="#6e7a4a" filter="url(#grassTex)" d="M-5 96 C30 90 60 96 90 112 C130 134 170 160 210 176 C232 184 252 188 270 190 V215 H-5Z"/>'
    + '<path fill="#5a5048" filter="url(#rockTex)" d="M-5 104 C26 100 54 108 84 124 C120 144 150 166 176 186 C186 196 192 206 196 215 H-5Z"/>'
    + '<path fill="#c8a45e" filter="url(#soilTex)" d="M170 186 L270 176 L270 215 L196 215Z"/>'
    + "".join(f'<path d="M{176 + i*4} {190 + i*4} L270 {180 + i*5}" stroke="#8a6a38" stroke-width="1.2" fill="none"/>' for i in range(6))
    + house(232, 184, 1.4, 16) + house(254, 192, 1.1, -10, "#7d3a2c")
    + '<g stroke="#4a3526" stroke-width="2"><path d="M204 206 L262 200"/>' + "".join(f'<path d="M{x} {208 - (x-204)*0.1:.0f} L{x+3} {198 - (x-204)*0.1:.0f}" transform="rotate({12 if x < 230 else -6} {x} {204})"/>' for x in range(206, 262, 12)) + '</g>'
    + spirit(46, 150, 0.62, "touch", "stone", light="right", rim="#ffc08a", rune_col="#ffb347")
    + '<g filter="url(#dust)" fill="#e0bc96" opacity="0.65"><ellipse cx="112" cy="146" rx="40" ry="14"/><ellipse cx="164" cy="176" rx="46" ry="15"/><ellipse cx="214" cy="200" rx="40" ry="12"/><ellipse cx="140" cy="128" rx="24" ry="9"/></g>'
    + "".join(f'<g transform="translate({x} {y}) rotate({rnd(0, 360):.0f})"><path d="M{-s} {-s*0.6:.1f} L{-s*0.2:.1f} {-s} L{s} {-s*0.4:.1f} L{s*0.8:.1f} {s*0.7:.1f} L{-s*0.6:.1f} {s}Z" fill="#7a6a5a" filter="url(#rockTex)"/>'
              f'<path d="M{-s*0.2:.1f} {-s} L{s} {-s*0.4:.1f} L{s*0.3:.1f} 0Z" fill="#ffd0a0" opacity="0.45"/><path d="M{-s*0.6:.1f} {s} L{s*0.8:.1f} {s*0.7:.1f} L0 {s*0.2:.1f}Z" fill="#000" opacity="0.35"/></g>'
              for x, y, s in [(104, 136, 14), (140, 156, 17), (172, 172, 12), (200, 186, 15), (122, 168, 9), (222, 204, 10), (160, 140, 8), (188, 160, 9), (86, 124, 7)])
    + '<g fill="none" stroke="#ffcf7a" stroke-width="1.1" opacity="0.6" stroke-linecap="round">' + "".join(f'<path d="M{x-14} {y-10} l10 7"/>' for x, y in [(130, 150), (190, 184), (96, 132)]) + '</g>'
    + '<g fill="none" stroke-linejoin="round">'
    + "".join(f'<path d="{d}" stroke="#ff8a2a" stroke-width="5" opacity="0.4" filter="url(#glow)"/><path d="{d}" stroke="#ffcf7a" stroke-width="1.8"/>' for d in ["M58 126 L74 120 L80 128 L96 124", "M58 126 L64 140 L76 146"])
    + '</g>'
    + finish())



def settler(x, y, s=1.0, col="#1a1614", lamp=False):
    """A small settler silhouette walking right; `lamp`: a lantern in hand."""
    g = (f'<g transform="translate({x} {y}) scale({s})" fill="{col}"><circle cx="0" cy="-15" r="2.6"/>'
         '<path d="M-2.6 -12 L2.6 -12 L3.4 -3 L1.6 -3 L2.4 0 L0.8 0 L0 -3 L-0.8 0 L-2.4 0 L-1.6 -3 L-3.4 -3Z"/>'
         '<path d="M2.4 -10 L5.4 -6" stroke="' + col + '" stroke-width="1.1"/></g>')
    if lamp:
        g += f'<circle cx="{x+5.6*s:.1f}" cy="{y-5.4*s:.1f}" r="{4*s:.1f}" fill="#ffcf7a" opacity="0.5" filter="url(#glow)"/><circle cx="{x+5.6*s:.1f}" cy="{y-5.4*s:.1f}" r="{1*s:.1f}" fill="#fff0c0"/>'
    return g


def cart(x, y, s=1.0):
    return (f'<g transform="translate({x} {y}) scale({s})"><rect x="-10" y="-9" width="20" height="6" fill="#5a3f2d"/>'
            '<path d="M-9 -9 C-6 -16 6 -16 9 -9Z" fill="#cbbd9e"/><path d="M10 -6 L18 -4" stroke="#3a2a1f" stroke-width="1.2"/>'
            '<circle cx="-5" cy="-2" r="3" fill="none" stroke="#2a1c14" stroke-width="1.4"/><circle cx="5" cy="-2" r="3" fill="none" stroke="#2a1c14" stroke-width="1.4"/></g>')


# Wisp: a foggy night; a pale light drifts off the path and the settlers follow it into the marsh.
SCENES["wisp"] = (
    sky([(0, "#0c1226"), (0.55, "#26304e"), (1, "#46506c")])
    + clouds("#151b33", "#aab4dc", 83, h=100, lit_op=0.45, cover=-1.15)
    + '<g filter="url(#blur1)"><path fill="#323b58" d="M-5 118 C40 104 90 108 140 114 C190 106 230 104 270 110 V150 H-5Z"/>'
    + pines(range(-2, 270, 9), 118, 0.6, "#262e48") + '</g>'
    + '<path fill="#2a3436" d="M-5 146 C60 138 170 136 270 142 V215 H-5Z"/>'
    + '<path fill="#5a5040" opacity="0.8" d="M200 215 C190 186 176 164 160 146 L168 146 C186 164 204 186 222 215Z"/>'  # the path they leave
    + '<path fill="#3a4a4a" opacity="0.7" d="M30 182 C60 172 110 176 130 186 C110 196 50 198 30 182Z"/>'  # marsh water
    + '<path fill="#9fb8c8" opacity="0.25" d="M40 184 C70 178 104 180 122 186"/>'
    + house(176, 140, 0.7) + house(196, 136, 0.6, 0, "#7d3a2c")
    + settler(150, 176, 1.1, lamp=True) + settler(166, 184, 1.2) + settler(182, 194, 1.3, lamp=True)
    + '<path d="M182 186 C150 178 120 162 92 150" fill="none" stroke="#d8f0ff" stroke-width="1" stroke-dasharray="2 6" opacity="0.6"/>'
    + '<circle cx="88" cy="146" r="22" fill="#bfe6ff" opacity="0.35" filter="url(#glowBig)"/><circle cx="88" cy="146" r="7" fill="#e8f8ff" opacity="0.8" filter="url(#glow)"/><circle cx="88" cy="146" r="3" fill="#ffffff"/>'
    + motes([(98, 154, 1.0), (108, 158, 0.8), (118, 162, 0.7), (76, 140, 0.8)], "#cfeeff", "#ffffff")
    + spirit(40, 176, 0.72, "reach", "mist", light="right", rim="#e6e8ff", rune_col="#c8ccff")
    + '<g filter="url(#fog)" fill="#d4daf0"><path opacity="0.5" d="M-10 160 C40 150 100 156 160 166 C200 172 240 170 270 168 L270 200 C200 204 120 200 -10 196Z"/>'
    + '<path opacity="0.35" d="M60 120 C100 110 160 118 220 126 L220 140 C160 136 100 132 60 134Z"/></g>'
    + finish())

# Dread: a village at dusk under a vast shadow with ember eyes; the settlers flee with their carts.
SCENES["dread"] = (
    sky([(0, "#1a1424"), (0.5, "#4a2e3e"), (0.85, "#a0504a"), (1, "#d07a5a")])
    + clouds("#24182a", "#e0907a", 59, h=110, lit_op=0.55)
    + '<g opacity="0.85">' + spirit(132, 250, 1.55, "raise", "mist", eyes=3.0, light="back", rim="#e0907a", rune_col="#c8ccff") + '</g>'
    + '<rect width="264" height="208" fill="#120c16" opacity="0.62"/>'
    + "".join(f'<circle cx="{132 + ex * 1.55:.1f}" cy="{250 - 127 * 1.55:.1f}" r="9" fill="#ff8a3c" opacity="0.55" filter="url(#glow)"/><circle cx="{132 + ex * 1.55:.1f}" cy="{250 - 127 * 1.55:.1f}" r="2.6" fill="#ffe0b0"/>' for ex in (-4.6, 4.6))
    + '<path fill="#2a2228" d="M-5 150 C60 142 170 142 270 148 V215 H-5Z"/>'
    + house(70, 160, 1.1, 0, "#7d3a2c", lit=False) + house(98, 154, 0.9, 0, "#9c3a2c", lit=False) + house(124, 162, 1.15, -4, "#7d3a2c", lit=False)
    + '<path fill="#4a3a34" opacity="0.8" d="M140 215 C160 190 196 172 270 168 L270 178 C206 182 172 196 156 215Z"/>'
    + cart(176, 186, 1.2) + settler(196, 186, 1.2) + settler(214, 180, 1.1) + cart(236, 176, 1.0) + settler(254, 174, 1.0)
    + settler(158, 194, 1.3)
    + "".join(f'<path d="M{x} {y} q6 -3 12 0" fill="none" stroke="#c8a090" stroke-width="0.8" opacity="0.5"/>' for x, y in [(160, 188), (200, 182), (240, 172)])
    + motes([(rnd(40, 220), rnd(40, 140), rnd(0.6, 1.2)) for _ in range(10)], "#3a2a44", "#8a7aa0")
    + finish())

# Regrow: scarred grey ground; where the spirit's hands touch it, green runs out in a ring and blooms.
SCENES["regrow"] = (
    sky([(0, "#1e2a3a"), (0.5, "#4a5a6a"), (1, "#a8a090")])
    + clouds("#2a3444", "#d8d0b8", 67, h=100, lit_op=0.5)
    + '<g filter="url(#blur1)"><path fill="#5a5c5a" d="M-5 112 C50 100 110 104 160 110 C200 104 240 102 270 106 V140 H-5Z"/></g>'
    + '<path fill="#7a7468" filter="url(#soilTex)" d="M-5 132 C70 124 180 124 270 130 V215 H-5Z"/>'
    + "".join(f'<path d="M{x} {y} l{rnd(-10, 10):.0f} {rnd(4, 9):.0f} l{rnd(-8, 8):.0f} {rnd(3, 7):.0f}" fill="none" stroke="#4a443e" stroke-width="1.1"/>' for x, y in [(20, 150), (40, 190), (220, 150), (244, 186), (200, 200), (30, 170), (250, 160)])
    + '<ellipse cx="132" cy="178" rx="96" ry="26" fill="#4f8a34" filter="url(#grassTex)"/>'
    + '<ellipse cx="132" cy="178" rx="96" ry="26" fill="none" stroke="#c8f08a" stroke-width="3" opacity="0.6" filter="url(#glow)"/>'
    + '<ellipse cx="132" cy="178" rx="70" ry="18" fill="#6aa040" opacity="0.7" filter="url(#grassTex)"/>'
    + blades(50, 214, 164, 198, 150, ["#6f9a3a", "#8aae4a", "#a6d070"])
    + "".join(f'<g><circle cx="{x}" cy="{y}" r="2.4" fill="{c}"/><circle cx="{x}" cy="{y}" r="5" fill="{c}" opacity="0.35" filter="url(#glow)"/></g>'
              for x, y, c in [(70, 182, "#f6a8c8"), (96, 192, "#fff1f6"), (180, 190, "#f6a8c8"), (196, 176, "#ffe08a"), (60, 172, "#ffe08a"), (160, 196, "#fff1f6"), (206, 186, "#f6a8c8")])
    + spirit(132, 172, 0.82, "down", "bloom", light="back", rim="#c8f08a", rune_col="#f6a8c8")
    + motes([(rnd(50, 214), rnd(150, 196), rnd(0.7, 1.3)) for _ in range(14)], "#c8f08a", "#f4ffe0")
    + finish())

# Windseed: a meadow at sunrise; the spirit blows a stream of glowing seeds, and far off a sapling takes root.
SCENES["windseed"] = (
    sky([(0, "#2a3a5a"), (0.5, "#8a8aa0"), (0.85, "#f0b880"), (1, "#f8d898")])
    + clouds("#4a5070", "#ffe0b0", 47, h=100, lit_op=0.7)
    + orb(40, 112, 14, "#fff0c0", halo=70, halo_op=0.85)
    + '<g filter="url(#blur1)"><path fill="#7d8090" d="M-5 116 C50 104 120 108 170 114 C210 106 240 104 270 110 V140 H-5Z"/></g>'
    + '<path fill="#7a9a4a" filter="url(#grassTex)" d="M-5 136 C70 126 180 126 270 132 V215 H-5Z"/>'
    + '<path fill="#8aae55" filter="url(#grassTex)" d="M-5 170 C80 162 190 162 270 168 V215 H-5Z"/>'
    + spirit(56, 184, 0.86, "reach", "bloom", light="left", rim="#ffe0b0", rune_col="#f6a8c8")
    + "".join(f'<path d="{d}" fill="none" stroke="#fff0c0" stroke-width="1" opacity="0.5" stroke-dasharray="1 5"/>' for d in ["M150 96 C180 90 200 100 224 120", "M150 100 C176 110 196 124 226 134"])
    + "".join(f'<g transform="translate({x:.0f} {y:.0f}) rotate({r:.0f})"><path d="M0 0 L0 -5" stroke="#fff6d8" stroke-width="0.6"/>'
              + "".join(f'<path d="M0 -5 l{2.6*math.cos(k*0.9-2.2):.1f} {2.6*math.sin(k*0.9-2.2):.1f}" stroke="#fffbe8" stroke-width="0.5"/>' for k in range(6))
              + '<circle cy="-5" r="3" fill="#ffe8a8" opacity="0.4" filter="url(#glow)"/></g>'
              for x, y, r in [(150 + i * 9 + rnd(-4, 4), 100 + i * 3.2 + rnd(-8, 8), rnd(-30, 30)) for i in range(10)])
    + '<g><path d="M232 140 L232 126" stroke="#4a6a2a" stroke-width="1.8"/><ellipse cx="228" cy="126" rx="5" ry="2.4" fill="#a6d060"/><ellipse cx="236" cy="122" rx="5" ry="2.4" fill="#bde070"/>'
    + '<path d="M232 140 C226 146 220 150 212 152 M232 140 C238 146 244 150 252 152 M232 140 L232 152" fill="none" stroke="#ffb347" stroke-width="1.2" opacity="0.8"/>'
    + '<circle cx="232" cy="130" r="12" fill="#ffe08a" opacity="0.35" filter="url(#glow)"/></g>'
    + blades(-5, 270, 160, 206, 200, ["#6f9a3a", "#8aae4a", "#a6c060"])
    + finish())


# Quake: dusk over a valley; the spirit stamps and the ground cracks in glowing rings that reach three villages.
SCENES["quake"] = (
    sky([(0, "#1a1a34"), (0.5, "#4e3a5a"), (0.85, "#c0644e"), (1, "#e89a5a")])
    + clouds("#2e2440", "#ffa880", 89, h=96, lit_op=0.6)
    + '<g filter="url(#blur1)"><path fill="#5a4a62" d="M-5 120 L30 100 L60 112 L96 92 L130 110 L170 96 L204 112 L240 94 L270 108 V150 H-5Z"/></g>'
    + '<rect y="110" width="264" height="36" fill="#c0644e" opacity="0.16" filter="url(#haze)"/>'
    + '<path fill="#5a4636" filter="url(#soilTex)" d="M-5 134 C60 126 180 126 270 132 V215 H-5Z"/>'
    + '<g fill="none" stroke-linecap="round">'
    + "".join(f'<ellipse cx="132" cy="176" rx="{rx}" ry="{rx*0.27:.1f}" stroke="#ff8a2a" stroke-width="{w+5}" opacity="0.4" stroke-dasharray="{dash}" filter="url(#glow)"/>'
              f'<ellipse cx="132" cy="176" rx="{rx}" ry="{rx*0.27:.1f}" stroke="#ffd080" stroke-width="{w}" stroke-dasharray="{dash}"/>'
              for rx, w, dash in [(40, 2.2, "18 5 9 6"), (78, 1.8, "26 7 14 9 20 6"), (118, 1.4, "30 10 18 12 24 9")])
    + "".join(f'<path d="M{132+math.cos(a)*30:.0f} {176+math.sin(a)*8:.0f} L{132+math.cos(a)*120:.0f} {176+math.sin(a)*32:.0f}" stroke="#ffb860" stroke-width="1" opacity="0.7" stroke-dasharray="6 4"/>'
              for a in [0.3, 1.2, 2.0, 2.9, 3.6, 4.4, 5.3, 6.0])
    + '</g>'
    + house(34, 166, 1.0, -16) + house(52, 162, 0.8, 12, "#7d3a2c")
    + house(214, 162, 1.0, 14) + house(232, 168, 0.85, -10, "#7d3a2c")
    + house(122, 204, 1.1, 8) + house(148, 206, 0.9, -12, "#7d3a2c")
    + spirit(132, 172, 0.84, "down", "stone", light="back", rim="#ffc08a", rune_col="#ffb347")
    + '<g filter="url(#dust)" fill="#d8a882" opacity="0.5"><ellipse cx="44" cy="164" rx="30" ry="8"/><ellipse cx="222" cy="164" rx="30" ry="8"/><ellipse cx="134" cy="204" rx="34" ry="8"/></g>'
    + "".join(f'<polygon points="{x},{y} {x+rnd(3, 7):.0f},{y+rnd(-2, 2):.0f} {x+rnd(1, 5):.0f},{y+rnd(3, 7):.0f}" fill="#8a7462" transform="rotate({rnd(0, 90):.0f} {x} {y})"/>'
              for x, y in [(74, 150), (190, 148), (100, 140), (166, 138), (60, 186), (206, 190)])
    + finish())

# Squall: a storm at sea; the spirit raises a gale from the shore and the settlers' boat is driven back out.
SCENES["squall"] = (
    sky([(0, "#0e1626"), (0.5, "#2c3c52"), (1, "#5a6c7c")])
    + clouds("#141c2c", "#8aa0b8", 97, h=130, lit_op=0.5, cover=-1.0)
    + '<path fill="#1e3448" d="M-5 120 C60 114 180 116 270 112 V215 H-5Z"/>'
    + "".join(f'<path d="M{x} {y} q10 -6 20 0 q10 -6 20 0" fill="none" stroke="#cfe4f2" stroke-width="1.2" opacity="{op}" filter="url(#foam)"/>'
              for x, y, op in [(150, 128, 0.5), (200, 136, 0.6), (120, 146, 0.5), (220, 152, 0.7), (160, 160, 0.6), (96, 166, 0.5)])
    + '<g transform="translate(206 130) rotate(-12)">'
    + '<path d="M-22 0 L22 0 L16 9 L-16 9Z" fill="#4a3222"/><path d="M-22 0 L22 0" stroke="#7a5a3a" stroke-width="1.4"/>'
    + '<path d="M0 0 L0 -30" stroke="#3a2a1f" stroke-width="1.6"/><path d="M1 -29 C14 -24 18 -12 14 -2 L1 -2Z" fill="#cbbd9e"/>'
    + '<path d="M-14 0 v-4 M-8 0 v-5 M-2 0 v-4" stroke="#1a1614" stroke-width="2.2" stroke-linecap="round"/></g>'
    + '<g filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-linecap="round"><path d="M180 142 C194 136 214 136 232 142" stroke-width="2" opacity="0.8"/></g>'
    + '<path fill="#8a7a5a" filter="url(#soilTex)" d="M-5 170 C30 160 70 158 96 166 C110 172 120 186 128 215 H-5Z"/>'
    + '<path fill="#b0a07a" opacity="0.6" d="M60 162 C80 160 96 166 110 176 C98 172 84 168 60 166Z"/>'
    + spirit(52, 188, 0.86, "reach", "water", light="right", rim="#d8eeff", rune_col="#6fd0ff")
    + '<g fill="none" stroke-linecap="round">'
    + "".join(f'<path d="{d}" stroke="#e0f0ff" stroke-width="{w}" opacity="{op}" filter="url(#wobble)"/>'
              for d, w, op in [("M86 112 C120 104 150 108 190 102 C214 98 234 104 252 98", 2.4, 0.55), ("M90 124 C126 120 160 126 196 118", 1.6, 0.45),
                               ("M84 100 C110 90 140 92 170 86", 1.4, 0.4), ("M94 136 C130 134 150 140 176 138", 1.2, 0.35), ("M100 92 C140 78 190 80 240 72", 1, 0.3)])
    + '</g>'
    + motes([(rnd(100, 250), rnd(80, 150), rnd(0.6, 1.2)) for _ in range(12)], "#bfe2ff", "#f4fcff")
    + rain(160)
    + finish())

# Wellspring: a riverbank at dawn; at the spirit's roots a spring wells up, water and gold light rising.
SCENES["wellspring"] = (
    sky([(0, "#1e2c48"), (0.5, "#5a6a8a"), (0.85, "#e8b888"), (1, "#f4d4a0")])
    + clouds("#34405e", "#ffe0b8", 103, h=100, lit_op=0.6)
    + orb(214, 108, 12, "#fff0c8", halo=60, halo_op=0.8)
    + '<g filter="url(#blur1)"><path fill="#5a6a72" d="M-5 116 C50 106 120 110 170 114 C210 106 240 104 270 110 V140 H-5Z"/>'
    + pines(range(-2, 270, 10), 118, 0.55, "#3e5058") + '</g>'
    + '<path fill="#5f8a44" filter="url(#grassTex)" d="M-5 134 C70 126 180 126 270 132 V215 H-5Z"/>'
    + '<path fill="url(#water)" d="M150 134 C170 150 176 170 210 186 C236 198 254 206 270 208 V215 H180 C160 200 150 182 134 166 C124 154 128 142 140 134Z"/>'
    + '<linearGradient id="water" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8ac0dc"/><stop offset="1" stop-color="#2a6a90"/></linearGradient>'
    + '<path d="M150 150 C160 166 176 180 206 192 M144 140 C150 150 156 160 168 170" fill="none" stroke="#e8f6ff" stroke-width="1" opacity="0.6" filter="url(#foam)"/>'
    + spirit(100, 176, 0.84, "raise", "water", light="right", rim="#ffe8b8", rune_col="#6fd0ff")
    + '<ellipse cx="100" cy="182" rx="26" ry="6" fill="#4a8ab0" opacity="0.9"/>'
    + '<ellipse cx="100" cy="182" rx="40" ry="10" fill="#ffd27a" opacity="0.35" filter="url(#glowBig)"/>'
    + '<g fill="none" stroke-linecap="round">'
    + "".join(f'<path d="M100 182 C{100+dx*0.4:.0f} {150} {100+dx*0.8:.0f} {120} {100+dx:.0f} {178}" stroke="url(#ribbon)" stroke-width="{w}" opacity="0.8" filter="url(#wobble)"/>'
              for dx, w in [(-30, 2.4), (-14, 2), (14, 2), (30, 2.4), (0, 3)])
    + '<linearGradient id="ribbon" x1="0" y1="1" x2="0" y2="0"><stop offset="0" stop-color="#4a9ad0"/><stop offset="1" stop-color="#e8f8ff"/></linearGradient>'
    + '</g>'
    + '<g fill="#e6f6ff">' + "".join(f'<circle cx="{rnd(70, 130):.0f}" cy="{rnd(108, 170):.0f}" r="{rnd(0.8, 1.8):.1f}" opacity="0.85"/>' for _ in range(16)) + '</g>'
    + motes([(rnd(70, 130), rnd(90, 160), rnd(0.8, 1.6)) for _ in range(12)], "#ffd27a", "#fff6d8")
    + blades(-5, 140, 186, 210, 110, ["#6f9a3a", "#8aae4a", "#a6c060"])
    + finish())


def portraits():
    """The select screen's portraits, 360x200: each spirit at home, lit, larger than on a card."""
    global W, H
    W, H = 360, 200
    R.seed(360)  # their own draws: adding a card scene doesn't move them
    out = {}
    # Moss: an old forest at dusk, light falling through the canopy, fireflies.
    out["moss"] = (
        sky([(0, "#101c1c"), (0.55, "#24403a"), (1, "#3a5a40")])
        + rays(200, -20, "#e0f0a8", [(60, 110), (150, 190), (230, 270), (300, 350)], op=0.2)
        + '<g filter="url(#haze)" opacity="0.7">' + "".join(f'<rect x="{x}" y="-5" width="{w}" height="210" fill="#1a2c28"/>' for x, w in [(20, 12), (96, 9), (262, 11), (318, 14)]) + '</g>'
        + pines(range(0, 366, 9), 150, 0.9, "#1c3028")
        + '<g filter="url(#blur1)">' + "".join(f'<path d="M{x} 205 C{x+4} 140 {x-2} 70 {x+3} -5 L{x+w+3} -5 C{x+w} 70 {x+w+5} 140 {x+w+2} 205Z" fill="url(#bark)" filter="url(#barkTex)"/>' for x, w in [(-6, 30), (334, 32)]) + '</g>'
        + '<path fill="#24402c" filter="url(#mossTex)" d="M-5 166 C60 156 140 160 200 158 C260 156 320 160 365 166 V205 H-5Z"/>'
        + '<circle cx="180" cy="92" r="64" fill="#a8e07a" opacity="0.16" filter="url(#glowBig)"/>'
        + moss(180, 186, 0.92, "rest", "growth", eyes=1.8, light="back", rim="#c8f08a", rune_col="#c8f08a")
        + blades(-5, 365, 172, 200, 220, ["#3d6a3a", "#55803f", "#2c4a2e", "#6e9a4a"])
        + motes([(rnd(20, 340), rnd(30, 170), rnd(0.8, 1.8)) for _ in range(26)], "#c8f08a", "#f4ffe0")
        + finish())
    # Tide: a river mouth under the moon, waves breaking around it.
    out["tide"] = (
        sky([(0, "#0b1530"), (0.55, "#1d3a66"), (1, "#3a6a92")])
        + clouds("#13203a", "#9ab8e0", 23, h=110, lit_op=0.6)
        + orb(292, 40, 11, "#eef4ff", halo=70, halo_op=0.7)
        + '<path fill="#22384a" d="M-5 120 L40 102 L80 112 L120 98 L150 114 L-5 128Z"/>'
        + '<rect y="118" width="360" height="90" fill="#1d4f7a"/>'
        + '<rect y="118" width="360" height="90" fill="#fff" filter="url(#ripple)" opacity="0.35"/>'
        + '<path d="M250 120 L330 120 L300 200 L200 200Z" fill="#cfe4ff" opacity="0.12" filter="url(#haze)"/>'
        + tide(150, 178, 0.88, "cup", "water", eyes=1.8, light="right", rim="#d8eeff", rune_col="#6fd0ff")
        + "".join(f'<path filter="url(#foam)" fill="none" stroke="#e8f6ff" stroke-width="{w}" stroke-linecap="round" opacity="0.8" d="M{x} {y} c14 -6 28 4 42 -2 c10 -4 18 2 26 0"/>' for x, y, w in [(-10, 150, 2), (60, 176, 2.4), (210, 160, 2), (270, 186, 2.4), (300, 140, 1.6), (20, 192, 2.2)])
        + motes([(rnd(40, 260), rnd(40, 170), rnd(0.6, 1.4)) for _ in range(14)], "#9fe0ff", "#f2fbff")
        + finish())
    # Cairn: hills at sunset, standing stones on the ridge, embers in the grass.
    out["cairn"] = (
        sky([(0, "#2a2140"), (0.5, "#7a4a5a"), (0.85, "#e0885a"), (1, "#f2b06a")])
        + clouds("#3a2a44", "#ffb88a", 31, h=100, lit_op=0.7)
        + orb(70, 112, 16, "#ffd08a", halo=80, halo_op=0.8)
        + '<path fill="#4a3a4e" d="M-5 132 L50 96 L90 118 L140 82 L200 120 L250 90 L300 116 L365 98 V150 H-5Z"/>'
        + '<path fill="#5a4a46" filter="url(#rockTex)" d="M-5 150 C60 128 120 140 180 132 C240 124 300 136 365 128 V205 H-5Z"/>'
        + "".join(f'<path fill="#3a3430" filter="url(#rockTex)" d="M{x} {y} l{w*0.2:.1f} {-h} l{w*0.6:.1f} -2 l{w*0.2:.1f} {h+2}Z"/>' for x, y, w, h in [(250, 132, 10, 22), (268, 130, 8, 16), (286, 131, 11, 26), (306, 133, 9, 18)])
        + cairn(180, 182, 0.9, "raise", "stone", eyes=1.8, light="left", rim="#ffc08a", rune_col="#ffb347")
        + '<path fill="#3a2e2a" d="M-5 184 C80 176 260 176 365 184 V205 H-5Z"/>'
        + blades(-5, 365, 180, 200, 160, ["#6a5a3a", "#8a7a4a", "#4a3e2e"])
        + motes([(rnd(20, 340), rnd(120, 196), rnd(0.6, 1.3)) for _ in range(18)], "#ffb347", "#fff0d0")
        + finish())
    W, H = 264, 208
    return out


PORTRAITS = portraits() if len(sys.argv) <= 2 else {}


def write(name, body, w, h, scale=2, defs=DEFS):
    with open(os.path.join(OUT, name + ".svg"), "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="{w*scale}" height="{h*scale}" viewBox="0 0 {w} {h}">\n<defs>{defs}</defs>\n{body}\n</svg>\n')


# --- frames: 300x420, one per element; the art window (18,56)-(282,264) is left transparent ---

ICONS = {  # centred on (0, 0), about 12 units across
    "water": '<path d="M0 -6 C3 -2 5 1 5 3 C5 6 3 8 0 8 C-3 8 -5 6 -5 3 C-5 1 -3 -2 0 -6Z"/>',
    "growth": '<path d="M-5 6 C-6 -2 -1 -7 6 -7 C6 0 2 6 -5 6Z"/><path d="M-5 6 L2 -1" stroke="#0a1a0a" stroke-width="0.9" fill="none"/>',
    "stone": '<path d="M-6 5 L-4 -3 L0 -6 L5 -3 L6 4 Z"/><path d="M0 -6 L-1 -1 L2 2 L0 5" stroke="#1a1410" stroke-width="1" fill="none"/>',
    "bloom": "".join(f'<ellipse cx="{3.2*math.cos(k*1.2566):.2f}" cy="{3.2*math.sin(k*1.2566):.2f}" rx="2.8" ry="1.9" transform="rotate({k*72} {3.2*math.cos(k*1.2566):.2f} {3.2*math.sin(k*1.2566):.2f})"/>' for k in range(5)) + '<circle r="1.6" fill="#ffe680"/>',
    "mist": '<path d="M-6 -1 C-6 -6 3 -7 5 -2 C7 3 -1 5 -2 1 C-3 -2 1 -3 1 -1 M-7 5 C-2 7 4 7 7 4" fill="none" stroke-width="1.6" stroke-linecap="round"/>',
}
PALETTES = {  # trim (5 stops), panel top/bottom, texture tint, gem (4 stops), ribbon, parchment top/bottom/edge, icon, footer
    "water": (["#f4f8fc", "#9fb4c8", "#e2ecf5", "#7d95ad", "#d6e2ee"], "#1a3a5c", "#0b1c30", (0.55, 0.75, 0.95), ["#f2fbff", "#7cc8f2", "#1d5f9a", "#0c2f55"], "#0c1f33", "#f3f1e8", "#dfe3de", "#7d95ad", "#8fd3ff", "#9fb4c8"),
    "growth": (["#fbf0c4", "#c9a24e", "#f3dc95", "#8a6a2a", "#e7cf8a"], "#2c4a2a", "#122412", (0.6, 0.85, 0.45), ["#fff6d8", "#f2c75a", "#a8741c", "#5a3a0c"], "#16281a", "#f5efdc", "#e6dfc6", "#a89a6a", "#b6e07a", "#c9b98a"),
    "stone": (["#f2e6d8", "#a08a7a", "#e0d2c4", "#6e5e54", "#cfc0b2"], "#3a3a46", "#1a1a22", (0.75, 0.7, 0.65), ["#fff0d0", "#ffb347", "#b2641a", "#5a2e0a"], "#22202a", "#f2ede4", "#e2dbd0", "#9a8a7a", "#ffb347", "#b8aa9a"),
    "bloom": (["#fde8ee", "#c98a9a", "#f4d2dc", "#8a5664", "#e8bcc8"], "#244232", "#0f2218", (0.85, 0.6, 0.75), ["#fff0f6", "#f29ac0", "#a8416e", "#5a1838"], "#18281e", "#f6efe8", "#e8ddd6", "#b08a96", "#f6a8c8", "#d0a8b4"),
    "mist": (["#f6f4fa", "#a9a4bc", "#e6e2f0", "#77728e", "#d8d4e4"], "#3a3c54", "#1a1b2a", (0.8, 0.8, 0.95), ["#ffffff", "#c6c8ea", "#6c6fa8", "#30325a"], "#22233a", "#f2f1f4", "#e0dfe6", "#9a98ae", "#d8dcff", "#aeaac4"),
}


def frame(element):
    trim, p0, p1, tint, gem, ribbon, pa0, pa1, pedge, icon, foot = PALETTES[element]
    defs = (f'<linearGradient id="trim" x1="0" y1="0" x2="1" y2="1">' + "".join(f'<stop offset="{i/4}" stop-color="{c}"/>' for i, c in enumerate(trim)) + '</linearGradient>'
            f'<linearGradient id="panel" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{p0}"/><stop offset="1" stop-color="{p1}"/></linearGradient>'
            f'<filter id="panelTex" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency="0.01 0.06" numOctaves="3" seed="13"/>'
            f'<feColorMatrix type="matrix" values="0 0 0 0 {tint[0]}  0 0 0 0 {tint[1]}  0 0 0 0 {tint[2]}  1.6 0 0 0 -0.95"/></filter>'
            f'<radialGradient id="gem" cx="0.35" cy="0.3" r="0.75">' + "".join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in zip((0, 0.3, 0.75, 1), gem)) + '</radialGradient>'
            f'<linearGradient id="parch" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{pa0}"/><stop offset="1" stop-color="{pa1}"/></linearGradient>'
            '<filter id="grain"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed="3"/><feColorMatrix values="0 0 0 0 0.5  0 0 0 0 0.5  0 0 0 0 0.5  0 0 0 0.10 0"/></filter>'
            '<mask id="hole"><rect width="300" height="420" fill="#fff"/><rect x="18" y="56" width="264" height="208" rx="7" fill="#000"/></mask>')
    body = f"""<g mask="url(#hole)">
<rect x="0" y="0" width="300" height="420" rx="16" fill="url(#trim)"/>
<rect x="9" y="9" width="282" height="402" rx="11" fill="url(#panel)"/>
<rect x="9" y="9" width="282" height="402" rx="11" filter="url(#panelTex)" opacity="0.35"/>
<rect x="9.5" y="9.5" width="281" height="401" rx="11" fill="none" stroke="#000" stroke-opacity="0.5" stroke-width="1"/>
<circle cx="26" cy="33" r="9" fill="{p1}" stroke="url(#trim)" stroke-width="1.4"/>
<g transform="translate(26 33) scale(0.95)" fill="{icon}" stroke="{icon}" stroke-width="0">{ICONS[element]}</g>
<circle cx="266" cy="33" r="19" fill="#000" opacity="0.6"/><circle cx="266" cy="33" r="17" fill="url(#gem)" stroke="url(#trim)" stroke-width="2.2"/>
<path d="M256 24 C260 20 266 19 270 21" stroke="#fff" stroke-width="2" fill="none" opacity="0.7" stroke-linecap="round"/>
<rect x="16" y="54" width="268" height="212" rx="9" fill="url(#trim)"/>
<rect x="18" y="56" width="264" height="208" rx="7" fill="#000"/>
<path d="M22 274 H278 L284 283 L278 292 H22 L16 283Z" fill="{ribbon}" stroke="url(#trim)" stroke-width="1.2"/>
<g transform="translate(30 283) scale(0.7)" fill="{icon}" stroke="{icon}" stroke-width="0">{ICONS[element]}</g>
<rect x="18" y="298" width="264" height="92" rx="7" fill="url(#parch)" stroke="{pedge}" stroke-width="1"/>
<rect x="18" y="298" width="264" height="92" rx="7" filter="url(#grain)"/>
<g transform="translate(236 344) scale(4.2)" fill="{pedge}" stroke="{pedge}" stroke-width="0" opacity="0.12">{ICONS[element]}</g>
<path d="M60 362 H240" stroke="{pedge}" stroke-width="0.8" opacity="0.8"/>
<text x="22" y="404" font-family="Georgia, 'Times New Roman', serif" font-size="7.5" letter-spacing="1" fill="{foot}">ROOTWAKE</text>
<g fill="{foot}"><path d="M146 400 l2 -3 l2 3 l-2 3Z"/><path d="M152 400 l2 -3 l2 3 l-2 3Z" opacity="0.5"/><path d="M140 400 l2 -3 l2 3 l-2 3Z" opacity="0.5"/></g>
</g>"""
    return defs, body


SPIRITS = ["moss", "tide", "cairn"]
if len(sys.argv) > 2:  # one spirit's cards (the scenes above were drawn with its figure)
    OUT = os.path.join(OUT, FIG)
    os.makedirs(OUT, exist_ok=True)
    for k, v in SCENES.items():
        write(k, v, W, H)
    print("wrote", len(SCENES), FIG, "cards")
else:
    for f in SPIRITS:
        subprocess.run([sys.executable, __file__, OUT, f], check=True)
    for e in PALETTES:
        d, b = frame(e)
        write("frame_" + e, b, 300, 420, defs=d)
    OUT = os.path.join(os.path.dirname(os.path.abspath(OUT)), "spirits")
    os.makedirs(OUT, exist_ok=True)
    for k, v in PORTRAITS.items():
        write(k, v, 360, 200)
    print("wrote", len(PALETTES), "frames and", len(PORTRAITS), "portraits")
