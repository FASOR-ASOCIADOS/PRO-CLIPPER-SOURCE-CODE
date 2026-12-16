"""Corrige el archivo de cada bloque de escritura comparando sus campos con la
estructura real de los DBF.  Lee inv.json y dbf.json; escribe inv2.json.
"""
import json, re
d=json.load(open('inv.json')); dbf=json.load(open('dbf.json'))
area_conv={v['area']:v['file'] for v in d['openers'].values()}
# estructuras por nombre logico (PRO primero)
def logical(name):
    n=name.split('/')[-1]
    if re.fullmatch(r'MAINSU\d+',n): return 'MAINSU<mes>'
    if re.fullmatch(r'MOVINS\d+',n): return 'MOVINS<mes>'
    return n
struct={}
for k,v in dbf.items():
    if not k.startswith('PRO/'): continue
    struct.setdefault(logical(k), set(f[0] for f in v['fields']))
def candidates(fields):
    fs=set(f for f in fields if not f.startswith('&'))
    if not fs:
        return []
    return sorted(n for n,s in struct.items() if fs<=s)
res=[]
for name,p in d['procs'].items():
    for w in p['writes']:
        fl=w.get('fields') or (w['op'].split(':')[1].split(',') if w['op'].startswith('MASIVO_MODIF:') else None)
        f=w['file'] or ('~'+area_conv.get(w['area'],'?'))
        w['file_final']=f.lstrip('~')
        w['atrib']='seguimiento' if w['file'] else 'area_fija'
        if fl and candidates(fl):
            c=candidates(fl)
            base=f.lstrip('~')
            if base in c or base.startswith('TEMP:') or base == 'MAINSU<mes+1>':
                pass
            elif c:
                prefer=[x for x in c if x in ('MAINSU<mes>','MOVINS<mes>','COSTOS','ORDPRTEM','MOVPRSEM','PAGOSMO','PAGAR','INSPEND','MOVCOS','TAREAS','PAG6030','PAGDEMAS')]
                w['file_final']=(prefer or c)[0] if len(c)==1 or prefer else ' | '.join(c)
                w['atrib']='por_campos ('+', '.join(c[:4])+')'
                res.append((name,w['line'],f,w['file_final'],','.join(fl[:6])))
json.dump(d,open('inv2.json','w'),indent=1,ensure_ascii=False)
for r in res: print(f"{r[0]:9} L{r[1]:<5} {r[2]:14} -> {r[3]:22} {r[4]}")
