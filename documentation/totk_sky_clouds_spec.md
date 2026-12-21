# TotK sky and clouds: what the game does, and how to rebuild the look in Godot

Source: one frame dump (overcast Hyrule Field, 1704x960 internal, DLAA) plus a disassembly of the shaders. Pass numbers shift with the scene; shader hashes are from this translator build. Values are from that single frame (grey weather, sun elevation about 42 deg).

## Pipeline (per frame)

| Step | What | Size / format |
|---|---|---|
| 0 | CPU uploads an atmosphere table (3D texture) | 256x32x16 RGBA16F |
| 1 | fs 3001809f2e03de78 collapses it to a 2D sky LUT | 256x256 RGBA16F |
| 2 | sky dome, fs 1accaca279dff646: LUT lookup per view direction | 426x240 R11G11B10F (mip 0) |
| 3 | cloud domes, vs 57b552e423d4767a with fs e257a20e887a52b7 (single weather state) and fs 8e63c7b26d58b9e3 (blends two weather states); alpha blended, depth-tested | same image, mip 1 (213x120) |
| 4 | fullscreen draw (fs f41da57124af484f) copies that image into the scene where depth is at the far plane | full res, before lighting and fog |

The sky is therefore low resolution (about 1/4 of the screen per axis) and soft by design.

## Sky shader (step 2), in plain terms

    dir  = normalize(view direction)
    mu   = dot(dir, sunDir) * 0.5 + 0.5
    u    = remap(mu)                 // small polynomial in mu, times sqrt(1 - mu): puts detail near the sun
    v    = dir.y * 0.5 + 0.5
    lut  = texture(skyLUT, vec2(u, v))        // rgb = sky radiance, a = how much of it is "sky" vs fog
    a    = clamp(lut.a + fogBias, 0, 1)
    col  = mix(fogColor, lut.rgb * exposure, a)
    t    = pow(clamp(dir.y, 0, 1), k) * (hi - lo) + lo   // horizon haze weight
    out  = mix(col, horizonColor, t * vertexWeight)

Frame values: sunDir = (-0.048, 0.673, 0.738); horizon colour = (0.383, 0.443, 0.205) (linear, yellow-green for this weather); fog colour = (0.5, 0.4, 0.3).

## Cloud shader (step 3)

Geometry is a dome mesh centred on the camera; its vertex shader also samples the sky LUT at the vertex and passes that colour on, so clouds are tinted by the sky behind them.

Per pixel, with p = position on the cloud plane and c = dome centre:

1. d = (p - c) / 1.604; r2 = dot(d, d)
2. Bend toward the horizon: p' = p + d * r2^8 * 1.8 (so r^16: flat in the middle, bends sharply at the edge).
3. Flow (domain warp): sample the streak texture twice, once at p' * 8 + scroll and once at the swapped axes * 4 + scroll (mirrored repeat). Average the two, scale by 0.66, add to p'. Scroll offsets come from the CPU each frame (they are time).
4. Density: sample the blob texture (repeat) at the warped position twice: once warped, once offset by a different warp amount (two cloud layers, a and b).
5. Coverage: dens = clamp((tex + threshold) * vertexAlpha, 0, 1) with threshold = coverageBias (0.4926 here) + a small radial term; this is how weather changes how much sky is covered.
6. Lighting is a toon trick, no real light transport: edge = clamp(k * (densA - densB + 0.0785...) * 9, 0, 1), i.e. the difference between the two layers acts as a self-shadow / silver lining.
   - body colour (0.053, 0.061, 0.045) lerped toward highlight (0.023, 0.030, 0.020) by edge, with a sun-glow term max(body, glow * dens) near the sun.
   - a golden rim colour (1.09, 1.18, 0.54) is added near the sun, strong at the cloud edge (a factor of 55 on a very small mask).
7. Distance fade: clouds blend into the sky vertex colour toward the dome edge and near the horizon (mask goes to 0 at r = 0.8..0.95, plus a (view angle)^0.25 term).
8. Final: lerp toward a fog colour by pow(saturate(distance01), 0.927), multiply by exposure 2.75. Alpha = coverage * radial fade.

fs 8e63... is the same code with each texture read twice (state A and state C) and mixed by a weather factor (0.228 in this frame): that is the cross-fade between weather states.

## Textures

Three 512x512 BC4 (one channel) textures with 10 mips; they are game assets, so make your own:
- density A and density C: soft blobs, tileable (repeat). A Worley or fBm blob noise works.
- flow: streaky, directional noise, tileable (mirrored repeat).

## Godot plan

- Use a `shader_type sky` shader. Sun direction comes from LIGHT0_DIRECTION; set the sky to render at low resolution if you want the same softness (sky shader "Process Mode: HalfRes or QuarterRes" does this).
- Replace the CPU-made atmosphere table with an analytic model (Hillaire-style or a simple Rayleigh/Mie gradient) written into a 256x256 texture or computed directly in the shader.
- Cloud layer in the same sky shader: project the view direction onto a plane (p = dir.xz / (dir.y + 0.1)), apply the bend, flow warp, two-layer density, coverage bias and toon edge shading from above. Drive coverageBias and the weather factor from your own weather system.
- Not measured: the sun disc, moon and stars, the cloud sea (a different system), and the second use of the cloud draws at 852x480 (probably clouds seen through the lighting buffer). Rain and storm states were not captured.
