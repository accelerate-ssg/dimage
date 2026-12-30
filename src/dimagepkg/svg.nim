## SVG: recognised from its text, an `<svg` element near the start after
## any XML declaration, comments or doctype. Its size is not read: an SVG
## scales, and its width and height, when it has them, can be in any unit.

import std/strutils
import common

const look = 4096

proc read_svg*( source: var Source ): Image =
  let text = source.read( 0, int( min( source.size, look )))
  var start = 0
  if text.starts_with( "\xEF\xBB\xBF" ): start = 3 # UTF-8 byte order mark
  while start < text.len and text[start] in Whitespace: inc start
  if start >= text.len or text[start] != '<':
    fail "not an SVG: does not start with markup"
  let at = text.find( "<svg", start )
  if at < 0 or ( at + 4 < text.len and text[at + 4] notin Whitespace + {'>', '/'} ):
    fail "not an SVG: no svg element in the first " & $look & " bytes"
  Image( format: Format.SVG )
