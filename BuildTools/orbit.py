"""Orbit Station. Run once with NIGHT=0 and once with NIGHT=1 using Python + bpy."""
from pathlib import Path
from miniature import *

night = os.getenv('NIGHT') == '1'
name = 'orbit-night.webp' if night else 'orbit.webp'
sc.render.filepath = os.getenv('DEST', str(Path(__file__).resolve().parents[1]/'Web'/'assets'/name))
sc.cycles.samples = int(os.getenv('SAMPLES', 10))
sc.render.resolution_x = int(os.getenv('SIZE', 2100))
sc.render.resolution_y = round(sc.render.resolution_x*.64)
frost, shell, steel, carbon, marine = 'eaf3ff','ccd8ea','899bbe','1e2c47','456b95'
tangerine = 'ff863f'
ice = glow('68eeff', 3 if night else 2)
gold = glow('ff9a37', 3)
sky.inputs[0].default_value = rgb('658bde' if night else 'cedfff')
sky.inputs[1].default_value = .18 if night else .62
lamp('SUN',(-8,3,11),(0,0,0),.34 if night else 2.4,'819aff' if night else 'fff6ed',.18)
lamp('AREA',(6,-7,11),(8,-6,0),260 if night else 940,'71aaff' if night else 'e9ffff',10)
lamp('AREA',(18,-8,8),(15,-9,0),150 if night else 485,'8079f7' if night else 'ffe0c4',8)

def world(x,v,d,r,colors):
    # Noise strata from the ocean to the upper clouds, with a bright limb.
    m=bpy.data.materials.new('Atmosphere')
    m.use_nodes=True
    nodes=m.node_tree.nodes
    wire=m.node_tree.links.new
    def ramp(colors):
        node=nodes.new('ShaderNodeValToRGB')
        stops=node.color_ramp.elements
        stops[0].color=rgb(colors[0][1])
        stops[1].color=rgb(colors[-1][1])
        for pos,color in colors[1:-1]:
            stops.new(pos).color=rgb(color)
        return node
    tex=nodes.new('ShaderNodeTexNoise')
    tex.inputs['Scale'].default_value=6.7
    tex.inputs['Detail'].default_value=7
    tex.inputs['Roughness'].default_value=.63
    tex.inputs['Distortion'].default_value=.36
    land=ramp(colors)
    wire(tex.outputs['Fac'],land.inputs[0])
    facing=nodes.new('ShaderNodeLayerWeight')
    facing.inputs['Blend'].default_value=.5
    rim=ramp([(0,'000000'),(.58,'000000'),(.88,'5ebfff'),(1,'f8ffff')])
    wire(facing.outputs['Facing'],rim.inputs[0])
    add=nodes.new('ShaderNodeMixRGB')
    add.blend_type='ADD'
    add.inputs[0].default_value=1
    wire(land.outputs[0],add.inputs[1])
    wire(rim.outputs[0],add.inputs[2])
    light=nodes.new('ShaderNodeEmission')
    light.inputs[1].default_value=1.1 if night else 1.65
    wire(add.outputs[0],light.inputs[0])
    wire(light.outputs[0],nodes['Material Output'].inputs[0])
    ob=ball(x,d,(T-v-s*d)/c,1,1,1,m)
    ob.scale=(r,r,r)
    ob.visible_shadow=False
    ob.modifiers.new('Smooth horizon','SUBSURF').render_levels=3

outside(10,1,21,30,8,glow('090f2f' if night else '142659'))
for _ in range(310):
    q=rf(.004,.035)
    outside(rf(0,20),rf(-.1,2.4),20,q,q,glow(ch(['8bdcff','fff8dc','ffdacb']),2.8))
world(5.5,5.75,10,5.65,[(0,'071b61'),(.37,'133b96'),(.46,'1d88cf'),(.51,'68d5dc'),
    (.52,'42b793'),(.55,'77bd7c'),(.57,'d1d49f'),(.59,'ceedff'),(1,'ffffff')])
world(15.85,.85,10,.64,[(0,'d63854'),(.42,'ef6953'),(.54,'ffae56'),(1,'fff9ae')])
def ringpoint(t):
    x=15.85+1.25*cos(t)
    v=.85+.24*sin(t)-.29*cos(t)
    d=10-1.08*sin(t)
    return x,d,(T-v-s*d)/c
for i in range(58):
    rod(ringpoint(i*pi/29),ringpoint((i+1)*pi/29),.032,glow('ffbc78',2.2))

# Observation gallery and pressure ribs.
box(10,.02,.28,21,.45,.56,carbon)
box(10,0,.58,21,.72,.21,shell,.07)
box(10,-.23,.29,21,.03,.046,ice)
for x in [.12, 1.04, 10.36, 11.46, 13.1, 18.53,19.74]:
    box(x,.02,2.1,.31,.53,4.2,carbon,.085)
    box(x,-.25,2.1,.255,.144,4,shell,.07)
    box(x,-.326,2.5,.055,.014,2.5,ice)
    box(x,-.2,.89,.49,.59,.63,steel,.089)
    box(x,-.45,.8,.485,.127,.106,tangerine,.024)

# Brushed floor tiles and inlaid runway lights.
box(10,-8,-.165,22,18,.24,carbon)
for i in range(11):
    for j in range(12):
        x,y=2*i,-1.55*(j+.5)
        box(x,y,-.066,1.98,1.53,.125,ch(['abbdd6','b5c5dc','b0c1db']),.035)
        for t in [-.84,.84]:
            box(x+t,y+.635,.001,.12,.046,.008,steel,.003)
for y in [depth(6.57),depth(12.54)]:
    box(10,y,.01,21,.27,.024,marine,.008)
    for i in range(15):
        box(.23+i*1.41,y,.028,1.26,.075,.016,ice,.005)
for x, v, w, h in [(5.77,4.56,10.75,4.61),(15.75,4.59,7.88,4.97),
                     (3.17,10.1,4.86,6.57),(9,10.1,4.87,6.57),(15.84,10.1,7.89,6.57)]:
    y=depth(v)
    for q,f,col in [(0,.02,carbon),(.08,.036,steel),(.16,.047,marine)]:
        box(x,y,f,w-q,h-q,.034,col,.015)
    for j in [-1,1]:
        for k in [-1,1]:
            box(x+j*(w/2-.68),y+k*(h/2-.23),.073,.82,.055,.018,ice,.008)

def platform(x,y,w,d):
    box(x,y,.147,w*.67,d*.58,.18,carbon,.08)
    box(x,y,.56,w*.58,d*.45,.82,shell,.135)
    for z,col in [(.22,steel),(.28,ice),(.8,tangerine)]:
        box(x,y,z,w*.586,d*.46,.059,col,.021)
    for z,col,h in [(.96,carbon,.16),(1.05,ice,.045),(1.108,frost,.116)]:
        box(x,y,z,w,d,h,col,.05)
    for side in [-1,1]:
        box(x+side*(w*.5-.24),y,1.175,.21,d-.14,.027,tangerine,.012)
    lamp('AREA',(x,y-.35,.85),(x,y-1.19,0),7 if night else 5,'31c5ff',1)

def panel(x,y,z,w):
    box(x,y,z,w,.16,.72,carbon,.06)
    for i in range(8):
        h=rf(.11,.46)
        box(x+w*(-.39+i*.062),y-.09,z-.2+h/2,w*.039,.04,h,ice,.006)
    for i in range(3):
        box(x+w*.28,y-.09,z-.15+i*.16,w*.235,.03,.065,[gold,ice,ice][i],.01)

def habitat(x,y,z,q):
    plant(x,y,z,q,shell)
    cyl(x,y,z+.275*q,.356*q,.072*q,tangerine,.01)
    cyl(x,y,z+.502*q,.36*q,.025*q,ice,.01)

for i,(x,v) in enumerate([(2.24,4.38),(5.77,4.38),(9.3,4.38),(3.28,9.89),(9.02,9.89)]):
    y=depth(v+.39,1.16)
    chair(x,y+1.57,marine)
    platform(x,y,3.27 if i<3 else 4.47,1.85)
    side=[1,-1,-1,1,-1][i]
    monitor(x+side*(1.09 if i<3 else 1.4),y+.355,1.16,-side*.67,['code','code','chart','chart','check'][i])
    keyboard(x,y-.3,1.16)
    mug(x-side*1.03,y-.42,1.16,[tangerine,carbon,frost,marine,tangerine][i])
    habitat(x-side*1.1,y+.3,1.16,.41)
    if i>=3:
        for j in range(3):
            cyl(x-side*1.68,y-.38+.35*j,1.48,.13,.61,steel,.022)
            cyl(x-side*1.68,y-.38+.35*j,1.79,.138,.08,[gold,ice,ice][j])

# Flight deck and a holographic navigational sphere.
x,y=15.725,depth(4.985,1.16)
for u in [14.03,17.42]:
    chair(u,depth(4.29,1.16),marine)
for u,rot in [(12.62,-1.34),(18.84,1.34)]:
    chair(u,depth(5.22,1.16),marine,rot)
platform(x,y,5.31,2.22)
cyl(x,y,1.214,.602,.1,carbon)
cyl(x,y,1.271,.503,.03,ice)
ball(x,y,1.93,.461,.461,.461,'196398!')
for j in range(7):
    z=(j-3)*.116
    cyl(x,y,1.93+z,(.48**2-z**2)**.5,.019,ice,.002)
for side in [-1,1]:
    box(x+1.39*side,y-.34,1.21,.86,.61,.082,marine,.032,.15*side)
    mug(x+2*side,y-.14,1.163,tangerine)
    habitat(x+side*2.06,y+.58,1.163,.42)

def rack(x,v,w):
    y=depth(v)
    box(x,y,.74,w,.97,1.48,shell,.14)
    box(x,y-.47,.75,w-.2,.09,1.12,carbon,.04)
    for i in range(4):
        box(x,y-.515,.38+.24*i,w-.33,.09,.16,marine,.034)
        box(x-.39*w,y-.573,.38+.24*i,.156,.03,.049,gold if i==0 else ice)
    box(x,y,1.473,w+.06,1.01,.108,steel,.044)
    return y

y=rack(1.63,8.57,3.1)
for x in [.54,1.22,1.9,2.58]:
    habitat(x,y,1.54,.59)
box(1.63,y,2.925,3,.72,.15,frost,.051)
box(1.63,y,2.84,2.86,.65,.061,ice,.025)
for x in [.26,3]:
    rod((x,y,1.5),(x,y,2.89),.044,steel)
lamp('AREA',(1.63,y,2.79),(1.63,y,1.3),12,'84ffe2',1.85)
y=rack(10.21,8.48,2.79)
panel(10.21,y,2.06,2.42)
for x in [9.25,11.1]:
    cyl(x,y,1.7,.095,.33,carbon)
for x in [5.96,11.87]:
    y=depth(10.89)
    box(x,y,.52,.33,4.5,1.1,shell,.123)
    box(x,y,1.03,.39,4.52,.113,carbon,.048)
    box(x,y,1.105,.125,4.31,.038,ice)
for x,v,q in [(.35,10.61,1.12),(5.91,9.31,1.07),(12.48,11.7,.92),(19.56,11.58,1.26),
              (19.49,3.1,1.19),(.3,3.1,1.14)]:
    habitat(x,depth(v),0,q)
panel(11.71,-.48,2.55,2.05)

# Change the lounge upholstery and galley trim to match the station.
before=set(sc.objects)
couch(15.55,9.54)
espresso(18.9,depth(8.186))
upholstery={'68977d':carbon,'88b594':marine,'a1c6a6':'6f9ccd',oak:shell,honey:steel,walnut:carbon}
for ob in set(sc.objects)-before:
    col=ob.material_slots[0].material.name
    if col in upholstery:
        ob.material_slots[0].material=mat(upholstery[col])
for x,v in [(2.32,4.42),(6.13,4.33),(9.48,4.4),(15.82,4.92),(3.1,9.78),(9.48,9.87),(15.63,10.5)]:
    y=depth(v,1.2)
    lamp('AREA',(x-.56,y,4.9),(x,y,.85),72 if night else 28,'ffc48a',2.6).data.spread=radians(61)
sc.cycles.max_bounces = 3
sc.cycles.diffuse_bounces = 2
# Stars are only scenery. The station lights provide the interior illumination.
for m in bpy.data.materials:
    if m.name.startswith(('After hours', 'Atmosphere')):
        m.cycles.emission_sampling = 'NONE'
bpy.ops.render.render(write_still=True)
