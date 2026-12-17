"""Wine 11.0 x86_64 wow64cpu.dll: Rosetta mode-guard for 32->64-bit transitions.
Under Rosetta on Apple silicon, after 32-bit code rewrites already-executed code (any JIT, e.g.
Wine Mono), the next far jump into 64-bit code can run its target in 32-bit mode (crash in
syscall_32to64 at +0x29, Wine bug 58197). Each thunk target is redirected to a guard stub:
  31 d2        xor edx,edx                     (edx is dead here; Wine overwrites it next)
  42 85 d2     64-bit: test edx,edx  -> ZF=1  | 32-bit: inc edx; test edx,edx -> ZF=0
  0f 85 05..   jnz L32
  e9 rel32     jmp <real target>              (correct 64-bit path)
 L32: e8 00000000 / 5a / 83 ea 15   edx = address of this stub (position independent)
      6a 2b / 52 / cb               push cs64; push edx; lret  -> retry the switch
"""
import sys, struct
src, dst = sys.argv[1], sys.argv[2]
d = bytearray(open(src, 'rb').read())
def patch(off, old, new):
    old = bytes.fromhex(old); new = bytes.fromhex(new) if isinstance(new, str) else new
    assert d[off:off+len(old)] == old, (hex(off), d[off:off+len(old)].hex()); assert len(old) == len(new)
    d[off:off+len(new)] = new
def guard(at, target):
    jmp = struct.pack('<i', target - (at + 16))
    code = bytes.fromhex('31d2' '4285d2' '0f8505000000') + b'\xe9' + jmp + bytes.fromhex('e800000000' '5a' '83ea15' '6a2b' '52' 'cb')
    assert len(code) == 29
    assert d[at:at+0x30] == b'\0' * 0x30, 'guard area not free'
    d[at:at+len(code)] = code
G1, G2 = 0x19e0, 0x1a20
guard(G1, 0x1110)   # syscall_32to64
guard(G2, 0x1214)   # unix_call_32to64
# thunk targets in BTCpuProcessInit: lea rbx,[syscall_32to64] / lea rcx,[unix_call_32to64]
patch(0x13ef, '488d1d1afdffff', b'\x48\x8d\x1d' + struct.pack('<i', G1 - 0x13f6))
patch(0x1525, '488d0de8fcffff', b'\x48\x8d\x0d' + struct.pack('<i', G2 - 0x152c))
# grow .text VirtualSize to cover the guards
pe = struct.unpack_from('<I', d, 0x3c)[0]; sh = pe + 24 + struct.unpack_from('<H', d, pe + 20)[0]
assert d[sh:sh+5] == b'.text'
vsize, raw = struct.unpack_from('<I', d, sh + 8)[0], struct.unpack_from('<I', d, sh + 16)[0]
assert vsize == 0x9d0 and raw >= 0xa40, (hex(vsize), hex(raw))
struct.pack_into('<I', d, sh + 8, 0xa40)
open(dst, 'wb').write(d); print('ok: .text raw size', hex(raw))
