"""Byte-oriented SHA-256 following FIPS 180-4 sections 5.1.1 and 6.2."""

import argparse
import hashlib
import struct


MASK = 0xFFFFFFFF
INITIAL = (
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
)
K = (
    0x428A2F98, 0x71374491, 0xB5C0FBCF, 0xE9B5DBA5,
    0x3956C25B, 0x59F111F1, 0x923F82A4, 0xAB1C5ED5,
    0xD807AA98, 0x12835B01, 0x243185BE, 0x550C7DC3,
    0x72BE5D74, 0x80DEB1FE, 0x9BDC06A7, 0xC19BF174,
    0xE49B69C1, 0xEFBE4786, 0x0FC19DC6, 0x240CA1CC,
    0x2DE92C6F, 0x4A7484AA, 0x5CB0A9DC, 0x76F988DA,
    0x983E5152, 0xA831C66D, 0xB00327C8, 0xBF597FC7,
    0xC6E00BF3, 0xD5A79147, 0x06CA6351, 0x14292967,
    0x27B70A85, 0x2E1B2138, 0x4D2C6DFC, 0x53380D13,
    0x650A7354, 0x766A0ABB, 0x81C2C92E, 0x92722C85,
    0xA2BFE8A1, 0xA81A664B, 0xC24B8B70, 0xC76C51A3,
    0xD192E819, 0xD6990624, 0xF40E3585, 0x106AA070,
    0x19A4C116, 0x1E376C08, 0x2748774C, 0x34B0BCB5,
    0x391C0CB3, 0x4ED8AA4A, 0x5B9CCA4F, 0x682E6FF3,
    0x748F82EE, 0x78A5636F, 0x84C87814, 0x8CC70208,
    0x90BEFFFA, 0xA4506CEB, 0xBEF9A3F7, 0xC67178F2,
)


def rotate_right(word, amount):
    return ((word >> amount) | (word << (32 - amount))) & MASK


def pad(message):
    bit_length = len(message) * 8
    zeros = (55 - len(message)) % 64
    return message + b"\x80" + bytes(zeros) + bit_length.to_bytes(8, "big")


def expand_schedule(block):
    words = list(struct.unpack(">16I", block))
    for t in range(16, 64):
        x, y = words[t - 15], words[t - 2]
        sigma0 = rotate_right(x, 7) ^ rotate_right(x, 18) ^ (x >> 3)
        sigma1 = rotate_right(y, 17) ^ rotate_right(y, 19) ^ (y >> 10)
        words.append((sigma1 + words[t - 7] + sigma0 + words[t - 16]) & MASK)
    return words


def compress(state, block):
    a, b, c, d, e, f, g, h = state
    for constant, word in zip(K, expand_schedule(block)):
        sum1 = rotate_right(e, 6) ^ rotate_right(e, 11) ^ rotate_right(e, 25)
        choose = (e & f) ^ (~e & g)
        t1 = (h + sum1 + choose + constant + word) & MASK
        sum0 = rotate_right(a, 2) ^ rotate_right(a, 13) ^ rotate_right(a, 22)
        majority = (a & b) ^ (a & c) ^ (b & c)
        t2 = (sum0 + majority) & MASK
        h, g, f, e = g, f, e, (d + t1) & MASK
        d, c, b, a = c, b, a, (t1 + t2) & MASK
    final = (a, b, c, d, e, f, g, h)
    return tuple((old + new) & MASK for old, new in zip(state, final))


def sha256_digest(message):
    state = INITIAL
    padded = pad(message)
    for offset in range(0, len(padded), 64):
        state = compress(state, padded[offset:offset + 64])
    return struct.pack(">8I", *state)


def test_messages():
    """Common test inputs for the reference and for the physical board."""
    yield "empty", b""
    yield "abc", b"abc"
    yield "NIST 56-byte example", b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
    yield "all byte values", bytes(range(256))
    for length in (1, 54, 55, 56, 57, 63, 64, 65, 119, 120, 127, 128, 129, 1024, 65535):
        yield f"pattern {length}", bytes((37 * i + 11) & 255 for i in range(length))
    yield "abc after long frame", b"abc"
    yield "empty after abc", b""


def self_test():
    count = 0
    for label, message in test_messages():
        actual = sha256_digest(message).hex()
        expected = hashlib.sha256(message).hexdigest()
        if actual != expected:
            raise RuntimeError(f"{label}: expected {expected}, got {actual}")
        count += 1
    print(f"PASS: reference SHA-256 matches hashlib on {count} test messages.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--self-test", action="store_true", help="compare against hashlib (default)")
    action.add_argument("--text", help="print the SHA-256 of UTF-8 text")
    args = parser.parse_args()
    if args.text is None:
        self_test()
    else:
        print(sha256_digest(args.text.encode("utf-8")).hex())
