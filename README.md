# dimage

Pure Nim, no dependencies outside the standard library. For an image file
dimage answers three questions without decoding it: **what is it, how large
is it as displayed, and is it animated.** It reads only the file's headers,
never more than 4 MiB (`max_read_bytes`) however large the file is, and
usually a few kilobytes.

Needs Nim 2.4.4 or later. Safe to call from several threads at once: there
is no shared mutable state.

## API

```nim
import dimage

let image = probe( "photos/beach.jpg" )
if image.readable:
  echo image.format              # Format.JPEG
  echo image.width, "x", image.height
  echo image.animated
  echo image.source              # FormatSource.Extension or .Detection
  echo image.format.mime_type    # "image/jpeg"
else:
  echo image.reason              # why it could not be read
```

`probe( path ): Probe` never raises. A `Probe` is a variant object:

| field        | when            | meaning |
|--------------|-----------------|---------|
| `readable`   | always          | false when the file could not be read |
| `bytes_read` | always          | how much of the file was read |
| `format`     | readable        | `JPEG`, `PNG`, `GIF`, `WebP`, `AVIF`, `HEIC`, `SVG` or `ICO` |
| `has_size`   | readable        | false for SVG and ICO, whose size is not read |
| `width`, `height` | readable   | displayed size in pixels, after any rotation the file asks for; 0 without a size |
| `animated`   | readable        | true for animated GIF, APNG, animated WebP and AVIF or HEIC sequences |
| `source`     | readable        | `Extension` or `Detection`: see below |
| `reason`     | not readable    | what went wrong, with both reasons when the fallback was tried |

`$probe` gives a short line such as `gif 60x40 animated`, and
`mime_type( format )` the MIME type. APNG is `Format.PNG` with `animated`
set, and an AVIF sequence is `Format.AVIF`.

The command-line program prints one line per file and exits with 1 if any
file was unreadable:

```
$ dimage tests/examples/rotated.heic tests/examples/animated.webp
tests/examples/rotated.heic: heic 40x60
tests/examples/animated.webp: webp 60x40 animated
```

## How the format is chosen

1. The file's extension picks the reader. This is the fast path.
2. Every reader checks its format's signature first, so a reader given
   another format's bytes fails cleanly instead of answering wrongly.
3. Only when that reader fails, or the extension is unknown or missing, is
   the format detected from the first bytes of the content and the reader
   for that tried. The answer's `source` is then `Detection`. If the
   content asks for the same reader that already failed, it is not tried
   again.
4. If that fails too, the answer is unreadable, with both reasons.

Extensions: `jpg jpeg jpe jfif pjpeg pjp`, `png apng`, `gif`, `webp`,
`avif avifs heic heics heif heifs hif`, `svg`, `ico cur`, in any case.

## Formats

- **JPEG**: the size from the first start-of-frame segment, segments before
  it skipped by their lengths. The EXIF orientation in APP1 is applied:
  orientations 5 to 8 (the quarter turns, mirrored or not) swap width and
  height. Damaged EXIF is ignored, not fatal.
- **PNG and APNG**: the size from `IHDR`. The chunks up to the first `IDAT`
  are walked; animated when an `acTL` among them announces more than one
  frame (a one-frame APNG shows as a still image). An `eXIf` chunk among
  them rotates it as in JPEG.
- **GIF**: the size of the logical screen. Animated when a second image
  follows the first. The blocks are walked until the second image, the
  trailer or the read limit; if a first frame alone is larger than the read
  limit, a NETSCAPE looping extension before it decides. A file that ends,
  or holds junk, after its first image is read as a still image.
- **WebP**: lossy (`VP8 `), lossless (`VP8L`) and extended (`VP8X`) forms.
  Extended files give the canvas size, their animation flag, and the
  rotation of their `EXIF` chunk.
- **AVIF and HEIC**: one reader for both, walking the box structure. The
  size is the primary item's (`pitm`), from its `ispe` property: never a
  thumbnail's, a tile's or an alpha plane's. A grid of tiles is reported
  at the size of the whole picture. `clap` (crop) and `irot` are applied;
  `imir` changes no size. A file with a movie box (`moov`), which holds
  an image sequence, is animated; if it has no primary item, the size is
  that of its first picture or video track (`tkhd`).
  The brands in `ftyp` decide between AVIF and HEIC.
- **SVG and ICO**: recognised, and readable, with no size.

Anything else is unreadable with a reason, never a guess. Every length and
offset in a file is treated as hostile: reads are bounded by the file and
the read limit, loops by counts, and no allocation follows a number in a
header beyond the 1 MiB cap on a HEIF `meta` box.

## Limits

- A file cut short is unreadable for AVIF, HEIC, WebP and ICO, whose
  readers check the file is as long as its structure says. JPEG, PNG, GIF
  and SVG readers stop once they have their answer, so a file cut after
  that point (after the frame header, the first `IDAT`, the second frame)
  is still read, with the size it would have had. An animated GIF cut
  between its first two frames reads as a still image.
- A JPEG whose height is given later in a DNL segment is unreadable.
- The rotation in a HEIF track's matrix (`tkhd`) is not applied.
- EXIF orientation is applied in JPEG, PNG and WebP, as libvips applies
  it; in AVIF and HEIC only `irot` counts. Browsers may differ for PNG and
  WebP.
- For SVG and ICO no size is read: an SVG scales, an icon holds several.
- Not read: JPEG 2000, JPEG XL, BMP, TIFF.

## Tests

```
nimble test
```

`tests/make_fixtures.sh` rebuilds the generated fixtures in
`tests/examples` (it needs ImageMagick, ffmpeg, libheif, libvips and Python).
