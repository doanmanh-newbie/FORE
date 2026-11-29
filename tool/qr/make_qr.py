"""Tạo mã QR (version 3, mức sửa lỗi M, byte mode) không cần thư viện ngoài.

Dùng: python tool/qr/make_qr.py <url> <thư_mục_ra>  -> fore-qr.svg, fore-qr.png
"""
import struct, sys, zlib

SIZE, VER = 29, 3
DATA_CW, EC_CW = 44, 26  # v3-M: 1 khối, 44 byte dữ liệu + 26 byte sửa lỗi


def gf_mul(x, y):
    z = 0
    for i in reversed(range(8)):
        z = (z << 1) ^ ((z >> 7) * 0x11D)
        z ^= ((y >> i) & 1) * x
    return z


def rs_divisor(deg):
    res = [0] * (deg - 1) + [1]
    root = 1
    for _ in range(deg):
        for j in range(deg):
            res[j] = gf_mul(res[j], root)
            if j + 1 < deg:
                res[j] ^= res[j + 1]
        root = gf_mul(root, 2)
    return res


def rs_remainder(data, div):
    res = [0] * len(div)
    for b in data:
        f = b ^ res.pop(0)
        res.append(0)
        for i, c in enumerate(div):
            res[i] ^= gf_mul(c, f)
    return res


def encode_data(text):
    raw = text.encode('utf-8')
    if len(raw) > 42:
        raise SystemExit('URL quá dài cho QR version 3-M (tối đa 42 byte).')
    bits = [0, 1, 0, 0] + [(len(raw) >> i) & 1 for i in reversed(range(8))]
    for b in raw:
        bits += [(b >> i) & 1 for i in reversed(range(8))]
    cap = DATA_CW * 8
    bits += [0] * min(4, cap - len(bits))
    bits += [0] * (-len(bits) % 8)
    data = [int(''.join(map(str, bits[i:i + 8])), 2) for i in range(0, len(bits), 8)]
    pad = 0xEC
    while len(data) < DATA_CW:
        data.append(pad)
        pad ^= 0xEC ^ 0x11
    return data + rs_remainder(data, rs_divisor(EC_CW))


def build(text, mask):
    m = [[False] * SIZE for _ in range(SIZE)]
    fn = [[False] * SIZE for _ in range(SIZE)]

    def put(x, y, dark):
        m[y][x] = dark
        fn[y][x] = True

    for i in range(SIZE):  # timing
        put(6, i, i % 2 == 0)
        put(i, 6, i % 2 == 0)
    for cx, cy in ((3, 3), (SIZE - 4, 3), (3, SIZE - 4)):  # finder + separator
        for dy in range(-4, 5):
            for dx in range(-4, 5):
                x, y = cx + dx, cy + dy
                if 0 <= x < SIZE and 0 <= y < SIZE:
                    put(x, y, max(abs(dx), abs(dy)) not in (2, 4))
    for dy in range(-2, 3):  # alignment (22,22)
        for dx in range(-2, 3):
            put(22 + dx, 22 + dy, max(abs(dx), abs(dy)) != 1)

    def format_bits(mk):
        data = (0 << 3) | mk  # mức M = 00
        rem = data
        for _ in range(10):
            rem = (rem << 1) ^ ((rem >> 9) * 0x537)
        bits = ((data << 10) | rem) ^ 0x5412
        g = lambda i: (bits >> i) & 1 == 1
        for i in range(6):
            put(8, i, g(i))
        put(8, 7, g(6)); put(8, 8, g(7)); put(7, 8, g(8))
        for i in range(9, 15):
            put(14 - i, 8, g(i))
        for i in range(8):
            put(SIZE - 1 - i, 8, g(i))
        for i in range(8, 15):
            put(8, SIZE - 15 + i, g(i))
        put(8, SIZE - 8, True)  # module tối cố định

    format_bits(0)  # giữ chỗ trước khi đặt dữ liệu
    cw = encode_data(text)
    i = 0
    right = SIZE - 1
    while right >= 1:
        if right == 6:
            right = 5
        for vert in range(SIZE):
            for j in range(2):
                x = right - j
                upward = ((right + 1) & 2) == 0
                y = SIZE - 1 - vert if upward else vert
                if not fn[y][x] and i < len(cw) * 8:
                    m[y][x] = (cw[i >> 3] >> (7 - (i & 7))) & 1 == 1
                    i += 1
        right -= 2
    rule = [lambda x, y: (x + y) % 2 == 0, lambda x, y: y % 2 == 0,
            lambda x, y: x % 3 == 0, lambda x, y: (x + y) % 3 == 0,
            lambda x, y: (x // 3 + y // 2) % 2 == 0,
            lambda x, y: x * y % 2 + x * y % 3 == 0,
            lambda x, y: (x * y % 2 + x * y % 3) % 2 == 0,
            lambda x, y: ((x + y) % 2 + x * y % 3) % 2 == 0][mask]
    for y in range(SIZE):
        for x in range(SIZE):
            if not fn[y][x] and rule(x, y):
                m[y][x] = not m[y][x]
    format_bits(mask)
    return m


def penalty(m):
    """Điểm phạt chuẩn QR (N1–N4) để chọn mặt nạ dễ quét nhất."""
    p = 0
    lines = m + [list(c) for c in zip(*m)]
    for row in lines:
        run, prev = 0, None
        for v in row:
            if v == prev:
                run += 1
            else:
                if run >= 5:
                    p += run - 2
                run, prev = 1, v
        if run >= 5:
            p += run - 2
        s = ''.join('1' if v else '0' for v in row)
        p += 40 * (s.count('10111010000') + s.count('00001011101'))
    for y in range(SIZE - 1):
        for x in range(SIZE - 1):
            if m[y][x] == m[y][x + 1] == m[y + 1][x] == m[y + 1][x + 1]:
                p += 3
    dark = sum(map(sum, m))
    p += 10 * (abs(dark * 20 - SIZE * SIZE * 10) // (SIZE * SIZE))
    return p


def save(m, out, color=(0x1E, 0x4A, 0x72), scale=24, border=4):
    n = SIZE + border * 2
    hexc = '#%02X%02X%02X' % color
    rects = ''.join(f'<rect x="{x + border}" y="{y + border}" width="1" height="1"/>'
                    for y in range(SIZE) for x in range(SIZE) if m[y][x])
    open(out + '.svg', 'w').write(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {n} {n}" shape-rendering="crispEdges">'
        f'<rect width="{n}" height="{n}" fill="#FFFFFF"/><g fill="{hexc}">{rects}</g></svg>')
    px = n * scale
    rows = b''
    for py in range(px):
        y = py // scale - border
        row = bytearray(b'\x00')
        for qx in range(px):
            x = qx // scale - border
            dark = 0 <= x < SIZE and 0 <= y < SIZE and m[y][x]
            row += bytes(color) if dark else b'\xff\xff\xff'
        rows += bytes(row)
    chunk = lambda t, d: struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', px, px, 8, 2, 0, 0, 0))
           + chunk(b'IDAT', zlib.compress(rows, 9)) + chunk(b'IEND', b''))
    open(out + '.png', 'wb').write(png)


if __name__ == '__main__':
    url, outdir = sys.argv[1], sys.argv[2]
    best = min(range(8), key=lambda k: penalty(build(url, k)))
    save(build(url, best), outdir.rstrip('/') + '/fore-qr')
    print('mask', best)
