#!/usr/bin/env python3
"""Builds web/index.html (one self-contained file) from web/src/. Run: python3 web/build.py"""
import base64, os, sys
here = os.path.dirname(os.path.abspath(__file__))
src = os.path.join(here, 'src')
def rd(n): return open(os.path.join(src, n), encoding='utf-8').read()
def font(face, file, weight, style='normal'):
    b = base64.b64encode(open(os.path.join(src, 'fonts', file), 'rb').read()).decode()
    return ("@font-face{font-family:'%s';font-style:%s;font-weight:%s;font-display:swap;"
            "src:url(data:font/woff;base64,%s) format('woff')}\n" % (face, style, weight, b))
fonts = font('Bitter', 'bitter.woff', '100 900') + font('Bitter', 'bitter-italic.woff', '100 900', 'italic') + font('Archivo Black', 'archivo-black.woff', '400') + font('Nothing You Could Do', 'hand.woff', '400')
js_files = ['data_real.js', 'data_fake.js', 'engine.js', 'objects.js', 'api.js', 'rooms.js', 'room_views.js', 'room_chat.js', 'room_events.js', 'room_me.js', 'sheets.js', 'desktools.js', 'main.js']
css_files = ['style.css', 'rooms.css']
js = '\n'.join('/* ---- %s ---- */\n%s' % (f, rd(f)) for f in js_files if os.path.exists(os.path.join(src, f)))
html = rd('template.html').replace('/*FONTS*/', fonts).replace('/*CSS*/', '\n'.join(rd(f) for f in css_files if os.path.exists(os.path.join(src, f)))).replace('/*JS*/', js.replace('</script', '<\\/script'))
out = os.path.join(here, 'index.html')
open(out, 'w', encoding='utf-8').write(html)
print('wrote', out, len(html), 'bytes')
