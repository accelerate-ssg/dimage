## ICO and CUR: recognised from the icon directory header. Their size is
## not read: an icon holds several images of different sizes.

import common

proc read_ico*( source: var Source ): Image =
  let header = source.read( 0, 6 )
  if u16le( header, 0 ) != 0 or u16le( header, 2 ) notin [1, 2] or u16le( header, 4 ) == 0:
    fail "not an ICO: no icon directory header"
  let count = u16le( header, 4 )
  let entries = source.read( 6, 16 * count )
  for i in 0 ..< count:
    if u32le( entries, 16 * i + 12 ) + u32le( entries, 16 * i + 8 ) > source.size:
      fail "file is truncated"
  Image( format: Format.ICO )
