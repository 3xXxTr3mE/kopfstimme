import json, os, math
ROOT='/private/tmp/claude-501/s/052824908410/scratchpad/icons'
HEAD=open('/Users/patrickrusch/Developer/kopfstimme/App/Icon/AppIcon.icon/Assets/head.svg').read()

def svg(body): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{body}</svg>'
def c(hexs, a=1.0):
    h=hexs.lstrip('#'); r,g,b=[int(h[i:i+2],16)/255 for i in (0,2,4)]
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},{a:.5f}"
def grad(a,b,vertical=True):
    o={"start":{"x":0.5,"y":0},"stop":{"x":0.5,"y":1}} if vertical else {"start":{"x":0.15,"y":0},"stop":{"x":0.85,"y":1}}
    return {"linear-gradient":[c(a),c(b)],"orientation":o}
def layer(name, fill, glass=True, dark=None):
    L={"name":name,"image-name":name+".svg","glass":glass,"fill":{"solid":c(fill)} if isinstance(fill,str) else fill,
       "position":{"scale":1,"translation-in-points":[0,0]}}
    if dark: L["fill-specializations"]=[{"appearance":"dark","value":{"solid":c(dark)} if isinstance(dark,str) else dark}]
    return L
def group(name, layers, translucency=None, shadow="neutral", lighting="combined"):
    g={"name":name,"layers":layers,"lighting":lighting,"shadow":{"kind":shadow,"opacity":0.5},"specular":True,
       "translucency":{"enabled":translucency is not None,"value":translucency or 0}}
    return g
def make(key, bg, bgdark, groups, shapes):
    d=f'{ROOT}/{key}.icon'; os.makedirs(d+'/Assets',exist_ok=True)
    for n,b in shapes.items(): open(f'{d}/Assets/{n}.svg','w').write(svg(b))
    j={"fill":bg,"fill-specializations":[{"appearance":"dark","value":bgdark}],"groups":groups,"supported-platforms":{"squares":"shared"}}
    json.dump(j,open(f'{d}/icon.json','w'),indent=2)

PAPER=grad('#FBF7EE','#EADCC3'); PAPERD=grad('#2A241E','#15110D')
BROWN=grad('#B07A44','#6B4420',False); BROWND=grad('#3A2A1C','#120C08')
CREAM='#FFF8EC'; INK='#8A5A2B'; DEEP='#5E3C1B'; CLAY='#D9935A'

def bars(xs, ys, hs, w=56):
    return ''.join(f'<rect x="{x}" y="{y-h/2}" width="{w}" height="{h}" rx="{w/2}" fill="#fff"/>' for x,y,h in zip(xs,ys,hs))

# 1 Feder mit Stimme
nib='<path fill="#fff" fill-rule="evenodd" d="M512 150 C650 270 724 420 712 560 L560 870 Q512 920 464 870 L312 560 C300 420 374 270 512 150 Z M512 618 m-30 0 a30 30 0 1 0 60 0 a30 30 0 1 0 -60 0 Z"/><rect x="503" y="640" width="18" height="230" fill="#000" opacity="0"/>'
make('01-feder', BROWN, BROWND,
 [group('Welle',[layer('wave',INK,dark=CLAY)],shadow='layer-color',lighting='individual'),
  group('Feder',[layer('nib',CREAM)],translucency=0.25)],
 {'nib':nib,'wave':bars([420,484,548],[440,440,440],[110,230,150],48)})
# 2 Sprechblase mit Zeilen
bubble='<path fill="#fff" d="M232 236 H792 Q852 236 852 296 V620 Q852 680 792 680 H452 L316 806 L340 680 H232 Q172 680 172 620 V296 Q172 236 232 236 Z"/>'
lines='<rect x="276" y="350" width="472" height="44" rx="22" fill="#fff"/><rect x="276" y="438" width="472" height="44" rx="22" fill="#fff"/><rect x="276" y="526" width="300" height="44" rx="22" fill="#fff"/>'
make('02-sprechblase', PAPER, PAPERD,
 [group('Zeilen',[layer('lines',CREAM)],lighting='individual'),
  group('Blase',[layer('bubble',INK,dark=CLAY)],translucency=0.15)],
 {'bubble':bubble,'lines':lines})
# 3 Kopf auf Papier
headbody=HEAD.split('<g>')[1].split('</g>')[0]
make('03-kopf-papier', PAPER, PAPERD,
 [group('Welle',[layer('wave',CREAM)],shadow='layer-color',lighting='individual'),
  group('Kopf',[layer('head',INK,dark=CLAY)],translucency=0.2)],
 {'head':headbody,'wave':bars([300,388,476,564],[440,440,440,440],[120,280,200,90],60)})
# 4 Zwei Anführungszeichen (du + Claude)
def quote(cx,cy):
    return f'<circle cx="{cx}" cy="{cy}" r="118" fill="#fff"/><path fill="#fff" d="M{cx+80} {cy+60} C{cx+90} {cy+200} {cx-10} {cy+300} {cx-120} {cy+330} C{cx-40} {cy+260} {cx-10} {cy+190} {cx-30} {cy+110} Z"/>'
make('04-anfuehrung', PAPER, PAPERD,
 [group('Claude',[layer('q2',CLAY)],translucency=0.35),
  group('Du',[layer('q1',INK,dark='#C48A52')],translucency=0.1)],
 {'q1':quote(372,420),'q2':quote(660,420)})
# 5 Blatt mit Bleistiftwelle
sheet='<rect x="250" y="190" width="524" height="644" rx="48" fill="#fff"/>'
def sine(y0,amp,x0,x1,n=3):
    pts=[]; steps=120
    for i in range(steps+1):
        x=x0+(x1-x0)*i/steps; y=y0+amp*math.sin(i/steps*n*2*math.pi)*(0.4+0.6*math.sin(i/steps*math.pi))
        pts.append(f'{x:.1f} {y:.1f}')
    return 'M'+' L'.join(pts)
wave5=f'<rect x="330" y="300" width="364" height="34" rx="17" fill="#fff"/><rect x="330" y="380" width="364" height="34" rx="17" fill="#fff"/><rect x="330" y="460" width="240" height="34" rx="17" fill="#fff"/><path d="{sine(640,80,330,694)}" stroke="#fff" stroke-width="40" fill="none" stroke-linecap="round" stroke-linejoin="round"/>'
make('05-blatt-welle', BROWN, BROWND,
 [group('Schrift',[layer('ink',INK,dark=CLAY)],shadow='layer-color',lighting='individual'),
  group('Blatt',[layer('sheet',CREAM)],translucency=0.1)],
 {'sheet':sheet,'ink':wave5})
# 6 Stimm-Kugel
orb='<circle cx="512" cy="512" r="330" fill="#fff"/>'
make('06-kugel', PAPER, PAPERD,
 [group('Welle',[layer('wave',CREAM)],shadow='layer-color',lighting='individual'),
  group('Kugel',[layer('orb',BROWN,dark=grad('#D09B66','#8A5A2B'))],translucency=0.2)],
 {'orb':orb,'wave':bars([344,428,512,596,680],[512]*5,[90,220,320,180,110],56)})
# 7 Schreibmarke mit Klangbögen
cursor='<rect x="330" y="240" width="64" height="544" rx="32" fill="#fff"/><rect x="250" y="240" width="224" height="52" rx="26" fill="#fff"/><rect x="250" y="732" width="224" height="52" rx="26" fill="#fff"/>'
arcs=''.join(f'<path d="M{480+r*0.0} {512-r} A{r} {r} 0 0 1 {480} {512+r}" transform="translate({40} 0)" stroke="#fff" stroke-width="46" fill="none" stroke-linecap="round"/>' for r in [])
arcs='<path d="M560 380 A150 150 0 0 1 560 644" stroke="#fff" stroke-width="48" fill="none" stroke-linecap="round"/><path d="M630 290 A260 260 0 0 1 630 734" stroke="#fff" stroke-width="48" fill="none" stroke-linecap="round"/>'
make('07-cursor-klang', BROWN, BROWND,
 [group('Klang',[layer('arcs',CLAY)],shadow='layer-color',lighting='individual',translucency=0.2),
  group('Cursor',[layer('cursor',CREAM)],translucency=0.1)],
 {'cursor':cursor,'arcs':arcs})
# 8 Randnotiz-Karte
card='<path fill="#fff" d="M250 220 H664 L790 346 V780 Q790 820 750 820 H290 Q250 820 250 780 V260 Q250 220 290 220 Z"/>'
fold='<path fill="#fff" d="M664 220 L790 346 H704 Q664 346 664 306 Z"/>'
make('08-randnotiz', BROWN, BROWND,
 [group('Welle',[layer('wave',INK,dark=CLAY)],shadow='layer-color',lighting='individual'),
  group('Ecke',[layer('fold','#E9D7B6')],lighting='individual'),
  group('Karte',[layer('card',CREAM)],translucency=0.1)],
 {'card':card,'fold':fold,'wave':bars([350,430,510,590],[560]*4,[110,240,170,80],52)})
# 9 Tintentropfen mit Stimme
drop='<path fill="#fff" d="M512 150 C580 290 770 440 770 610 C770 760 654 860 512 860 C370 860 254 760 254 610 C254 440 444 290 512 150 Z"/>'
make('09-tropfen', PAPER, PAPERD,
 [group('Welle',[layer('wave',CREAM)],shadow='layer-color',lighting='individual'),
  group('Tropfen',[layer('drop',grad('#A8743F','#6B4420'),dark=grad('#D09B66','#8A5A2B'))],translucency=0.15)],
 {'drop':drop,'wave':bars([392,470,548,626],[620]*4,[100,220,160,80],52)})
# 10 Kopf mit Feder (Kopf braun-Verlauf, Feder statt Welle)
nibsmall='<g transform="translate(470 470) scale(0.42) translate(-512 -512)"><path fill="#fff" fill-rule="evenodd" d="M512 150 C650 270 724 420 712 560 L560 870 Q512 920 464 870 L312 560 C300 420 374 270 512 150 Z M512 618 m-36 0 a36 36 0 1 0 72 0 a36 36 0 1 0 -72 0 Z"/></g>'
make('10-kopf-feder', BROWN, BROWND,
 [group('Feder',[layer('nib',INK,dark=CLAY)],shadow='layer-color',lighting='individual'),
  group('Kopf',[layer('head',CREAM)],translucency=0.25)],
 {'head':headbody,'nib':nibsmall})
print('ok')
