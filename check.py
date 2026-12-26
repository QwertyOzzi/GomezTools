#!/usr/bin/env python3
"""База машин GomezTools: проверка по тем же правилам, что в игре (GomezTools/hud/carbase.lua).

  check.py base base.txt                 вся база: ошибка, если хоть одна строка не годится
  check.py issue event.json base.txt     заявка с GitHub: что подошло, ответ печатается для комментария
  check.py add base.txt < строки         принять строки и записать базу заново (делает владелец)
"""
import json
import re
import sys

LIMIT, MOST, ROWS = 400000, 5000, 100
NAME = re.compile(r'[A-Za-z0-9 .,\-+()\u0400-\u047F]{0,40}')
LINE = re.compile(r'(\d{1,5});([^;\r\n]*);(\d{0,5});(\d{0,5});(\d{0,5})', re.ASCII)
LOOKS = re.compile(r'\s*\d+\s*;.*;')
HEAD = ('# GomezTools: общая база машин Arizona RP, https://github.com/QwertyOzzi/GomezTools/tree/cars\n'
        '# Одна машина в строке: ID;название;сток км/ч;с тюнингом км/ч;HP. Чего не знаем, то пустое.\n')


def row(line):
    """Строка -> (запись, None) или (None, почему не годится)."""
    m = LINE.fullmatch(line)
    if not m:
        return None, 'не по формату ID;название;сток;с тюнингом;HP'
    if not NAME.fullmatch(m[2]) or m[2] != m[2].strip():
        return None, 'в названии можно только буквы, цифры, пробел и . , - + ( ), до 40 знаков'
    car = {'id': int(m[1]), 'name': m[2]}
    if not 400 <= car['id'] <= 30000:
        return None, 'ID бывает от 400 до 30000'
    for key, text, low, high, what in (('stock', m[3], 20, 1500, 'скорость'), ('best', m[4], 20, 1500, 'скорость'), ('hp', m[5], 100, 60000, 'HP')):
        car[key] = int(text) if text else None
        if text and not low <= car[key] <= high:
            return None, f'{what} бывает от {low} до {high}'
    if car['stock'] and car['best'] and car['stock'] > car['best']:
        return None, 'сток быстрее, чем с тюнингом'
    return car, None


def text_of(car):
    return ';'.join(str(car[k]) if car[k] else '' for k in ('id', 'name', 'stock', 'best', 'hp'))


def load(path):
    """Вся база. Ошибка в любой строке останавливает: испорченную базу игра не возьмёт."""
    raw = open(path, 'rb').read()
    text = raw.decode('utf-8')
    problems, cars = [], {}
    if len(raw) > LIMIT:
        problems.append(f'файл больше {LIMIT} байт')
    if not re.search(r'\n# конец\s*\Z', text):
        problems.append('последней строкой должно быть «# конец»')
    for n, line in enumerate(text.split('\n'), 1):
        line = line.rstrip('\r')
        if not line or line.startswith('#'):
            continue
        car, why = row(line)
        if not car:
            problems.append(f'строка {n}: {why}')
        elif car['id'] in cars:
            problems.append(f'строка {n}: ID {car["id"]} уже есть')
        else:
            cars[car['id']] = car
    if len(cars) > MOST:
        problems.append(f'машин больше {MOST}')
    return cars, problems


def merge(old, new):
    """Было и прислали -> как станет. Название в базе главнее, скорости раздвигают границы, HP берём большее."""
    old = old or {'id': new['id'], 'name': '', 'stock': None, 'best': None, 'hp': None}
    speeds = [v for v in (new['stock'], old['stock']) if v]
    car = {'id': new['id'], 'name': old['name'] or new['name'], 'stock': min(speeds) if speeds else None,
           'best': max((v for v in (new['best'], old['best']) if v), default=None), 'hp': max((v for v in (new['hp'], old['hp']) if v), default=None)}
    if car['stock'] and car['best'] and car['stock'] > car['best']:
        car['stock'], car['best'] = car['best'], car['stock']
    return car


def rows_in(text):
    good, bad = {}, []
    lines = [l.strip() for l in text.replace('\r', '\n').split('\n')]
    lines = [l for l in lines if LOOKS.match(l)]
    for n, line in enumerate(lines[:ROWS], 1):
        car, why = row(line)
        if car and (car['stock'] or car['best'] or car['hp'] or car['name']):
            good[car['id']] = merge(good.get(car['id']), car)
        else:
            bad.append((n, why or 'в строке ничего нет'))
    return good, bad, len(lines)


def show(car):
    speed = f"{car['stock'] or '-'} / {car['best'] or '-'}" if car['stock'] or car['best'] else 'нет'
    return speed, str(car['hp'] or '-')


def answer(event, base):
    issue = json.load(open(event, encoding='utf-8'))['issue']
    cars, _ = load(base)
    good, bad, total = rows_in(issue.get('body') or '')
    changed = [(cars.get(i), merge(cars.get(i), car)) for i, car in sorted(good.items())]
    changed = [(old, new) for old, new in changed if new != old]
    out = ['Привет! Я робот, проверил строки по тем же правилам, что и в игре.', '']
    if changed:
        out += [f'Подошло машин: {len(changed)}. Решает автор: когда он их примет, они появятся в базе у всех.', '',
                '| ID | Название | Было, сток / тюнинг | Станет | HP | |', '|---|---|---|---|---|---|']
        for old, new in changed:
            before = show(old)[0] if old else 'нет'
            speed, hp = show(new)
            top, was = new['best'] or 0, (old or {}).get('best') or 0
            odd = 'проверить: очень быстро' if top > 900 else 'проверить: намного быстрее прежнего' if was and top > was * 1.6 else ''
            out.append(f"| {new['id']} | {new['name'] or 'без названия'} | {before} | {speed} | {hp} | {odd} |")
        out += ['', '<details><summary>Готовые строки для base.txt</summary>', '', '```', *(text_of(new) for _, new in changed), '```', '', '</details>']
    elif good:
        out.append('Всё это в базе уже есть, добавлять нечего. Спасибо!')
    else:
        out.append('Не нашёл ни одной годной строки. Они выглядят так: `411;Infernus;240;330;1000`, чего не знаешь, оставь пустым.')
    if bad:
        out += ['', 'Не подошли:', *(f'- строка {n}: {why}' for n, why in bad[:20])]
    if total > ROWS:
        out += ['', f'За раз смотрю {ROWS} строк, остальные пришли отдельной заявкой.']
    print('\n'.join(out))


def write(path, cars):
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write(HEAD + ''.join(text_of(cars[i]) + '\n' for i in sorted(cars)) + '# конец\n')


def main(args):
    if args[:1] == ['base'] and len(args) == 2:
        cars, problems = load(args[1])
        print('\n'.join(problems) or f'всё в порядке, машин: {len(cars)}, со скоростью: {sum(1 for c in cars.values() if c["stock"] or c["best"])}')
        return 1 if problems else 0
    if args[:1] == ['issue'] and len(args) == 3:
        answer(args[1], args[2])
        return 0
    if args[:1] == ['add'] and len(args) == 2:
        cars, problems = load(args[1])
        if problems:
            print('\n'.join(problems))
            return 1
        good, bad, _ = rows_in(sys.stdin.buffer.read().decode('utf-8'))
        for n, why in bad:
            print(f'строка {n} не подошла: {why}')
        for i, car in good.items():
            cars[i] = merge(cars.get(i), car)
        write(args[1], cars)
        print(f'принял: {len(good)}, в базе: {len(cars)}')
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
