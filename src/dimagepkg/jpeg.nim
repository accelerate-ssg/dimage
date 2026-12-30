## JPEG: the size comes from the first start-of-frame (SOFn) segment, the
## rotation from the EXIF orientation in an APP1 segment before it.
## Segments are skipped by their length, so only their headers are read.
##
## Reference: ITU T.81 annex B (markers).

import common, exif

const
  signature* = "\xFF\xD8\xFF"
  max_segments = 4096

proc is_start_of_frame( marker: int ): bool =
  # C4 (DHT), C8 (JPG extension) and CC (DAC) are not frames.
  marker in 0xC0 .. 0xCF and marker notin [0xC4, 0xC8, 0xCC]

proc read_jpeg*( source: var Source ): Image =
  if not source.starts_with( signature ):
    fail "not a JPEG: no start-of-image marker"
  var offset = 2'i64
  var orientation = 1
  for _ in 0 ..< max_segments:
    if source.read( offset, 1 ) != "\xFF":
      fail "damaged JPEG: expected a marker at " & $offset
    # Any number of 0xFF fill bytes may precede the marker code.
    var marker = 0xFF
    while marker == 0xFF:
      offset += 1
      marker = u8( source.read( offset, 1 ), 0 )
    offset += 1
    case marker
    of 0x01, 0xD0 .. 0xD7:
      continue # stand-alone markers, no length
    of 0xD9:
      fail "damaged JPEG: end of image before any frame"
    of 0xDA:
      fail "damaged JPEG: scan data before any frame"
    else:
      discard
    let length = u16be( source.read( offset, 2 ), 0 )
    if length < 2:
      fail "damaged JPEG: segment length " & $length
    if is_start_of_frame( marker ):
      let frame = source.read( offset, 7 )
      let height = u16be( frame, 3 )
      let width = u16be( frame, 5 )
      if height == 0:
        fail "JPEG height is defined later in the file (DNL), not read"
      return sized( Format.JPEG, width, height ).oriented( orientation )
    if marker == 0xE1 and orientation == 1 and length >= 2 + exif.header.len + 8:
      let body = source.read( offset + 2, length - 2 )
      if body[0 ..< exif.header.len] == exif.header:
        orientation = exif.orientation( body, exif.header.len )
    offset += length
  fail "damaged JPEG: no frame within " & $max_segments & " segments"
