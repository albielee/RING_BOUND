# Minimal Aseprite (.ase) reader used by build_runner_sprite.py
import struct, zlib, sys
def parse(path):
    d=open(path,'rb').read()
    fsize,magic,frames,w,h,depth=struct.unpack_from('<IHHHHH',d,0)
    print('frames',frames,'size',w,h,'depth',depth)
    off=128; out=[]; palette={}; layers=[]
    for fi in range(frames):
        fbytes,fmagic,oldchunks,dur=struct.unpack_from('<IHHH',d,off)
        newchunks=struct.unpack_from('<I',d,off+12)[0]
        n=newchunks or oldchunks
        p=off+16; cels=[]
        for ci in range(n):
            csize,ctype=struct.unpack_from('<IH',d,p)
            body=d[p+6:p+csize]
            if ctype==0x2004:
                layers.append(body[16:16+struct.unpack_from('<H',body,16)[0]+2])
            if ctype==0x2019:
                newsz,first,last=struct.unpack_from('<III',body,0)
                q=20
                for i in range(first,last+1):
                    flags,r,g,b,a=struct.unpack_from('<HBBBB',body,q); q+=6
                    if flags&1:
                        l=struct.unpack_from('<H',body,q)[0]; q+=2+l
                    palette[i]=(r,g,b,a)
            if ctype==0x2005:
                li,x,y,op,ct=struct.unpack_from('<HhhBH',body,0)
                rest=body[16:]
                if ct in (0,2):
                    cw,ch=struct.unpack_from('<HH',rest,0)
                    px=rest[4:] if ct==0 else zlib.decompress(rest[4:])
                    cels.append((li,x,y,cw,ch,px))
            p+=csize
        out.append((dur,cels))
        off+=fbytes
    return w,h,depth,out,palette,layers
if __name__=='__main__':
    w,h,depth,frames,pal,layers=parse(sys.argv[1])
    print('layers',layers,'pal',len(pal))
    for fi,(dur,cels) in enumerate(frames):
        print('frame',fi,'dur',dur,[(c[0],c[1],c[2],c[3],c[4]) for c in cels])
