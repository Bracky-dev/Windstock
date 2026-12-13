#!/usr/bin/env python3
"""Re-lay the arm64 Frida gadget for phones with 16 KB memory pages.

  gadget_16k.py frida-gadget-16.7.19-android-arm64.so out.so

Frida 16.7.19 is linked for 4 KB pages (17.x gadgets crash on some phones, so no upgrade). Android
then loads the whole app in a compatibility mode, behind a warning the player has to close. Segments
can't move apart in memory -- code reaches data pc-relative -- but only one 16 KB page is shared by
two of them: the end of the code and the first few objects of .data.rel.ro. Those objects move to a
segment of their own at the end, with the code and relocations that point at them; every other byte
keeps its address, and file offsets become equal to addresses. Works on 4 KB phones as well.
"""
import hashlib
import struct
import sys

SHA = "61be4bbeae285bb19164dc9eebee58669f6ad2ab4b4d64422ea0a779731b0898"
PAGE = 0x4000
LO, HI = 0x17B3DE0, 0x17B4028            # the objects on the shared page (HI = start of the next one)

src, out = sys.argv[1:3]
d = open(src, "rb").read()
if hashlib.sha256(d).hexdigest() != SHA:
    sys.exit("gadget_16k.py knows frida-gadget 16.7.19 arm64 only; this is another file")

phoff, shoff = struct.unpack_from("<QQ", d, 32)
phnum, _, shnum = struct.unpack_from("<HHH", d, 56)
PH, SH = "<IIQQQQQQ", "<IIQQQQIIQQ"      # type flags off vaddr paddr filesz memsz align
phs = [list(struct.unpack_from(PH, d, phoff + 56 * i)) for i in range(phnum)]
shs = [list(struct.unpack_from(SH, d, shoff + 64 * i)) for i in range(shnum)]
loads = [p for p in phs if p[0] == 1]
new = (max(p[3] + p[6] for p in loads) + PAGE - 1) & -PAGE
delta = new - LO
moves = lambda a: LO <= a < HI

img = bytearray(new)                     # file offset = address
for p in loads:
    img[p[3]:p[3] + p[5]] = d[p[2]:p[2] + p[5]]
img += img[LO:HI]

# relocations in, and to, the moved objects
rela = next(s for s in shs if s[1] == 4 and s[3] == 0x3B80)
relocs = 0
for at in range(rela[3], rela[3] + rela[5], 24):
    off, info, add = struct.unpack_from("<QQq", img, at)
    if moves(off) or (info == 0x403 and moves(add)):
        struct.pack_into("<QQq", img, at, off + delta * moves(off), info, add + delta * (info == 0x403 and moves(add)))
        relocs += 1
symtab = next(s for s in shs if s[1] == 11)
for at in range(symtab[3], symtab[3] + symtab[5], 24):
    assert not moves(struct.unpack_from("<Q", img, at + 8)[0]), "a symbol points at the moved objects"

# code: adrp xN, page ... add xD, xN, #low
text = next(p for p in loads if p[1] & 1)
refs = 0
for pc in range(text[3], text[3] + text[5], 4):
    ins = struct.unpack_from("<I", img, pc)[0]
    if ins & 0x9F000000 != 0x90000000:
        continue
    imm = ((ins >> 5 & 0x7FFFF) << 2 | ins >> 29 & 3)
    page = (pc & ~0xFFF) + ((imm - (1 << 21) if imm >> 20 else imm) << 12)
    if page not in (LO & ~0xFFF, (HI - 1) & ~0xFFF):
        continue
    for at in range(pc + 4, pc + 16, 4):
        use = struct.unpack_from("<I", img, at)[0]
        if use >> 5 & 31 == ins & 31 and use & 0xFFC00000 == 0x91000000:
            break
    else:
        sys.exit("unexpected use of the moved objects at 0x%x" % pc)
    target = page + (use >> 10 & 0xFFF)
    if not moves(target):
        assert target >= HI
        continue
    target += delta
    imm = (target >> 12) - (pc >> 12)
    struct.pack_into("<I", img, pc, ins & 0x9F00001F | (imm & 3) << 29 | (imm >> 2 & 0x7FFFF) << 5)
    struct.pack_into("<I", img, at, use & ~(0xFFF << 10) | (target & 0xFFF) << 10)
    refs += 1

# headers
edge = (LO + PAGE - 1) & -PAGE
def trim(h, vaddr, size):                # .data.rel.ro / its segment / RELRO now start on a page of their own
    if h[vaddr] == LO:
        for s in size:
            h[s] -= edge - LO
        h[vaddr] = edge
for p in phs:
    trim(p, 3, (5, 6))
    p[2] = p[4] = p[3]
    if p[0] == 1:
        p[7] = PAGE
note = next(p for p in phs if p[0] == 4)  # its header makes room for the new segment's
phs.remove(note)
phs.insert(max(i for i, p in enumerate(phs) if p[0] == 1) + 1, [1, 6, new, new, new, HI - LO, HI - LO, PAGE])
for i, p in enumerate(phs):
    struct.pack_into(PH, img, phoff + 56 * i, *p)
for s in shs:
    if s[2] & 2:                         # SHF_ALLOC
        trim(s, 3, (5,))
        s[4] = s[3]
names = shs[struct.unpack_from("<H", d, 62)[0]]
names[4], blob = len(img), d[names[4]:names[4] + names[5]]
img += blob
img += bytes(-len(img) % 8)
struct.pack_into("<Q", img, 40, len(img))
for s in shs:
    img += struct.pack(SH, *s)

segs = sorted((p[3], p[3] + p[6]) for p in phs if p[0] == 1)
for (_, end), (start, _) in zip(segs, segs[1:]):
    assert (end + PAGE - 1) & -PAGE <= start & -PAGE, "two segments share a page"
open(out, "wb").write(img)
print("gadget: 16 KB pages (%d relocations, %d code references moved)" % (relocs, refs))
