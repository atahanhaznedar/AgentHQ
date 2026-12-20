"""Kyoto Garden. Run once with NIGHT=0, once with NIGHT=1 using Python + bpy."""
from pathlib import Path
from miniature import *

night = os.getenv('NIGHT') == '1'
name = 'garden-night.webp' if night else 'garden.webp'
sc.render.filepath = os.getenv('DEST',str(Path(__file__).resolve().parents[1]/'Web'/'assets'/name))
sc.render.image_settings.file_format='WEBP'
sc.render.image_settings.quality=94
sc.cycles.samples=int(os.getenv("SAMPLES",10))
sc.render.resolution_x=int(os.getenv("SIZE",2110))
sc.render.resolution_y=round(sc.render.resolution_x*.64)
sc.cycles.max_bounces=4
sc.cycles.diffuse_bounces=2
if night:
    sky.inputs[0].default_value=(.105,.18,.45,1)
    sky.inputs[1].default_value=.31
    lamp('SUN',(-8,7,9),(0,0,0),.44,'829aff',.22)
    lamp('AREA',(6,-6,13),(9,-8,0),237,'8eb1ff',10)
else:
    sky.inputs[0].default_value=(.82,.9,1,1)
    sky.inputs[1].default_value=.84
    lamp('SUN',(-8,5,12),(0,0,0),2.85,'ffe1ba',.23)
    lamp('AREA',(7,-9,14),(10,-4,0),640,'fff1d7',14)

bark='754334'
lacquer='b83d25'
gold='cf9642~'
basalt=['69736f','868e83','949994','617979','a7aaa0']
leaf=['558742','80ae4c','83a943','6c9243','92bf60']
petal=['ff9ab3','ffb1b8','ffd2cc','ed8299','ffa8c7']
cedar=['bb7351','c6835b','d29265','c98156','d4986c']
paperlight=glow('ffb24c',5) if night else 'ffe0a6'

# A small set of irregular sculpted shapes for clouds of blossoms, rocks and moss.
@lru_cache(None)
def lump_shape(seed):
    rng=random.Random(seed)
    mesh=bpy.data.meshes.new('Garden stone')
    bm=bmesh.new()
    bmesh.ops.create_icosphere(bm,subdivisions=2,radius=1)
    for vertex in bm.verts:
        vertex.co*=rng.uniform(.83,1.14)
    for face in bm.faces: face.smooth=seed>2
    bm.to_mesh(mesh)
    bm.free()
    return mesh

def lump(x,y,z,w,d,h,col,rough=False):
    obj=link(lump_shape(random.randint(0,2) if rough else random.randint(3,8)),(x,y,z),col,rf(-.26,.26))
    obj.scale=(w,d,h)

def moss(x,y,q):
    lump(x,y,-.09,1.1*q,.84*q,.35*q,ch(leaf))
    for j in range(10):
        t=j*2.39
        r=q*rf(.18,.48)
        lump(x+q*.72*cos(t),y+q*.56*sin(t),.015,r,r,r*rf(.4,.91),ch(leaf))
    for j in range(4):
        t=j*2.39
        r=q*rf(.16,.42)
        lump(x+q*.94*cos(t),y+q*.66*sin(t),.04,r,r*.75,r*.79,ch(basalt),True)

def sakura(x,y,q):
    def p(i,j,k):return (x+i*q,y+j*q,k*q)
    def branch(a,b,r):
        rod(p(*a),p(*b),r*q,bark,.65*r*q)
        ball(*p(*b),.73*r*q,.73*r*q,.73*r*q,bark)
    base=(-.32,.08,1.07)
    fork=(.13,.12,1.9)
    branch((.06,0,0),base,.29)
    branch(base,fork,.226)
    for i,j,k,m in [(-1.41,.2,2.24,1.08),(-.83,-.63,2.83,.87),
                     (.24,.04,3.54,1.23),(1.72,.23,2.57,.96),
                     (1.14,-.46,2.28,.72),(-.13,-.69,2.48,.57)]:
        bend=(i*.84,j*.5,k-.75)
        branch(base if i<-.75 else fork,bend,.116)
        branch(bend,(i,j,k),.083)
        for t in range(15):
            theta=t*2.39
            r=m*math.sqrt(t/15)
            cx,cy,cz=p(i+r*cos(theta),j+.72*r*sin(theta),k+.4*(m-r)+rf(-.14,.11))
            d=m*q*rf(.37,.63)
            lump(cx,cy,cz,d,d*.9,d*.82,ch(petal))
            for n in range(4):
                v=rf(0,2*pi)
                lump(cx+.84*d*cos(v),cy+.84*d*sin(v),cz+d*rf(-.4,.64),d*.39,d*.39,d*.35,ch(petal))
    moss(x,y,q)

def light(x,y,z,power):
    if night:
        lamp('POINT',(x,y,z),(x,y,0),power,'ff9b42',1).data.shadow_soft_size=.43

def toro(x,y,q=1):
    def stone(z,r,h,r2):
        cyl(x,y,z*q,r*q,h*q,'90958c',.024*q,r2*q)
    stone(.15,.43,.3,.28)
    stone(.56,.18,.59,.133)
    stone(.87,.23,.17,.4)
    stone(1,.385,.107,.385)
    cyl(x,y,1.26*q,.24*q,.446*q,paperlight)
    for i in [-1,1]:
        for j in [-1,1]:
            box(x+i*.209*q,y+j*.21*q,1.27*q,.071*q,.072*q,.48*q,'6e776d')
    stone(1.51,.53,.097,.545)
    stone(1.694,.535,.29,.12)
    stone(1.84,.12,.115,.119)
    ball(x,y,1.99*q,.125*q,.125*q,.147*q,'838a7e')
    light(x,y-.34*q,1.27*q,23*q)

# Pond and bridge, including vermilion curved rails and brass finials.
box(10,-9,-.22,26,17,.4,'eadcc0')
water=mat('287f87' if night else '55b4b1')
water.node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value=.19
box(10,2.24,-.26,26,7,.22,water)
for j in range(49):
    r=rf(.21,.57)
    lump(j*.44-.45,rf(-.66,-.34),.03,r,r*.88,.57*r,ch(basalt),True)
for j in range(47):
    x,y=rf(0,20),rf(.05,3.85)
    if 4.65<x<9.31 and .51<y<2.34:continue
    r=rf(.13,.25)
    cyl(x,y,-.127,r,.044,ch(['497d52','9db45a','80bc76']))
    if j%4==0:
        for i in range(6):
            t=i*pi/3
            ball(x+.075*cos(t),y+.075*sin(t),-.054,.112,.061,.084,'ffe1ea',t)
        ball(x,y,.017,.071,.071,.06,'ffbb43')
for x in [4.23,9.54]:
    moss(x,1.57,.91)
for i in range(23):
    x=4.5+i*.227
    z=.53*sin(i*pi/22)
    box(x,1.55,z,.234,1.41,.16,'b55d3b',.021,(0,-.32*cos(i*pi/22),0))
    for y in [.91,2.19]:
        if i%2==0:
            cyl(x,y,z+.38,.068,.8,lacquer)
            cyl(x,y,z+.785,.08,.063,black)
            ball(x,y,z+.843,.059,.059,.067,gold)
        if i:
            for h in [.22,.66]:
                rod((x-.227,y,.53*sin((i-1)*pi/22)+h),(x,y,z+h),.064,lacquer)
for x,q in [(1.14,1.01),(11.52,.88),(19.68,1.22)]:
    sakura(x,-1.24,q)
    light(x,-1.74,2.38,49)
for x in [3.84,9.74,13.31,17.54]:
    moss(x,-.86,.51)
    toro(x,-1.03,.79)
for x in [2.4,11.44,15.77,19.5]:
    moss(x,3.66,1.48)
# Low shoji tea pavilion overlooking the lily pond.
for j in range(4):
    x=13.72+1.12*j
    box(x,.83,1.065,1.11,.104,2.17,glow('ffba69',1.25) if night else ivory)
    for i in [-.5,0,.5]:
        box(x+i,.73,1.08,.045,.086,2.16,walnut)
    for i in range(6):
        box(x,.735,.12+.38*i,1.11,.079,.044,walnut)
for x in [13.08,17.69]:
    box(x,.72,1.13,.17,.38,2.5,bark)
for z,w,col in [(2.13,5.21,bark),(2.28,5.56,'34464d'),(2.4,5.33,'475663')]:
    box(15.39,.77,z,w,1.19,.166,col)
for x in [13.33,17.42]:
    ball(x,.036,1.64,.25,.25,.434,'ff6741!' if night else 'eb5d37')
    for z in [1.223,2.028]:cyl(x,.036,z,.126,.094,black)
    light(x,-.24,1.6,15)

# Open engawa decks with a continuous stone path through the central aisle.
def deck(x,v,w,d):
    y=depth(v)
    n=round(d/.37)
    for i in range(n):
        box(x,y-d/2+(i+.5)*d/n,.014,w,d/n-.012,.121,ch(cedar),.014)
    for j in [-1,1]:
        box(x+j*w/2,y,.016,.105,d,.13,walnut)
    box(x,y-d/2,.016,w,.13,.14,walnut)
deck(5.77,4.59,10.64,4.81)
deck(15.7,4.78,7.79,4.94)
deck(3.24,10.18,5.04,5.25)
deck(9.03,10.18,5.04,5.25)
deck(15.85,10,7.15,5.82)
for i in range(22):
    x=i*.95+.15
    y=depth(7.23+.14*sin(x))
    lump(x,y,-.021,rf(.41,.5),rf(.42,.66),.11,ch(['bebbad','afb0a6','c8c0ab']),True)
for i in range(165):
    x,y=rf(0,20),rf(-16.15,-1.85)
    if i%2==0 and min(x,20-x,abs(x-11.52))>2:continue
    ball(x,y,.095,.073,.039,.018,ch(petal),rf(0,pi))
for i,x in enumerate([2.24,5.77,9.3]):desk(x,4.38,i)
desk(3.28,9.89,3,True)
desk(9.02,9.89,4,True)
for x in [14.03,17.42]:
    chair(x,depth(4.29,1.16),pine)
for x,t in [(12.62,-1.34),(18.84,1.34)]:
    chair(x,depth(5.22,1.16),teal,t)
x,y=15.725,depth(4.985,1.16)
table(x,y,5.31,2.22,1.16,'e9b483',walnut)
plant(x,y+.017,1.16,.397,cream)
for t in [-1,1]:
    paper(x+t*1.52,y-.095,1.163,ivory,-t*.21)
    box(x+t*1.145,y-.105,1.19,.045,.434,.049,slate,.01,.22)
    mug(x+t*2,y-.14,1.16,teal)
couch(15.555,9.54)
# Bamboo fencing and small lanterns at the neighboring work areas.
def fence(x,v,n):
    y=depth(v)
    for i in range(n):
        cyl(x,y-i*.66,.5,.083,1.03,'b1793e')
        for z in [.26,.73,.975]:
            cyl(x,y-i*.66,z,.087,.045,'77562b')
    for z in [.34,.77]:
        rod((x,y+.1,z),(x,y-(n-1)*.66-.1,z),.075,'d39753')
fence(11.48,3.54,6)
fence(6.11,9.4,8)
fence(11.92,8.96,9)
for x,v,q in [(.21,5.6,.68),(11.46,6.21,.54),(19.83,6.42,.51),(.46,11.86,.87),
              (6.1,9.08,.96),(6.1,12.76,.66),(11.8,12.43,.57),(12.47,11.57,.57)]:
    moss(x,depth(v),q)
    toro(x,depth(v),.32+q*.66)
for x,v,q in [(.125,8.98,.76),(19.96,8.82,.82)]:
    sakura(x,depth(v),q)
    light(x,depth(v)-.68,1.69,33)
for x,v,q in [(1.48,8.39,.82),(11.67,8.55,.65),(18.67,8.64,.85),(19.6,11.68,1.23),
              (6.18,8.47,.85),(.3,10.29,.87),(12.05,9.21,.47),(17.92,12.9,.76)]:
    moss(x,depth(v),q)
    plant(x,depth(v),0,q*.97,'936747')
for x,v in [(2.15,8.83),(11.65,8.65),(17.92,8.86),(19.07,11.98),(12.72,9.31)]:
    toro(x,depth(v),1.2)
for x in [8.14,8.93,9.78,10.62]:
    moss(x,depth(8.47),.61)
for i in range(7):
    x=8.09+.39*i
    for j in range(5):
        t=2*pi*j/5
        ball(x+.09*cos(t),depth(8.35)+.09*sin(t),.34,.102,.076,.067,'ffadc1',t)
    ball(x,depth(8.35),.369,.074,.074,.064,'ffb235')
if night:
    for x,v,size in [(2.41,4.32,2.6),(8.64,4,2.8),(15.65,4.89,3.5),
                     (2.9,9.76,2.5),(9.52,10.07,2.6),(16.49,10.54,2.25)]:
        y=depth(v,1.15)
        source=lamp('AREA',(x-.4,y+.15,4.64),(x,y,.6),size*21,'ffbd7c',size)
        source.data.spread=radians(60)
    for x,v,side in [(2.24,4.38,1),(5.77,4.38,-1),(9.3,4.38,-1),(3.28,9.89,1),(9.02,9.89,-1)]:
        y=depth(v+.39,1.16)
        lamp('AREA',(x+side*.77,y+.03,2.14),(x,y-.4,1.08),8,'72bfff',.94)
    lamp('AREA',(7,.8,4),(7,1.65,0),43,'ffab69',3)
bpy.ops.render.render(write_still=True)
