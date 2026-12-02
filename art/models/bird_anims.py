"""Animation clips for the bird skeleton (A2 crow): idle, fly, glide, peck, die, as procedural keyframes.

Built by bird.py (build_clips) after binding; exported in <kind>.glb as actions named exactly like CLIPS.
Clips (30 fps, every bone keyed in every clip, quaternions, sign-continuous):
  idle   3.0 s loop, on the ground, wings folded: breathing bow, jerky head turns + a curious tilt, two tail flicks,
         a double caw (beak opens, bows, tail fans, wings shrug). Feet planted (root + legs never move).
  fly    0.5 s loop, one wingbeat: body levelled, legs tucked back, a travelling wave down the wing (shoulder leads,
         tip lags), hand + primaries swept back and closed on the upstroke, fanned on the downstroke, body bobs.
         IN PLACE at standing height: the flying code lifts the node (altitude is the game's job).
  glide  2.4 s loop: wings out with a little dihedral, fingers spread, slow roll / yaw sway, tail fan steering.
  peck   0.7 s attack on the ground: rear back with wings half flared, bow + strike down-forward, beak snaps
         shut. HIT FRAME at 0.36 s. Feet planted.
  dive   0.8 s attack while AIRBORNE (MB8): flare and rear, wings fold back and the body drops into a stoop,
         jaw opens, strike at the bottom (HIT FRAME 0.4 s, beak snaps shut), then it hauls up with a big wingbeat.
         IN PLACE like fly (the game lifts / lowers the node); starts and ends close to fly's pose.
  die    1.4 s: jolt (wings thrown up), rolls over onto its back-side, wings crumple (the lower one under it, the
         upper flopped to the ground), legs curl; kept on the ground; hold the last frame.
Godot: glTF has no loop flag; CreatureRig sets loop_mode on idle / fly / glide.

How: body / neck / head / tail / leg bones get local Euler rotations (their local X is world X, + dips a forward-
pointing tip). Wing bones are posed by ORIENTATION TARGETS in the body frame (Solver): each arm bone gets
rest -> folded slerp, then sweep (about body up), elevation (about the body's long axis) and twist; each feather
group follows its arm bone when spread and takes its own folded target when folded, plus a fan angle. The right
wing is the mirror of the left (own params, so the death can be lopsided).
"""
import math
import os

import bpy
from mathutils import Euler, Matrix, Quaternion, Vector

FPS = 30
CLIPS = ("idle", "fly", "glide", "peck", "dive", "die")
LOOPS = ("idle", "fly", "glide")
ARM = ("wing_upper", "wing_fore", "wing_hand", "wing_tip")
GROUPS = {"sec_in": "wing_upper", "sec_out": "wing_fore", "pri_in": "wing_hand", "pri_out": "wing_tip"}
LEGS = ("thigh", "shin", "tarsus", "toe")
CENTRE = Vector((0.0, 0.0, 0.17))         # pivot for whole-body turns (body centre)

# left wing folded on the ground, body frame: (bone direction d, bone up n)
FOLD = {
    "wing_upper": ((0.32, 0.90, -0.28), (0.0, 0.25, 1.0)),
    "wing_fore": ((0.10, -0.97, 0.16), (0.0, 0.0, 1.0)),
    "wing_hand": ((0.08, 0.99, 0.03), (0.0, 0.0, 1.0)),
    "wing_tip": ((0.04, 1.0, -0.02), (0.0, 0.0, 1.0)),
    "sec_in": ((0.10, 1.0, -0.26), (1.0, 0.0, 0.35)),
    "sec_out": ((0.08, 1.0, -0.20), (1.0, 0.0, 0.40)),
    "pri_in": ((0.05, 1.0, -0.10), (0.7, 0.0, 1.0)),
    "pri_out": ((0.02, 1.0, -0.08), (0.6, 0.0, 1.0)),
}
LEG_TUCK = {"thigh": 70.0, "shin": 45.0, "tarsus": 75.0, "toe": 95.0}

STYLE = {
    "idle": {"length": 3.0},
    "fly": {"length": 0.5, "amp": (42, 46, 52, 56), "mid": (10, 8, 6, 6), "lag": (0.0, 0.35, 0.75, 1.05),
            "sweep": (0, 10, 28, 34), "pitch": 16.0, "bob": 0.012},
    "glide": {"length": 2.4, "elev": (7, 9, 13, 18), "roll": 7.0, "yaw": 4.0, "pitch": 15.0},
    "peck": {"length": 0.7, "hit": 0.36},
    "dive": {"length": 0.8, "hit": 0.4, "stoop": 58.0},
    "die": {"length": 1.4, "roll": 150.0},
}


# ------------------------------------------------------------------ small maths

def _d(a):
    return math.radians(a)


def _smooth(x, e0, e1):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def _keys(keys, t):
    """Piecewise smoothstep through [(t, v), ...]."""
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            u = (t - t0) / (t1 - t0)
            return v0 + (v1 - v0) * u * u * (3 - 2 * u)
    return keys[-1][1]


def _bump(t, c, w):
    x = abs(t - c) / w
    return 0.0 if x >= 1 else 0.5 + 0.5 * math.cos(math.pi * x)


def _frame(d, n):
    """3x3 with columns X = Y x Z, Y = d, Z = n (made orthogonal to d)."""
    y = Vector(d).normalized()
    z = Vector(n)
    z = (z - y * z.dot(y)).normalized()
    x = y.cross(z)
    return Matrix((x, y, z)).transposed()


def _mirror(M):
    s = Vector((-1, 1, 1))
    y = Vector([a * b for a, b in zip(M.col[1], s)])
    z = Vector([a * b for a, b in zip(M.col[2], s)])
    return Matrix((y.cross(z), y, z)).transposed()


def _slerp(a, b, u):
    if a.dot(b) < 0:
        b = -b
    return a.slerp(b, u)


# ------------------------------------------------------------------ solver

class Solver:
    def __init__(self, arm):
        bones = arm.data.bones
        self.par = {b.name: (b.parent.name if b.parent else None) for b in bones}
        self.order = []
        seen = set()
        while len(self.order) < len(bones):
            for b in bones:
                if b.name not in seen and (self.par[b.name] is None or self.par[b.name] in seen):
                    self.order.append(b.name)
                    seen.add(b.name)
        self.R = {b.name: b.matrix_local.copy() for b in bones}
        self.Ri = {n: m.inverted() for n, m in self.R.items()}
        self.R3 = {n: m.to_3x3() for n, m in self.R.items()}
        self.ln = {b.name: (b.tail_local - b.head_local).length for b in bones}
        self.fold = {k: _frame(*v) for k, v in FOLD.items()}

    def wing(self, W):
        """Left-wing body-frame targets {bone: 3x3} from params W (fold, e, s, tw, fan)."""
        u = W.get("fold", 0.0)
        e, s, tw = W.get("e", (0,) * 4), W.get("s", (0,) * 4), W.get("tw", (0,) * 4)
        T = {}
        for i, b in enumerate(ARM):
            q = _slerp(self.R3[b + ".L"].to_quaternion(), self.fold[b].to_quaternion(), u)
            M = q.to_matrix() @ Matrix.Rotation(_d(tw[i]), 3, "Y")
            M = Matrix.Rotation(_d(s[i]), 3, "Z") @ M
            M = Matrix.Rotation(_d(e[i]), 3, Vector((0, -1, 0))) @ M
            T[b] = M
        fan = W.get("fan", {})
        for g, a in GROUPS.items():
            follow = T[a] @ (self.R3[a + ".L"].inverted() @ self.R3[g + ".L"])
            q = _slerp(follow.to_quaternion(), self.fold[g].to_quaternion(), u)
            T[g] = Matrix.Rotation(-_d(fan.get(g, 0.0)), 3, T[a].col[2]) @ q.to_matrix()
        return T

    def solve(self, pose):
        Rw = pose.get("root_rot", Matrix.Identity(3))
        w = pose.get("root_loc", Vector())
        tgt = {}
        for side in ("L", "R"):
            if side in pose.get("wing", {}):
                for b, M in self.wing(pose["wing"][side]).items():
                    tgt["%s.%s" % (b, side)] = M if side == "L" else _mirror(M)
        rot = pose.get("rot", {})
        q, P = {}, {}
        for n in self.order:
            if n == "root":
                r3 = self.R3[n]
                qq = (r3.inverted() @ Rw @ r3).to_quaternion()
                loc = r3.inverted() @ w
                P[n] = self.R[n] @ Matrix.Translation(loc) @ qq.to_matrix().to_4x4()
                q[n] = (qq, loc)
                continue
            base = P[self.par[n]] @ self.Ri[self.par[n]] @ self.R[n]
            if n in tgt:
                Mb = P["chest"].to_3x3() @ self.R3["chest"].inverted()
                qq = (base.to_3x3().inverted() @ (Mb @ tgt[n])).to_quaternion()
            elif n in rot:
                qq = Euler([_d(a) for a in rot[n]], "XYZ").to_quaternion()
            else:
                qq = Quaternion()
            P[n] = base @ qq.to_matrix().to_4x4()
            q[n] = qq
        return q, P

    def tail_pt(self, P, n):
        return (P[n] @ Vector((0, self.ln[n], 0, 1))).xyz


def _sym(rot, name, xyz):
    x, y, z = xyz
    rot[name + ".L"] = (x, y, z)
    rot[name + ".R"] = (x, -y, -z)


def _root(pitch=0.0, roll=0.0, yaw=0.0, dz=0.0):
    Rw = Matrix.Rotation(_d(yaw), 3, "Z") @ Matrix.Rotation(_d(roll), 3, "Y") @ Matrix.Rotation(_d(pitch), 3, "X")
    return Rw, CENTRE - Rw @ CENTRE + Vector((0, 0, dz))


def _tuck(rot, k=1.0):
    for b in LEGS:
        _sym(rot, b, (LEG_TUCK[b] * k, 0, 0))


# ------------------------------------------------------------------ clips

def idle_pose(S, t):
    caw = _bump(t, 1.78, 0.34)
    rot = {
        "hips": (2.0 * math.sin(2 * math.pi * t / 1.5) + 9 * caw, 0, 0),
        "chest": (1.5 * math.sin(2 * math.pi * t / 1.5 + 0.6) + 3 * caw, 0, 0),
        "neck": (8 * caw, 0, _keys([(0, 0), (0.35, 0), (0.45, 32), (0.95, 32), (1.05, -26), (1.42, -26), (1.52, 0),
                                    (2.3, 0), (2.4, -20), (2.75, -20), (2.85, 0), (3.0, 0)], t)),
        "head": (-10 * caw, _keys([(0, 0), (0.45, 0), (0.55, 16), (0.95, 16), (1.05, 0), (3.0, 0)], t), 0),
        "jaw": (28 * (_bump(t, 1.66, 0.09) + _bump(t, 1.9, 0.09)), 0, 0),
        "tail_1": (18 * _bump(t, 0.7, 0.09) + 14 * _bump(t, 2.55, 0.09) + 10 * caw, 0, 0),
        "tail_2": (4 * caw, 0, 0),
    }
    _sym(rot, "tail_fan", (0, 0, -14 * caw))
    W = {"fold": 1.0 - 0.12 * caw, "e": (6 * caw, 4 * caw, 0, 0)}
    return {"rot": rot, "wing": {"L": W, "R": W}}


def fly_pose(S, p):
    St = S["fly"]
    ph = 2 * math.pi * p
    up = max(0.0, -math.sin(ph))
    dn = max(0.0, math.sin(ph))
    e = tuple(St["mid"][i] + St["amp"][i] * math.cos(ph - St["lag"][i]) for i in range(4))
    s = (-6 * math.sin(ph),) + tuple(St["sweep"][i] * up for i in range(1, 4))
    tw = (6 * math.sin(ph), 4 * math.sin(ph - 0.3), 9 * math.sin(ph - 0.6), 9 * math.sin(ph - 0.8))
    W = {"fold": 0.18 * up, "e": e, "s": s, "tw": tw,
         "fan": {"pri_out": 8 * dn - 12 * up, "pri_in": 3 * dn - 6 * up}}
    rot = {"neck": (-St["pitch"] * 0.6 - 3 * math.sin(ph), 0, 0), "head": (-4 + 2 * math.sin(ph), 0, 0),
           "tail_1": (-4 + 5 * math.sin(ph + 1.0), 0, 0)}
    _sym(rot, "tail_fan", (0, 0, -6))
    _tuck(rot)
    Rw, loc = _root(St["pitch"] + 3 * math.sin(ph), dz=-St["bob"] * math.cos(ph))
    return {"rot": rot, "wing": {"L": W, "R": W}, "root_rot": Rw, "root_loc": loc}


def glide_pose(S, t):
    St = S["glide"]
    a = 2 * math.pi * t / St["length"]
    roll = St["roll"] * math.sin(a)
    yaw = St["yaw"] * math.sin(a + 1.0)
    wav = 3 * math.sin(2 * a)
    rot = {"neck": (-St["pitch"] * 0.6, -0.7 * roll, -0.5 * yaw), "head": (-3, -0.3 * roll, 0),
           "tail_1": (2 + 3 * math.sin(2 * a + 0.5), 0, -1.5 * yaw)}
    _sym(rot, "tail_fan", (0, 0, -14))
    _tuck(rot)
    out = {}
    for side, sg in (("L", 1), ("R", -1)):
        e = tuple(x + wav + 2 * sg * math.sin(a) for x in St["elev"])
        out[side] = {"fold": 0.0, "e": e, "s": (0, 2, 4, 6), "tw": (3, 3, 4, 4),
                     "fan": {"pri_out": 10, "pri_in": 4}}
    Rw, loc = _root(St["pitch"] + 1.5 * math.sin(2 * a), roll, yaw, dz=0.006 * math.sin(2 * a))
    return {"rot": rot, "wing": out, "root_rot": Rw, "root_loc": loc}


def peck_pose(S, t):
    rot = {
        "hips": (_keys([(0, 0), (0.2, -8), (0.32, 20), (0.44, 20), (0.7, 0)], t), 0, 0),
        "chest": (_keys([(0, 0), (0.2, -4), (0.32, 8), (0.45, 8), (0.7, 0)], t), 0, 0),
        "neck": (_keys([(0, 0), (0.2, -24), (0.33, 28), (0.43, 28), (0.7, 0)], t), 0, 0),
        "head": (_keys([(0, 0), (0.2, -8), (0.33, 14), (0.45, 12), (0.7, 0)], t), 0, 0),
        "jaw": (_keys([(0, 0), (0.12, 10), (0.29, 32), (0.36, 0), (0.46, 6), (0.6, 0)], t), 0, 0),
        "tail_1": (_keys([(0, 0), (0.2, -6), (0.33, 22), (0.46, 18), (0.7, 0)], t), 0, 0),
    }
    _sym(rot, "tail_fan", (0, 0, -_keys([(0, 0), (0.25, 14), (0.5, 14), (0.7, 0)], t)))
    fl = _keys([(0, 1), (0.18, 0.45), (0.36, 0.4), (0.55, 0.75), (0.7, 1)], t)
    eu = _keys([(0, 0), (0.18, 30), (0.36, 20), (0.7, 0)], t)
    W = {"fold": fl, "e": (eu, eu * 1.1, eu * 1.2, eu * 1.3), "fan": {"pri_out": 6 * (1 - fl)}}
    return {"rot": rot, "wing": {"L": W, "R": W}}


def dive_pose(S, t):
    """The stoop attack: rear (0-0.18), fold + drop (0.18-0.4), strike (0.4), haul up (0.4-0.8)."""
    St = S["dive"]
    fly_pitch = S["fly"]["pitch"]
    pitch = _keys([(0, fly_pitch), (0.16, fly_pitch - 18), (0.4, St["stoop"]), (0.5, St["stoop"] - 12),
                   (0.68, -14), (0.8, fly_pitch)], t)
    fold = _keys([(0, 0.1), (0.06, 0.0), (0.34, 0.85), (0.44, 0.9), (0.6, 0.45), (0.74, 0.0), (0.8, 0.1)], t)
    beat = _bump(t, 0.62, 0.14)
    rot = {
        "neck": (_keys([(0, -fly_pitch * 0.6), (0.16, -4), (0.3, 30), (0.4, 40), (0.52, 10), (0.8, -fly_pitch * 0.6)], t), 0, 0),
        "head": (_keys([(0, -4), (0.16, -10), (0.34, 18), (0.42, 14), (0.55, -8), (0.8, -4)], t), 0, 0),
        "jaw": (_keys([(0, 0), (0.2, 6), (0.34, 34), (0.4, 0), (0.5, 8), (0.62, 0)], t), 0, 0),
        "tail_1": (_keys([(0, -4), (0.16, 14), (0.4, 24), (0.62, -12), (0.8, -4)], t), 0, 0),
    }
    _sym(rot, "tail_fan", (0, 0, -_keys([(0, 6), (0.2, 14), (0.4, 4), (0.62, 16), (0.8, 6)], t)))
    _tuck(rot, _keys([(0, 1.0), (0.3, 0.35), (0.42, 0.0), (0.55, 0.8), (0.8, 1.0)], t))      # legs reach for the strike
    amp = 1.0 + 0.2 * beat
    e = tuple(S["fly"]["mid"][i] + amp * S["fly"]["amp"][i] * math.cos(2 * math.pi * t / 0.5 - S["fly"]["lag"][i])
              for i in range(4))
    W = {"fold": fold, "e": tuple(x * (1.0 - fold) for x in e), "s": (0, 10, 28, 34),
         "fan": {"pri_out": 10 * (1 - fold), "pri_in": 4 * (1 - fold)}}
    Rw, loc = _root(pitch, dz=-0.03 * _bump(t, 0.4, 0.12))
    return {"rot": rot, "wing": {"L": W, "R": W}, "root_rot": Rw, "root_loc": loc}


def die_pose(S, t):
    St = S["die"]
    jolt = _bump(t, 0.14, 0.2)
    fall = _smooth(t, 0.18, 0.8)
    settle = _smooth(t, 0.7, 1.15)
    rot = {
        "neck": (-25 * jolt + 45 * fall, 0, 25 * settle), "head": (25 * fall, 0, 12 * settle),
        "jaw": (18 * fall, 0, 0), "hips": (6 * fall, 0, 0),
        "tail_1": (15 * jolt - 10 * fall, 0, 0),
    }
    _sym(rot, "tail_fan", (0, 0, -12 * fall))
    for b, a in zip(LEGS, (-45, 35, -45, 95)):
        _sym(rot, b, (a * _smooth(t, 0.2, 0.9) + 25 * jolt * (b == "thigh"), 0, 0))
    # it rolls over onto its back-side (roll ~150): the left wing ends under it, the right one flops to the ground
    lo = {"fold": 1 - 0.7 * jolt - 0.3 * fall, "e": tuple((35 * jolt - 25 * fall) * k for k in (1, 1, 1.1, 1.2)),
          "tw": (0, 8 * fall, 15 * fall, 20 * fall), "fan": {"pri_out": 8 * fall}}
    up = {"fold": 1 - 0.7 * jolt - 0.45 * fall, "e": tuple((35 * jolt + 22 * fall) * k for k in (1, 1.1, 1.2, 1.3)),
          "tw": (0, -10 * fall, -18 * fall, -22 * fall), "fan": {"pri_out": 12 * fall, "pri_in": 4 * fall}}
    Rw, loc = _root(8 * fall, St["roll"] * fall)
    return {"rot": rot, "wing": {"L": lo, "R": up}, "root_rot": Rw, "root_loc": loc}


def _frames(name, S):
    n = round(S[name]["length"] * FPS)
    if name == "idle":
        return [(f, idle_pose(S, (f % n) / FPS)) for f in range(n + 1)]
    if name == "fly":
        return [(f, fly_pose(S, (f % n) / n)) for f in range(n + 1)]
    if name == "glide":
        return [(f, glide_pose(S, (f % n) / FPS)) for f in range(n + 1)]
    if name == "peck":
        return [(f, peck_pose(S, f / FPS)) for f in range(n + 1)]
    if name == "dive":
        return [(f, dive_pose(S, f / FPS)) for f in range(n + 1)]
    return [(f, die_pose(S, f / FPS)) for f in range(n + 1)]


# ------------------------------------------------------------------ Blender side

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


def _foot_mask(ob):
    import numpy as np
    names = {g.index: g.name for g in ob.vertex_groups}
    m = np.zeros(len(ob.data.vertices), dtype=bool)
    for v in ob.data.vertices:
        m[v.index] = sum(g.weight for g in v.groups if names[g.group].startswith("toe.")) > 0.5
    return m


def _apply(arm, q, prev, lift=0.0):
    pb = arm.pose.bones
    for n, v in q.items():
        b = pb[n]
        b.rotation_mode = "QUATERNION"
        if n == "root":
            qq, loc = v
            b.location = loc + (b.bone.matrix_local.to_3x3().inverted() @ Vector((0, 0, lift)))
        else:
            qq = v
        qq = qq.copy()
        if n in prev and prev[n].dot(qq) < 0:
            qq.negate()
        prev[n] = qq
        b.rotation_quaternion = qq


def _key(arm, f):
    for b in arm.pose.bones:
        b.keyframe_insert("rotation_quaternion", frame=f)
    arm.pose.bones["root"].keyframe_insert("location", frame=f)


def clear_pose(arm):
    if arm.animation_data:
        arm.animation_data.action = None
    for b in arm.pose.bones:
        b.rotation_mode = "QUATERNION"
        b.rotation_quaternion = (1, 0, 0, 0)
        b.location = (0, 0, 0)


def build_clips(arm, ob, R, over=None):
    """Bake every clip into an action on `arm` (stashed on muted NLA tracks for the glTF exporter)."""
    import copy
    from quadruped_anims import _fcurves
    S = copy.deepcopy(STYLE)
    for k, v in (over or {}).items():
        S[k].update(v)
    sol = Solver(arm)
    bpy.context.scene.render.fps = FPS
    ad = arm.animation_data or arm.animation_data_create()
    feet = _foot_mask(ob)
    acts = []
    for name in CLIPS:
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        ad.action = act
        frames = _frames(name, S)
        prev = {}
        lift_prev = 0.0
        stats = {"jump": (0.0, ""), "foot": 0.0, "floor": 1.0, "feet_z": 0.0}
        rest_toes = None
        last = {}
        for f, pose in frames:
            q, P = sol.solve(pose)
            _apply(arm, q, prev)
            lift = 0.0
            if name == "die":
                lift = max(0.0, -_min_z(ob) + 0.003, lift_prev - 0.02)
                lift_prev = lift
                _apply(arm, q, prev, lift)
            _key(arm, f)
            # checks: biggest per-frame bone turn, planted feet, ground
            for n, qq in prev.items():
                if n in last:
                    a = math.degrees(last[n].rotation_difference(qq).angle)
                    if a > stats["jump"][0]:
                        stats["jump"] = (a, n)
            last = {n: qq.copy() for n, qq in prev.items()}
            toes = [sol.tail_pt(P, "toe." + s) for s in ("L", "R")] + [P["toe." + s].translation for s in ("L", "R")]
            if rest_toes is None:
                rest_toes = toes
            if name in ("idle", "peck"):
                stats["foot"] = max(stats["foot"], max((a - b).length for a, b in zip(toes, rest_toes)))
                stats["feet_z"] = max(stats["feet_z"], abs(_min_z(ob, feet)))
            if name in ("idle", "peck", "die"):
                stats["floor"] = min(stats["floor"], _min_z(ob))
        for fc in _fcurves(act):
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
        flag = "  <-- FLIP?" if stats["jump"][0] > 35 else ""
        print("[bird_anims] %s: %d frames, max bone turn/frame %.1f deg (%s)%s, foot slide %.1f mm, "
              "feet z %.1f mm, lowest point %.1f mm" % (name, len(frames), stats["jump"][0], stats["jump"][1], flag,
                                                         stats["foot"] * 1000, stats["feet_z"] * 1000,
                                                         stats["floor"] * 1000 if stats["floor"] < 1 else 0))
        acts.append(act)
        ad.action = None
        tr = ad.nla_tracks.new()
        tr.name = name
        st = tr.strips.new(name, 0, act)
        st.name = name
        tr.mute = True
    clear_pose(arm)
    return acts


# ------------------------------------------------------------------ preview

def contact_sheet(kind, ob, arm, acts, outdir, cols=8):
    """`cols` frames per clip, one row per clip, one PNG per view (side, top, 3/4)."""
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
    W, H = 360, 270
    scn.render.resolution_x, scn.render.resolution_y = W, H
    if not any(o.name.startswith("Plane") for o in scn.objects):
        bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
        g = bpy.context.active_object
        gm = bpy.data.materials.new("ground_a")
        gm.diffuse_color = (0.18, 0.2, 0.15, 1)
        g.data.materials.append(gm)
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
    at = Vector((0, 0.03, 0.2))
    for view, az, el, sc in (("side", -90, 6, 0.95), ("top", 0, 89, 1.25), ("34", -40, 30, 1.2)):
        sheet = np.zeros((H * len(acts), W * cols, 4), dtype=np.float32)
        a, e = math.radians(az), math.radians(el)
        dv = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = at + dv * 6
        cam.rotation_euler = (-dv).to_track_quat("-Z", "Y").to_euler()
        cam.data.ortho_scale = sc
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
