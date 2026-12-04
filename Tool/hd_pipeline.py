#!/usr/bin/env python3
"""
hd_pipeline.py - gera sprites HD e arquivos .cwm para o TVP client (modo "Enable HD Graphics").

Requisitos: Python 3.9+, numpy, Pillow   (pip install numpy pillow)

Subcomandos
  upscale  le Tibia.dat + Tibia.spr, monta cada objeto INTEIRO (outfits/itens grandes),
           amplia, corta de volta em pedacos 64x64 e salva <id>.png numa pasta
  pack     pasta com <id>.png  ->  Tibia.cwm, Tibia1.cwm, ...
  unpack   .cwm -> pasta com <id>.png   (para reaproveitar/editar um .cwm existente)
  verify   compara o .spr com os .cwm (sprites faltando ou com tamanho errado)
  export   .spr -> PNG 32x32 (para editar na mao)

Exemplo (things/800):
  Tool/xbrz_dll/build.bat        (uma vez: compila xbrz.dll do codigo em Tool/xBRZ_1.9)
  python Tool/hd_pipeline.py upscale --things data/things/800 --out hd/png64 --mode xbrz
  python Tool/hd_pipeline.py pack    --png hd/png64 --out data/things/800 --things data/things/800 --force
  python Tool/hd_pipeline.py verify  --things data/things/800

Formato .cwm (lido por SpriteManager::loadCwmSpr / PngUnpacker::unpack):
  v1: u8 1 | u16 tamanho da sprite | u32 N | N x (u32 offset, u32 tamanho, u16 len + "id.png") | PNGs
  v2: u8 2 | u16 tamanho | u32 assinatura do Tibia.spr | u32 qtd de sprites do Tibia.spr | (resto igual)
      o client confere v2 contra o Tibia.spr carregado e desliga o HD se nao bater
"""
import argparse
import mmap
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ProcessPoolExecutor, as_completed

import numpy as np
from PIL import Image

TILE = 32
CATS = {'item': 0, 'creature': 1, 'outfit': 1, 'effect': 2, 'missile': 3}
CAT_NAMES = ['item', 'creature', 'effect', 'missile', 'orphan']
TEMPLATE_COLORS = np.array([[255, 255, 0], [255, 0, 0], [0, 255, 0], [0, 0, 255]], np.int32)


# --------------------------------------------------------------------------- otfi / spr / dat

def read_otfi(things_dir):
    flags = dict(extended=False, transparency=False, frame_durations=False, frame_groups=False)
    p = os.path.join(things_dir, 'Tibia.otfi')
    if os.path.exists(p):
        txt = open(p, encoding='utf-8', errors='ignore').read()
        for k in flags:
            m = re.search(r'^\s*%s\s*:\s*(\w+)' % k.replace('_', '-'), txt, re.M)
            if m:
                flags[k] = m.group(1).lower() == 'true'
    else:
        print('aviso: Tibia.otfi nao encontrado, usando flags padrao', file=sys.stderr)
    return flags


class Spr:
    """Leitor do Tibia.spr igual a SpriteManager::getSpriteImageCasual."""

    def __init__(self, path, extended, transparency):
        self.f = open(path, 'rb')
        self.mm = mmap.mmap(self.f.fileno(), 0, access=mmap.ACCESS_READ)
        self.bpp = 4 if transparency else 3
        if self.mm[:4] == b'OTV8':
            raise SystemExit('Tibia.spr criptografado (OTV8) nao suportado - use o .spr original')
        if extended:
            self.count = struct.unpack_from('<I', self.mm, 4)[0]
            self.table = 8
        else:
            self.count = struct.unpack_from('<H', self.mm, 4)[0]
            self.table = 6

    def addresses(self):
        return np.frombuffer(self.mm, np.uint32, self.count, self.table)

    def get(self, sid):
        if not (1 <= sid <= self.count):
            return None
        mm = self.mm
        addr = struct.unpack_from('<I', mm, self.table + (sid - 1) * 4)[0]
        if addr == 0:
            return None
        size = struct.unpack_from('<H', mm, addr + 3)[0]   # 3 bytes = color key (ignorado)
        pos, end = addr + 5, addr + 5 + size
        px = np.zeros(TILE * TILE * 4, np.uint8)
        w, bpp, total = 0, self.bpp, TILE * TILE * 4
        while pos < end and w < total:
            t, c = struct.unpack_from('<HH', mm, pos)
            pos += 4
            w += t * 4
            n = max(0, min(c, (total - w) // 4))
            if n:
                data = np.frombuffer(mm, np.uint8, n * bpp, pos).reshape(n, bpp)
                blk = px[w:w + n * 4].reshape(n, 4)
                blk[:, :bpp] = data
                if bpp == 3:
                    blk[:, 3] = 255
            pos += c * bpp
            w += c * 4
        return px.reshape(TILE, TILE, 4)


def map_attr(attr, ver):
    """Mesmo remapeamento de ThingType::unserialize. None = flag sem dados (ignorar)."""
    if ver >= 1000:
        return 253 if attr == 16 else (attr - 1 if attr > 16 else attr)
    if ver >= 860:
        return attr
    if ver >= 780:
        if attr == 8:
            return None             # chargeable
        return attr - 1 if attr > 8 else attr
    if ver >= 755:
        return 252 if attr == 23 else attr
    raise SystemExit('versao < 7.55 nao suportada por este script')


ATTR_U16 = {0, 8, 9, 25, 28, 29, 32, 34}   # ground, writable, writableOnce, elevation, minimap, lens, cloth, usable


def read_dat(path, ver, flags):
    """Retorna lista de (categoria, id, grupos); grupo = (w, h, layers, px, py, pz, fases, sprite_ids)."""
    b = open(path, 'rb').read()
    p = 4
    counts = struct.unpack_from('<4H', b, p)
    p += 8
    things = []
    for cat in range(4):
        first = 100 if cat == 0 else 1
        for tid in range(first, counts[cat] + 1):
            for _ in range(256):
                raw = b[p]
                p += 1
                if raw == 255:
                    break
                a = map_attr(raw, ver)
                if a is None:
                    continue
                if a in ATTR_U16:
                    p += 2
                elif a in (21, 24):          # light, displacement
                    p += 4
                elif a == 33:                # market
                    p += 6
                    ln = struct.unpack_from('<H', b, p)[0]
                    p += 2 + ln + 4
                elif a == 38:                # bones
                    p += 16
            else:
                raise SystemExit('dat corrompido ou flags/versao erradas (cat %d id %d)' % (cat, tid))

            has_fg = cat == 1 and flags['frame_groups']
            ngroups = 1
            if has_fg:
                ngroups = b[p]
                p += 1
            groups = []
            for _ in range(ngroups):
                if has_fg:
                    p += 1
                w, h = b[p], b[p + 1]
                p += 2
                if w > 1 or h > 1:
                    p += 1                   # exact size
                layers, px_, py_, pz_, phases = b[p], b[p + 1], b[p + 2], b[p + 3], b[p + 4]
                p += 5
                if phases > 1 and flags['frame_durations']:
                    p += 6 + phases * 8
                n = w * h * layers * px_ * py_ * pz_ * phases
                if flags['extended']:
                    ids = struct.unpack_from('<%dI' % n, b, p)
                    p += 4 * n
                else:
                    ids = struct.unpack_from('<%dH' % n, b, p)
                    p += 2 * n
                groups.append((w, h, layers, px_, py_, pz_, phases, ids))
            things.append((cat, tid, groups))
    if p != len(b):
        raise SystemExit('dat lido ate %d de %d bytes: versao (--version) ou Tibia.otfi nao batem' % (p, len(b)))
    return things, counts


# --------------------------------------------------------------------------- upscale

def scale2x(a):
    """EPX/Scale2x em RGBA (bom para pixel art: nao inventa cores)."""
    v = a.view(np.uint32)[..., 0] if a.flags['C_CONTIGUOUS'] else np.ascontiguousarray(a).view(np.uint32)[..., 0]
    pd = np.pad(v, 1, mode='edge')
    P = pd[1:-1, 1:-1]
    A, D = pd[:-2, 1:-1], pd[2:, 1:-1]   # cima, baixo
    C, B = pd[1:-1, :-2], pd[1:-1, 2:]   # esquerda, direita
    e0 = np.where((C == A) & (C != D) & (A != B), A, P)
    e1 = np.where((A == B) & (A != C) & (B != D), B, P)
    e2 = np.where((D == C) & (D != B) & (C != A), C, P)
    e3 = np.where((B == D) & (B != A) & (D != C), D, P)
    h, w = P.shape
    out = np.empty((h * 2, w * 2), np.uint32)
    out[0::2, 0::2], out[0::2, 1::2], out[1::2, 0::2], out[1::2, 1::2] = e0, e1, e2, e3
    return out.view(np.uint8).reshape(h * 2, w * 2, 4)


def nearest(a, s):
    return np.repeat(np.repeat(a, s, 0), s, 1)


_XBRZ = None


def load_xbrz():
    """xbrz.dll compilada de Tool/xBRZ_1.9 por Tool/xbrz_dll/build.bat."""
    global _XBRZ
    if _XBRZ is None:
        import ctypes
        path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'xbrz_dll', 'xbrz.dll')
        if not os.path.exists(path):
            raise SystemExit('xbrz.dll nao encontrada em %s - rode Tool\\xbrz_dll\\build.bat' % path)
        lib = ctypes.CDLL(path)
        lib.xbrz_scale_bgra.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
        lib.xbrz_scale_bgra.restype = ctypes.c_int
        _XBRZ = lib
    return _XBRZ


def xbrz(a, s):
    """xBRZ em RGBA: suaviza curvas e diagonais da pixel art (melhor que scale2x)."""
    lib = load_xbrz()
    h, w = a.shape[:2]
    src = np.ascontiguousarray(a[..., [2, 1, 0, 3]])          # RGBA -> BGRA (= 0xAARRGGBB)
    dst = np.empty((h * s, w * s, 4), np.uint8)
    if not lib.xbrz_scale_bgra(s, src.ctypes.data, dst.ctypes.data, w, h):
        raise RuntimeError('xbrz_scale_bgra falhou')
    return dst[..., [2, 1, 0, 3]].copy()


_warned = set()


def warn_once(msg):
    if msg not in _warned:
        _warned.add(msg)
        print('aviso:', msg, file=sys.stderr)


def upscale_batch(arrs, o):
    s = o.scale
    if o.mode == 'nearest':
        return [nearest(a, s) for a in arrs]
    if o.mode == 'xbrz':
        return [xbrz(a, s) for a in arrs]
    if o.mode == 'scale2x':
        out = []
        for a in arrs:
            for _ in range({2: 1, 4: 2}[s]):
                a = scale2x(a)
            out.append(a)
        return out
    # external: roda o comando uma vez para o lote inteiro
    tmp = tempfile.mkdtemp(prefix='hdpipe_')
    din, dout = os.path.join(tmp, 'in'), os.path.join(tmp, 'out')
    os.makedirs(din)
    os.makedirs(dout)
    try:
        for i, a in enumerate(arrs):
            Image.fromarray(a, 'RGBA').save(os.path.join(din, '%d.png' % i))
        cmd = o.external.format(input=din, output=dout, scale=s)
        subprocess.run(cmd, shell=True, check=True, stdout=subprocess.DEVNULL)
        found = {}
        for fn in os.listdir(dout):
            m = re.match(r'^(\d+)', fn)
            if m and fn.lower().endswith('.png'):
                found[int(m.group(1))] = os.path.join(dout, fn)
        out = []
        for i, a in enumerate(arrs):
            exp = (a.shape[1] * s, a.shape[0] * s)
            if i not in found:
                warn_once('comando externo nao gerou algumas imagens; usando nearest nelas')
                out.append(nearest(a, s))
                continue
            im = Image.open(found[i])
            has_alpha = 'A' in im.getbands()
            im = im.convert('RGBA')
            if im.size != exp:
                warn_once('comando externo gerou tamanho %s, esperado %s: redimensionando' % (im.size, exp))
                im = im.resize(exp, Image.LANCZOS)
            r = np.array(im)
            if not has_alpha:
                warn_once('comando externo descartou o alpha; usando alpha do nearest')
                r[..., 3] = nearest(a, s)[..., 3]
            out.append(r)
        return out
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def snap_mask(up, palette):
    """Mascara de outfit: so cores puras do template + transparente (senao a pintura do outfit borra)."""
    a = up[..., 3]
    opaque = a >= 128
    rgb = up[..., :3].astype(np.int32)
    d = ((rgb[:, :, None, :] - palette[None, None, :, :]) ** 2).sum(-1)
    up[..., :3] = palette[d.argmin(-1)].astype(np.uint8)
    up[..., 3] = np.where(opaque, 255, 0)
    up[~opaque] = 0
    return up


def bleed_colors(img, passes=4):
    """Pinta o RGB dos pixels transparentes com a cor media dos vizinhos opacos (alpha continua 0).
    Quando o client reduz/filtra a imagem (itens nos slots, mipmaps), a borda mistura com essa
    cor em vez de preto - sem contorno escuro / pontos pretos."""
    rgb = img[..., :3].astype(np.float32)
    known = img[..., 3] > 0
    rgb[~known] = 0
    h, w = known.shape
    for _ in range(passes):
        if known.all():
            break
        acc = np.zeros((h, w, 3), np.float32)
        cnt = np.zeros((h, w), np.float32)
        kp = np.pad(known, 1)
        rp = np.pad(rgb, ((1, 1), (1, 1), (0, 0)))
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                k = kp[1 + dy:1 + dy + h, 1 + dx:1 + dx + w]
                acc += rp[1 + dy:1 + dy + h, 1 + dx:1 + dx + w] * k[..., None]
                cnt += k
        new = (~known) & (cnt > 0)
        if not new.any():
            break
        rgb[new] = acc[new] / cnt[new][:, None]
        known = known | new
    out = img.copy()
    trans = img[..., 3] == 0
    out[..., :3][trans] = np.clip(rgb[trans] + 0.5, 0, 255).astype(np.uint8)
    out[..., :3][trans & ~known] = 0
    return out


def postprocess(up, o, is_mask, palette):
    if is_mask:
        return snap_mask(up, palette)             # mascara: cor exata, transparente = 0
    a = up[..., 3]
    if o.alpha == 'binary':
        up[..., 3] = np.where(a >= 128, 255, 0).astype(np.uint8)
    elif o.alpha_threshold:
        up[..., 3] = np.where(a < o.alpha_threshold, 0, a).astype(np.uint8)
    if o.no_bleed:
        up[up[..., 3] == 0] = 0
        return up
    return bleed_colors(up)


# --------------------------------------------------------------------------- worker

G = {}


def _init(spr_path, extended, transparency, o):
    G['spr'] = Spr(spr_path, extended, transparency)
    G['o'] = o


def _work(chunk):
    spr, o = G['spr'], G['o']
    T, P = TILE, o.pad
    jobs = []
    for cat, tid, groups, owned in chunk:
        done = set()
        for (w, h, L, PX, PY, PZ, A, ids) in groups:
            for a in range(A):
                for z in range(PZ):
                    for y in range(PY):
                        for x in range(PX):
                            for l in range(L):
                                base = ((((a * PZ + z) * PY + y) * PX + x) * L + l) * h * w
                                cells, save = [], []
                                for hh in range(h):
                                    for ww in range(w):
                                        sid = ids[base + hh * w + ww]
                                        cell = (sid, w - ww - 1, h - hh - 1)
                                        cells.append(cell)
                                        if sid and sid in owned and sid not in done:
                                            if o.resume and os.path.exists(os.path.join(o.out, '%d.png' % sid)):
                                                done.add(sid)
                                                continue
                                            save.append(cell)
                                            done.add(sid)
                                if not save:
                                    continue
                                cv = np.zeros((h * T + 2 * P, w * T + 2 * P, 4), np.uint8)
                                empty = set()
                                for sid, c, r in cells:
                                    if sid:
                                        img = spr.get(sid)
                                        if img is not None:
                                            cv[P + r * T:P + (r + 1) * T, P + c * T:P + (c + 1) * T] = img
                                        else:
                                            empty.add(sid)    # vazia no spr: nada a gerar
                                save = [s for s in save if s[0] not in empty]
                                if not save:
                                    continue
                                if o.magenta:
                                    m = (cv[..., 0] == 255) & (cv[..., 1] == 0) & (cv[..., 2] == 255)
                                    cv[m] = 0
                                cv[cv[..., 3] == 0] = 0
                                if P:
                                    # margem = borda repetida (nao transparente): senao o ampliador
                                    # "arredonda" os cantos de pisos opacos e abre buracos pretos
                                    # nas quinas dos tiles. Borda transparente continua transparente.
                                    cv = np.pad(cv[P:-P, P:-P], ((P, P), (P, P), (0, 0)), mode='edge')
                                is_mask = cat == 1 and l >= 1
                                pal = None
                                if is_mask:
                                    cols = np.unique(cv[cv[..., 3] > 0][:, :3], axis=0)
                                    pal = cols.astype(np.int32) if 0 < len(cols) <= 8 else TEMPLATE_COLORS
                                jobs.append((cv, w, h, save, is_mask, pal))
    if not jobs:
        return 0
    ups = upscale_batch([j[0] for j in jobs], o)
    S = o.scale
    TT, PP = T * S, P * S
    saved = 0
    for (cv, w, h, save, is_mask, pal), up in zip(jobs, ups):
        up = postprocess(np.ascontiguousarray(up), o, is_mask, pal)
        up = up[PP:PP + h * TT, PP:PP + w * TT]
        for sid, c, r in save:
            tile = np.ascontiguousarray(up[r * TT:(r + 1) * TT, c * TT:(c + 1) * TT])
            Image.fromarray(tile, 'RGBA').save(os.path.join(o.out, '%d.png' % sid), compress_level=9)
            saved += 1
    return saved


# --------------------------------------------------------------------------- comandos

def guess_version(things_dir, v):
    if v:
        return v
    m = re.search(r'(\d{3,4})', os.path.basename(os.path.normpath(things_dir)))
    if not m:
        raise SystemExit('informe --version (ex: 800)')
    return int(m.group(1))


def parse_only(specs):
    if not specs:
        return None
    sel = []
    for s in specs:
        cat, _, rng = s.partition(':')
        a, _, b = rng.partition('-')
        sel.append((CATS[cat], int(a), int(b or a)))
    return sel


def cmd_upscale(o):
    flags = read_otfi(o.things)
    ver = guess_version(o.things, o.version)
    if o.alpha == 'auto':
        o.alpha = 'keep' if flags['transparency'] else 'binary'
    if o.mode == 'xbrz':
        load_xbrz()   # falha cedo se a dll nao existir
    if o.mode == 'external' and not o.external:
        raise SystemExit('--mode external precisa de --external "comando {input} {output} {scale}"')
    os.makedirs(o.out, exist_ok=True)
    print('versao %d, flags %s, alpha=%s, modo=%s, escala=%dx' % (ver, flags, o.alpha, o.mode, o.scale))

    things, counts = read_dat(os.path.join(o.things, 'Tibia.dat'), ver, flags)
    spr_path = os.path.join(o.things, 'Tibia.spr')
    spr = Spr(spr_path, flags['extended'], flags['transparency'])
    print('dat: %d itens, %d outfits, %d efeitos, %d misseis | spr: %d sprites' % (counts + (spr.count,)))

    sel = parse_only(o.only)
    if sel:
        things = [t for t in things if any(t[0] == c and a <= t[1] <= b for c, a, b in sel)]

    # cada sprite pertence ao primeiro objeto que a usa (resultado deterministico)
    owner = {}
    for idx, (cat, tid, groups) in enumerate(things):
        for g in groups:
            for sid in g[7]:
                if sid and sid not in owner:
                    owner[sid] = idx
    owned = [set() for _ in things]
    for sid, idx in owner.items():
        owned[idx].add(sid)
    work = [(c, t, g, frozenset(owned[i])) for i, (c, t, g) in enumerate(things) if owned[i]]

    if not o.no_orphans and not sel:
        addr = spr.addresses()
        orphans = [int(i) + 1 for i in np.nonzero(addr)[0] if int(i) + 1 not in owner]
        print('sprites fora de qualquer objeto do dat (ampliadas sozinhas): %d' % len(orphans))
        work += [(4, sid, [(1, 1, 1, 1, 1, 1, 1, (sid,))], frozenset((sid,))) for sid in orphans]

    total_sprites = sum(len(w[3]) for w in work)
    chunks, cur, n = [], [], 0
    for item in work:
        cur.append(item)
        n += len(item[3])
        if n >= o.chunk:
            chunks.append(cur)
            cur, n = [], 0
    if cur:
        chunks.append(cur)

    print('sprites a gerar: %d em %d lotes, %d processos' % (total_sprites, len(chunks), o.workers))
    t0, done, saved = time.time(), 0, 0
    with ProcessPoolExecutor(o.workers, initializer=_init,
                             initargs=(spr_path, flags['extended'], flags['transparency'], o)) as ex:
        futs = [ex.submit(_work, c) for c in chunks]
        for f in as_completed(futs):
            saved += f.result()
            done += 1
            el = time.time() - t0
            eta = el / done * (len(chunks) - done)
            print('\r  lote %d/%d  salvas %d  %.0fs  (faltam ~%.0fs)   ' % (done, len(chunks), saved, el, eta), end='')
    print('\npronto: %d PNGs em %s' % (saved, o.out))


def png_size(path):
    with open(path, 'rb') as f:
        head = f.read(24)
    if head[:8] != b'\x89PNG\r\n\x1a\n':
        return None
    return struct.unpack('>II', head[16:24])


def scan_pngs(png_dir):
    """[(sid, nome, bytes, mtime)] ordenado por id; o scandir ja traz size/mtime sem abrir os arquivos"""
    files = []
    with os.scandir(png_dir) as it:
        for e in it:
            m = re.fullmatch(r'(\d+)\.png', e.name, re.I)
            if m and e.is_file():
                st = e.stat()
                files.append((int(m.group(1)), e.name, st.st_size, st.st_mtime))
    files.sort()
    return files


def pack_parts(files, ids_per_file, name):
    """divide por FAIXA DE IDS (sprite N -> arquivo (N-1)//ids_per_file), nao por quantidade:
    assim um sprite novo/alterado so mexe no .cwm da faixa dele"""
    parts = {}
    for f in files:
        parts.setdefault((f[0] - 1) // ids_per_file, []).append(f)
    return {'%s%s.cwm' % (name, '' if k == 0 else k): part for k, part in sorted(parts.items())}


def check_png_sizes(png_dir, files, size):
    bad = [f[1] for f in files if png_size(os.path.join(png_dir, f[1])) != (size, size)]
    if bad:
        raise SystemExit('%d PNGs nao sao %dx%d (ex: %s) - o client exige tamanho exato'
                         % (len(bad), size, size, ', '.join(bad[:5])))


def write_cwm(path, png_dir, part, size, sig):
    """grava em .tmp e troca no fim: um pack interrompido nao deixa .cwm pela metade na pasta do client"""
    meta, off = bytearray(), 0
    for sid, fn, sz, _ in part:
        nm = ('%d.png' % sid).encode()
        meta += struct.pack('<IIH', off, sz, len(nm)) + nm
        off += sz
    tmp = path + '.tmp'
    with open(tmp, 'wb') as out:
        if sig:
            out.write(struct.pack('<BHIII', 2, size, sig[0], sig[1], len(part)))
        else:
            out.write(struct.pack('<BHI', 1, size, len(part)))
        out.write(meta)
        for sid, fn, sz, _ in part:
            with open(os.path.join(png_dir, fn), 'rb') as f:
                data = f.read()
            if len(data) != sz:
                os.remove(tmp)
                raise SystemExit('%s mudou de tamanho durante o pack (upscale ainda rodando?)' % fn)
            out.write(data)
    os.replace(tmp, path)


def spr_signature(things_dir):
    flags = read_otfi(things_dir)
    spr = Spr(os.path.join(things_dir, 'Tibia.spr'), flags['extended'], flags['transparency'])
    return (struct.unpack_from('<I', spr.mm, 0)[0], spr.count)


def cmd_pack(o):
    files = scan_pngs(o.png)
    if not files:
        raise SystemExit('nenhum <id>.png em ' + o.png)
    os.makedirs(o.out, exist_ok=True)
    sig = None
    if o.things:
        sig = spr_signature(o.things)
        print('cwm v2 com assinatura do Tibia.spr: %08X, %d sprites' % sig)
    else:
        print('aviso: sem --things o .cwm sai no formato v1 (o client nao consegue conferir se e do mesmo .spr)')
    parts = pack_parts(files, o.per_file, o.name)
    old = [f for f in os.listdir(o.out) if f.lower().endswith(('.cwm', '.cwm.enc'))]

    if o.incremental:
        return pack_incremental(o, files, parts, old, sig)

    check_png_sizes(o.png, files, o.size)
    if old:
        if not o.force:
            raise SystemExit('ja existem %s em %s. O client carrega TODOS os .cwm da pasta e o primeiro '
                             'id carregado vence: use --force para apaga-los (ou --incremental).' % (old, o.out))
        for f in old:
            os.remove(os.path.join(o.out, f))
    for name, part in parts.items():
        write_cwm(os.path.join(o.out, name), o.png, part, o.size, sig)
        print('%s: %d sprites, %.1f MB' % (name, len(part), os.path.getsize(os.path.join(o.out, name)) / 1e6))
    tot = sum(f[2] for f in files)
    print('total %.0f MB (o client mantem tudo isso na RAM com o HD carregado)' % (tot / 1e6))


def pack_incremental(o, files, parts, old, sig):
    """regrava so os .cwm cuja faixa mudou (PNG novo, removido, de outro tamanho ou mais novo que o .cwm);
    nos outros so atualiza a assinatura do .spr no cabecalho (8 bytes), que muda sempre que o spr cresce"""
    if not sig:
        raise SystemExit('--incremental precisa de --things (a assinatura do .spr tem de ir em todos os .cwm)')
    enc = [f for f in old if f.lower().endswith('.enc')]
    if enc:
        raise SystemExit('%s sao criptografados: nao da para comparar. Use --force para reempacotar tudo.' % enc)
    rewrite, resign, same = [], [], []
    for name, part in parts.items():
        path = os.path.join(o.out, name)
        if name not in old:
            rewrite.append((name, 'novo'))
            continue
        size, _, entries, csig = read_cwm_index(path, want_sig=True)
        mtime = os.path.getmtime(path)
        if size != o.size:
            rewrite.append((name, 'tamanho %d -> %d' % (size, o.size)))
        elif csig is None:
            rewrite.append((name, 'formato v1'))
        elif [(n, s) for n, _, s in entries] != [('%d.png' % f[0], f[2]) for f in part]:
            have = {n for n, _, _ in entries}; want = {'%d.png' % f[0] for f in part}
            rewrite.append((name, '+%d -%d sprites, ou PNG de outro tamanho' % (len(want - have), len(have - want))))
        elif any(f[3] > mtime for f in part):
            rewrite.append((name, '%d PNGs mais novos que o .cwm' % sum(f[3] > mtime for f in part)))
        elif tuple(csig) != sig:
            resign.append(name)
        else:
            same.append(name)
    extra = [f for f in old if f not in parts]

    for name, why in rewrite:
        part = parts[name]
        check_png_sizes(o.png, part, o.size)
        write_cwm(os.path.join(o.out, name), o.png, part, o.size, sig)
        print('%s: regravado (%s) - %d sprites, %.1f MB'
              % (name, why, len(part), os.path.getsize(os.path.join(o.out, name)) / 1e6))
    for name in resign:
        with open(os.path.join(o.out, name), 'r+b') as f:
            f.seek(3)  # u8 versao + u16 tamanho, depois u32 assinatura + u32 quantidade
            f.write(struct.pack('<II', sig[0], sig[1]))
        print('%s: so a assinatura do .spr atualizada' % name)
    for name in extra:
        os.remove(os.path.join(o.out, name))
        print('%s: apagado (nao corresponde a nenhuma faixa de ids)' % name)
    print('incremental: %d regravados, %d so assinatura, %d sem mudanca, %d apagados'
          % (len(rewrite), len(resign), len(same), len(extra)))


def read_cwm_index(path, want_sig=False):
    sig = None
    with open(path, 'rb') as f:
        ver, size = struct.unpack('<BH', f.read(3))
        if ver == 2:
            sig = struct.unpack('<II', f.read(8))
        elif ver != 1:
            raise SystemExit('%s: versao de cwm invalida (%d)' % (path, ver))
        n = struct.unpack('<I', f.read(4))[0]
        entries = []
        for _ in range(n):
            off, sz, ln = struct.unpack('<IIH', f.read(10))
            entries.append((f.read(ln).decode(), off, sz))
        base = f.tell()
    if want_sig:
        return size, base, entries, sig
    return size, base, entries


def cmd_unpack(o):
    os.makedirs(o.out, exist_ok=True)
    for path in o.cwm:
        size, base, entries = read_cwm_index(path)
        with open(path, 'rb') as f:
            for name, off, sz in entries:
                f.seek(base + off)
                with open(os.path.join(o.out, name), 'wb') as out:
                    out.write(f.read(sz))
        print('%s: %d sprites %dx%d' % (path, len(entries), size, size))


def cmd_verify(o):
    flags = read_otfi(o.things)
    spr = Spr(os.path.join(o.things, 'Tibia.spr'), flags['extended'], flags['transparency'])
    want = set(int(i) + 1 for i in np.nonzero(spr.addresses())[0])
    d = o.cwm_dir or o.things
    cwms = sorted(f for f in os.listdir(d) if f.lower().endswith('.cwm'))
    if not cwms:
        raise SystemExit('nenhum .cwm em ' + d)
    have, sizes, wrong, dup = set(), set(), [], 0
    spr_sig = (struct.unpack_from('<I', spr.mm, 0)[0], spr.count)
    bad_sig = []
    for fn in cwms:
        path = os.path.join(d, fn)
        size, base, entries, sig = read_cwm_index(path, want_sig=True)
        if sig is None:
            print('%s: formato v1 (sem assinatura do .spr)' % fn)
        elif tuple(sig) != spr_sig:
            bad_sig.append(fn)
        sizes.add(size)
        with open(path, 'rb') as f:
            for name, off, sz in entries:
                sid = int(name.split('.')[0])
                if sid in have:
                    dup += 1
                have.add(sid)
                f.seek(base + off)
                head = f.read(24)
                if head[:8] != b'\x89PNG\r\n\x1a\n' or struct.unpack('>II', head[16:24]) != (size, size):
                    wrong.append(sid)
    missing = sorted(want - have)
    print('arquivos: %s | tamanho declarado: %s' % (cwms, sorted(sizes)))
    print('sprites no spr (nao vazias): %d | no cwm: %d | duplicadas: %d' % (len(want), len(have), dup))
    print('FALTANDO no cwm (ficam invisiveis no HD): %d %s' % (len(missing), missing[:40]))
    print('PNG invalido ou tamanho errado: %d %s' % (len(wrong), wrong[:40]))
    if len(sizes) > 1:
        print('ERRO: .cwm com tamanhos diferentes - o client desliga o HD')
    if bad_sig:
        print('ERRO: %s nao pertencem a este Tibia.spr (assinatura/quantidade) - o client desliga o HD' % bad_sig)
    return 1 if missing or wrong or len(sizes) > 1 or bad_sig else 0


def cmd_export(o):
    flags = read_otfi(o.things)
    spr = Spr(os.path.join(o.things, 'Tibia.spr'), flags['extended'], flags['transparency'])
    a, _, b = (o.ids or '1-%d' % spr.count).partition('-')
    os.makedirs(o.out, exist_ok=True)
    n = 0
    for sid in range(int(a), int(b or a) + 1):
        img = spr.get(sid)
        if img is not None:
            Image.fromarray(img, 'RGBA').save(os.path.join(o.out, '%d.png' % sid))
            n += 1
    print('%d PNGs exportados para %s' % (n, o.out))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)

    u = sub.add_parser('upscale', help='dat+spr -> pasta de PNG HD')
    u.add_argument('--things', required=True, help='pasta com Tibia.dat/.spr/.otfi (ex: data/things/800)')
    u.add_argument('--out', required=True, help='pasta de saida dos <id>.png')
    u.add_argument('--version', type=int, help='versao do client (padrao: numero da pasta, ex 800)')
    u.add_argument('--mode', choices=['xbrz', 'scale2x', 'nearest', 'external'], default='scale2x',
                   help='xbrz: mais suave (precisa de Tool/xbrz_dll/xbrz.dll); scale2x: so pixel art')
    u.add_argument('--external', help='comando p/ --mode external, com {input} {output} {scale} (pastas)')
    u.add_argument('--scale', type=int, choices=[2, 4], default=2)
    u.add_argument('--pad', type=int, default=2, help='margem transparente (px 32) antes de ampliar')
    u.add_argument('--alpha', choices=['auto', 'binary', 'keep'], default='auto',
                   help='binary: alpha 0/255 (padrao se otfi transparency=false)')
    u.add_argument('--alpha-threshold', type=int, default=0, help='com --alpha keep: zera alpha abaixo disto')
    u.add_argument('--magenta', action='store_true', help='tambem trata #FF00FF como transparente')
    u.add_argument('--no-bleed', action='store_true',
                   help='nao espalhar a cor nas areas transparentes (padrao espalha: evita borda preta ao filtrar)')
    u.add_argument('--only', nargs='+', help='filtro p/ teste, ex: item:100-500 creature:1-20')
    u.add_argument('--no-orphans', action='store_true', help='nao gerar sprites que nenhum objeto usa')
    u.add_argument('--resume', action='store_true', help='pula <id>.png que ja existe na saida')
    u.add_argument('--workers', type=int, default=max(1, (os.cpu_count() or 2) - 1))
    u.add_argument('--chunk', type=int, default=400, help='sprites por lote')

    p = sub.add_parser('pack', help='pasta de PNG -> .cwm')
    p.add_argument('--png', required=True)
    p.add_argument('--out', required=True, help='pasta de destino (ex: data/things/800)')
    p.add_argument('--size', type=int, default=64)
    p.add_argument('--per-file', type=int, default=20000,
                   help='faixa de ids por arquivo .cwm (sprite N vai para o arquivo (N-1)//per-file)')
    p.add_argument('--name', default='Tibia')
    p.add_argument('--force', action='store_true', help='apaga .cwm antigos da pasta de destino')
    p.add_argument('--incremental', action='store_true',
                   help='so regrava os .cwm cuja faixa de ids mudou; nos outros atualiza a assinatura do .spr')
    p.add_argument('--things', help='pasta do Tibia.spr: grava a assinatura dele no .cwm (v2), '
                                    'para o client recusar um HD de outro .spr')

    x = sub.add_parser('unpack', help='.cwm -> pasta de PNG')
    x.add_argument('--cwm', nargs='+', required=True)
    x.add_argument('--out', required=True)

    v = sub.add_parser('verify', help='confere .cwm contra o .spr')
    v.add_argument('--things', required=True)
    v.add_argument('--cwm-dir', help='pasta dos .cwm (padrao: --things)')

    e = sub.add_parser('export', help='.spr -> PNG 32x32')
    e.add_argument('--things', required=True)
    e.add_argument('--out', required=True)
    e.add_argument('--ids', help='ex: 1-5000')

    o = ap.parse_args()
    sys.exit({'upscale': cmd_upscale, 'pack': cmd_pack, 'unpack': cmd_unpack,
              'verify': cmd_verify, 'export': cmd_export}[o.cmd](o) or 0)


if __name__ == '__main__':
    main()
