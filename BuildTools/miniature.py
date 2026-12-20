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
def workstation(x,y,z,side):
    """Screen normal points from the desk's front edge toward the chair."""
    before=set(sc.objects)
    # The chair is 1.57 units behind the desk centre. The camera looks at
    # the rear shell, while the lit panel faces the seated colleague.
    offset=.72
    forward=.565
    yaw=pi+side*math.atan2(offset,1.57+forward)
    mx,my=x+side*offset,y-forward
    def p(l,d,h):return mx+l*cos(yaw)-d*sin(yaw),my+d*cos(yaw)+l*sin(yaw),z+h
    metal='8796a2~'
    shell='495a68'
    box(*p(0,.026,.034),.534,.336,.063,metal,.031,yaw)
    box(*p(0,.105,.363),.121,.097,.625,metal,.021,yaw)
    box(*p(0,0,.731),1.15,.095,.81,dark,.047,yaw)
    box(*p(0,-.051,.742),1.082,.013,.721,'76bdeb!',.006,yaw)
    box(*p(0,.044,.74),1.102,.08,.748,shell,.04,yaw)
    # Cast back, stand hinge, ventilation slots and a tiny power light.
    box(*p(0,.089,.581),.238,.057,.206,slate,.028,yaw)
    box(*p(0,.126,.566),.134,.052,.203,metal,.02,yaw)
    for i in range(-6,7):
        box(*p(i*.056,.086,.968),.026,.008,.055,'293b47',.003,yaw)
    box(*p(-.426,.086,.438),.073,.011,.021,'61efd8!',.004,yaw)
    # A small inset in the rear shell.
    box(*p(0,.086,.797),.124,.016,.076,'c5d0da~',.008,yaw)
    foreground(before)
    keyboard(x,y-.205,z)

def keyboard(x,y,z):
    box(x,y,z+.04,.96,.371,.082,'495663',.038)
    for i in range(3):
        for j in range(11):
            box(x-.408+.082*j,y+.12-.078*i,z+.085,.07,.066,.025,'bdcdd2',.006)
    box(x,y-.11,z+.085,.41,.051,.025,cream,.008)
    ball(x+.655,y+.115,z+.072,.098,.155,.057,cream)
def table(x,y,w,d,h=1.16,col=oak,legs=ivory):
    box(x,y,h-.108,w,d,.19,honey,.06)
    box(x,y,h-.068,w+.017,d+.016,.135,col,.05)
    for u in [-1,1]:
        for v in [-1,1]:
            box(x+u*(w/2-.19),y+v*(d/2-.22),(h-.15)*.5,.15,.15,h-.15,legs,.03)
def desk(x,v,i,wide=False):
    w=4.47 if wide else 2.48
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
    workstation(x,y,1.16,a)
    if i==0:
        plant(x-.94,y+.175,1.16,.35,ivory)
        mug(x-.93,y-.426,1.16,teal,1.13)
    if i==1:
        mug(x+.99,y-.18,1.16,pink)
        paper(x+.86,y+.43,1.16,ivory,.13)
    if i==2:
        plant(x+.98,y+.23,1.16,.395,'f2a149')
        stack(x+.89,y-.45,1.16,2,.97)
    if i==3:
        stack(x-1.66,y+.144,1.16,5,1.25)
        stack(x-1.11,y-.44,1.16,3,1)
        paper(x+1.51,y+.42,1.16,ivory,.24)
        mug(x-.83,y+.22,1.16,teal)
        plant(x+1.95,y-.15,1.16,.34,pink)
    if i==4:
        paper(x+1.22,y-.4,1.16,ivory,-.2)
        mug(x+1.48,y+.08,1.16,orange)
        plant(x+1.885,y+.43,1.16,.43,ivory)
        box(x-1.6,y-.361,1.183,.296,.24,.05,yellow,.012,.19)
    return y

def partition(x,v1,v2,h=2.72):
    y1=depth(v1);y2=depth(v2)
    box(x,(y1+y2)*.5,h*.5,.085,y1-y2,h,glass)
    for i in range(4):box(x,y1+(y2-y1)*i/3,h*.5,.093,.092,h,'657677')
    for z in [h,.128]:box(x,(y1+y2)*.5,z,.125,y1-y2+.08,.14,'687878')
    box(x,(y1+y2)*.5,1.19,.114,y1-y2,.074,'ddedeb')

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
    behind = set(sc.objects)
    # low oval table with tray
    for i in [-1,1]:
        for j in [-1,1]:
            rod((x+i*.89,y-2.27+j*.484,.04),(x+i*.69,y-2.27+j*.357,.666),.056,walnut,.083)
    piece=cyl(x,y-2.27,.735,.932,.204,oak,.059)
    piece.scale.x=1.79
    stack(x+.507,y-2.45,.839,2,1.25)
    mug(x-.69,y-2.24,.84,ivory,1.32)
    plant(x+.099,y-2.019,.84,.42,'f6dcc0')
    foreground(behind)

def standinglamp(x,y,h):
    cyl(x,y,.109,.347,.129,'a78960~')
    rod((x,y,.156),(x,y,h),.042,'ac875e~')
    cyl(x,y,h,.57,.795,'ffdb9d!',.023,.35)
    cyl(x,y,h-.42,.511,.03,'ffe8ba!',.011)
    lamp('AREA',(x,y,h-.445),(x,y,0),51,'ffb453',.75)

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

def cabinet(x,y,w):
    box(x,y,.751,w,.756,1.46,oak,.043)
    box(x,y,1.51,w+.122,.881,.123,'ecbe88',.023)
    for i in [-1,1]:
        box(x+.246*w*i,y-.385,.761,.483*w,.061,1.29,'f6e7d2',.023)
        box(x+i*.149,y-.448,.874,.064,.082,.211,honey)

def lowwall(x,v1,v2,h):
    y=depth((v1+v2)*.5)
    d=(v2-v1)/s
    box(x,y,h*.5,.249,d,h,'ecdcc3',.014)
    box(x,y,h,.299,d,.12,oak)
    box(x,y-d*.5,.5*h,.224,.11,h,'d5b389')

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


# For the WebKit layer above the walkways, render only the silhouettes of
# objects which stand between the camera and the main aisle. This keeps the
# original shadows and reflections from each lighting pass in the final view.
_front = set()
def foreground(behind):
    _front.update(set(sc.objects) - behind)

def render_room():
    if os.getenv('MASK') == '1':
        if not os.getenv('DEST'):
            raise RuntimeError('Choose a separate DEST for the foreground mask')
        sc.render.film_transparent = True
        sc.render.image_settings.color_mode = 'RGBA'
        sc.cycles.use_denoising = False
        sc.cycles.samples = 4
        sc.cycles.max_bounces = 0
        white = glow('ffffff')
        for ob in sc.objects:
            if ob.type == 'CAMERA':
                continue
            if ob.type == 'MESH' and ob in _front:
                ob.material_slots[0].material = white
            else:
                ob.hide_render = True
    bpy.ops.render.render(write_still=True)
