"""Composes the App Store art for Acervo from raw simulator captures.

  python3 store/screenshots/compose.py <raw dir> [iphone|ipad|header|search|all] [locale ...]

Raw captures live in <raw dir>/iphone/<language>/{library,color,reader,collections,feeds,item,card}.png (1320x2868)
and <raw dir>/ipad/<language>/{library,reader,item,feeds}.png (2752x2064, landscape). See store/showcase for the library in them.
Output goes to store/screenshots/{iphone,iphone-63,ipad,header,search}/<locale>/: screenshots as JPEG,
header and search art as PNG (the only still format App Store Connect takes there).
"""
import os, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
CREAM, GREEN = '#F8F1E1', '#1D6A4B'

SHOTS = ['library', 'color', 'reader', 'collections', 'feeds', 'item', 'card']
IPAD = [0, 2, 5, 4]
# The book cloths of the app.
CLOTH = {'library': GREEN, 'color': '#20435C', 'reader': '#7A2E2A', 'collections': '#8F6319', 'feeds': '#4B3B52', 'item': '#A4483B', 'card': '#26333A'}
LANG = {'en-US': 'en', 'en-GB': 'en', 'pt-BR': 'pt-BR', 'es-ES': 'es', 'es-MX': 'es', 'fr-FR': 'fr', 'de-DE': 'de', 'it': 'it'}

# kicker (search terms), headline (two lines), optional note telling what belongs to Acervo Pro
CAP = {
 'en-US': [('Bookmark manager', 'Everything you save,|on one shelf', ''),
           ('Search by color, tag or title', 'It was blue.|Here it is.', ''),
           ('Read later · Highlights', 'Save the article,|read it in peace', ''),
           ('Link organizer · Mood board', 'A collection|for every idea', '3 free · unlimited with Acervo Pro'),
           ('RSS reader · Podcasts · Videos', 'Follow sites,|not algorithms', ''),
           ('Music · Movies · Books', 'Everything looks|like what it is', ''),
           ('No account · iCloud sync', 'A library|in your name', '')],
 'pt-BR': [('Bookmark e links', 'Tudo que você guarda,|numa estante só', ''),
           ('Busca por cor, tag ou título', 'Era azul.|Está aqui.', ''),
           ('Ler depois · Destaques', 'Salve o artigo,|leia com calma', ''),
           ('Organizar links · Mood board', 'Uma coleção|para cada ideia', '3 grátis · sem limite no Acervo Pro'),
           ('Leitor de RSS · Podcasts · Vídeos', 'Siga sites,|não algoritmos', ''),
           ('Música · Filmes · Livros', 'Cada coisa com|a cara que tem', ''),
           ('Sem conta · Sincroniza no iCloud', 'Uma biblioteca|no seu nome', '')],
 'es-ES': [('Bookmarks y enlaces', 'Todo lo que guardas,|en una estantería', ''),
           ('Busca por color, etiqueta o título', 'Era azul.|Aquí está.', ''),
           ('Leer después · Subrayados', 'Guarda el artículo,|léelo con calma', ''),
           ('Organizador de enlaces · Mood board', 'Una colección|para cada idea', '3 gratis · sin límite con Acervo Pro'),
           ('Lector RSS · Podcasts · Vídeos', 'Sigue sitios,|no algoritmos', ''),
           ('Música · Películas · Libros', 'Cada cosa se ve|como lo que es', ''),
           ('Sin cuenta · Sincroniza con iCloud', 'Una biblioteca|a tu nombre', '')],
 'fr-FR': [('Marque-pages et liens', 'Tout ce que vous gardez,|sur une étagère', ''),
           ('Recherche par couleur, tag ou titre', 'C’était bleu.|Le voici.', ''),
           ('Lire plus tard · Surlignage', 'Gardez l’article,|lisez-le au calme', ''),
           ('Organiser ses liens · Mood board', 'Une collection|pour chaque idée', '3 gratuites · illimité avec Acervo Pro'),
           ('Lecteur RSS · Podcasts · Vidéos', 'Suivez des sites,|pas des algorithmes', ''),
           ('Musique · Films · Livres', 'Chaque chose|garde son allure', ''),
           ('Sans compte · Synchro iCloud', 'Une bibliothèque|à votre nom', '')],
 'de-DE': [('Bookmarks und Links', 'Alles, was du sicherst,|in einem Regal', ''),
           ('Suche nach Farbe, Tag oder Titel', 'Es war blau.|Da ist es.', ''),
           ('Später lesen · Markieren', 'Artikel sichern,|in Ruhe lesen', ''),
           ('Links ordnen · Moodboard', 'Eine Sammlung|für jede Idee', '3 gratis · ohne Limit mit Acervo Pro'),
           ('RSS Reader · Podcasts · Videos', 'Folge Seiten,|nicht Algorithmen', ''),
           ('Musik · Filme · Bücher', 'Alles sieht aus|wie das, was es ist', ''),
           ('Ohne Konto · iCloud-Sync', 'Eine Bibliothek|auf deinen Namen', '')],
 'it':    [('Bookmark e link', 'Tutto ciò che salvi,|su uno scaffale', ''),
           ('Cerca per colore, tag o titolo', 'Era blu.|Eccolo.', ''),
           ('Leggi dopo · Evidenziazioni', 'Salva l’articolo,|leggilo con calma', ''),
           ('Organizza i link · Mood board', 'Una raccolta|per ogni idea', '3 gratis · senza limiti con Acervo Pro'),
           ('Lettore RSS · Podcast · Video', 'Segui i siti,|non gli algoritmi', ''),
           ('Musica · Film · Libri', 'Ogni cosa ha|il suo aspetto', ''),
           ('Senza account · Sync iCloud', 'Una biblioteca|a tuo nome', '')],
}
CAP['en-GB'] = [*CAP['en-US']]
CAP['en-GB'][1] = ('Search by colour, tag or title', *CAP['en-US'][1][1:])
CAP['en-GB'][3] = ('Link organiser · Mood board', *CAP['en-US'][3][1:])
CAP['en-GB'][5] = ('Music · Films · Books', *CAP['en-US'][5][1:])
CAP['es-MX'] = [*CAP['es-ES']]
CAP['es-MX'][4] = ('Lector RSS · Podcasts · Videos', *CAP['es-ES'][4][1:])

CSS = f'''
@font-face{{font-family:NY;src:url(file:///System/Library/Fonts/NewYork.ttf);font-weight:400 1000}}
*{{box-sizing:border-box}} html,body{{margin:0;overflow:hidden}} body{{position:relative;font-family:-apple-system,system-ui;color:{CREAM}}}
.weave{{position:absolute;inset:0;background:repeating-linear-gradient(0deg,rgba(255,255,255,.028) 0 2px,transparent 2px 5px),repeating-linear-gradient(90deg,rgba(0,0,0,.05) 0 2px,transparent 2px 5px)}}
.shade{{position:absolute;inset:0;background:linear-gradient(90deg,rgba(0,0,0,.26),rgba(255,255,255,.05) 16%,transparent 34%,transparent 74%,rgba(0,0,0,.24))}}
.gilt{{position:absolute;left:0;right:0;background:{CREAM};opacity:.8}}
.k{{font-weight:600;text-align:center;white-space:nowrap;opacity:.92}}
h1{{margin:0;font-family:NY;font-weight:700;letter-spacing:-.022em;line-height:1.03;white-space:nowrap;text-align:center}}
h1 span{{display:block;width:fit-content;margin:0 auto}}
.dev{{position:absolute;background:#0b0c0c;overflow:hidden}}
.dev .scr{{position:absolute;overflow:hidden;background:#f1f2f2}}
.dev img{{display:block;width:100%}}
'''

FIT = '''<script>document.fonts.ready.then(()=>{for(const e of document.querySelectorAll('[data-fit]')){const m=+e.dataset.fit;let s=parseFloat(getComputedStyle(e).fontSize);
const w=()=>Math.max(...[...(e.children.length?e.children:[e])].map(x=>x.getBoundingClientRect().width));while(w()>m&&s>20){s-=1;e.style.fontSize=s+'px'}}})</script>'''


def cloth(color): return f'<div style="position:absolute;inset:0;background:{color}"></div><div class="weave"></div><div class="shade"></div>'


def gilt(y, h=4, gap=16): return f'<div class="gilt" style="top:{y}px;height:{h}px"></div><div class="gilt" style="top:{y+h+gap}px;height:{h*2}px"></div>'


def headline(text, size, fit):
    a, b = text.split('|')
    return f'<h1 data-fit="{fit}" style="font-size:{size}px"><span>{a}</span><span>{b}</span></h1>'


def phone(img, w, style):
    """An iPhone with the capture inside; w is the outer width in px."""
    b, r = w * .0195, w * .145
    sw = w - 2 * b
    island = f'<div style="position:absolute;left:50%;top:{sw*.032:.1f}px;width:{sw*.286:.1f}px;height:{sw*.084:.1f}px;border-radius:99px;background:#000;transform:translateX(-50%)"></div>'
    return (f'<div class="dev" style="width:{w}px;height:{w*2.129:.1f}px;border-radius:{r+b:.1f}px;box-shadow:0 0 0 {w*.0025:.1f}px #4a4d4d,0 {w*.05:.0f}px {w*.12:.0f}px rgba(0,0,0,.42);{style}">'
            f'<div class="scr" style="inset:{b:.1f}px;border-radius:{r:.1f}px"><img src="{img}">{island}</div></div>')


def tablet(img, w, style):
    """An iPad on its side. The simulator writes its own date on the status bar, in the language of the Mac, so the row
    of pixels right below it is stretched over the bar and the clock is drawn again."""
    b, r = w * .021, w * .022
    sw = w - 2 * b
    bar = (f'<canvas width="2752" height="60" style="position:absolute;left:0;top:0;width:100%;height:{sw*60/2752:.1f}px"></canvas>'
           '<script>{const c=document.currentScript.previousElementSibling,i=c.previousElementSibling,f=()=>c.getContext("2d").drawImage(i,0,58,2752,1,0,0,2752,60);i.complete?f():i.onload=f}</script>'
           f'<div style="position:absolute;left:{sw*.013:.1f}px;top:{sw*.0065:.1f}px;font-size:{sw*.0105:.1f}px;line-height:1;font-weight:600;color:#111">9:41</div>'
           f'<svg viewBox="0 0 44 14" style="position:absolute;right:{sw*.013:.1f}px;top:{sw*.0064:.1f}px;width:{sw*.033:.1f}px"><path d="M8 3.1c2.2 0 4.2.85 5.7 2.25l1.15-1.2A9.9 9.9 0 0 0 8 1.5 9.9 9.9 0 0 0 1.15 4.15l1.15 1.2A8.3 8.3 0 0 1 8 3.1zm0 3.3c1.3 0 2.45.5 3.35 1.3l1.2-1.25A6.7 6.700 0 0 0 8 4.7a6.7 6.7 0 0 0-4.550 1.750l1.2 1.250c.9-.8 2.050-1.3 3.350-1.3zm0 3.1c-.7 0-1.3.25-1.750.7L8 12l1.750-1.8c-.45-.45-1.050-.7-1.750-.7z" fill="#111"/><rect x="19" y="1.500" width="21" height="10.500" rx="3.200" fill="#111"/><path d="M41.300 5v3.500c.8-.3 1.300-1 1.300-1.750S42.100 5.300 41.300 5z" fill="#111" opacity=".5"/></svg>')
    return (f'<div class="dev" style="width:{w}px;height:{sw*2064/2752+2*b:.1f}px;border-radius:{r+b:.1f}px;box-shadow:0 0 0 {w*.0015:.1f}px #4a4d4d,0 {w*.03:.0f}px {w*.08:.0f}px rgba(0,0,0,.42);{style}">'
            f'<div class="scr" style="inset:{b:.1f}px;border-radius:{r:.1f}px"><img src="{img}">{bar}</div></div>')


def page(body, w, h): return f'<!doctype html><meta charset="utf-8"><style>{CSS} html,body{{width:{w}px;height:{h}px}}</style>{body}{FIT}'


def iphone(raw, loc, i, size=(1320, 2868), folder='iphone'):
    shot, (k, h, note) = SHOTS[i], CAP[loc][i]
    W, H = size
    s = W / 1320
    p = lambda v: round(v * s, 1)
    n = f'<div class="k" style="position:absolute;left:0;right:0;top:{p(624)}px;font-size:{p(38)}px;font-weight:500">{note}</div>' if note else ''
    body = (cloth(CLOTH[shot]) + gilt(p(86), p(4), p(14))
            + f'<div class="k" data-fit="{p(1180)}" style="position:absolute;left:50%;transform:translateX(-50%);top:{p(168)}px;font-size:{p(48)}px">{k}</div>'
            + f'<div style="position:absolute;left:0;right:0;top:{p(262)}px">{headline(h, p(158), p(1200))}</div>'
            + phone(f'file://{raw}/iphone/{LANG[loc]}/{shot}.png', p(1120), f'left:{p(100)}px;top:{p(730)}px') + n)
    return page(body, W, H), W, H, f'{folder}/{loc}/{i+1:02d}-{shot}'


def ipad(raw, loc, i):
    shot, (k, h, _) = SHOTS[i], CAP[loc][i]
    W, H = 2752, 2064
    body = (cloth(CLOTH[shot]) + gilt(64, 5, 14)
            + f'<div class="k" style="position:absolute;left:0;right:0;top:138px;font-size:50px">{k}</div>'
            + f'<h1 data-fit="2480" style="position:absolute;left:0;right:0;top:218px;font-size:150px"><span>{h.replace("|", " ")}</span></h1>'
            + tablet(f'file://{raw}/ipad/{LANG[loc]}/{shot}.png', 2360, 'left:196px;top:472px'))
    return page(body, W, H), W, H, f'ipad/{loc}/{IPAD.index(i)+1:02d}-{shot}'


def header(raw, loc):
    W, H = 3840, 1646
    r = f'file://{raw}/iphone/{LANG[loc]}'
    k, h, _ = CAP[loc][0]
    body = (cloth(GREEN)
            + phone(f'{r}/reader.png', 640, 'left:-130px;top:470px;transform:rotate(-8deg)') + phone(f'{r}/library.png', 700, 'left:400px;top:250px;transform:rotate(-4deg)')
            + phone(f'{r}/item.png', 640, 'right:-130px;top:470px;transform:rotate(8deg)') + phone(f'{r}/color.png', 700, 'right:400px;top:250px;transform:rotate(4deg)')
            + f'<div style="position:absolute;left:1180px;width:1480px;top:560px"><div class="k" style="font-size:66px;margin-bottom:34px">{k}</div>{headline(h, 200, 1380)}</div>')
    return page(body, W, H), W, H, f'header/{loc}/header'


def search(raw, loc):
    W, H = 3840, 2560
    r = f'file://{raw}/iphone/{LANG[loc]}'
    body = (cloth(GREEN) + gilt(120, 7, 22)
            + phone(f'{r}/color.png', 1010, 'left:300px;top:1010px;transform:rotate(-6deg)') + phone(f'{r}/collections.png', 1010, 'right:300px;top:1010px;transform:rotate(6deg)')
            + phone(f'{r}/library.png', 1130, 'left:1355px;top:850px')
            + f'<div style="position:absolute;left:0;right:0;top:240px">{headline(CAP[loc][0][1], 250, 3300)}</div>')
    return page(body, W, H), W, H, f'search/{loc}/search'


def render(job):
    html, w, h, name = job
    png = name.startswith(('header', 'search'))
    out = f"{HERE}/{name}.{'png' if png else 'jpg'}"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if os.path.exists(out): os.remove(out)
    with tempfile.TemporaryDirectory() as t:
        open(f'{t}/p.html', 'w').write(html)
        subprocess.run([CHROME, '--headless=new', '--hide-scrollbars', '--allow-file-access-from-files', '--force-device-scale-factor=1', f'--user-data-dir={t}/u',
                        f'--window-size={w},{h}', '--virtual-time-budget=6000', f'--screenshot={t}/p.png', f'file://{t}/p.html'], capture_output=True, timeout=120)
        if png: shutil.move(f'{t}/p.png', out)
        else: subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '90', f'{t}/p.png', '--out', out], capture_output=True)
    ok = os.path.exists(out)
    return f"{'ok ' if ok else 'FAIL'} {name} {os.path.getsize(out)//1024 if ok else 0} KB"


if __name__ == '__main__':
    raw, kind = os.path.abspath(sys.argv[1]), (sys.argv[2] if len(sys.argv) > 2 else 'all')
    jobs = []
    for loc in sys.argv[3:] or CAP:
        if kind in ('iphone', 'all'): jobs += [iphone(raw, loc, i) for i in range(len(SHOTS))] + [iphone(raw, loc, i, (1206, 2622), 'iphone-63') for i in range(len(SHOTS))]
        if kind in ('ipad', 'all'): jobs += [ipad(raw, loc, i) for i in IPAD]
        if kind in ('header', 'all'): jobs.append(header(raw, loc))
        if kind in ('search', 'all'): jobs.append(search(raw, loc))
    with ThreadPoolExecutor(4) as ex:
        for line in ex.map(render, jobs): print(line)
