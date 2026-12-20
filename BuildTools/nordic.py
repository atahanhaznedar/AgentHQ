"""Nordic office. Set NIGHT=1 to light the studio under the aurora."""
from pathlib import Path
from miniature import *

night = os.getenv('NIGHT') == '1'
name = 'nordic-night.webp' if night else 'nordic.webp'
sc.render.filepath = os.getenv('DEST', str(Path(__file__).resolve().parents[1]/'Web'/'assets'/name))
sc.cycles.samples = int(os.getenv('SAMPLES', 8))
sc.render.resolution_x = int(os.getenv('SIZE', 2100))
sc.render.resolution_y = round(sc.render.resolution_x*.64)
sc.cycles.max_bounces = 4
sc.cycles.diffuse_bounces = 2
sky.inputs[0].default_value = rgb('668ac9' if night else 'daecff')
sky.inputs[1].default_value = .18 if night else .86
lamp('SUN',(-8,7,9),(0,0,0),.34 if night else 3.4,'9caeff' if night else 'fff0d6',.18)
lamp('AREA',(8,-7,11),(9,-5,0),237 if night else 1090,'80aaff' if night else 'fff8ec',13)
lamp('AREA',(15,-14,8),(10,-7,0),125 if night else 590,'729ed4' if night else 'e4ecff',9)
flax, oat, teak, bark = 'e4c49a','eddbc1','ba8759','78543e'
moss, fern, rust, ochre, ink = '5c7767','95b49b','c46c49','df9a51','303c37'
brass='b98d55~'
light=glow('ffcd84',4.15) if night else ivory

# Layered, hand-shaped alpine diorama. Use camera-plane coordinates for the far
# landscape so the fjord stays parallel to the sills of the orthographic set.
def vista(layer, polygons, strength=1):
    verts,faces,colors=[],[],[]
    for points,palette in polygons:
        faces.append(tuple(range(len(verts),len(verts)+len(points))))
        for x,v in points:
            verts.append((x,layer,(T-v-s*layer)/c))
        colors.extend([rgb(palette)]*len(points) if isinstance(palette,str) else palette)
    mesh=bpy.data.meshes.new('Fjord')
    mesh.from_pydata(verts,[],faces)
    color=mesh.color_attributes.new('tint','FLOAT_COLOR','POINT')
    color.data.foreach_set('color',[v for row in colors for v in row])
    m=bpy.data.materials.new('Landscape')
    m.use_nodes=True
    nodes=m.node_tree.nodes
    wire=m.node_tree.links.new
    tint=nodes.new('ShaderNodeVertexColor')
    tint.layer_name='tint'
    emit=nodes.new('ShaderNodeEmission')
    emit.inputs[1].default_value=strength
    wire(tint.outputs[0],emit.inputs[0])
    wire(emit.outputs[0],nodes['Material Output'].inputs[0])
    m.cycles.emission_sampling='NONE'
    obj=link(mesh,(0,0,0),m)
    obj.visible_shadow=False
    obj.visible_diffuse=False

# Two billowing ribbons of green and violet against a polar twilight.
def mix(first,second,f):
    return [u+(v-u)*f for u,v in zip(first,second)]
if night:
    sky_mesh=[]
    for i in range(501):
        x=i*.04
        def rays(px):
            wave=.36+.23*sin(px*1.04)+.09*sin(px*2.15)-.05*sin(px*3.59)
            t=.73+.18*cos(px*1.3)+.061*sin(px*18)+.06*sin(px*34)
            tint=mix(rgb('2dffbd'),rgb('56bffa'),.5+.49*sin(px*.73))
            return [(wave-1.22,rgb('071138')),(wave-.54,rgb('152553')),
                (wave-.27,mix(rgb('463985'),tint,.18*t)),(wave-.04,mix(rgb('154767'),tint,t*.82)),
                (wave,mix(rgb('1e3d63'),tint,t)),(wave+.046,mix(rgb('173860'),tint,.36*t)),
                (wave+.23,rgb('182b59')),(1.59,rgb('5465a2'))]
        left,right=rays(x),rays(x+.04)
        for k in range(len(left)-1):
            sky_mesh.append(([(x,left[k][0]),(x+.04,right[k][0]),(x+.04,right[k+1][0]),(x,left[k+1][0])],
                [left[k][1],right[k][1],right[k+1][1],left[k+1][1]]))
    vista(9,sky_mesh,1.3)
    for i in range(180):
        t=rf(.006,.026)
        outside(rf(0,20),rf(.01,1.1),8.5,t,t,glow('d1f6ff',3))
else:
    vista(9,[([(0,-.2),(20,-.2),(20,1.46),(0,1.46)],
        [rgb('62bbe8')]*2+[rgb('ffeab9')]*2)],1.6)
    disk=ball(8.76,8,(T-.49-s*8)/c,.267,.267,.267,glow('ffe5a7',4))
    disk.visible_shadow=False

random.seed(22)
def alpine(x,v,w,layer):
    left,right=(x-w,1.57),(x+w,1.57)
    crest=(x,v)
    ridge=(x+rf(-.54,.4)*w,1.57)
    darkside,sunny,snow,shade=('24365b','355185','adc7ed','7493bf') if night else ('789baa','a4c0cb','fffdf4','d0e3f0')
    vista(layer,[([left,ridge,crest],sunny),([ridge,right,crest],darkside)],1.21)
    faces=[]
    for p,q,col in [(left,ridge,snow),(ridge,right,shade)]:
        def edge(t,h):
            return x+(p[0]+(q[0]-p[0])*t-x)*h,v+(1.57-v)*h
        for i in range(8):
            faces.append(([crest,edge(i/8,rf(.22,.37)),edge((i+.41)/8,rf(.39,.68)),
                edge((i+1)/8,rf(.24,.38))],col))
    vista(layer-.01,faces,1.6 if not night else .86)
for i,(x,v,w) in enumerate([(0,.64,2.1),(3,.68,2.3),(5.4,.74,2.1),(8,1.03,1.5),
        (11,.58,2.4),(14,.49,2.7),(16,.81,2.2),(19,.74,2.7),
        (1.84,.32,1.63),(4.97,.41,2.09),(6.16,.83,1.64),(10.2,.69,1.65),
        (12.55,.29,1.71),(13.8,.74,1.8),(16.93,.36,1.88),(18.56,.76,1.94)]):
    alpine(x,v,w,7.8-.12*i)
outside(10,1.86,5.5,22,.95,glow('1a4962' if night else '74b5bd',1.33))
for i in range(105):
    x=rf(0,20)
    outside(x,rf(1.42,2),5.41,rf(.08,.57),rf(.004,.024),
        glow(ch(['387597','599eab','19baac'] if night else ['c5e3db','fbfcdf','89cacc'])))
for k in range(2):
    wood=[]
    # A distant wooded headland and a nearer bank frame the open water.
    for i in range(200):
        x=i*.1
        top=lambda px: 1.65+.37*k-.143*cos(px*1.61+k*.76)
        wood.append(([(x,top(x)),(x+.1,top(x+.1)),(x+.1,1.81+.38*k),(x,1.81+.38*k)],
                     ('102639' if night else '426f72') if k==0 else ('081821' if night else '244841')))
    for i in range(180):
        x=rf(.01,19.99)
        h=rf(.21,1.27)*(.13+.92*(.5+.48*cos(x*1.61+k*.76)))+.07
        base=1.69+k*.38-.097*cos(x*1.61+k*.76)
        col=ch((['12293e','173657','0c2442'] if night else ['3b6973','50847e','5e8689']) if not k else
            (['061524','101e2b'] if night else ['214a4b','36605d','275655']))
        for j in range(4):
            w=h*(.092+.029*j)
            y=base-h*(1-.19*j)
            wood.append(([(x-w,y+h*.435),(x,y),(x+w,y+h*.435)],col))
    vista(5.14-k*.2,wood)
# Glazed wall with solid oak mullions, fluted wall panels and an inset sill.
box(10,.02,.28,21,.45,.56,flax)
box(10,-.12,.602,21,.69,.122,oat,.034)
for x in [.07,3.8,7.56,11.47,15.26,19.86]:
    box(x,.035,2.12,.135,.39,4.24,teak,.016)
    box(x,-.171,2.12,.126,.055,4.24,flax,.015)
for x,w in [(.21,.56),(11.46,1.12),(19.68,.74)]:
    box(x,0,2,w,.28,4,bark)
    for i in range(round(w/.135)):
        box(x-w/2+.065+.135*i,-.202,2,.088,.21,4,flax,.012)

# Interlocking herringbone planks. The two boards in each cell are perpendicular.
box(10,-8,-.157,22,17,.24,teak)
swatches=['e2c197','edd1ad','e6c6a0','e7cda6','eaceaa','dec3a0','eed6b8','e9cda6']
q=.38
for j in range(-9,2):
    for i in range(-3,41):
        for k,(u,v) in enumerate([(2,.5),(4.5,2)]):
            x=(2*i+u-v)*q/2**.5
            y=(8*j+u+v)*q/2**.5-.06
            if y>-.42:continue
            box(x,y,-.041,q*4-.006,q-.006,.08,ch(swatches),.006,pi/4+k*pi/2)

def shade(x,y,z,r,col):
    # Three nested opaline shades with rolled edges and a brass lampholder.
    cyl(x,y,z+.25*r,.114*r,.35*r,brass,.017)
    for i in range(3):
        size=r*(1-.186*i)
        zz=z-i*.289*r
        finish='ffdeb0!' if night and col==ivory else col
        cyl(x,y,zz,size,.231*r,finish,.043*r,.53*size)
        cyl(x,y,zz-.126*r,size*.955,.031*r,light,.009)
    ball(x,y,z-.706*r,.29*r,.29*r,.17*r,light)
    lamp('AREA',(x,y,z-.84*r),(x,y-.19,.28),44*r if night else 10*r,'ffb362',r*1.38)
for x,v,r in [(3.77,.57,.53),(7.54,.42,.48),(15.46,.51,.62),(18.99,.33,.41)]:
    y=depth(v,4.08)
    rod((x,y,4.08),(x,y,6),.017,ink)
    shade(x,y,4.08,r,ivory)
for x,q in [(.67,.64),(10.67,.43),(12.04,.42),(19.05,.69)]:
    plant(x,-.17,.666,q,ch([rust,cream,fern]))

# Low timber-legged seats with gently curved backs and stained oak trim.
def shell_seat(x,y,col,turn=0):
    def p(l,d,z):
        return x+l*cos(turn)-d*sin(turn), y+d*cos(turn)+l*sin(turn), z
    for i in [-1,1]:
        for j in [-1,1]:
            rod(p(i*.53,j*.43,.02),p(i*.396,j*.329,.734),.049,teak,.077)
        rod(p(i*.53,.46,.74),p(i*.54,.595,1.52),.04,teak)
    box(*p(0,0,.68),1.19,1.06,.17,flax,.074,turn)
    box(*p(0,-.015,.807),1.22,1.08,.24,col,.111,turn)
    for i in range(-4,5):
        t=i*.258
        point=p(.71*sin(t),.51-.594*(1-cos(t)),1.28)
        box(*point,.305,.212,.87,col,.092,-t+turn)
    box(*p(0,.448,1.293),1.089,.255,.816,col,.125,turn)

def fluting(x,y,z,r,h):
    cyl(x,y,z+h/2,r,h,teak,.028)
    for i in range(32):
        ang=i*pi/16
        cyl(x+r*cos(ang),y+r*sin(ang),z+h/2,.081*r,h-.054,flax,.009)

def carafe(x,y,z,q,col):
    ball(x,y,z+.243*q,.275*q,.275*q,.282*q,col)
    cyl(x,y,z+.517*q,.155*q,.29*q,col,.04,.113*q)
    cyl(x,y,z+.661*q,.091*q,.012*q,ink,.003)
    for i in range(7):
        dx=rf(-.39,.39)*q
        dy=rf(-.22,.19)*q
        top=z+rf(.78,1.333)*q
        rod((x,y,z+.582*q),(x+dx,y+dy,top),.009,moss)
        ball(x+dx,y+dy,top,.079*q,.079*q,.112*q,ch([ochre,'f1b15b','f7e3bc']))

# Soft olive wool, nautical ticking and a terracotta semicircle woven into each rug.
def weave(x,v,w,d,field,stripe):
    y=depth(v)
    box(x,y,.019,w,d,.039,field,.016)
    for side in (-1,1):
        for i in range(4):
            box(x+side*(w*.5-.158-.092*i),y,.042,.044,d,.009,stripe,.003)
        for i in range(55):
            box(x+(i-27)*(w-.09)/54,y+side*(d*.5+.055),.016,.087,.164,.035,ivory,.015)
    for side in (-1,1):
        px=x+side*(w*.5-.994)
        py=y+side*(d*.5-.64)
        cyl(px,py,.043,.446,.01,stripe,.002)
        cyl(px+.088,py+.114,.049,.223,.009,field,.003)

for i,(x,v) in enumerate([(2.24,4.38),(5.77,4.38),(9.3,4.38),(3.28,9.89),(9.02,9.89)]):
    w=3.27 if i<3 else 4.47
    y=depth(v+.39,1.16)
    shell_seat(x,y+1.57,[fern,rust,fern,moss,rust][i])
    # Trestle desk with lip, privacy panel and matching wool desk blotter.
    box(x,y,1.055,w,1.85,.159,flax,.077)
    box(x,y,1.122,w+.017,1.86,.078,oat,.037)
    for side in [-1,1]:
        a=x+side*(w*.5-.357)
        for k in [-1,1]:
            rod((a+.15*side,y+k*.74,.038),(a,y+k*.394,1.031),.055,teak,.092)
        rod((a+.09*side,y-.67,.378),(a+.09*side,y+.67,.378),.055,teak)
    box(x,y-.64,.755,w-.99,.094,.468,fern if i in (0,2,4) else cream,.038)
    box(x+.115,y-.287,1.176,1.803,.867,.03,[moss,fern,moss,'c88961',fern][i],.014)
    side=[1,-1,-1,1,-1][i]
    monitor(x+side*(1.09 if i<3 else 1.4),y+.355,1.164,-side*.67,['code','code','chart','chart','check'][i])
    keyboard(x,y-.3,1.196)
    mug(x-side*1.14,y-.42,1.16,[rust,ivory,ochre,ivory,rust][i])
    pt=x-side*(1.135 if i<3 else 1.74)
    if i in (1,3,4):
        cyl(pt,y+.272,1.204,.206,.078,brass)
        rod((pt,y+.272,1.23),(pt,y+.272,1.863),.032,brass)
        shade(pt,y+.272,1.94,.344,[moss,rust,flax,ivory,moss][i])
    else:
        plant(pt,y+.293,1.166,.415,rust if i==0 else ivory)
    if i>=3:
        stack(pt,y-.482,1.166,2,1.168)
        paper(x+side*1.68,y-.426,1.166,cream,-side*.22)
    lamp('AREA',(x+side*.79,y+.056,2.14),(x,y-.4,1.08),6 if night else 1,'72bfff',.94)

# Meeting banquette with a softly rounded ash slab on two reeded drums.
weave(15.85,4.785,7.37,5.63,'96ac99','e7debc')
x,y=15.725,depth(4.985,1.16)
for u in [14.03,17.42]:
    shell_seat(u,depth(4.29,1.16),rust)
for u,rot in [(12.62,-1.34),(18.84,1.34)]:
    shell_seat(u,depth(5.22,1.16),cream,rot)
for i in [-1,1]:
    fluting(x+i*1.495,y,.05,.488,.978)
for z,r,h,col in [(1.029,1.154,.128,teak),(1.105,1.166,.111,flax)]:
    slab=cyl(x,y,z,r,h,col,.05)
    slab.scale.x=2.28
carafe(x,y,1.202,.83,ivory)
for i in [-1,1]:
    paper(x+1.423*i,y-.068,1.163,cream,-i*.18)
    mug(x+1.937*i,y+.152,1.165,moss)
    box(x+i*.92,y-.298,1.221,.367,.501,.11,rust if i<0 else moss,.02,i*.17)
    box(x+i*.92,y-.298,1.221,.379,.512,.061,oat,.01,i*.17)
plant(11.501,depth(3.35),0,1.26,ivory,True)
plant(19.518,depth(3.269),0,.968,rust,True)
plant(.282,depth(3.52),0,1.01,ivory,True)

# Low sideboards leave a clear path between the two rows.
def credenza(x,y,w):
    for i in [-1,1]:
        for j in [-1,1]:
            rod((x+i*(w*.5-.118),y+.38*j,.02),(x+i*(w*.5-.288),y+.267*j,.438),.044,bark,.074)
    box(x,y,.926,w,.871,1.145,teak,.057)
    box(x,y,1.48,w+.074,.953,.123,flax,.043)
    box(x-w*.25,y-.453,.916,w*.472,.14,.981,cream,.048)
    for i in range(13):
        box(x+.099+i*(w*.5-.18)/12,y-.474,.926,.075,.142,.994,flax,.017)
    cyl(x-.232,y-.552,.993,.053,.092,brass,.012,rot=(pi/2,0,0))
for x,v in [(1.62,8.676),(10.292,8.516)]:
    y=depth(v)
    credenza(x,y,2.942)
    books(x-.38,y,1.547,.704,.49)
    stack(x+.535,y-.131,1.548,2,.846)
    plant(x+.994,y+.109,1.543,.52,rust if x>2 else ivory)
    carafe(x-.92,y-.03,1.541,.87,fern if x>2 else rust)
for x,v,q,col in [(.42,10.719,1.12,ivory),(5.948,9.54,1.197,rust),(11.687,10.018,.932,ivory),
                  (11.93,11.883,.611,teak),(19.473,11.74,1.408,ivory)]:
    plant(x,depth(v),0,q,col,True)
for x in [6.031,11.964]:
    y=depth(11.408)
    box(x,y,.395,.168,3.396,.762,teak,.016)
    for i in range(15):
        box(x,y+1.599-.226*i,.586,.215,.126,1.148,flax,.02)
    box(x,y,1.166,.242,3.415,.101,flax,.032)

weave(15.954,10.19,7.293,6.566,'e7dac1','af6a50')
before=set(sc.objects)
couch(15.555,9.54)
espresso(18.9,depth(8.186))
upholstery={'68977d':'984931','88b594':rust,'a1c6a6':'de8a65',oak:flax,honey:teak,
            orange:ivory,'f9d692':moss,pink:ivory,'fce6b6':fern,slate:fern,black:ink}
for ob in set(sc.objects)-before:
    col=ob.material_slots[0].material.name
    if col in upholstery:
        ob.material_slots[0].material=mat(upholstery[col])
# Curved reading lamp, alternating stripes on a folded blanket.
x,y=12.586,depth(9.346)
cyl(x,y,.108,.39,.166,moss,.043)
rod((x,y,.126),(x,y,2.62),.041,brass)
for i in range(20):
    def arc(t):return x+.544-.544*cos(t),y,2.62+.544*sin(t)
    rod(arc(i*pi/20),arc((i+1)*pi/20),.034,brass)
shade(x+1.088,y,2.59,.474,ivory)
y=depth(9.54,.86)
for i in range(14):
    col=cream if i%7 not in (2,4) else moss
    box(16.653+.06*i,y-.727,1.073,.063,.758,.051,col,.018)
    box(16.653+.06*i,y-1.08,.788,.063,.066,.619,col,.017)
for x,v,size,power in [(2.27,4.38,2.58,57),(6.1,4.33,2.6,64),(9.27,4.36,2.9,63),(15.65,4.89,3.7,126),
                       (3.17,9.76,3.1,86),(9.17,9.81,3.06,82),(16.21,10.122,3.01,71)]:
    y=depth(v,1.15)
    lamp('AREA',(x-.4,y+.15,4.64),(x,y,.6),power*.68 if night else 8,'ffbe77',size).data.spread=radians(59)
for m in bpy.data.materials:
    if m.name.startswith('After hours') or m.name.endswith('!'):m.cycles.emission_sampling='NONE'
bpy.ops.render.render(write_still=True)
