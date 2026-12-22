# -*- coding: utf-8 -*-
"""把 AchievementExport.lua 存档转成 Excel（已完成 / 未完成 / 节日 / 统计 工作表）。
用法：python convert_to_excel.py "路径/WTF/Account/账号/SavedVariables/AchievementExport.lua"
需要：pip install openpyxl
"""
import csv, datetime, io, os, re, sys
from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter

ESCAPES = {'n': '\n', 'r': '\r', 't': '\t', '\\': '\\', '"': '"', "'": "'"}

def lua_strings(block):
    """解析 Lua 字符串字面量。十进制转义是 UTF-8 字节，按字节收集后整体解码。"""
    out, i, n = [], 0, len(block)
    while i < n:
        if block[i] == '"':
            i += 1
            buf = bytearray()
            while i < n and block[i] != '"':
                c = block[i]
                if c == '\\' and i + 1 < n:
                    i += 1
                    c = block[i]
                    if c.isdigit():
                        m = re.match(r'\d{1,3}', block[i:])
                        buf.append(int(m.group()) & 0xFF)
                        i += len(m.group()) - 1
                    else:
                        buf.extend(ESCAPES.get(c, c).encode('utf-8'))
                else:
                    buf.extend(c.encode('utf-8'))
                i += 1
            out.append(buf.decode('utf-8', errors='replace'))
        i += 1
    return out

def section(text, key):
    m = re.search(r'\["%s"\]\s*=\s*\{' % key, text)
    if not m:
        return []
    i, depth, start, instr = m.end(), 1, m.end(), False
    while i < len(text) and depth:
        c = text[i]
        if instr:
            if c == '\\':
                i += 1
            elif c == '"':
                instr = False
        elif c == '"':
            instr = True
        elif c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
        i += 1
    return lua_strings(text[start:i - 1])

def field(text, key):
    m = re.search(r'\["%s"\]\s*=\s*"([^"]*)"' % key, text)
    if m:
        return m.group(1)
    m = re.search(r'\["%s"\]\s*=\s*(\d+)' % key, text)
    return m.group(1) if m else ''

def rows_of(text, key):
    return list(csv.reader(io.StringIO('\n'.join(section(text, key)))))

EVENT_TAGS = {'节日', 'World Event'}

def event_rows(text, todo):
    """新版存档不再单独存节日表，从未完成表按类型列现筛；旧版有现成的直接用。"""
    ev = rows_of(text, 'events')
    if len(ev) > 1:
        return ev
    if not todo:
        return []
    return [todo[0]] + [r for r in todo[1:] if len(r) > 1 and r[1] in EVENT_TAGS]

# 每张表各列的类型：num 数字 / pct 百分比 / delta 带符号百分比 / date 日期 / text 文本
COLUMN_TYPES = {
    'completed':  ['num', 'text', 'text', 'text', 'num', 'date', 'text', 'text', 'text', 'text', 'text'],
    'incomplete': ['num', 'text', 'text', 'text', 'num', 'pct', 'delta', 'num', 'num', 'text', 'text', 'text', 'text'],
    'events':     ['num', 'text', 'text', 'text', 'num', 'pct', 'delta', 'num', 'num', 'text', 'text', 'text', 'text'],
    'statistics': ['num', 'text', 'text', 'num'],
}

def convert_cell(value, kind):
    """返回 (写入值, 数字格式)。转不了的保持文本。"""
    if value is None or value == '':
        return value, None
    v = str(value).strip()
    try:
        if kind == 'num':
            return float(v.replace(',', '')), '#,##0.##'
        if kind == 'pct':
            return float(v.rstrip('%')) / 100, '0.0%'
        if kind == 'delta':
            return float(v.rstrip('%')) / 100, '+0.0%;-0.0%;0.0%'
        if kind == 'date':
            return datetime.date.fromisoformat(v), 'yyyy-mm-dd'
    except ValueError:
        pass
    return value, None

HEADER_FONT = Font(bold=True, color='FFFFFF')
HEADER_FILL = PatternFill('solid', fgColor='7A5C14')
WRAP = Alignment(wrap_text=True, vertical='top')

def display_width(s):
    return sum(2 if ord(ch) > 0x2E7F else 1 for ch in str(s))

def write_sheet(wb, key, title, rows):
    ws = wb.create_sheet(title)
    types = COLUMN_TYPES.get(key, [])
    widths = {}
    for r_idx, row in enumerate(rows, start=1):
        for c_idx, value in enumerate(row, start=1):
            cell = ws.cell(row=r_idx, column=c_idx)
            if r_idx == 1:
                cell.value = value
                cell.font = HEADER_FONT
                cell.fill = HEADER_FILL
            else:
                kind = types[c_idx - 1] if c_idx - 1 < len(types) else 'text'
                converted, fmt = convert_cell(value, kind)
                cell.value = converted
                if fmt:
                    cell.number_format = fmt
                if kind == 'text' and display_width(value) > 42:
                    cell.alignment = WRAP
            widths[c_idx] = max(widths.get(c_idx, 0), display_width(value))
    ws.freeze_panes = 'A2'
    if rows and rows[0]:
        ws.auto_filter.ref = 'A1:%s%d' % (get_column_letter(len(rows[0])), len(rows))
    for c_idx, w in widths.items():
        ws.column_dimensions[get_column_letter(c_idx)].width = min(max(w + 2, 10), 44)
    return ws

def convert(text):
    done = rows_of(text, 'completed')
    todo = rows_of(text, 'incomplete')
    sheets = [('completed', '已完成', done), ('incomplete', '未完成', todo)]
    ev = event_rows(text, todo)
    if len(ev) > 1:
        sheets.append(('events', '节日', ev))
    stat = rows_of(text, 'statistics')
    if len(stat) > 1:
        sheets.append(('statistics', '统计', stat))
    return sheets

def main(path):
    try:
        with open(path, 'rb') as fh:
            text = fh.read().decode('utf-8', errors='replace')
    except OSError as exc:
        print('读不了文件：%s' % exc)
        return 1
    sheets = convert(text)
    if len(sheets[0][2]) < 2 and len(sheets[1][2]) < 2:
        print('文件里没有导出数据，请先在游戏里导出并 /reload')
        return 1
    wb = Workbook()
    wb.remove(wb.active)
    for key, title, rows in sheets:
        write_sheet(wb, key, title, rows)
    character = field(text, 'character') or '成就'
    exported = field(text, 'exported')[:10]
    out = os.path.join(os.path.dirname(os.path.abspath(path)),
                       '%s-成就导出-%s.xlsx' % (character, exported))
    wb.save(out)
    print('已生成：', out)
    return 0

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(1)
    sys.exit(main(sys.argv[1]))
