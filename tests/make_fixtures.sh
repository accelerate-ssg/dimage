#!/bin/sh
# Regenerates the fixtures in tests/examples that are not from elsewhere.
# Needs ImageMagick (magick), ffmpeg, libheif (heif-enc), libvips (vips)
# and python3. Every image is 60x40 unless its name says otherwise, so that
# a swapped width and height shows.
set -eu
cd "$(dirname "$0")/examples"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
py=${PYTHON:-/usr/bin/python3}

magick -size 60x40 gradient:red-blue "$tmp/base.png"
magick -size 60x40 gradient:red-blue -alpha set -channel A -evaluate set 50% "$tmp/alpha.png"
magick -size 96x64 gradient:red-blue "$tmp/large.png"

# Still images
magick "$tmp/base.png" -quality 70 still.jpg
magick "$tmp/base.png" still.png
magick "$tmp/base.png" still.gif
magick "$tmp/base.png" -quality 70 still-lossy.webp
magick "$tmp/base.png" -define webp:lossless=true still-lossless.webp
vips copy "$tmp/alpha.png" still-extended.webp
heif-enc -A -q 30 "$tmp/base.png" -o still.avif
heif-enc -q 30 "$tmp/base.png" -o still.heic
magick "$tmp/base.png" icon.ico

# EXIF orientations 1-8 on the same 60x40 JPEG
for o in 1 2 3 4 5 6 7 8; do
  $py ../fixtures.py exif still.jpg "orientation-$o.jpg" "$o"
done

# HEIF properties: rotation, thumbnail, grid of tiles
$py ../fixtures.py irot still.avif rotated.avif 1
$py ../fixtures.py irot still.heic rotated.heic 3
heif-enc -A -q 30 -t 16 "$tmp/base.png" -o thumbnail.avif
heif-enc -A -q 30 --cut-tiles 32 "$tmp/large.png" -o grid-96x64.avif
heif-enc -q 30 --cut-tiles 32 "$tmp/large.png" -o grid-96x64.heic

# Animated images, two or more frames
magick -delay 10 -size 60x40 xc:red xc:blue -loop 0 animated.gif
ffmpeg -loglevel error -y -f lavfi -i "testsrc=size=60x40:rate=5:duration=0.6" -plays 0 -f apng animated.png
magick -delay 10 -size 60x40 xc:red xc:blue -loop 0 -quality 50 animated.webp
ffmpeg -loglevel error -y -f lavfi -i "testsrc=size=60x40:rate=5:duration=0.6" -c:v libaom-av1 -cpu-used 8 -crf 50 -pix_fmt yuv420p animated.avif

# EXIF orientation outside JPEG: libvips carries it into PNG (eXIf) and WebP
vips copy orientation-6.jpg orientation-6.png
vips copy orientation-6.jpg orientation-6.webp
