"""Pauldrons: a shoulder-pad MESH shared by every body, a texture per pauldron ITEM (the boots' and gloves'
recipe: art/models/boots.py, gloves.py).

One mesh, "pauldrons", built from formulas (not from the body's skin: a pad stands well off the shoulder),
layered plate after the user's references (2026-11-30: "it look like a bowl"), never a smooth dome:
  - the CAP: an arched plate over the shoulder, from beside the neck over the top and down the outside of
    the arm (a section of a barrel running front to back, its ends rounded in, a keel along its crown, its
    lower edge flaring out);
  - two LAMES hanging under it down the outside of the arm, each tucked under the plate above, flaring out;
  - a CREST: a wing standing up from under the cap's neck edge, leaning out, rising to a point at the back;
  - a BOSS on the cap's outside: a round medallion with four spikes.
Every plate is a thick shell with a raised FRAME round all its edges (an inset panel inside it), a rounded
wall round its edge and a lining. Each plate is a grid of (a across, b along) whose samples come from its
arc lengths on the template, dense at the edges (the frame's steps): the same vertices and UVs on every body,
so every texture fits every body. UVs are laid out analytically (one rectangle per plate face, strips for
the walls, packed into one texture), and the painter reads each texel's plate and metres back off them.
The left pad is built per body in the pose the game shows most, arms hanging (IDLE_DROP below the T-pose);
the right pad is its mirror (one texture paints both). Sizes: the male's on the elf male, 2/3 of it on both
female bodies (the user's call: 2026-11-30). The pad sits GAP above the shoulder of the arms-down body
(moved up as one rigid piece).

Rig: the cap, lames and boss are 100% on a helper bone per side, pauldron_l/r (a child of the clavicle, its
head the hinge on top of the shoulder), which the game swings by part of the upper arm's swing (PadHinge), so
the pad rises with an overhead strike but never swings into the head. The crest rides the clavicle and spine
(on the pad bone it would swing into the head).

    blender -b --python art/models/pauldrons.py -- [items=a,b] [res=1024] [out=<preview dir>] [bodies=male,...]

Writes assets/chars/pauldrons/: pauldrons_<body>.glb (skinned to the 65 bones + pauldron_l/r), and
<item>_{basecolor,normal,orm}.png. No hide mask: nothing of the body is under a pad.
Review in the game's own renderer: scripts/visuals/dev/piece_sheet.gd --shoulders=<item> --view=shoulders.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh
import bpy
from mathutils import Matrix, Vector

import armor_kit as K
import boots as B

MESH = "pauldrons"
ITEMS = ["warrior", "emberguard", "arcanist", "ranger", "acolyte"]
SCALE = {"male": 1.0, "female": 2 / 3, "elf_male": 1.0, "elf_female": 2 / 3}
IDLE_DROP = 68.0               # (degrees: the game's idle arm hangs this far below the T-pose)
GAP = 0.009                    # (the least gap between a pad's lining and the arms-down shoulder: it sits low,
                               # the shoulder inside it (the user, 2026-11-30: "want more to cover the shoulder"))

# the shapes at the male's size (metres; scaled per body)
R0, RY, PHI = 0.138, 0.158, math.radians(76)    # the cap: its arch's radius; front to back (a flatter curve),
                                               # how far round it wraps the shoulder's front and back
TH_HI, TH_LO = math.radians(122), math.radians(-48)   # (the arch: from beside the neck down the arm's outside)
FRONT = 0.16
TAPER, ROUND = 0.38, 0.85      # (the wrap narrowing down the arm: a shield's outline, wide round top, narrow
                               # foot (the user's reference, 2026-11-30: "narrow, converging in the bottom"))
KEEL, FLARE, TIPS = 0.016, 0.014, 0.018   # (a sharp keel down the outer face; the lower edge flaring out; its
                                          # front and back corners drawn out into points)
THICK = 0.030                  # (a plate's shell under its panel: chunky, set per plate (Plate.thick))
# the lames: angle out from straight down, height, length (a fraction of the cap's)
LAMES = [(math.radians(12), 0.058, 1.0), (math.radians(22), 0.052, 0.92)]
OVER, WRAP = 0.014, 0.012       # (each lame's top hidden under the plate above; the lames curving round the arm)
LAME_NARROW = 0.17             # (the lames shorter front to back down the foot: converging)
LAME_A = 0.22                  # (the share of the pad's a down its lames)
BSTRIP = 0.014                 # (the painted backing plate showing round the cap's top, front and back)
# ONE shell (the user, 2026-11-30: "make it one mesh, same shape, the layers in the texture"): the cap's arch
# carries on down through the lames; the backing plate, the lames and their frames are painted on it
# the crests, a fan of two blades by the neck: (height, lean out, length, in toward the head, back)
CRESTS = [(0.13, math.radians(24), 0.78, 0.0, 0.0), (0.15, math.radians(16), 0.62, 0.018, 0.025)]
BOSS_AB, BOSS_R, BOSS_H, SPIKE_L = (0.72, 0.5), 0.04, 0.018, 0.038
# the raised frame round each plate's edges: height (over the panel) by metres in from the edge
FRAME_E = [0.0, 0.003, 0.012, 0.017, 0.022]
FRAME_R = [0.01, 0.019, 0.019, 0.006, 0.0]
STEP = 0.03                    # (grid spacing inside the frame)
WALL = (0.0, 0.022, 0.044)     # (a wall's UV rows: the frame's edge, its rounded middle, the lining's edge)
NB = 20                        # (round the boss)
# the boss's section: (out from its centre, up), fractions of BOSS_R and BOSS_H; rows 0-5 its face, 5-7 its side
BOSS = [(0.0, 1.0), (0.42, 0.95), (0.7, 0.8), (0.76, 0.98), (0.92, 0.98), (1.0, 0.75), (1.0, 0.0), (0.96, -0.5)]


def sm(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ one body's frame

class Frame:
    """Where the left pad goes on one body (Blender space: left = +x, front = -y, up = +z)."""

    def __init__(self, fit, key):
        self.s = s = SCALE[key]
        J = fit.bone("upperarm_l")
        self.J = J
        head = [v.co for v, d in zip(fit.bm.verts, fit.dom) if d == "Head"]
        # (the head's half-width, the elves' ears left out: they reach past 0.1)
        self.hw = min(0.095, max(abs(p.x) for p in head))
        ears = [p for p in head if abs(p.x) > self.hw + 0.006]
        self.ear_z = min((p.z for p in ears), default=9.0)
        sh = [v.co.z for v, d in zip(fit.bm.verts, fit.dom) if abs(v.co.x - J.x) < 0.02 and
              abs(v.co.y - J.y) < 0.04 and d not in ("Head", "neck_01")]
        self.P = Vector((J.x, J.y, max(sh)))         # the hinge: the top of the shoulder over the joint
        self.x, self.y, self.z = Vector((1.0, 0.0, 0.0)), Vector((0.0, -1.0, 0.0)), Vector((0.0, 0.0, 1.0))
        # the cap's arch centred a little outside the joint, its neck edge clear of the head (raised: place())
        ox = max(J.x + 0.015 * s, self.hw + 0.022 - R0 * s * math.cos(TH_HI))
        self.O = Vector((ox, J.y - 0.004, J.z - 0.03 * s))
        self.crest_up = 0.0                           # (the crests' feet lifted off the shoulders: place())


# ------------------------------------------------------------------ the plates' surfaces (no frame yet)

def shell_S(fr, a, b, th_hi, th_lo, wrap=1.0, keel=True, flare=True, tips=True):
    """A shell over the shoulder. a: across the arch, 0 by the neck .. 1 down the arm's outside; b: 0 back ..
    1 front. Curved both ways (cos^ROUND, flatter front to back), its front and back wrapping down round the
    shoulder (its front face covering the shoulder: the user, 2026-11-30), the wrap narrowing only below the
    shoulder, down the arm (a shield's foot; by the arch's angle: every layer narrows alike)."""
    s = fr.s
    th = th_hi + (th_lo - th_hi) * a
    t = 2.0 * b - 1.0
    # (the front wraps further in, curling round to close the front below the shoulder: the user, 2026-11-30)
    fw = 1.0 + FRONT * sm(0.0, 1.0, t) * sm(math.radians(70), math.radians(0), th)
    ph = t * min(math.radians(88), PHI * wrap * fw) * (1.0 - TAPER * (1.0 - 0.6 * sm(0.0, 1.0, t)) * sm(math.radians(-16), TH_LO, th))
    y = RY * s * math.sin(ph)
    R = R0 * s * math.cos(ph) ** ROUND
    if keel:          # (a sharp keel down the middle of the outer face, fading over the crown and at the foot)
        kt = sm(math.radians(118), math.radians(92), th) * sm(math.radians(-8), math.radians(28), th)
        R += KEEL * s * kt * math.exp(-abs(y) / (0.022 * s))
    if flare:
        R += FLARE * s * sm(0.72, 1.0, a)
    p = fr.O + fr.x * (R * math.cos(th)) + fr.z * (R * math.sin(th)) + fr.y * y
    if tips:          # (the foot's corners drawn out and down into points)
        c = sm(0.7, 1.0, a) * abs(t) ** 5
        p += fr.y * (math.copysign(0.35 * TIPS * s * c, t)) - fr.z * (TIPS * s * c)
    return p


def cap_S(fr, a, b):
    return shell_S(fr, a, b, TH_HI, TH_LO)


def _ldir(fr, ang):
    return (fr.x * math.sin(ang) - fr.z * math.cos(ang)).normalized()


def pad_S(fr, a, b):
    """The whole pad, one surface: a 0 .. 1 - LAME_A the cap (cap_S), then on down from its foot through the two
    lames' hang (each angled further out), narrowing front to back, its ends curving round the arm and drawn
    down into points (a horseshoe's tips). b: 0 back .. 1 front."""
    aj = 1.0 - LAME_A
    if a <= aj:
        return cap_S(fr, a / aj, b)
    s = fr.s
    v = (a - aj) / LAME_A
    t = 2.0 * b - 1.0
    H0, H1 = (LAMES[0][1] - OVER) * s, (LAMES[1][1] - OVER) * s
    h = v * (H0 + H1)
    tg = t * (1.0 - LAME_NARROW * v)
    p = cap_S(fr, 1.0, 0.5 + 0.5 * tg)
    p = p + _ldir(fr, LAMES[0][0]) * min(h, H0) + _ldir(fr, LAMES[1][0]) * max(h - H0, 0.0)
    p = p - fr.x * (WRAP * tg * tg * s * v)
    c = v * abs(t) ** 5
    return p + fr.y * math.copysign(0.012 * s * c, t) - fr.z * (0.016 * s * c)


def pad_cuts():
    """The a of the cap's foot and of the second lame's top (painted steps; mesh rows run along them)."""
    aj = 1.0 - LAME_A
    H0, H1 = LAMES[0][1] - OVER, LAMES[1][1] - OVER
    return [aj, aj + LAME_A * H0 / (H0 + H1)]


def crest_S(k):
    """Crest blade k. a: up the blade; b: 0 back .. 1 front. Its foot under the cap's neck edge; leaning out
    from the head, rising to a point at the back and swept back there; the second blade behind the first
    (toward the head), taller and further back: a fan of layers. Kept below the ears."""
    H, lean, span, inward, back = CRESTS[k]

    def S(fr, a, b):
        s = fr.s
        tg = (2.0 * b - 1.0) * span - back / (RY * math.sin(PHI))
        E = cap_S(fr, 0.0, 0.5 + 0.5 * tg)
        base = E + (fr.O - E).normalized() * (0.012 * s) - fr.z * (0.012 * s - fr.crest_up) - fr.x * (inward * s)
        up = fr.z * math.cos(lean) + fr.x * math.sin(lean)
        h = min(H * s, (fr.ear_z - 0.012 - base.z) / math.cos(lean)) * (0.55 + 0.45 * (1.0 - b) ** 1.2)
        return base + up * (a * h) - fr.y * (0.035 * s * a ** 1.5 * (1.0 - b))
    return S


def inside_cap(fr, p):
    return fr.O                   # (the shells close round it: every point's outside faces away from it)


def inside_crest(fr, p):
    return Vector((0.0, p.y, p.z))


# ------------------------------------------------------------------ a framed plate

def arc_table(f, n=240):
    pts = [f(i / n) for i in range(n + 1)]
    L = [0.0]
    for p0, p1 in zip(pts, pts[1:]):
        L.append(L[-1] + (p1 - p0).length)
    return L, [i / n for i in range(n + 1)]


class Plate:
    """A thick plate: the surface S(fr, a, b) raised by a frame round its edges (outer), a lining THICK under
    it (inner), a rounded wall joining them round its edge. Its samples (A, B) come from the template."""

    def __init__(self, name, S, inside, bone="pad", keel=False, thick=THICK, rel=1.0, cuts=()):
        self.name, self.S, self.inside, self.bone, self.keel = name, S, inside, bone, keel
        self.cuts = list(cuts)                   # (a values with a row of samples along them)
        self.thick, self.rel = thick, rel        # (its shell's thickness; its frame's height, a fraction)

    def define(self, fr):
        import numpy as np
        La, ta = arc_table(lambda a: self.S(fr, a, 0.5))
        Lb, tb = arc_table(lambda b: self.S(fr, 0.5, b))
        self.lenA, self.lenB = La[-1], Lb[-1]
        # (a narrow plate, a lame: a narrower frame)
        self.f = min(1.0, min(self.lenA, self.lenB) / (2 * FRAME_E[-1] + 0.014))
        self.fe = [e * self.f for e in FRAME_E]
        self.ma, self.mb = self._samples(self.lenA), self._samples(self.lenB)
        self.xcut = [float(np.interp(a, ta, La)) for a in self.cuts]
        self.xa = lambda a, ta=ta, La=La: float(np.interp(a, ta, La))
        if self.xcut:     # (rows along the painted steps and just either side: the kink stays crisp)
            self.ma = sorted(set([round(m, 6) for m in self.ma] + [round(x + d, 6) for x in self.xcut
                                                                  for d in (-0.004, 0.0, 0.004)]))
        if self.keel:     # (rows either side of the keel's crease, so it stays sharp)
            c = 0.5 * self.lenB
            self.mb = sorted(set([round(m, 6) for m in self.mb] + [c, c - 0.007, c + 0.007, c - 0.018, c + 0.018]))
        self.A = [float(np.interp(m, La, ta)) for m in self.ma]
        self.B = [float(np.interp(m, Lb, tb)) for m in self.mb]
        nA, nB = len(self.A), len(self.B)
        self.loop = ([(0, j) for j in range(nB)] + [(i, nB - 1) for i in range(1, nA)] +
                     [(nA - 1, j) for j in range(nB - 2, -1, -1)] + [(i, 0) for i in range(nA - 2, 0, -1)])
        self.n = 2 * nA * nB + len(self.loop)

    def _samples(self, total):
        lo = list(self.fe)
        hi = [total - e for e in reversed(self.fe)]
        a, b = lo[-1], hi[0]
        k = max(1, round((b - a) / STEP))
        return lo + [a + (b - a) * i / k for i in range(1, k)] + hi

    def edge_m(self, i, j):
        return min(self.ma[i], self.lenA - self.ma[i], self.mb[j], self.lenB - self.mb[j])

    def frame(self, f, p, a, b, h=1e-4):
        """The surface's point and its unit tangents along a and b and outward normal at (a, b)."""
        Sa = (self.S(f, min(a + h, 1.0), b) - self.S(f, max(a - h, 0.0), b)).normalized()
        Sb = (self.S(f, a, min(b + h, 1.0)) - self.S(f, a, max(b - h, 0.0))).normalized()
        n = Sa.cross(Sb).normalized()
        if n.dot(p - self.inside(f, p)) < 0:
            n = -n
        return Sa, Sb, n

    def points(self, fr):
        import numpy as np
        s = fr.s
        nA, nB = len(self.A), len(self.B)
        out, inn, tan = [], [], {}
        for i, a in enumerate(self.A):
            for j, b in enumerate(self.B):
                p = self.S(fr, a, b)
                Sa, Sb, n = self.frame(fr, p, a, b)
                r = float(np.interp(self.edge_m(i, j), self.fe, FRAME_R)) * s * self.rel
                out.append(p + n * r)
                inn.append(p - n * (self.thick * s))
                tan[i, j] = (Sa, Sb)
        mids = []
        for i, j in self.loop:
            Sa, Sb = tan[i, j]
            d = Vector()
            d += -Sa if i == 0 else (Sa if i == nA - 1 else Vector())
            d += -Sb if j == 0 else (Sb if j == nB - 1 else Vector())
            k = i * nB + j
            mids.append((out[k] + inn[k]) * 0.5 + d.normalized() * (0.007 * s))       # (a rounded edge)
        return out + inn + mids

    def islands(self):
        """(name, width, height in metres, scale) of its UV rectangles: the face, the lining, 4 wall strips."""
        w = WALL[-1]
        return [(self.name + ":outer", self.lenA, self.lenB, 1.0), (self.name + ":inner", self.lenA, self.lenB, 0.35),
                (self.name + ":wall0", self.lenB, w, 1.0), (self.name + ":wall1", self.lenA, w, 1.0),
                (self.name + ":wall2", self.lenB, w, 1.0), (self.name + ":wall3", self.lenA, w, 1.0)]

    def faces(self, off, isl):
        nA, nB = len(self.A), len(self.B)
        O = lambda i, j: off + i * nB + j
        I = lambda i, j: off + nA * nB + i * nB + j
        M = lambda q: off + 2 * nA * nB + q

        def uv(name, x, y):
            u0, v0, k = isl[self.name + ":" + name]
            return (u0 + k * x, v0 + k * y)
        F = []
        for i in range(nA - 1):
            for j in range(nB - 1):
                F.append(((O(i, j), O(i + 1, j), O(i + 1, j + 1), O(i, j + 1)),
                          [uv("outer", self.ma[ii], self.mb[jj]) for ii, jj in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))]))
                F.append(((I(i, j), I(i, j + 1), I(i + 1, j + 1), I(i + 1, j)),
                          [uv("inner", self.ma[ii], self.mb[jj]) for ii, jj in ((i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j))]))
        L = len(self.loop)
        for q in range(L):
            q1 = (q + 1) % L
            (i0, j0), (i1, j1) = self.loop[q], self.loop[q1]
            if i0 == i1 == 0:
                side, x0, x1 = "wall0", self.mb[j0], self.mb[j1]
            elif j0 == j1 == nB - 1:
                side, x0, x1 = "wall1", self.ma[i0], self.ma[i1]
            elif i0 == i1 == nA - 1:
                side, x0, x1 = "wall2", self.mb[j0], self.mb[j1]
            else:
                side, x0, x1 = "wall3", self.ma[i0], self.ma[i1]
            F.append(((O(i0, j0), O(i1, j1), M(q1), M(q)),
                      [uv(side, x0, WALL[0]), uv(side, x1, WALL[0]), uv(side, x1, WALL[1]), uv(side, x0, WALL[1])]))
            F.append(((M(q), M(q1), I(i1, j1), I(i0, j0)),
                      [uv(side, x0, WALL[1]), uv(side, x1, WALL[1]), uv(side, x1, WALL[2]), uv(side, x0, WALL[2])]))
        return F


class Boss:
    """The round medallion on the cap's outside, four spikes round it."""
    name, bone = "boss", "pad"

    def define(self, fr):
        self.prof = [(r * BOSS_R, h * BOSS_H) for r, h in BOSS]
        self.arc = [0.0]
        for p0, p1 in zip(self.prof, self.prof[1:]):
            self.arc.append(self.arc[-1] + math.hypot(p1[0] - p0[0], p1[1] - p0[1]))
        self.n = 1 + (len(BOSS) - 1) * NB + 1 + 4 * 5

    def points(self, fr):
        s = fr.s
        a, b = BOSS_AB
        p0 = cap_S(fr, a, b)
        e1, e2, n = Plate("_", cap_S, inside_cap).frame(fr, p0, a, b)
        e2 = n.cross(e1).normalized()
        pts = []
        for k, (r, h) in enumerate(self.prof):
            for i in range(1 if k == 0 else NB):
                ph = 2 * math.pi * i / NB
                pts.append(p0 + n * (h * s) + (e1 * math.cos(ph) + e2 * math.sin(ph)) * (r * s))
        pts.append(p0 - n * (0.5 * BOSS_H * s))                          # (the bottom's centre, inside the cap)
        for q in range(4):                                               # (the spikes, between the arch's lines)
            ph = math.pi / 4 + q * math.pi / 2
            d = e1 * math.cos(ph) + e2 * math.sin(ph)
            t = n.cross(d)
            c = p0 + d * (0.8 * BOSS_R * s)
            for dt, dh in ((-0.3, 0.05), (0.3, 0.05), (0.3, 0.7), (-0.3, 0.7)):
                pts.append(c + t * (dt * BOSS_R * s) + n * (dh * BOSS_H * s))
            pts.append(p0 + d * ((BOSS_R + SPIKE_L) * s) + n * (0.35 * BOSS_H * s))
        return pts

    def islands(self):
        return [("boss:top", 2 * self.arc[5], 2 * self.arc[5], 1.0), ("boss:side", 2 * math.pi * BOSS_R,
                                                                     self.arc[-1] - self.arc[5], 1.0),
                ("spike:all", 0.6 * BOSS_R + 0.02, SPIKE_L + 0.2 * BOSS_R, 1.0)]

    def faces(self, off, isl):
        F = []
        nr = len(BOSS)
        V = lambda k, i: off if k == 0 else off + 1 + (k - 1) * NB + (i % NB)
        bot = off + 1 + (nr - 1) * NB
        tu, tv, tk = isl["boss:top"]
        R5 = self.arc[5]

        def top_uv(k, i):
            ph = 2 * math.pi * i / NB
            return (tu + tk * (R5 + self.arc[k] * math.cos(ph)), tv + tk * (R5 + self.arc[k] * math.sin(ph)))
        su, sv, sk = isl["boss:side"]
        side_uv = lambda k, i: (su + sk * (2 * math.pi * BOSS_R * i / NB), sv + sk * (self.arc[k] - R5))
        for i in range(NB):
            F.append(((V(0, 0), V(1, i), V(1, i + 1)), [top_uv(0, 0), top_uv(1, i), top_uv(1, i + 1)]))
        for k in range(1, nr - 1):
            uvf = top_uv if k < 5 else side_uv
            for i in range(NB):
                F.append(((V(k, i), V(k + 1, i), V(k + 1, i + 1), V(k, i + 1)),
                          [uvf(k, i), uvf(k + 1, i), uvf(k + 1, i + 1), uvf(k, i + 1)]))
        for i in range(NB):                                              # (the bottom: hidden, no texture of its own)
            F.append(((V(nr - 1, i + 1), V(nr - 1, i), bot), [side_uv(nr - 1, i)] * 3))
        pu, pv, pk = isl["spike:all"]
        w, h = 0.6 * BOSS_R + 0.02, SPIKE_L + 0.2 * BOSS_R
        for q in range(4):
            o = bot + 1 + q * 5
            for e in range(4):
                F.append(((o + e, o + (e + 1) % 4, o + 4),
                          [(pu + pk * w * e / 4, pv), (pu + pk * w * (e + 1) / 4, pv), (pu + pk * w / 2, pv + pk * h)]))
            F.append(((o + 3, o + 2, o + 1, o), [(pu + pk * w / 2, pv)] * 4))
        return F


PLATES = [Plate("cap", pad_S, inside_cap, keel=True, cuts=pad_cuts()),
          Plate("crest1", crest_S(1), inside_crest, bone="collar", thick=0.018),
          Plate("crest", crest_S(0), inside_crest, bone="collar", thick=0.018)]
PLATES_BY = {p.name: p for p in PLATES}
PIECES = PLATES                # (no boss: the user, 2026-11-30, "remove the circle spiky thing"; a gem is painted)


# ------------------------------------------------------------------ the layout (from the template)

class Layout:
    """Every piece's samples (from the template body) and its UV islands packed into one texture."""
    PAD = 0.008

    def __init__(self, fr):
        for pc in PIECES:
            pc.define(fr)
        isl = [i for pc in PIECES for i in pc.islands()]
        lo, hi = 0.3, 6.0
        for _ in range(40):
            k = 0.5 * (lo + hi)
            if self._pack(isl, k) is not None:
                lo = k
            else:
                hi = k
        self.k = lo
        self.place = self._pack(isl, lo)            # name -> (u0, v0, uv per metre)
        self.rects = {nm: (self.place[nm][0], self.place[nm][1], w * lo * sc, h * lo * sc) for nm, w, h, sc in isl}
        self.faces, self.tags = [], []
        off = 0
        for pc in PIECES:
            self.faces += pc.faces(off, self.place)
            self.tags += [pc.bone] * pc.n
            off += pc.n
        print("[pauldrons] layout: %.2f uv per metre (%.1f px/mm at 1024), %d verts, %d faces per pad" %
              (lo, lo * 1.024, off, len(self.faces)))

    def _pack(self, isl, k):
        x = y = self.PAD
        shelf = 0.0
        out = {}
        for nm, w, h, sc in sorted(isl, key=lambda t: -t[2] * t[3]):
            w, h = w * k * sc, h * k * sc
            if w + 2 * self.PAD > 1.0:
                return None
            if x + w + self.PAD > 1.0:
                x, y = self.PAD, y + shelf + self.PAD
                shelf = 0.0
            out[nm] = (x, y, k * sc)
            x += w + self.PAD
            shelf = max(shelf, h)
        return out if y + shelf + self.PAD <= 1.0 else None

    @staticmethod
    def points(fr):
        return [p for pc in PIECES for p in pc.points(fr)]


# ------------------------------------------------------------------ the pad on one body

def make_mesh(name, pts, L):
    """The left pad (one object) from its points and the template's faces and UVs (a material slot for the
    bakes)."""
    bm = bmesh.new()
    vs = [bm.verts.new(p) for p in pts]
    bm.verts.ensure_lookup_table()
    uvl = bm.loops.layers.uv.new("UVMap")
    for fv, fuv in L.faces:
        f = bm.faces.new([vs[i] for i in fv])
        for lp, uv in zip(f.loops, fuv):
            lp[uvl].uv = uv
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])   # (every piece a closed shell: faces turned outward)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(40))
    me.materials.append(K.material("darksteel", (0.25, 0.27, 0.32), rough=0.5))
    return ob


def pose_idle(arm, on=True):
    """The arms hanging (the game's idle) or back at rest."""
    for s, sgn in (("l", 1), ("r", -1)):
        pb = arm.pose.bones["upperarm_" + s]
        if on:
            h = pb.bone.head_local
            pb.matrix = Matrix.Translation(h) @ Matrix.Rotation(math.radians(IDLE_DROP) * sgn, 4, "Y") @ \
                Matrix.Translation(-h) @ pb.bone.matrix_local
        else:
            pb.matrix_basis = Matrix.Identity(4)
        bpy.context.view_layer.update()


def idle_body(arm, body):
    """A BVH of the body with its arms hanging (the rest pose is put back)."""
    from mathutils.bvhtree import BVHTree
    pose_idle(arm)
    dg = bpy.context.evaluated_depsgraph_get()
    eo = body.evaluated_get(dg)
    me = eo.to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.transform(body.matrix_world)
    eo.to_mesh_clear()
    pose_idle(arm, False)
    return BVHTree.FromBMesh(bm)


def _clear(bvh, p):
    hit, n, _, _ = bvh.find_nearest(p)
    if hit is None:
        return 9.0
    d = p - hit
    return d.length if d.dot(n) >= 0 else -d.length


def _coarse(pc, fr, n=14):
    """A plate's lining, sampled (what comes nearest the body)."""
    out = []
    for i in range(n):
        for j in range(n):
            a, b = i / (n - 1), j / (n - 1)
            p = pc.S(fr, a, b)
            out.append(p - pc.frame(fr, p, a, b)[2] * (pc.thick * fr.s))
    return out


def place(fr, bvh):
    """The pad raised (one rigid piece) until it clears the arms-down shoulder by GAP; the crest kept below
    the ears."""
    gap = GAP * (0.75 + 0.25 * fr.s)
    pad = [pc for pc in PLATES if pc.bone == "pad"]
    for _ in range(120):            # (pushed off its deepest contact along the body's normal there: up off the
        worst = (9.0, None)         # shoulder, out from the arm; never in toward the neck, never down)
        for pc in pad:
            for p in _coarse(pc, fr):
                d = _clear(bvh, p)
                if d < worst[0]:
                    worst = (d, p)
        d, p = worst
        if d >= gap - 1e-4:
            break
        n = bvh.find_nearest(p)[1]
        step = Vector((max(n.x, 0.0), 0.0, max(n.z, 0.0)))
        step = step.normalized() if step.length > 0.2 else Vector((0.0, 0.0, 1.0))
        fr.O += step * max(gap - d, 0.001)
    crests = [pc for pc in PLATES if pc.bone == "collar"]
    for _ in range(30):                     # (the crests' feet clear of the shoulders: they ride the clavicle)
        dc = min(_clear(bvh, p) for pc in crests for p in _coarse(pc, fr))
        if dc >= 0.006:
            break
        fr.crest_up += 0.002
    neck = cap_S(fr, 0.0, 0.5)
    tops = [pc.S(fr, 1.0, 0.0).z for pc in crests]
    print("[pauldrons]   arch centre %s (%.3f over the joint, %.3f out); neck edge x %.3f z %.3f; crest tops z %s,"
          " %.3f off the body; ears from z %.3f; head half-width %.3f" %
          (tuple(round(x, 3) for x in fr.O), fr.O.z - fr.J.z, fr.O.x - fr.J.x, neck.x, neck.z, [round(z, 3) for z in tops], dc,
           fr.ear_z, fr.hw))


def add_pad_bones(arm, fr):
    """pauldron_l/r: children of the clavicles, heads on the hinges (the tops of the shoulders), pointing up."""
    for o in bpy.context.view_layer.objects:
        o.select_set(o is arm)
    bpy.context.view_layer.objects.active = arm
    inv = arm.matrix_world.inverted()
    with bpy.context.temp_override(active_object=arm, object=arm, edit_object=arm):
        bpy.ops.object.mode_set(mode="EDIT")
        eb = arm.data.edit_bones
        for s, P in (("l", fr.P), ("r", Vector((-fr.P.x, fr.P.y, fr.P.z)))):
            b = eb.get("pauldron_" + s) or eb.new("pauldron_" + s)
            b.head = inv @ P
            b.tail = inv @ (P + Vector((0.0, 0.0, 0.08)))
            b.roll = 0.0
            b.parent = eb["clavicle_" + s]
            b.use_connect = False
            b.use_deform = True
        bpy.ops.object.mode_set(mode="OBJECT")


def finish(left, right, arm, L, name):
    """The cap, lames and boss on the pad bone alone (rigid: no blend squashing them); the crest between the
    clavicle and the chest, so it stays beside the neck whatever the arm does. Joined into one mesh."""
    for ob, s in ((left, "l"), (right, "r")):
        ob.vertex_groups.clear()
        W = [{"pauldron_" + s: 1.0} if t == "pad" else {"clavicle_" + s: 0.6, "spine_03": 0.4} for t in L.tags]
        B.assign_weights(ob, W, arm, its=0)
    objs = [left, right]
    with bpy.context.temp_override(active_object=left, object=left, selected_objects=objs,
                                   selected_editable_objects=objs):
        bpy.ops.object.join()
    left.name = name
    left.data.name = name
    return left


# ------------------------------------------------------------------ painting (one texture per item)

def bake_ctx(ob, L, arm, res):
    """The template pad baked once (with the body's arms hanging, as the pad is seen); per texel: position,
    normal, light, AO, convex edges, and from the UVs: which island (`isl`: a plate's face, lining or wall
    strip, the boss's face or side, a spike), metres across and along it (x, y), and on a plate's face how far
    in from its nearest edge (e) with the plate's frame width (fw)."""
    import numpy as np
    pose_idle(arm)
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev"))
    pose_idle(arm, False)
    if ob.data.color_attributes.get("matid"):
        ob.data.color_attributes.remove(ob.data.color_attributes["matid"])
    P = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    V, U = np.meshgrid((np.arange(res) + 0.5) / res, (np.arange(res) + 0.5) / res, indexing="ij")
    names = list(L.rects)
    isl = np.full(U.shape, -1, np.int64)
    x = np.zeros(U.shape, np.float32)
    y = np.zeros(U.shape, np.float32)
    m = L.PAD * 0.5
    for k, nm in enumerate(names):          # (each island and half the gap round it: a margin painted on)
        u0, v0, w, h = L.rects[nm]
        sc = L.place[nm][2]
        i0, i1 = max(0, int((v0 - m) * res)), min(res, int(math.ceil((v0 + h + m) * res)))
        j0, j1 = max(0, int((u0 - m) * res)), min(res, int(math.ceil((u0 + w + m) * res)))
        isl[i0:i1, j0:j1] = k
        x[i0:i1, j0:j1] = (U[i0:i1, j0:j1] - u0) / sc
        y[i0:i1, j0:j1] = (V[i0:i1, j0:j1] - v0) / sc
    e = np.full(U.shape, 9.0, np.float32)
    fw = np.full(U.shape, FRAME_E[-1], np.float32)
    for k, nm in enumerate(names):
        pl, kind = nm.split(":")
        if kind == "outer":
            p = PLATES_BY[pl]
            mk = isl == k
            e = np.where(mk, np.minimum(np.minimum(x, p.lenA - x), np.minimum(y, p.lenB - y)), e)
            fw = np.where(mk, p.fe[-1], fw)
    Lt = np.array([0.0, -0.55, 0.83], np.float32)        # (from above and in front: none from the side, so
    Lt /= np.linalg.norm(Lt)                             # the mirrored right pad is lit the same)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    ctx = {"P": P, "N": N, "Z": P[..., 2], "res": res, "names": names, "isl": isl, "x": x, "y": y, "e": e,
           "fw": fw, "light": np.clip((N @ Lt + 0.35) / 1.35, 0, 1), "up": np.clip(N[..., 2] * 0.5 + 0.5, 0, 1),
           "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1), "edge": np.clip(c, 0, 1) ** 0.8,
           "len": {p.name: (p.lenA, p.lenB) for p in PLATES}, "cut": PLATES_BY["cap"].xcut,
           "gem_x": PLATES_BY["cap"].xa(BOSS_AB[0] * (1.0 - LAME_A))}
    return ctx


def _mask(c, pred):
    """The texels of the islands whose 'plate:kind' name passes pred."""
    import numpy as np
    ids = [k for k, nm in enumerate(c["names"]) if pred(*nm.split(":"))]
    return np.isin(c["isl"], ids)


def _frame_paint(p, c, S, m, d, W, along):
    """A raised frame W wide on the texels m, d metres in from its plate's edge: lit on its flat top, a step
    down to the panel; metal ones a bright rounded rim and rivets along `along`, leather ones a stitched line."""
    np = p.np
    fc = S["frame"]
    k = W / FRAME_E[-1]
    p.fill(m, *fc)
    shine = S.get("shine", 1.0)
    topf = m & (d > 0.0025 * k) & (d < 0.009 * k)
    p.col = np.where(topf[..., None], p.col + (np.array(fc[1], np.float32) - p.col) * (0.25 * c["light"])[..., None],
                     p.col)
    rim = np.clip(1 - np.abs(d - 0.0013 * k) / (0.0014 * k), 0, 1) * m
    p.col = p.col + (np.array(fc[1], np.float32) * (1 + 0.15 * shine) - p.col) * \
        ((0.25 + 0.4 * shine) * rim * (0.4 + 0.6 * c["light"]))[..., None]
    step = np.clip(1 - np.abs(d - 0.012 * k) / (0.0025 * k), 0, 1) * m
    p.col = p.col * (1 - 0.35 * step)[..., None]
    p.h = p.h + 0.5 * topf - 0.3 * step
    line = m & (d > 0.004 * k) & (d < 0.0085 * k)
    if S.get("thread"):
        p.stitches(line, d - 0.0062 * k, along, S["thread"], gap=0.008, w=0.0014)
    else:
        p.dots(line, d - 0.0062 * k, along, S.get("rivet_gap", 0.034), 0.0026 * (min(1.0, k * 1.2) if np.isscalar(k) else 1.0), *S["rivet"])


def _shade(p, m, d, w, k=0.55, dh=0.6):
    """A shadow cast on m by the plate above, darkest at d = 0 fading over w (and the surface stepped down)."""
    np = p.np
    sh = np.clip(1 - d / w, 0, 1) ** 1.5 * m
    p.col = p.col * (1 - k * sh)[..., None]
    p.h = p.h - dh * sh


def _paint_set(c, S):
    """One pad painted in a set's style S. The pad is one shell; its layers painted on: round its top, front
    and back the backing plate (a dark strip inside the outer frame, in the cap's shadow), the cap (its own
    frame, the set's motif), and below its foot two lames (each in the shadow of the plate above, framed at
    their ends and foot). Then the crest blades (real plates), the walls, a lining, the boss (a ring in the
    frame's colour round an enamel face bearing the set's emblem (S["emblem"])), spikes."""
    np = __import__("numpy")
    pc, fc = S["panel"], S["frame"]
    p = B.Paint(c, *pc, edge_k=S.get("edge_k", 0.6), grad=False)
    c["gold"] = np.zeros(c["x"].shape, bool)     # (filigree: metal in the ORM)
    x, y, e, fw = c["x"], c["y"], c["e"], c["fw"]
    outer = _mask(c, lambda pl, k: k == "outer")
    frame = outer & (e < fw)                 # (every plate's real, raised outer frame)
    panel = outer & ~frame
    inner_fr = np.zeros(x.shape, bool)       # (the painted frames of the cap and the lames)
    # -- the pad (one shell): its painted layers
    la, lb = c["len"]["cap"]
    xj0, xj1 = c["cut"]
    pad = panel & _mask(c, lambda pl, k: pl == "cap" and k == "outer")
    W = FRAME_E[-1] * 0.7                    # (the painted frames: a little narrower than the real one)
    eb = np.minimum(x, np.minimum(y, lb - y)) - fw   # (in from the outer frame's inside, ignoring the foot)
    capz = pad & (x < xj0)
    back = capz & (eb < BSTRIP)
    cap = capz & ~back
    dcap = np.minimum(eb - BSTRIP, xj0 - x)
    l0 = pad & (x >= xj0) & (x < xj1)
    l1 = pad & (x >= xj1)
    dl0 = np.minimum(eb, xj1 - x)            # (a lame's top is hidden under the plate above: no frame there)
    dl1 = eb                                 # (the last lame's foot: the real outer frame)
    near = lambda dx, dy: np.where(dx < dy, y, x)
    _wow_light(p, c, S, pad | _mask(c, lambda pl, k: pl.startswith("crest") and k == "outer") & panel)
    # the backing plate: darker, plain, in the cap's shadow
    p.col = np.where(back[..., None], p.col * 0.62, p.col)
    _shade(p, back, BSTRIP - eb, 0.008, k=0.5)
    # the cap and the lames: panels darker in their frame's step shadow, the set's motif across them
    WL = W * 0.55                            # (the lames' frames: narrow)
    for m, d, kind, x0, ln, w in ((cap, dcap, "cap", 0.0, xj0, W), (l0, dl0, "lame", xj0, xj1 - xj0, WL),
                                  (l1, dl1, "lame", xj1, la - fw - xj1, WL)):
        pm = m & (d >= w)
        p.col = np.where(pm[..., None], p.col * (1 - 0.35 * np.clip(1 - (d - w) / 0.006, 0, 1))[..., None], p.col)
        if kind == "cap":
            _cap_filigree(p, c, S, pm, d - w, x, y - lb / 2, c["gem_x"], xj0)
        else:
            S["motif"](p, c, pm, kind, x - x0, y, ln, lb)
    _shade(p, l0, x - xj0, 0.012)            # (each lame in the shadow of the plate above it)
    _shade(p, l1, x - xj1, 0.012)
    for m, d, dx, dy, w in ((cap, dcap, xj0 - x, eb - BSTRIP, W), (l0, dl0, xj1 - x, eb, WL), (l1, dl1, 9.0, eb, WL)):
        fm = m & (d < w)
        _frame_paint(p, c, S, fm, d, w, near(dx, dy))
        inner_fr |= fm
    _shade(p, l0, x - xj0, 0.005, k=0.4)     # (the shadow over the lame's own frame ends too)
    _shade(p, l1, x - xj1, 0.005, k=0.4)
    # -- the crest blades: panels and their motif
    for nm in ("crest", "crest1"):
        lc, lbc = c["len"][nm]
        m = panel & _mask(c, lambda pl, k, nm=nm: pl == nm and k == "outer")
        p.col = np.where(m[..., None], p.col * (1 - 0.35 * np.clip(1 - (e - fw) / 0.006, 0, 1))[..., None], p.col)
        _crest_filigree(p, c, S, m, x, y - lbc * 0.42, lc)
    if S.get("scuff"):                   # (leather: soft worn blotches)
        nz = np.zeros(x.shape, np.float32)
        rng = np.random.default_rng(5)
        for _ in range(6):
            d = rng.normal(size=3)
            d /= np.linalg.norm(d)
            nz += np.sin(c["P"] @ d * 60 * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.3)).astype(np.float32)
        sc = np.clip((nz / 6 - 0.25) * 3, 0, 1)
        p.col = p.col + (p.light_c - p.col) * (0.22 * sc * (panel & ~inner_fr))[..., None]
    else:
        p.wear(panel & ~inner_fr, n=30)
    # -- the real outer frames round every plate
    for nm, (lx, ly) in c["len"].items():
        m = frame & _mask(c, lambda pl, k, nm=nm: pl == nm and k == "outer")
        near_a = np.minimum(x, lx - x) < np.minimum(y, ly - y)
        _frame_paint(p, c, S, m, e, fw, np.where(near_a, y, x))
    frame = frame | inner_fr
    # the walls round each plate's edge: the frame's colour, dark toward the lining
    wall = _mask(c, lambda pl, k: k.startswith("wall"))
    p.fill(wall, *fc)
    p.col = np.where(wall[..., None], p.col * (1 - 0.6 * np.clip(y / WALL[-1], 0, 1))[..., None], p.col)
    # the linings; the crest's (its face toward the head, in view) in the frame's colour, darker
    lin = _mask(c, lambda pl, k: k == "inner" and not pl.startswith("crest"))
    p.fill(lin, *S["lining"])
    p.fill(_mask(c, lambda pl, k: k == "inner" and pl.startswith("crest")),
           tuple(v * 0.75 for v in fc[0]), tuple(v * 0.8 for v in fc[1]), fc[2])
    p.wear(frame | wall, n=24, k=0.7 * S.get("shine", 1.0))
    cop = frame | wall | c["gold"]
    r_p, r_f, r_l = S["rough"]
    m_p, m_f = S["metal"]
    rough = np.where(lin, r_l, np.where(cop, r_f, r_p))
    metal = np.where(lin, 0.0, np.where(cop, m_f, m_p))
    return p, rough, metal


def _wow_light(p, c, S, m):
    """WoW's hand-painted light, stronger than the bake: bright at the top of the pad, dark down the arm, a
    painted hot spot where the light falls full on (glossy metal and enamel; leather barely)."""
    np = p.np
    Z = c["Z"]
    zs = Z[m]
    if zs.size == 0:
        return
    lo, hi = np.percentile(zs, 3), np.percentile(zs, 97)
    zt = np.clip((Z - lo) / max(hi - lo, 1e-3), 0, 1)
    p.col = np.where(m[..., None], p.col * (0.62 + 0.55 * zt ** 0.8)[..., None], p.col)
    hot = np.clip((c["light"] - 0.72) / 0.28, 0, 1) ** 2 * m * S.get("gloss", 0.6)
    p.col = p.col + (p.light_c * 1.35 - p.col) * (0.7 * hot)[..., None]


def _spiral(u, v, b, R, turns_dir=1.0):
    """Distance to an Archimedean spiral (pitch b) round (0, 0), out to R (9 beyond)."""
    np = __import__("numpy")
    r = np.hypot(u, v)
    th = np.arctan2(v, u) * turns_dir
    f = (r / b - th / (2 * np.pi)) % 1.0
    d = b * np.minimum(f, 1.0 - f)
    return np.where((r < R) & (r > 0.25 * b), d, np.where(r <= 0.25 * b, 0.0, 9.0))


def _gild(p, c, S, m, d, w):
    """Embossed filigree where d (metres to its line) < w: a dark painted outline round it, a rounded gold
    (the set's S["fil"]) band lit on its crown; leather sets tool it instead (pressed in, darker)."""
    np = p.np
    fil = S.get("fil")
    dd = np.where(m, d, 9.0)
    if fil is None:
        p.groove(dd, w=w, lit_off=w * 1.2, k=0.55)
        return
    ol = (dd < w * 1.9) & (dd >= w)
    p.col = np.where(ol[..., None], p.col * 0.35 + np.array(fil[2], np.float32) * 0.25, p.col)
    inb = p.band(dd, w, *fil)
    c["gold"] |= inb


def _gem(p, c, S, m, u, v, a, b):
    """The centre stone (where the boss was): a cut gem (u down the plate, v across), facets lit from the top
    left, a white glint, a glow on the plate round it, set in a band of the filigree's metal."""
    np = p.np
    g = S.get("gem")
    if g is None:
        return
    rgb, glow = np.array(g[0], np.float32), np.array(g[1], np.float32)
    q = np.abs(u) / a + np.abs(v) / b
    halo = m & (q < 2.6) & (q >= 1.25)
    p.col = p.col + (glow - p.col) * (0.55 * np.clip((2.6 - q) / 1.35, 0, 1) ** 2 * halo)[..., None]
    _gild(p, c, S, m, np.abs(q - 1.18) * min(a, b), 0.0045)
    st = m & (q < 1.0)
    face = np.where(u < 0, np.where(v < 0, 1.25, 0.95), np.where(v < 0, 0.7, 0.45))   # (four facets)
    face = face * (0.75 + 0.5 * (1 - q))                                               # (a table brighter)
    col = rgb[None, None] * face[..., None]
    col = col + (glow - col) * np.clip(1 - q / 0.45, 0, 1)[..., None] * 0.6
    p.col = np.where(st[..., None], col, p.col)
    gl = m & (np.hypot((u + 0.35 * a) / a, (v + 0.3 * b) / b) < 0.16)
    p.col = np.where(gl[..., None], np.array((1, 1, 1), np.float32), p.col)
    p.h = p.h + 0.8 * st
    c["gold"] |= st


def _poly_d(u, v, pts):
    """Distance from (u, v) to the polyline pts."""
    np = __import__("numpy")
    d = np.full(u.shape, 9.0, np.float32)
    for (u0, v0), (u1, v1) in zip(pts, pts[1:]):
        du, dv = u1 - u0, v1 - v0
        L2 = max(du * du + dv * dv, 1e-12)
        t = np.clip(((u - u0) * du + (v - v0) * dv) / L2, 0, 1)
        d = np.minimum(d, np.hypot(u - (u0 + t * du), v - (v0 + t * dv)))
    return d


def _bez(p0, p1, p2, p3, n=28):
    out = []
    for i in range(n + 1):
        t = i / n
        a, b, c_, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
        out.append((a * p0[0] + b * p1[0] + c_ * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c_ * p2[1] + d * p3[1]))
    return out


def _cap_filigree(p, c, S, m, din, x, v, xg, xcap):
    """The cap's WoW ornament, mirrored either side of the keel: a gold inner border inside its frame; the gem
    on the keel where the boss was, set in a pointed frame; from beside it a bold S-scroll sweeping up and out,
    rolling into a big spiral, then on up toward the neck into a smaller one; a curl flanking the gem and a
    sweep under it. din: metres in from the cap's painted frame."""
    np = p.np
    av = np.abs(v)
    _gild(p, c, S, m, np.abs(din - 0.009), 0.003)                # (the inner border)
    m2 = m & (din > 0.016)
    u = x - xg
    H = 0.9 * xg                                                 # (room up the cap above the gem)
    R1, R2 = 0.034, 0.022
    c1 = (-0.5 * H, 0.105)                                       # (the big spiral's centre)
    c2 = (-0.88 * H, 0.04)                                       # (the small one, up by the neck)
    d = _poly_d(u, av, _bez((-0.01, 0.04), (-0.2 * H, 0.05), (-0.3 * H, c1[1] + R1), (c1[0], c1[1] + R1)))
    d = np.minimum(d, _spiral(u - c1[0], av - c1[1], 0.0125, R1 + 0.002, -1.0))
    d = np.minimum(d, _poly_d(u, av, _bez((c1[0] - 0.3 * R1, c1[1] - R1 * 0.95), (-0.7 * H, 0.05), (-0.8 * H, 0.0),
                                          (c2[0], c2[1] - R2))))
    d = np.minimum(d, _spiral(u - c2[0], av - c2[1], 0.0105, R2 + 0.002, 1.0))
    d = np.minimum(d, _spiral(u - 0.012, av - 0.066, 0.0105, 0.024, 1.0))          # (flanking the gem)
    d = np.minimum(d, _poly_d(u, av, _bez((0.03, 0.0), (0.06, 0.02), (0.07, 0.06), (0.05, 0.09))))
    _gild(p, c, S, m2, d, 0.0042)
    _gem(p, c, S, m, u, v, 0.034, 0.024)


def _crest_filigree(p, c, S, m, x, v, lc):
    """A crest blade: a gold line up it budding curls to alternate sides."""
    np = p.np
    d = np.abs(v + 0.006 * np.sin(x * 2 * np.pi / 0.08))
    for k in range(4):
        uk = 0.03 + k * 0.05
        if uk > lc - 0.02:
            break
        d = np.minimum(d, _spiral(x - uk, v - (0.014 if k % 2 else -0.014), 0.0085, 0.016, 1 if k % 2 else -1))
    _gild(p, c, S, m, d, 0.0034)


def _line(p, c, m, d, paint, outline, w=0.0035):
    """A painted line where d (metres from its middle) is small, on the texels m."""
    p.shape(p.np.where(m, w - p.np.abs(d), -9.0), paint, outline)


def _flame(p, m, u, v, size, rgb, dk):
    """The ember (K.FLAME) centred at u, v = 0 (u down the plate, v across it), pointing up toward the neck."""
    np = p.np
    ex, ez = v / size, u / size
    emb = K._in_poly(ex, -ez, K.FLAME) & m
    rim = K._in_poly(ex / 1.2, (-ez + 0.05) / 1.2, K.FLAME) & m
    p.shape(np.where(emb, 1.0, np.where(rim, -0.001, -9.0)), rgb, dk)


def _star(p, m, u, v, r, rgb, dk, n=2.5):
    np = p.np
    a = np.arctan2(v, u)
    p.shape(np.where(m, r * (0.45 + 0.55 * np.abs(np.cos(a * n)) ** 3) - np.hypot(u, v), -9.0), rgb, dk)


# -- Tidesteel (warrior): teal plate, copper frames, pale-blue waves
TEAL = ((0.1, 0.19, 0.24), (0.3, 0.5, 0.6), (0.02, 0.045, 0.06))
COPPER = ((0.56, 0.22, 0.12), (0.96, 0.62, 0.4), (0.15, 0.035, 0.04))
TIDE, TIDE_DK = (0.5, 0.8, 0.95), (0.02, 0.04, 0.05)


def _motif_warrior(p, c, m, kind, x, y, la, lb):
    np = p.np
    if kind == "cap":                    # (a chevron pointing down the keel at the boss, a wave either side)
        xc = 0.6 * la
        dy = np.abs(y - lb / 2)
        p.shape(np.where(m & (x < xc + 0.004) & (x > xc - 0.06), 0.004 - np.abs((xc - x) - dy * 1.1), -9.0),
                TIDE, TIDE_DK)
        for o in (-0.04, 0.04):
            yy = lb / 2 + o + 0.007 * np.sin(x * 2 * np.pi / 0.07 + (0 if o < 0 else np.pi))
            _line(p, c, m & (x < 0.8 * la), y - yy, TIDE, TIDE_DK, 0.0038)
    elif kind == "crest":                # (a wave climbing each blade)
        _line(p, c, m, y - (lb * 0.42 + 0.008 * np.sin(x * 2 * np.pi / 0.06)), TIDE, TIDE_DK, 0.004)
    else:                                # (a line of it along each lame)
        p.shape(np.where(m, 0.0022 - np.abs(x - (la / 2 + 0.0025 * np.sin(y * 2 * np.pi / 0.05))), -9.0),
                TIDE, TIDE_DK, w=0.0018)


def _emblem_warrior(p, c, face, bx, by, rr):
    np = p.np
    th = np.arctan2(by, bx)
    spiral = np.abs(((rr - 0.0035 * th) / 0.0062) % 1.0 - 0.5) < 0.17
    p.col = np.where((face & spiral & (rr < 0.021))[..., None],
                     np.array(TIDE, np.float32) * (0.8 + 0.3 * c["light"])[..., None], p.col)


# -- Emberguard: pale painted silver, riveted gold frames, blue enamel bearing the gold ember
GOLD = ((0.95, 0.72, 0.28), (1.0, 0.93, 0.62), (0.4, 0.24, 0.07))
BLUE = ((0.16, 0.26, 0.6), (0.35, 0.48, 0.85), (0.04, 0.06, 0.18))


def _motif_emberguard(p, c, m, kind, x, y, la, lb):
    np = p.np
    if kind == "cap":                    # (a blue enamel strip down the keel, gold-edged, the ember on it)
        w = 0.026
        strip = m & (np.abs(y - lb / 2) < w) & (x > 0.12 * la) & (x < 0.62 * la)
        p.fill(strip, *BLUE)
        edge = np.where(m & (x > 0.12 * la - 0.004) & (x < 0.62 * la + 0.004),
                        np.maximum(np.abs(y - lb / 2) - w, np.maximum(0.12 * la - x, x - 0.62 * la)), 9.0)
        p.band(np.where(m, np.abs(edge), 9.0), 0.004, *GOLD)
        _flame(p, strip, x - 0.37 * la, y - lb / 2, 0.02, GOLD[0], GOLD[2])
    elif kind == "crest":                # (a gold line up each blade)
        p.band(np.where(m, np.abs(y - lb * 0.42), 9.0), 0.0035, *GOLD)
    else:                                # (a blue enamel band along each lame)
        p.fill(m & (np.abs(x - la / 2) < 0.009), *BLUE)


def _emblem_emberguard(p, c, face, bx, by, rr):
    _flame(p, face, bx, by, 0.017, GOLD[0], GOLD[2])


# -- Arcanist: indigo-lacquered plates, gold frames, gold runes, a plum enamel boss with a gold star
INDIGO = ((0.14, 0.12, 0.34), (0.3, 0.27, 0.6), (0.04, 0.03, 0.1))
PLUM = ((0.32, 0.1, 0.26), (0.56, 0.22, 0.46), (0.08, 0.02, 0.07))
AGOLD = ((0.86, 0.64, 0.28), (1.0, 0.9, 0.62), (0.3, 0.18, 0.06))


def _runes(p, c, m, along, d, rgb):
    """A line of runes in gold along `along`, d metres from its middle."""
    np = p.np
    tt = ((along / 0.018) % 1.0) - 0.5
    kk = np.floor(along / 0.018).astype(np.int64) % 5
    dz = d / 0.011
    bar = np.abs(tt) < 0.07
    cross = (np.abs(dz - (kk - 2) * 0.25) < 0.16) & (np.abs(tt) < 0.3)
    rune = m & (np.abs(dz) < 1) & (bar | cross)
    p.col = np.where(rune[..., None], np.array(rgb, np.float32) * (0.8 + 0.4 * c["light"])[..., None], p.col)
    p.h = p.h + 0.25 * rune


def _motif_arcanist(p, c, m, kind, x, y, la, lb):
    np = p.np
    if kind == "cap":                    # (a plum band of runes round the cap above the boss, a star at the crown)
        xb = 0.42 * la
        band = m & (np.abs(x - xb) < 0.016)
        p.fill(band, *PLUM)
        p.band(np.where(m, np.abs(np.abs(x - xb) - 0.016), 9.0), 0.0025, *AGOLD)
        _runes(p, c, band, y, x - xb, AGOLD[0])
        _star(p, m, x - 0.18 * la, y - lb / 2, 0.02, AGOLD[0], (0.1, 0.06, 0.03))
    elif kind == "crest":
        p.fill(m, *PLUM)
        _runes(p, c, m, x, y - lb * 0.42, AGOLD[0])
    else:                                # (a plum lame, dotted in gold)
        p.fill(m, *PLUM)
        p.dots(m, x - la / 2, y, 0.02, 0.0025, AGOLD[0], AGOLD[1])


def _emblem_arcanist(p, c, face, bx, by, rr):
    _star(p, face, bx, by, 0.02, AGOLD[0], (0.1, 0.06, 0.03))


# -- Woodsman (ranger): worn brown leather, green suede frames stitched in pale thread, a bronze boss with a leaf
LEATHER = ((0.25, 0.145, 0.07), (0.47, 0.31, 0.18), (0.06, 0.035, 0.015))
SUEDE = ((0.13, 0.23, 0.09), (0.28, 0.42, 0.2), (0.03, 0.06, 0.02))
BRONZE = ((0.42, 0.28, 0.13), (0.78, 0.6, 0.36), (0.12, 0.07, 0.03))
THREAD = (0.85, 0.78, 0.6)


def _leaf(p, m, u, v, L, W, rgb, dk):
    """A leaf, its tip toward the neck (u up the plate), with a midrib."""
    np = p.np
    t = u / L
    d = W * np.clip(1 - t * t, 0, 1) ** 0.8 - np.abs(v)
    p.shape(np.where(m & (np.abs(t) < 1), d, -9.0), rgb, dk)
    p.col = np.where((m & (np.abs(t) < 0.9) & (np.abs(v) < 0.0009))[..., None], p.col * 0.6, p.col)


def _motif_ranger(p, c, m, kind, x, y, la, lb):
    np = p.np
    if kind == "cap":                    # (stitched seams down the cap, a tooled leaf at the crown)
        for o in (-0.05, 0.05):
            p.stitches(m & (x < 0.85 * la), y - (lb / 2 + o), x, THREAD, gap=0.008)
        _leaf(p, m, x - 0.3 * la, y - lb / 2, 0.034, 0.014, SUEDE[1], (0.03, 0.05, 0.02))
    elif kind == "crest":
        p.stitches(m, y - lb * 0.42, x, THREAD, gap=0.008)
    else:
        p.stitches(m, x - la / 2, y, THREAD, gap=0.008)


def _emblem_ranger(p, c, face, bx, by, rr):
    _leaf(p, face, bx, by, 0.022, 0.009, BRONZE[1], BRONZE[2])


# -- Acolyte: crimson leather, cream wool frames dotted in gold, tan lining, a gold boss with a crimson sun
RED = ((0.36, 0.05, 0.07), (0.62, 0.14, 0.15), (0.1, 0.015, 0.025))
CREAM = ((0.8, 0.75, 0.62), (0.98, 0.95, 0.85), (0.35, 0.3, 0.22))
TAN = ((0.52, 0.41, 0.28), (0.78, 0.67, 0.5), (0.22, 0.15, 0.09))
SUN = (0.9, 0.7, 0.32)


def _motif_acolyte(p, c, m, kind, x, y, la, lb):
    np = p.np
    if kind == "cap":                    # (a tan strap down the cap, a gold sun on it above the boss)
        strap = m & (np.abs(y - lb / 2) < 0.014) & (x < 0.6 * la)
        p.fill(strap, *TAN)
        p.h = p.h + 0.3 * strap
        p.groove(np.where(m & (x < 0.6 * la), np.abs(y - lb / 2) - 0.014, 9.0), w=0.0018, lit_off=-0.003, k=0.5)
        u, v = x - 0.32 * la, y - lb / 2
        _star(p, m, u, v, 0.019, SUN, (0.3, 0.15, 0.05), n=4.0)
    elif kind == "crest":
        p.fill(m & (np.abs(y - lb * 0.42) < 0.008), *TAN)
    else:
        p.dots(m, x - la / 2, y, 0.022, 0.0026, SUN, (1, 0.95, 0.7))


def _emblem_acolyte(p, c, face, bx, by, rr):
    _star(p, face, bx, by, 0.021, SUN, (0.3, 0.15, 0.05), n=4.0)


SETS = {
    # Tidesteel Pauldrons: teal panels inset in thick riveted copper frames, a pale-blue tide of waves, a copper
    # boss with a teal enamel face bearing a pale-blue spiral, copper spikes, a dark leather lining
    "warrior": {"panel": TEAL, "frame": COPPER, "rivet": ((0.92, 0.6, 0.38), (1, 0.92, 0.75)),
                "lining": ((0.13, 0.12, 0.12), (0.24, 0.22, 0.21), (0.05, 0.045, 0.045)), "face": TEAL,
                "motif": _motif_warrior, "fil": ((0.78, 0.45, 0.2), (1.0, 0.8, 0.55), (0.2, 0.06, 0.03)), "gem": ((0.35, 0.7, 0.95), (0.75, 0.95, 1.0)), "gloss": 0.8, "emblem": _emblem_warrior, "rough": (0.42, 0.38, 0.85),
                "metal": (0.55, 0.6)},
    # Emberguard Pauldrons: pale silver panels, riveted gold frames, a blue enamel strip down the cap bearing
    # the gold ember, blue bands along the lames, the ember on a blue boss
    "emberguard": {"panel": ((0.4, 0.44, 0.52), (0.74, 0.78, 0.86), (0.14, 0.15, 0.2)), "frame": GOLD,
                   "edge_k": 0.5, "rivet": (GOLD[1], (1, 1, 0.9)), "rivet_gap": 0.028,
                   "lining": ((0.17, 0.18, 0.26), (0.3, 0.31, 0.42), (0.05, 0.05, 0.08)), "face": BLUE,
                   "motif": _motif_emberguard, "fil": GOLD, "gem": ((0.15, 0.3, 0.9), (0.55, 0.75, 1.0)), "gloss": 0.9, "emblem": _emblem_emberguard, "rough": (0.45, 0.36, 0.85),
                   "metal": (0.5, 0.65)},
    # Arcanist's Mantle: indigo-lacquered plates, gold frames, a plum band of gold runes and a gold star, plum
    # lames dotted in gold, a plum boss with a gold star
    "arcanist": {"panel": INDIGO, "frame": AGOLD, "edge_k": 0.4, "shine": 0.8, "rivet": (AGOLD[1], (1, 1, 0.9)),
                 "rivet_gap": 0.045, "lining": PLUM, "face": PLUM, "motif": _motif_arcanist, "fil": AGOLD, "gem": ((0.55, 0.18, 0.85), (0.85, 0.6, 1.0)), "gloss": 0.5,
                 "emblem": _emblem_arcanist, "rough": (0.5, 0.38, 0.85), "metal": (0.15, 0.6)},
    # Woodsman's Shoulderguards: worn brown leather, green suede frames stitched in pale thread, a tooled leaf,
    # a bronze boss bearing a leaf, horn spikes
    "ranger": {"panel": LEATHER, "frame": SUEDE, "edge_k": 0.4, "shine": 0.2, "thread": THREAD, "scuff": True,
               "lining": ((0.1, 0.06, 0.03), (0.2, 0.13, 0.07), (0.03, 0.02, 0.01)), "face": SUEDE,
               "spike": ((0.7, 0.62, 0.48), (0.92, 0.86, 0.72), (0.25, 0.2, 0.14)),
               "motif": _motif_ranger, "fil": None, "gem": ((0.85, 0.48, 0.1), (1.0, 0.8, 0.4)), "gloss": 0.15, "emblem": _emblem_ranger, "rough": (0.65, 0.88, 0.9), "metal": (0.0, 0.0)},
    # Acolyte's Shoulderpads: crimson leather, cream wool frames dotted in gold, a tan strap down the cap with
    # a gold sun, a cream boss bearing a gold sun, gold spikes
    "acolyte": {"panel": RED, "frame": CREAM, "edge_k": 0.35, "shine": 0.3, "rivet": (SUN, (1, 0.95, 0.7)),
                "rivet_gap": 0.026, "lining": TAN, "face": RED, "spike": GOLD,
                "motif": _motif_acolyte, "fil": GOLD, "gem": ((0.95, 0.75, 0.3), (1.0, 0.95, 0.7)), "gloss": 0.3, "emblem": _emblem_acolyte, "rough": (0.66, 0.8, 0.9), "metal": (0.0, 0.0)},
}
PAINTERS = {k: (lambda c, S=S: _paint_set(c, S)) for k, S in SETS.items()}


# ------------------------------------------------------------------ main

def look(out, tag, arm):
    """Quick Blender views with the arms hanging (review properly in the game with piece_sheet.gd)."""
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = scn.render.resolution_y = 640
    w = bpy.data.worlds.new("w")
    scn.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.43, 0.46, 1)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(40), 0, math.radians(30))
    scn.collection.objects.link(sun)
    cd = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    pose_idle(arm)
    c = arm.matrix_world @ arm.data.bones["neck_01"].head_local
    for nm, d in (("front", Vector((0.0, -1.6, 0.15))), ("34", Vector((0.9, -1.3, 0.25))),
                  ("side", Vector((1.6, 0.0, 0.1))), ("back", Vector((0.4, 1.5, 0.3)))):
        cam.location = c + d
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        cd.lens = 55
        scn.render.filepath = os.path.join(out, "%s_%s.png" % (tag, nm))
        bpy.ops.render.render(write_still=True)
    pose_idle(arm, False)
    for o in (sun, cam):
        bpy.data.objects.remove(o)


def build(items, res, out, only):
    """The pad mesh: laid out on the base male, its items painted on it, built on every body."""
    K.reset()
    s_arm, s_body, s_extra = B.load_body("base", "Male")
    s_fit = K.Fit(s_arm, s_body)
    fr0 = Frame(s_fit, "male")
    bvh0 = idle_body(s_arm, s_body)
    place(fr0, bvh0)
    L = Layout(fr0)
    tmpl = make_mesh("Pad_tmpl", L.points(fr0), L)
    ctx = bake_ctx(tmpl, L, s_arm, res)
    imgs = {}
    for item in items:
        p, rough, metal = PAINTERS[item](ctx)
        imgs[item] = p.save(MESH, item, rough, metal)
    bpy.data.objects.remove(tmpl)
    for key, kind, name in [b for b in B.BODIES if not only or b[0] in only]:
        print("[pauldrons] body", key)
        if key == "male":
            arm, body, extra, fr = s_arm, s_body, s_extra, fr0
        else:
            arm, body, extra = B.load_body(kind, name)
            fit = K.Fit(arm, body)
            fr = Frame(fit, key)
            place(fr, idle_body(arm, body))
        left = make_mesh("Pad_l", L.points(fr), L)
        right = B.mirrored(left, "Pad_r")
        add_pad_bones(arm, fr)
        pads = finish(left, right, arm, L, "Pauldrons")
        B.export(os.path.join(B.odir(MESH), "%s_%s.glb" % (MESH, key)), arm, [pads])
        if out:
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [pads, body, arm] + extra
            for item in items:                 # (every item's look on this body)
                pads.data.materials.clear()
                K.painted_material(pads, *imgs[item])
                look(out, "%s_%s_%s" % (MESH, item, key), arm)
        for o in [pads] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 1088))        # (TEX_DENSITY: ~1.4 px/mm on the visible faces, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    items = [i for i in a.get("items", "").split(",") if i] or ITEMS
    build(items, res, a.get("out", ""), only)
    print("[pauldrons] done")


if __name__ == "__main__":
    main()
