## A file under the wrong extension, or none, is read by what its content
## says it is, and the answer says so.

import std/[os, unittest]
import dimage, expected

let scratch = get_temp_dir() / "dimage-fallback-" & $get_current_process_id()
create_dir( scratch )

proc same_reader( a, b: Format ): bool =
  a == b or ( a in {Format.AVIF, Format.HEIC} and b in {Format.AVIF, Format.HEIC} )

suite "fallback to detection":
  for fixture in fixtures:
    test fixture.file & " under other extensions and none":
      let bytes = read_file( examples & fixture.file )
      for format in Format:
        if same_reader( format, fixture.format): continue
        let path = scratch / "copy" & format.extension_for
        write_file( path, bytes )
        let answer = probe( path )
        check answer.matches( fixture )
        check answer.readable and answer.source == FormatSource.Detection
      for name in ["no-extension", "unknown.bin"]:
        write_file( scratch / name, bytes )
        let answer = probe( scratch / name )
        check answer.matches( fixture )
        check answer.readable and answer.source == FormatSource.Detection

  test "both reasons are given when neither reader can read the file":
    write_file( scratch / "fake.png", "GIF89a\0\0" )
    let answer = probe( scratch / "fake.png" )
    check not answer.readable
    check answer.reason == "as png (extension): not a PNG: no PNG signature; " &
                           "as gif (detected): file is truncated"

  test "a damaged file under its own extension is not detected again":
    write_file( scratch / "damaged.png", read_file( examples & "still.png" )[0 ..< 20] )
    let answer = probe( scratch / "damaged.png" )
    check not answer.readable
    check answer.reason == "as png (extension): file is truncated"

remove_dir( scratch )
