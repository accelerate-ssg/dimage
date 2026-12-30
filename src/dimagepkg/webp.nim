## WebP: a RIFF file whose first chunk says which form it is.
##
## - `VP8 ` lossy: the size is in the key frame header, after its start code.
## - `VP8L` lossless: two 14-bit sizes minus one, after the 0x2F signature.
## - `VP8X` extended: the canvas size, two 24-bit sizes minus one, and a
##   flag byte whose bit 1 says the file is animated.
##
## Reference: RFC 9649.

import std/strutils
import common

const
  riff* = "RIFF"
  webp* = "WEBP"

proc read_webp*( source: var Source ): Image =
  if not ( source.starts_with( riff ) and source.starts_with( webp, 8 )):
    fail "not a WebP: no RIFF WEBP header"
  let header = source.read( 0, 30 )
  if u32le( header, 4 ) + 8 > source.size:
    fail "file is truncated"
  case header[12 ..< 16]
  of "VP8 ":
    if header[23 ..< 26] != "\x9D\x01\x2A":
      fail "damaged WebP: no VP8 key frame start code"
    sized( Format.WebP, u16le( header, 26 ) and 0x3FFF, u16le( header, 28 ) and 0x3FFF )
  of "VP8L":
    if u8( header, 20 ) != 0x2F:
      fail "damaged WebP: no VP8L signature"
    let bits = u32le( header, 21 )
    sized( Format.WebP, ( bits and 0x3FFF ) + 1, (( bits shr 14 ) and 0x3FFF ) + 1 )
  of "VP8X":
    let animated = ( u8( header, 20 ) and 0x02 ) != 0
    sized( Format.WebP, u24le( header, 24 ) + 1, u24le( header, 27 ) + 1, animated )
  else:
    fail "damaged WebP: unknown chunk " & header[12 ..< 16].escape
