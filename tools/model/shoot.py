"""Render preview model NMAX ke PNG (butuh: python -m http.server di root repo).
Pemakaian: python3 shoot.py out.png view=threequarter [xray=cvt] [view=left ...]
Beberapa view digabung jadi satu gambar grid.
"""
import sys, subprocess, time, os
from playwright.sync_api import sync_playwright

root = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
out = sys.argv[1]
specs = sys.argv[2:] or ['view=threequarter']
srv = subprocess.Popen([sys.executable, '-m', 'http.server', '8765'], cwd=root, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(0.8)
shots = []
try:
    with sync_playwright() as p:
        b = p.chromium.launch(args=["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"])
        for i, spec in enumerate(specs):
            pg = b.new_page(viewport={'width': 700, 'height': 520})
            msgs = []
            pg.on('console', lambda m: msgs.append(m.text))
            pg.on('pageerror', lambda e: msgs.append(str(e)))
            q = spec.replace(',', '&')
            pg.goto(f'http://localhost:8765/tools/model/preview.html?w=700&h=520&{q}')
            try:
                pg.wait_for_function("document.title==='ready'", timeout=120000)
            except Exception:
                print('\n'.join(msgs)); raise
            f = f'/tmp/shot_{i}.png'
            pg.screenshot(path=f)
            shots.append(f)
        b.close()
finally:
    srv.kill()
from PIL import Image
ims = [Image.open(s) for s in shots]
cols = 2 if len(ims) > 1 else 1
rows = (len(ims) + cols - 1) // cols
W, H = ims[0].size
sheet = Image.new('RGB', (W * cols, H * rows))
for i, im in enumerate(ims):
    sheet.paste(im, ((i % cols) * W, (i // cols) * H))
sheet.save(out)
print('ok', out)
