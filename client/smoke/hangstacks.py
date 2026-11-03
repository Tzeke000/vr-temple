"""hangstacks.py DUMP [EXE] [--all] — every thread's native stack in a (hung) Windows client's minidump, Godot frames NAMED.
(client-watchdog-1102) The official Godot export template has no symbols, so frames in VRIris.exe are named by the strings
their function references: ERR_* macros carry __FUNCTION__ and the source file (e.g. "is_valid | scene_shader_forward_
mobile.cpp"). Unwinding is real x64 .pdata/UNWIND_INFO from the module images in the dump (a full-memory dump: dump.ps1).
System DLL frames are named from their export tables (nearest export — approximate, but ntdll!RtlEnterCriticalSection /
ZwWaitFor… are exact enough to see WHO waits on WHAT). Needs: pip install minidump capstone (tools_venv).
  python -I hangstacks.py hang.dmp build/VRIris.exe     → a summary of blocked threads + their stacks
11-02 the tower's hang read: main + 3 workers in RtlEnterCriticalSection under SceneShaderForwardMobile::ShaderData::
is_valid, the 4th holding it inside ShaderRD::version_is_valid → WorkerThreadPool::wait_for_group_task_completion."""
import sys, struct, bisect, re
from minidump.minidumpfile import MinidumpFile

class Namer:
    """name stripped functions of a PE file by the strings they reference (lea reg, [rip+X] → a C string)"""
    def __init__(self, path):
        from capstone import Cs, CS_ARCH_X86, CS_MODE_64
        self.d = d = open(path, 'rb').read()
        pe = struct.unpack_from('<I', d, 0x3c)[0]; n = struct.unpack_from('<H', d, pe + 6)[0]; opt = struct.unpack_from('<H', d, pe + 20)[0]
        self.secs = []; o = pe + 24 + opt
        for i in range(n):
            vs, va, rs, ra = struct.unpack_from('<IIII', d, o + 8); self.secs.append((va, vs, ra, rs, d[o:o + 8].rstrip(b'\0'))); o += 40
        pd = [s for s in self.secs if s[4] == b'.pdata'][0]
        self.rf = sorted(struct.unpack_from('<III', d, pd[2] + k) for k in range(0, pd[1] - 11, 12)); self.rfs = [r[0] for r in self.rf]
        self.md = Cs(CS_ARCH_X86, CS_MODE_64); self.cache = {}
    def off(self, rva):
        for va, vs, ra, rs, nm in self.secs:
            if va <= rva < va + max(vs, rs): return ra + rva - va
    def name(self, rva):
        k = bisect.bisect_right(self.rfs, rva) - 1
        if k < 0: return ''
        beg, end, _ = self.rf[k]
        if beg in self.cache: return self.cache[beg]
        out = []
        fo = self.off(beg)
        for ins in self.md.disasm(self.d[fo:fo + (end - beg)], beg):
            m = re.search(r'\[rip ([+-]) 0x([0-9a-f]+)\]', ins.op_str)
            if not (m and ins.mnemonic == 'lea'): continue
            t = self.off(ins.address + ins.size + int(m.group(2), 16) * (1 if m.group(1) == '+' else -1))
            if t is None: continue
            s = self.d[t:t + 160].split(b'\0')[0]
            if len(s) >= 4 and all(32 <= c < 127 for c in s): out.append(s.decode())
        fn = sorted(set(x for x in out if re.fullmatch(r'_?[a-z][a-z0-9_]{5,}', x) and not x.startswith('p_')))
        files = sorted(set(x.split('/')[-1] for x in out if x.endswith(('.cpp', '.h')) and 'templates/' not in x))
        msg = [x for x in out if x.startswith(('Parameter', 'Condition', 'WorkerThread', 'Loading resource', 'Completed load'))]
        txt = ' | '.join(p for p in [','.join(fn[:3]), ','.join(files[:2]), (msg[0][:60] if msg else '')] if p)
        self.cache[beg] = txt; return txt

REG = ['rax', 'rcx', 'rdx', 'rbx', 'rsp', 'rbp', 'rsi', 'rdi'] + ['r%d' % i for i in range(8, 16)]
SLOTS = {0: 1, 2: 1, 3: 1, 4: 2, 5: 3, 6: 2, 8: 2, 9: 3, 10: 1}

def main(path, exe, show_all):
    mf = MinidumpFile.parse(path); rd = mf.get_reader(); f = open(path, 'rb')
    namer = Namer(exe) if exe else None
    def mem(a, n):
        try: return rd.read(a, n)
        except Exception: return None
    def q(a):
        b = mem(a, 8); return struct.unpack('<Q', b)[0] if b and len(b) == 8 else None
    names = {}                                   # ThreadNamesStream (24): Godot names its pool threads "WorkerThread N"
    f.seek(8); nstreams, dirrva = struct.unpack('<II', f.read(8)); f.seek(dirrva); d = f.read(12 * nstreams)
    for i in range(nstreams):
        typ, sz, rva = struct.unpack_from('<III', d, i * 12)
        if typ != 24: continue
        f.seek(rva); n = struct.unpack('<I', f.read(4))[0]
        for j in range(n):
            tid, nrva = struct.unpack('<IQ', f.read(12)); pos = f.tell()
            f.seek(nrva); ln = struct.unpack('<I', f.read(4))[0]; names[tid] = f.read(ln).decode('utf-16le', 'replace'); f.seek(pos)
    mods = sorted((m.baseaddress, m.baseaddress + m.size, m.name.split('\\')[-1]) for m in mf.modules.modules)
    starts = [m[0] for m in mods]; cache = {}
    def find(a):
        i = bisect.bisect_right(starts, a) - 1
        return i if i >= 0 and a < mods[i][1] else None
    def modinfo(i):
        if i in cache: return cache[i]
        base = mods[i][0]; pe = struct.unpack('<I', mem(base + 0x3c, 4))[0]; opt = base + pe + 24
        dd = lambda k: struct.unpack('<II', mem(opt + 112 + k * 8, 8))
        (exp_rva, _), (pd_rva, pd_sz) = dd(0), dd(3)
        rf = []
        b = mem(base + pd_rva, pd_sz) if pd_rva else b''
        for k in range(0, len(b or b'') - 11, 12): rf.append(struct.unpack_from('<III', b, k))
        rf.sort(); ex = []
        e = mem(base + exp_rva, 40) if exp_rva else None
        if e:
            nfun, nnam, afun, anam, aord = struct.unpack_from('<IIIII', e, 20)
            fa = mem(base + afun, 4 * nfun) or b''; na = mem(base + anam, 4 * nnam) or b''; oa = mem(base + aord, 2 * nnam) or b''
            for k in range(min(nnam, len(na) // 4, len(oa) // 2)):
                o = struct.unpack_from('<H', oa, 2 * k)[0]
                if o * 4 + 4 > len(fa): continue
                s = mem(base + struct.unpack_from('<I', na, 4 * k)[0], 120) or b''
                ex.append((struct.unpack_from('<I', fa, 4 * o)[0], s.split(b'\0')[0].decode('ascii', 'replace')))
        ex.sort(); cache[i] = (rf, [r[0] for r in rf], ex, [x[0] for x in ex]); return cache[i]
    def sym(a):
        i = find(a)
        if i is None: return '0x%x ?' % a
        base, _, mname = mods[i]; rf, rfs, ex, exs = modinfo(i); r = a - base
        if namer and mname.lower().endswith('.exe'):
            return '%s+0x%x  %s' % (mname, r, namer.name(r))
        j = bisect.bisect_right(exs, r) - 1
        return '%s!%s+0x%x' % (mname, ex[j][1], r - ex[j][0]) if j >= 0 and r - ex[j][0] < 0x4000 else '%s+0x%x' % (mname, r)
    def unwind(regs):
        i = find(regs['rip'])
        if i is None: return False
        base = mods[i][0]; rf, rfs, _, _ = modinfo(i); r = regs['rip'] - base
        k = bisect.bisect_right(rfs, r) - 1
        if not (k >= 0 and rf[k][0] <= r < rf[k][1]):           # a leaf: the return address is on top
            regs['rip'] = q(regs['rsp']); regs['rsp'] += 8; return bool(regs['rip'])
        func = rf[k]; first = True
        while True:
            ui = mem(base + func[2], 4)
            if not ui: return False
            flags, cnt, freg, foff = ui[0] >> 3, ui[2], ui[3] & 15, (ui[3] >> 4) * 16
            codes = mem(base + func[2] + 4, cnt * 2 + 16) or b''
            off = r - func[0] if first else 1 << 30
            if first and freg and not any(codes[2 * j + 1] & 15 == 3 and codes[2 * j] > off for j in range(cnt)):
                regs['rsp'] = regs[REG[freg]] - foff            # the frame register is set up: the fixed frame hangs off it
            j = 0
            while j < cnt:
                co, op = codes[2 * j], codes[2 * j + 1]; uop, info = op & 15, op >> 4
                n = (2 if info == 0 else 3) if uop == 1 else SLOTS.get(uop, 1)
                if co <= off:
                    if uop == 0: regs[REG[info]] = q(regs['rsp']); regs['rsp'] += 8
                    elif uop == 1: regs['rsp'] += struct.unpack_from('<H', codes, 2 * j + 2)[0] * 8 if info == 0 else struct.unpack_from('<I', codes, 2 * j + 2)[0]
                    elif uop == 2: regs['rsp'] += info * 8 + 8
                    elif uop == 4: regs[REG[info]] = q(regs['rsp'] + struct.unpack_from('<H', codes, 2 * j + 2)[0] * 8)
                    elif uop == 5: regs[REG[info]] = q(regs['rsp'] + struct.unpack_from('<I', codes, 2 * j + 2)[0])
                    elif uop == 10:                               # an interrupt/exception frame
                        sp = regs['rsp'] + (8 if info else 0); regs['rip'] = q(sp); regs['rsp'] = q(sp + 24); return True
                j += n
            if flags & 4: func = struct.unpack_from('<III', codes, ((cnt + 1) & ~1) * 2); first = False; continue
            break
        regs['rip'] = q(regs['rsp']); regs['rsp'] += 8
        return bool(regs['rip']) and regs['rip'] > 0x10000
    threads = []
    for t in mf.threads.threads:
        f.seek(t.ThreadContext.Rva); ctx = f.read(t.ThreadContext.DataSize)
        regs = {n: struct.unpack_from('<Q', ctx, 0x78 + 8 * i)[0] for i, n in enumerate(REG)}
        regs['rip'] = struct.unpack_from('<Q', ctx, 0xF8)[0]
        fr = []
        for _ in range(64):
            fr.append(sym(regs['rip']))
            try:
                if not unwind(regs): break
            except Exception as e:
                fr.append('(unwind stopped: %s)' % e); break
        threads.append((t.ThreadId, names.get(t.ThreadId, ''), fr))
    def lockwait(fr): return any('EnterCriticalSection' in x or 'AcquireSRWLock' in x for x in fr[:8])
    def cvwait(fr): return any('SleepConditionVariable' in x or 'wait_for_group_task' in x for x in fr[:8])
    ours = [(tid, nm, fr) for tid, nm, fr in threads if any('VRIris.exe' in x for x in fr)]
    print('%d threads, %d in VRIris code; blocked on a lock: %s; waiting on a condition/task: %s' % (len(threads), len(ours),
          ', '.join('%d "%s"' % (t, n) for t, n, fr in ours if lockwait(fr)) or '-',
          ', '.join('%d "%s"' % (t, n) for t, n, fr in ours if cvwait(fr)) or '-'))
    for tid, nm, fr in (threads if show_all else ours):
        print('=== thread %d "%s"%s' % (tid, nm, ' [LOCK WAIT]' if lockwait(fr) else ' [CV/TASK WAIT]' if cvwait(fr) else ''))
        for i, x in enumerate(fr[:64 if show_all else 24]): print('  #%02d %s' % (i, x))

if __name__ == '__main__':
    a = [x for x in sys.argv[1:] if not x.startswith('--')]
    main(a[0], a[1] if len(a) > 1 else None, '--all' in sys.argv)
