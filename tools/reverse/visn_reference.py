"""Reference decoder for the VISN texture format, written from the disassembly of Eng3d.dll.

A straightforward Python translation, kept as the readable specification that the Swift decoder
(`VISNDecoder`) was ported from. `compare_visn.py` checks it against the DLL itself."""
import struct
ZIG_RANK=[0,1,5,6,14,15,27,28,2,4,7,13,16,26,29,42,3,8,12,17,25,30,41,43,9,11,18,24,31,40,44,53,10,19,23,32,39,45,52,54,20,22,33,38,46,51,55,60,21,34,37,47,50,56,59,61,35,36,48,49,57,58,62,63]
NAT_OF_RANK=[0]*64
for nat,rank in enumerate(ZIG_RANK): NAT_OF_RANK[rank]=nat
BASE_LUMA=[16,11,10,16,24,40,51,61,12,12,14,19,26,58,60,55,14,13,16,24,40,57,69,56,14,17,22,29,51,87,80,62,18,22,37,56,68,109,103,77,24,35,55,64,81,104,113,92,49,64,78,87,103,121,120,101,72,92,95,98,112,100,103,99]
BASE_CHROMA=[17,18,24,47,99,99,99,99,18,21,26,66,99,99,99,99,24,26,56,99,99,99,99,99,47,66,99,99,99,99,99,99]+[99]*32
AAN=[16384,22725,21407,19266,16384,12873,8867,4520,22725,31521,29692,26722,22725,17855,12299,6270,21407,29692,27969,25172,21407,16819,11585,5906,19266,26722,25172,22654,19266,15137,10426,5315,16384,22725,21407,19266,16384,12873,8867,4520,12873,17855,16819,15137,12873,10114,6967,3552,8867,12299,11585,10426,8867,6967,4799,2446,4520,6270,5906,5315,4520,3552,2446,124]
STATIC_LENGTHS=[2,2,3,4,8,8,9,9,8,8,8,8,8,5,4,3,4]
COEFF=(1.402,-0.34414,-0.71414,1.772)

class Bits:
    def __init__(s,data,start): s.d=data; s.p=start*8
    def word(s,i):
        o=i*2; return s.d[o]|(s.d[o+1]<<8) if o+1<len(s.d) else 0
    def peek(s,n):
        # bits are read MSB first from consecutive little-endian 16-bit words, beginning at the stream start
        base=(s.p>>4); off=s.p&15
        v=(s.word(base)<<32)|(s.word(base+1)<<16)|s.word(base+2)
        return (v>>(48-off-n))&((1<<n)-1)
    def skip(s,n): s.p+=n
    def read(s,n):
        v=s.peek(n); s.p+=n; return v
    def read_signed(s,n):
        v=s.read(n); return v-(1<<n) if v>>(n-1) else v

def canonical(lengths):
    count=[0]*16
    for l in lengths:
        if l: count[l]+=1
    nxt=[0]*17; code=0
    for l in range(1,16): code=(code+count[l-1])<<1; nxt[l]=code
    table={}
    for sym,l in enumerate(lengths):
        if l: table[(l,nxt[l])]=sym; nxt[l]+=1
    return table
def decode_symbol(r,table):
    code=0
    for l in range(1,16):
        code=(code<<1)|r.read(1)
        if (l,code) in table: return table[(l,code)]
    raise ValueError('bad Huffman code')

def read_table(r,static):
    v=r.read(12); remaining=v&0xff or 256; lengths=[]; prev=0
    while remaining:
        sym=decode_symbol(r,static)
        if sym<16: prev=(prev+sym)&15; lengths.append(prev); remaining-=1
        else:
            n=r.read(5); lengths+= [0]*n; remaining=(remaining-n)&0xff
    return lengths,v

def quant(base,quality):
    scale=5000//max(quality,1) if quality<=50 else (100-quality)*2
    out=[0]*64
    for k in range(64):
        f=(base[k]*scale+50)//100; f=max(1,min(255,f)); out[ZIG_RANK[k]]=f*AAN[k]
    return out

def idct(b):
    ws=[0]*64
    def one(i0,i1,i2,i3,i4,i5,i6,i7):
        t10=i0+i4; t11=i0-i4; t13=i2+i6; t12=(((i2-i6)*362)>>8)-t13
        t0=t10+t13; t3=t10-t13; t1=t11+t12; t2=t11-t12
        z13=i5+i3; z10=i5-i3; z11=i1+i7; z12=i1-i7
        t7=z11+z13; t11b=((z11-z13)*362)>>8; z5=((z10+z12)*473)>>8
        t10b=((z12*277)>>8)-z5; t12b=((z10*-669)>>8)+z5
        t6=t12b-t7; t5=t11b-t6; t4=t10b+t5
        return (t0+t7,t1+t6,t2+t5,t3-t4,t3+t4,t2-t5,t1-t6,t0-t7)
    for c in range(8):
        o=one(*(b[c+8*r] for r in range(8)))
        for r in range(8): ws[c+8*r]=o[r]
    out=[0]*64
    for r in range(8):
        o=one(*ws[r*8:r*8+8])
        for c in range(8): out[r*8+c]=o[c]>>3
    return out

def round_half_even(x): return round(x)
def tables():
    cr_r=[round_half_even(COEFF[0]*(v-128)) for v in range(257)]
    cb_g=[round_half_even(COEFF[1]*(v-128)) for v in range(257)]
    cr_g=[round_half_even(COEFF[2]*(v-128)) for v in range(257)]
    cb_b=[round_half_even(COEFF[3]*(v-128)) for v in range(257)]
    return cr_r,cb_g,cr_g,cb_b
def clampbyte(i): return 0 if i<0 else 255 if i>255 else i

def decode(data):
    assert data[:4]==b'VISN'
    w,h=struct.unpack_from('<HH',data,4); quality=data[8]; mode=data[9]
    assert mode==2
    r=Bits(data,10)
    static=canonical(STATIC_LENGTHS)
    len1,_=read_table(r,static); len2,_=read_table(r,static)
    chroma_tab=canonical(len1); luma_tab=canonical(len2)
    qy=quant(BASE_LUMA,quality); qc=quant(BASE_CHROMA,quality)
    def block(table,q):
        n=r.read(6); dc=r.read(12)-0x800
        coef=[0]*64; coef[0]=dc
        for k in range(1,n+1):
            sym=decode_symbol(r,table)
            if sym<=0x74:
                v=sym-0x3a
                if v: v=(v*q[k])>>14
            else:
                nb=sym-0x74; v=(r.read_signed(nb)*q[k])>>14
            coef[NAT_OF_RANK[k]]=v
        return idct(coef)
    cr_r,cb_g,cr_g,cb_b=tables()
    out=[0]*(w*h)
    for my in range(h//8):
        for mx in range(w//8):
            cb=block(chroma_tab,qc); cr=block(chroma_tab,qc); Y=block(luma_tab,qy)
            for i in range(64):
                cbv=min(max(cb[i],0),256); crv=min(max(cr[i],0),256); y=min(max(Y[i],0),256)
                R=(clampbyte(y+cr_r[crv])*31)//255; G=(clampbyte(y+cb_g[cbv]+cr_g[crv])*63)//255; B=(clampbyte(y+cb_b[cbv])*31)//255
                out[(my*8+i//8)*w+mx*8+i%8]=(R<<11)|(G<<5)|B
    return w,h,out
