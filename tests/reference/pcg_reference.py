M = (1 << 64) - 1
def s64(v):
    v &= M
    return v - (1 << 64) if v >= (1 << 63) else v
def mix64(v):
    z = (v + 0x9E3779B97F4A7C15) & M
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
    return z ^ (z >> 31)
def fnv1a64(b):
    h = 0xcbf29ce484222325
    for x in b:
        h = ((h ^ x) * 0x100000001b3) & M
    return h
# splitmix64 sequence from state 0
st = 0
outs = []
for i in range(3):
    outs.append(mix64(st))
    st = (st + 0x9E3779B97F4A7C15) & M
print("splitmix64 seq from 0:", [hex(o) for o in outs])
print("mix64(0)=", s64(mix64(0)), hex(mix64(0)))
print("mix64(1)=", s64(mix64(1)))
print("mix64(-1)=", s64(mix64((-1) & M)))
print("mix64(123456789)=", s64(mix64(123456789)))
print("fnv1a64('a')=", hex(fnv1a64(b"a")), s64(fnv1a64(b"a")))
print("fnv1a64('')=", s64(fnv1a64(b"")))
print("fnv1a64('weather')=", s64(fnv1a64(b"weather")))
def hash_u32(a, b=0, c=0):
    h = mix64(a & M)
    h = mix64((h ^ (b & M)) & M)
    h = mix64((h ^ (c & M)) & M)
    return (h >> 16) & 0xFFFFFFFF
print("hash_u32(1,2,3)=", hash_u32(1,2,3))
print("hash_u32(0)=", hash_u32(0))
print("hash_u32(-5, 7)=", hash_u32(-5, 7))
# pcg32 reference implementation
def pcg_seed(initstate, initseq):
    st = 0
    inc = ((initseq << 1) | 1) & M
    def step(st):
        return (st * 6364136223846793005 + inc) & M
    st = step(st)
    st = (st + initstate) & M
    st = step(st)
    return st, inc
def pcg_next(st, inc):
    old = st
    st = (old * 6364136223846793005 + inc) & M
    xs = (((old >> 18) ^ old) >> 27) & 0xFFFFFFFF
    rot = old >> 59
    return st, ((xs >> rot) | (xs << ((-rot) & 31))) & 0xFFFFFFFF
st, inc = pcg_seed(42, 54)
o = []
for i in range(6):
    st, v = pcg_next(st, inc); o.append(hex(v))
print("pcg(42,54):", o)
st, inc = pcg_seed(42, 1442695040888963407)
o = []
for i in range(4):
    st, v = pcg_next(st, inc); o.append(hex(v))
print("pcg(42,default):", o)
# negative seed / stream
st, inc = pcg_seed((-7) & M, (-123) & M)
o = []
for i in range(3):
    st, v = pcg_next(st, inc); o.append(v)
print("pcg(-7,-123):", o)
