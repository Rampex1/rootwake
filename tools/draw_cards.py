"""Draws the card art: writes art/cards/*.svg (the frame and one picture of the spirit per card).
    python3 tools/draw_cards.py art/cards && sh tools/bake_cards.sh && godot --headless --import"""
import sys, os

OUT = sys.argv[1]
W, H = 248, 192  # art window, in frame units (baked at 2x)

DEFS = """
<filter id="brush" x="-20%" y="-20%" width="140%" height="140%">
  <feTurbulence type="fractalNoise" baseFrequency="0.05" numOctaves="3" seed="4" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="4" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="brushBig" x="-20%" y="-20%" width="140%" height="140%">
  <feTurbulence type="fractalNoise" baseFrequency="0.02" numOctaves="4" seed="9" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="9" xChannelSelector="R" yChannelSelector="G"/></filter>
<filter id="grain"><feTurbulence type="fractalNoise" baseFrequency="0.85" numOctaves="2" seed="2"/>
  <feColorMatrix values="0 0 0 0 0.5  0 0 0 0 0.45  0 0 0 0 0.35  0 0 0 0.2 0"/>
  <feComposite in2="SourceGraphic" operator="in"/></filter>
<filter id="glow" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="2.5"/></filter>
<filter id="soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="6"/></filter>
<filter id="fog" x="-50%" y="-50%" width="200%" height="200%"><feTurbulence type="fractalNoise" baseFrequency="0.03" numOctaves="3" seed="7" result="n"/>
  <feDisplacementMap in="SourceGraphic" in2="n" scale="18" xChannelSelector="R" yChannelSelector="G" result="d"/><feGaussianBlur in="d" stdDeviation="3"/></filter>
<linearGradient id="bark" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0" stop-color="#2a1e17"/><stop offset="0.55" stop-color="#5e4230"/><stop offset="1" stop-color="#3a2a1f"/></linearGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="0">
  <stop offset="0.45" stop-color="#ffb347" stop-opacity="0"/><stop offset="1" stop-color="#ffc66e" stop-opacity="0.9"/></linearGradient>
<linearGradient id="rimL" x1="1" y1="0" x2="0" y2="0">
  <stop offset="0.45" stop-color="#9fd8ff" stop-opacity="0"/><stop offset="1" stop-color="#bfe6ff" stop-opacity="0.8"/></linearGradient>
"""

def sky(top, mid, bottom, sun=None, sun_col="#ffd38a"):
    s = f'''<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{top}"/>
<stop offset="0.55" stop-color="{mid}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>
<rect width="{W}" height="{H}" fill="url(#sky)"/>'''
    if sun:
        x, y, r = sun
        s += f'<circle cx="{x}" cy="{y}" r="{r*1.8}" fill="{sun_col}" opacity="0.35" filter="url(#soft)"/><circle cx="{x}" cy="{y}" r="{r}" fill="{sun_col}" opacity="0.85" filter="url(#soft)"/>'
    return s

def pine(x, y, s, col="#2f4a33", light="#4d6e44"):
    h, w = 34 * s, 13 * s
    return (f'<path filter="url(#brush)" fill="{col}" d="M{x} {y-h} L{x+w*0.55} {y-h*0.55} L{x+w*0.35} {y-h*0.55} L{x+w} {y-h*0.1} L{x+w*0.15} {y-h*0.1} L{x+w*0.15} {y} L{x-w*0.15} {y} L{x-w*0.15} {y-h*0.1} L{x-w} {y-h*0.1} L{x-w*0.35} {y-h*0.55} L{x-w*0.55} {y-h*0.55}Z"/>'
            f'<path filter="url(#brush)" fill="{light}" opacity="0.7" d="M{x} {y-h} L{x+w*0.55} {y-h*0.55} L{x+w*0.2} {y-h*0.5} L{x+w*0.8} {y-h*0.14} L{x+w*0.1} {y-h*0.2}Z"/>')

def oak(x, y, s, col="#3d5a35", light="#6b8a4a"):
    return (f'<rect x="{x-2*s}" y="{y-14*s}" width="{4*s}" height="{14*s}" fill="#3a2a1f"/>'
            f'<g filter="url(#brush)"><circle cx="{x}" cy="{y-22*s}" r="{12*s}" fill="{col}"/><circle cx="{x-8*s}" cy="{y-16*s}" r="{8*s}" fill="{col}"/>'
            f'<circle cx="{x+8*s}" cy="{y-17*s}" r="{8*s}" fill="{col}"/><circle cx="{x+4*s}" cy="{y-27*s}" r="{6*s}" fill="{light}" opacity="0.7"/></g>')

def house(x, y, s, rot=0, roof="#b8402e"):
    return (f'<g filter="url(#brush)" transform="rotate({rot} {x} {y})"><rect x="{x-8*s}" y="{y-10*s}" width="{16*s}" height="{10*s}" fill="#e6d8b8"/>'
            f'<rect x="{x+2*s}" y="{y-7*s}" width="{3*s}" height="{3*s}" fill="#5a3a22"/><rect x="{x-5*s}" y="{y-6*s}" width="{3*s}" height="{6*s}" fill="#6b4a2a"/>'
            f'<path d="M{x-10*s} {y-9*s} L{x} {y-19*s} L{x+10*s} {y-9*s}Z" fill="{roof}"/></g>')

ARMS = {  # shoulders at (+-28, -100); each pose: left arm path, left hand, right arm path, right hand
    "down": ("M-26 -100 C-44 -90 -54 -66 -58 -32 L-48 -30 C-44 -60 -36 -80 -20 -90Z", (-54, -28),
             "M26 -100 C44 -90 54 -66 58 -32 L48 -30 C44 -60 36 -80 20 -90Z", (54, -28)),
    "cup": ("M-26 -100 C-44 -98 -56 -108 -62 -122 L-54 -126 C-48 -114 -38 -108 -22 -110Z", (-60, -128),
            "M26 -100 C44 -98 56 -108 62 -122 L54 -126 C48 -114 38 -108 22 -110Z", (60, -128)),
    "raise": ("M-26 -102 C-38 -118 -44 -138 -46 -158 L-38 -160 C-36 -140 -30 -122 -18 -110Z", (-43, -163),
              "M26 -102 C38 -118 44 -138 46 -158 L38 -160 C36 -140 30 -122 18 -110Z", (43, -163)),
    "reach": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
              "M26 -102 C46 -104 66 -100 86 -94 L86 -84 C66 -88 46 -90 22 -90Z", (90, -89)),
    "touch": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
              "M26 -100 C40 -82 48 -50 52 -12 L44 -10 C40 -48 34 -76 20 -90Z", (49, -8)),
    "rest": ("M-26 -100 C-36 -86 -40 -68 -40 -50 L-32 -50 C-32 -66 -28 -82 -20 -92Z", (-36, -47),
             "M26 -100 C36 -86 40 -68 40 -50 L32 -50 C32 -66 28 -82 20 -92Z", (36, -47)),
}

def spirit(x, y, s, pose, eyes=1.0, rim="rim"):
    """The island spirit: bark-and-stone body, mossy shoulders, antlers, ember eyes, roots for feet."""
    la, lh, ra, rh = ARMS[pose]
    g = f'<g transform="translate({x} {y}) scale({s})">'
    g += '<g filter="url(#brush)">'
    g += '<path fill="none" stroke="#3a2a1f" stroke-width="4" stroke-linecap="round" d="M-18 -4 C-32 -2 -44 2 -58 7 M-12 -2 C-18 4 -24 9 -30 14 M18 -4 C32 -2 46 2 60 7 M12 -2 C18 4 26 9 32 14 M0 -2 C2 6 0 12 4 18"/>'
    torso = "M-20 0 C-22 -30 -26 -60 -30 -88 C-32 -100 -26 -108 -14 -112 L14 -112 C26 -108 32 -100 30 -88 C26 -60 22 -30 20 0Z"
    g += f'<path fill="url(#bark)" d="{torso}"/>'
    g += '<path fill="none" stroke="#1e1510" stroke-width="1.6" opacity="0.6" d="M-10 -14 C-12 -44 -12 -74 -8 -104 M7 -8 C9 -38 11 -70 7 -102 M-2 -30 C0 -60 -2 -88 0 -108 M-17 -40 C-18 -60 -20 -76 -22 -92"/>'
    g += f'<path fill="url(#bark)" d="{la}"/><path fill="url(#bark)" d="{ra}"/>'
    g += f'<ellipse cx="{lh[0]}" cy="{lh[1]}" rx="8" ry="7" fill="#4a3526"/><ellipse cx="{rh[0]}" cy="{rh[1]}" rx="8" ry="7" fill="#4a3526"/>'
    g += '<path fill="#55703c" d="M-30 -94 C-24 -110 -10 -113 -4 -111 C-14 -105 -22 -98 -26 -84Z M30 -94 C24 -110 10 -113 4 -111 C14 -105 22 -98 26 -84Z"/>'
    g += '<path fill="#7d9a52" opacity="0.8" d="M-27 -100 C-22 -108 -14 -110 -9 -110 C-16 -106 -21 -101 -24 -95Z M27 -100 C22 -108 14 -110 9 -110 C16 -106 21 -101 24 -95Z"/>'
    g += '<path fill="none" stroke="#3e2c20" stroke-width="3.5" stroke-linecap="round" d="M-7 -140 C-14 -156 -24 -163 -36 -171 M-21 -159 C-27 -159 -33 -157 -37 -151 M-29 -166 C-31 -172 -30 -177 -27 -182 M7 -140 C14 -156 24 -163 36 -171 M21 -159 C27 -159 33 -157 37 -151 M29 -166 C31 -172 30 -177 27 -182"/>'
    g += '<g fill="#7d9a52"><circle cx="-36" cy="-171" r="2.6"/><circle cx="-37" cy="-151" r="2.2"/><circle cx="-27" cy="-182" r="2.2"/><circle cx="36" cy="-171" r="2.6"/><circle cx="37" cy="-151" r="2.2"/><circle cx="27" cy="-182" r="2.2"/></g>'
    g += '<path fill="#33251b" d="M-16 -110 C-20 -126 -12 -142 0 -145 C12 -142 20 -126 16 -110Z"/>'
    g += '<path fill="#8a6a48" d="M-9 -127 C-8 -136 8 -136 9 -127 C10 -119 5 -113 0 -111 C-5 -113 -10 -119 -9 -127Z"/>'
    g += '<path fill="none" stroke="#5a412c" stroke-width="1" d="M0 -134 L0 -114 M-6 -120 C-3 -118 3 -118 6 -120"/>'
    g += '</g>'
    g += f'<path fill="none" stroke="url(#{rim})" stroke-width="2.2" d="{torso}"/>'
    g += f'<circle cx="0" cy="-88" r="{4+2*eyes}" fill="#ffb347" opacity="{0.35*eyes}" filter="url(#glow)"/>'
    g += '<path fill="none" stroke="#ffcf7a" stroke-width="1.2" opacity="0.8" d="M0 -93 C3 -90 3 -86 0 -83 C-3 -86 -3 -90 0 -93Z"/>'
    for ex in (-4.5, 4.5):
        g += f'<circle cx="{ex}" cy="-125" r="{3+2.5*eyes}" fill="#ffb347" filter="url(#glow)"/><circle cx="{ex}" cy="-125" r="{1.6+0.6*eyes}" fill="#fff3c4"/>'
    return g + '</g>'

def grain():
    return f'<rect width="{W}" height="{H}" filter="url(#grain)" fill="#fff"/>'

def motes(pts, col="#ffe29a"):
    return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{col}" filter="url(#glow)"/><circle cx="{x}" cy="{y}" r="{r*0.45}" fill="#fff8de"/>' for x, y, r in pts)

def ground(d, col, f="brushBig"):
    return f'<path filter="url(#{f})" fill="{col}" d="{d}"/>'

SCENES = {}

SCENES["gather"] = (
    sky("#1f2448", "#5a4a78", "#c98a6a", (124, 60, 14), "#ffe6a6")
    + ground("M-10 140 C60 128 190 126 260 138 V200 H-10Z", "#2d3f35")
    + spirit(124, 150, 0.78, "cup")
    + "".join(pine(x, y, s) for x, y, s in [(14, 176, 1.2), (36, 170, 0.9), (56, 182, 1.3), (192, 180, 1.3), (214, 170, 0.95), (236, 178, 1.2), (84, 190, 1.0), (166, 192, 1.1)])
    + ground("M-10 182 C60 176 190 176 260 182 V200 H-10Z", "#22332b", "brush")
    + '<g fill="none" stroke="#ffe29a" stroke-width="1.2" opacity="0.5" filter="url(#glow)"><path d="M30 160 C40 130 60 110 76 52"/><path d="M210 158 C200 128 186 110 172 52"/><path d="M90 178 C96 140 100 110 108 60"/><path d="M160 180 C154 140 150 110 142 62"/></g>'
    + motes([(36, 140, 2.4), (52, 112, 2), (66, 84, 2.6), (76, 56, 3), (204, 140, 2.4), (192, 110, 2), (180, 80, 2.6), (172, 56, 3), (96, 150, 2), (104, 100, 2.4), (152, 150, 2), (146, 104, 2.4), (124, 44, 4)])
    + grain())

SCENES["awaken"] = (
    sky("#15202e", "#2c4a46", "#4f6e4e", (124, 92, 40), "#ffcf7a")
    + '<g opacity="0.35" fill="#ffe6a6" filter="url(#soft)"><path d="M124 92 L40 0 L70 0Z"/><path d="M124 92 L190 0 L222 0Z"/><path d="M124 92 L120 0 L136 0Z"/></g>'
    + "".join(oak(x, y, s, "#1f3328", "#2f4a36") for x, y, s in [(12, 120, 2.4), (236, 118, 2.6), (60, 100, 1.6), (196, 98, 1.7)])
    + spirit(124, 300, 1.55, "rest", eyes=2.2)
    + "".join(oak(x, y, s, "#2c4433", "#4b6b46") for x, y, s in [(-4, 200, 3.0), (252, 204, 3.2), (40, 210, 2.2), (210, 214, 2.3)])
    + motes([(70, 140, 2), (92, 100, 1.6), (160, 96, 1.8), (182, 136, 2.2), (124, 40, 2), (40, 70, 1.4), (210, 64, 1.6)], "#c8f08a")
    + '<g fill="#7d9a52" opacity="0.9" filter="url(#brush)"><ellipse cx="62" cy="120" rx="4" ry="2" transform="rotate(30 62 120)"/><ellipse cx="190" cy="112" rx="4" ry="2" transform="rotate(-20 190 112)"/><ellipse cx="150" cy="60" rx="3.5" ry="1.8" transform="rotate(50 150 60)"/><ellipse cx="96" cy="66" rx="3.5" ry="1.8" transform="rotate(-40 96 66)"/></g>'
    + grain())

SCENES["spread"] = (
    sky("#2a3560", "#7a6a8a", "#e8b07a", (200, 74, 16))
    + ground("M-10 120 C60 110 140 112 260 118 V200 H-10Z", "#6f8a4a")
    + ground("M-10 150 C80 140 170 142 260 148 V200 H-10Z", "#86a055", "brush")
    + spirit(66, 164, 0.82, "touch")
    + '<g fill="none" stroke-linecap="round"><g stroke="#ffb347" stroke-width="4" opacity="0.6" filter="url(#glow)">'
    + '<path d="M106 158 C130 160 150 150 176 156 C196 160 212 152 236 158"/><path d="M106 158 C124 170 150 176 170 184"/><path d="M140 156 C150 140 168 134 190 132"/></g>'
    + '<g stroke="#fff0c0" stroke-width="1.3"><path d="M106 158 C130 160 150 150 176 156 C196 160 212 152 236 158"/><path d="M106 158 C124 170 150 176 170 184"/><path d="M140 156 C150 140 168 134 190 132"/></g></g>'
    + "".join(f'<g filter="url(#brush)"><path d="M{x} {y} L{x} {y-9}" stroke="#4a6a2a" stroke-width="1.6"/><ellipse cx="{x-3}" cy="{y-8}" rx="3.5" ry="2" fill="#a6d060"/><ellipse cx="{x+3}" cy="{y-10}" rx="3.5" ry="2" fill="#bde070"/></g>' for x, y in [(176, 156), (236, 158), (170, 184), (190, 132)])
    + "".join(oak(x, y, s) for x, y, s in [(222, 118, 0.9), (18, 124, 1.0)])
    + grain())

SCENES["tremor"] = (
    sky("#2b2f55", "#8a5a6e", "#e9a05f", (200, 100, 18))
    + ground("M-10 150 L36 84 L62 110 L98 54 L136 112 L170 74 L206 120 L260 70 V200 H-10Z", "#5d4f6e")
    + '<path filter="url(#brushBig)" fill="#e8dfe6" opacity="0.85" d="M88 68 L98 54 L108 70 L101 66 L95 74Z M162 86 L170 74 L178 88 L171 84Z M250 82 L258 72 L262 84Z"/>'
    + spirit(124, 176, 0.86, "down")
    + ground("M-10 170 C50 160 100 166 124 174 C150 166 200 160 260 168 V200 H-10Z", "#6b5a3a")
    + ground("M-10 182 C40 176 80 180 104 186 L96 200 H-10Z M260 180 C210 176 170 182 146 188 L154 200 H260Z", "#3f5c2f", "brush")
    + '<path fill="none" stroke="#ffb347" stroke-width="5" filter="url(#glow)" d="M78 152 L92 166 L84 174 L104 186 M170 152 L156 166 L166 174 L146 188 M124 176 L120 186 L128 196"/>'
    + '<path fill="none" stroke="#fff0c0" stroke-width="1.5" d="M78 152 L92 166 L84 174 L104 186 M170 152 L156 166 L166 174 L146 188 M124 176 L120 186 L128 196"/>'
    + house(206, 172, 1.0, -10) + house(226, 170, 0.8, 8, "#a83a2a")
    + '<g opacity="0.55" filter="url(#soft)"><ellipse cx="80" cy="158" rx="24" ry="8" fill="#d8b58a"/><ellipse cx="168" cy="158" rx="24" ry="8" fill="#d8b58a"/><ellipse cx="216" cy="168" rx="22" ry="7" fill="#d8b58a"/></g>'
    + grain())

def furrows(x0, y0, x1, y1, n, col="#a88a4a"):
    return "".join(f'<path d="M{x0} {y0 + i*(y1-y0)/n} L{x1} {y0 + i*(y1-y0)/n + 6}" stroke="{col}" stroke-width="2.2" fill="none"/>' for i in range(n))

SCENES["overgrow"] = (
    sky("#22305a", "#6a6a8a", "#d8a878", (40, 66, 14))
    + ground("M-10 120 C60 112 160 114 260 120 V200 H-10Z", "#5f7a44")
    + f'<g filter="url(#brush)"><path d="M100 136 L260 128 L260 200 L84 200Z" fill="#c8a45e"/>{furrows(100, 140, 260, 194, 9)}</g>'
    + spirit(52, 166, 0.82, "reach")
    + '<g filter="url(#brush)" stroke="#5a3a22" stroke-width="2.2"><path d="M120 150 L240 144 M126 160 L126 146 M152 158 L152 144 M178 156 L178 142 M204 155 L204 141 M230 154 L230 140"/></g>'
    + house(232, 132, 0.9, 0, "#a83a2a")
    + '<g fill="none" stroke-linecap="round" filter="url(#brush)"><g stroke="#3f6a2a" stroke-width="4">'
    + '<path d="M128 198 C126 176 140 164 132 148 C128 138 138 130 146 132"/><path d="M164 198 C170 180 160 166 170 152 C176 144 186 146 188 138"/><path d="M206 198 C200 178 214 164 208 150 C204 140 214 132 224 128"/><path d="M100 196 C110 184 104 170 116 162"/></g>'
    + '<g stroke="#6f9a3a" stroke-width="2"><path d="M140 170 C150 168 154 160 162 162"/><path d="M186 170 C194 172 200 166 206 168"/><path d="M118 180 C126 182 130 176 138 178"/><path d="M220 140 C228 138 232 132 238 132"/></g></g>'
    + "".join(f'<g filter="url(#brush)"><circle cx="{x}" cy="{y}" r="3" fill="{c}"/><circle cx="{x}" cy="{y}" r="1.2" fill="#ffe680"/></g>' for x, y, c in [(146, 132, "#f0a0c8"), (188, 138, "#ffffff"), (224, 128, "#f0a0c8"), (116, 162, "#ffffff"), (162, 162, "#f0a0c8"), (138, 178, "#ffffff"), (206, 168, "#f0a0c8"), (238, 132, "#ffffff")])
    + '<g fill="none" stroke="#c8f08a" stroke-width="1.4" opacity="0.7" filter="url(#glow)"><path d="M98 76 C112 90 120 110 128 140"/><path d="M98 76 C130 84 160 110 186 140"/></g>'
    + grain())

SCENES["mist"] = (
    sky("#1b2440", "#3e4f6e", "#8a9aa8", (196, 40, 13), "#eef4ff")
    + ground("M-10 140 L30 106 L60 124 L96 92 L130 128 L260 116 V200 H-10Z", "#3a4a5a")
    + spirit(66, 178, 0.92, "rest", rim="rimL")
    + ground("M-10 160 C60 152 160 150 260 156 V200 H-10Z", "#4a5e4a")
    + house(150, 170, 1.1) + house(176, 166, 0.9, 0, "#a83a2a") + house(204, 172, 1.15) + house(230, 166, 0.85, 0, "#a83a2a")
    + '<g filter="url(#fog)" fill="#e8f0f6">'
    + '<path opacity="0.55" d="M70 66 C100 58 130 74 160 84 C190 94 220 96 260 104 L260 126 C220 120 190 116 160 110 C130 104 100 88 72 74Z"/>'
    + '<path opacity="0.7" d="M100 140 C140 130 190 138 260 132 L260 176 C200 182 150 176 96 170Z"/>'
    + '<path opacity="0.45" d="M-10 168 C40 160 120 164 180 172 C210 176 240 174 260 172 L260 200 H-10Z"/></g>'
    + '<g fill="none" stroke="#f4faff" stroke-width="1.4" opacity="0.6"><path d="M74 66 C96 62 116 70 136 80"/><path d="M80 72 C102 72 124 82 150 94"/></g>'
    + grain())

SCENES["flood"] = (
    sky("#1d2a48", "#4a5a7a", "#a8a088", (60, 54, 12), "#dfe8ff")
    + ground("M-10 120 C60 112 180 110 260 118 V200 H-10Z", "#5a7044")
    + spirit(124, 150, 0.78, "raise", rim="rimL")
    + f'<g filter="url(#brush)"><path d="M-10 160 L110 150 L120 200 H-10Z" fill="#c8a45e"/>{furrows(-10, 160, 110, 196, 6)}<path d="M150 152 L260 156 V200 H140Z" fill="#c8a45e"/>{furrows(150, 158, 260, 196, 6)}</g>'
    + '<g filter="url(#brushBig)"><path fill="#2f6a9a" d="M-10 200 C10 170 40 150 70 146 C96 142 110 156 124 150 C140 142 160 140 186 148 C214 156 240 150 260 140 V200Z"/>'
    + '<path fill="#4a8ec0" d="M-10 200 C20 180 50 166 80 164 C104 162 120 172 140 166 C170 158 210 170 260 160 V200Z"/></g>'
    + '<g fill="none" stroke="#dff2ff" stroke-width="2" stroke-linecap="round" filter="url(#brush)"><path d="M40 156 C52 146 66 144 76 150"/><path d="M150 146 C164 138 180 140 192 148"/><path d="M90 170 C104 164 116 166 126 172"/><path d="M200 166 C214 160 228 160 240 166"/></g>'
    + motes([(76, 150, 1.6), (192, 148, 1.6), (40, 156, 1.4), (124, 150, 1.8)], "#dff2ff")
    + '<g fill="none" stroke="#bfe6ff" stroke-width="1.3" opacity="0.6" filter="url(#glow)"><path d="M81 -13 C86 40 96 100 76 150"/><path d="M167 -13 C162 40 152 100 172 150"/></g>'
    + house(112, 156, 0.8, 18) + house(232, 156, 0.8, -14, "#a83a2a")
    + grain())

def write(name, body, w, h, scale=2):
    with open(os.path.join(OUT, name + ".svg"), "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w*scale}" height="{h*scale}" viewBox="0 0 {w} {h}">\n<defs>{DEFS}</defs>\n{body}\n</svg>\n')

for k, v in SCENES.items():
    write(k, v, W, H)

# The frame: 300x420, art window (26,58)-(274,250) left transparent. Godot draws the text.
FRAME = """
<linearGradient id="gold" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f6e2a0"/><stop offset="0.45" stop-color="#b88a3a"/><stop offset="1" stop-color="#6e4a1c"/></linearGradient>
<radialGradient id="gem" cx="0.38" cy="0.35" r="0.7"><stop offset="0" stop-color="#fff2b0"/><stop offset="0.35" stop-color="#e2a83a"/><stop offset="1" stop-color="#7a4510"/></radialGradient>
<path fill-rule="evenodd" fill="#2a1d15" d="M20 2 H280 A18 18 0 0 1 298 20 V400 A18 18 0 0 1 280 418 H20 A18 18 0 0 1 2 400 V20 A18 18 0 0 1 20 2Z M26 58 H274 V236 Q150 252 26 236Z"/>
<rect x="8" y="8" width="284" height="404" rx="14" fill="none" stroke="url(#gold)" stroke-width="3"/>
<path fill-rule="evenodd" fill="#3b2a1e" d="M24 14 H276 A10 10 0 0 1 286 24 V396 A10 10 0 0 1 276 406 H24 A10 10 0 0 1 14 396 V24 A10 10 0 0 1 24 14Z M26 58 H274 V236 Q150 252 26 236Z"/>
<path fill-rule="evenodd" filter="url(#grain)" fill="#fff" d="M24 14 H276 A10 10 0 0 1 286 24 V396 A10 10 0 0 1 276 406 H24 A10 10 0 0 1 14 396 V24 A10 10 0 0 1 24 14Z M26 58 H274 V236 Q150 252 26 236Z"/>
<g fill="none" stroke="url(#gold)" stroke-width="1.2" opacity="0.8">
  <path d="M22 406 C22 392 28 386 40 384 M278 406 C278 392 272 386 260 384"/>
  <path d="M150 410 C140 404 128 404 120 410 M150 410 C160 404 172 404 180 410"/></g>
<circle cx="150" cy="409" r="3" fill="url(#gold)"/>
<path d="M26 58 H274 V236 Q150 252 26 236Z" fill="none" stroke="url(#gold)" stroke-width="3"/>
<path d="M30 24 H246 L256 38 L246 52 H30 L22 38Z" fill="#5b3a22" stroke="url(#gold)" stroke-width="2"/>
<circle cx="262" cy="38" r="20" fill="#2a1d15" stroke="url(#gold)" stroke-width="3"/>
<circle cx="262" cy="38" r="15" fill="url(#gem)"/>
<rect x="26" y="256" width="248" height="22" rx="4" fill="#24180f" stroke="#8a6a3a" stroke-width="1"/>
<rect x="26" y="284" width="248" height="112" rx="6" fill="#efe2c2"/>
<rect x="26" y="284" width="248" height="112" rx="6" filter="url(#grain)" fill="#fff"/>
"""
write("frame", FRAME, 300, 420)
print("wrote", len(SCENES) + 1, "svgs")
