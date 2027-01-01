<!-- MODRINTH SUMMARY (paste into Project Settings → Summary, max 256 chars) -->
<!-- Analog-horror shader for Iris and Oculus: raytraced colored shadows (Iris), breathing fog, god rays, PSX wobble, VHS grain and 15 presets, from subtle dread to full found footage. Needs OpenGL 4.3. -->

## Lost Tape Shader

An analog-horror shaderpack for Iris and Oculus. Dense breathing fog swallows the horizon, real shadow-mapped shadows crawl across the terrain, and volumetric light shafts cut through the haze, all wrapped in VHS grain, dithering and PSX-era vertex wobble.

Since version 1.6 the pack has raytraced block light with real shadows. It needs a GPU with OpenGL 4.3 (so it does not run on macOS) and clearly more power than earlier versions. Turn off `Colored Light with Shadows` to save performance, or stay on version 1.5 for weak GPUs.

<p align="center">
  <a href="https://ko-fi.com/emildeu"><img src="https://storage.ko-fi.com/cdn/kofi3.png?v=6" alt="Support me on Ko-fi" height="60"></a>
</p>

### Features

- **Breathing fog**: dense exponential fog that slowly swells and recedes, with adjustable start distance and sky swallowing
- **Real shadows**: distortion-mapped shadow maps including entities, with adjustable strength, softness (hard, PCF soft, very soft), resolution, distance and sun path tilt
- **Raytraced shadows** (Iris only): torches, lanterns, lava and other light blocks cast real soft shadows with colored light. Slabs, stairs, fences, doors and modded blocks cast shadows in their own shape, and leaves throw the dappled pattern of their texture
- **Global illumination** (Iris only): sunlight and lamp light bounce off surfaces and carry their color into shaded corners. Switchable, with selectable resolution, costs performance
- **Volumetric light shafts**: god rays marched through the shadow map. Fog darkens inside shadow columns, so bright streaks run along shadow edges. Leaves, windows and towers cut rays out of the sun and moon
- **Volumetric fog**: drifting wisps near sea level, lit by sun and moon, thicker at dawn, dusk and in rain
- **Volumetric lamp light** (Iris only): the air around torches and lamps glows, with raytraced shadows in it
- **Lamp light shafts**: torches and lanterns throw soft beams into the air, cut by gratings, doors and leaves in front of them. Off by default, volumetric lamp light already covers it
- **Flickering flames** (Iris only): torches, lanterns, campfires and fire flicker and their shadows move with them. Magma blocks give off light
- **Reflections**: water, glass, quartz and metal blocks reflect their surroundings, including trees and the undersides of blocks. Sun and moon glitter on water. Kept faint on purpose
- **New skies**: blocky drifting clouds, stars and a warm dusk in the Overworld; a foggy End sky with a watching ender eye and a black abyss below the islands. Both can be switched off
- **Contact shadows (SSAO)**: objects cast soft screen-space shadows in corners and around block light, so torches produce visible shading
- **Smart torch light**: block light is exempt from the darkness curve and protects lit areas from shadow darkening, while caves stay pitch black
- **Moonlight**: adjustable cool night ambient that only affects sky-exposed surfaces
- **PSX retro mode**: vertex snapping (terrain only or including mobs), pixelation, Bayer dithering with reduced color depth
- **Analog overlay**: film grain, vignette, chromatic aberration, scanlines, analog flicker, VHS wobble
- **Sun and moon toggles**: remove them from the sky entirely while the light shafts keep falling
- **15 hand-tuned presets**: every preset sets all options, so one click gives you a consistent look

### Screenshots

| | |
|---|---|
| ![Screenshot 1](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_1_Preset_Dead_Channel.jpg) | ![Screenshot 2](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_2_Preset_Backrooms_Found_Footage.jpg) |
| ![Screenshot 3](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_3_Preset_Lost_Tape_Default.jpg) | ![Screenshot 4](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_4_Preset_Verity.jpg) |
| ![Screenshot 5](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_5_Raytraced_Shadows_and_Reflections.jpg) | ![Screenshot 6](https://raw.githubusercontent.com/EmilDeuOfficial/LostTapeShader/main/img/Screenshot_6_The_End.jpg) |

### Presets

| Preset | Character |
|---|---|
| **Lost Tape** (default) | Balanced analog horror: fog, sickly green tint, grain, light PSX wobble |
| **Director's Cut** | Dense fog, swallowed sky, dark, scanlines |
| **Verity** | Very dark, desaturated, crushed blacks, VHS glitch, grim nights |
| **Backrooms** | Yellow-tinted, washed-out found footage with fluorescent flicker |
| **VHS Tape** | Noisy cassette: scanlines, wobble, sepia, strong chromatic aberration |
| **Camcorder '98** | Clear-ish but shaky found-footage image, brighter nights |
| **PSX Horror** | Pixelated, 16 colors, hard shadows, fog glued to the camera |
| **Silent Fog** | White-grey total fog, very soft shadows, intense light shafts |
| **Dead Channel** | Ice-cold broadcast look: blue tint, deep dark, heavy vignette and grain |
| **Old Film** | Nostalgic sepia film: desaturated, heavy grain, soft light |
| **Sunless** | No sun, no moon, yet the light still falls |
| **Retro Arcade** | Y2K retro without the horror: full colors, pixels, barely any fog |
| **Faint Signal** | Subtle variant for normal play with a light touch of dread |
| **Performance** | The Lost Tape look without the expensive extras, for more FPS |
| **Classic Horror** | The old look: vanilla block light, no ray tracing, reflections or new skies |

### Settings

All options are adjustable in game under Shader Pack Settings, grouped into seven screens. English and German localization are included.

| Screen | Options |
|---|---|
| Ray Tracing & Reflections | Colored light with shadows on/off, block light strength, shadow quality and softness, how many lamps get their own shadow, global illumination with strength and resolution, light color intensity, player torch shadow, flickering flames, lamp light shafts and strength, reflections on/off and strength |
| The End | New End sky and mood, ender eye, drifting sparks and ground mist |
| Atmosphere & Fog | Fog density, fog start distance, sky fog, breathing fog, darkness, night brightness (moonlight), torch brightness, sky gloom, sun/moon toggles, size and brightness, dark room strength, water opacity, new Overworld sky |
| Shadows & Light Shafts | Shadows on/off, strength, softness, anti-flicker bias, resolution, distance, sun path tilt, light shafts, shaft strength, shadow streak contrast, quality, sun and moon rays, volumetric fog and density, volumetric lamp light and strength, contact shadows (SSAO) and strength |
| Retro / PSX | Vertex snap, snap resolution, snap on mobs, pixelation, pixel size, dithering, color depth |
| Color Grade | Saturation, tint color (sepia, sickly green, cold blue), tint strength, contrast, faded blacks |
| Analog Overlay | Film grain, vignette, chromatic aberration, scanlines, analog flicker, VHS wobble |

### Requirements

| | |
|---|---|
| Minecraft | 1.16.5 to 26.x |
| Shader loader | [Iris](https://modrinth.com/mod/iris) (Fabric/Quilt/NeoForge) or [Oculus](https://modrinth.com/mod/oculus) (Forge) |
| OptiFine | Not required, untested |
| GPU | OpenGL 4.3 or newer, no macOS. Dedicated GPU recommended, tested on an RTX 3060 |

To install, drop `Lost_Tape_v#.#.zip` into `.minecraft/shaderpacks/` and select it under Options, Video Settings, Shader Packs.

### How it works

Lost Tape uses the OptiFine shader format that Iris and Oculus support. The gbuffers programs apply lightmap shaping, a gamma darkness curve with a separately sampled block-light exemption, plus optional PSX vertex snapping in clip space. The shadow and deferred passes use GLSL 430.

With Iris, the shadow pass also writes every block into a voxel map with its shape, and compute passes collect the light sources around the player. The `deferred` pass shades the opaque scene: sun shadows from a distortion-warped shadow map, SSAO, raytraced block light and the breathing fog. Lamp light is traced at half resolution, bounced light at a selectable resolution and collected over many frames, both scaled up along the surfaces so textures stay sharp. Two further passes smooth the traced light and add reflections. Water and glass then blend over the fogged scene and fog themselves at their own distance, so fog behind glass matches the fog beside it. Light shafts, volumetric fog and lamp glow follow in `composite` and are smoothed in `composite1`.

The `final` pass handles the analog grade: black lift, contrast, desaturation, tint, ordered-dither color quantization, grain, scanlines, flicker, vignette and chromatic aberration. The Nether and End are detected at runtime from the fog color and get their own fog density and base brightness.
