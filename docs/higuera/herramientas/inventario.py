#!/usr/bin/env python3
"""Inventario de escrituras del sistema PRO (fuentes Clipper descompilados).

Recorre los .PRG, separa procedimientos, sigue (de forma lineal, sin flujo de
control) que archivo esta abierto en cada area de trabajo y anota cada
operacion que graba datos.  Salida: JSON con procedimientos, escrituras y
grafo de llamadas.

Uso: python3 -I inventario.py <carpeta_fuentes> <salida.json>
"""
import json
import re
import sys
from pathlib import Path

SRC = Path(sys.argv[1])
OUT = Path(sys.argv[2])

RE_PROC = re.compile(r'^\s*(?:STATIC\s+)?(?:PROCEDURE|FUNCTION)\s+(\w+)\s*\(', re.I)
RE_SELECT = re.compile(r'DBSELECTAR\(\s*"?(\w+)"?\s*\)', re.I)
RE_USE = re.compile(r'DBUSEAREA\(\s*\.(T|F)\.\s*,\s*[^,]*,\s*([^,]+?)\s*,\s*([^,]*?)\s*,\s*([^,]*?)\s*,', re.I)
RE_CALL = re.compile(r'\b([A-Z_][A-Z0-9_]*)\s*\(', re.I)
RE_FIELD_ASSIGN = re.compile(r'FIELD->(&\(MEMVAR->[A-Z0-9_]+\)|[A-Z0-9_]+)\s*:=', re.I)
RE_STR = re.compile(r'"[^"]*"')


def logical_lines(text):
    """Une las lineas continuadas con ';' y devuelve (nro_linea, texto)."""
    out, buf, start = [], [], None
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.rstrip()
        if start is None:
            start = n
        stripped = RE_STR.sub('""', line)
        if stripped.endswith(';'):
            buf.append(line[:line.rfind(';')])
            continue
        buf.append(line)
        out.append((start, ' '.join(s.strip() for s in buf)))
        buf, start = [], None
    if buf:
        out.append((start, ' '.join(s.strip() for s in buf)))
    return out


def norm_file(expr):
    """Normaliza la expresion de ruta de un DBF a un nombre logico."""
    e = expr.strip().strip('"').upper()
    e = e.replace('&ZDIS\\&WDIRECTO\\', '').replace('&XDIS\\&WDIRECTO\\', '')
    e = re.sub(r'\.DBF$', '', e)
    if e == '&FMAINSU':
        return 'MAINSU<mes>'
    if e == '&FMAINSUN':
        return 'MAINSU<mes+1>'
    if e == '&FMOVINS':
        return 'MOVINS<mes>'
    if e.startswith('C:\\'):
        return 'TEMP:' + e[3:]
    return e


# ---------------------------------------------------------------- lectura
procs = {}          # nombre -> dict
order = []
for prg in sorted(SRC.glob('*.PRG')):
    text = prg.read_text(encoding='latin-1')
    # quita comentarios /* ... */ conservando los saltos de linea
    text = re.sub(r'/\*.*?\*/', lambda m: '\n' * m.group(0).count('\n'), text, flags=re.S)
    cur = None
    for n, line in logical_lines(text):
        if not line.strip() or line.strip().startswith('//'):
            continue
        m = RE_PROC.match(line)
        if m:
            name = m.group(1).upper()
            cur = {'name': name, 'file': prg.name, 'line': n, 'body': []}
            if name in procs:
                cur['name'] = name + '@' + prg.stem
            procs[cur['name']] = cur
            order.append(cur['name'])
            continue
        if cur is not None:
            cur['body'].append((n, line))

known = set(procs)

# ---------------------------------------------------- procedimientos "abridores"
# Un abridor solo selecciona un area y abre un archivo en ella (AMAINS, ACOSE...).
openers = {}
for name, p in procs.items():
    sel, use, writes = None, None, False
    for n, line in p['body']:
        if RE_SELECT.search(line) and sel is None:
            sel = RE_SELECT.search(line).group(1)
        mu = RE_USE.search(line)
        if mu and use is None:
            use = (norm_file(mu.group(2)), mu.group(5) if False else mu.group(4))
        if re.search(r'DBAPPEND\(|FIELD->|DBDELETE\(|DBRECALL\(|__DBAPP\(|__DBZAP\(|\bSAP\(\)|__DBPACK\(|__DBCOPY\(|__DBSORT\(|FRENAME\(|__COPYFILE\(', line, re.I):
            writes = True
    if sel and use and not writes and len(p['body']) < 25:
        shared = use[1].strip().upper()
        openers[name] = {'area': sel, 'file': use[0],
                         'modo': 'compartido' if shared == '.T.' else 'exclusivo'}

# ---------------------------------------------------------------- analisis
WRITE_PATTERNS = [
    ('ALTA', re.compile(r'\bDBAPPEND\(\)', re.I)),
    ('BORRADO', re.compile(r'(?<!\{\|\|)\bDBDELETE\(\)', re.I)),
    ('RECUPERA', re.compile(r'(?<!\{\|\|)\bDBRECALL\(\)', re.I)),
    ('ZAP', re.compile(r'\b(__DBZAP|SAP)\(\)', re.I)),
    ('PACK', re.compile(r'\b__DBPACK\(', re.I)),
    ('APPEND_FROM', re.compile(r'\b__DBAPP\(\s*("[^"]*"|\w+)', re.I)),
    ('COPY_TO', re.compile(r'\b__DBCOPY\(\s*("[^"]*"|\w+)', re.I)),
    ('SORT_TO', re.compile(r'\b__DBSORT\(\s*("[^"]*"|\w+)', re.I)),
    ('COPY_STRUCT', re.compile(r'\b__DBCOPYST\w*\(\s*("[^"]*"|\w+)', re.I)),
    ('FERASE', re.compile(r'\bFERASE\(\s*("[^"]*"|\w+)', re.I)),
    ('FRENAME', re.compile(r'\bFRENAME\(\s*("[^"]*"|\w+)\s*,\s*("[^"]*"|\w+)', re.I)),
    ('COPYFILE', re.compile(r'\b__COPYFILE\(\s*("[^"]*"|\w+)\s*,\s*("[^"]*"|\w+)', re.I)),
    ('MSAVE', re.compile(r'\b__MSAVE\(\s*("[^"]*"|\w+)\s*,\s*("[^"]*"|\w+)', re.I)),
    ('INDEXA', re.compile(r'\b(DBCREATEIN\w*|ORDLISTREB)\(', re.I)),
]

for name in order:
    p = procs[name]
    areas, cur = {}, None
    p['writes'], p['calls'], p['opens'] = [], [], []
    for n, line in p['body']:
        code = RE_STR.sub(lambda m: m.group(0) if 'DBUSEAREA' in line or '__DB' in line
                          or 'FERASE' in line or 'FRENAME' in line or '__COPYFILE' in line
                          or '__MSAVE' in line or 'DBSELECTAR' in line else '""', line)
        ms = RE_SELECT.search(code)
        # el orden dentro de una linea logica importa poco: casi siempre hay una sentencia por linea
        if ms:
            cur = ms.group(1)
        mu = RE_USE.search(code)
        if mu:
            f = norm_file(mu.group(2))
            areas[cur] = f
            p['opens'].append({'line': n, 'area': cur, 'file': f,
                               'modo': 'compartido' if mu.group(4).strip().upper() == '.T.' else 'exclusivo'})
        # Un cierre puede estar en una rama que no se ejecuta (IF ... RETURN). Como no se
        # puede grabar en un area cerrada, se guarda lo que habia para usarlo si despues
        # aparece una escritura sin que se haya abierto otro archivo en esa area.
        if re.search(r'\bDBCLOSEARE\(\)', code, re.I):
            prev = areas.get(cur)
            areas[cur] = ('cerrada', prev[1] if isinstance(prev, tuple) else prev)
        if re.search(r'\bDBCLOSEALL\(\)', code, re.I):
            areas = {k: ('cerrada', v[1] if isinstance(v, tuple) else v) for k, v in areas.items()}
        for c in RE_CALL.findall(code):
            cu = c.upper()
            if cu in openers:
                cur = openers[cu]['area']
                areas[cur] = openers[cu]['file']
                p['opens'].append({'line': n, 'area': cur, 'file': openers[cu]['file'],
                                   'modo': openers[cu]['modo'], 'via': cu})
            elif cu in known and cu != name:
                p['calls'].append({'line': n, 'proc': cu})
        if re.search(r'&W(PRO|PROG)\(\)', code, re.I):
            p['calls'].append({'line': n, 'proc': '<macro>' + code.strip()})

        target = areas.get(cur)
        if isinstance(target, tuple):
            target = target[1]
        in_eval = 'DBEVAL(' in code.upper()
        if in_eval:
            ops = []
            if RE_FIELD_ASSIGN.search(code):
                ops.append('MASIVO_MODIF:' + ','.join(RE_FIELD_ASSIGN.findall(code)))
            if 'DBDELETE()' in code.upper():
                ops.append('MASIVO_BORRADO')
            if 'DBRECALL()' in code.upper():
                ops.append('MASIVO_RECUPERA')
            for op in ops:
                cond = re.search(r'\}\s*,\s*(\{\|\|.*?\})', code)
                p['writes'].append({'line': n, 'op': op, 'file': target, 'area': cur,
                                    'cond': cond.group(1) if cond else None})
            continue
        fa = RE_FIELD_ASSIGN.findall(code)
        if fa:
            p['writes'].append({'line': n, 'op': 'CAMPO', 'file': target, 'area': cur, 'fields': fa})
        for op, rx in WRITE_PATTERNS:
            for m in rx.finditer(code):
                w = {'line': n, 'op': op, 'file': target, 'area': cur}
                if op in ('APPEND_FROM', 'COPY_TO', 'SORT_TO', 'FERASE', 'COPY_STRUCT'):
                    w['arg'] = norm_file(m.group(1))
                if op in ('FRENAME', 'COPYFILE', 'MSAVE'):
                    w['arg'] = norm_file(m.group(1))
                    w['arg2'] = m.group(2)
                    if op == 'COPYFILE':
                        w['arg'] = norm_file(m.group(2))
                        w['arg2'] = 'desde ' + norm_file(m.group(1))
                if op == 'APPEND_FROM':
                    cond = re.search(r'\{\|\|.*?\}', code)
                    w['cond'] = cond.group(0) if cond else None
                p['writes'].append(w)

# Agrupa asignaciones FIELD-> consecutivas en bloques (mismo archivo)
for name in order:
    p = procs[name]
    grouped, last = [], None
    for w in p['writes']:
        if w['op'] == 'CAMPO' and last is not None and last['op'] in ('CAMPO', 'ALTA') \
                and last.get('file') == w['file'] and w['line'] - last['line_end'] <= 3:
            last.setdefault('fields', [])
            last['fields'] += w['fields']
            last['line_end'] = w['line']
            continue
        w = dict(w)
        w['line_end'] = w['line']
        grouped.append(w)
        last = w
    p['writes'] = grouped

json.dump({'openers': openers,
           'procs': {k: {kk: vv for kk, vv in v.items() if kk != 'body'} for k, v in procs.items()}},
          OUT.open('w'), indent=1, ensure_ascii=False)
print(len(procs), 'procedimientos,', len(openers), 'abridores,',
      sum(len(p['writes']) for p in procs.values()), 'bloques de escritura')
