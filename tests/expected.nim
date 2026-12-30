## The fixtures in tests/examples and what probe must answer for each.

import dimage

type Expected* = object
  file*: string
  format*: Format
  width*, height*: int # 0 when the format has no size
  animated*: bool

proc e( file: string, format: Format, width, height: int, animated = false ): Expected =
  Expected( file: file, format: format, width: width, height: height, animated: animated )

const examples* = "tests/examples/"

const fixtures* = [
  e( "still.jpg", Format.JPEG, 60, 40 ),
  e( "normal.jpg", Format.JPEG, 512, 256 ),
  e( "orientation-1.jpg", Format.JPEG, 60, 40 ),
  e( "orientation-2.jpg", Format.JPEG, 60, 40 ), # mirrored
  e( "orientation-3.jpg", Format.JPEG, 60, 40 ), # half turn
  e( "orientation-4.jpg", Format.JPEG, 60, 40 ),
  e( "orientation-5.jpg", Format.JPEG, 40, 60 ),
  e( "orientation-6.jpg", Format.JPEG, 40, 60 ), # quarter turn
  e( "orientation-7.jpg", Format.JPEG, 40, 60 ),
  e( "orientation-8.jpg", Format.JPEG, 40, 60 ),
  e( "still.png", Format.PNG, 60, 40 ),
  e( "normal.png", Format.PNG, 512, 256 ),
  e( "animated.png", Format.PNG, 60, 40, animated = true ),
  e( "orientation-6.png", Format.PNG, 40, 60 ), # eXIf
  e( "still.gif", Format.GIF, 60, 40 ),
  e( "normal.gif", Format.GIF, 512, 256 ),
  e( "animated.gif", Format.GIF, 60, 40, animated = true ),
  e( "still-lossy.webp", Format.WebP, 60, 40 ),
  e( "normal.webp", Format.WebP, 512, 256 ),
  e( "still-lossless.webp", Format.WebP, 60, 40 ),
  e( "lossless.webp", Format.WebP, 512, 256 ),
  e( "still-extended.webp", Format.WebP, 60, 40 ),
  e( "animated.webp", Format.WebP, 60, 40, animated = true ),
  e( "orientation-6.webp", Format.WebP, 40, 60 ), # EXIF chunk
  e( "still.avif", Format.AVIF, 60, 40 ),
  e( "normal.avif", Format.AVIF, 512, 256 ),
  e( "rotated.avif", Format.AVIF, 40, 60 ),
  e( "thumbnail.avif", Format.AVIF, 60, 40 ),
  e( "grid-96x64.avif", Format.AVIF, 96, 64 ),
  e( "animated.avif", Format.AVIF, 60, 40, animated = true ),
  e( "still.heic", Format.HEIC, 60, 40 ),
  e( "normal.heic", Format.HEIC, 512, 256 ),
  e( "rotated.heic", Format.HEIC, 40, 60 ),
  e( "grid-96x64.heic", Format.HEIC, 96, 64 ),
  e( "sequence.heic", Format.HEIC, 1920, 1080, animated = true ),
  e( "accelerate.svg", Format.SVG, 0, 0 ),
  e( "icon.ico", Format.ICO, 0, 0 ),
]

proc matches*( answer: Probe, expected: Expected ): bool =
  answer.readable and answer.format == expected.format and
    answer.has_size == ( expected.width > 0 ) and
    answer.width == expected.width and answer.height == expected.height and
    answer.animated == expected.animated

proc extension_for*( format: Format ): string =
  case format
  of Format.JPEG: ".jpg"
  of Format.PNG: ".png"
  of Format.GIF: ".gif"
  of Format.WebP: ".webp"
  of Format.AVIF: ".avif"
  of Format.HEIC: ".heic"
  of Format.SVG: ".svg"
  of Format.ICO: ".ico"
