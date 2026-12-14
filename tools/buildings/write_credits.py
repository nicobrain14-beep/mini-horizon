"""Writes the buildings' credits (title, author, link, licence) from assets/models/buildings/library.json into
CREDITS.md, between the <!-- buildings --> markers (added at the end the first time)."""
import json, os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
lib = json.load(open(os.path.join(ROOT, 'assets/models/buildings/library.json')))['models']
lib += [m for m in json.load(open(os.path.join(ROOT, 'assets/models/props/library.json')))['models'] if m['license'].startswith('CC BY')]
lines = ['<!-- buildings -->', '## Edificios y carros estacionados (Sketchfab, CC BY 4.0)', '',
         'Modelos 3D con licencia Creative Commons Attribution 4.0 (https://creativecommons.org/licenses/by/4.0/).',
         'Cambios: escala real, piezas unidas, menos triángulos, texturas reducidas y vueltas a guardar para Godot.', '']
seen = set()                                                   # one line per source (a model can come in versions)
for m in sorted(lib, key=lambda m: (m['author'].lower(), m['title'].lower())):
    if m['url'] in seen:
        continue
    seen.add(m['url'])
    lines.append('- "%s" por %s — %s' % (m['title'].strip(), m['author'], m['url']))
lines.append('<!-- /buildings -->')
path = os.path.join(ROOT, 'CREDITS.md'); s = open(path).read()
block = '\n'.join(lines)
if '<!-- buildings -->' in s:
    a = s.index('<!-- buildings -->'); b = s.index('<!-- /buildings -->') + len('<!-- /buildings -->')
    s = s[:a] + block + s[b:]
else:
    s = s.rstrip('\n') + '\n\n' + block + '\n'
open(path, 'w').write(s)
print('credits', len(seen))
