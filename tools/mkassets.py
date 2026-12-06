"""Build the QUARX PC1 assets from the C64 shareware PRG, the C64 play-screen
dump and the Tandy plasma tables.  Pixel colour index = C64 colour index.
Output goes to ../build (run from anywhere)."""
import os, re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
OUT = os.path.join(HERE, '..', 'build')
PRG = os.path.join(ROOT, 'Original game', 'Quarx-PET-64-SW', '64quarx-shareware.prg')
DUMP = os.path.join(ROOT, 'C64 graphics')
TILES = os.path.join(ROOT, 'Original game', 'Quarx-Tandy-1000-Freeware', 'Build', 'bg_tiles320.inc')

prg = open(PRG, 'rb').read()[2:]
def m(a, n=1):
    return prg[a - 0x801:a - 0x801 + n]

# C64 colours (Pepto) and the PC1 3-bit approximations
C64 = [(0,0,0),(255,255,255),(136,57,50),(103,182,189),(139,63,150),(85,160,73),(64,49,141),(191,206,114),
       (139,84,41),(87,66,0),(184,105,98),(80,80,80),(120,120,120),(148,224,137),(120,105,196),(159,159,159)]
PC1 = [(0,0,0),(7,7,7),(4,1,1),(3,5,5),(4,2,4),(2,4,2),(2,1,4),(5,6,3),(4,2,0),(2,2,0),(5,3,3),(2,2,2),
       (3,3,3),(4,6,4),(3,3,5),(4,4,4)]
CGA = [(0,0,0),(0,0,170),(0,170,0),(0,170,170),(170,0,0),(170,0,170),(170,85,0),(170,170,170),
       (85,85,85),(85,85,255),(85,255,85),(85,255,255),(255,85,85),(255,85,255),(255,255,85),(255,255,255)]
# Colour 10 (light red) is replaced on the play screen by a dim plasma colour
# (blocks use orange instead); the game sets its shade per level.
PLASMA_DIM = 10
PLASMA_MAP = {0: 0, 1: PLASMA_DIM, 8: PLASMA_DIM, 7: 11, 15: 12}   # Tandy plasma colours -> index


def mc_bitmap(bmp, scr, col, bg=0):
    """C64 multicolour bitmap -> 160x200 rows of colour indexes."""
    img = [[0] * 160 for _ in range(200)]
    for ci in range(1000):
        cx, cy = ci % 40, ci // 40
        cols = [bg, scr[ci] >> 4, scr[ci] & 15, col[ci] & 15]
        for y in range(8):
            v = bmp[ci * 8 + y]
            for x in range(4):
                img[cy * 8 + y][cx * 4 + x] = cols[(v >> (6 - 2 * x)) & 3]
    return img


def pc1_screen(img):
    """160x200 -> interleaved screen (2 banks of 100 lines x 80 bytes)."""
    buf = bytearray(0x2000 + 8000)
    for y in range(200):
        o = (y & 1) * 0x2000 + (y >> 1) * 80
        for x in range(0, 160, 2):
            buf[o + x // 2] = (img[y][x] << 4) | img[y][x + 1]
    return bytes(buf)


def lz_pack(data):
    """Matches the game's LZ_Decode: control byte LSB first, 1 = literal,
    0 = match (word distance, byte length-4), distance 0 = end."""
    out = bytearray(); ctrl_pos = 0; bit = 8; table = {}
    def flag(f):
        nonlocal ctrl_pos, bit
        if bit == 8:
            ctrl_pos = len(out); out.append(0); bit = 0
        if f:
            out[ctrl_pos] |= 1 << bit
        bit += 1
    i, n = 0, len(data)
    while i < n:
        best_len = best_d = 0
        key = data[i:i + 4]
        if len(key) == 4:
            for p in reversed(table.get(key, [])[-48:]):
                l = 4
                while i + l < n and l < 259 and data[p + l] == data[i + l]:
                    l += 1
                if l > best_len:
                    best_len, best_d = l, i - p
                if l == 259:
                    break
        if best_len >= 4:
            flag(0); out += bytes([best_d & 255, best_d >> 8, best_len - 4]); step = best_len
        else:
            flag(1); out.append(data[i]); step = 1
        for k in range(i, i + step):
            table.setdefault(data[k:k + 4], []).append(k)
        i += step
    flag(0); out += b'\0\0\0'
    return bytes(out)


def lz_unpack(packed):
    out = bytearray(); i = 0
    while True:
        c = packed[i]; i += 1
        for b in range(8):
            if c >> b & 1:
                out.append(packed[i]); i += 1
            else:
                d = packed[i] | packed[i + 1] << 8; l = packed[i + 2] + 4; i += 3
                if d == 0:
                    return bytes(out)
                for _ in range(l):
                    out.append(out[-d])


def db_lines(label, data, per=16):
    s = [f'{label}:'] if label else []
    for k in range(0, len(data), per):
        s.append('\t\tdb\t' + ','.join(f'0x{v:02X}' for v in data[k:k + per]))
    return '\n'.join(s) + '\n'


def block(b, colours):
    """C64 block b (4 cells of 4x8) -> 8x16 pixels, 4 bytes a line."""
    pix = [[0] * 8 for _ in range(16)]
    for q in range(4):
        sc, cc = colours(q)
        for y in range(8):
            v = prg[0x1AF0 - 0x801 + b * 32 + q * 8 + y]
            for x in range(4):
                c = [0, sc >> 4, sc & 15, cc & 15][(v >> (6 - 2 * x)) & 3]
                pix[(q >> 1) * 8 + y][(q & 1) * 4 + x] = 8 if c == PLASMA_DIM else c
    return bytes((r[x] << 4) | r[x + 1] for r in pix for x in range(0, 8, 2))


def main():
    os.makedirs(OUT, exist_ok=True)

    # title: clean copy from the PRG (no credit text); menu lines drawn by the game
    title = mc_bitmap(m(0x5B9D, 8000), m(0x7ADD, 1000), m(0x7EC5, 1000))
    for y in range(176, 200):
        for x in range(32, 96):
            title[y][x] = 0
    # play screen: live dump with the well (x 60-99) and the next-piece box emptied
    ram = open(os.path.join(DUMP, 'play_c64_ram.bin'), 'rb').read()[2:]
    col = open(os.path.join(DUMP, 'play_c64_col.bin'), 'rb').read()[2:]
    play = mc_bitmap(ram[0x2000:0x2000 + 8000], ram[:1000], col)
    for y in range(200):
        for x in range(60, 100):
            play[y][x] = 0
    for y in range(24, 72):
        for x in range(124, 132):
            play[y][x] = 0

    sizes = {}
    for name, img in (('title', title), ('play', play)):
        raw = pc1_screen(img)
        pk = lz_pack(raw)
        assert lz_unpack(pk) == raw
        open(os.path.join(OUT, name + '.lz'), 'wb').write(pk)
        sizes[name] = len(pk)

    # font: 64 glyphs (C64 screen codes), 8 lines x 2 bytes of nibble masks
    font = bytearray()
    for g in range(64):
        for y in range(8):
            v = prg[0x328D - 0x801 + g * 8 + y]
            px = [0xF if (v >> (6 - 2 * x)) & 3 else 0 for x in range(4)]
            font += bytes([(px[0] << 4) | px[1], (px[2] << 4) | px[3]])
    open(os.path.join(OUT, 'font.bin'), 'wb').write(font)

    # blocks: 5 explosion frames (last one empty), then 4 sets x 6 blocks
    blocks = bytearray()
    for e in range(4):
        blocks += block(24 + e, lambda q: (0x1F, 1))
    blocks += bytes(64)
    for b in range(24):
        s, bb = b // 6, b % 6
        blocks += block(b, lambda q: (m(0x1A08 + s * 29 + q * 6 + bb)[0], m(0x1A7C + s * 29 + q * 6 + bb)[0]))
    open(os.path.join(OUT, 'blocks.bin'), 'wb').write(blocks)

    # plasma: Tandy 4x8 tiles kept at 4 pixels (C64-style chunky tiles), colours remapped
    head, tail = open(TILES).read().split('\nBackground_Pattern_Tables:')
    vals = [int(v, 16) for v in re.findall(r'0x([0-9A-Fa-f]{2})', head.split('\nBG_Level_Tiles:')[1])]
    assert len(vals) == 8 * 16 * 16
    tiles = bytes((PLASMA_MAP[v >> 4] << 4) | PLASMA_MAP[v & 15] for v in vals)   # 4x8, 2 bytes a line
    open(os.path.join(OUT, 'plasma.inc'), 'w').write(
        '; generated by mkassets.py\n' + db_lines('BG_Level_Tiles', tiles) + 'Background_Pattern_Tables:' + tail)

    # palettes: PC1 = 2 bytes a colour (R, G<<4|B); Tandy = nearest IRGB colour
    def pc1_pal(sc, play=False):
        pal = list(PC1)
        if play:
            pal[PLASMA_DIM] = (1, 1, 1)
        return bytes(v for r, g, b in pal for v in (r * sc // 4, (g * sc // 4) << 4 | (b * sc // 4)))
    def tandy_pal(sc, play=False):
        pal = list(C64)
        if play:
            pal[PLASMA_DIM] = (85, 85, 85)
        res = []
        for r, g, b in pal:
            t = (r * sc // 4, g * sc // 4, b * sc // 4)
            res.append(min(range(16), key=lambda i: sum((CGA[i][k] - t[k]) ** 2 for k in range(3))))
        return bytes(res)
    steps = (('Black_Palette', 0), ('RGB_Palette', 4), ('RGB_Fade_1', 3), ('RGB_Fade_2', 2), ('RGB_Fade_3', 1))
    psteps = (('Play_Palette', 4), ('Play_Fade_1', 3), ('Play_Fade_2', 2), ('Play_Fade_3', 1))
    s = '; generated by mkassets.py: palettes (index = C64 colour)\n%ifdef TANDY\n'
    s += ''.join(db_lines(l, tandy_pal(sc)) for l, sc in steps)
    s += ''.join(db_lines(l, tandy_pal(sc, True)) for l, sc in psteps)
    s += '%else\n' + ''.join(db_lines(l, pc1_pal(sc)) for l, sc in steps)
    s += ''.join(db_lines(l, pc1_pal(sc, True)) for l, sc in psteps)
    s += db_lines('CGA_Palette', bytes([0,0, 0,5, 0,0x50, 0,0x55, 5,0, 5,5, 5,0x20, 5,0x55,
                                        2,0x22, 2,0x27, 2,0x72, 2,0x77, 7,0x22, 7,0x27, 7,0x72, 7,0x77]))
    s += '%endif\n'
    open(os.path.join(OUT, 'palette.inc'), 'w').write(s)
    print('title.lz', sizes['title'], 'play.lz', sizes['play'], 'font', len(font), 'blocks', len(blocks),
          'tiles', len(tiles))


if __name__ == '__main__':
    main()
