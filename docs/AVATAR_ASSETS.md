# Offline DiceBear avatar catalog

P2-A uses a fixed pack of 12 avatars generated from the official DiceBear 11.2.0 packages. Dogs, Cats and Pixel Art are all by DiceBear and their installed style definitions explicitly identify CC0 1.0. See https://www.dicebear.com/licenses/ and https://creativecommons.org/publicdomain/zero/1.0/. The DiceBear software itself is MIT licensed; the generator is development-only and no generator software is distributed in the app. The hosted API is not used (its free tier is for non-commercial use). Keep the style license review separate from the software license.

The generated PNGs are embedded in `lib/dicebear_avatar_assets.dart`, encoded in base64 so all supported Flutter builds share the same images without extra asset or renderer dependencies. Twelve 96x96 PNGs total 50,759 bytes before base64 encoding. They are decoded on demand via cached MemoryImage objects. No profile name, ID, seed, or region leaves the device. Existing Isme/Latte/Mocha/Milo avatar IDs remain compatible.

## Reproduction

Use Node.js 24 and install the following exact development-only npm packages in a temporary directory outside the application repository: @dicebear/core@11.2.0, @dicebear/styles@11.2.0, @resvg/resvg-js@2.6.2. Import Avatar and Style from @dicebear/core, the selected definition from @dicebear/styles/<style>.json (JSON import), and Resvg from @resvg/resvg-js. Check definition.meta.license.name is CC0 1.0. Construct `new Avatar(new Style(definition), {seed, size:96, backgroundColor:[background]})`, then rasterize its toString() SVG with `new Resvg(svg).render().asPng()`. Store the PNG as base64 under the stable ID, without changing profile IDs.

| Stable ID | Style | Seed | Background hex |
| --- | --- | --- | --- |
| isme | dogs | Isme | ff8617 |
| latte | dogs | Latte | d7b8a0 |
| mocha | dogs | Mocha | 877cb1 |
| milo | dogs | Milo | 94b99a |
| cat-1 | cats | Cleo | e5b7d0 |
| cat-2 | cats | Luna | a4cce3 |
| cat-3 | cats | Pepper | d7b7a2 |
| cat-4 | cats | Mochi | bed7b2 |
| pixel-1 | pixel-art | Nova | f2c56d |
| pixel-2 | pixel-art | Kai | a0c8dc |
| pixel-3 | pixel-art | Rin | d1b5e8 |
| pixel-4 | pixel-art | Alex | b9d3af |

If expanding the catalog, review each specific style's license and keep bounded local image sizes. Do not automatically incorporate every style or call a hosted API at runtime.
