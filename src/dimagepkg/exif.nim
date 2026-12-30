## EXIF orientation, read from the TIFF structure of an EXIF block, and
## applied to a size. JPEG, PNG (eXIf) and WebP (EXIF) carry it.
##
## Reference: CIPA DC-008 (EXIF 2.3), TIFF 6.0.

import common

const
  header* = "Exif\0\0" ## precedes the TIFF structure in JPEG, often in WebP
  orientation_tag = 0x0112

proc orientation*( data: string, start = 0 ): int =
  ## The orientation (1-8) in the TIFF structure at `data[start .. ^1]`; 1
  ## when it is absent or unreadable. Damage here never fails a read: the
  ## size is still right, only unrotated.
  try:
    if data.len < start + 8:
      return 1
    let little = case data[start ..< start + 2]
      of "II": true
      of "MM": false
      else: return 1
    template u16( o: int64 ): int =
      if little: u16le( data, start + int( o )) else: u16be( data, start + int( o ))
    template u32( o: int64 ): int64 =
      if little: u32le( data, start + int( o )) else: u32be( data, start + int( o ))
    if u16( 2 ) != 42:
      return 1
    let ifd = u32( 4 )
    if ifd < 8 or ifd > data.len - start:
      return 1
    for i in 0 ..< u16( ifd ):
      let entry = ifd + 2 + i * 12
      if u16( entry ) == orientation_tag:
        let value = u16( entry + 8 ) # a SHORT, stored left-justified
        return if value in 1 .. 8: value else: 1
    1
  except FormatError:
    1

proc oriented*( image: Image, orientation: int ): Image =
  ## `image` as displayed: orientations 5 to 8 turn it a quarter, so swap
  ## its width and height. The others mirror it or turn it a half.
  result = image
  if orientation in 5 .. 8:
    swap( result.width, result.height )
