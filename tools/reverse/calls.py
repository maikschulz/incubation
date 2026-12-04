"""Lists the calls of a function range with their pushed arguments (cdecl), tracking a few register loads.

    .venv/bin/python calls.py <start> <end>
"""
import sys
sys.argv_backup = sys.argv[:]
sys.argv = ['x', 'none']
import exe, capstone
sys.argv = sys.argv_backup
md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)
KNOWN = {0x4638e0: 'rand', 0x4ae7b6: 'ftol', 0x453e00: 'assert'}

def run(lo, hi):
    code = exe.read(lo, hi - lo)
    regs = {}
    pushes = []
    last = None
    for i in md.disasm(code, lo):
        m, o = i.mnemonic, i.op_str
        if m == 'push':
            pushes.append(regs.get(o, o))
        elif m == 'mov' and ',' in o:
            d, s = [t.strip() for t in o.split(',', 1)]
            if d in ('eax', 'ecx', 'edx', 'ebx', 'esi', 'edi', 'ebp'): regs[d] = s if not s.startswith('dword ptr [0x') else s
        elif m == 'lea':
            d, s = [t.strip() for t in o.split(',', 1)]
            regs[d] = s
        elif m == 'xor' and o.split(',')[0] == o.split(',')[1].strip():
            regs[o.split(',')[0]] = '0'
        elif m == 'call':
            t = o
            try: target = int(o, 16)
            except: target = None
            name = KNOWN.get(target, o)
            if target == 0x4638e0:
                a, b = (pushes.pop() if pushes else '?'), (pushes.pop() if pushes else '?')
                regs['eax'] = 'rand(%s,%s)' % (a, b)  # args pushed right to left: first pop is arg1
            elif target == 0x4ae7b6:
                pass
            elif target == 0x453e00:
                pushes = []
            else:
                print('%#x call %s(%s)' % (i.address, name, ', '.join(reversed(pushes))))
                pushes = []
                regs['eax'] = 'ret(%s)' % name
        elif m in ('jmp', 'je', 'jne', 'ja', 'jb', 'jae', 'jbe', 'jl', 'jg', 'jle', 'jge', 'ret'):
            if m in ('ret', 'jmp'): pushes = []
            print('%#x   %s %s' % (i.address, m, o))
        elif m == 'add' and o.startswith('esp'):
            pass
if __name__ == '__main__':
    run(int(sys.argv[1], 16), int(sys.argv[2], 16))
