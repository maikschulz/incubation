import pefile,os,capstone,sys,struct
root=os.path.expanduser("~/Games/incubation-original/app")
pe=pefile.PE(root+"/Eng3d.dll"); base=pe.OPTIONAL_HEADER.ImageBase
data=open(root+"/Eng3d.dll","rb").read()
md=capstone.Cs(capstone.CS_ARCH_X86,capstone.CS_MODE_32)
def off(va):
    rva=va-base
    for s in pe.sections:
        if s.VirtualAddress<=rva<s.VirtualAddress+max(s.Misc_VirtualSize,s.SizeOfRawData): return s.PointerToRawData+rva-s.VirtualAddress
def dis(va,n=60):
    o=off(va)
    for i in list(md.disasm(data[o:o+n*8],va))[:n]:
        print('  %#x %-6s %s'%(i.address,i.mnemonic,i.op_str))
if __name__=='__main__':
    for a in sys.argv[1:]:
        print(a); dis(int(a,16),40)
