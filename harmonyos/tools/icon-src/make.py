import math, subprocess, os

out = '/tmp/axonhub-icon'
bg_svg = '''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#0A1430"/>
      <stop offset="0.55" stop-color="#102B52"/>
      <stop offset="1" stop-color="#0D4F63"/>
    </linearGradient>
    <radialGradient id="glow" cx="0.5" cy="0.5" r="0.5">
      <stop offset="0" stop-color="#22D3EE" stop-opacity="0.30"/>
      <stop offset="1" stop-color="#22D3EE" stop-opacity="0"/>
    </radialGradient>
  </defs>
  <rect width="1024" height="1024" fill="url(#bg)"/>
  <circle cx="512" cy="512" r="520" fill="url(#glow)"/>
  <circle cx="512" cy="512" r="360" fill="none" stroke="#38BDF8" stroke-opacity="0.10" stroke-width="2"/>
  <circle cx="512" cy="512" r="430" fill="none" stroke="#818CF8" stroke-opacity="0.08" stroke-width="2"/>
</svg>'''

def foreground_svg(bg=False):
    cx = cy = 512
    lines = []
    spokes = []
    nodes = []
    for i in range(6):
        ang = math.radians(i * 60 - 90)
        x2 = cx + 235 * math.cos(ang)
        y2 = cy + 235 * math.sin(ang)
        spokes.append(f'<line x1="{cx}" y1="{cy}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="url(#spoke)" stroke-width="34" stroke-linecap="round"/>')
        col = '#38BDF8' if i % 2 == 0 else '#818CF8'
        nodes.append(f'<circle cx="{x2:.1f}" cy="{y2:.1f}" r="54" fill="{col}" stroke="#F0F9FF" stroke-width="8"/>')
    inner = '\n    '.join(spokes + nodes)
    defs = '''<defs>
      <linearGradient id="spoke" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0" stop-color="#38BDF8"/>
        <stop offset="1" stop-color="#818CF8"/>
      </linearGradient>
      <linearGradient id="hub" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0" stop-color="#22D3EE"/>
        <stop offset="1" stop-color="#6366F1"/>
      </linearGradient>
      <radialGradient id="bg" cx="0" cy="0" r="1">
        <stop offset="0" stop-color="#0A1430"/>
        <stop offset="1" stop-color="#0D4F63"/>
      </radialGradient>
    </defs>'''
    body = f'''{defs}
  <circle cx="512" cy="512" r="318" fill="none" stroke="#67E8F9" stroke-opacity="0.16" stroke-width="8"/>
  {inner}
  <circle cx="512" cy="512" r="134" fill="url(#hub)" stroke="#E0F2FE" stroke-width="10"/>
  <circle cx="512" cy="512" r="86" fill="#0E1E42"/>
  <circle cx="512" cy="512" r="44" fill="#67E8F9"/>'''
    if bg:
        content = f'<rect x="0" y="0" width="1024" height="1024" rx="224" ry="224" fill="url(#bg)"/>\n  ' + body
        return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n  {content}\n</svg>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n  {body}\n</svg>'

open(f'{out}/background.svg','w').write(bg_svg)
open(f'{out}/foreground.svg','w').write(foreground_svg(False))
open(f'{out}/icon_full.svg','w').write(foreground_svg(True))

for src, dst, size in [
    (f'{out}/background.svg', f'{out}/background.png', 1024),
    (f'{out}/foreground.svg', f'{out}/foreground.png', 1024),
    (f'{out}/icon_full.svg', f'{out}/icon_full.png', 512),
]:
    subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), src, '-o', dst], check=True)
print('rendered')
