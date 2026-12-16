"""Escrituras de cada opcion de menu (cierre transitivo de llamadas).
Lee inv2.json; escribe menu.json y un resumen por pantalla.
"""
import json, collections, sys
d=json.load(open('inv2.json'))
P=d['procs']; OP=d['openers']
area_conv={v['area']:v['file'] for v in OP.values()}
MENU = {
 'PROG1':{'1':('Maestro de producto terminado',['MANPRTE']),'2':('Maestro de insumos',['MANINS']),'3':('Insumos por producto',['MANINSPR']),
          '4':('Proveedores',['MANPROV']),'5':('Tareas',['MANTAR']),'6':('Maestro de maquinas',['MANMAQ']),'7':('Variables y porcentajes',['PROG1*7']),
          '8':('Personal de planta',['MANPERPL']),'9':('Browse de archivos',['PROG1*9']),'Z':('Cambio de codigos de insumos',['CAMCOD'])},
 'PROG2':{'1':('Grabacion ordenes de compra',['GRAORD']),'2':('Impresion OC',['IOCC']),'3':('Grabacion de entradas (OC)',['GRAENTOC']),'4':('Modificacion OC',['MODORDCO']),
          '5':('Borrado OC',['BORORDCO']),'6':('Cambiar consecutivo OC',['CAMCONOC']),'7':('Listados OC',['LISORDCO'])},
 'PROG3':{'1':('Elaboracion OP de linea',['ELAORDPR']),'2':('Elaboracion OP especiales',['ELAORDPE']),'3':('Impresion OP de linea',['IMPORDPR']),
          '4':('Impresion OP especiales',['IMPORDPE']),'5':('Hoja de empaque',['IMPHOJEM','IMPHOJE1']),'6':('Resumen de materia prima',['RESMATPR']),
          '7':('Cambiar consecutivos OP',['PROG3*7']),'8':('Productos en fabricacion',['CONPROD']),'9':('Manejo directo archivo OP',['MANDIROP']),
          '0':('Anulacion de OP',['ANUORDPR']),'Z':('Ubicacion de las OP',['UBIORD'])},
 'PROG4':{'1':('Variacion % de utilidad',['MODPRTE']),'2':('Costos y utilidad PT',['LISCOSIN']),'3':('Costos reales de produccion',['LISCOSRE']),
          '4':('Actualizar cuadro de costos',['ACTCUACO']),'5':('Actualizar movs. MP y MO',['ACTMPMO']),'6':('Listado movs. costos MP',['LICOMP']),
          '7':('Listado movs. costos MO',['LICOMO1','LICOMO2']),'8':('Baja movs. costos MP (MOVCOS)',['DBMP']),'9':('Baja movs. MO (MOVPAG)',['DBMO']),
          '0':('Baja OP en costos y PAG6030',['DBOP']),'X':('Baja entradas PT (MOVIORDE)',['DBMOOP']),'Y':('Baja pagos historicos (HISPAG63)',['DBP63']),
          'Z':('Costos indirectos',['MANCOSIN'])},
 'PROG5':{'1':('Generar pagos de tareas (diario)',['PROG5*1']),'2':('Comparativo tiempos STD vs real',['CONSTIEC']),'3':('Modificacion de datos (mensual)',['MODPAGTA']),
          '4':('Listado por operario',['LISOPEAC']),'5':('Listado general revision',['LISOPERE']),'6':('Cierre de mes',['CIEMESTA']),
          '7':('Archivo de control de pagos',['MANCON']),'8':('Consulta pagos',['CONSUPAG'])},
 'PROG6':{'1':('Grabacion de movimientos de insumos',['PROG6*1']),'2':('Modificacion de movimientos',['MODMOVPR']),'3':('Borrado de movimientos',['BORMOVPR']),
          '4':('Visualizacion',['VISMOVPR']),'5':('Listados',['LISMOVPR'])},
 'PROG7':{'1':('Batch',['PROG71']),'2':('Auditorias',['PROG72'])},
 'PROG8':{'-':('Reconstruccion de indices',['PROG8'])},
 'PROG9':{'-':('Abrir mes / trasladar saldos',['PROG9'])},
}
UI = {'MENU','ESPERE','VEANIV','NOMMES','PIDEIMP','ENIM','APIM','VEAIMP','FECHA','VEALOCK','BA','CIERRE','SETPOSBS'}
def closure(roots):
    seen=[];stack=list(roots)
    while stack:
        n=stack.pop()
        base=n.split('*')[0]
        if base in seen or base in UI: continue
        if base not in P: continue
        seen.append(base)
        for c in P[base]['calls']:
            cn=c['proc']
            if cn.startswith('<macro>'): continue
            stack.append(cn)
    return seen
def desc(w):
    f=w['file'] or ('~'+area_conv.get(w['area'],'?area'+str(w['area'])))
    op=w['op']
    if op in ('COPY_TO','SORT_TO'):
        return (w['arg'], op+' desde '+str(f))
    if op in ('FERASE','FRENAME','COPYFILE','MSAVE'):
        return (w['arg'], op+(' -> '+w['arg2'] if w.get('arg2') else ''))
    if op=='APPEND_FROM':
        return (f, 'APPEND_FROM '+w['arg']+(' '+w['cond'] if w.get('cond') else ''))
    return (f, op)
out={}
for prog,opts in MENU.items():
    for k,(label,roots) in opts.items():
        procs=closure([r.split('*')[0] for r in roots])
        if any('*' in r for r in roots):
            pass
        res=collections.defaultdict(set)
        for pn in procs:
            for w in P[pn]['writes']:
                if w['op']=='INDEXA': continue
                f,o=desc(w)
                if f is None or str(f).startswith('TEMP:') or str(f).startswith('~TEMP:'): continue
                if o.startswith(('COPY_TO desde','SORT_TO desde')) and str(f).startswith('TEMP:'): continue
                res[f].add(f"{o} [{pn}]")
        out[f"{prog}.{k}"]={'label':label,'procs':procs,'writes':{k2:sorted(v) for k2,v in res.items()}}
json.dump(out,open('menu.json','w'),indent=1,ensure_ascii=False)
for key,v in out.items():
    print(f"\n### {key} {v['label']}  procs={len(v['procs'])}")
    for f,ops in sorted(v['writes'].items()):
        print(f"   {f}:")
        for o in ops: print(f"       {o}")
