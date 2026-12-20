"""Classic office. Set NIGHT=0 to render in daylight."""
from miniature import *

night = os.getenv('NIGHT','1') == '1'
if not night:
    sky.inputs[0].default_value=(.85,.94,1,1)
    sky.inputs[1].default_value=.68
    lamp('SUN',(-8,7,9),(0,0,0),4.15,'ffedd1',.075)
    lamp('AREA',(2,-5,13),(9,-8,0),1630,'fff2dd',9)
    lamp('AREA',(17,-12,9),(10,-7,0),690,'fff4e9',9)
else:
    lamp('SUN',(-8,7,9),(0,0,0),0.25,'8193ff',.18)
    lamp('AREA',(2,-5,13),(9,-8,0),222,'7393ff',9)
    lamp('AREA',(17,-12,9),(10,-7,0),131,'659bff',10)
def window(x,w):
    # open to a miniature skyline
    box(x,0,.49,w,.24,.98,cream)
    box(x,-.1,1,w+.15,.48,.12,ivory,.026)
    for u in [-1,1]:box(x+u*w*.5,0,2.38,.115,.23,2.86,ivory)
    for i in range(1,4):box(x-w*.5+i*w/4,0,2.45,.075,.125,2.9,ivory)
    box(x,0,2.88,w,.13,.08,ivory)
    for i in range(6):box(x,-.12,3.8-.1*i,w+.07,.16,.046,'f2e3ca',.006,(.28,0,0))
    box(x,-.05,3.91,w+.24,.35,.29,oak)
def room():
    # maple planks
    box(10,-8,-.157,22,18,.24,'c1a07e')
    for i in range(34):
        left=-rf(.2,4.4)
        while left<21:
            w=rf(2.85,5.25)
            box(left+w/2,-.26-.52*i,-.041,w-.009,.513,.08,ch(['dfb68a','e9c89f','e3bd93','efcda3','e9c196','ebc59a','e4c198']),.007)
            left+=w
    box(10,.02,.09,21,.29,.2,oak)
    for l,r in [(-.1,1.23),(5.15,6.45),(10.36,12.08),(15.0,20.1)]:
        box((l+r)/2,.05,2,r-l,.27,4,cream)
    for x,w in [(3.19,3.92),(8.405,3.91),(13.54,2.92)]:window(x,w)
    before=set(sc.objects)
    # skyline beyond the windows
    bg=box(10,6,-1,50,.12,10,'c1e1f4!',0)
    bg.visible_shadow=False
    for i in range(25):
        x=i-.2
        y=rf(2.6,4.15)
        h=rf(1.7,3.12)
        tower=box(x,y,h/2-2.85,rf(.65,1.45),.61,h,ch(['c7dce4!','afcad9!','a8c9d9!','b8d5e0!','d3e2e7!']))
        tower.visible_shadow=False
        for j in range(3):
            for k in range(3):
                box(x-.24+j*.24,y-.32,h-3.1-k*.4,.116,.01,.217,'d4e5e9!',0)
        ball(x,1.6,.15,.65,.45,rf(.3,.9),ch(['a7ca75','95b96a','c5dc86','7ba772']))
    for ob in set(sc.objects)-before: ob.hide_render=night
    # back wall details
    shelf(.61,-.32,0,4,1)
    plant(.63,-.29,2.96,.5,'e88b5d')
    for x,q in [(1.74,.44),(4.77,.5),(6.97,.45),(9.97,.5),(14.43,.5)]:plant(x,-.15,1.055,q,ch([cream,pink]))
    # clock
    cyl(5.8,-.145,2.36,.51,.12,walnut,.025,rot=(pi/2,0,0))
    cyl(5.8,-.215,2.36,.46,.03,ivory,rot=(pi/2,0,0))
    for i in range(12):
        t=i*pi/6
        ball(5.8+.375*sin(t),-.24,2.36+.375*cos(t),.021,.014,.025,dark)
    for p in [(-.23,.12),(.16,.29)]:rod((5.8,-.25,2.36),(5.8+p[0],-.25,2.36+p[1]),.023,dark)
    # colored sticky notes and diagrams
    box(17.2,-.125,2.055,3.83,.12,2.47,oak,.045)
    box(17.2,-.198,2.055,3.69,.041,2.31,white)
    box(17.2,-.26,.94,3.7,.18,.066,sand)
    for i in range(3):
        for j in range(3-i%2):
            box(15.74+.39*i,-.226,2.73-j*.43,.306,.022,.325,[yellow,pink,'94cfc0'][i],.01,(0,rf(-.16,.16),0))
    for i in range(5):
        h=[.32,.63,.54,.91,1.16][i]
        box(17.42+i*.303,-.229,1.44+h/2,.205,.02,h,[teal,teal,teal,orange,orange][i])
    for i in range(5):
        box(15.8+i*.58,-.234,1.29,.35,.013,.043,grey)
    for i in range(3):box(16+i*.35,-.3,1,.29,.06,.055,[pink,teal,dark][i])
    plant(10.94,-.7,0,1.1,ivory,True)
    plant(.33,-2.62,0,1.25,ivory,True)
    plant(19.67,-1,0,1.43,ivory,True)
room()
for i,x in enumerate([2.24,5.77,9.3]):desk(x,4.38,i)
desk(3.28,9.89,3,True)
desk(9.02,9.89,4,True)
# Conference room
partition(11.57,2.52,6.21)
rug(15.85,depth(4.767),7.27,5.69,'99bfb2','cee1d6')
for x in [14.03,17.42]:
    chair(x,depth(4.29,1.16),pine)
x,y=15.725,depth(4.985,1.16)
table(x,y,5.31,2.22,1.16,'e9b483',walnut)
plant(x,y+.017,1.16,.397,cream)
for t in [-1,1]:
    paper(x+t*1.52,y-.095,1.163,ivory,-t*.21)
    box(x+t*1.145,y-.105,1.19,.045,.434,.049,slate,.01,.22)
    mug(x+t*2.00,y-.14,1.16,ch([teal,ivory,pink]))
    box(x+t*.69,y-.41,1.186,.31,.33,.041,ch([pink,yellow]),.012,.23)
# Lounge
rug(15.96,depth(10.03),7.4,6.45,'dca26f','f5cf9f')
couch(15.555,9.54)
plant(19.665,depth(11.624),0,1.42,ivory,True)
behind = set(sc.objects)
standinglamp(12.596,depth(9.136),2.788)
# book stacks & plants at the midpoint. Open walkway at center.
shelf(1.619,depth(8.676),0,2,3)
stack(.7,depth(8.65),1.525,3,1.23)
plant(1.508,depth(8.646),1.527,.504,pink)
plant(.452,depth(10.378),0,1.111,ivory,True)
# globe
globe(2.632,depth(8.671),1.514)
# low divider and cabinets
cabinet(10.341,depth(8.516),2.968)
books(10.121,depth(8.534),1.575,.616,.578)
plant(11.303,depth(8.475),1.576,.62,ivory)
# blue folders
for j in range(5):
    x=9.14+.145*j
    box(x,depth(8.53),1.917,.129,.464,.68,ch([teal,slate,blue]),.013)
    box(x,depth(8.53)-.241,1.944,.074,.026,.284,ivory)
    ball(x,depth(8.53)-.26,1.754,.031,.023,.031,black)
plant(5.85,depth(9.53),0,1.27,ivory,True)
lowwall(6.103,9.633,12.332,1.354)
lowwall(11.902,8.282,12.332,1.354)
# desk accessories
plant(11.313,depth(11.928),0,.677,'df8f61')
plant(12.604,depth(11.685),0,.811,ivory)

foreground(behind)
if not night:
    sc.render.filepath=os.getenv('DEST','office.webp')
    render_room()
    sys.exit(0)

# Midnight-blue horizon, tiny lit windows and a crescent over the city.
outside(10,1.3,8,35,6,glow('152755'))
for i in range(90):
    v=rf(.08,1.53)
    x=rf(1,15)
    k=rf(.014,.032)
    outside(x,v,7.3,k,k,glow(ch(['92b7ff','c7d7ff','fff6d0']),2))
def moon(x,v,r,layer,color):
    b=ball(x,layer,(T-v-s*layer)/c,r,r,r,color)
    b.visible_shadow=False
moon(8.91,.73,.265,6.6,glow('ffedbf',3.2))
moon(9.025,.635,.252,6.16,glow('152755'))
for layer,start in [(4.8,0.64),(2.6,.90)]:
    x=0
    while x<16:
        w=rf(.46,1.15)
        top=rf(start,1.54)
        if abs(x-9)<1:top+=.36
        base=ch(['253568','1d2b57','344675']) if layer>3 else ch(['0e1831','192344','111b34'])
        outside(x,top+1.6,layer,w,3.2,glow(base))
        if rf(0,1)<.25:outside(x,top-.041,layer-.08,w*.43,.097,glow(base))
        for j in range(int(w/.152)):
            for k in range(5):
                if rf(0,1)<.48:
                    col=ch(['fed990','618cc1','869de6','fcb766','5177c0','fff2cb'])
                    outside(x-w/2+.102+j*.15,top+.138+k*.185,layer-.13,.067,.08,glow(col,0.82))
        x+=w+.036
# Midnight-blue wall and dark clock surround.
for obj in sc.objects:
    if obj.type=='MESH' and abs(obj.location.y-.05)<.002 and obj.location.z==2:
        obj.material_slots[0].material=mat('263653')
# A few amber pendants over the long counter and meeting table.
def pendant(x,v,layer):
    y=depth(v,layer)
    rod((x,y,layer+.18),(x,y,layer+4),.024,'303440')
    cyl(x,y,layer+.18,.115,.22,'bd8451~')
    cyl(x,y,layer,.395,.32,'34435e',.035,.162)
    cyl(x,y,layer-.16,.371,.038,glow('ffbb73',5),.016)
    ball(x,y,layer-.17,.13,.13,.089,glow('ffe1a4',5))
    lamp('AREA',(x,y,layer-.27),(x,y-.5,.2),20,'ffa962',.57)
for i in (1.15, 6.46, 10.58, 15.09, 19.24):
    pendant(i,.56,3.89)
for x,v,side in [(2.24,4.38,1),(5.77,4.38,-1),(9.30,4.38,-1),(3.28,9.89,1),(9.02,9.89,-1)]:
    y=depth(v+.39,1.16)
    lamp('AREA',(x+side*.65,y-.435,1.91),(x,y+.6,1.22),8,'72bfff',.94)
for x,v,size,power in [(2.5,4.32,2.7,66),(8.64,4,2.8,83),(15.65,4.89,3.5,131),
                       (2.9,9.76,2.5,86),(9.52,10.07,2.6,75),(16.49,10.54,2.25,69)]:
    y=depth(v,1.15)
    light=lamp('AREA',(x-.4,y+.15,4.64),(x,y,.6),power*.68,'ffb566',size)
    light.data.spread=radians(57)
def desk_light(x,y,z):
    cyl(x,y,z+.04,.204,.082,'41414a',.02)
    rod((x,y,z+.08),(x,y,z+.73),.035,'b79158~')
    cyl(x,y,z+.9,.344,.4,glow('ffc36f',2.45),.026,.218)
    cyl(x,y,z+1.103,.216,.031,'8b704b~',.014)
    lamp('AREA',(x,y,z+.67),(x,y-.4,z),14,'ffaf58',.45)
behind = set(sc.objects)
desk_light(1.09,depth(8.60),1.52)
desk_light(10.876,depth(8.498),1.588)
foreground(behind)
lamp('AREA',(17.6,-1.7,2.94),(17.16,-.5,1.855),11,'ffad4b',2.0)
lamp('AREA',(18.7,depth(8.18)-.83,2.38),(18.7,depth(8.18),1.55),6,'ffaf64',.57)
render_room()
