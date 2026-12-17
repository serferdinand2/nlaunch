"""Second half of the Rosetta mode-guard: the 64->32-bit return.
Both normal return paths (syscall_32to64 at +0x191, unix_call_32to64 at +0x27a) jump to RETS:
  r14d = Esp-4; [Esp-4] = Eip; far pointer = (R, SegCs); xchg rsp,r14; ljmpl *(r14)
R (meant to run as 32-bit code):
  31 d2 / 42 85 d2   32-bit: ZF=0 -> jnz OK32 -> ret (pops Eip, esp = Esp)
                     64-bit by mistake: ZF=1 -> push SegCs; push R; lretq  (retry)
Applied on top of patch_guard.py's output."""
import sys, struct
src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, 'rb').read())
def expect(off, hexs):
    b = bytes.fromhex(hexs); assert d[off:off+len(b)] == b, (hex(off), d[off:off+len(b)].hex()); return b
RETS, R = 0x1a60, 0x1aa0
for a in (RETS, R): assert d[a:a+0x40] == b'\0' * 0x40
mov_esp = expect(0x11a6, '458bb5c4000000')        # movl 0xc4(%r13),%r14d
mov_eip = expect(0x1191, '418b95b8000000')        # movl 0xb8(%r13),%edx
st0     = expect(0x1198, '891424')                # movl %edx,(%rsp)
mov_cs  = expect(0x119b, '418b95bc000000')        # movl 0xbc(%r13),%edx
st4     = expect(0x11a2, '89542404')              # movl %edx,4(%rsp)
xchg    = expect(0x11ad, d[0x11ad:0x11b0].hex()); ljmp = expect(0x11b0, '41ff2e')
assert xchg in (bytes.fromhex('4c87f4'), bytes.fromhex('4987e6')), xchg.hex()
expect(0x127a, '418b95b8000000'); expect(0x1299, '41ff2e')   # unix path: same normal return
lea_at = RETS + 7 + 7 + 4 + 4
rets = (mov_esp + mov_eip + bytes.fromhex('418956fc' '4183ee04')
        + b'\x48\x8d\x15' + struct.pack('<i', R - (lea_at + 7))
        + st0 + mov_cs + st4 + xchg + ljmp)
d[RETS:RETS+len(rets)] = rets
r = (bytes.fromhex('31d2' '4285d2') + b'\x0f\x85' + struct.pack('<i', 30 - 11)
     + bytes.fromhex('e800000000' '5a' '83ea10' '41ffb5bc000000' '52' '48cb' 'c3'))
assert len(r) == 31
d[R:R+len(r)] = r
for at in (0x1191, 0x127a):                       # normal return paths -> RETS
    d[at:at+5] = b'\xe9' + struct.pack('<i', RETS - (at + 5))
pe = struct.unpack_from('<I', d, 0x3c)[0]; sh = pe + 24 + struct.unpack_from('<H', d, pe + 20)[0]
assert struct.unpack_from('<I', d, sh + 8)[0] == 0xa40
struct.pack_into('<I', d, sh + 8, 0xac0)
open(dst, 'wb').write(d); print('ok', len(rets), 'byte return stub')
