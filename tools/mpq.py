"""Minimal MPQ (v1) reader / patcher for Warcraft III maps. Stdlib only.

Patching never moves existing file data: new or replaced files are appended
after the last block and fresh hash/block tables are written at the end. That
keeps FIX_KEY-encrypted files (whose key depends on their offset) readable and
lets us carry files whose names we don't know.
"""
import bz2
import struct
import zlib

MPQ_FILE_IMPLODE = 0x00000100
MPQ_FILE_COMPRESS = 0x00000200
MPQ_FILE_ENCRYPTED = 0x00010000
MPQ_FILE_FIX_KEY = 0x00020000
MPQ_FILE_SINGLE_UNIT = 0x01000000
MPQ_FILE_SECTOR_CRC = 0x04000000
MPQ_FILE_EXISTS = 0x80000000

HASH_EMPTY = 0xFFFFFFFF
HASH_DELETED = 0xFFFFFFFE


def _crypt_table():
    table = [0] * 0x500
    seed = 0x00100001
    for i in range(0x100):
        idx = i
        for _ in range(5):
            seed = (seed * 125 + 3) % 0x2AAAAB
            hi = (seed & 0xFFFF) << 16
            seed = (seed * 125 + 3) % 0x2AAAAB
            table[idx] = hi | (seed & 0xFFFF)
            idx += 0x100
    return table


CRYPT = _crypt_table()


def hash_string(s, kind):
    """kind: 0 = table offset, 1 = name A, 2 = name B, 3 = file key."""
    seed1, seed2 = 0x7FED7FED, 0xEEEEEEEE
    for ch in s.upper().replace("/", "\\"):
        c = ord(ch)
        seed1 = CRYPT[(kind << 8) + c] ^ ((seed1 + seed2) & 0xFFFFFFFF)
        seed2 = (c + seed1 + seed2 + (seed2 << 5) + 3) & 0xFFFFFFFF
    return seed1


def _crypt(data, key, decrypt):
    n = len(data) // 4
    vals = list(struct.unpack("<%dI" % n, data[: n * 4]))
    seed = 0xEEEEEEEE
    for i in range(n):
        seed = (seed + CRYPT[0x400 + (key & 0xFF)]) & 0xFFFFFFFF
        v = vals[i]
        x = v ^ ((key + seed) & 0xFFFFFFFF)
        plain = x if decrypt else v  # the seed always advances on plaintext
        key = ((((~key) << 0x15) + 0x11111111) | (key >> 0x0B)) & 0xFFFFFFFF
        seed = (plain + seed + (seed << 5) + 3) & 0xFFFFFFFF
        vals[i] = x
    return struct.pack("<%dI" % n, *vals) + data[n * 4:]


def decrypt(data, key):
    return _crypt(data, key, True)


def encrypt(data, key):
    return _crypt(data, key, False)


def _decompress_sector(buf, expected):
    if len(buf) >= expected:
        return buf[:expected]
    mask, body = buf[0], buf[1:]
    if mask & 0x10:
        body = bz2.decompress(body)
    if mask & 0x02:
        body = zlib.decompress(body)
    if mask & ~0x12:
        raise ValueError("unsupported MPQ compression mask 0x%02x" % mask)
    return body


class MPQ:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.raw = f.read()
        self.base = self._find_header()
        (_, hsize, self.archive_size, fmt, shift, hpos, bpos, hcount,
         bcount) = struct.unpack_from("<4sIIHHIIII", self.raw, self.base)
        if fmt != 0:
            raise ValueError("only MPQ format v1 supported (got %d)" % fmt)
        self.sector_size = 512 << shift
        self.sector_shift = shift
        ht = decrypt(self.raw[self.base + hpos: self.base + hpos + hcount * 16],
                     hash_string("(hash table)", 3))
        bt = decrypt(self.raw[self.base + bpos: self.base + bpos + bcount * 16],
                     hash_string("(block table)", 3))
        self.hashes = [list(struct.unpack_from("<IIHHI", ht, i * 16)) for i in range(hcount)]
        self.blocks = [list(struct.unpack_from("<IIII", bt, i * 16)) for i in range(bcount)]

    def _find_header(self):
        off = 0
        while off < len(self.raw):
            if self.raw[off:off + 4] == b"MPQ\x1a":
                return off
            off += 512
        raise ValueError("no MPQ header")

    def _find_hash(self, name):
        n = len(self.hashes)
        start = hash_string(name, 0) % n
        a, b = hash_string(name, 1), hash_string(name, 2)
        for i in range(n):
            e = self.hashes[(start + i) % n]
            if e[4] == HASH_EMPTY:
                return None
            if e[0] == a and e[1] == b and e[4] != HASH_DELETED:
                return (start + i) % n
        return None

    def has(self, name):
        return self._find_hash(name) is not None

    def read(self, name):
        hi = self._find_hash(name)
        if hi is None:
            raise KeyError(name)
        offset, csize, fsize, flags = self.blocks[self.hashes[hi][4]]
        data = self.raw[self.base + offset: self.base + offset + csize]
        key = None
        if flags & MPQ_FILE_ENCRYPTED:
            key = hash_string(name.replace("/", "\\").split("\\")[-1], 3)
            if flags & MPQ_FILE_FIX_KEY:
                key = ((key + offset) ^ fsize) & 0xFFFFFFFF
        if flags & MPQ_FILE_IMPLODE:
            raise ValueError("PKWARE implode not supported (%s)" % name)
        if flags & MPQ_FILE_SINGLE_UNIT:
            if key is not None:
                data = decrypt(data, key)
            return _decompress_sector(data, fsize) if flags & MPQ_FILE_COMPRESS else data[:fsize]
        nsec = (fsize + self.sector_size - 1) // self.sector_size
        if not flags & MPQ_FILE_COMPRESS:
            out = bytearray()
            for i in range(nsec):
                sec = data[i * self.sector_size:(i + 1) * self.sector_size]
                out += decrypt(sec, key + i) if key is not None else sec
            return bytes(out[:fsize])
        ntab = nsec + 1 + (1 if flags & MPQ_FILE_SECTOR_CRC else 0)
        tab = data[:ntab * 4]
        if key is not None:
            tab = decrypt(tab, (key - 1) & 0xFFFFFFFF)
        offs = struct.unpack("<%dI" % ntab, tab)
        out = bytearray()
        for i in range(nsec):
            sec = data[offs[i]:offs[i + 1]]
            if key is not None:
                sec = decrypt(sec, (key + i) & 0xFFFFFFFF)
            expected = min(self.sector_size, fsize - i * self.sector_size)
            out += _decompress_sector(sec, expected)
        return bytes(out)

    def listfile(self):
        if not self.has("(listfile)"):
            return []
        txt = self.read("(listfile)").decode("utf-8", "replace")
        return [l.strip() for l in txt.replace(";", "\n").splitlines() if l.strip()]

    def _pack_file(self, data):
        """Compress into zlib sectors; returns raw block bytes."""
        nsec = max(1, (len(data) + self.sector_size - 1) // self.sector_size)
        secs = []
        for i in range(nsec):
            chunk = data[i * self.sector_size:(i + 1) * self.sector_size]
            comp = b"\x02" + zlib.compress(chunk, 9)
            secs.append(comp if len(comp) < len(chunk) else chunk)
        offs, pos = [], (nsec + 1) * 4
        for s in secs:
            offs.append(pos)
            pos += len(s)
        offs.append(pos)
        return struct.pack("<%dI" % len(offs), *offs) + b"".join(secs)

    def write_patched(self, path, replace=None, delete=()):
        """replace: {name: bytes}. Files not listed are carried over untouched."""
        replace = dict(replace or {})
        hashes = [list(h) for h in self.hashes]
        blocks = [list(b) for b in self.blocks]
        end = max([b[0] + b[1] for b in blocks if b[3] & MPQ_FILE_EXISTS] + [32])
        body = bytearray(self.raw[self.base:self.base + end])

        def drop(name):
            hi = self._find_hash(name)
            if hi is not None:
                hashes[hi][4] = HASH_DELETED
                hashes[hi][0] = hashes[hi][1] = HASH_EMPTY
                hashes[hi][2] = hashes[hi][3] = 0xFFFF

        for name in delete:
            drop(name)
        # (attributes) holds per-block CRCs/timestamps; stale once blocks change.
        drop("(attributes)")

        if replace:
            names = self.listfile()
            for n in replace:
                if n not in names:
                    names.append(n)
            names = [n for n in names if n not in delete and n != "(attributes)"]
            replace["(listfile)"] = ("\r\n".join(names) + "\r\n").encode()

        for name, data in replace.items():
            packed = self._pack_file(data)
            blocks.append([len(body), len(packed), len(data), MPQ_FILE_EXISTS | MPQ_FILE_COMPRESS])
            body += packed
            bi = len(blocks) - 1
            hi = self._find_hash(name)
            if hi is not None:
                hashes[hi][4] = bi
                continue
            n = len(hashes)
            start = hash_string(name, 0) % n
            for i in range(n):
                e = hashes[(start + i) % n]
                if e[4] in (HASH_EMPTY, HASH_DELETED):
                    hashes[(start + i) % n] = [hash_string(name, 1), hash_string(name, 2), 0, 0, bi]
                    break
            else:
                raise ValueError("hash table full")

        hpos = len(body)
        ht = b"".join(struct.pack("<IIHHI", *h) for h in hashes)
        body += encrypt(ht, hash_string("(hash table)", 3))
        bpos = len(body)
        bt = b"".join(struct.pack("<IIII", *b) for b in blocks)
        body += encrypt(bt, hash_string("(block table)", 3))
        struct.pack_into("<4sIIHHIIII", body, 0, b"MPQ\x1a", 32, len(body), 0,
                         self.sector_shift, hpos, bpos, len(hashes), len(blocks))
        with open(path, "wb") as f:
            f.write(self.raw[:self.base])
            f.write(body)


if __name__ == "__main__":
    import sys
    cmd, mpq_path = sys.argv[1], sys.argv[2]
    m = MPQ(mpq_path)
    if cmd == "ls":
        for n in m.listfile():
            print(n, "" if m.has(n) else "(missing)")
    elif cmd == "cat":
        sys.stdout.buffer.write(m.read(sys.argv[3]))
