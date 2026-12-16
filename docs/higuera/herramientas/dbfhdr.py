"""Lee la cabecera de cada DBF (nombre, tipo, largo y decimales de los campos).

Uso: python3 -I dbfhdr.py <carpeta_dbf> [<carpeta_dbf> ...] <salida.json>
"""
import struct, sys, json, pathlib
out={}
for d in sys.argv[1:-1]:
    for f in sorted(pathlib.Path(d).glob('*.[Dd][Bb][Ff]')):
        b=f.open('rb').read(32*300)
        if len(b)<32: continue
        nrec=struct.unpack('<I',b[4:8])[0]; hlen=struct.unpack('<H',b[8:10])[0]
        fields=[]; pos=32
        while pos+32<=min(hlen,len(b)) and b[pos]!=0x0D:
            name=b[pos:pos+11].split(b'\0')[0].decode('latin-1')
            fields.append([name,chr(b[pos+11]),b[pos+16],b[pos+17]]); pos+=32
        out[pathlib.Path(d).parent.name+'/'+f.stem.upper()]={'n':nrec,'fields':fields}
json.dump(out,open(sys.argv[-1],'w'),indent=0)
print(len(out),'DBF')
