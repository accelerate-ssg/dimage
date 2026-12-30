## AVIF and HEIC: both are HEIF files, ISO base media boxes, and one reader
## serves both. The brands in `ftyp` say which it is.
##
## Still images live in the `meta` box. The size reported is that of the
## primary item (`pitm`), from the `ispe` property associated with it in
## `ipma`; a thumbnail, a tile or an alpha plane is a different item and is
## never taken. A grid is an item of its own whose `ispe` is the size of the
## whole picture. Then the properties that change the displayed size are
## applied in the order the item lists them: `clap` crops, `irot` by 90 or
## 270 degrees swaps width and height, `imir` changes neither.
##
## Image sequences live in the `moov` box, as tracks; a still image has
## none, so a file with a `moov` box is animated. If it has no primary item
## as well, the size is that of its first picture or video track, from
## `tkhd`.
##
## The top-level boxes are walked by their sizes; only `ftyp`, `meta` and
## the start of `moov` are read.
##
## References: ISO/IEC 14496-12 (boxes), ISO/IEC 23008-12 (HEIF),
## AV1 Image File Format (AVIF).

import common

const
  max_boxes = 4096
  max_meta_bytes = 1024 * 1024
  max_moov_bytes = 256 * 1024
  avif_brands = ["avif", "avis"]
  heif_brands = ["heic", "heix", "heim", "heis", "hevc", "hevx",
                 "mif1", "mif2", "msf1", "miaf"]

type
  Box = object
    kind: string
    body: int ## offset of the contents, after the header
    stop: int ## offset just past the box

iterator boxes( data: string, start, stop: int, partial = false ): Box =
  ## The boxes in `data[start ..< stop]`. With `partial`, the data may have
  ## been cut short, and a box running past it is cut to what is there;
  ## otherwise that is damage.
  var offset = start
  var count = 0
  while offset + 8 <= stop:
    count += 1
    if count > max_boxes:
      fail "damaged HEIF: too many boxes"
    var size = u32be( data, offset )
    var header = 8
    if size == 1:
      size = u64be( data, offset + 8 )
      header = 16
    elif size == 0:
      size = stop - offset
    if size < header:
      fail "damaged HEIF: box size " & $size
    if size > stop - offset: # not offset + size: that can overflow
      if not partial:
        fail "damaged HEIF: box runs past its parent"
      size = stop - offset
    yield Box( kind: data.tag( offset + 4 ), body: offset + header,
               stop: offset + int( size ))
    offset += int( size )

proc child( data: string, parent: Box, kind: string, skip = 0, partial = false ): Box =
  ## The first child of `parent` of type `kind`, after `skip` bytes of
  ## fields; a Box with an empty kind when there is none.
  for box in boxes( data, parent.body + skip, parent.stop, partial ):
    if box.kind == kind:
      return box

proc item_id( data: string, offset, version: int ): int64 =
  if version == 0: int64( u16be( data, offset )) else: u32be( data, offset )

proc read_primary( data: string, meta: Box, format: Format ): Image =
  ## The displayed size of the primary item described by `meta`.
  let pitm = data.child( meta, "pitm", skip = 4 )
  if pitm.kind == "":
    fail "damaged HEIF: no primary item"
  let primary = item_id( data, pitm.body + 4, u8( data, pitm.body ))
  let iprp = data.child( meta, "iprp", skip = 4 )
  if iprp.kind == "":
    fail "damaged HEIF: no item properties"
  let ipco = data.child( iprp, "ipco" )
  if ipco.kind == "":
    fail "damaged HEIF: no item property container"
  var properties: seq[Box]
  for box in boxes( data, ipco.body, ipco.stop ):
    properties.add box

  # The 1-based property indices associated with the primary item, in order.
  var associated: seq[int]
  for ipma in boxes( data, iprp.body, iprp.stop ):
    if ipma.kind != "ipma": continue
    let version = u8( data, ipma.body )
    let wide = ( u8( data, ipma.body + 3 ) and 1 ) != 0
    let entries = u32be( data, ipma.body + 4 )
    var offset = ipma.body + 8
    for _ in 0'i64 ..< entries:
      if offset >= ipma.stop:
        fail "damaged HEIF: item property associations run short"
      let item = item_id( data, offset, version )
      offset += ( if version == 0: 2 else: 4 )
      let count = u8( data, offset )
      offset += 1
      for _ in 0 ..< count:
        let index =
          if wide: u16be( data, offset ) and 0x7FFF
          else: u8( data, offset ) and 0x7F
        offset += ( if wide: 2 else: 1 )
        if item == primary and index > 0:
          associated.add index
      if offset > ipma.stop:
        fail "damaged HEIF: item property associations run short"

  var width, height = -1'i64
  for index in associated:
    if index > properties.len:
      fail "damaged HEIF: property index out of range"
    let property = properties[index - 1]
    case property.kind
    of "ispe":
      width = u32be( data, property.body + 4 )
      height = u32be( data, property.body + 8 )
    of "clap":
      if width >= 0:
        let width_d = u32be( data, property.body + 4 )
        let height_d = u32be( data, property.body + 12 )
        if width_d <= 0 or height_d <= 0:
          fail "damaged HEIF: clean aperture divides by zero"
        width = u32be( data, property.body ) div width_d
        height = u32be( data, property.body + 8 ) div height_d
    of "irot":
      if ( u8( data, property.body ) and 1 ) == 1:
        swap( width, height )
    else:
      discard
  if width < 0:
    fail "damaged HEIF: primary item has no size (ispe)"
  sized( format, width, height )

proc read_track( data: string, moov: Box ): tuple[found: bool, width, height: int64] =
  ## The size of the first picture or video track in `moov`.
  for trak in boxes( data, moov.body, moov.stop, partial = true ):
    if trak.kind != "trak": continue
    let mdia = data.child( trak, "mdia", partial = true )
    if mdia.kind == "": continue
    let hdlr = data.child( mdia, "hdlr", partial = true )
    if hdlr.kind == "" or data.tag( hdlr.body + 8 ) notin ["pict", "vide"]:
      continue
    let tkhd = data.child( trak, "tkhd", partial = true )
    if tkhd.kind == "": continue
    let at = tkhd.body + ( if u8( data, tkhd.body ) == 1: 88 else: 76 )
    return ( true, u32be( data, at ) shr 16, u32be( data, at + 4 ) shr 16 )

proc read_heif*( source: var Source ): Image =
  if not source.starts_with( "ftyp", 4 ):
    fail "not AVIF or HEIC: no ftyp box"
  var meta, moov: Box
  var meta_data, moov_data: string
  var format: Format
  var offset = 0'i64
  var count = 0
  while offset < source.size:
    count += 1
    if count > max_boxes:
      fail "damaged HEIF: too many boxes"
    var header = source.read( offset, min( 16'i64, source.size - offset ).int )
    var size = u32be( header, 0 )
    var length = 8
    if size == 1:
      size = u64be( header, 8 )
      length = 16
    elif size == 0:
      size = source.size - offset
    if size < length:
      fail "damaged HEIF: box size " & $size
    if size > source.size - offset: # not offset + size: that can overflow
      fail "file is truncated"
    let kind = header.tag( 4 )
    if count == 1:
      if kind != "ftyp" or size > 4096:
        fail "not AVIF or HEIC: no ftyp box"
      let ftyp = source.read( offset + length, int( size ) - length )
      var brands: seq[string]
      for at in countup( 0, ftyp.len - 4, 4 ):
        if at != 4: brands.add ftyp[at ..< at + 4] # skip minor version
      var found = false
      for brand in brands:
        if brand in avif_brands:
          format = Format.AVIF; found = true; break
      if not found:
        for brand in brands:
          if brand in heif_brands:
            format = Format.HEIC; found = true; break
      if not found:
        fail "not AVIF or HEIC: no known brand"
    elif kind == "meta" and meta.kind == "":
      if size > max_meta_bytes:
        fail "damaged HEIF: meta box is implausibly large"
      meta_data = source.read( offset, int( size ))
      meta = Box( kind: kind, body: length, stop: int( size ))
    elif kind == "moov" and moov.kind == "":
      let take = int( min( size, max_moov_bytes ))
      moov_data = source.read( offset, take )
      moov = Box( kind: kind, body: length, stop: take )
    offset += size

  # Still HEIF images never have a movie box: it holds the sequence.
  let animated = moov.kind != ""
  if meta.kind != "" and meta_data.child( meta, "pitm", skip = 4 ).kind != "":
    result = read_primary( meta_data, meta, format )
    result.animated = animated
  elif animated:
    let track = read_track( moov_data, moov )
    if not track.found:
      fail "damaged HEIF: no primary item and no image track"
    result = sized( format, track.width, track.height, animated = true )
  else:
    fail "damaged HEIF: no primary item and no image sequence"
