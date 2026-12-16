"""Exporta todas las escrituras a CSV.  Lee inv2.json.

Uso: python3 -I exportar.py <salida.csv>
"""
import json, csv, sys
d=json.load(open('inv2.json'))
BUS=set('COSTOS HORDPRTE ORDPRTEM PAG6030 HISPAG63 MOVPRSEM MOVINS<mes> MAINSU<mes> MAINSU<mes+1> MAINSBAK MAEPAR TAREAS MAQUINAS MAEPERPL MAPROV TIPMOVPR PAGOSMO PAGAR PAGAR1 MOVPAG PAGDEMAS INSPEND MOVCOS ORDCOM FACCOSIN MOVIORDE TEMPPART CLIENTE.PRO &WNUEVO WARCH'.split())
rows=[]
for name,p in d['procs'].items():
    for w in p['writes']:
        op=w['op'].split(':')[0]
        if op=='INDEXA': continue
        tgt=w.get('file_final') or w['file']
        if op in ('COPY_TO','SORT_TO','FERASE','FRENAME','COPYFILE','MSAVE','COPY_STRUCT'):
            tgt=w.get('arg')
        if not tgt: continue
        tgt=tgt.strip('"')
        fields=w.get('fields') or (w['op'].split(':')[1].split(',') if ':' in w['op'] else [])
        rows.append({'archivo_prg':p['file'],'procedimiento':name,'linea':w['line'],'operacion':op,'destino':tgt,
                     'origen':(w.get('arg') if op=='APPEND_FROM' else (w.get('file_final') if op in ('COPY_TO','SORT_TO') else (w.get('arg2') or ''))) or '',
                     'campos':','.join(dict.fromkeys(fields)),'condicion':w.get('cond') or '','dbf_negocio':'S' if tgt in BUS else 'N',
                     'atribucion':w.get('atrib','')})
# Correcciones verificadas a mano (el seguimiento lineal no ve la rama real)
MANUAL={('MOVIPRO1',408):'TEMP:BASURA5',('MOVIPRO1',410):'TEMP:BASURA5'}
VARIABLE={'TNOMARC':'VARIOS segun BASE1 (MAINSU, MOVINS, MOVPRSEM, INSPEND, MOVCOS, ORDCOM, ORDPRTEM, MAINSBAK)','WARCH':'CUALQUIER DBF (Browse)'}
for r in rows:
    if r['destino'] in VARIABLE:
        r['destino']=VARIABLE[r['destino']]; r['dbf_negocio']='S'; r['atribucion']='archivo elegido en tiempo de ejecucion'
for r in rows:
    k=(r['procedimiento'],r['linea'])
    if k in MANUAL:
        r['destino']=MANUAL[k]; r['dbf_negocio']='N'; r['atribucion']='revisado a mano'
rows.sort(key=lambda r:(r['archivo_prg'],r['linea']))
with open(sys.argv[1],'w',newline='',encoding='utf-8') as fh:
    wtr=csv.DictWriter(fh, fieldnames=list(rows[0].keys())); wtr.writeheader(); wtr.writerows(rows)
bus=[r for r in rows if r['dbf_negocio']=='S']
print(len(rows),'filas;',len(bus),'a DBF de negocio;',len({r['procedimiento'] for r in bus}),'procedimientos;',len({r['destino'] for r in bus}),'DBF')
