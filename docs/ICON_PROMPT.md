# Logo and icon prompt

The current logo is drawn as `assets/logo.svg` (a capture frame, a trail of pixels, one coral
"marked" pixel). `python3 scripts/make-icons.py` makes the Mac and Windows icon files from it.
This prompt is for asking an image generator for alternatives.

## Main prompt

Copy everything in the box.

```
Design a macOS app icon for "Pixmark", a screenshot and annotation app.

Concept: four white rounded corner brackets forming a capture frame. Inside it, a
diagonal trail of small rounded squares (pixels) climbs from the lower left to the
upper right, growing and becoming more opaque as it goes, and ends in one larger
coral pixel: the spot that has been marked.

Shape and layout:
- Canvas exactly 1024 x 1024 pixels, PNG.
- A single rounded square (macOS style, soft continuous corners, corner radius
  about 185 px), 824 x 824 px, centred.
- Everything outside the rounded square is fully transparent.
- The pixel trail is centred inside the brackets.

Style:
- Modern macOS icon: clean, with gentle depth and one soft light from the top.
- Background: smooth diagonal gradient from teal (#14C8B4) at the top left through
  blue (#2F7BEA) to indigo (#5B3FD6) at the bottom right.
- Brackets: thick, white, rounded ends.
- Accent: coral (#FF6B57) used only for the last pixel.

Rules:
- No text, letters or numbers.
- No camera, lens, scissors, cursor arrow or magnifying glass.
- Must stay recognisable at 32 x 32 pixels: few shapes, strong contrast, no thin
  details.
- Original artwork only. Do not imitate any existing app icon or brand.
```

## Follow-up prompts

- "Show 4 variations that differ in the shape of the pixel trail."
- "Make the brackets and pixels 15% larger and remove any fine detail."
- "Preview this at 128, 64 and 32 pixels and simplify whatever disappears."
- "Export the final version as a 1024 x 1024 PNG with a transparent background."

## Use a new icon

1. Check the file is 1024 x 1024 and that the area outside the rounded square is really
   transparent (a painted checkerboard is not transparency).
2. Save it as `assets/logo-1024.png` and run `python3 scripts/make-icons.py`.
3. Run `bash mac/build.sh`. If Finder still shows the old icon, log out and in again.

Before publishing, do a reverse image search on the final icon, and read the current
terms of the tool that generated it about commercial use.
