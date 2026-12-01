# Hand-painted WoW-style plate texturing (and how to fake it procedurally)

Scope: rules for painting WoW-style (classic and modern) plate metal and how to reproduce each rule per texel in numpy from baked maps (object-space position, normal, AO, curvature/pointiness, custom coordinates). Target asset: a low-poly pauldron with a dark steel dome, lighter painted segment lines and edge highlights, and a thick copper/red rim flange with bright bevel highlights and dark undersides.

Source-quality note: Polycount, wowdev.wiki, Medium, Blender docs and the theseus.fi thesis returned HTTP 403 to the fetcher. Claims attributed to Polycount threads below come from search-engine summaries of those threads, not full reads, and are marked "(search summary)". 80.lv, Adobe Substance docs, Godot docs and Engadget pages were read in full.

Reference screenshot (`.../herdr-drops/1796043430789-Screenshot 2569-11-30 at 19.57.09.png`), my own observations, not sourced:
- **Dome:** very dark blue-grey steel, roughly 15–25% value. It has a soft lighter zone on the upper-left and darkens toward the bottom and the back. Thin light-grey lines cut it into irregular plates, with a darker band beside each line. The lines read as the lit lip of a stepped plate, not as a groove.
- **Flange:** a thick copper-red rim. Its facets get one flat value each: the top or outward bevel is bright salmon-orange, the side face is mid red-brown and the underside is near-black red. The bevel highlight is a narrow bright strip along the convex edge.
- **Other parts:** the chest has saturated red bands next to pale blue-white "silver" bands. Each material sits in its own clearly separate value band (dark steel, mid red, light silver).
- **Surface treatment:** almost no grunge or scratch noise, and broad soft gradients. Texel density is low (the texture looks blurry), so the large shapes carry the read.

## 1. What are the established rules of WoW-style hand-painted metal?

### Takeaway
The core practice is consistent across sources:
- Bake a single light source from above into the albedo.
- Build a value (black-and-white) composition first and colorize it afterwards.
- Brighten top-facing planes and convex bevels, and darken crevices and downward or overhung faces.
- Give metal high contrast and bright highlights.
- Shift hue between light and shadow. Warm light with cool shadows is the common default, not a law.
- Keep grunge light, avoid pure black and photo textures, and break up perfectly straight or uniform highlights by hand.

### Cited Findings
**Light direction and gradients**
- Thais Del Rey (WoW-diorama breakdown): "The usual light source for hand-painted textures is a top one." She simulates top light with the green channel of a world-space normal bake and uses position maps for top-down gradients. — [80.lv, Crafting a WoW Diorama (Thais Del Rey, 2019)](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- She adds gradients within each face to define the light source, and avoids soft brushes in that step so the surface stays interesting. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- A Polycount thread advises painting a lighting direction into the texture: "Light normally comes from above," so think about which planes face up and highlight them. An edge under an overhang should stay dark "because the metal overhang would prevent the light from hitting it." (search summary) — [Polycount thread](https://polycount.com/discussion/comment/2348020)

**Workflow order**
- Start with darker base colours and build the lighting up. Her preferred method is a black-and-white comp built from the maps, then colorized with gradient maps. Different areas get different gradient maps through selections or masks. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Values are layered with Multiply, Color Dodge, Overlay, Soft Light and Hard Light at reduced opacity. She uses darken-type blends for cavities and shadows and lighten-type blends for highlights. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- A paid LevelUp.Digital tutorial (Ishmael Hoover) teaches stylized hand-painted textures in three stages: line, then value, then colour. (search summary of the course listing) — [80.lv, tutorial: creating stylized textures for games](https://80.lv/articles/tutorial-creating-stylized-textures-for-games)

**Edge highlights**
- Highlights define bevels and the stylized form. Think about the light source when placing them, and avoid perfectly straight highlight lines. Curvature maps can supply sharp edges, but use them subtly and paint the highlights by hand for an organic result. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Curvature and convexity/concavity maps are "especially useful for metal." — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- VSQUAD's guide colours edges through a curvature-based mask ("edges have another color"). It adds: "It's important to note that we painted some edges by hand." — [80.lv, VSQUAD Hand-Painted Texture Guide (Daria Loginova, 2019)](https://80.lv/articles/001agt-hand-painted-texture-guide-from-vsquad/)
- A stylized knight breakdown added shinier edge-wear layers, then partly painted them out to reduce uniformity. (search summary) — [80.lv, female knight hard-surface texturing guide](https://80.lv/articles/001agt-002mrs-the-female-knight-production-guide-hard-surface-texturing)

**Cavities, occlusion and bounce light**
- AO gives soft transitions in occluded areas. Bakers produce several AO variants with different looks, so test them. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Bounced light adds vibrancy, and a thickness map can help with bounce. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Jessica Murphy found the shadows on her metal trim very dark. She added bounce light to them on an Overlay layer to unify the textures. — [80.lv, Creating a WoW Looking Character (Jessica Murphy, 2018)](https://80.lv/articles/creating-a-wow-looking-character)

**Colour temperature and hue**
- Warm light with cool shadows is a strong default, but "this is not a rule," and cool light with warm shadows also works. Avoid a single colour across a whole surface: vary hue on purpose, using hue-shifting brushes for subtle variation. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Keep materials consistent across a scene, so gold in one place matches gold elsewhere. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- For dark or black metal, one artist uses grey tones in dark and light values plus purple, green and red hues, which he finds work well with black. (digest paraphrase) — [80.lv, Texturing weapons tips digest (2025)](https://80.lv/articles/texturing-weapons-tips-on-creating-surfaces-weathering-stylized-assets)

**Contrast, black and texture**
- Polycount rule of thumb: "Metal has high contrast and bright highlights." (search summary) — [Polycount](https://polycount.com/discussion/comment/2422125/)
- Polycount replies warn against pure black, which reads as too contrasty, and against texture brushes, which undercut the stylized look. They suggest keeping grunge light so colour and lighting carry the metal. They also note that WoW-style metal is harder than other materials. (search summary) — [Polycount](https://polycount.com/discussion/comment/2305927/); [Polycount](https://polycount.com/discussion/comment/2290524)
- Racer445 (Tuts+, 2009) argues that photo overlays on painted metal "usually ends up looking like stone or concrete," and recommends making your own "low-contrast base texture" with custom brushes, many layers and masks. — [Tuts+, How to Hand Paint Convincing Metal Textures](https://design.tutsplus.com/articles/how-to-hand-paint-convincing-metal-textures--cg-1765)

**Reading as metal (from traditional and miniature painting)**
- Reflected sky is brightest near the horizon and darkens as it rises. Reflected ground is darkest at the horizon and lightens toward the bottom. The bright-against-dark contrast at the seam is what makes a surface read as chrome. — [camospecs.com, Sky-Earth non-metallic-metal canopy](https://camospecs.com/articles/how-to/how-to-sky-earth-cockpit/)
- On a curved surface the horizon line sits where the surface is most vertical. Down-tilted surfaces show little or no horizon, and up-tilted surfaces show mostly sky. One commenter says chrome needs pure white somewhere to read as chrome. (Reddit r/minipainting via mirror; opinion) — [r/minipainting chrome guide](https://axebps-redlib.hf.space/r/minipainting/comments/1ezsys4/quick_guide_to_painting_chrome/ljnshlh/?context=3)

**Blizzard practice**
- Blizzard artists said at BlizzCon 2008 that they "draw everything by hand using WACOM tablets," with "no automation to their process." Armor variation comes from palette swaps and added textures such as bones, feathers, metal or fur. Death Knight starter armour was coloured to stand out against its zone, a readability choice. — [Engadget, Notes from the BlizzCon 2008 art panel](https://www.engadget.com/2008/10/10/notes-from-the-blizzcon-2008-art-panel/)

### Inferences
Each rule below is paired with a per-texel numpy reproduction. Inputs per texel: object-space position `P`, normal `N` (y up), `ao`, signed curvature `k` (convex > 0) or Blender pointiness, plus custom coordinates such as dome latitude/longitude and the flange-facet ID.

1. **Single top light, baked in.**
   - Compute `L = normalize(-0.35, 1.0, 0.45)`, giving a top-front-left key light that matches the reference.
   - Use half-Lambert: `lam = (dot(N,L)*0.5+0.5)**1.5`. Half-Lambert keeps the back side from going to black, consistent with "avoid pure black".
   - Add the green-channel trick from the sources: `up = N.y*0.5+0.5`.
   - Value term: `light = lerp(lam, up, 0.4)`.
2. **Top-to-bottom gradient across the whole piece.** `g = smoothstep(ymin, ymax, P.y)`, then `value *= lerp(0.6, 1.1, g)`. This is the "position map gradient" and the "height gradient darkens lower parts" idea.
3. **Gradients within each face.** On flat low-poly facets the normal is constant, so add a per-facet ramp. Use `P` projected on the facet's in-plane "up" direction, and brighten toward the facet's upper edge. Without it, flat facets look CG-flat.
4. **Cavity and overhang darkening.**
   - `value *= lerp(0.35, 1, ao**1.5)`.
   - Force a much darker value where `N.y < -0.25` (undersides of the flange), even if AO is bright. Low-poly AO alone under-darkens overhangs.
5. **Convex edge highlight.**
   - `edge = smoothstep(k0, k1, k)`, thin. Weight it toward light-facing edges: `edge *= saturate(dot(N_edge_avg, L)*1.5)`.
   - Lighten with `screen` or `add` toward a light tint, which is a "Linear Dodge"/Color Dodge equivalent.
   - Break up the width and intensity with low-frequency noise along the edge so the line is not perfectly straight, as Del Rey advises.
   - Cap the result below pure white except at one or two "hot" points.
6. **Value comp first, colour second.**
   - Build a single scalar `v` in 0..1 from steps 1–5.
   - Colorize each material with a 3–5-stop gradient map (LUT) indexed by `v`.
   - The stops carry the hue shift. Copper example: shadow `#2a0a0c` (deep red-purple, high saturation), mid `#7a2a1c`, light `#c8603a`, highlight `#f0a070` (warm, lower saturation). Steel example: shadow `#14181f` (cool), mid `#2e3440`, light `#5a6372`, highlight `#aab4c0`.
   - This mirrors the B/W comp plus gradient-map workflow.
7. **Saturation in shadows (for warm metals).** In the copper LUT, raise saturation as value drops and desaturate toward the highlight. Keep steel near-neutral but bias its shadows blue.
8. **Material value separation.** Choose LUT ranges so steel, copper and trim occupy separate value bands, as in the reference (steel dark, copper mid, silver light). This guarantees readability at distance before any detail.
9. **Bounce light.** Add a faint, warm, low-intensity lift where `N.y < 0` and `ao` is moderate, using Overlay at about 10–20%. This mirrors Murphy's Overlay bounce on dark metal trim.
10. **Keep grunge minimal.** Use large-scale value noise at about ±4% and a few sparse scratches only on convex edges (`edge` mask times noise threshold). Do not use photographic noise.

### Gaps
- No Blizzard-published style guide for metal was found. The rules above come from industry artists (including people who later worked at Blizzard) and community consensus.
- No source gave numeric value ranges or saturation targets. The hex colours in the inferences are my own suggestions, not sourced.
- The full Racer445 Tuts+ steps and the Creative Bloq "5 tips for painting metal" were truncated on fetch.

## 2. How does classic-era metal read without real specular? Does modern WoW use normal maps plus hand painting?

### Takeaway
In classic-style assets, specular and shine are painted into the diffuse: bright highlights on convex and top planes, high value contrast, and sometimes a chrome-style "horizon" reflection. Community accounts (unverified) say WoW adds an occasional reflection/environment-map layer, and that WoW characters historically used colour plus specular with no normal maps. I found no authoritative confirmation of how modern WoW handles normal maps.

### Cited Findings
- A Polycount poster says WoW textures are "colour and specular, and occasionally a reflection map. no normals (its a low spec engine)." (search summary; community claim) — [Polycount](https://polycount.com/discussion/comment/1742640)
- A poster identified as a Mists of Pandaria artist: "there is no sculpts, it's all hand painted in 3d coat based on simple low-poly AO bake." (search summary) — [Polycount](https://polycount.com/discussion/comment/1742316)
- The M2 model format's texture-type enum includes an "Environment" type (value 6), alongside body, item, weapon and hair types. This means an environment texture is a first-class texture type in WoW models. — [docs.rs wow_m2 texture.rs](https://docs.rs/wow-m2/0.6.4/src/wow_m2/chunks/texture.rs.html)
- How environment maps work in general: sample a sphere or cube map using the surface normal or reflection vector, then add the result to the surface colour. A mask (stencil, or an alpha channel) limits where the reflection appears. These descriptions come from other engines' modding docs, not WoW. — [Wikipedia, Sphere mapping](https://en.wikipedia.org/wiki/Sphere_mapping); [Valve Developer Wiki, $envmap](https://developer.valvesoftware.com/wiki/$envmap); [Guild of Writers, Reflective Surfaces with Dynamic Env Maps](https://guildofwriters.org/wiki/Reflective_Surfaces_with_Dynamic_Env_Maps)
- Hand-painted stylized pipelines often skip normal maps. VSQUAD's guide is explicitly "without any normal map" and uses "Use low poly as high poly" when baking. — [80.lv, VSQUAD guide](https://80.lv/articles/001agt-hand-painted-texture-guide-from-vsquad/)
- Del Rey's metal setup uses a darker version of the albedo to drive specular and gloss, which tones down deep shadows. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- WoW 3D artist Fanny Vergne-Vicente says WoW's art style requires textures to keep a hand-painted feel. (search summary) — [Engadget/WoW Insider 2013 interview](https://www.engadget.com/2013-09-11-wow-insider-talks-5-4-with-3d-artist-fanny-vergne-vicente.html)
- Painted-reflection convention from traditional and miniature painting: a sky-earth horizon split, with bright sky above, a dark seam, and darker ground below lightening downward. — [camospecs.com](https://camospecs.com/articles/how-to/how-to-sky-earth-cockpit/)

### Inferences
1. **Painted specular "hot spot".**
   - Pick a fixed view direction `V` (front, slightly above) and the key light `L`. Compute `H = normalize(L+V)`.
   - `spec = pow(saturate(dot(N,H)), 24)`, then posterize it into 2–3 steps for a painted look.
   - Apply it only where the metal mask is set, then add it toward a near-white tint.
   - On the dome this produces one soft, broad highlight on the upper-left. Keep it large and soft; the reference shows a broad soft lighter zone, not a sharp blob.
2. **Baked "environment" band for steel.**
   - Use a 1D ramp indexed by `N.y` (or by the reflection vector's y for fixed `V`): sky, bright just above the horizon, dark seam at about `R.y ≈ 0..0.1`, then dark ground lightening slightly downward.
   - Blend at low opacity (about 15–25%) on the steel dome only.
   - This imitates the classic env-map layer without engine support, and gives the dark steel its "this is metal" read.
3. **Engine-side env layer (optional).** Use a tiny matcap (sphere-map) texture in the shader, sampled by view-space normal and added with a mask channel. This is the cheap analogue of WoW's environment-type texture layer and stays consistent with the painted look. The painted version is safer, because matcaps fight baked light if they are too strong.
4. **No normal map is needed** for the target style. Since the community says WoW characters used none, all form should come from the albedo. A normal map would add engine-lit shading that conflicts with the baked light (see Q5).

### Gaps
- wowdev.wiki (the M2 render-flag, shader-combiner and texcoord "env" documentation) returned 403, so I could not confirm the shaders classic items used, such as Mod2x or Add-env combiners, or whether shoulders and helms commonly carried an env layer.
- I found no Blizzard statement on whether modern WoW (from Warlords of Draenor onward) character armour uses normal maps. The "no normal maps" claim is from forum posters, not Blizzard.

## 3. Workflows, tools and texture sizes / texel density

### Takeaway
The standard workflow is:
1. Bake AO, curvature, world-space normal, position and sometimes thickness from the low or high poly, in Marmoset, Substance or Maya.
2. Composite these into a procedural base: a B/W value comp in Photoshop, or Substance Painter generators and filters.
3. Hand-paint over it in 3D-Coat or Photoshop, going back and forth.

No reliable source gave WoW texture resolutions or texel density.

### Cited Findings
**Bakes and base**
- Del Rey uses AO, world-space normal, curvature, position and thickness bakes, preferring Marmoset Toolbag's baker. She builds a procedural base, then paints finer details by hand, and calls manual painting "the most crucial skill." — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Del Rey's tools: 3D-Coat for projection painting with Photoshop back and forth; Substance Designer, Substance Painter smart materials and ZBrush renders for the procedural base. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)

**Jessica Murphy's WoW-look character**
- She used the green channel of a world-space normal map as the base.
- She baked a light at a chosen position with Maya Transfer Maps ("Shaded") and multiplied it in.
- She colour-picked a gradient-map adjustment layer from the concept, and put a curvature map in Overlay to define edges.
- She discarded the bakes for most sections and painted them by hand.
- Tools: Photoshop for primary painting and 3D-Coat for seams.
— [80.lv, Jessica Murphy](https://80.lv/articles/creating-a-wow-looking-character)

**Substance Painter**
- VSQUAD's Substance Painter recipe:
  1. Base colour.
  2. AO generator layer.
  3. Curvature "EDGES" mask colour.
  4. 3D Linear Gradient generator.
  5. The "Baked Lighting Stylized" filter for metal, duplicated and masked per part.
  6. Light-generator angles as the key controls.
  7. Hand-painted details on black masks.
  — [80.lv, VSQUAD guide](https://80.lv/articles/001agt-hand-painted-texture-guide-from-vsquad/)
- Substance 3D Painter's Stylization filter takes AO, curvature and normal inputs. It has blocks for:
  - Brush Strokes: projected stroke stamps with scale, rotation and colour, roughness, metal and normal variation.
  - Smoothness: a "Kuwahara smoothing effect" per channel.
  - Colorize: a colour override plus grunge variation.
  - Gradient: one or two colours, with horizontal and vertical rotation, offset and contrast.
  - Baked Lighting: diffuse and specular intensity, colour, radius and contrast, plus light horizontal and vertical rotation.
  - Edges and Cavities: opacity, spread and custom colour for each.
  — [Adobe Substance 3D Painter docs, Stylization filter](https://experienceleague.adobe.com/en/docs/substance-3d-painter/using/effects/filters/advanced-filters/stylization)

**Substance Designer and Blender**
- Substance Designer approach (Polycount): use the light node and the AO node as base layers, each run through a gradient-map node to "paint." (search summary) — [Polycount, hand painted look in Substance Designer](https://polycount.com/discussion/154195/hand-painted-look-in-substance-designer)
- The Blender "Painterly Shader" node group adds a hand-painted effect from geometry: a height gradient that "darkens the lower parts of the model while leaving the top parts untouched" and a normal gradient that darkens downward-facing surfaces. Its author says it replaces separately baked AO, curvature and cavity maps. (product page) — [Superhive (Blender Market), Painterly Shader](https://superhivemarket.com/products/painterly-shader)

**Texture size**
- A WoW modding forum post says the engine composites character component textures onto a base texture of a fixed size, so upscaling a component does not help. (community claim; no sizes given) — [elijahketchersid.com WoW modding archive](https://elijahketchersid.com/forums/thread-94206.html)

### Inferences
- For this project's numpy pipeline, the Substance Stylization filter's parameter list is a good blueprint. Each block maps to one function: `baked_light(N, rot_h, rot_v, diffuse_col, spec_col, radius, contrast)`, `gradient(P, axis, colA, colB, offset, contrast)`, `edges_cavities(k, ao, spread, opacity, colors)`, `kuwahara(img, r)` and `strokes(...)`.
- Kuwahara smoothing is the cheapest way to make a procedural comp look brushed. It flattens noise into painterly patches while keeping edges. Apply it once to the final albedo, radius 2–4 px at 512².
- At low texel density, as in the reference, detail below about 4 px reads as noise. Paint big shapes (value bands, facet values, segment lines 2–4 px wide) and skip micro-scratches.

### Gaps
- No verified figures for classic WoW character composite, shoulder or helm texture sizes or texel density. The commonly repeated figures (character composite 256² in classic, larger later; small separate shoulder textures) could not be confirmed and should be treated as unverified.
- No source compared 3D-Coat and Substance for this specific style beyond tool lists.

## 4. Procedural recipes for a "fake hand-painted" look

### Takeaway
Every procedural source uses the same few signals as masks and then remaps them through gradient maps or ramps:
- a light term (world normal y or a baked directional light),
- a height/position gradient,
- AO for cavities,
- curvature for edges,
- low-frequency noise or brush-stroke stamps for break-up.

A painterly smoothing pass (Kuwahara) and hand-like irregularity in the edges are what separate it from "CG with a filter".

### Cited Findings
- WS-normal green channel equals top light; position map equals top-down gradient; curvature equals edges (used subtly); AO equals soft occlusion; thickness equals bounce. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- The Painterly Shader's height gradient darkens low parts, and its normal gradient darkens down-facing parts. (product page) — [Superhive, Painterly Shader](https://superhivemarket.com/products/painterly-shader)
- The Substance Stylization filter's components are listed in Q3, including stroke stamps that "follow surface" and a normal threshold for stroke projection. — [Adobe docs](https://experienceleague.adobe.com/en/docs/substance-3d-painter/using/effects/filters/advanced-filters/stylization)
- lassyla's "fully procedural" Blender EEVEE shader ("no actual hand-painting involved") gives noise "a big role." Details are only in her video. — [80.lv, Tutorial: procedural Blender shader with hand-painted look](https://80.lv/articles/tutorial-procedural-blender-shader-with-hand-painted-look)
- David Lettier showed a hand-painted-style cuirass in Blender that "only features procedural materials, with no textures." He also wrote "How To Create Hand Painted Textures Without Painting" (Medium, not readable here). — [80.lv, procedural cuirass](https://80.lv/articles/artist-shows-hand-painted-style-3d-cuirass-with-procedural-materials-made-in-blender); [Medium, Lettier](https://medium.com/@lettier/how-to-create-hand-painted-textures-without-painting-aa7374fef815)
- MOC textures pack Mask, Occlusion and Curvature into R, G and B of one texture, which a stylized material then remaps in-engine. — [Alex Stachelek, MOC Textures for Stylized Materials](https://alexstachelek.artstation.com/projects/EzdE08)
- A VR game replaced the diffuse map with a grayscale value map plus a gradient-map shader. (search summary) — [ModDB, How we ditched diffuse maps (Mr.Hack Jack)](https://www.moddb.com/news/how-we-ditched-diffuse-maps-in-our-vr-game-mrhack-jack)
- Hand curation still matters: shinier edge-wear layers get "partly painted out to reduce uniformity". (search summary) VSQUAD hand-paints some edges on top of the curvature mask. — [80.lv female knight](https://80.lv/articles/001agt-002mrs-the-female-knight-production-guide-hard-surface-texturing); [80.lv VSQUAD](https://80.lv/articles/001agt-hand-painted-texture-guide-from-vsquad/)

### Inferences
Concrete recipe for the target pauldron (numpy, per texel). These are my synthesis of the sourced techniques; the numbers are starting points, not sourced.

**A. Masks**
- `mat`: steel dome / copper flange / other, from vertex groups or material IDs baked to UV.
- `facet`: flange facet class from `N` relative to the flange's local frame:
  - top bevel: `dot(N, up) > 0.5`
  - outer face: `|dot(N, up)| ≤ 0.5`
  - underside: `dot(N, up) < -0.3`

**B. Value comp `v` (0..1)**
1. `v = 0.45*halfLambert(N,L) + 0.25*(N.y*0.5+0.5) + 0.30*heightGrad(P.y)`
2. Within-facet ramp on the flange: `v += 0.12*(t_up - 0.5)`, where `t_up` is the texel's normalized position across the facet toward its upper or outer edge. The low-poly rim then reads as a bevel with a gradient, not a flat colour.
3. `v *= lerp(0.4, 1.0, ao**1.5)`, and `v *= 0.35` on flange `underside` texels. This produces the dark undersides.
4. Edge highlight: `e = smoothstep(c0, c1, curvature) * saturate(dot(N_smooth, L)*1.2+0.2)`, then `v = screen(v, 0.85*e*(0.8+0.2*noise_lowfreq))`. On the flange this produces the bright bevel strip.
5. Optional hot spot on the dome: `v += 0.25*posterize(pow(saturate(dot(N,H)), 16), 3)`.
6. Optional horizon reflection on steel: `v = lerp(v, ramp_env(R.y), 0.2)`.

**C. Segment / plate lines on the dome**
- Define plate boundaries in a custom 2D coordinate on the dome, for example spherical lat/long or a hand-placed curve set. A Voronoi with a few large cells and its edge distance `d` reproduces the irregular "cracked plate" layout in the reference.
- Lit lip: `lip = 1 - smoothstep(0, w, d)` on the side of the boundary whose plate is "raised". Pick the side with `sign(dot(∇d_world, L_tangent))` so lines facing the light are lighter.
- Shadow band: `shadow = 1 - smoothstep(w, 2.5w, d)` on the opposite side.
- Apply with `v = screen(v, 0.6*lip)` and `v *= 1 - 0.35*shadow`. This gives the "dark line plus lit line" seam that reads as a stepped plate on a flat low-poly dome.
- Keep `w` at about 2–3 texels at the target resolution.
- Add a slight width jitter (low-frequency noise ±30%) so the lines look hand-drawn.

**D. Colour**
- Map `v` through per-material gradient LUTs. These do the hue shift and the saturation-in-shadow work:
  - Steel: cool and near-neutral, value range about 0.08–0.55. It stays dark, with only the lines, edge and hot spot reaching about 0.65–0.75.
  - Copper: deep saturated red-purple shadows, mid brick red, light orange, highlight pale peach. Value range about 0.1–0.9, so the bevels pop against the dark dome.

**E. Painterly finish**
- Large-scale value noise (±3–5%) before the LUT.
- Kuwahara filter (radius 2–4 at 512²) after the LUT.
- Optionally, a few directional stroke stamps aligned to the surface curvature direction at low opacity.
- No photo textures, and no pure black or pure white except the single hot spot.

### Gaps
- I could not read the procedural tutorials (lassyla video, Lettier's Medium article, the Painterly Shader internals), so their exact node math is unknown. The recipe above is reconstructed from the sourced principles.
- No source gave a published algorithm for the "segment line = dark line + lit line" convention. It is described here from the reference image and general stepped-plate lighting logic.

## 5. How should the engine light such textures so it doesn't fight the painted light?

### Takeaway
Painted-light textures look best either fully unlit (as in Sketchfab showcases) or with weak, soft engine lighting. Use no or low specular, metallic 0 (so the albedo isn't suppressed), no normal maps, optionally a small emission share of the albedo to keep painted values readable in shade, and optionally a subtle rim. Real-time PBR lighting such as Unreal's default was explicitly found to clash.

### Cited Findings
- Del Rey tried Unreal Engine but dropped it because its lighting clashed with the hand-painted textures. She presented in Marmoset with a warm directional key, a faint cool fill with shadows off, a skylight and fog. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)
- Murphy's WoW-look Sketchfab scene was "unlit and fully painted." Instead of bloom, she painted the lighting into the background. — [80.lv, Jessica Murphy](https://80.lv/articles/creating-a-wow-looking-character)
- Godot StandardMaterial3D:
  - Unshaded "does not calculate lighting at all."
  - Emission "is added to the resulting final image and is not affected by other lighting in the scene."
  - Specular mode "Disabled" removes the specular blob ("Sometimes the blob gets in the way. Begone!").
  - Diffuse modes include Lambert Wrap ("cover more than 90 degrees") and Toon.
  - Rim size depends on roughness. Tint 0 uses the light colour; tint 1 uses the albedo.
  - Metallic: "The more reflective, the less diffuse/ambient light affects the material."
  — [Godot docs, Standard Material 3D](https://docs.godotengine.org/en/stable/tutorials/3d/standard_material_3d.html)
- Community account of WoW shading: colour plus specular with an occasional reflection map, no normal maps. (search summary) — [Polycount](https://polycount.com/discussion/comment/1742640)
- Del Rey drives specular from a darkened albedo, which ties shine to the painted values. — [80.lv, Thais Del Rey](https://80.lv/articles/002mrs-crafting-a-wow-diorama-textures-painting-lighting)

### Inferences
- **Godot settings:**
  - `metallic = 0`. Otherwise the painted albedo is mostly replaced by reflections, per the Godot metallic description.
  - `roughness = 1` and `specular_mode = disabled`, or a very low specular.
  - Diffuse Lambert Wrap, for soft terminators that don't carve a second hard shadow across painted forms.
  - No normal map.
- **Emission share:** about 25–40% of the albedo, as emission or a custom shader term `ALBEDO*k`. Painted highlights then stay visible on the shadow side. This suits the project's gloomy, overcast world, where engine light is dim and would otherwise flatten the painted contrast. Fully unshaded makes characters float off the environment lighting, so a partial share is the usual compromise.
- **Engine light:** keep its direction roughly consistent with the painted light (from above), and use soft or low-contrast shadows on characters. Conflicting directions produce double shading.
- **Rim:** a subtle rim (tint about 0.5) or fresnel term helps silhouette separation for dark steel against a dark world. Keep it weaker than the painted bevel highlights.
- **Shine without fighting the paint:** if more shine is wanted in-engine, add a masked matcap/env term (a steel-only mask channel) rather than raising PBR specular. It mimics WoW's environment-texture layer and stays art-directable.

### Gaps
- I could not verify WoW's actual lighting model for characters (for example, how much the engine lights characters versus how much relies on the painted diffuse, or "unlit"/"unfogged" M2 render flags), because wowdev.wiki was inaccessible.
- No source gave a recommended emission or ambient share. The 25–40% figure is my starting suggestion and should be tuned visually.
