"""Animation clips for the quadruped skeleton (A1.3): idle, run, bite, die, as procedural keyframes.

Built by quadruped.py (build_clips) after skinning; exported in <kind>.glb as actions named exactly
idle, run, bite, die. Everything is derived from the rig params (QUADRUPEDS[kind]["rig"]): the gait period
from the hip height (Froude scaling), the stride from the hip height, foot lift from the leg length, lunge and
rear-back from the body size. A boar or a wolf gets clips from its own rig dict; QUADRUPEDS[kind]["anim"]
overrides any STYLE number (gait offsets, amplitudes, lengths).

Clips (30 fps, every bone keyed in every clip so nothing leaks between clips):
  idle  3.2 s loop: breathing, slow look around, two sniff bursts, tail sway, ear twitches.
  run   loop, one stride (rat: 0.40 s): half-bound gallop, spine flex + pitch, body bob, tail trails.
        In place: the game moves the node. Natural ground speed = run_speed(R) (rat ~1.7 m/s); for no foot
        slide set the AnimationPlayer speed_scale = move speed / run_speed.
  bite  0.6 s: rear back, lunge, jaw snaps shut (STYLE["bite"]["gore"]: a boar's head-sweep tusk gore instead). HIT FRAME at 0.35 s (apply damage then).
  die   1.3 s: recoil, legs buckle, flop onto the left side, legs curl, a last twitch; hold the last frame.
Godot: glTF has no loop flag; set loop_mode on idle and run when the clips are played (A1.7 MobRig).

How: every spine/leg/neck/head/jaw/tail rotation is about the bone's local X, which is world X for every
bone (quadruped.py builds it so), so the side view is an exact planar chain (Rig2D). Stance feet are pinned
with planar IK (hip -> knee -> ankle by two-bone IK, cannon angle given = heel roll, foot flat), so planted
feet do not slide relative to the ground (check() reports the slide). Sideways motion (head look, tail
sway, the death roll) is added on top as local Z / root rotations, which the legs never depend on.
"""
import math
import os

import bpy
from mathutils import Euler, Matrix, Vector

FPS = 30
CLIPS = ("idle", "run", "bite", "die")   # every kind; a kind adds more in cfg["clips"] (e.g. "lash", "howl")
LOOPS = ("idle", "run")

STYLE = {
    "idle": {"length": 3.2, "breaths": 4, "look": 14.0, "nod": 5.0, "sniff_hz": 22, "sniff": 3.5,
             "sniffs": ((0.35, 1.15), (1.95, 2.65)), "tail_sway": 7.0, "twitches": (("L", 1.45), ("R", 2.35),
                                                                                    ("R", 2.55))},
    "run": {"froude": 2.2,           # period = froude * sqrt(hip height / g), rounded to whole frames
            "duty": 0.36,            # share of the stride a foot is on the ground
            "sweep": 0.8,            # ground covered per stance, x hip height
            "lift": (0.22, 0.16),    # swing toe lift front / hind, x leg length
            "offsets": {"hind.L": 0.0, "hind.R": 0.07, "front.L": 0.47, "front.R": 0.57},  # half-bound
            "hind_fwd": 0.03,        # hind sweep centre forward of rest, x hip height
            "flex": 6.0, "pitch": 4.0, "bob": 0.04, "surge": 0.03,  # deg, deg, x hip height, x hip height
            "tail": [-20, -8, -2, 2, 4], "ears": -30.0, "jaw": 10.0},
    "bite": {"length": 0.6, "hit": 0.35, "rear": 0.16, "lunge": 0.42, "jaw": 38.0, "step": 0.2},
    "die": {"length": 1.3, "roll": 90.0, "bounce": 7.0},
    # lash (a kind lists it in cfg["clips"]): rears back on the haunches, tail coils to one side, whips across
    "lash": {"length": 0.85, "hit": 0.46, "coil": 55.0, "whip": 70.0, "rear": 0.1},
    # howl (wolf, cfg["clips"]): the front lifts, hips sink onto the haunches, neck and head swing up, jaw opens,
    # a held note with a little vibrato, then back down. `rise` / `fall` = seconds when the held part starts / ends.
    "howl": {"length": 2.5, "rise": 0.75, "fall": 2.0, "neck": -40.0, "head": -36.0, "chest": -9.0, "hips": -8.0,
             "drop": 0.07, "jaw": 24.0, "vibrato": 2.2},
}


# ------------------------------------------------------------------ small maths

def _d(a):
    return math.radians(a)


def _smooth(x, e0, e1):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def _keys(keys, t):
    """Piecewise smoothstep through [(t, v), ...] (flat before the first and after the last key)."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            u = (t - t0) / (t1 - t0)
            return v0 + (v1 - v0) * u * u * (3 - 2 * u)
    return keys[-1][1]


def _bump(t, c, w):
    """Smooth 0..1..0 bump centred on c, half width w."""
    x = abs(t - c) / w
    return 0.0 if x >= 1 else 0.5 + 0.5 * math.cos(math.pi * x)


def _wrap(a):
    return (a + math.pi) % (2 * math.pi) - math.pi


def _rot(v, a):
    c, s = math.cos(a), math.sin(a)
    return (v[0] * c - v[1] * s, v[0] * s + v[1] * c)


def _add(a, b):
    return (a[0] + b[0], a[1] + b[1])


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1])


def _ang(v):
    return math.atan2(v[1], v[0])


def _len(v):
    return math.hypot(v[0], v[1])


# ------------------------------------------------------------------ planar rig (side view: y, z)

class Rig2D:
    """The skeleton in the side plane. A bone's local X rotation adds to its world pitch; fk() returns each
    bone's posed head A and world rotation W, point() maps a rest point carried by a bone."""

    LEG = ("upper", "lower", "cannon", "foot")

    def __init__(self, B):
        self.B = B
        self.h = {n: (h.y, h.z) for n, (h, t, p) in B.items()}
        self.t = {n: (t.y, t.z) for n, (h, t, p) in B.items()}
        self.par = {n: p for n, (h, t, p) in B.items()}
        self.rest = {n: _ang(_sub(self.t[n], self.h[n])) for n in B}
        self.ln = {n: _len(_sub(self.t[n], self.h[n])) for n in B}
        self.legs = [(leg, s) for leg in ("front", "hind") for s in ("L", "R") if "%s_upper.%s" % (leg, s) in B]
        self.bend = {}
        for leg, s in self.legs:
            up, lo, ca, fo = self.names(leg, s)
            c = _sub(self.h[ca], self.h[up])
            u = _sub(self.t[up], self.h[up])
            self.bend[(leg, s)] = 1.0 if c[0] * u[1] - c[1] * u[0] > 0 else -1.0
        self.spine = [n for n in B if n == "hips" or n.startswith("spine_") or n == "chest"]
        self.tail = [n for n in B if n.startswith("tail_")]
        self.hip_h = self.h["hind_upper.L"][1]

    def names(self, leg, s):
        return ["%s_%s.%s" % (leg, b, s) for b in self.LEG]

    def leg_len(self, leg):
        return sum(self.ln[n] for n in self.names(leg, "L")[:3])

    def fk(self, th, root=(0.0, 0.0)):
        A, W = {}, {}
        for n in self.B:
            p = self.par[n]
            if p is None:
                A[n], W[n] = root, th.get(n, 0.0)
            else:
                A[n] = _add(A[p], _rot(_sub(self.h[n], self.h[p]), W[p]))
                W[n] = W[p] + th.get(n, 0.0)
        return A, W

    def point(self, A, W, n, x):
        return _add(A[n], _rot(_sub(x, self.h[n]), W[n]))

    def rest_toe(self, leg, s):
        """Ground contact of a leg: the toe base (cannon tail), cannon and foot world angles."""
        up, lo, ca, fo = self.names(leg, s)
        return self.t[ca], self.rest[ca], self.rest[fo]

    def leg_ik(self, th, A, W, leg, s, toe, phi_c, phi_f):
        """Sets th for one leg so the cannon tail sits on `toe` with the cannon at world angle phi_c and the
        foot at phi_f (two-bone IK for upper + lower to the ankle)."""
        up, lo, ca, fo = self.names(leg, s)
        p = self.par[up]
        H = self.point(A, W, p, self.h[up])
        a, b, c = self.ln[up], self.ln[lo], self.ln[ca]
        ank = _sub(toe, (c * math.cos(phi_c), c * math.sin(phi_c)))
        dv = _sub(ank, H)
        d = min(max(_len(dv), abs(a - b) * 1.02 + 1e-4), (a + b) * 0.9995)
        al = math.acos(max(-1.0, min(1.0, (a * a + d * d - b * b) / (2 * a * d))))
        phi_u = _ang(dv) + self.bend[(leg, s)] * al
        knee = _add(H, (a * math.cos(phi_u), a * math.sin(phi_u)))
        phi_l = _ang(_sub(ank, knee))
        Wp = W[p]
        Wu = phi_u - self.rest[up]
        Wl = phi_l - self.rest[lo]
        Wc = phi_c - self.rest[ca]
        Wf = phi_f - self.rest[fo]
        miss = _len(_sub(_add(knee, (b * math.cos(phi_l), b * math.sin(phi_l))), ank))
        self.miss = max(getattr(self, "miss", 0.0), miss)
        th[up] = _wrap(Wu - Wp)
        th[lo] = _wrap(Wl - Wu)
        th[ca] = _wrap(Wc - Wl)
        th[fo] = _wrap(Wf - Wc)

    def toe_now(self, th, root, leg, s):
        A, W = self.fk(th, root)
        ca = self.names(leg, s)[2]
        return self.point(A, W, ca, self.t[ca])


def _style(base, over):
    out = {k: dict(v) for k, v in base.items()}
    for k, v in (over or {}).items():
        out.setdefault(k, {}).update(v)
    return out


def run_period(R, S=None):
    """Run stride period (s), whole frames."""
    S = _style(STYLE, S)["run"]
    rig = Rig2D(_points(R))
    return max(8, round(S["froude"] * math.sqrt(rig.hip_h / 9.81) * FPS)) / FPS


def run_speed(R, S=None):
    """Ground speed (m/s) at which the run clip's stance feet stand still (speed_scale 1)."""
    St = _style(STYLE, S)["run"]
    rig = Rig2D(_points(R))
    return St["sweep"] * rig.hip_h / St["duty"] / run_period(R, S)


def _points(R):
    import quadruped
    return quadruped.skeleton_points(R)


# ------------------------------------------------------------------ poses
# A pose: {"th": {bone: x angle rad}, "z": {bone: z angle rad}, "root": (y, z), "roll": rad,
#          "lift": metres (root up, die only)}


def _stand(rig, th, root):
    """Pin every foot at its rest contact."""
    A, W = rig.fk(th, root)
    for leg, s in rig.legs:
        toe, pc, pf = rig.rest_toe(leg, s)
        rig.leg_ik(th, A, W, leg, s, toe, pc, pf)


def _tail_to(rig, th, pitches, R):
    """Local X angles that bring the tail bones to the given world pitches (deg, as in the rig dict)."""
    prev = 0.0
    for n, p, r in zip(rig.tail, pitches, R["tail"]["pitch"]):
        w = _d(p - r)
        th[n] = th.get(n, 0.0) + w - prev
        prev = w


def idle_pose(rig, R, S, t):
    T = S["length"]
    k = 2 * math.pi * t / T
    th, z = {}, {}
    br = math.sin(S["breaths"] * k)
    root = (0.006 * rig.hip_h / 0.31 * math.sin(k), 0.004 * br)
    th["hips"] = _d(-0.6 * br)
    th["chest"] = _d(1.2 * br)
    # look around + nod, the neck carries most of it
    look = _d(S["look"]) * math.sin(k + 0.4)
    z["neck"], z["head"] = 0.6 * look, 0.4 * look
    nod = _d(S["nod"]) * math.sin(2 * k + 1.0)
    th["neck"], th["head"] = -0.7 * nod - 0.6 * th["chest"], -0.3 * nod
    # sniff bursts: quick small nose bobs + jaw chatter, the nose up a little while sniffing
    env = sum(_smooth(t, a, a + 0.15) * (1 - _smooth(t, b - 0.15, b)) for a, b in S["sniffs"])
    sn = math.sin(S["sniff_hz"] * k)
    th["head"] += env * (_d(S["sniff"]) * sn - _d(6))
    th["jaw"] = env * _d(2.5) * max(0.0, math.sin(S["sniff_hz"] * k + 1.2))
    # tail: slow sway travelling down the chain, a little lift wave
    for i, n in enumerate(rig.tail):
        z[n] = _d(S["tail_sway"]) * (0.5 + 0.25 * i) * math.sin(k - 0.55 * i)
        th[n] = _d(2.5) * math.sin(2 * k - 0.5 * i)
    # ears: idle a touch forward, quick back-flicks
    for s in ("L", "R"):
        if "ear." + s in rig.B:
            fl = sum(_bump(t, c, 0.09) for sd, c in S["twitches"] if sd == s)
            th["ear." + s] = _d(4) * math.sin(k + (0 if s == "L" else 1.3)) - _d(32) * fl
            z["ear." + s] = _d(10) * fl * (1 if s == "L" else -1)
    _stand(rig, th, root)
    return {"th": th, "z": z, "root": root}


def run_pose(rig, R, S, p, period):
    """p = stride phase 0..1."""
    h = rig.hip_h
    th, z = {}, {}
    tau = 2 * math.pi
    f = math.cos(tau * (p - 0.05))                  # +1 gathered (just after hind touch-down), -1 stretched
    A = _d(S["flex"])
    n_sp = len(rig.spine)
    pitch = -_d(S["pitch"]) * math.sin(tau * (p - 0.05))
    th["hips"] = -0.7 * A * f + pitch
    for n in rig.spine[1:]:
        th[n] = 0.7 * A * f / (n_sp - 1)
    root = (S["surge"] * h * math.sin(tau * p), S["bob"] * h * math.cos(2 * tau * (p - 0.45)))
    # neck / head hold the gaze level against the body pitch, small nod
    body = th["hips"] + sum(th[n] for n in rig.spine[1:])
    th["neck"] = -0.65 * body + _d(4) * math.sin(2 * tau * p)
    th["head"] = -0.25 * body + _d(3) * math.sin(2 * tau * (p - 0.1))
    th["jaw"] = _d(S["jaw"]) * (0.7 + 0.3 * math.sin(2 * tau * p))
    for s in ("L", "R"):
        if "ear." + s in rig.B:
            th["ear." + s] = _d(S["ears"]) + _d(6) * math.sin(2 * tau * (p - 0.15))
    # tail trails low and straight, a whip wave runs down it
    _tail_to(rig, th, S["tail"], R)
    for i, n in enumerate(rig.tail):
        th[n] += _d(5 + 1.5 * i) * math.sin(tau * (p - 0.15 - 0.09 * i)) / (1 + 0.3 * i)
        z[n] = _d(4) * math.sin(tau * (p - 0.12 * i))
    # legs
    A_, W_ = rig.fk(th, root)
    sweep = S["sweep"] * h
    duty = S["duty"]
    for leg, s in rig.legs:
        toe0, pc0, pf0 = rig.rest_toe(leg, s)
        ll = rig.leg_len(leg)
        lift = S["lift"][0 if leg == "front" else 1] * ll
        yc = toe0[0] - (S["hind_fwd"] * h if leg == "hind" else 0.0)
        y_front, y_back = yc - sweep / 2, yc + sweep / 2
        q = (p - S["offsets"]["%s.%s" % (leg, s)]) % 1.0
        heel = _d(35 if leg == "front" else 28)
        if q < duty:
            u = q / duty
            y = y_front + (y_back - y_front) * u
            zt = toe0[1]
            pc = pc0 + heel * _smooth(u, 0.5, 1.0)
            pf = pf0 + _d(10) * _smooth(u, 0.8, 1.0)
        else:
            u = (q - duty) / (1 - duty)
            # Hermite back -> front, ends matching the stance speed (no snap at lift-off / touch-down)
            m = -(y_back - y_front) * (1 - duty) / duty * 0.5
            h00, h10, h01, h11 = 2 * u ** 3 - 3 * u ** 2 + 1, u ** 3 - 2 * u ** 2 + u, -2 * u ** 3 + 3 * u ** 2, u ** 3 - u ** 2
            y = h00 * y_back + h10 * m + h01 * y_front + h11 * m
            zt = toe0[1] + lift * math.sin(math.pi * u) ** 1.3
            pc = pc0 + heel * (1 - _smooth(u, 0.0, 0.5)) + _d(30) * math.sin(math.pi * u)
            pf = pf0 + _d(10) * (1 - _smooth(u, 0.0, 0.3)) + _d(55) * math.sin(math.pi * min(1.0, u * 1.15))
        rig.leg_ik(th, A_, W_, leg, s, (y, zt), pc, pf)
    return {"th": th, "z": z, "root": root}


def bite_pose(rig, R, S, t):
    h = rig.hip_h
    hit = S["hit"]
    th, z = {}, {}
    ry = _keys([(0, 0), (0.22, S["rear"] * h), (hit, -S["lunge"] * h), (0.45, -S["lunge"] * h * 0.8), (0.6, 0)], t)
    rz = _keys([(0, 0), (0.22, 0.05 * h), (hit, -0.06 * h), (0.6, 0)], t)
    root = (ry, rz)
    th["hips"] = _d(_keys([(0, 0), (0.22, -9), (hit, 5), (0.6, 0)], t))
    th["chest"] = _d(_keys([(0, 0), (0.22, -4), (hit, 6), (0.6, 0)], t))
    for n in ("hips", "chest"):                                  # a long body (boar) tilts less: the front feet stay reachable
        th[n] *= S.get("tilt", 1.0)
    th["neck"] = _d(_keys([(0, 0), (0.22, -18), (0.3, -10), (hit, 10), (0.45, 8), (0.6, 0)], t))
    th["head"] = _d(_keys([(0, 0), (0.22, -14), (0.3, -12), (hit, 8), (0.45, 4), (0.6, 0)], t))
    th["jaw"] = _d(_keys([(0, 0), (0.18, S["jaw"] * 0.8), (0.29, S["jaw"]), (hit, 0), (0.39, 6), (0.44, 0)], t))
    z["head"] = _d(_keys([(0, 0), (0.22, -6), (hit, 4), (0.6, 0)], t))
    if S.get("gore"):
        # tusk gore: the head drops and cocks to one side, then the whole neck scoops up and across at `hit`
        # (the tusks sweep through the target); the lunge and the front stamp come from the bite below.
        th["neck"] = _d(_keys([(0, 0), (0.14, -6), (0.26, 20), (hit, 22), (hit + 0.07, -16), (0.53, -4), (0.6, 0)], t))
        th["head"] = _d(_keys([(0, 0), (0.14, -8), (0.26, 30), (hit, 34), (hit + 0.07, -24), (0.53, -6), (0.6, 0)], t))
        z["neck"] = _d(_keys([(0, 0), (0.14, 0), (0.26, -14), (hit, -14), (hit + 0.07, 16), (0.53, 5), (0.6, 0)], t))
        z["head"] = _d(_keys([(0, 0), (0.14, 0), (0.26, -26), (hit, -28), (hit + 0.07, 30), (0.53, 8), (0.6, 0)], t))
        z["chest"] = _d(_keys([(0, 0), (0.26, -4), (hit, -4), (hit + 0.07, 5), (0.6, 0)], t))
    for s in ("L", "R"):
        if "ear." + s in rig.B:
            th["ear." + s] = _d(_keys([(0, 0), (0.15, -35), (0.45, -35), (0.6, 0)], t))
    lash = _keys([(0, 0), (0.22, 1), (hit, -0.6), (0.48, 0.3), (0.6, 0)], t)
    for i, n in enumerate(rig.tail):
        th[n] = _d(10) * lash * (1 - 0.12 * i)
        z[n] = _d(_keys([(0, 0), (0.3, 6), (0.45, -8), (0.6, 0)], t - 0.03 * i)) * (1 + 0.2 * i)
    # front paws: up during the rear, stamp down forward at the hit, step back
    A_, W_ = rig.fk(th, root)
    step = S["step"] * h
    for leg, s in rig.legs:
        toe0, pc0, pf0 = rig.rest_toe(leg, s)
        if leg == "front":
            d = 0.0 if s == "L" else 0.02
            y = toe0[0] + _keys([(0, 0), (0.12 + d, 0), (hit - 0.01, -step), (0.47, -step), (0.58, 0)], t)
            up = (0.09 * h * _bump(t, 0.22 + d / 2, 0.11 + d / 2) + 0.03 * h * _bump(t, 0.525, 0.055))
            pc = pc0 + _d(40) * _bump(t, 0.22, 0.12)
            pf = pf0 + _d(50) * _bump(t, 0.22, 0.12)
            rig.leg_ik(th, A_, W_, leg, s, (y, toe0[1] + up), pc, pf)
        else:
            heel = _d(18) * _bump(t, hit, 0.12)
            rig.leg_ik(th, A_, W_, leg, s, toe0, pc0 + heel, pf0)
    return {"th": th, "z": z, "root": root}


def lash_pose(rig, R, S, t):
    """Tail lash: the front rears and the head rises, the tail coils to the left and whips across to the
    right at S["hit"] (the hit frame), then swings back to rest. Feet stay planted."""
    h = rig.hip_h
    hit, L = S["hit"], S["length"]
    th, z = {}, {}
    root = (_keys([(0, 0), (0.3, S["rear"] * h), (hit, -0.05 * h), (L, 0)], t), 0.0)
    th["hips"] = _d(_keys([(0, 0), (0.3, 8), (hit, -4), (L, 0)], t))
    th["chest"] = _d(_keys([(0, 0), (0.3, 6), (hit, -3), (L, 0)], t))
    th["neck"] = _d(_keys([(0, 0), (0.3, 12), (hit, -6), (L, 0)], t))
    th["head"] = _d(_keys([(0, 0), (0.3, 10), (hit, -8), (L, 0)], t))
    th["jaw"] = _d(_keys([(0, 0), (0.3, 20), (hit, 22), (hit + 0.12, 6), (L, 0)], t))
    z["hips"] = _d(_keys([(0, 0), (0.3, 7), (hit, -9), (L, 0)], t))
    z["head"] = _d(_keys([(0, 0), (0.3, 8), (hit, -10), (L, 0)], t))
    for s in ("L", "R"):
        if "ear." + s in rig.B:
            th["ear." + s] = _d(_keys([(0, 0), (0.25, -40), (hit + 0.1, -40), (L, 0)], t))
    n = len(rig.tail)
    for i, nm in enumerate(rig.tail):
        lag = 0.035 * i                                       # the tip follows the base: a whip
        sweep = _keys([(0, 0), (0.3, S["coil"]), (hit - 0.1, S["coil"] * 1.05), (hit + 0.06, -S["whip"]),
                       (hit + 0.2, -S["whip"] * 0.45), (L, 0)], t - lag)
        z[nm] = _d(sweep) * (0.55 + 0.45 * (i + 1) / n)
        th[nm] = _d(_keys([(0, 0), (0.3, 14), (hit, -8), (L, 0)], t - lag)) * (1 - 0.1 * i)
    A_, W_ = rig.fk(th, root)
    for leg, s in rig.legs:
        toe0, pc0, pf0 = rig.rest_toe(leg, s)
        rig.leg_ik(th, A_, W_, leg, s, toe0, pc0, pf0)
    return {"th": th, "z": z, "root": root}


def howl_pose(rig, R, S, t):
    """Howl: feet stay planted, the hips sink and the front rises, the muzzle points at the sky for the held note."""
    h = rig.hip_h
    L, a, b = S["length"], S["rise"], S["fall"]
    env = _keys([(0, 0), (a, 1), (b, 1), (L, 0)], t)
    env = env * env * (3 - 2 * env) if 0 < env < 1 else env              # eased
    hold = _smooth(t, a - 0.1, a + 0.15) * (1 - _smooth(t, b - 0.15, b))
    vib = math.sin(2 * math.pi * 5.5 * t) * hold
    th, z = {}, {}
    root = (0.01 * h * env, -S["drop"] * h * env)
    th["hips"] = _d(S["hips"]) * env
    th["chest"] = _d(S["chest"]) * env
    th["neck"] = _d(S["neck"]) * env + _d(S["vibrato"]) * 0.4 * vib
    th["head"] = _d(S["head"]) * env + _d(S["vibrato"]) * vib
    jaw_env = _smooth(t, a - 0.25, a + 0.1) * (1 - _smooth(t, b - 0.05, b + 0.3))
    th["jaw"] = _d(S["jaw"]) * jaw_env * (1 + 0.08 * vib)
    z["head"] = _d(2.5) * math.sin(2 * math.pi * 0.9 * t) * hold
    for s_ in ("L", "R"):
        if "ear." + s_ in rig.B:
            th["ear." + s_] = _d(-25) * env
    for i, nm in enumerate(rig.tail):                                     # tail sinks and hangs
        th[nm] = _d(-6 + 2 * i) * env
        z[nm] = _d(4) * math.sin(2 * math.pi * 0.7 * t - 0.5 * i) * env
    A_, W_ = rig.fk(th, root)
    for leg, s_ in rig.legs:
        toe0, pc0, pf0 = rig.rest_toe(leg, s_)
        heel = _d(8) * env if leg == "hind" else 0.0
        rig.leg_ik(th, A_, W_, leg, s_, toe0, pc0 + heel, pf0)
    return {"th": th, "z": z, "root": root}


def die_pose(rig, R, S, t):
    h = rig.hip_h
    th, z = {}, {}
    # recoil 0-0.15, buckle 0.15-0.45, roll 0.3-0.68 (gravity ease-in), bounce, settle, twitch ~0.95
    root = (_keys([(0, 0), (0.12, 0.08 * h), (0.6, 0.1 * h)], t), _keys([(0, 0), (0.1, 0.03 * h), (0.45, -0.2 * h)], t))
    rl = S["roll"]
    if t < 0.3:
        roll = 0.0
    elif t < 0.66:
        u = (t - 0.3) / 0.36
        roll = rl * u * u
    else:
        roll = rl - S["bounce"] * math.sin(math.pi * min(1.0, (t - 0.66) / 0.16)) * (1 if t < 0.82 else 0)
        roll -= 0.35 * S["bounce"] * math.sin(math.pi * min(1.0, max(0.0, (t - 0.82) / 0.12)))
    th["hips"] = _d(_keys([(0, 0), (0.12, -8), (0.45, 4), (0.9, 6)], t))
    th["chest"] = _d(_keys([(0, 0), (0.12, -4), (0.5, 6), (0.9, 8)], t))
    th["neck"] = _d(_keys([(0, 0), (0.12, -24), (0.45, 10), (0.75, 22), (0.9, 18)], t))
    th["head"] = _d(_keys([(0, 0), (0.12, -12), (0.5, 12), (0.75, 18)], t))
    th["jaw"] = _d(_keys([(0, 0), (0.1, 30), (0.35, 20), (0.7, 26), (1.0, 18)], t))
    z["neck"] = _d(_keys([(0, 0), (0.12, 8), (0.6, -8), (0.9, -10)], t))
    z["head"] = _d(_keys([(0, 0), (0.6, -5), (0.9, -6)], t))
    for s in ("L", "R"):
        if "ear." + s in rig.B:
            th["ear." + s] = _d(_keys([(0, 0), (0.1, -40), (0.6, -10), (1.0, 8)], t))
    # tail: whips up at the hit, then lies flat on the ground (sideways = toward the lower side)
    whip = _keys([(0, 0), (0.12, 1), (0.4, 0)], t)
    limp = _smooth(t, 0.35, 0.95)
    flat = [-8, -4, -2, -1, 0]
    for i, n in enumerate(rig.tail):
        pr = R["tail"]["pitch"][i]
        th[n] = 0.0
        tgt = pr + whip * (18 - 2 * i) + limp * (flat[min(i, len(flat) - 1)] - pr)
        prev = sum(th.get(m, 0.0) for m in rig.tail[:i])
        th[n] = _d(tgt - pr) - prev
        z[n] = _d(_keys([(0, 0), (0.3, 6), (0.5, 0)], t))       # build_clips lays it on the ground after
    # legs: standing (pinned) until the roll, then curl up toward the belly; one hind leg kicks
    stand = {}
    A_, W_ = rig.fk(th, root)
    for leg, s in rig.legs:
        toe, pc, pf = rig.rest_toe(leg, s)
        if leg == "hind":
            toe = (toe[0] - 0.04 * h * _smooth(t, 0.15, 0.4), toe[1])
        rig.leg_ik(stand, A_, W_, leg, s, toe, pc, pf)
    curl = {"front": (-45, 70, 55, 50), "hind": (-55, 45, 40, 55)}
    w = _smooth(t, 0.3, 0.75)
    kick = _bump(t, 0.98, 0.1) - 0.5 * _bump(t, 1.12, 0.06)
    for leg, s in rig.legs:
        for i, n in enumerate(rig.names(leg, s)):
            c = _d(curl[leg][i] * (0.85 if s == "R" else 1.0))
            if leg == "hind" and s == "R":
                c += _d((-35, 30, 10, 0)[i]) * kick
            th[n] = stand[n] * (1 - w) + c * w
    return {"th": th, "z": z, "root": root, "roll": _d(roll)}


# ------------------------------------------------------------------ Blender side

def _apply(arm, pose, lift=0.0):
    pb = arm.pose.bones
    for b in pb:
        b.rotation_mode = "XYZ"
        b.rotation_euler = (0, 0, 0)
        b.location = (0, 0, 0)
    for n, a in pose["th"].items():
        pb[n].rotation_euler.x = a
    for n, a in pose.get("z", {}).items():
        pb[n].rotation_euler.z = a
    root = pb["root"]
    rest = root.bone.matrix_local.to_3x3()
    Rw = Matrix.Rotation(pose.get("roll", 0.0), 3, "Y") @ Matrix.Rotation(pose["th"].get("root", 0.0), 3, "X")
    root.rotation_euler = (rest.inverted() @ Rw @ rest).to_euler("XYZ")
    y, zz = pose["root"]
    w = Vector((0.0, y, zz + lift))
    root.location = rest.inverted() @ w


def _body_mask(ob):
    """Vertices of the torso and head (mostly not on a leg or the tail): what must stay above ground."""
    import numpy as np
    names = {g.index: g.name for g in ob.vertex_groups}
    m = np.zeros(len(ob.data.vertices), dtype=bool)
    for v in ob.data.vertices:
        limb = sum(g.weight for g in v.groups if names[g.group].startswith(("front_", "hind_", "tail_", "ear.")))
        m[v.index] = limb < 0.5
    return m


def _min_z(ob, mask=None):
    import numpy as np
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    e = ob.evaluated_get(dg)
    me = e.to_mesh()
    co = np.empty(len(me.vertices) * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    e.to_mesh_clear()
    z = co.reshape(-1, 3)[:, 2]
    if mask is not None:
        z = z[mask]
    return float(z.min()) + ob.matrix_world.translation.z


def _settle_tail(arm, pose, tail, w):
    """Lay the tail on the ground (local Z swing per bone, base to tip, found by bisection), blended by w."""
    if w <= 0:
        return
    pb = arm.pose.bones
    for i, n in enumerate(tail):
        rest_z = pb[n].rotation_euler.z
        goal = 0.035 - 0.025 * i / max(1, len(tail) - 1)

        def g(a):
            pb[n].rotation_euler.z = a
            bpy.context.view_layer.update()
            return pb[n].tail.z - goal
        lo, hi = _d(-75), _d(75)
        glo, ghi = g(lo), g(hi)
        if glo * ghi > 0:
            a = lo if abs(glo) < abs(ghi) else hi
        else:
            for _ in range(14):
                mid = (lo + hi) / 2
                gm = g(mid)
                if (gm > 0) == (glo > 0):
                    lo, glo = mid, gm
                else:
                    hi = mid
            a = (lo + hi) / 2
        pb[n].rotation_euler.z = rest_z * (1 - w) + a * w
        bpy.context.view_layer.update()


def _key(arm, f):
    for b in arm.pose.bones:
        b.keyframe_insert("rotation_euler", frame=f)
    arm.pose.bones["root"].keyframe_insert("location", frame=f)


def _knot_wiggle(rig, frames, name):
    """The Rat King's small rats (bones knot_N) squirm in every clip: a fast twist about the up axis plus a
    nod, whole cycles per loop so idle and run close seamlessly; they go limp as the King dies."""
    knots = [n for n in rig.B if n.startswith("knot_")]
    if not knots:
        return frames
    n = len(frames) - 1
    cyc = {"idle": 4, "run": 3}.get(name)
    amp = {"idle": 16.0, "run": 24.0, "die": 30.0}.get(name, 20.0)
    out = []
    for f, pose in frames:
        t = f / FPS
        ph = 2 * math.pi * f / n * cyc if cyc else 2 * math.pi * t * 2.2
        fade = 1.0 - _smooth(t, 0.2, 0.9) if name == "die" else 1.0
        th, z = dict(pose["th"]), dict(pose.get("z", {}))
        for i, k in enumerate(knots):
            q = 1.7 * i
            z[k] = _d(amp) * fade * math.sin(ph + q)
            th[k] = th.get(k, 0.0) + _d(amp * 0.6) * fade * math.sin(ph * (2 if cyc else 1.3) + 2.1 * q)
        out.append((f, dict(pose, th=th, z=z)))
    return out


def _frames(name, rig, R, S):
    return _knot_wiggle(rig, _frames0(name, rig, R, S), name)


def _frames0(name, rig, R, S):
    """[(frame, pose)] for one clip; looping clips end on a copy of frame 0."""
    if name == "idle":
        n = round(S["idle"]["length"] * FPS)
        return [(f, idle_pose(rig, R, S["idle"], (f % n) / FPS)) for f in range(n + 1)]
    if name == "run":
        per = max(8, round(S["run"]["froude"] * math.sqrt(rig.hip_h / 9.81) * FPS))
        return [(f, run_pose(rig, R, S["run"], (f % per) / per, per / FPS)) for f in range(per + 1)]
    if name == "bite":
        n = round(S["bite"]["length"] * FPS)
        return [(f, bite_pose(rig, R, S["bite"], f / FPS)) for f in range(n + 1)]
    if name == "lash":
        n = round(S["lash"]["length"] * FPS)
        return [(f, lash_pose(rig, R, S["lash"], f / FPS)) for f in range(n + 1)]
    if name == "howl":
        n = round(S["howl"]["length"] * FPS)
        return [(f, howl_pose(rig, R, S["howl"], f / FPS)) for f in range(n + 1)]
    n = round(S["die"]["length"] * FPS)
    return [(f, die_pose(rig, R, S["die"], f / FPS)) for f in range(n + 1)]


def clear_pose(arm):
    if arm.animation_data:
        arm.animation_data.action = None
    for b in arm.pose.bones:
        b.rotation_euler = (0, 0, 0)
        b.rotation_quaternion = (1, 0, 0, 0)
        b.location = (0, 0, 0)


def build_clips(arm, ob, R, B, over=None, extra=()):
    """Bake idle/run/bite/die into actions on `arm` (stashed on NLA tracks for the glTF exporter)."""
    S = _style(STYLE, over)
    rig = Rig2D(B)
    bpy.context.scene.render.fps = FPS
    ad = arm.animation_data or arm.animation_data_create()
    acts = []
    body = _body_mask(ob)
    for name in CLIPS + tuple(extra):
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        ad.action = act
        rig.miss = 0.0
        frames = _frames(name, rig, R, S)
        lift_prev = 0.0
        for f, pose in frames:
            lift = 0.0
            if name == "die":                       # keep the falling body on the ground, not in it
                _apply(arm, pose)
                lift = max(0.0, -_min_z(ob, body) + 0.004)
                lift = max(lift, lift_prev - 0.02)   # no snapping down between frames
                lift_prev = lift
            _apply(arm, pose, lift)
            if name == "die":
                _settle_tail(arm, pose, rig.tail, _smooth(f / FPS, 0.4, 0.8))
            _key(arm, f)
        for fc in _fcurves(act):
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
        stats = check(rig, name, frames, S)
        print("[anims] %s: %d frames, %s" % (name, len(frames), stats))
        acts.append(act)
        ad.action = None
        tr = ad.nla_tracks.new()
        tr.name = name
        st = tr.strips.new(name, 0, act)
        st.name = name
        tr.mute = True
    clear_pose(arm)
    return acts


def _fcurves(act):
    if hasattr(act, "fcurves") and len(getattr(act, "fcurves", [])):
        return list(act.fcurves)
    out = []
    for layer in getattr(act, "layers", []):
        for strip in layer.strips:
            for cb in strip.channelbags:
                out.extend(cb.fcurves)
    return out


def check(rig, name, frames, S):
    """Foot slide (stance feet against the ground) and the worst IK miss, in mm."""
    worst_miss, worst_slide = 0.0, 0.0
    for leg, s in rig.legs:
        prev = None
        for f, pose in frames:
            toe = rig.toe_now(pose["th"], pose["root"], leg, s)
            if name == "die" and f / FPS > 0.3:
                break
            if name == "run":
                St = S["run"]
                per = len(frames) - 1
                p = (f % per) / per
                q = (p - St["offsets"]["%s.%s" % (leg, s)]) % 1.0
                ground_v = St["sweep"] * rig.hip_h / (St["duty"] * per)        # m per frame, feet go +y
                planted = q < St["duty"] - 1e-6
                if planted and prev is not None and prev[1]:
                    slide = abs((toe[0] - prev[0][0]) - ground_v)
                    worst_slide = max(worst_slide, slide)
                prev = (toe, planted and q + 1.0 / per < St["duty"] + 1e-6)
            else:
                toe0 = rig.rest_toe(leg, s)[0]
                if name == "bite" and leg == "front":
                    continue
                worst_slide = max(worst_slide, _len(_sub(toe, toe0)))
    return "max stance-foot slide %.1f mm, worst IK miss %.1f mm" % (worst_slide * 1000, rig.miss * 1000)


# ------------------------------------------------------------------ preview

def contact_sheet(kind, ob, arm, acts, outdir, cols=8):
    """Renders `cols` frames per clip (side view, plus a 3/4 strip) and tiles them into one PNG per view."""
    import numpy as np
    os.makedirs(outdir, exist_ok=True)
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    sh = scn.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE" if any(m and m.use_nodes for m in ob.data.materials) else "MATERIAL"
    sh.show_xray = False
    sh.show_shadows = True
    if scn.world is None:
        scn.world = bpy.data.worlds.new("w")
    scn.world.color = (0.20, 0.22, 0.24)
    W, H = 420, 300
    scn.render.resolution_x, scn.render.resolution_y = W, H
    if not any(o.name.startswith("Plane") for o in scn.objects):
        bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
        g = bpy.context.active_object
        gm = bpy.data.materials.new("ground_a")
        gm.diffuse_color = (0.18, 0.2, 0.15, 1)
        g.data.materials.append(gm)
    for o in list(scn.objects):
        if o.name.startswith(("sticks",)):
            o.hide_render = True
    cam = scn.camera
    if cam is None:
        cd = bpy.data.cameras.new("cam_a")
        cd.type = "ORTHO"
        cam = bpy.data.objects.new("cam_a", cd)
        scn.collection.objects.link(cam)
        scn.camera = cam
    ad = arm.animation_data
    for tr in ad.nla_tracks:
        tr.mute = True
    outs = []
    tmp = os.path.join(outdir, "_f.png")
    for view, az, el, at in (("side", -90, 8, Vector((0.15, 0.15, 0.3))), ("34", -40, 30, Vector((0.15, 0.05, 0.25)))):
        sheet = np.zeros((H * len(acts), W * cols, 4), dtype=np.float32)
        a, e = math.radians(az), math.radians(el)
        dv = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = at + dv * 6
        cam.rotation_euler = (-dv).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = 2.3
        for r, act in enumerate(acts):
            ad.action = act
            if hasattr(ad, "action_slot") and len(getattr(act, "slots", [])):
                ad.action_slot = act.slots[0]
            f0, f1 = act.frame_range
            for c in range(cols):
                f = int(round(f0 + (f1 - f0) * c / (cols - 1 if act.name not in LOOPS else cols)))
                scn.frame_set(f)
                scn.render.filepath = tmp
                bpy.ops.render.render(write_still=True)
                img = bpy.data.images.load(tmp)
                px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)
                bpy.data.images.remove(img)
                rr = len(acts) - 1 - r
                sheet[rr * H:(rr + 1) * H, c * W:(c + 1) * W] = px
                sheet[rr * H:(rr + 1) * H, c * W:c * W + 2] = (0.05, 0.05, 0.05, 1)
            sheet[(len(acts) - 1 - r) * H:(len(acts) - 1 - r) * H + 2, :] = (0.05, 0.05, 0.05, 1)
        img = bpy.data.images.new("sheet_" + view, W * cols, H * len(acts), alpha=True)
        img.pixels = sheet.ravel().tolist()
        p = os.path.join(outdir, "%s_anims_%s.png" % (kind, view))
        img.filepath_raw = p
        img.file_format = "PNG"
        img.save()
        outs.append(p)
    os.remove(tmp)
    ad.action = None
    clear_pose(arm)
    return outs
