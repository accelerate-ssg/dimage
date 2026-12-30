## GIF: the size is the logical screen in the header. It is animated when
## a second image follows the first, so the blocks are walked, skipping
## image data by its sub-block lengths, until a second image, the trailer
## or the read limit. If the limit comes first, the NETSCAPE looping
## extension, which animated GIFs carry before their first frame, decides.
## A file that ends, or holds junk, where the next block should be is read
## as having the images seen so far: browsers show such files, and old
## sites have them.
##
## Reference: GIF89a specification.

import common

const
  signature87* = "GIF87a"
  signature89* = "GIF89a"
  max_blocks = 100_000

proc skip_sub_blocks( source: var Source, offset: var int64 ) =
  ## Steps over a chain of data sub-blocks and its zero terminator.
  while true: # ends: each step reads at least one byte of the budget
    let length = u8( source.read( offset, 1 ), 0 )
    offset += 1 + length
    if length == 0:
      return

proc read_gif*( source: var Source ): Image =
  if not ( source.starts_with( signature87 ) or source.starts_with( signature89 )):
    fail "not a GIF: no GIF signature"
  let header = source.read( 0, 13 )
  let width = u16le( header, 6 )
  let height = u16le( header, 8 )
  let flags = u8( header, 10 )
  var offset = 13'i64
  if ( flags and 0x80 ) != 0:
    offset += 3 * ( 2 shl ( flags and 7 ))
  var images = 0
  var loops = false
  try:
    for _ in 0 ..< max_blocks:
      if offset >= source.size and images == 1:
        return sized( Format.GIF, width, height ) # no trailer
      let introducer = u8( source.read( offset, 1 ), 0 )
      offset += 1
      case introducer
      of 0x2C: # image descriptor
        images += 1
        if images == 2:
          return sized( Format.GIF, width, height, animated = true )
        let local = u8( source.read( offset, 9 ), 8 )
        offset += 9
        if ( local and 0x80 ) != 0:
          offset += 3 * ( 2 shl ( local and 7 ))
        offset += 1 # LZW minimum code size
        source.skip_sub_blocks( offset )
      of 0x21: # extension
        let label = source.read( offset, 1 )
        offset += 1
        if label == "\xFF" and offset + 12 <= source.size and
           source.read( offset, 12 ) == "\x0BNETSCAPE2.0":
          loops = true
        source.skip_sub_blocks( offset )
      of 0x3B: # trailer
        if images == 0:
          fail "damaged GIF: no image"
        return sized( Format.GIF, width, height )
      else:
        if images == 1:
          return sized( Format.GIF, width, height ) # junk after the image
        fail "damaged GIF: unknown block " & $introducer
    fail "damaged GIF: too many blocks"
  except ReadLimit as error:
    if images == 0:
      raise error
    sized( Format.GIF, width, height, animated = loops )
