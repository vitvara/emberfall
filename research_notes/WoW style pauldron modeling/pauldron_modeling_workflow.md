# Stylized (WoW-like, low-poly, hand-painted) pauldron modeling workflow in Blender, built from Python (bpy/bmesh)

Scope note for the report writer: few public sources cover this exact topic. I found no tutorial, breakdown or open-source script that builds a stylized pauldron step by step, and no source gives numbers for how oversized WoW pauldrons are. The sourced material is:
(a) the Blender manual and API for every operator and modifier the build needs (fetched directly; "latest" manual = Blender 5.3 at fetch time, 2026-11-30);
(b) forum and artist interviews on blocking out pauldrons and on Blizzard-style readability and exaggeration;
(c) UV and trim practice from adjacent fields (trim sheets, vehicle bevel UVs).
Anything marked **[Inference]** or **[Opinion]** is my synthesis and has no direct source. Polycount and docs.blender.org refused WebFetch (HTTP 403 / Cloudflare). I fetched the Blender pages with curl. A few Polycount claims below come only from search-result snippets and are labelled that way.

**Reference screenshot read-out [Inference, measured on the supplied image, not a source].** The image is a WoW plate set: dark-red/white chest, horned helm. The clearly visible pauldron (screen right) is about 315 px wide against a helm about 170 px wide, so roughly 1.8x the head's width. It is about 280 px tall against a helm about 215 px tall, so roughly 1.3x. Its copper flange rises above the character's eye line.

The dome is near-black steel with lighter grey *painted* lines that suggest overlapping segments. Its silhouette stays smooth; the lines are not modelled.

The copper/red-brown rim is a **flat, wide band** (roughly 10–15% of the pauldron's width). Its top edge carries a painted pale highlight. On the neck side the band turns up into a near-vertical collar plate beside the helm. It runs down the front edge with a squared, stepped corner at the bottom. The far pauldron (screen left) shows the same construction from the inside: a dark plate edged with copper.

---

## 1. Blocking out a pauldron: start primitive, proportions, tilt, lames, collar, spikes

### Takeaway
Practitioners block pauldrons out either from a low-poly patch conformed to the shoulder, or from a "machine" primitive (a sphere or dome) placed over the shoulder and cut. The second suits a big, smooth plate dome like the reference. Blizzard-school artists put readability first: scale and proportion, silhouette, exaggeration. They push proportions further than feels natural and fold small details into fewer, bigger ones. No source gives a numeric oversize ratio.

### Cited Findings
- Definitions matter for the silhouette. "Spaulders" "sort of just sit on the top side of the shoulder". Bigger pauldrons "cover the shoulder, a small top portion of the back and chest". The original poster describes pauldrons that "seem to sit at a 90 degree angle and cover a portion of the top of the shoulder and deltoid" — [ZBrushCentral: How do YOU sculpt shoulder pauldrons for video games?](https://www.zbrushcentral.com/t/how-do-you-sculpt-shoulder-pauldrons-for-video-games/214271)
- The blockout advice in that thread starts with quick geometry that roughly conforms to the shoulder (mesh extract). "The key is to keep it as low poly as possible, so you can pull the points out to conform to the shape". With a low enough count, you can "extrude sections of trim or raised edges" — [ZBrushCentral thread, reply by Spyndel](https://www.zbrushcentral.com/t/how-do-you-sculpt-shoulder-pauldrons-for-video-games/214271)
- For "machine perfect" shapes, the same reply says: "position the sphere over the shoulder and use live boolean to find the shape you need with cutouts". A "40k space marine pauldron would also be a simple machine shape that you would create individually, and then position over the shoulder" — [ZBrushCentral thread](https://www.zbrushcentral.com/t/how-do-you-sculpt-shoulder-pauldrons-for-video-games/214271)
- Animation and attachment are an open problem even for practitioners. The thread's OP asks whether pauldrons attach "to the clavicle or ... to the humerus" and how they avoid clipping, and gets no definitive answer — [ZBrushCentral thread](https://www.zbrushcentral.com/t/how-do-you-sculpt-shoulder-pauldrons-for-video-games/214271)
- A fantasy-armour artist (Francis Jones) starts from "primitives and or box modeling techniques ... adding edge loops and then shaping the box". He built the cuirass by duplicating the chest and back faces of a base body and cleaning them up — [Sketchfab Art Spotlight: Fantasy Cuirass and Pauldron](https://sketchfab.com/blogs/community/art-spotlight-fantasy-cuirass-and-pauldron/)
- The Giantstalker (WoW Classic remake) artist started the outfit "with a simple low poly blockout in Maya" and prefers "to explore shapes and flesh out designs in 3D". He redesigned the chest piece as "a functional harness for the attachment of the pauldrons" — [80.lv: Making an Armored Orc from World of Warcraft](https://80.lv/articles/making-an-armored-orc-from-world-of-warcraft-with-zbrush-substance/) (fetched via WebFetch summary)
- The same artist calls the "oversized pauldrons" the thing that "really sold this armour as something truly epic". He says those "oversized pauldrons were a tricky one to get right". A commenter notes he "managed to make the exaggeratedly large pauldrons look like they belong in a serious armor set" — [ZBrushCentral: Giantstalker](https://www.zbrushcentral.com/t/giantstalker/417286)
- Matt McDaid (Diablo 3: RoS, WoW expansions) names "Readability" as the single key element, with sub-elements "Scale & proportions", "Silhouette" and "Exaggeration". He tries to "consolidate high frequency details into low frequency details" so the asset doesn't look busy. His texture example: paint "2 larger, chunkier" nails instead of 4 small ones — [80.lv: Matt McDaid – Mastering the Stylized Art](https://80.lv/articles/matt-mcdaid-mastering-the-stylized-art/)
- Tim Moreels (Blizzard-style character artist): "the main feedback I would get from anyone was to push the proportions more". "The proportions ... will make or break your character, so spend some time to make sure they are right in the beginning". It is "great to be able to exaggerate features ... even props" — [80.lv: Tim Moreels – Capturing the Blizzard Spirit](https://80.lv/articles/tim-moreels-capturing-the-blizzard-spirit)
- Blizzard senior art director Sam Didier "encouraged ... [artists] to further exaggerate characters' attributes, leading to the distinctive 'silhouette' effect that allows players to identify any character at a distant glance" — [PC Gamer: How Torbjörn became the art inspiration for all of Overwatch](https://pcgamer.com/how-torbjrn-became-the-art-inspiration-for-all-of-overwatch)

### Inferences
- **[Inference] Best primitive for this reference: a dome cap built from a parametric surface.** Use an ellipsoid or superellipsoid cap cut by a plane, made in its own local frame and then placed over the shoulder. This is the "machine shape made individually, then positioned" route from the ZBrushCentral thread. A body-conformed patch suits soft spaulders, but the reference is a rigid, smooth plate that does not hug the deltoid.
  - A **UV-sphere section or lathe (spin)** gives rings parallel to the cut, so the boundary is one clean loop to extrude into the flange.
  - A **quad sphere / cube-sphere** avoids pole pinching, but its boundary loop after a plane cut is irregular.
  - A **cylinder** is right for the collar plate and for straight lames, not for the dome.
- **[Inference] Suggested proportions (opinion, from the reference read-out and the "push it further" advice; no numeric source exists):**
  - Dome footprint about 1.6–2.0x the head width along the arm axis.
  - Dome height (crown above the shoulder top) about 0.5–0.7x the head height.
  - The rim's outer edge sits well clear of the deltoid, about 15–25% of the dome radius of air on the outside, so the arm can swing under it.
  - The collar plate rises to about eye or ear height.
- **[Opinion] Tilt and orientation (no source).** Point the dome's axis outward and up, roughly 25–40° from vertical toward the arm. Roll it slightly forward (about 10°) so the front edge dips over the chest and the back edge over the scapula. The forum OP's "90 degree angle" description is the extreme version of this.
  - The project already rigs hard pieces to follow one bone. Pick the upper-arm bone for caps that must cover a raised arm, or the clavicle/shoulder for collar plates that must stay beside the head.
- **[Inference] Lames.** The reference paints its segment lines rather than modelling them, which follows the "consolidate high-frequency detail" advice and keeps the silhouette smooth. When you do model lames:
  - Make 1–3 bands below the dome, each a strip from a lathe or spin, offset outward along the normal by more than the plate thickness so they read as overlapping.
  - Rotate each band a few degrees about the arm axis and give each its own copper edge.
- **[Inference] Collar / neck guard.** Build it as a separate curved plate (a 2–3 × 6–8 quad strip), solidified and rimmed like the dome. It stands near-vertical along the neck side of the rim and curves slightly outward at the top (matching the reference's turned-up copper band).
- **[Inference] Spikes.** Each spike is a 4–6-sided cone along the local surface normal (`bmesh.ops.create_cone` with `radius2=0`). Use 1–3 large spikes, not many small ones, per the "fewer, chunkier" principle.

### Gaps
- I found no source that gives a numeric oversize ratio for WoW pauldrons, or tilt angles. All numbers above are my estimates.
- I found no written or transcribed stylized-pauldron YouTube tutorial. Searches turned up only general sword and shield courses and paid asset packs.
- How WoW itself rigs pauldrons (attachment points vs skinned) was not confirmed by any primary source here.

---

## 2. Thick rims and flanges, bevels, and hard vs smooth shading

### Takeaway
The rim is best built as geometry you control directly. Extrude the dome's open boundary loop outward into a flat band, then give the whole piece thickness with Solidify or `bmesh.ops.solidify`. Bevel only the rim's outer edges (1–2 segments) with Harden Normals or a Weighted Normal pass so the faces stay flat and still read chunky. Since Blender 4.1, smoothing is controlled by the `sharp_edge`/`sharp_face` attributes and a "Smooth by Angle" modifier; Auto Smooth and `use_auto_smooth` no longer exist.

### Cited Findings
**Solidify modifier (Blender manual, latest):**
- Simple mode "simply extrudes the geometry". Complex mode "can handle every geometric situation to guarantee a manifold output". The manual recommends Simple unless the special cases occur, because Complex is "much slower" — [Blender Manual: Solidify Modifier](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)
- Complex-mode **Boundary** has three options:
  - "None"
  - "Round: Adjusts the boundary for an opening to face inwards (like a hole in an egg)"
  - "Flat: Adjusts the boundary of a planar opening to be a flat (like a cut sphere)"
  The last one describes exactly a dome cut by a plane — [Blender Manual: Solidify](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)
- **Offset** runs from -1 to 1 and is measured along the face normals. 0 centres the shell on the original surface. **Even Thickness** and **High Quality Normals** "maintain thickness by adjusting for sharp corners". **Rim Fill** "creates edge loops and faces between the inner and outer surfaces". **Only Rim** leaves only the rim — [Blender Manual: Solidify](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)
- **Material Offset** and **Rim** material give the new shell faces and the rim faces different material slots. Edge-data options set creases and "Bevel Convex" (a bevel weight on outside edges). Output **Shell / Rim vertex groups** let later modifiers target only the shell or only the rim — [Blender Manual: Solidify](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)
- Gotchas:
  - "The modifier thickness is calculated using local vertex coordinates. If the object has a non-uniform scale, the thickness will vary". The fix is to apply or clear the scale.
  - "Solidify thickness is an approximation ... not guaranteed"; the best option is "complex mode with constraints thickness mode".
  - "Clamp" (0–2) limits offsets to avoid self-intersection.
  — [Blender Manual: Solidify](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)

**Bevel modifier (Blender manual, latest):**
- Width types are Offset, Width, Depth, Percent and Absolute. **Segments** is "the number of edge loops added along the bevel's face". **Limit Method** is one of:
  - None
  - Angle: "bevel only the sharp edges of an object without affecting its smooth surfaces"
  - Weight: uses the `bevel_weight_edge` attribute by default, "any attribute ... can be chosen"
  - Vertex Group
  — [Blender Manual: Bevel Modifier](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/bevel.html)
- **Profile**: "Superellipse ... from concave to convex. It has no effect if Segments is less than 2". A Custom Profile widget is also available — [Blender Manual: Bevel](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/bevel.html)
- **Harden Normals**: "the per-vertex face normals of the bevel faces are adjusted to match the surrounding faces ... This will keep the surrounding faces flat ... with the bevel faces shading smoothly into them." It needs a custom split normals attribute; "a custom_normal attribute will be created if one does not already exist" — [Blender Manual: Bevel](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/bevel.html)
- **Face Strength** (New/Affected/All) marks bevel faces Medium/Weak and neighbours Strong "in conjunction with a following Weighted Normals modifier (with the Face Influence option checked)". **Clamp Overlap** "limits the width of each beveled edge so that edges cannot cause overlapping intersections". Mark Seam/Sharp propagates seams and sharp edges across bevels. **Material Index** sets the bevel faces' material slot — [Blender Manual: Bevel](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/bevel.html)

**Weighted Normal modifier:**
- Its weighting modes are Face Area, Corner Angle and Face Area and Angle. "A larger area means that the normal from that face will get a higher weight", which makes big flat faces stay flat. **Weight** 50 = uniform; above 50 adds "contrast". **Keep Sharp** preserves sharp edges. **Face Influence** uses the weak/medium/strong face strengths set by the Bevel modifier — [Blender Manual: Weighted Normal Modifier](https://docs.blender.org/manual/en/latest/modeling/modifiers/normals/weighted_normal.html)

**Shading changes from Blender 4.1:**
- "Auto Smooth" was replaced by a modifier node-group asset. `use_auto_smooth` and `auto_smooth_angle` were removed from Python. The `sharp_edge` attribute now controls smoothing. The `object.shade_smooth_by_angle` operator still exists but only sets sharpness on the mesh's current state, so it must be re-run after edits — [Blender PR #108014: Replace auto smooth with node group](https://projects.blender.org/blender/blender/pulls/108014); [Blender 4.1 release notes: Modeling](https://developer.blender.org/docs/release_notes/4.1/modeling/) (both via search summary; WebFetch was refused)
- The Smooth By Angle modifier "is a geometry nodes asset ... included in the bundled 'Essentials' asset library". Its options are **Angle** ("Maximum angle between face normals that will be considered as smooth") and **Ignore Sharpness** — [Blender Manual: Smooth By Angle Modifier](https://docs.blender.org/manual/en/latest/modeling/modifiers/normals/smooth_by_angle.html)
- Headless-friendly mesh API (current docs):
  - `Mesh.set_sharp_from_angle(angle=π)` "Reset and fill the 'sharp_edge' attribute based on the angle of faces neighboring manifold edges"
  - `Mesh.shade_smooth()` removes the `sharp_face` attribute; `Mesh.shade_flat()` sets it on every face
  - `Mesh.normals_split_custom_set(normals)` and `normals_split_custom_set_from_vertices` define custom normals directly
  — [Blender Python API: bpy.types.Mesh](https://docs.blender.org/api/current/bpy.types.Mesh.html)

**bmesh equivalents (current API docs):**
- `bmesh.ops.extrude_edge_only(bm, edges=...)` extrudes only edges; the new geometry is returned in `ret["geom"]`. The docs' own example filters the new boundary with `isinstance(ele, BMEdge) and ele.is_boundary`, then moves it with `bmesh.ops.translate` — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bmesh.ops.inset_region(bm, faces, thickness, depth, use_even_offset, use_boundary, use_outset, ...)` "Inset or outset face regions". `use_outset=True` grows a region outward — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bmesh.ops.solidify(bm, geom, thickness)` "Turns a mesh into a shell with thickness" and returns the new shell geometry — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bmesh.ops.bevel(bm, geom, offset, offset_type, profile_type='SUPERELLIPSE', segments, profile (0→1, .5 = round), affect='EDGES', clamp_overlap, material, loop_slide, mark_seam, mark_sharp, harden_normals, face_strength_mode, miter_outer, miter_inner, ...)` — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)

### Inferences
- **[Inference] Rim recipe for the reference's flat copper flange.** This keeps it low-poly and chunky.
  1. Take the dome's open boundary loop, which is planar if the dome was cut by a plane.
  2. `extrude_edge_only` it, then move each new vertex outward *in the cut plane*: v += W · normalize((v − c) projected into the plane). W is about 0.10–0.15 × the dome radius.
  3. Optionally drop the new ring a little along −axis so the flange flares down.
  4. Extrude once more and offset again by a small amount if you want a raised lip.
  5. Give the whole piece thickness with Solidify (`offset=-1`, so the outside silhouette stays put). Set `use_rim=True`, `use_even_offset=True`, `material_offset_rim` pointing at the copper slot, and use the rim vertex group for the later bevel.
  6. The flange thickness (about 3–6% of the dome radius) should be visibly *more* than the dome shell. Real armour is thin; stylized armour reads as slabs.
- **[Inference] Bevel the rim's outer edges only.** Use `limit_method='WEIGHT'` with `bevel_weight_edge` set on those edges, or `'ANGLE'` at about 30–40°. Use 1 segment, or 2 with profile 0.5–0.7, plus `harden_normals=True` and `use_clamp_overlap=True`. One segment plus hardened normals is the classic low-poly "chamfer" look. It catches a painted highlight line, like the pale top edge on the reference's copper band, for very few triangles.
- **[Inference] Shading strategy for a low-poly dome.** Keep the dome smooth-shaded. Mark the dome↔flange crease and the flange's outer edges sharp with `Mesh.set_sharp_from_angle(radians(35))`, or set `sharp_edge` explicitly per edge. Then add a Weighted Normal pass (Face Area, Keep Sharp, Face Influence when Bevel set face strength) so the wide flat flange faces stay flat. Apply all modifiers before export. glTF carries the resulting split and custom normals as per-vertex normals with duplicated vertices.
- **[Inference] Pitfall for scripted pipelines.** Build at final size, or apply scale before Solidify. A non-uniformly scaled ellipsoid with an unapplied object scale gives uneven thickness, per the manual's warning.
- **[Inference] Two rim build options.** For a separate copper rim, sweep a rectangular cross-section along the boundary loop instead of extruding (the project's existing `_tube` helper does this kind of sweep). This lets the rim have its own UV strip and material without splitting the dome. Its weakness is a visible seam where the rim tube meets the dome. The extrude route gives one connected, manifold piece.

### Gaps
- I could not fetch the 4.1 release-notes page body directly. The 4.1 change details come from search-result summaries of the release notes and PR #108014. The Mesh API functions were confirmed in the current API docs.
- I found no primary source stating which bevel segment counts WoW's own art team used. The segment and profile values above are opinion.

---

## 3. Procedural and scripted approaches (bmesh recipes, superellipsoids, modifiers from Python, geometry nodes, existing generators)

### Takeaway
Everything the pauldron needs exists as documented bmesh operators or modifiers that work headless (`blender -b --python`):

- **primitives:** `create_uvsphere`, `create_cone`, `spin`
- **cutting:** `bisect_plane`
- **rim and thickness:** `extrude_edge_only`, `inset_region`, `solidify`, `bevel`
- **cleanup:** `recalc_face_normals`, `relax_edge_loops`, `planar_faces`
- **modifier bake:** `bpy.data.meshes.new_from_object(evaluated_obj)`

A superellipsoid is a one-line formula that turns the dome from "ball" into "boxy plate" with one exponent. I found no open-source Blender script or add-on that generates pauldrons.

### Cited Findings
- `bmesh.ops.bisect_plane(bm, geom, dist, plane_co, plane_no, use_snap_center, clear_outer, clear_inner)` "Bisects the mesh by a plane". `clear_outer` removes geometry on the positive side and `clear_inner` on the negative side. It returns `geom_cut`, the new geometry lying on the plane, which is the future rim loop — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bmesh.ops.create_uvsphere(bm, u_segments, v_segments, radius, matrix, calc_uvs)` and `create_icosphere(...)`. `create_cone(bm, cap_ends, cap_tris, segments, radius1, radius2, depth, matrix, calc_uvs)` — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bmesh.ops.spin(bm, geom, cent, axis, dvec, angle, space, steps, use_merge, use_normal_flip, use_duplicate)` "Extrude or duplicate geometry a number of times, rotating ... after each step". `use_merge` merges first and last "when the angle is a full revolution". This is a lathe for a dome profile — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- `bridge_loops`, `grid_fill` ("Create faces defined by 2 disconnected edge loops"), `edgeloop_fill`, `holes_fill`, and `offset_edgeloops` ("Creates edge loops based on simple edge-outset method") — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html)
- Cleanup operators — [Blender API: bmesh.ops](https://docs.blender.org/api/current/bmesh.ops.html):
  - `recalc_face_normals` "Computes an 'outside' normal for the specified input faces"
  - `relax_edge_loops(geom, interpolation='CUBIC', iterations, even_spacing)` "Relax the loop, so it is smoother"
  - `planar_faces(faces, iterations, factor)` "Iteratively flatten faces", useful for flat flange quads
  - `smooth_vert` / `smooth_laplacian_vert`
  - `subdivide_edges(..., use_sphere, use_grid_fill, ...)`
- `bpy.data.meshes.new_from_object(object, preserve_all_data_layers=False, depsgraph=None)` gives the "final evaluated geometry, with all modifiers etc., if object is evaluated". Pass `preserve_all_data_layers=True` (with a depsgraph) to keep UV maps and vertex groups. This is how modifiers are applied without operators — [Blender API: BlendDataMeshes](https://docs.blender.org/api/current/bpy.types.BlendDataMeshes.html)
- **Superellipsoid formulas.** The parametric form is x = aₓ·cos^ε₁(η)·cos^ε₂(ω), y = a_y·cos^ε₁(η)·sin^ε₂(ω), z = a_z·sin^ε₁(η), with η∈[−π/2, π/2) and ω∈[−π, π).
  - ε₁ sets the squareness of vertical sections; ε₂ sets horizontal sections.
  - ε₁ = ε₂ = 1 is an ellipsoid. With ε₂ = 1 the shape is "a solid of revolution".
  - Special cases include cylinder, bicone and octahedron, and a cube in the limit.
  - The inside/outside test is F = ((x/aₓ)^(2/ε₂) + (y/a_y)^(2/ε₂))^(ε₂/ε₁) + (z/a_z)^(2/ε₁) = 1.
  — [Wikipedia: Superellipsoid](https://en.wikipedia.org/wiki/Superellipsoid)
- **Existing generators.** None found for pauldrons. These leads came only from search results; I did not inspect the code:
  - "SpaceshipGenerator", an MIT-licensed Blender Python script that procedurally builds spaceships, useful as a structural reference — [awesome.ecosyste.ms: a1studmuffin/SpaceshipGenerator](https://awesome.ecosyste.ms/projects/github.com%2Fa1studmuffin%2FSpaceshipGenerator)
  - PanelForge, a procedural hull-plating tool whose author says it is still weak on curved surfaces — [BlenderArtists: PanelForge](https://blenderartists.org/t/procedural-hull-plating-that-leaves-the-base-mesh-alone-built-panelforge/1650487)
  - Kabuto, a paid modular samurai-helmet generator (not open source) — [Superhive: Kabuto](https://superhivemarket.com/products/kabuto--modular-samurai-helmet-generator)
- Blender's own Smooth by Angle is shipped as a geometry-nodes asset, so geometry nodes is a supported route for shading logic — [Blender Manual: Smooth By Angle](https://docs.blender.org/manual/en/latest/modeling/modifiers/normals/smooth_by_angle.html)

### Inferences
- **[Inference] Signed powers.** Implementations of the superellipsoid use a *signed* power, sgn(c)·|c|^ε, so negative cos/sin values work. This is standard Barr superquadric practice; the Wikipedia text I extracted shows only the unsigned form.
- **[Inference] Which exponents give a plate look.** ε₁ ≈ 0.6–0.8 with ε₂ ≈ 0.8–1.0 gives a flatter-topped, broad-shouldered dome. That is "plate", not "ball", and fits the user's standing feedback "no plain circles/balls". Keep ε near 1 on the axis that should read rounded.
- **[Inference] Worked headless recipe for the reference pauldron.** Untested synthesis built from the documented signatures above:
  1. **Dome surface, generated directly.** Create (R+1)×S vertices on the superellipsoid cap for η from η_cut up to π/2. Use S = 12–16 segments around and R = 4–6 rings, with a single pole vertex or a small top n-gon fan. Build quads ring to ring with `bm.faces.new`.
     - This gives rings parallel to the cut, so the last ring is the rim loop and no bisect is needed.
     - Alternative: `create_uvsphere(u_segments=16, v_segments=12)`, scale it, then `bisect_plane(..., clear_inner=True)` exactly at a ring height (cutting between rings leaves slivers), and take the rim from `geom_cut`.
     - Alternative: lathe a 2D superellipse profile with `spin(angle=2π, steps=S, use_merge=True)`, then scale non-uniformly.
  2. **Shape it.** Scale aₓ (along the arm) > a_y (front–back) > a_z (height), for example 1.0 : 0.85 : 0.55 of the footprint radius. Rotate the cap so its axis tilts outward about 30°. Translate to the shoulder bone's head plus an outward offset.
  3. **Flange.** Collect the rim loop (the last ring, or `[e for e in bm.edges if e.is_boundary]`). Call `ret = bmesh.ops.extrude_edge_only(bm, edges=rim)`, take the new verts from `ret["geom"]`, and move each outward in the rim plane by W (plus a small drop along −axis). Optionally run `planar_faces` on the flange faces so they stay flat. Store the flange faces' indices for material and UV work.
  4. **Collar plate.** Take the subset of rim edges on the neck side (rim vertices whose direction from the dome centre points toward the neck, within about ±50°). Extrude them a second time *upward* (along world +Z, leaning slightly outward) instead of outward. Alternatively, build a separate 2×6 quad strip there.
  5. **Thickness.** Either `bmesh.ops.solidify(bm, geom=all_faces, thickness=t)` then `recalc_face_normals`, or add a Solidify modifier (`offset=-1`, rim on, `material_offset_rim` set to copper) and bake it with `new_from_object`.
  6. **Edges.** Run `bmesh.ops.bevel(bm, geom=outer_flange_edges, offset=b, offset_type='OFFSET', segments=1 or 2, profile=0.6, affect='EDGES', clamp_overlap=True, harden_normals=True)`, or use a Bevel modifier with `limit_method='WEIGHT'`.
  7. **Shading.** Set `mesh.shade_smooth()` then `mesh.set_sharp_from_angle(angle=radians(35))`. Optionally add a Weighted Normal modifier (FACE_AREA, keep_sharp) and apply it.
  8. **Spikes and lames.** Add spikes with `create_cone(segments=5, radius1=r, radius2=0, depth=h, matrix=Matrix.LocRotScale(p, normal_rotation, None))`. Add lames as duplicated lower dome rings pushed out by 1.5–2× the thickness.
  9. **Rig and export.** Parent or skin rigidly to one bone, mirror for the other shoulder (`bmesh.ops.mirror` or negate x and flip faces), then export.
- **[Inference] Geometry nodes vs bmesh.** Geometry nodes could do the same dome, extrude and solidify with live parameters. The project already generates armour headless with bmesh (`art/models/armor_kit.py` has `dome()`, `pauldron()`, `war_pauldron()`, `tower_pauldron()` and `_apply_mods()` using `new_from_object`). Extending the bmesh route is lower-risk than introducing GN node trees built from Python.

### Gaps
- I found no open-source pauldron or armour generator to cite as prior art. The leads above are unverified for pauldron content (ARMORED-Toolkit by ArmoredColony was also mentioned in search results; contents not checked).
- I did not research geometry-nodes pauldron setups specifically. No tutorial was found.
- The Python property names of the modifiers are from my knowledge of the API, not fetched pages. They are `thickness`, `offset`, `use_rim`, `use_even_offset`, `material_offset_rim`, `nonmanifold_boundary_mode` (Solidify); `width`, `segments`, `limit_method`, `profile`, `harden_normals`, `use_clamp_overlap`, `face_strength_mode` (Bevel); and `mode`, `weight`, `keep_sharp`, `use_face_influence` (Weighted Normal). Verify them against `bpy.types.SolidifyModifier`, `BevelModifier` and `WeightedNormalModifier` before relying on them.

---

## 4. UV unwrapping for hand-painted pauldrons, and poly budgets

### Takeaway
Use separate islands for the dome and for the rim. Straighten the rim into a horizontal strip so painted highlight lines and wear run along it cleanly. Keep texel density roughly consistent, and give the most-viewed surfaces (the dome top, the outside of the rim) the most pixels. There are no sourced per-piece budgets. WoW's original characters were under about 1,000 polygons, and the 2014 remodels went "to over 5,000", so a WoW-classic-style pauldron should be a few hundred triangles at most.

### Cited Findings
- **Follow Active Quads** "starts from the active quad and recursively attaches its neighboring, selected mesh quads to its pre-existing UV quad. Non-quad faces are ignored". Make sure the active quad is undistorted first, "Otherwise, the distortion will spread to all the other faces" — [Blender Manual: UV unwrap tools](https://docs.blender.org/manual/en/latest/modeling/meshes/editing/uv.html)
- **Smart UV Project** "cuts them along any sharp edges, then projects each separated group of faces along its average normal". The Angle Limit sets the trade-off between many small low-distortion islands and few large distorted ones — [Blender Manual: UV unwrap tools](https://docs.blender.org/manual/en/latest/modeling/meshes/editing/uv.html)
- Trim-sheet practice: "lay out your UV islands along the strips". Quad meshes "play nicely with many of the automatic unwrapping and straightening tools in Blender". Keep "a consistent scale of texture pixels across the surface" — [Roblox DevForum: Trim Textures – 3D Modeling and Unwrapping Trim Sheets](https://devforum.roblox.com/t/3171223) (via search summary)
- Bevel and edge strips can be split off and straightened. "For cases where you need to save space on the map you can shrink some straight parts of the shell that will no[t] affect bevels" — [BeamNG docs: Making Edges Straight for Normal Bevels](https://documentation.beamng.com/modding/vehicle/vehicle-art/uv-unwrapping/making-edges-straight/) (via search summary)
- Hand-painted UVs are an open question among practitioners. A Polycount thread asks whether to "straighten your UVs if you handpaint props (to minimize the 'stairs-effect' if a edge isn't horizontal/vertical) or ... relax everything to get an even UV" — [Polycount comment 2792456](https://polycount.com/discussion/comment/2792456) (search snippet only; the page is behind Cloudflare)
- Polygon counts: WoW's 2014 character remodel raised polygon counts, "sometimes going from 'less than 1,000 to over 5,000'", and "more than doubling" texture resolution, per senior art director Chris Robinson — [Engadget: WoW dev blog details character model revamps](https://www.engadget.com/2014-01-23-world-of-warcraft-dev-blog-details-character-model-revamps.html)
- A forum user estimates WoW characters at "anywhere between 5k and 15k" and notes textures "usually 512 and 1024". This is a community estimate, not official — [Epic Developer Forums: UV maps and workflow for something like World of Warcraft?](https://forums.unrealengine.com/t/uv-maps-and-workflow-for-something-like-world-of-warcraft/585923)
- On retopology for Blizzard-style characters: "If something doesn't contribute to either the silhouette of the character or is not there for animation, then you can probably optimize the topology there" — [80.lv: Tim Moreels](https://80.lv/articles/tim-moreels-capturing-the-blizzard-spirit)

### Inferences
- **[Inference] UVs computed analytically (no unwrap operator needed headless).** Because the pauldron is generated parametrically, its UVs can be written directly.
  - **Dome island:** a polar or azimuthal layout, u,v = 0.5 + r(η)·(cos ω, sin ω), where r grows from the pole to the rim. This gives a round island with the pole in the middle. Painted segment lines then become concentric or radial strokes, matching the reference's painted plate lines.
  - **Rim / flange island:** a straight horizontal strip. u = cumulative arc length along the rim loop ÷ loop length; v = across the band, with outer face, edge face and inner face as stacked rows. Cut it once at the back of the pauldron, where the cut is least visible. Repeat for the solidify inner wall or give it a tiny, dark island.
  - **Collar plate:** its own straightened rectangle.
  - **Inside of the dome:** usually seen only from below. Give it a small island with low texel density, or mirror and overlap it onto a dark region.
- **[Inference] Texel density priority.** Give the dome top and the outside of the rim the most pixels. This follows the "keep density consistent" sources, adjusted for what the camera sees. The flange strip may be deliberately a little denser so its painted highlight line stays crisp. Mirror both pauldrons onto the same UV space (WoW-classic practice was heavy mirroring, see Gaps), with left/right differences only in decals.
- **[Opinion] Poly budgets.** Rough targets:
  - **WoW-classic look** (the whole character under about 1k polys historically): about 150–400 triangles per pauldron, i.e. a dome of 12×4 quads (about 100 tris), a flange of 12×3 quads (about 70 tris), a solidify inner and edge (about 100), and the collar (about 30–50).
  - **Modern stylized look** (5k–15k-poly character): about 600–1,500 triangles per pauldron, with 16–24 segments around, 2-segment bevels and modelled lames and spikes.
  Silhouette edges (the dome profile and the rim outline) are where the triangles should go.
- **[Inference] Painting-ready layout.** Keep the dome and rim on separate material slots or separate UV regions, so the dark steel and the copper can be painted (or procedurally coloured, as the project already does with `_paint_*` helpers) without bleeding at the boundary. Leave a few pixels of padding.

### Gaps
- I found no official Blizzard numbers for per-piece (pauldron) triangle budgets or texture sizes. Engadget gives only whole-character figures. A search summary mentioned per-race counts (e.g., an old dwarf male of about 1,160 polygons), but I could not attribute that to a specific outlet, so I omitted it.
- I did not verify from a primary source that classic WoW character armour used diffuse-only hand-painted textures with heavy mirroring. It is widely repeated, but not confirmed here.
- A Polycount suggestion of about 8 px padding between islands appeared in a search summary without a clear source thread, so it is not relied on.
- The straighten-vs-relax question for hand-painted UVs has no consensus source.

---

## 5. Common mistakes (pauldrons too small, too tight, rims too thin, lost silhouette)

### Takeaway
The recurring failure in the sources is timidity. Proportions and silhouette are not pushed far enough, and detail is spread as small, busy elements instead of a few large ones. The technical failures specific to scripted plate armour are:
- uneven Solidify thickness from unapplied scale;
- bevels that overlap without clamping;
- smoothing artefacts from relying on removed Auto Smooth;
- animation clipping when a rigid pauldron sits too close to the deltoid.

### Cited Findings
- "For a super long time, the main feedback I would get from anyone was to push the proportions more". "It was very easy to do some details and get lost in them. Please don't" — [80.lv: Tim Moreels](https://80.lv/articles/tim-moreels-capturing-the-blizzard-spirit)
- Consolidate "high frequency details into low frequency details where possible so the asset doesn't appear too busy". Paint fewer, "chunkier" elements — [80.lv: Matt McDaid](https://80.lv/articles/matt-mcdaid-mastering-the-stylized-art/)
- Exaggerated attributes produce a silhouette that lets players "identify any character at a distant glance" — [PC Gamer: Torbjörn](https://pcgamer.com/how-torbjrn-became-the-art-inspiration-for-all-of-overwatch)
- Oversized pauldrons were the hardest part to get right even for an experienced artist adapting WoW's Giantstalker set — [ZBrushCentral: Giantstalker](https://www.zbrushcentral.com/t/giantstalker/417286)
- Pauldron clipping in animation is an acknowledged problem with no settled attachment rule (clavicle vs humerus) — [ZBrushCentral: pauldron thread](https://www.zbrushcentral.com/t/how-do-you-sculpt-shoulder-pauldrons-for-video-games/214271)
- Solidify thickness varies with non-uniform object scale and is only approximate; use Clamp against self-intersection — [Blender Manual: Solidify](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/solidify.html)
- Bevel "Clamp Overlap" prevents overlapping bevel intersections. Harden Normals needs custom normals, which the modifier now creates automatically — [Blender Manual: Bevel](https://docs.blender.org/manual/en/latest/modeling/modifiers/generate/bevel.html)
- Scripts that set `mesh.use_auto_smooth = True` break in 4.1+ (e.g., the Plumber add-on issue) — [GitHub: lasa01/Plumber issue #184](https://www.github.com/lasa01/Plumber/issues/184) (via search summary)

### Inferences
- **[Inference] Pauldron too small.** The reference pauldron is about 1.8x head width. If the generated one is narrower than the head, or its top sits below the chin, it will read as a spaulder, not a WoW pauldron.
- **[Inference] Too tight to the body.** A dome that hugs the deltoid looks like a sleeve and clips when the arm rises. Leave visible air under the rim. Pivot the rigid piece near the shoulder joint, and keep the collar plate on a less-moving bone.
- **[Inference] Rim too thin.** A rim the same thickness as the shell vanishes at game distance. The reference's copper band is wide and thick enough to carry a painted highlight line along its top face and a darker side face. Make the flange width about 10–15% of the pauldron width and its thickness several times the shell thickness.
- **[Inference] Silhouette lost.** Too many lames or small spikes break the outline into noise. Prefer one big dome, one bold rim, an optional collar and 1–3 large spikes. Paint the segment lines, as the reference does.
- **[Inference] Ball-like dome.** A pure sphere cap reads as "a ball on the shoulder" (the user has already rejected plain circles and balls). Fixes:
  - squash it (a_z noticeably smaller than aₓ);
  - use a superellipsoid exponent below 1;
  - give it an asymmetric footprint (longer along the arm, front edge lower);
  - make the rim outline angular (fewer, straighter rim segments with a stepped corner, as in the reference) rather than a perfect circle.
- **[Inference] Faceting on low segment counts.** With 12–16 segments a smooth-shaded dome is fine. Without sharp edges on the flange, though, the flange's flat faces shade as blobs. Mark the dome↔flange and flange-outer edges sharp, or use Weighted Normal (Face Area).

### Gaps
- No source lists "common pauldron mistakes" explicitly. The items above apply general Blizzard-style readability advice and Blender manual caveats to pauldrons.
- A Polycount critique advising against heavy pure black in WoW-style textures (relevant to the reference's near-black dome) appeared only in a search summary, without a verifiable thread URL, so it is not cited as fact.
