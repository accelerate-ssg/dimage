## dimage reads what an image file is, how large it is as displayed and
## whether it is animated, from the file's first bytes and without decoding
## it. See the README for the formats and their limits.
##
## .. code-block:: nim
##   let image = probe( "photo.jpg" )
##   if image.readable:
##     echo image.format, " ", image.width, "x", image.height

import std/[os, strutils]
import dimagepkg/[common, gif, heif, ico, jpeg, png, svg, webp]

export Format, max_read_bytes

type
  FormatSource* {.pure.} = enum
    ## Where the format of a readable file was learnt.
    Extension = "extension" ## the file's extension chose the reader
    Detection = "detection" ## the content did, after the extension failed

  Probe* = object
    ## The answer for one file. Nothing about it is a magic number: a file
    ## is `readable` or it has a `reason`.
    bytes_read*: int ## how much of the file was read
    case readable*: bool
    of true:
      format*: Format
      has_size*: bool  ## false for SVG and ICO, whose size is not read
      width*: int      ## as displayed: after any rotation the file asks for
      height*: int
      animated*: bool
      source*: FormatSource
    of false:
      reason*: string

  Reader = enum
    ## One per reader; AVIF and HEIC share one.
    JPEG, PNG, GIF, WebP, HEIF, SVG, ICO

proc mime_type*( format: Format ): string =
  case format
  of Format.JPEG: "image/jpeg"
  of Format.PNG: "image/png"
  of Format.GIF: "image/gif"
  of Format.WebP: "image/webp"
  of Format.AVIF: "image/avif"
  of Format.HEIC: "image/heic"
  of Format.SVG: "image/svg+xml"
  of Format.ICO: "image/x-icon"

proc reader_for_extension( path: string ): tuple[known: bool, reader: Reader] =
  case split_file( path ).ext.to_lower_ascii
  of ".jpg", ".jpeg", ".jpe", ".jfif", ".pjpeg", ".pjp": ( true, JPEG )
  of ".png", ".apng": ( true, PNG )
  of ".gif": ( true, GIF )
  of ".webp": ( true, WebP )
  of ".avif", ".avifs", ".heic", ".heics", ".heif", ".heifs", ".hif": ( true, HEIF )
  of ".svg": ( true, SVG )
  of ".ico", ".cur": ( true, ICO )
  else: ( false, JPEG )

proc detect( source: var Source ): tuple[known: bool, reader: Reader] =
  ## The reader for what the content's signature says the file is.
  let head = source.read( 0, int( min( source.size, 32 )))
  template has( signature: string, at = 0 ): bool =
    head.len >= at + signature.len and head[at ..< at + signature.len] == signature
  if has( jpeg.signature ): ( true, JPEG )
  elif has( png.signature ): ( true, PNG )
  elif has( gif.signature87 ) or has( gif.signature89 ): ( true, GIF )
  elif has( webp.riff ) and has( webp.webp, 8 ): ( true, WebP )
  elif has( "ftyp", 4 ): ( true, HEIF )
  elif has( "\0\0\1\0" ) or has( "\0\0\2\0" ): ( true, ICO )
  elif head.strip( trailing = false ).starts_with( "<" ) or has( "\xEF\xBB\xBF<" ): ( true, SVG )
  else: ( false, JPEG )

proc read( source: var Source, reader: Reader ): Image =
  case reader
  of JPEG: read_jpeg( source )
  of PNG: read_png( source )
  of GIF: read_gif( source )
  of WebP: read_webp( source )
  of HEIF: read_heif( source )
  of SVG: read_svg( source )
  of ICO: read_ico( source )

proc attempt( source: var Source, reader: Reader, image: var Image ): string =
  ## Runs `reader`; the empty string on success, else why it failed.
  try:
    image = source.read( reader )
    ""
  except FormatError as error:
    error.msg
  except CatchableError as error:
    "read failed: " & error.msg

proc name( reader: Reader ): string = ( $reader ).to_lower_ascii

proc probe*( path: string ): Probe {.raises: [].} =
  ## What the image at `path` is, its displayed size and whether it is
  ## animated. The extension chooses the reader; only if that reader
  ## cannot read the file is the format detected from its content and the
  ## reader for that tried. Never raises.
  var source: Source
  try:
    if not open_source( path, source ):
      return Probe( readable: false, reason: "cannot open file" )
  except CatchableError as error:
    return Probe( readable: false, reason: "cannot open file: " & error.msg )
  defer: source.close()

  var image: Image
  var failures: seq[string]
  let by_extension = reader_for_extension( path )
  if by_extension.known:
    let failure = source.attempt( by_extension.reader, image )
    if failure == "":
      return Probe( readable: true, bytes_read: source.bytes_read,
                    format: image.format, has_size: image.has_size,
                    width: image.width, height: image.height,
                    animated: image.animated, source: FormatSource.Extension )
    failures.add "as " & by_extension.reader.name & " (extension): " & failure
  else:
    let extension = split_file( path ).ext
    failures.add( if extension == "": "no extension" else: "unknown extension " & extension )

  var detected: tuple[known: bool, reader: Reader]
  try:
    detected = source.detect()
  except CatchableError as error:
    failures.add "detection: " & error.msg
  if not detected.known:
    if failures.len == 1: failures.add "detection: no known signature"
  elif by_extension.known and detected.reader == by_extension.reader:
    discard # the reader that failed is the one the content asks for
  else:
    let failure = source.attempt( detected.reader, image )
    if failure == "":
      return Probe( readable: true, bytes_read: source.bytes_read,
                    format: image.format, has_size: image.has_size,
                    width: image.width, height: image.height,
                    animated: image.animated, source: FormatSource.Detection )
    failures.add "as " & detected.reader.name & " (detected): " & failure
  Probe( readable: false, bytes_read: source.bytes_read, reason: failures.join( "; " ))

proc `$`*( probe: Probe ): string =
  if not probe.readable:
    return "unreadable: " & probe.reason
  result = $probe.format
  if probe.has_size:
    result.add " " & $probe.width & "x" & $probe.height
  if probe.animated:
    result.add " animated"
  if probe.source == FormatSource.Detection:
    result.add " (detected)"

when is_main_module:
  proc main() =
    let paths = command_line_params()
    if paths.len == 0 or paths[0] in ["-h", "--help"]:
      echo "Usage: dimage FILE...\n\nPrints each image's format, displayed size and animation."
      quit( if paths.len == 0: 1 else: 0 )
    var unreadable = false
    for path in paths:
      let answer = probe( path )
      unreadable = unreadable or not answer.readable
      echo path, ": ", answer
    quit( if unreadable: 1 else: 0 )
  main()
