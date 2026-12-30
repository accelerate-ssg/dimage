"""Helpers for make_fixtures.sh: edit image files in ways no installed tool
offers. Usage:
  fixtures.py exif IN.jpg OUT.jpg ORIENTATION   insert an EXIF orientation
  fixtures.py irot IN.heif OUT.heif ANGLE         add an irot property (ANGLE*90 ccw)
"""
import struct, sys

def exif(src, dst, orientation):
    data = open(src, 'rb').read()
    assert data[:2] == b'\xff\xd8'
    tiff = b'MM\x00\x2a' + struct.pack('>I', 8) + struct.pack('>H', 1) \
        + struct.pack('>HHIHH', 0x0112, 3, 1, orientation, 0) + struct.pack('>I', 0)
    body = b'Exif\x00\x00' + tiff
    app1 = b'\xff\xe1' + struct.pack('>H', len(body) + 2) + body
    open(dst, 'wb').write(data[:2] + app1 + data[2:])

def boxes(data, start, stop):
    o = start
    while o < stop:
        size, kind = struct.unpack('>I4s', data[o:o + 8])
        yield kind, o, o + size
        o += size

def irot(src, dst, angle):
    d = bytearray(open(src, 'rb').read())
    meta = next((s, e) for k, s, e in boxes(d, 0, len(d)) if k == b'meta')
    kids = {k: (s, e) for k, s, e in boxes(d, meta[0] + 12, meta[1])}
    pitm_s = kids[b'pitm'][0]
    primary = struct.unpack('>H', d[pitm_s + 12:pitm_s + 14])[0]
    iprp = kids[b'iprp']
    inner = {k: (s, e) for k, s, e in boxes(d, iprp[0] + 8, iprp[1])}
    ipco, ipma = inner[b'ipco'], inner[b'ipma']
    count = sum(1 for _ in boxes(d, ipco[0] + 8, ipco[1]))
    irot_box = struct.pack('>I4sB', 9, b'irot', angle)
    # Rebuild ipma with the new property (index count+1) on the primary item.
    v, flags = d[ipma[0] + 8], int.from_bytes(d[ipma[0] + 9:ipma[0] + 12], 'big')
    assert v == 0 and not flags & 1
    n = struct.unpack('>I', d[ipma[0] + 12:ipma[0] + 16])[0]
    o, out = ipma[0] + 16, b''
    for _ in range(n):
        item, c = struct.unpack('>HB', d[o:o + 3])
        assocs = d[o + 3:o + 3 + c]
        if item == primary:
            assocs += bytes([0x80 | (count + 1)])
            c += 1
        out += struct.pack('>HB', item, c) + assocs
        o += 3 + d[o + 2]
    body = bytes(d[ipma[0] + 8:ipma[0] + 16]) + out
    new_ipma = struct.pack('>I4s', 8 + len(body), b'ipma') + body
    new_iprp_body = struct.pack('>I4s', (ipco[1] - ipco[0]) + 9, b'ipco') \
        + bytes(d[ipco[0] + 8:ipco[1]]) + irot_box + new_ipma
    rest = [bytes(d[s:e]) for k, s, e in boxes(d, iprp[0] + 8, iprp[1]) if k not in (b'ipco', b'ipma')]
    new_iprp = struct.pack('>I4s', 8 + len(new_iprp_body) + sum(map(len, rest)), b'iprp') + new_iprp_body + b''.join(rest)
    delta = len(new_iprp) - (iprp[1] - iprp[0])
    new_d = d[:iprp[0]] + new_iprp + d[iprp[1]:]
    struct.pack_into('>I', new_d, meta[0], meta[1] - meta[0] + delta)
    # Shift file offsets in iloc (construction method 0) that point past meta.
    s = next(s for k, s, e in boxes(new_d, meta[0] + 12, meta[1] + delta) if k == b'iloc')
    v = new_d[s + 8]
    sizes = new_d[s + 12], new_d[s + 13]
    off_size, len_size, base_size = sizes[0] >> 4, sizes[0] & 15, sizes[1] >> 4
    idx_size = sizes[1] & 15 if v in (1, 2) else 0
    o = s + 14
    n = struct.unpack('>H', new_d[o:o + 2])[0]; o += 2
    def field(o, size):
        return int.from_bytes(new_d[o:o + size], 'big')
    for _ in range(n):
        o += 2
        method = 0
        if v in (1, 2):
            method = field(o, 2) & 15; o += 2
        o += 2
        base = field(o, base_size)
        if method == 0 and base_size and base > meta[0]:
            new_d[o:o + base_size] = (base + delta).to_bytes(base_size, 'big')
        o += base_size
        ext = field(o, 2); o += 2
        for _ in range(ext):
            o += idx_size
            off = field(o, off_size)
            if method == 0 and off_size and off > meta[0]:
                new_d[o:o + off_size] = (off + delta).to_bytes(off_size, 'big')
            o += off_size + len_size
    open(dst, 'wb').write(new_d)

if __name__ == '__main__':
    cmd = sys.argv[1]
    if cmd == 'exif': exif(sys.argv[2], sys.argv[3], int(sys.argv[4]))
    elif cmd == 'irot': irot(sys.argv[2], sys.argv[3], int(sys.argv[4]))
