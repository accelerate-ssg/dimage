## PNG and APNG: the size comes from IHDR, which must be the first chunk.
## The chunks up to the first IDAT are walked by their lengths; an acTL
## chunk among them that announces more than one frame makes it animated,
## and an eXIf chunk among them can rotate it.
##
## References: PNG specification (third edition), sections 5 and 11.3.6.

import common, exif

const
  signature* = "\x89PNG\r\n\x1A\n"
  max_chunks = 4096
  max_exif_bytes = 256 * 1024

proc read_png*( source: var Source ): Image =
  if not source.starts_with( signature ):
    fail "not a PNG: no PNG signature"
  let header = source.read( 8, 25 ) # length, "IHDR", 13 bytes, CRC
  if header[4 ..< 8] != "IHDR" or u32be( header, 0 ) != 13:
    fail "damaged PNG: first chunk is not IHDR"
  let width = u32be( header, 8 )
  let height = u32be( header, 12 )
  var animated = false
  var orientation = 1
  var offset = 33'i64
  for _ in 0 ..< max_chunks:
    let chunk = source.read( offset, 8 )
    let length = u32be( chunk, 0 )
    let kind = chunk[4 ..< 8]
    if length > 0x7FFF_FFFF:
      fail "damaged PNG: chunk length out of range"
    if offset + 12 + length > source.size:
      fail "file is truncated"
    case kind
    of "IDAT":
      return sized( Format.PNG, width, height, animated ).oriented( orientation )
    of "IEND":
      fail "damaged PNG: no image data"
    of "acTL":
      if length >= 8:
        animated = u32be( source.read( offset + 8, 4 ), 0 ) > 1
    of "eXIf":
      if length <= max_exif_bytes:
        orientation = exif.orientation( source.read( offset + 8, int( length )))
    else:
      discard
    offset += 12 + length
  fail "damaged PNG: no image data within " & $max_chunks & " chunks"
