"""Vortex Tracker II (.vt2) songs + sound effects -> one-voice PC speaker streams.

Music: per 60 Hz tick the selected lead channel, with ornaments applied;
noise-bearing drum hits give a 1-tick click.
Pitch as on the Mockingboard (AY clock 1.0227 MHz, note table 2 = 1.7734 MHz tuning).

Stream: pairs (note, ticks); note 0 = silence, 1..N = Note_Divisors entry;
note FFh = end (music loops to its loop point, an effect stops).
"""
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
MUSIC = os.path.join(HERE, '..', '..', 'Original game', 'Quarx-Tandy-1000-Freeware', 'Assets', 'Music')
OUT = os.path.join(HERE, '..', 'build', 'sound.inc')
SONGS = ['00_IG1', '01_IG2', '02_IG3', '03_IG4', '04_TITLE']
# The tracker data uses channel B for the lead in each song; A is mainly bass
# and C mainly accompaniment/percussion.
MELODY_CHANNELS = {
    '00_IG1': 1,
    '01_IG2': 1,
    '02_IG3': 1,
    '03_IG4': 1,
    '04_TITLE': 1,
}
PITCH = 1022700 / 1773400
NOTES = {'C-': 0, 'C#': 1, 'D-': 2, 'D#': 3, 'E-': 4, 'F-': 5, 'F#': 6, 'G-': 7, 'G#': 8,
         'A-': 9, 'A#': 10, 'B-': 11}
DRUM = -1

divisors = []          # PIT divisors, index + 1 = note byte


def note_byte(div):
    div = max(32, min(65535, int(round(div))))
    if div not in divisors:
        divisors.append(div)
    return divisors.index(div) + 1


def midi_div(m, shift=PITCH):
    return 1193182 / (440 * 2 ** ((m - 69) / 12) * shift)


def parse(path):
    sec, cur = {}, None
    for line in open(path, encoding='latin-1'):
        line = line.rstrip('\r\n')
        m = re.match(r'^\[(\w+)\]$', line)
        if m:
            cur = m.group(1)
            sec[cur] = []
        elif cur and line.strip():
            sec[cur].append(line)
    return sec


def convert(name):
    sec = parse(os.path.join(MUSIC, name + '.vt2'))
    mod = dict(l.split('=', 1) for l in sec['Module'] if '=' in l)
    speed = int(mod['Speed'])
    order = mod['PlayOrder'].split(',')
    loop = next(i for i, o in enumerate(order) if o.startswith('L'))
    order = [int(o.lstrip('L')) for o in order]

    samples = {}       # n -> (tone, noise, decay ticks or None = sustained)
    for k, v in sec.items():
        if k.startswith('Sample'):
            vols = [int(re.split(r'\s+', l.strip())[3][0], 16) for l in v]
            looping = [i for i, l in enumerate(v) if l.rstrip().endswith('L')]
            lp = looping[0] if looping else len(v) - 1
            sustained = any(vols[lp:])
            flags = v[0].split()[0]
            samples[int(k[6:])] = (flags[0] == 'T', flags[1] == 'N',
                                   None if sustained else max(1, lp))
    orns = {}
    for k, v in sec.items():
        if k.startswith('Ornament'):
            vals = v[0].split(',')
            lp = next((i for i, o in enumerate(vals) if o.startswith('L')), 0)
            orns[int(k[8:])] = ([int(o.lstrip('L')) for o in vals], lp)

    ticks = []          # value per tick: None = silence, DRUM, or midi note
    loop_tick = 0
    melody_channel = MELODY_CHANNELS[name]
    ch = [dict(note=None, smp=1, orn=0, t=0) for _ in range(3)]
    for pos, pat in enumerate(order):
        if pos == loop:
            loop_tick = len(ticks)
        for row in sec['Pattern%d' % pat]:
            cells = row.split('|')[2:5]
            drum = False
            for c, cell in zip(ch, cells):
                n, p, fx = cell.split(' ')
                if p[0] != '.':
                    c['smp'] = int(p[0], 36)
                if p[2] != '.':
                    c['orn'] = int(p[2], 16)
                if fx[0] == 'B' and fx[3] != '.':
                    speed = int(fx[2:4].replace('.', '0'), 16) or speed
                if n == 'R--':
                    c['note'] = None
                elif n != '---':
                    c['note'] = 12 * (int(n[2]) + 1) + NOTES[n[:2]]
                    c['t'] = 0
                    tone, noise, _ = samples.get(c['smp'], (False, False, None))
                    if noise:
                        drum = True
                    if noise and not tone:
                        c['note'] = None
            for t in range(speed):
                c = ch[melody_channel]
                melody_note = None
                if c['note'] is not None:
                    decay = samples.get(c['smp'], (False, False, None))[2]
                    if decay is None or c['t'] < decay:
                        vals, lp = orns.get(c['orn'], ([0], 0))
                        i = c['t'] if c['t'] < len(vals) else lp + (c['t'] - lp) % (len(vals) - lp)
                        melody_note = c['note'] + vals[i]
                for c in ch:
                    c['t'] += 1
                ticks.append(DRUM if (drum and t == 0) else melody_note)
    return runs(ticks, loop_tick)


def runs(ticks, loop_tick):
    def nb(v):
        if v is None:
            return 0
        if v == DRUM:
            return note_byte(1193182 / 3000)
        return note_byte(midi_div(v))
    out, loop_ofs, i = [], 0, 0
    while i < len(ticks):
        if i == loop_tick:
            loop_ofs = len(out)
        j = i + 1
        while j < len(ticks) and ticks[j] == ticks[i] and j != loop_tick and j - i < 255:
            j += 1
        out += [nb(ticks[i]), j - i]
        i = j
    return bytes(out + [255]), loop_ofs


def sfx(events):
    """events: (frequency Hz or 0, ticks)"""
    out = []
    for f, n in events:
        out += [note_byte(1193182 / f) if f else 0, n]
    return bytes(out + [255])


EFFECTS = {
    'Sfx_Thud': [(110, 1), (80, 1), (60, 1)],
    'Sfx_Bloop': [(600, 1), (900, 1), (1200, 1)],
    'Sfx_Explosion': [(f, 1) for f in (900, 700, 1100, 500, 800, 400, 600, 300, 450, 250, 350, 200)],
    'Sfx_Level_Up': [(523, 5), (659, 5), (784, 5), (1047, 5), (0, 3), (784, 4), (1047, 12)],
    'Sfx_Game_Over': [(392, 10), (330, 10), (262, 10), (196, 24)],
}


def db(label, data):
    s = label + ':\n' if label else ''
    for k in range(0, len(data), 16):
        s += '\t\tdb\t' + ','.join(str(b) for b in data[k:k + 16]) + '\n'
    return s


def main():
    songs = [convert(n) for n in SONGS]
    fx = {k: sfx(v) for k, v in EFFECTS.items()}
    s = '; generated by vt2pcs.py: PC speaker music and effects\n'
    s += 'Song_Table:\n' + ''.join('\t\tdw\tSong_%d,Song_%d+%d\n' % (i, i, lp) for i, (_, lp) in enumerate(songs))
    s += 'Note_Divisors:\n\t\tdw\t0\n'
    for k in range(0, len(divisors), 12):
        s += '\t\tdw\t' + ','.join(str(d) for d in divisors[k:k + 12]) + '\n'
    for i, (data, _) in enumerate(songs):
        s += db('Song_%d' % i, data)
    for k, data in fx.items():
        s += db(k, data)
    open(OUT, 'w').write(s)
    print('notes', len(divisors), 'songs', [len(d) for d, _ in songs], 'fx', sum(len(d) for d in fx.values()))
    if '--wav' in sys.argv:            # square-wave previews: build/song_N.wav (one loop)
        import wave
        for i, (data, _) in enumerate(songs):
            pcm, ph = bytearray(), 0.0
            for k in range(0, len(data) - 1, 2):
                f = 1193182 / divisors[data[k] - 1] if data[k] else 0
                for _ in range(data[k + 1] * 368):     # 22050 Hz / 60
                    ph = (ph + f / 22050) % 1.0
                    pcm.append(160 if f and ph < 0.5 else 96 if f else 128)
            w = wave.open(os.path.join(HERE, '..', 'build', 'song_%d.wav' % i), 'wb')
            w.setnchannels(1); w.setsampwidth(1); w.setframerate(22050)
            w.writeframes(bytes(pcm)); w.close()


if __name__ == '__main__':
    main()
