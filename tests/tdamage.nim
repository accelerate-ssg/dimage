## Damaged, cut short, random, empty and missing files: always a clean
## answer, never an exception, never a wrong size.

import std/[os, random, unittest]
import dimage, expected

let scratch = get_temp_dir() / "dimage-damage-" & $get_current_process_id()
create_dir( scratch )

proc lengths( size: int ): seq[int] =
  ## Every length up to 64 bytes, then doubling, then near the end.
  for length in 0 .. min( size - 1, 64 ): result.add length
  var length = 128
  while length < size:
    result.add length
    length *= 2
  for back in [64, 16, 4, 1]:
    if size - back > 64: result.add size - back

suite "truncated copies":
  # HEIF, WebP and ICO readers check that the file is as long as its
  # structure says, so any cut is unreadable. The others stop reading once
  # they have their answer, so a cut after that point is still read; below
  # it, and only below it, the file is unreadable.
  for fixture in fixtures:
    test fixture.file:
      let bytes = read_file( examples & fixture.file )
      let path = scratch / "cut" & fixture.format.extension_for
      var readable_from = -1
      for length in lengths( bytes.len ):
        write_file( path, bytes[0 ..< length] )
        let answer = probe( path )
        check answer.readable or answer.reason.len > 0
        if fixture.format in {Format.AVIF, Format.HEIC, Format.WebP, Format.ICO}:
          check not answer.readable
        elif answer.readable:
          if readable_from < 0: readable_from = length
          if fixture.format == Format.GIF and fixture.animated and not answer.animated:
            # Cut between its frames: read as the still image it now is.
            check answer.width == fixture.width and answer.height == fixture.height
          else:
            check answer.matches( fixture )
        else:
          check readable_from < 0 # unreadable only below the point

suite "damaged copies":
  test "flipped bytes never crash and never give a size from nowhere":
    var rng = init_rand( 2022 )
    for fixture in fixtures:
      let bytes = read_file( examples & fixture.file )
      for round in 0 ..< 200:
        var damaged = bytes
        for _ in 0 .. rng.rand( 8 ):
          damaged[rng.rand( min( damaged.high, 512 ))] = char( rng.rand( 255 ))
        let path = scratch / "damaged" & fixture.format.extension_for
        write_file( path, damaged )
        let answer = probe( path )
        if answer.readable and answer.has_size:
          check answer.width in 1 .. 1 shl 30 and answer.height in 1 .. 1 shl 30
        check answer.bytes_read <= max_read_bytes

  test "4-byte fields set to extreme values never crash":
    for fixture in fixtures:
      let bytes = read_file( examples & fixture.file )
      let path = scratch / "extreme" & fixture.format.extension_for
      for at in 0 ..< min( bytes.len - 4, 600 ):
        for value in ["\0\0\0\0", "\0\0\0\1", "\x7F\xFF\xFF\xFF", "\xFF\xFF\xFF\xFF"]:
          var damaged = bytes
          damaged[at ..< at + 4] = value
          write_file( path, damaged )
          let answer = probe( path )
          check answer.bytes_read <= max_read_bytes

  test "64-bit box sizes that overflow":
    let ftyp = "\0\0\0\x18ftypavif\0\0\0\0mif1avif"
    let huge = "\0\0\0\1" & "free" & "\x7F\xFF\xFF\xFF\xFF\xFF\xFF\xFF"
    write_file( scratch / "top.avif", ftyp & huge )
    check not probe( scratch / "top.avif" ).readable
    let meta = "\0\0\0\x24meta\0\0\0\0" & huge & "\0\0\0\0\0\0\0\0"
    write_file( scratch / "nested.avif", ftyp & meta )
    check not probe( scratch / "nested.avif" ).readable

suite "not images at all":
  test "random bytes":
    var rng = init_rand( 1 )
    for round in 0 ..< 500:
      var bytes = new_string( rng.rand( 4096 ))
      for c in bytes.mitems: c = char( rng.rand( 255 ))
      for name in ["random.jpg", "random.png", "random.gif", "random.webp",
                   "random.avif", "random.heic", "random.ico", "random"]:
        write_file( scratch / name, bytes )
        let answer = probe( scratch / name )
        check not answer.readable
        check answer.reason.len > 0

  test "an empty file":
    for name in ["empty.jpg", "empty.avif", "empty.svg", "empty"]:
      write_file( scratch / name, "" )
      let answer = probe( scratch / name )
      check not answer.readable

  test "a missing file":
    let answer = probe( scratch / "missing.jpg" )
    check not answer.readable
    check answer.reason == "cannot open file"

  test "a directory":
    check not probe( scratch ).readable

remove_dir( scratch )
