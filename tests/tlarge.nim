## Large files: the read stays within max_read_bytes, whatever the size of
## the file or of the structures in it. The files are made here, not kept.

import std/[os, strutils, unittest]
import dimage, expected

const large = 64 * 1024 * 1024

let scratch = get_temp_dir() / "dimage-large-" & $get_current_process_id()
create_dir( scratch )

proc be32( value: int ): string =
  for shift in [24, 16, 8, 0]: result.add char(( value shr shift ) and 0xFF )

proc make( name, head: string, filler: char = '\0', tail = "" ): string =
  ## A file of `head`, `large` bytes of `filler`, then `tail`.
  result = scratch / name
  var file = open( result, fm_write )
  file.write head
  let chunk = filler.repeat( 1024 * 1024 )
  for _ in 0 ..< large div chunk.len: file.write chunk
  file.write tail
  file.close()

suite "large files":
  test "a JPEG followed by a great deal of data":
    let path = make( "large.jpg", read_file( examples & "still.jpg" ))
    let answer = probe( path )
    check answer.readable and answer.width == 60 and answer.height == 40
    check answer.bytes_read <= 64 * 1024

  test "a PNG with a huge chunk before its image data":
    let png = read_file( examples & "still.png" )
    let path = make( "large.png", png[0 ..< 33] & be32( large ) & "tEXt",
                     tail = "\0\0\0\0" & png[33 .. ^1] )
    let answer = probe( path )
    check answer.readable and answer.width == 60
    check answer.bytes_read <= 64 * 1024

  test "a GIF whose first frame is larger than the read limit":
    # Sub-blocks of 255 bytes of 0xFF: lengths of 0xFF, contents of 0xFF.
    let head = "GIF89a\x3C\0\x28\0\0\0\0" & "\x2C\0\0\0\0\x3C\0\x28\0\0" & "\x08"
    let path = make( "large.gif", head, filler = '\xFF' )
    let answer = probe( path )
    check answer.readable and answer.width == 60 and not answer.animated
    check answer.bytes_read <= max_read_bytes

  test "an AVIF with a huge media box before its metadata":
    let avif = read_file( examples & "still.avif" )
    let ftyp_size = ( ord( avif[2] ) shl 8 ) or ord( avif[3] )
    let path = make( "large.avif", avif[0 ..< ftyp_size] & be32( large + 8 ) & "free",
                     tail = avif[ftyp_size .. ^1] )
    let answer = probe( path )
    # The media box moved, so the item locations are wrong: the size,
    # from the metadata, is still right.
    check answer.readable and answer.width == 60 and answer.height == 40
    check answer.bytes_read <= 64 * 1024

  test "a file that claims a huge header structure":
    let path = scratch / "huge-meta.heic"
    write_file( path, "\0\0\0\x18ftypheic\0\0\0\0mif1heic" & be32( 0x7FFF_FFF0 ) & "meta" )
    let answer = probe( path )
    check not answer.readable
    check answer.bytes_read <= 64 * 1024

remove_dir( scratch )
