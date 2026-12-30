## Types and the bounded byte source every reader is built on.
##
## A reader never sees the file itself. It asks a `Source` for bytes at an
## offset, and the source refuses anything past the end of the file or past
## a fixed total budget, so a hostile length or offset in a header can at
## worst make the read fail. It cannot make it slow, large or out of range.

type
  Format* {.pure.} = enum
    ## What an image file holds. PNG covers APNG and AVIF covers animated
    ## AVIF: whether it moves is `Image.animated`.
    JPEG = "jpeg"
    PNG = "png"
    GIF = "gif"
    WebP = "webp"
    AVIF = "avif"
    HEIC = "heic"
    SVG = "svg"
    ICO = "ico"

  Image* = object
    ## What a reader found. `has_size` is false for formats whose size is
    ## not read (SVG, ICO); `width` and `height` are then 0.
    format*: Format
    has_size*: bool
    width*: int ## as displayed, after any rotation the file asks for
    height*: int
    animated*: bool

  FormatError* = object of CatchableError
    ## Raised by a reader when the bytes are not its format, are damaged or
    ## are cut short. Caught by `probe`, never seen by callers.

  ReadLimit* = object of FormatError
    ## Raised when a read would go past `max_read_bytes`.

const
  max_read_bytes* = 4 * 1024 * 1024
    ## The most bytes one probe reads from a file, whatever its size.
  window_bytes = 16 * 1024
    ## Bytes fetched per file read; small requests are served from it.
  max_dimension* = 1 shl 30
    ## Larger widths or heights are treated as damage.

type
  Source* = object
    file: File
    size*: int64     ## size of the file
    bytes_read*: int ## how much of the budget has been spent
    window: string
    window_start: int64

proc fail*( reason: string ) {.noreturn.} =
  raise new_exception( FormatError, reason )

proc open_source*( path: string, source: var Source ): bool =
  ## Opens `path` for reading. False when it cannot be opened.
  if not open( source.file, path, fm_read ):
    return false
  try:
    source.size = get_file_size( source.file )
  except CatchableError:
    close( source.file )
    return false
  source.window = ""
  source.window_start = 0
  source.bytes_read = 0
  true

proc close*( source: var Source ) =
  close( source.file )

proc fetch( source: var Source, requested: int64, length: int ) =
  # A request within the first window loads that window, which every
  # reader and the detection read from first.
  let offset = if requested + length <= window_bytes: 0'i64 else: requested
  let want = max( int( requested - offset ) + length, window_bytes )
  let available = int( min( int64( want ), source.size - offset ))
  if source.bytes_read + available > max_read_bytes:
    raise new_exception( ReadLimit, "read limit of " & $max_read_bytes & " bytes reached" )
  source.window.set_len( available )
  set_file_pos( source.file, offset )
  let got = if available > 0: read_buffer( source.file, source.window[0].addr, available ) else: 0
  source.window.set_len( got )
  source.window_start = offset
  source.bytes_read += got

proc read*( source: var Source, offset: int64, length: int ): string =
  ## Exactly `length` bytes at `offset`, or a FormatError.
  if offset < 0 or length < 0 or length > max_read_bytes:
    fail "read out of range"
  if offset + length > source.size:
    fail "file is truncated"
  let window_end = source.window_start + source.window.len
  if offset < source.window_start or offset + length > window_end:
    source.fetch( offset, length )
  let start = int( offset - source.window_start )
  if start + length > source.window.len:
    fail "file is truncated"
  source.window[start ..< start + length]

proc starts_with*( source: var Source, signature: string, offset: int64 = 0 ): bool =
  ## True when the bytes at `offset` are `signature`; false when they
  ## differ or the file is too short.
  if offset + signature.len > source.size:
    return false
  source.read( offset, signature.len ) == signature

# Integer readers over a string, with the bounds checked so that a bad
# offset is a FormatError and never an IndexDefect.

proc check( data: string, offset, length: int ) {.inline.} =
  if offset < 0 or offset + length > data.len:
    fail "structure points outside the data read"

proc u8*( data: string, offset: int ): int =
  check( data, offset, 1 )
  int( uint8( data[offset] ))

proc u16be*( data: string, offset: int ): int =
  check( data, offset, 2 )
  ( u8( data, offset ) shl 8 ) or u8( data, offset + 1 )

proc u16le*( data: string, offset: int ): int =
  check( data, offset, 2 )
  ( u8( data, offset + 1 ) shl 8 ) or u8( data, offset )

proc u24le*( data: string, offset: int ): int =
  check( data, offset, 3 )
  ( u8( data, offset + 2 ) shl 16 ) or u16le( data, offset )

proc u32be*( data: string, offset: int ): int64 =
  check( data, offset, 4 )
  ( int64( u16be( data, offset )) shl 16 ) or int64( u16be( data, offset + 2 ))

proc u32le*( data: string, offset: int ): int64 =
  check( data, offset, 4 )
  ( int64( u16le( data, offset + 2 )) shl 16 ) or int64( u16le( data, offset ))

proc u64be*( data: string, offset: int ): int64 =
  ## Values above int64's range are damage; they fail.
  check( data, offset, 8 )
  let high = u32be( data, offset )
  if high >= 0x8000_0000'i64:
    fail "64-bit value out of range"
  ( high shl 32 ) or u32be( data, offset + 4 )

proc sized*( format: Format, width, height: int64, animated = false ): Image =
  ## An Image with a size, after checking the size is plausible.
  if width <= 0 or height <= 0:
    fail "image has no width or height"
  if width > max_dimension or height > max_dimension:
    fail "image size is implausibly large"
  Image( format: format, has_size: true, width: int( width ),
         height: int( height ), animated: animated )

proc tag*( data: string, offset: int ): string =
  ## The four-character code at `offset`.
  check( data, offset, 4 )
  data[offset ..< offset + 4]
