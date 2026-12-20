"""Orthographic espresso station. Run with bpy 5.3.1, then repeat with NIGHT=1.
The active portafilter, cup, jug and granola anchors in Web/cafe.css use this camera.
"""
from pathlib import Path
from miniature import *

night = os.getenv('NIGHT') == '1'
filename = 'counter-night.webp' if night else 'counter.webp'
sc.render.filepath = os.getenv('DEST', str(Path(__file__).resolve().parents[1]/'Web'/'assets'/'cafe'/filename))
sc.render.image_settings.file_format = 'WEBP' if sc.render.filepath.endswith('webp') else 'PNG'
sc.render.image_settings.quality = 97
sc.render.film_transparent = True
sc.render.resolution_y = int(os.getenv('HEIGHT', 840))
sc.render.resolution_x = round(.7*sc.render.resolution_y)
sc.cycles.samples = int(os.getenv('SAMPLES', 22))
sc.cycles.max_bounces = 6
sc.cycles.glossy_bounces = 3
sc.camera.location = (18.74, depth(7.03)-c*35, s*35)
sc.camera.data.ortho_scale = 3.6
Y = depth(8.168)

# Cool fill and a warm strip under the brew head.
sky.inputs[0].default_value = rgb('4564b7' if night else 'edeeee')
sky.inputs[1].default_value = .46 if night else .85
lamp('AREA', (15,Y-3,7), (18.6,Y,1.5), 122 if night else 265, 'ffa966' if night else 'ffe5c7', 4.5)
lamp('AREA', (20.6,Y+1,4.7), (18.6,Y,2), 80 if night else 103, '779aff' if night else 'cce4ff', 2)
lamp('AREA', (18.8,Y-4,2.4), (19,Y,1.9), 27 if night else 30, 'ffdfa4' if night else 'fff9fa', 2)
lamp('AREA', (19.1,Y-.27,2.21), (19.1,Y-.24,1.27), 4 if night else 1.8, 'ffbb75', 1.08)
chrome, gold, iron = 'bdc5cc~','deb069~','454951~'
coal, metal, enamel, deep = '272831','939a9e~','b63b2f','7e251d'
foam, mist, roast = 'fff6d8','c7e4ea','683a26'
mat(chrome).node_tree.nodes['Principled BSDF'].inputs['Roughness'].default_value=.21

def arc(origin, radius, col, width, angles=(0,360), count=24, plane='xz'):
    x,y,z = origin
    def point(j):
        theta = radians(angles[0]+(angles[1]-angles[0])*j/count)
        return (x+radius*cos(theta), y, z+radius*sin(theta)) if plane=='xz' else \
               (x+radius*cos(theta), y+radius*sin(theta), z)
    for i in range(count):
        rod(point(i),point(i+1),width,col)

def vessel(x,y,z,r,h,col,lining,liquid,sign=1):
    cyl(x,y,z+h*.5,r*.68,h,col,.019,r)
    cyl(x,y,z+h+.001,r*.862,.004,lining,.002)
    cyl(x,y,z+h+.004,r*.78,.004,liquid,.002)
    if sign:
        arc((x+sign*r,y,z+h*.58),.32*r,col,.091*r,
            (-125,125) if sign==1 else (55,305),count=16)

# Ribbed oak island with a brass foot rail and terrazzo counter.
box(18.76,Y,.29,2.32,1.33,.58,'543834',.052)
box(18.76,Y,.7,2.35,1.35,.965,walnut,.065)
for i in range(23):
    box(17.66+i*.1,Y-.68,.71,.084,.093,.88,ch(['b27848','bb814f','c18a57']),.024)
box(18.76,Y-.683,.197,2.34,.101,.063,gold,.022)
for x in [17.71,19.81]:
    rod((x,Y-.72,.164),(x,Y-.80,.164),.032,gold)
rod((17.69,Y-.795,.166),(19.83,Y-.795,.166),.035,gold)
box(18.755,Y,1.18,2.42,1.47,.14,'e1c4a4',.061)
box(18.755,Y,1.253,2.445,1.482,.066,ivory,.027)
box(18.755,Y-.735,1.156,2.34,.028,.028,gold,.01)
for j in range(92):
    cyl(rf(17.59,19.91),Y+rf(-.712,.7),1.286,rf(.003,.011),.002,
        ch(['ead1b4','ba9976','e6e1d8']),.0004)

# Espresso unit with a red enamel hood, hardwood grips and polished side panels.
x=19.07
box(x,Y+.385,1.883,1.573,.57,1.18,deep,.09)
box(x,Y+.075,1.94,1.428,.11,.986,coal,.023)
for side in [-1,1]:
    box(x+.744*side,Y+.095,1.888,.135,.98,1.15,enamel,.062)
    box(x+.744*side,Y-.40,1.85,.073,.02,.89,chrome,.009)
box(x,Y,2.553,1.662,1.234,.511,enamel,.128)
box(x,Y-.607,2.556,1.516,.074,.329,deep,.041)
box(x,Y-.604,2.362,1.481,.046,.048,chrome,.013)
box(x,Y-.264,2.311,1.395,.603,.048,iron,.019)
box(x,Y-.012,1.35,1.657,1.367,.135,iron,.053)
box(x,Y-.69,1.357,1.554,.045,.089,chrome,.016)
for j in range(25):
    box(x-.686+j*.057,Y-.352,1.421,.032,.583,.018,chrome,.005)

# A pair of group heads, locking portafilters and dual switches.
for side in [-1,1]:
    px = x+.272*side
    for z,r,h,col in [(2.267,.183,.105,chrome),(2.193,.167,.077,iron),
                      (2.126,.146,.064,chrome),(2.043,.056,.079,gold)]:
        cyl(px,Y-.447,z,r,h,col,.018)
    p1=(px,Y-.45,2.172)
    p2=(px+.194*side,Y-.588,2.199)
    p3=(px+.437*side,Y-.69,2.20)
    rod(p1,p2,.039,chrome)
    rod(p2,p3,.063,'52271c',.084)
    ball(*p3,.068,.07,.07,walnut)
    box(px,Y-.644,2.567,.332,.048,.155,iron,.027)
    for i in [-1,0,1]:
        cyl(px+.088*i,Y-.673,2.565,.032,.032,['82ecca!',ivory,'ffb952!'][i+1],.008,rot=(pi/2,0,0))
    kx=x+.594*side
    for dy,r,col in [(-.658,.147,chrome),(-.715,.123,coal),(-.74,.083,iron)]:
        cyl(kx,Y+dy,2.543,r,.076,col,.013,rot=(pi/2,0,0))
    box(kx,Y-.791,2.591,.018,.014,.073,ivory,.005)
# Brass pressure gauge with a red needle.
for dy,r,h,col in [(-.661,.137,.09,gold),(-.711,.109,.029,ivory)]:
    cyl(x,Y+dy,2.552,r,h,col,.008,rot=(pi/2,0,0))
for i in range(9):
    t = radians(-17+26*i)
    rod((x+.08*cos(t),Y-.73,2.552+.08*sin(t)),(x+.1*cos(t),Y-.73,2.552+.1*sin(t)),.006,coal)
rod((x,Y-.736,2.552),(x+.046,Y-.736,2.613),.008,enamel)
ball(x,Y-.749,2.552,.019,.012,.019,coal)

# Cup warmer with two brass guardrails and four upside-down cups.
box(x,Y+.024,2.81,1.421,.921,.062,metal,.027)
for i in range(14):
    box(x-.618+i*.095,Y+.02,2.842,.047,.769,.012,chrome,.003)
for y in [Y+.374,Y-.367]:
    for j in [-1,1]:
        rod((x+.682*j,y,2.81),(x+.682*j,y,2.98),.017,gold)
    rod((x-.682,y,2.98),(x+.682,y,2.98),.019,gold)
for i in range(4):
    xx=x-.536+i*.34
    cyl(xx,Y-.099,2.966,.141,.227,cream,.033,.105)
    cyl(xx,Y-.099,3.083,.081,.017,ivory,.007)
    arc((xx+.134,Y-.1,2.965),.059,ivory,.018,(-116,116),12)
# Espresso demitasse, steam wand and foaming jug.
vessel(18.798,Y-.50,1.43,.182,.225,ivory,'dbbd96','e1c4a4',-1)
vessel(19.476,Y-.421,1.43,.154,.318,chrome,iron,ivory,1)
rod((19.655,Y-.232,2.273),(19.639,Y-.267,1.993),.028,chrome)
rod((19.639,Y-.267,1.993),(19.48,Y-.401,1.714),.026,chrome)
rod((19.619,Y-.278,1.965),(19.56,Y-.33,1.866),.042,coal)
ball(19.652,Y-.232,2.272,.057,.063,.078,iron)

# Burr grinder with a smoked glass hopper full of individual coffee beans.
gx,gy=17.913,Y+.293
box(gx,gy,1.847,.622,.589,1.117,coal,.111)
cyl(gx,gy,2.294,.317,.367,iron,.045)
for dz,col,r in [(2.396,gold,.314),(2.47,coal,.261),(2.535,metal,.207)]:
    cyl(gx,gy,dz,r,.09,col,.019)
cyl(gx,gy,2.723,.193,.385,glass,.042,.32)
for j in range(118):
    h=rf(2.56,2.815)
    t=rf(0,2*pi)
    r=(.158+(h-2.56)*.345)*rf(.34,1)
    bx,by=gx+cos(t)*r,gy+sin(t)*r
    ball(bx,by,h,.039,.061,.041,ch(['5b331e','743911','8e5125','4b2111']),rot=(rf(-1,1),rf(-1,1),rf(-1,1)))
cyl(gx,gy,2.937,.34,.079,coal,.028)
cyl(gx,gy,2.978,.283,.031,iron,.012)
cyl(gx,gy,3.008,.064,.03,gold,.008)
cyl(gx,gy-.324,2.253,.138,.107,chrome,.019,rot=(pi/2,0,0))
cyl(gx,gy-.387,2.253,.102,.056,coal,.01,rot=(pi/2,0,0))
box(gx,gy-.423,2.303,.017,.028,.061,'ffc969!',.006)
box(gx,gy-.31,2,.268,.169,.207,metal,.023)
cyl(gx,gy-.328,1.873,.081,.106,iron,.008)
# Footed ceramic bowl of oats, Greek yogurt, berries and a teaspoon.
bx,by=17.933,Y-.437
vessel(bx,by,1.287,.293,.277,teal,cream,foam,0)
arc((bx,by,1.563),.271,ivory,.016,plane='xy')
for j in range(90):
    theta=rf(-1.8,2.2)
    radius=rf(.044,.211)
    p=(bx+radius*cos(theta),by+radius*sin(theta),rf(1.565,1.605))
    ball(*p,.017,.024,.014,ch(['d88337','965123','f2c573','c58b43']),rot=rf(0,pi))
for dx,dy,col in [(-.151,-.087,'a82b4a'),(-.101,.054,'303866'),(-.077,.141,'ca3043'),
                  (.015,-.109,'242948'),(.088,.103,'c0273a'),(.157,.017,'353573')]:
    ball(bx+dx,by+dy,1.617,.058,.062,.063,col)
    ball(bx+dx,by+dy,1.673,.025,.02,.012,'45517f' if col.startswith(('2','3')) else 'ec515e')
rod((bx-.08,by+.03,1.58),(bx-.3,by+.193,1.914),.019,gold,.033)
ball(bx-.302,by+.198,1.927,.04,.031,.064,gold,(0,-.52,0))

bpy.ops.render.render(write_still=True)
