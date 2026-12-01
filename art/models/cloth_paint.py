"""Painted cloth outfits (own designs, MMO-genre look) drawn straight onto a body's own skin texture.

armor_kit.paint_on_skin bakes the body's rest-pose position, normal, AO and bone-weight maps onto its own UVs
and calls paint() here; everything is measured from the body's bones (shoulder, elbow, wrist, hip, knee,
ankle, neck), so an outfit fits any body on the same skeleton (and projects onto others with transfer_suit).
Pure numpy, no bpy. Each outfit is a function of layers, bottom to top: trousers, tunic, sleeves, belts and
sashes, trims and embroidery, each with painted light, folds, seams and the shadow it casts on the layer
under it. Cloth only: no metal.

    OUTFITS: arcanist (caster robe), ranger (woodsman tunic), acolyte (cleric robe)
"""
import numpy as np


def _ss(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def C(*rgb):
    return np.array(rgb, dtype=np.float32)


def _noise(P, f, seed, n=6):
    rng = np.random.default_rng(seed)
    acc = np.zeros(P.shape[0], dtype=np.float32)
    for _ in range(n):
        d = rng.normal(size=3)
        d /= np.linalg.norm(d)
        acc += np.sin((P @ d) * f * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.28)).astype(np.float32)
    return acc / n


class Body:
    """Per-texel coordinates on the body (rest T-pose): round the torso, along and round each arm, round each
    leg, out from the neck's base; painted light from the (softened) normals; bone regions from the weights."""

    def __init__(self, P, N, ao, R, G, H, ref):
        self.P, self.r = P, ref
        X, Y, Z = P[:, 0], P[:, 1], P[:, 2]
        self.X, self.Y, self.Z = X, Y, Z
        L = np.array([-0.3, -0.6, 0.75], dtype=np.float32)
        L /= np.linalg.norm(L)
        self.light = np.clip((N @ L + 0.35) / 1.35, 0, 1)
        self.up = np.clip(N[:, 2] * 0.5 + 0.5, 0, 1)
        self.occ = np.clip((ao - 0.2) / 0.8, 0, 1)
        self.R, self.G, self.H = R, G, H
        self.arm = (R + G) >= 0.5
        self.hand = self.arm & (G > R)
        sh, hip = ref["sh"], ref["hip"]
        self.phi = np.arctan2(X, -(Y - ref["cy"]))                   # round the torso: 0 front, +-pi back
        self.ax = np.abs(X)
        self.sa = self.ax - sh[0]                                    # along the arm from the shoulder joint
        self.tha = np.arctan2(Z - sh[2], -(Y - sh[1]))               # round the arm: 0 front, +pi/2 top
        self.phl = np.arctan2(self.ax - hip[0], -(Y - hip[1]))      # round the leg: 0 front, +pi/2 outside
        dy = Y - ref["ncy"]
        rn = np.hypot(X, dy)
        self.thn = np.arctan2(X, -dy)                               # round the neck
        up_ = Z - ref["neck_z"]
        out = np.maximum(rn - ref["nr"], 0)
        self.sneck = np.where(up_ >= 0, out - up_, np.hypot(out, up_))   # out from the neck's base (- up it)
        self.waist = ref["s1"] + 0.01
        self.torso = ~self.arm & (Z > self.waist - 0.03)
        self.leg = ~self.arm & (Z <= self.waist - 0.03)
        self.nz = _noise(P, 22.0, 11)
        self.n = P.shape[0]


def cloth(b, base, top, dark, bias=0.0):
    """Painted cloth: lit from above and the upper front, darker in the creases (AO)."""
    t = np.clip(0.08 + 0.55 * b.light + 0.37 * b.up + bias, 0, 1)[:, None]
    c = base * (1 - t) * 0.9 + top * t
    sh = np.clip((1 - b.occ) * 0.85, 0, 0.6)[:, None]
    return c * (1 - sh) + dark * sh


def folds(b, scale=1.0):
    """Hand-painted folds, few and bold, only where cloth bunches: rings at the elbows (more on the inside)
    and above the cuffs, pulls under the armpits, bunching above the waist, behind and over the knees, the
    crotch, stacked above the ankles; broken into strokes (not every ring is drawn) and warped, never even
    stripes; plus big soft value shapes everywhere. Returns (shade, crease, lit)."""
    r = b.r
    el, wr = r["el"][0] - r["sh"][0], r["wr"][0] - r["sh"][0]
    warp = _noise(b.P, 9.0, 21)
    pres = _ss(-0.2, 0.3, _noise(b.P, 16.0, 23))                 # (which strokes are drawn)
    u = np.zeros(b.n, np.float32)
    e = np.zeros(b.n, np.float32)
    # sleeves
    ea = (np.exp(-((b.sa - el) / 0.045) ** 2) * (0.55 + 0.6 * _ss(0.2, -0.8, np.sin(b.tha)))
          + 0.85 * np.exp(-((b.sa - (wr - 0.075)) / 0.04) ** 2)
          + 0.45 * np.exp(-((b.sa - 0.035) / 0.03) ** 2)) * (b.sa > 0.0)
    ua = b.sa / 0.05 + 0.7 * np.sin(b.tha * 2 + warp * 3) + 0.9 * warp
    u = np.where(b.arm, ua, u)
    e = np.where(b.arm, ea, e)
    # torso: pulls under the armpits, bunching above the waist
    dz = b.Z - (r["sh"][2] - 0.1)
    ut = (b.ax * 0.75 - dz * 0.65) / 0.05 + 0.8 * warp
    et = 0.7 * _ss(0.7, 1.35, np.abs(b.phi)) * np.exp(-((dz + 0.03) / 0.07) ** 2)
    uw = b.Z / 0.024 + 0.9 * np.sin(b.phi * 3 + warp * 2) + 0.7 * warp
    ew = 0.85 * np.exp(-((b.Z - (b.waist + 0.055)) / 0.03) ** 2)
    tor = b.torso
    u = np.where(tor, np.where(ew > et, uw, ut), u)
    e = np.where(tor, np.maximum(ew, et), e)
    # legs
    kz, az, hz = r["kn"][2], r["an"][2], r["hip"][2]
    uk = b.Z / 0.028 + 0.9 * np.sin(b.phl * 2 + warp * 2) + 0.7 * warp
    ek = 0.8 * np.exp(-((b.Z - kz) / 0.05) ** 2) * (0.6 + 0.8 * _ss(1.4, 2.8, np.abs(b.phl)))
    ue = b.Z / 0.022 + 1.0 * np.sin(b.phl * 2 + 1 + warp * 2) + 0.8 * warp
    ee = 1.0 * np.exp(-((b.Z - (az + 0.08)) / 0.04) ** 2)
    uc = ((b.ax - r["hip"][0]) * 0.8 + (b.Z - hz) * 0.6) / 0.045 + 0.6 * warp
    ec = 0.7 * np.exp(-((b.Z - (hz - 0.07)) / 0.05) ** 2) * _ss(-0.3, -1.4, b.phl)
    best = np.argmax(np.stack([ek, ee, ec]), axis=0)
    u = np.where(b.leg, np.choose(best, [uk, ue, uc]), u)
    e = np.where(b.leg, np.maximum.reduce([ek, ee, ec]), e)
    e = np.clip(e * scale, 0, 1)
    v = np.sin(2 * np.pi * u)
    crease = _ss(0.78, 0.98, v) * e * pres
    lit = _ss(0.78, 0.98, np.sin(2 * np.pi * (u + 0.11))) * e * pres
    broad = _noise(b.P, 5.0, 31) * 0.8 + _noise(b.P, 11.0, 32) * 0.4       # (big soft value shapes)
    shade = 0.45 * np.sin(2 * np.pi * u + 0.6) * e + 0.5 * broad
    return shade, crease, lit


def apply_folds(c, h, f, dark, hi, m, k=1.0):
    shade, crease, lit = f
    s = shade[m] * k
    cm = c[m] * (1 + 0.13 * s)[:, None]
    cm = cm * (1 - 0.55 * k * crease[m])[:, None] + dark * (0.55 * k * crease[m])[:, None]
    cm = cm + (hi - cm) * (0.22 * k * lit[m])[:, None]
    c[m] = cm
    h[m] += 0.35 * s - 0.25 * crease[m] * k + 0.1 * lit[m] * k


def weave(b, c, m, kind="wool", k=1.0):
    """Fine fabric texture: wool a soft mottle, linen a fine cross weave."""
    if kind == "linen":
        g = np.sin(b.X[m] * 1500 + b.Z[m] * 300) * np.sin(b.Y[m] * 1500 - b.Z[m] * 1400)
        c[m] = c[m] * (1 + 0.035 * k * g)[:, None]
    f = _noise(b.P[m], 260.0, 5, 4) * 0.6 + _noise(b.P[m], 90.0, 6, 4) * 0.4
    c[m] = c[m] * (1 + 0.05 * k * f)[:, None]


def shadow_below(c, d_out, w=0.014, k=0.4):
    """A layer's edge shadow on the layer under it: d_out = distance outside the upper layer."""
    s = k * _ss(w, 0.0, d_out) * (d_out > 0)
    c *= (1 - s)[:, None]


def band(c, h, m, d, t, w, col, dark, hi, motif=None, mcol=None, per=0.03):
    """An embroidered band (a trim) centred on d = 0, d metres across it, t metres along it: rounded, a dark
    edge either side, a lit thread line inside, an optional repeated motif."""
    q = np.abs(d) / w
    inb = m & (q < 1)
    if not inb.any():
        return inb
    qq = q[inb]
    bc = col * (0.78 + 0.32 * (1 - qq ** 2))[:, None]
    bc = bc + (hi - bc) * (0.35 * np.clip(1 - np.abs(qq - 0.62) / 0.08, 0, 1))[:, None]
    bc = bc * (1 - 0.65 * _ss(0.8, 1.0, qq))[:, None] + dark * (0.65 * _ss(0.8, 1.0, qq))[:, None]
    hh = 0.45 - 0.3 * qq
    if motif:
        tt = ((t[inb] / per) % 1.0) - 0.5
        dd = d[inb] / w
        if motif == "diamond":
            s_ = np.abs(tt) * per / (w * 0.5) + np.abs(dd) / 0.5
            fill, ring = s_ < 0.75, (s_ >= 0.75) & (s_ < 1.0)
        elif motif == "chevron":
            s_ = np.abs((tt + np.abs(dd) * w / per * 0.8 + 0.5) % 1.0 - 0.5)
            fill, ring = (s_ < 0.12) & (np.abs(dd) < 0.55), np.zeros_like(tt, bool)
        elif motif == "runes":
            k = np.floor(t[inb] / per).astype(np.int64) % 5
            x_ = tt * per / (w * 0.6)
            bar = np.abs(x_) < 0.12
            cross = (np.abs(dd - (k - 2) * 0.12) < 0.09) & (np.abs(x_) < 0.45)
            fill, ring = (bar | cross) & (np.abs(dd) < 0.55), np.zeros_like(tt, bool)
        else:   # dots
            s_ = np.hypot(tt * per, dd * w) / (w * 0.32)
            fill, ring = s_ < 0.8, (s_ >= 0.8) & (s_ < 1.0)
        bc = np.where(ring[:, None], dark * 1.1, bc)
        bc = np.where(fill[:, None], mcol * (0.85 + 0.3 * (dd > 0))[:, None], bc)
        hh = hh + 0.25 * fill
    c[inb] = bc
    h[inb] = hh
    return inb


def stitches(c, h, m, d, t, col, gap=0.009, w=0.0012):
    s = m & (np.abs(d) < w) & (((t / gap) % 1.0) < 0.55)
    c[s] = col
    h[s] -= 0.15
    return s


def seam(c, h, m, d, t, dark, col, k=0.5):
    """A sewn seam: a soft dark groove with stitches beside it."""
    g = m * _ss(0.004, 0.0, np.abs(d)) * k
    c *= (1 - 0.5 * g)[:, None]
    c += (dark - c) * (0.2 * g)[:, None]
    h -= 0.25 * g
    stitches(c, h, m, d - 0.0035, t, col)


def emblem_star(c, h, m, x, z, cx, cz, r, col, dark, n=6):
    """A stitched star (n points) centred at (cx, cz) on a front or back surface."""
    a = np.arctan2(z - cz, x - cx)
    rr = np.hypot(x - cx, z - cz)
    edge = r * (0.45 + 0.55 * np.abs(np.cos(a * n / 2)) ** 3)
    fill = m & (rr < edge)
    rim = m & (rr >= edge) & (rr < edge + 0.003)
    c[rim] = dark
    c[fill] = col * (0.8 + 0.4 * np.clip((z[fill] - cz) / r, -0.5, 1))[:, None]
    h[fill] += 0.35
    return fill


def neck_cover(b, depth):
    """Where the garment covers round the neck: depth(theta) = how far its neckline sits out from the neck's
    base (negative: up the neck); everything under the jaw if depth is None."""
    if depth is None:
        return b.H < 0.5
    return (b.sneck > depth(b.thn)) & (b.H < 0.5)


def _hem(b, base_z, slit=0.12, dag=0.0, ndag=12):
    """A tunic's hem height round the body: front and back panels down to base_z, slits up the sides,
    optionally dagged (pointed tongues)."""
    s = slit * np.exp(-((np.abs(b.phi) - np.pi / 2) / 0.2) ** 2)
    tri = np.abs(((b.phi * ndag / (2 * np.pi)) % 1.0) * 2 - 1)
    return base_z + s + dag * tri


# ------------------------------------------------------------------------------------------- the outfits

def arcanist(b):
    """A caster's robe: an indigo wrap-front robe to mid-thigh with side slits, a high collar, a plum
    mantle over the shoulders with pointed tongues and gold-thread rune trim, a crimson sash knotted at the
    hip with hanging tails, wide embroidered cuffs, a stitched star, charcoal-violet trousers."""
    r = b.r
    c = np.zeros((b.n, 3), np.float32)
    h = np.zeros(b.n, np.float32)
    rough = np.full(b.n, 0.9, np.float32)
    f = folds(b)
    an = r["an"][2]
    cover = ~b.hand & neck_cover(b, None) & (b.Z > an + 0.025)
    robe = (C(0.17, 0.15, 0.4), C(0.36, 0.33, 0.7), C(0.05, 0.04, 0.13), C(0.55, 0.52, 0.9))
    plum = (C(0.3, 0.09, 0.24), C(0.52, 0.2, 0.42), C(0.08, 0.02, 0.07), C(0.7, 0.36, 0.6))
    trous = (C(0.15, 0.13, 0.18), C(0.27, 0.24, 0.31), C(0.04, 0.035, 0.05), C(0.4, 0.36, 0.46))
    sash = (C(0.5, 0.08, 0.1), C(0.78, 0.2, 0.18), C(0.15, 0.02, 0.03), C(0.95, 0.4, 0.35))
    gold, gdark, ghi = C(0.86, 0.64, 0.28), C(0.3, 0.18, 0.06), C(1.0, 0.9, 0.62)
    # trousers (everything first; the robe paints over)
    c[:] = cloth(b, *trous[:3])
    apply_folds(c, h, f, trous[2], trous[3], cover)
    weave(b, c, cover, "wool")
    ab = cover & (b.Z < an + 0.06)                                         # ankle bands
    band(c, h, ab, b.Z - (an + 0.045), b.phl * 0.06, 0.012, C(0.24, 0.2, 0.28), trous[2], trous[3])
    legs = (c.copy(), h.copy())                                            # (the leggings on their own)
    # the robe: torso, sleeves, skirt to mid-thigh with slits
    hem = _hem(b, r["hip"][2] - 0.3, slit=0.09)
    robe_m = cover & (b.arm | (b.Z > hem))
    rc = cloth(b, *robe[:3])
    c[robe_m] = rc[robe_m]
    h[robe_m] = 0.0
    apply_folds(c, h, f, robe[2], robe[3], robe_m)
    weave(b, c, robe_m, "wool")
    leg_under = cover & ~robe_m
    shadow_below(c, np.where(leg_under, hem - b.Z, -1), 0.02, 0.45)
    band(c, h, cover & ~b.arm & (b.Z > hem - 0.02), b.Z - (hem + 0.012), b.phi * 0.17, 0.011, gold, gdark, ghi,
         "runes", C(0.45, 0.07, 0.1), per=0.028)
    # the wrap front: a diagonal closure from the left of the neck to the right of the waist, then straight
    # down; the overlapping flap trimmed in gold, its shadow on the panel under it
    x0, z0 = 0.045, r["neck_z"] - 0.02
    x1, z1 = -0.11, b.waist + 0.04
    vx, vz = x1 - x0, z1 - z0
    ln = np.hypot(vx, vz)
    vx, vz = vx / ln, vz / ln
    dw = np.where(b.Z > z1, (b.X - x0) * vz - (b.Z - z0) * vx, -(b.X - x1))   # (> 0 on the flap's side)
    tw = np.where(b.Z > z1, (b.X - x0) * vx + (b.Z - z0) * vz, ln + (z1 - b.Z))
    front = robe_m & ~b.arm & (np.abs(b.phi) < 1.25) & (b.Z < z0 + 0.01)
    shadow_below(c, np.where(front, -dw, -1), 0.018, 0.4)
    band(c, h, front, dw - 0.011, tw, 0.011, gold, gdark, ghi, "diamond", C(0.45, 0.07, 0.1), per=0.026)
    emblem_star(c, h, front & (dw > 0.03), b.X, b.Z, -0.085, r["s3"] + 0.02, 0.035, gold, gdark)
    # sleeves: wide embroidered cuffs, a thin band above them
    wr = r["wr"][0] - r["sh"][0]
    sl = robe_m & b.arm
    band(c, h, sl, b.sa - (wr - 0.035), b.tha * 0.045, 0.024, gold, gdark, ghi, "diamond", C(0.45, 0.07, 0.1),
         per=0.024)
    band(c, h, sl, b.sa - (wr - 0.075), b.tha * 0.045, 0.005, gold, gdark, ghi)
    # the mantle: over the shoulders and the top of the chest and back, pointed tongues, rune trim
    Lm = 0.1 + 0.04 * np.abs(((b.thn * 7 / (2 * np.pi)) % 1.0) * 2 - 1)
    dm = Lm - b.sneck
    mant = cover & ~b.arm & (dm > 0) & (b.Z < r["neck_z"] + 0.005)
    shadow_below(c, np.where(cover & ~mant & ~b.arm, -dm, -1), 0.02, 0.45)
    mc = cloth(b, *plum[:3], bias=0.05)
    c[mant] = mc[mant]
    h[mant] = 0.2
    weave(b, c, mant, "wool")
    band(c, h, mant, dm - 0.011, b.thn * 0.15, 0.01, gold, gdark, ghi, "runes", C(0.15, 0.12, 0.4), per=0.026)
    # the high collar: plum with a gold top edge
    col_m = cover & ~b.arm & (b.Z >= r["neck_z"] + 0.005)
    c[col_m] = mc[col_m]
    band(c, h, col_m, (b.H - 0.42) * 0.12, b.thn * 0.07, 0.008, gold, gdark, ghi)
    # the sash: crimson round the waist, knotted on the left hip, two tails hanging
    sm = cover & ~b.arm & (np.abs(b.Z - b.waist) < 0.032)
    pk = 0.95
    knot = cover & ~b.arm & (np.hypot((b.phi - pk) * 0.17, (b.Z - b.waist) * 1.0) < 0.035)
    tails = np.zeros(b.n, bool)
    for k, (off, ln_) in enumerate(((0.0, 0.3), (0.2, 0.24))):
        p = pk + off + (b.waist - b.Z) * 0.6
        wdt = 0.035 * np.clip((b.waist - b.Z) / 0.04, 0.4, 1) - 0.06 * np.clip((b.waist - ln_ - b.Z + 0.06) / 0.06, 0, 1)
        tails |= cover & ~b.arm & (b.Z < b.waist) & (b.Z > b.waist - ln_) & (np.abs((b.phi - p) * 0.17) < np.maximum(wdt, 0))
    shadow_below(c, np.where(cover & ~sm & ~tails, np.minimum(np.abs(b.Z - b.waist) - 0.032, 1.0), -1), 0.012, 0.4)
    sk = sm | tails | knot
    sc = cloth(b, *sash[:3], bias=0.05)
    c[sk] = sc[sk]
    h[sk] = 0.3
    fs = (np.sin((b.phi * 0.17 + (b.Z - b.waist) * 0.4) / 0.012) * 0.5 + 0.5)
    c[sm] *= (0.82 + 0.3 * fs[sm])[:, None]
    c[tails] *= (0.85 + 0.25 * np.sin(b.Z[tails] / 0.02 + b.phi[tails] * 4) * 0.5 + 0.12)[:, None]
    kq = np.hypot((b.phi - pk) * 0.17, (b.Z - b.waist)) / 0.035
    c[knot] = (sc[knot] * (1.15 - 0.45 * kq[knot] ** 2)[:, None])
    h[knot] = 0.6 - 0.4 * kq[knot]
    band(c, h, sm, b.Z - (b.waist + 0.028), b.phi * 0.17, 0.004, gold, gdark, ghi)
    band(c, h, sm, b.Z - (b.waist - 0.028), b.phi * 0.17, 0.004, gold, gdark, ghi)
    # seams: shoulders (the sleeve sewn on), the sides
    seam(c, h, cover & ~mant & (np.abs(b.sa - 0.01) < 0.01), b.sa - 0.01, b.tha * 0.05, robe[2], C(0.5, 0.46, 0.8))
    seam(c, h, robe_m & ~mant & ~sk & ~b.arm, (np.abs(b.phi) - np.pi / 2) * 0.15, b.Z, robe[2], C(0.5, 0.46, 0.8), 0.4)
    trim = gold.sum()
    rough[(np.abs(c.sum(axis=1) - trim) < 0.6) & cover] = 0.65
    return c, h, cover, rough, cover & (b.arm | (b.Z > hem)), legs     # (the top garment's part; the leggings alone)


def ranger(b):
    """A woodsman's outfit: a forest-green linen tunic with short sleeves and a dagged hem, a laced V-neck,
    a cream undershirt's sleeves to the wrist with tied cuffs, a brown cloth belt knotted at the front, brown
    wool trousers, the shins bound in oatmeal cloth wraps."""
    r = b.r
    c = np.zeros((b.n, 3), np.float32)
    h = np.zeros(b.n, np.float32)
    rough = np.full(b.n, 0.92, np.float32)
    f = folds(b)
    an, kn = r["an"][2], r["kn"][2]
    vneck = lambda th: 0.012 + 0.1 * np.exp(-(th / 0.2) ** 2)
    cover = ~b.hand & neck_cover(b, vneck) & (b.Z > an + 0.025)
    green = (C(0.16, 0.28, 0.12), C(0.36, 0.52, 0.24), C(0.04, 0.08, 0.03), C(0.55, 0.7, 0.38))
    cream = (C(0.6, 0.53, 0.4), C(0.86, 0.8, 0.66), C(0.24, 0.19, 0.13), C(0.95, 0.9, 0.78))
    brown = (C(0.26, 0.17, 0.1), C(0.44, 0.3, 0.18), C(0.07, 0.04, 0.02), C(0.58, 0.42, 0.28))
    wrap = (C(0.55, 0.47, 0.34), C(0.78, 0.7, 0.55), C(0.2, 0.15, 0.1), C(0.88, 0.82, 0.7))
    belt = (C(0.3, 0.18, 0.1), C(0.5, 0.33, 0.2), C(0.08, 0.04, 0.02), C(0.62, 0.45, 0.3))
    # trousers
    c[:] = cloth(b, *brown[:3])
    apply_folds(c, h, f, brown[2], brown[3], cover)
    weave(b, c, cover, "wool")
    # shin wraps: a band wound round from below the knee to the ankle, each turn overlapping the one below
    wm = cover & b.leg & (b.Z < kn - 0.03) & (b.Z > an + 0.025)
    u = (b.Z + b.phl * 0.012) / 0.026
    fu = u - np.floor(u)
    wc = cloth(b, *wrap[:3])
    wc = wc * (0.72 + 0.4 * fu)[:, None]
    wc = wc * (1 - 0.6 * _ss(0.12, 0.0, fu))[:, None] + wrap[2] * (0.6 * _ss(0.12, 0.0, fu))[:, None]
    wc = wc + (wrap[3] - wc) * (0.3 * np.clip(1 - np.abs(fu - 0.85) / 0.06, 0, 1))[:, None]
    c[wm] = wc[wm]
    h[wm] = (0.2 + 0.4 * fu - 0.4 * _ss(0.12, 0.0, fu))[wm]
    weave(b, c, wm, "linen", 1.5)
    shadow_below(c, np.where(cover & b.leg & ~wm & (b.Z > an + 0.025), b.Z - (kn - 0.03), -1), 0.015, 0.4)
    legs = (c.copy(), h.copy())
    # the undershirt's sleeves (cream linen) to the wrists, tied cuffs
    wr = r["wr"][0] - r["sh"][0]
    us = cover & b.arm
    uc = cloth(b, *cream[:3])
    c[us] = uc[us]
    h[us] = 0.0
    apply_folds(c, h, f, cream[2], cream[3], us, 1.2)
    weave(b, c, us, "linen")
    for o in (0.03, 0.055):
        band(c, h, us, b.sa - (wr - o), b.tha * 0.045, 0.004, belt[0], belt[2], belt[3])
    # the tunic: torso, short sleeves, dagged hem with slits
    hem = _hem(b, r["hip"][2] - 0.15, slit=0.1, dag=0.03, ndag=14)
    sleeve_end = 0.13
    tun = cover & ((b.arm & (b.sa < sleeve_end)) | (~b.arm & (b.Z > hem)))
    shadow_below(c, np.where(cover & ~b.arm & ~tun, hem - b.Z, -1), 0.02, 0.45)
    shadow_below(c, np.where(us & ~tun, b.sa - sleeve_end, -1), 0.015, 0.45)
    tc = cloth(b, *green[:3])
    c[tun] = tc[tun]
    h[tun] = 0.15
    apply_folds(c, h, f, green[2], green[3], tun)
    weave(b, c, tun, "linen")
    # hems: a turned edge (a darker band with a stitched line)
    hm = tun & ~b.arm & (b.Z < hem + 0.016)
    c[hm] *= 0.82
    stitches(c, h, tun & ~b.arm, b.Z - (hem + 0.01), b.phi * 0.17, C(0.62, 0.7, 0.45))
    sm = tun & b.arm & (b.sa > sleeve_end - 0.018)
    c[sm] *= 0.82
    stitches(c, h, tun & b.arm, b.sa - (sleeve_end - 0.01), b.tha * 0.045, C(0.62, 0.7, 0.45))
    # the V-neck: its edge turned and stitched, laced across with a leather thong through eyelets
    dv = b.sneck - vneck(b.thn)
    ne = tun & (dv < 0.014)
    c[ne] *= 0.85
    stitches(c, h, tun, dv - 0.008, b.thn * 0.1, C(0.62, 0.7, 0.45))
    vfront = (np.abs(b.thn) < 0.5) & (b.H < 0.5) & ~b.arm & (b.sneck < vneck(b.thn) + 0.01) & (b.sneck > 0.02)
    ey = vfront & (np.abs(dv - 0.006) < 0.004) & (np.abs(((b.Z / 0.02) % 1.0) - 0.5) < 0.2)
    l1, l2 = ((b.Z + b.X * 1.3) / 0.022) % 1.0, ((b.Z - b.X * 1.3) / 0.022) % 1.0      # (criss-cross)
    lace = vfront & (dv < 0.008) & ((np.abs(l1 - 0.5) < 0.08) | (np.abs(l2 - 0.5) < 0.08)) & (b.sneck > 0.028)
    c[lace] = brown[0] * 1.2
    h[lace] = 0.4
    c[ey] = C(0.08, 0.05, 0.03)
    cover = cover | lace
    # the belt: brown cloth, knotted at the front, its ends hanging
    bm = cover & ~b.arm & (np.abs(b.Z - b.waist) < 0.02)
    shadow_below(c, np.where(cover & ~bm & ~b.arm, np.abs(b.Z - b.waist) - 0.02, -1), 0.01, 0.35)
    bc = cloth(b, *belt[:3])
    c[bm] = bc[bm] * (0.85 + 0.3 * (1 - np.abs(b.Z[bm] - b.waist) / 0.02))[:, None]
    h[bm] = 0.35
    pk = -0.35
    kq = np.hypot((b.phi - pk) * 0.17, b.Z - b.waist) / 0.028
    knot = cover & ~b.arm & (kq < 1)
    c[knot] = bc[knot] * (1.15 - 0.5 * kq[knot] ** 2)[:, None]
    for off in (-0.04, 0.05):
        p = pk + off + (b.waist - b.Z) * 0.4
        e_ = cover & ~b.arm & (b.Z < b.waist) & (b.Z > b.waist - 0.17) & (np.abs((b.phi - p) * 0.17) < 0.009)
        c[e_] = bc[e_] * (0.9 + 0.2 * (np.abs((b.phi[e_] - p[e_]) * 0.17) < 0.004))[:, None]
        h[e_] = 0.3
    seam(c, h, tun & ~b.arm & (np.abs(np.abs(b.phi) - np.pi / 2) < 0.08), (np.abs(b.phi) - np.pi / 2) * 0.15, b.Z,
         green[2], C(0.62, 0.7, 0.45), 0.4)
    return c, h, cover, rough, cover & (b.arm | (b.Z > hem)), legs     # (the top garment's part; the leggings alone)


def acolyte(b):
    """A cleric's robe: cream wool to mid-thigh with side slits, a round neck with a crimson collar band, a
    crimson stole down the front and back with gold borders and a stitched sun, a twisted rope belt knotted
    at the hip with a tasselled cord, crimson cuffs, grey-brown trousers."""
    r = b.r
    c = np.zeros((b.n, 3), np.float32)
    h = np.zeros(b.n, np.float32)
    rough = np.full(b.n, 0.9, np.float32)
    f = folds(b)
    an = r["an"][2]
    rneck = lambda th: 0.012 + 0.012 * np.exp(-(th / 0.5) ** 2)
    cover = ~b.hand & neck_cover(b, rneck) & (b.Z > an + 0.025)
    cream = (C(0.66, 0.6, 0.5), C(0.92, 0.88, 0.78), C(0.3, 0.25, 0.2), C(1.0, 0.97, 0.9))
    red = (C(0.5, 0.07, 0.09), C(0.76, 0.16, 0.16), C(0.15, 0.02, 0.03), C(0.92, 0.35, 0.3))
    trous = (C(0.3, 0.27, 0.24), C(0.47, 0.43, 0.38), C(0.09, 0.08, 0.07), C(0.6, 0.56, 0.5))
    rope = (C(0.62, 0.5, 0.32), C(0.85, 0.74, 0.52), C(0.25, 0.18, 0.1), C(0.95, 0.88, 0.7))
    gold, gdark, ghi = C(0.88, 0.66, 0.28), C(0.32, 0.19, 0.06), C(1.0, 0.92, 0.64)
    c[:] = cloth(b, *trous[:3])
    apply_folds(c, h, f, trous[2], trous[3], cover)
    weave(b, c, cover, "wool")
    legs = (c.copy(), h.copy())
    hem = _hem(b, r["hip"][2] - 0.32, slit=0.1)
    robe_m = cover & (b.arm | (b.Z > hem))
    shadow_below(c, np.where(cover & ~robe_m, hem - b.Z, -1), 0.02, 0.45)
    rc = cloth(b, *cream[:3])
    c[robe_m] = rc[robe_m]
    h[robe_m] = 0.0
    apply_folds(c, h, f, cream[2], cream[3], robe_m)
    weave(b, c, robe_m, "wool")
    band(c, h, cover & ~b.arm & (b.Z > hem - 0.02), b.Z - (hem + 0.01), b.phi * 0.17, 0.009, red[0], red[2], red[3])
    # the collar band
    dn = b.sneck - rneck(b.thn)
    band(c, h, robe_m & ~b.arm, dn - 0.012, b.thn * 0.1, 0.012, red[0], red[2], red[3], "dots", gold, per=0.022)
    # the stole: front and back, a crimson panel with gold borders, pointed below the waist
    zt = r["hip"][2] - 0.1
    for back in (False, True):
        sideok = (np.abs(b.phi) > np.pi - 0.9) if back else (np.abs(b.phi) < 0.9)
        wdt = 0.062 - 0.06 * np.clip((zt + 0.06 - b.Z) / 0.06, 0, 1)
        st = robe_m & ~b.arm & sideok & (b.X * 0 + np.abs(b.X) < wdt) & (b.Z > zt) & (dn > 0.02)
        dst = wdt - np.abs(b.X)
        shadow_below(c, np.where(robe_m & ~b.arm & sideok & ~st & (b.Z > zt), -dst, -1), 0.014, 0.35)
        sc = cloth(b, *red[:3], bias=0.04)
        c[st] = sc[st]
        h[st] = 0.25
        weave(b, c, st, "wool")
        band(c, h, st, dst - 0.008, b.Z, 0.007, gold, gdark, ghi)
        emblem_star(c, h, st, b.X, b.Z, 0.0, r["s3"] - 0.01, 0.042, gold, gdark, n=12)
    # cuffs
    wr = r["wr"][0] - r["sh"][0]
    sl = robe_m & b.arm
    band(c, h, sl, b.sa - (wr - 0.03), b.tha * 0.045, 0.02, red[0], red[2], red[3], "dots", gold, per=0.02)
    # the rope belt: twisted, knotted on the right hip, a cord hanging with a tassel
    rm = cover & ~b.arm & (np.abs(b.Z - b.waist) < 0.013)
    tw = ((b.phi * 0.17 * 1.0 + (b.Z - b.waist) * 1.6) / 0.011) % 1.0
    rcl = cloth(b, *rope[:3])
    shadow_below(c, np.where(cover & ~rm & ~b.arm, np.abs(b.Z - b.waist) - 0.013, -1), 0.01, 0.4)
    c[rm] = (rcl * (0.65 + 0.5 * np.sin(np.pi * tw))[:, None])[rm]
    h[rm] = (0.3 + 0.4 * np.sin(np.pi * tw))[rm]
    pk = -0.9
    kq = np.hypot((b.phi - pk) * 0.17, b.Z - b.waist) / 0.024
    knot = cover & ~b.arm & (kq < 1)
    c[knot] = rcl[knot] * (1.15 - 0.5 * kq[knot] ** 2)[:, None]
    p = pk + (b.waist - b.Z) * 0.25
    cord = cover & ~b.arm & (b.Z < b.waist) & (b.Z > b.waist - 0.26) & (np.abs((b.phi - p) * 0.17) < 0.006)
    tz = b.waist - 0.26
    tas = cover & ~b.arm & (b.Z <= tz + 0.005) & (b.Z > tz - 0.06) & (np.abs((b.phi - p) * 0.17) < 0.006 + (tz - b.Z) * 0.25)
    c[cord] = (rcl * (0.7 + 0.45 * np.sin(np.pi * (((b.Z * 1.0) / 0.01) % 1.0)))[:, None])[cord]
    c[tas] = (rcl * (0.75 + 0.35 * np.sin(b.phi * 400))[:, None])[tas]
    h[cord | tas] = 0.3
    seam(c, h, robe_m & ~b.arm & (np.abs(np.abs(b.phi) - np.pi / 2) < 0.08), (np.abs(b.phi) - np.pi / 2) * 0.15, b.Z,
         cream[2], C(0.85, 0.8, 0.7), 0.4)
    rough[(np.abs(c - gold).sum(axis=1) < 0.25) & cover] = 0.65
    return c, h, cover, rough, cover & (b.arm | (b.Z > hem)), legs     # (the top garment's part; the leggings alone)


OUTFITS = {"arcanist": arcanist, "ranger": ranger, "acolyte": acolyte}


def paint(outfit, P, N, ao, R, G, H, filled, ref):
    """The outfit on a body's texel maps (res x res): returns colour (sRGB), relief, cover mask, roughness, the
    chest mask (what belongs to the top garment), and the leggings on their own (colour, relief, mask): what
    the legs look like under any top, so a top and leggings from different outfits layer."""
    res = P.shape[0]
    cand = filled & (H < 0.9) & (P[..., 2] > ref["an"][2] - 0.02)
    idx = np.nonzero(cand)
    b = Body(P[idx], N[idx], ao[idx], R[idx], G[idx], H[idx], ref)
    c, h, cov, rough, top, (lc, lh) = OUTFITS[outfit](b)
    col = np.zeros((res, res, 3), np.float32)
    hei = np.zeros((res, res), np.float32)
    cover = np.zeros((res, res), bool)
    rgh = np.full((res, res), 0.9, np.float32)
    col[idx] = np.clip(c, 0, 1)
    hei[idx] = np.where(cov, h, 0)
    cover[idx] = cov
    chest = np.zeros((res, res), bool)
    chest[idx] = top
    lcol = np.zeros((res, res, 3), np.float32)        # the leggings on their own, where they are (below the waist)
    lhei = np.zeros((res, res), np.float32)
    legs = np.zeros((res, res), bool)
    lm = cov & ~b.arm & (b.Z < b.waist + 0.03)
    lcol[idx] = np.clip(lc, 0, 1)
    lhei[idx] = np.where(lm, lh, 0)
    legs[idx] = lm
    rgh[idx] = rough
    return col, hei, cover, rgh, chest, lcol, lhei, legs
