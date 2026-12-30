import std/[atomics, unittest]
import dimage, expected

suite "every fixture through its own extension":
  for fixture in fixtures:
    test fixture.file:
      let answer = probe( examples & fixture.file )
      check answer.matches( fixture )
      check answer.readable and answer.source == FormatSource.Extension
      check answer.bytes_read <= max_read_bytes

suite "formats dimage does not read":
  test "JPEG 2000 is unknown":
    let answer = probe( examples & "normal.jp2" )
    check not answer.readable
    check answer.reason == "unknown extension .jp2; detection: no known signature"

  test "a Sketch file is unknown":
    check not probe( examples & "accelerate.sketch" ).readable

suite "the answer":
  test "prints readably":
    check $probe( examples & "animated.gif" ) == "gif 60x40 animated"
    check $probe( examples & "accelerate.svg" ) == "svg"

  test "has a MIME type":
    check probe( examples & "still.avif" ).format.mime_type == "image/avif"

  test "can be asked for from several threads at once":
    var failures: Atomic[int]
    var threads: array[4, Thread[ptr Atomic[int]]]
    proc work( failures: ptr Atomic[int] ) {.thread.} =
      for _ in 0 ..< 20:
        for fixture in fixtures:
          if not probe( examples & fixture.file ).matches( fixture ):
            failures[].atomic_inc
    for thread in threads.mitems:
      create_thread( thread, work, failures.addr )
    join_threads( threads )
    check failures.load == 0
