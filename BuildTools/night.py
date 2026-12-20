"""Orthographic office miniature. All measurements in scene units."""
import bpy, math, random, os, sys
from math import sin, cos, pi, radians
from mathutils import Vector
from functools import lru_cache
random.seed(81)
ch=random.choice
rf=random.uniform
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene
sc.render.engine='CYCLES'
sc.cycles.samples=int(os.getenv("SAMPLES",22))
sc.cycles.use_denoising=True
sc.cycles.max_bounces=5
sc.cycles.diffuse_bounces=3
sc.cycles.glossy_bounces=2
sc.cycles.transparent_max_bounces=12
sc.render.threads_mode='FIXED'
sc.render.threads=4
sc.render.resolution_x=int(os.getenv("SIZE",2500))
sc.render.resolution_y=round(sc.render.resolution_x*.64)
sc.render.resolution_percentage=100
sc.view_settings.view_transform='AgX'
sc.view_settings.look='AgX - Medium High Contrast'
sc.view_settings.exposure=0.1
sc.render.image_settings.file_format='PNG'
sc.render.filepath=os.getenv('DEST','office-night.webp')
if sc.render.filepath.endswith('webp'):
    sc.render.image_settings.file_format='WEBP'
    sc.render.image_settings.quality=94
sc.world=bpy.data.worlds.new("Sky")
sc.world.use_nodes=True
sky=sc.world.node_tree.nodes['Background']
sky.inputs[0].default_value=(.095,.165,.42,1)
sky.inputs[1].default_value=.24
a=radians(40)
s,c=sin(a),cos(a)
T=2.52
def depth(v,z=0):return (T-v-c*z)/s
bpy.ops.object.camera_add(location=(10,depth(6.4)-c*35, s*35),rotation=(pi/2-a,0,0))
sc.camera=bpy.context.object
sc.camera.data.type='ORTHO'
sc.camera.data.ortho_scale=20
def rgb(col):
    return [((int(col[i:i+2],16)/255+.055)/1.055)**2.4 for i in [0,2,4]]+[1]
@lru_cache(None)
def mat(col):
    if isinstance(col,bpy.types.Material):return col
    m=bpy.data.materials.new(str(col));m.use_nodes=True
    p=m.node_tree.nodes['Principled BSDF']
    color=rgb(col.strip('!~'))
    p.inputs['Base Color'].default_value=color
    p.inputs['Roughness'].default_value=.49
    if col.endswith('!'):
        p.inputs['Emission Color'].default_value=color
        p.inputs['Emission Strength'].default_value=1.6
    if col.endswith('~'):
        p.inputs['Metallic'].default_value=.6
        p.inputs['Roughness'].default_value=.28
    return m
def pane():
    m=bpy.data.materials.new('glass');m.use_nodes=True
    ns=m.node_tree.nodes; tr=ns.new('ShaderNodeBsdfTransparent')
    mix=ns.new('ShaderNodeMixShader')
    mix.inputs[0].default_value=.095
    p=ns['Principled BSDF'];p.inputs['Base Color'].default_value=rgb('9dc9ce')
    m.node_tree.links.new(tr.outputs[0],mix.inputs[1])
    m.node_tree.links.new(p.outputs[0],mix.inputs[2])
    m.node_tree.links.new(mix.outputs[0],ns['Material Output'].inputs[0])
    return m
glass=pane()
# Efficient shared geometry
def link(mesh,pos,col,rot=0):
    ob=bpy.data.objects.new('part',mesh)
    sc.collection.objects.link(ob)
    ob.location=pos
    if isinstance(rot,tuple): ob.rotation_euler=rot
    else: ob.rotation_euler.z=rot
    if not mesh.materials:mesh.materials.append(None)
    ob.material_slots[0].link='OBJECT';ob.material_slots[0].material=mat(col)
    return ob
import bmesh
@lru_cache(None)
def solid(dims,bevel,kind):
    mesh=bpy.data.meshes.new('solid')
    bm=bmesh.new()
    if kind=='box':
        bmesh.ops.create_cube(bm,size=1)
        for v in bm.verts:v.co=Vector([a*b for a,b in zip(v.co,dims)])
    if kind=='cyl':
        r1,r2,z=dims
        bmesh.ops.create_cone(bm,cap_ends=True,cap_tris=False,segments=40,radius1=r1,radius2=r2,depth=z)
    if kind=='sphere':
        bmesh.ops.create_uvsphere(bm,u_segments=20,v_segments=12,radius=1)
        for v in bm.verts:v.co=Vector([a*b for a,b in zip(v.co,dims)])
    if bevel>0:
        bmesh.ops.bevel(bm,geom=list(bm.edges)+list(bm.verts),offset=bevel,profile=.5,segments=8,affect='EDGES',clamp_overlap=True)
    for f in bm.faces:
        f.smooth=kind=='sphere' or (kind=='cyl' and abs(f.normal.z)<.999)
    bm.to_mesh(mesh)
    bm.free()
    return mesh
def box(x,y,z,w,d,h,col,b=.018,rot=0):
    return link(solid((w,d,h),min(b,min(w,d,h)*.47),'box'),(x,y,z),col,rot)
def cyl(x,y,z,r,h,col,b=.01,r2=None,rot=0):
    return link(solid((r,r2 or r,h),min(b,h*.45,r*.4),'cyl'),(x,y,z),col,rot)
def ball(x,y,z,w,d,h,col,rot=0):
    return link(solid((w,d,h),0,'sphere'),(x,y,z),col,rot)
def rod(p1,p2,r,col,r2=None):
    v=Vector(p2)-Vector(p1)
    ob=cyl(*((Vector(p1)+Vector(p2))*.5),r,v.length,col,.004,r2)
    ob.rotation_euler=v.to_track_quat('Z','Y').to_euler()
    return ob
def lamp(typ,pos,target,power,col,size):
    data=bpy.data.lights.new('Light',typ)
    data.energy=power
    data.color=rgb(col)[:3]
    if typ=='AREA':data.shape='DISK';data.size=size
    if typ=='SUN':data.angle=size
    ob=bpy.data.objects.new("Light",data)
    sc.collection.objects.link(ob)
    ob.location=pos
    ob.rotation_euler=(Vector(target)-Vector(pos)).to_track_quat('-Z','Y').to_euler()
    return ob
lamp('SUN',(-8,7,9),(0,0,0),0.25,'8193ff',.18)
lamp('AREA',(2,-5,13),(9,-8,0),222,'7393ff',9)
lamp('AREA',(17,-12,9),(10,-7,0),131,'659bff',10)
ivory='fff9ed';cream='f2ebdd'; white='ffffff';sand='d5bc9b'; oak='e8b47d'; honey='ca8c59'; walnut='905838'
teal='388e88';pine='2c5d5c'; sage='91b59b'; jade='5aa999'; pink='e28d73'; orange='f4a54a'; yellow='ffc75b'; black='2b3945'; dark='1b2b35'; slate='506275';grey='9cabb2';blue='6098c3'
bookcols=[teal,slate,pink,ivory,'e8ac55',jade,'e17351','86b5d3','efc884',cream,'7582a7']
def plant(x,y,z,q=1,clay=ivory,tall=False):
    # ceramic planter with overlapping arcing sprays and gently tilted leaves
    cyl(x,y,z+.25*q,.263*q,.5*q,clay,.044*q,.347*q)
    cyl(x,y,z+.494*q,.354*q,.07*q,clay,.016*q)
    cyl(x,y,z+.536*q,.318*q,.019*q,'664632')
    colors=ch([['277250','45974c','509c5b','79b758','80b75a','36733d'],['388b63','57984d','2d7751','5c9b57','82b34b','82bd66']])
    for i in range(16):
        t=i*2.39
        f=i/16
        reach=rf(.34,.61)*(1-f*.77)
        h=.27+f*(1.15 if not tall else 1.78)+rf(-.11,.11)
        px,py,pz=x+q*reach*cos(t),y+q*reach*sin(t),z+q*(h+.52)
        rod((x,y,z+.5*q),(px,py,pz),.014*q,colors[0])
        length=q*rf(.33,.48)
        leaf=ball(px,py,pz,q*rf(.12,.2),q*.066,length,ch(colors))
        direc=Vector((cos(t),sin(t),.1+f*1.35))
        leaf.rotation_euler=direc.to_track_quat('Z','Y').to_euler()
        leaf.rotation_euler.rotate_axis('Z',rf(-.9,.9))
def books(x,y,z,w,h=.55):
    i=0
    while i<w-.09:
        b=rf(.085,.18);k=rf(.77,1.08)*h
        col=ch(bookcols)
        box(x+i+b*.5,y,z+k/2,b-.004,.34,k,col,.012)
        if random.random()>.3:
            box(x+i+b*.5,y-.173,z+k*.76,b*.8,.012,.02,cream,.003)
        i+=b
def stack(x,y,z,n=3,q=1):
    for i in range(n):
        rot=rf(-.15,.15)
        box(x,y,z+q*(.044+i*.09),.55*q,.38*q,.088*q,ch(bookcols),.012,rot)
        box(x,y-.01,z+q*(.044+i*.09),.53*q,.385*q,.057*q,'f9ecd4',.003,rot)
def shelf(x,y,z,n=3,cols=2):
    w=cols*1.05
    box(x,y+.21,z+n*.36,w,.09,n*.72,honey)
    for i in range(n+1):box(x,y,z+.04+i*.72,w+.12,.6,.085,oak)
    for i in range(cols+1):box(x-w/2+i*1.05,y,z+.36*n,.075,.53,.72*n,oak)
    for i in range(cols):
        for j in range(n):
            xp=x-w/2+i*1.05
            zp=z+j*.72+.085
            opt=random.random()
            if opt<.67:books(xp+.065,y-.09,zp,rf(.55,.93))
            elif opt<.83:stack(xp+.46,y-.04,zp,4,1.15)
            else:
                box(xp+.525,y-.02,zp+.22,.83,.47,.44,ch([sage,slate,cream]),.03)
                box(xp+.525,y-.26,zp+.26,.235,.03,.067,walnut)
def mug(x,y,z,col=ivory,q=1):
    cyl(x,y,z+.126*q,.119*q,.25*q,col,.016*q,.126*q)
    cyl(x,y,z+.25*q,.105*q,.008,'6c4221')
    ball(x+.13*q,y,z+.145*q,.069*q,.033*q,.077*q,col)
def paper(x,y,z,col='f9f9ee',rot=0):
    box(x,y,z+.012,.42,.55,.022,col,.007,rot)
    for i in range(4):
        t=.142-i*.068
        box(x-sin(rot)*t,y+cos(rot)*t,z+.025,.29,.012,.005,grey,.001,rot)
def rug(x,y,w,d,col,border):
    box(x,y,.017,w,d,.039,col,.019)
    for u in (-1,1):
        for v in (.105,.16):
            box(x+u*(w*.5-v),y,.038,.023,d-2*v,.006,border,.001)
            box(x,y+u*(d*.5-v),.038,w-2*v,.023,.006,border,.001)
    for j in range(int(w/.09)):
        for t in [-1,1]:box(x-w*.5+j*.09+.06,y+t*(d*.5+.04),.016,.053,.13,.025,border)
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
    for ob in set(sc.objects)-before: ob.hide_render=True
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
def chair(x,y,color='597588',turn=0):
    def p(l,d,h):return x+l*cos(turn)-d*sin(turn),y+d*cos(turn)+l*sin(turn),h
    cyl(x,y,.41,.075,.63,slate)
    for i in range(5):
        t=i*2*pi/5
        a,b=x+.46*sin(t),y+.46*cos(t)
        rod((x,y,.18),(a,b,.115),.052,slate)
        ball(a,b,.083,.086,.084,.085,dark)
    box(*p(0,0,.76),1.26,.98,.25,color,.13,turn)
    box(*p(0,.5,1.3),1.31,.24,1.35,color,.12,turn)
    box(*p(0,.38,1.4),1.14,.11,.95,color,.06,turn)
    for i in [-1,1]:
        box(*p(i*.61,0,.98),.115,.11,.45,slate,.015,turn)
        box(*p(i*.62,-.04,1.15),.145,.67,.097,color,.04,turn)
def monitor(x,y,z,rot,screen='code'):
    def p(l,d,h):return x+l*cos(rot)-d*sin(rot),y+d*cos(rot)+l*sin(rot),z+h
    box(*p(0,0,.033),.66,.47,.06,slate,.03,rot)
    box(*p(0,.03,.26),.125,.13,.46,slate,.012,rot)
    box(*p(0,0,.85),1.39,.102,1.01,black,.048,rot)
    box(*p(0,-.055,.865),1.269,.014,.85,'194363!',.006,rot)
    box(*p(0,-.067,1.24),1.255,.008,.072,'394961',.001,rot)
    for i in range(3):box(*p(-.557+i*.067,-.076,1.24),.036,.01,.036,[pink,yellow,jade][i]+'!',.003,rot)
    if screen=='code':
        box(*p(-.49,-.067,.834),.26,.008,.743,'2b4762',.001,rot)
        for i in range(8):
            box(*p(-.49,-.075,1.123-i*.074),.16,.009,.021,'5e90a8!',.001,rot)
            m=-.28+[0,.09,.16,.12][i%4]
            for j in range(3):
                w=rf(.045,.224)
                box(*p(m+w/2,-.073,1.122-i*.079),w,.01,.028,ch(['76ddae!','79cfea!','cb8ce7!','f0ab77!']),.001,rot);m+=w+.035
    elif screen=='chart':
        for i in range(7):
            h=[.13,.21,.19,.32,.41,.38,.54][i]
            box(*p(-.46+i*.152,-.071,.55+h/2),.097,.01,h,['6cccca!','809be4!'][i%2],.001,rot)
    else:
        for i in range(4):
            box(*p(-.47,-.07,1.073-i*.154),.068,.011,.068,'f3896a!' if i==3 else '71d7b6!',.001,rot)
            box(*p(-.045,-.07,1.073-i*.154),.62,.011,.035,'80b9dc!',.001,rot)
def keyboard(x,y,z):
    box(x,y,z+.04,.96,.371,.082,'495663',.038)
    for i in range(3):
        for j in range(11):
            box(x-.408+.082*j,y+.12-.078*i,z+.085,.07,.066,.025,'bdcdd2',.006)
    box(x,y-.11,z+.085,.41,.051,.025,cream,.008)
    ball(x+.68,y,z+.072,.098,.175,.057,cream)
def table(x,y,w,d,h=1.16,col=oak,legs=ivory):
    box(x,y,h-.108,w,d,.19,honey,.06)
    box(x,y,h-.068,w+.017,d+.016,.135,col,.05)
    for u in [-1,1]:
        for v in [-1,1]:
            box(x+u*(w/2-.19),y+v*(d/2-.22),(h-.15)*.5,.15,.15,h-.15,legs,.03)
def desk(x,v,i,wide=False):
    w=4.47 if wide else 3.27
    y=depth(v+.39,1.16)
    chair(x,y+1.57,['637c97','72678d','587582',teal,'7c8b93'][i])
    table(x,y,w,1.85,col='edc096' if not wide else 'efc697')
    # drawers, monitor, task gear
    a=[1,-1,-1,1,-1][i]
    b=x+a*(w*.5-.51)
    box(b,y-.095,.5,.884,1.53,.96,ivory,.046)
    for j in range(3):
        box(b,y-.864,.22+.304*j,.813,.073,.278,'eee5d9',.013)
        box(b,y-.92,.28+.304*j,.21,.043,.039,'867367')
    dx=1.32 if wide else 1.082
    monitor(x+a*dx,y+.355,1.16,-a*.67,['code','code','chart','chart','check'][i])
    keyboard(x,y-.3,1.16)
    if i==0:
        plant(x-1.19,y+.175,1.16,.35,ivory)
        mug(x-.93,y-.426,1.16,teal,1.13)
    if i==1:
        mug(x+1.21,y-.18,1.16,pink)
        paper(x+1.11,y+.43,1.16,ivory,.13)
    if i==2:
        plant(x+1.23,y+.23,1.16,.395,'f2a149')
        stack(x+1.10,y-.45,1.16,2,.97)
    if i==3:
        stack(x-1.66,y+.144,1.16,5,1.25)
        stack(x-1.11,y-.44,1.16,3,1)
        paper(x+1.26,y-.49,1.16,ivory,.24)
        mug(x-.83,y+.22,1.16,teal)
        plant(x+1.95,y-.15,1.16,.34,pink)
    if i==4:
        paper(x+1.22,y-.4,1.16,ivory,-.2)
        mug(x+1.48,y+.08,1.16,orange)
        plant(x+1.885,y+.43,1.16,.43,ivory)
        box(x-.96,y-.361,1.183,.296,.24,.05,yellow,.012,.19)
    return y
for i,x in enumerate([2.24,5.77,9.3]):desk(x,4.38,i)
desk(3.28,9.89,3,True)
desk(9.02,9.89,4,True)
def partition(x,v1,v2,h=2.72):
    y1=depth(v1);y2=depth(v2)
    box(x,(y1+y2)*.5,h*.5,.085,y1-y2,h,glass)
    for i in range(4):box(x,y1+(y2-y1)*i/3,h*.5,.093,.092,h,'657677')
    for z in [h,.128]:box(x,(y1+y2)*.5,z,.125,y1-y2+.08,.14,'687878')
    box(x,(y1+y2)*.5,1.19,.114,y1-y2,.074,'ddedeb')
# Conference room
partition(11.57,2.52,6.21)
rug(15.85,depth(4.767),7.27,5.69,'99bfb2','cee1d6')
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
    mug(x+t*2.00,y-.14,1.16,ch([teal,ivory,pink]))
    box(x+t*.69,y-.41,1.186,.31,.33,.041,ch([pink,yellow]),.012,.23)
def couch(x,v):
    y=depth(v,.86)
    for i in [-1,1]:
        for j in [-1,1]:
            cyl(x+i*1.93,y+j*.59,.193,.112,.34,walnut)
    base='68977d';main='88b594';light='a1c6a6'
    box(x,y,.545,4.76,1.93,.552,base,.2)
    box(x,y+.73,1.247,4.67,.61,1.75,main,.245)
    for i in [-1,0,1]:
        box(x+i*1.29,y+.424,1.441,1.315,.58,1.29,main,.25,(-.13,0,0))
        box(x+i*1.31,y-.181,.85,1.34,1.66,.443,light,.169)
    for i in [-1,1]:
        box(x+2.172*i,y,1.107,.561,1.96,.882,main,.219)
        box(x+i*1.58,y-.15,1.442,.791,.404,.82,ch([orange,'f9d692',pink,'fce6b6']),.19,(-.22,i*.29,-i*.25))
    # low oval table with tray
    for i in [-1,1]:
        for j in [-1,1]:
            rod((x+i*.89,y-2.27+j*.484,.04),(x+i*.69,y-2.27+j*.357,.666),.056,walnut,.083)
    piece=cyl(x,y-2.27,.735,.932,.204,oak,.059)
    piece.scale.x=1.79
    stack(x+.507,y-2.45,.839,2,1.25)
    mug(x-.69,y-2.24,.84,ivory,1.32)
    plant(x+.099,y-2.019,.84,.42,'f6dcc0')
def espresso(x,y):
    # island with coffee machine, storage, cups
    box(x,y,.75,1.79,.991,1.45,honey,.06)
    box(x,y,1.5,1.89,1.046,.117,'f6e8d1')
    for i in [-1,1]:
        box(x+i*.436,y-.5,.82,.824,.072,1.26,oak,.026)
        box(x+i*.134,y-.555,.982,.037,.086,.25,walnut)
    box(x+.08,y+.204,2.127,1.234,.484,1.113,slate,.091)
    box(x+.08,y-.04,2.562,1.282,.88,.406,black,.088)
    for i in range(3):cyl(x-.226+.303*i,y-.49,2.57,.064,.031,[jade,orange,cream][i],rot=(pi/2,0,0))
    box(x+.08,y-.04,1.65,1.244,.871,.143,black,.054)
    cyl(x+.076,y-.232,2.286,.127,.212,'a2afb0~')
    mug(x+.067,y-.259,1.732,ivory,1.23)
    for t in [-.24,.075,.384]:
        mug(x+t,y+.085,2.769,ch([ivory,cream]))
    mug(x-.692,y-.313,1.565,'f9be71')
def standinglamp(x,y,h):
    cyl(x,y,.109,.347,.129,'a78960~')
    rod((x,y,.156),(x,y,h),.042,'ac875e~')
    cyl(x,y,h,.57,.795,'ffdb9d!',.023,.35)
    cyl(x,y,h-.42,.511,.03,'ffe8ba!',.011)
    lamp('AREA',(x,y,h-.445),(x,y,0),51,'ffb453',.75)
# Lounge
rug(15.96,depth(10.03),7.4,6.45,'dca26f','f5cf9f')
couch(15.555,9.54)
espresso(18.9,depth(8.186))
plant(19.665,depth(11.624),0,1.42,ivory,True)
standinglamp(12.596,depth(9.136),2.788)
# book stacks & plants at the midpoint. Open walkway at center.
shelf(1.619,depth(8.676),0,2,3)
stack(.7,depth(8.65),1.525,3,1.23)
plant(1.508,depth(8.646),1.527,.504,pink)
plant(.452,depth(10.378),0,1.111,ivory,True)
# globe
def globe(x,y,z):
    cyl(x,y,z+.089,.29,.12,honey,.021)
    rod((x,y,z+.11),(x,y,z+.585),.044,'976c3b~')
    ball(x,y,z+.724,.429,.429,.429,'84b5d3')
    for i in range(22):
        t=rf(0,pi*2);k=rf(-1,1)
        p=Vector((cos(t)*cos(k),sin(t)*cos(k),sin(k)))
        cap=ball(x+.411*p.x,y+.411*p.y,z+.724+.411*p.z,rf(.069,.15),rf(.072,.139),.027,'80b884')
        cap.rotation_euler=p.to_track_quat('Z','Y').to_euler()
    rod((x-.205,y,z+.227),(x+.215,y,z+1.191),.029,walnut)
globe(2.632,depth(8.671),1.514)
# low divider and cabinets
def cabinet(x,y,w):
    box(x,y,.751,w,.756,1.46,oak,.043)
    box(x,y,1.51,w+.122,.881,.123,'ecbe88',.023)
    for i in [-1,1]:
        box(x+.246*w*i,y-.385,.761,.483*w,.061,1.29,'f6e7d2',.023)
        box(x+i*.149,y-.448,.874,.064,.082,.211,honey)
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
def lowwall(x,v1,v2,h):
    y=depth((v1+v2)*.5)
    d=(v2-v1)/s
    box(x,y,h*.5,.249,d,h,'ecdcc3',.014)
    box(x,y,h,.299,d,.12,oak)
    box(x,y-d*.5,.5*h,.224,.11,h,'d5b389')
lowwall(6.103,9.633,12.332,1.354)
lowwall(11.902,8.282,12.332,1.354)
# desk accessories
plant(11.313,depth(11.928),0,.677,'df8f61')
plant(12.604,depth(11.685),0,.811,ivory)
plant(17.98,depth(6.94),0,.57,'f4b859')

@lru_cache(None)
def glow(col, strength=1):
    m=bpy.data.materials.new('After hours '+col);m.use_nodes=True
    ns=m.node_tree.nodes
    light=ns.new('ShaderNodeEmission')
    light.inputs['Color'].default_value=rgb(col)
    light.inputs['Strength'].default_value=strength
    m.node_tree.links.new(light.outputs[0], ns['Material Output'].inputs[0])
    return m
def outside(x,screen_y,layer,w,h,color):
    z=(T-screen_y-s*layer)/c
    obj=box(x,layer,z,w,.008,h,color,0,(-a,0,0))
    obj.visible_shadow=False
    return obj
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
    lamp('AREA',(x+side*.77,y+.03,2.14),(x,y-.4,1.08),8,'72bfff',.94)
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
desk_light(1.09,depth(8.60),1.52)
desk_light(10.876,depth(8.498),1.588)
lamp('AREA',(17.6,-1.7,2.94),(17.16,-.5,1.855),11,'ffad4b',2.0)
lamp('AREA',(18.7,depth(8.18)-.83,2.38),(18.7,depth(8.18),1.55),6,'ffaf64',.57)
bpy.ops.render.render(write_still=True)
