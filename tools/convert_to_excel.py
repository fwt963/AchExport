# -*- coding: utf-8 -*-
"""把 AchievementExport.lua 存档转成 Excel（已完成 / 未完成 / 节日 / 统计 工作表）。
用法：python convert_to_excel.py "路径/WTF/Account/账号/SavedVariables/AchievementExport.lua"
需要：pip install openpyxl
"""
import csv, io, re, sys
from openpyxl import Workbook
from openpyxl.utils import get_column_letter

def lua_strings(block):
    out, i, n = [], 0, len(block)
    while i < n:
        if block[i] == '"':
            i += 1; buf = []
            while block[i] != '"':
                c = block[i]
                if c == '\\':
                    i += 1; c = block[i]
                    if c == 'n': buf.append('\n')
                    elif c.isdigit():
                        m = re.match(r'\d{1,3}', block[i:]); buf.append(chr(int(m.group()))); i += len(m.group()) - 1
                    else: buf.append(c)
                else:
                    buf.append(c)
                i += 1
            out.append(''.join(buf))
        i += 1
    return out

def section(text, key):
    m = re.search(r'\["%s"\]\s*=\s*\{' % key, text)
    if not m: return []
    i, depth, start, instr = m.end(), 1, m.end(), False
    while depth:
        c = text[i]
        if instr:
            if c == '\\': i += 1
            elif c == '"': instr = False
        elif c == '"': instr = True
        elif c == '{': depth += 1
        elif c == '}': depth -= 1
        i += 1
    return lua_strings(text[start:i - 1])

def main(path):
    raw = open(path, 'rb').read()
    text = raw.decode('utf-8', errors='replace')
    wb = Workbook(); wb.remove(wb.active)
    for key, title in (('completed', '已完成'), ('incomplete', '未完成'), ('events', '节日'), ('statistics', '统计')):
        lines = section(text, key)
        if key in ('events', 'statistics') and len(lines) < 2:
            continue
        ws = wb.create_sheet(title)
        for row in csv.reader(io.StringIO('\n'.join(lines))):
            ws.append(row)
        ws.freeze_panes = 'A2'
        for col in range(1, ws.max_column + 1):
            ws.column_dimensions[get_column_letter(col)].width = 18
    out = re.sub(r'\.lua$', '', path) + '.xlsx'
    wb.save(out)
    print('已生成：', out)

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__); sys.exit(1)
    main(sys.argv[1])
