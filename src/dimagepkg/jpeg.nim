## JPEG: the size comes from the first start-of-frame (SOFn) segment, the
## rotation from the EXIF orientation tag in an APP1 segment before it.
## Segments are skipped by their length, so only their headers are read.
##
## References: ITU T.81 annex B (markers), CIPA DC-008 / TIFF 6.0 (EXIF).

import common

const
  signature* = "\xFF\xD8\xFF"
  max_segments = 4096
  exif_header = "Exif\0\0"
  orientation_tag = 0x0112

proc is_start_of_frame( marker: int ): bool =
  # C4 (DHT), C8 (JPG extension) and CC (DAC) are not frames.
  marker in 0xC0 .. 0xCF and marker notin [0xC4, 0xC8, 0xCC]

proc exif_orientation( data: string ): int =
  ## The orientation (1-8) in an EXIF block, the TIFF structure after the
  ## "Exif\0\0" header; 1 when it is absent or unreadable. Damage here
  ## never fails the whole read: the size is still right, only unrotated.
  try:
    let tiff = exif_header.len
    if data.len < tiff + 8:
      return 1
    let little = case data[tiff ..< tiff + 2]
      of "II": true
      of "MM": false
      else: return 1
    template u16( o: int ): int =
      if little: u16le( data, tiff + o ) else: u16be( data, tiff + o )
    template u32( o: int ): int64 =
      if little: u32le( data, tiff + o ) else: u32be( data, tiff + o )
    if u16( 2 ) != 42:
      return 1
    let ifd = u32( 4 )
    if ifd < 8 or ifd > data.len:
      return 1
    let count = u16( int( ifd ))
    for i in 0 ..< count:
      let entry = int( ifd ) + 2 + i * 12
      if tiff + entry + 12 > data.len:
        return 1
      if u16( entry ) == orientation_tag:
        let value = u16( entry + 8 ) # SHORT, stored left-justified
        return if value in 1 .. 8: value else: 1
    1
  except FormatError:
    1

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
      if orientation in 5 .. 8:
        return sized( Format.JPEG, height, width )
      return sized( Format.JPEG, width, height )
    if marker == 0xE1 and orientation == 1 and length >= 2 + exif_header.len + 8:
      let body = source.read( offset + 2, length - 2 )
      if body.len >= exif_header.len and body[0 ..< exif_header.len] == exif_header:
        orientation = exif_orientation( body )
    offset += length
  fail "damaged JPEG: no frame within " & $max_segments & " segments"
