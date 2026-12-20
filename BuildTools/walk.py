"""Model and render the eight toy coworkers as individual alpha sprites."""
import sys, os, math
from math import radians
from pathlib import Path
import bpy
from mathutils import Vector
from PIL import Image

ROOT = Path.cwd()
DEST = ROOT/'renders'
DEST.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine='CYCLES'
sc.render.threads_mode='FIXED'
sc.render.threads=4
sc.cycles.samples=int(os.getenv("SAMPLES",8))
sc.cycles.max_bounces=3
sc.cycles.diffuse_bounces=2
sc.cycles.glossy_bounces=3
sc.cycles.use_adaptive_sampling=True
sc.cycles.use_denoising=True
sc.cycles.use_light_tree=True
sc.render.film_transparent=True
sc.render.resolution_x=sc.render.resolution_y=int(os.getenv('SIZE',480))
sc.render.resolution_percentage=100
sc.render.image_settings.file_format='PNG'
sc.render.image_settings.color_mode='RGBA'
sc.view_settings.view_transform='Khronos PBR Neutral'
sc.world=bpy.data.worlds.new("Sky")
sc.world.use_nodes=True
sc.world.node_tree.nodes["Background"].inputs[0].default_value=(.94,.97,1,1)
sc.world.node_tree.nodes["Background"].inputs[1].default_value=.38

def pointing(obj, point):
    obj.rotation_euler=(Vector(point)-obj.location).to_track_quat('-Z','Y').to_euler()
def lamp(name, pos, color, size, power, high=None):
    data=bpy.data.lights.new(name, 'AREA')
    data.shape='DISK'
    if high:
        data.shape='RECTANGLE'
        data.size_y=high
    data.size=size
    data.energy=power
    data.color=color
    obj=bpy.data.objects.new(name, data)
    sc.collection.objects.link(obj)
    obj.location=pos
    pointing(obj,(0,0,1.65))
    return obj

lamp('Key',(-4.3,-4.0,7.8),(1,.89,.76),4.6,650)
lamp('Fill',(5,-4,4.2),(.70,.84,1),3.7,240)
lamp('Edge',(1.2,2.4,5.6),(1,.94,.87),3.5,540)
lamp('Bounce',(-3,-.6,1.3),(.63,.86,1),1.25,44,3.6)

cam_data=bpy.data.cameras.new("Portrait")
cam_data.type='ORTHO'
cam_data.ortho_scale=3.6
cam=bpy.data.objects.new("Camera",cam_data)
sc.collection.objects.link(cam)
cam.location=(0,-12,1.56+12*math.tan(radians(19)))
pointing(cam,(0,0,1.56))
sc.camera=cam

def linear(h):
    return tuple(((int(h[i:i+2],16)/255+.055)/1.055)**2.4 for i in [0,2,4])+(1,)
def plastic(color, rough=.35, spec=.42, coat=.14, emission=0):
    m=bpy.data.materials.new(name=color)
    m.use_nodes=True
    p=m.node_tree.nodes.get('Principled BSDF')
    p.inputs['Base Color'].default_value=linear(color)
    p.inputs['Roughness'].default_value=rough
    p.inputs['Specular IOR Level'].default_value=spec
    p.inputs['Coat Weight'].default_value=coat
    p.inputs['Coat Roughness'].default_value=.25
    if emission:
        p.inputs['Emission Color'].default_value=linear(color)
        p.inputs['Emission Strength'].default_value=emission
    return m

white=plastic("F1F4FA")
charcoal=plastic("203149",.42)
sole=plastic("162335",.5)
rim=plastic("152135",.36)
screen=plastic("071426",.18,.215,.085)
metal=plastic("92A7CA",.28)
smile=plastic("AEE8FF",.2,.10,.03,.87)
blush=plastic("FE7982",.33,.2,0,.54)
light=plastic("E1FDFF",.24,.15,0,1.1)

def g(name,parent=None,pos=(0,0,0),rot=(0,0,0)):
    obj=bpy.data.objects.new(name,None)
    sc.collection.objects.link(obj)
    obj.parent=parent
    obj.location=pos
    obj.rotation_euler=[radians(q) for q in rot]
    return obj

# Equal-power superellipsoid surfaces with softly curved faces. Sample from cube faces.
sphere_meshes={}
def supermesh(n):
    if n in sphere_meshes: return sphere_meshes[n]
    verts,faces,lookup=[],[],{}
    steps=24 if n>=2.7 else 18
    for axis in range(3):
        for side in (-1,1):
            table={}
            for i in range(steps+1):
                for j in range(steps+1):
                    v=[0,0,0]
                    v[axis]=side*steps
                    v[(axis+1)%3]=2*i-steps
                    v[(axis+2)%3]=2*j-steps
                    if tuple(v) not in lookup:
                        radius=sum(abs(c)**n for c in v)**(1/n)
                        lookup[tuple(v)]=len(verts)
                        verts.append([c/radius for c in v])
                    table[i,j]=lookup[tuple(v)]
                    if i*j:
                        faces.append((table[i-1,j-1],table[i,j-1],table[i,j],table[i-1,j])[::side])
    mesh=bpy.data.meshes.new("Pillow")
    mesh.from_pydata(verts,[],faces)
    mesh.polygons.foreach_set('use_smooth',[True]*len(faces))
    mesh.update()
    mesh.materials.append(None)
    sphere_meshes[n]=mesh
    return mesh

def oval(parent,pos,radii,mat,n=2.0,rot=(0,0,0)):
    obj=bpy.data.objects.new('part',supermesh(n))
    sc.collection.objects.link(obj)
    obj.parent=parent
    obj.location=pos
    obj.rotation_euler=[radians(q) for q in rot]
    obj.scale=(radii,)*3 if isinstance(radii,(float,int)) else radii
    obj.material_slots[0].link='OBJECT'
    obj.material_slots[0].material=mat
    return obj

def tube(parent,points,r,mat,endcaps=True):
    points=[Vector(p) for p in points]
    data=bpy.data.curves.new('Stroke', 'CURVE')
    data.dimensions='3D'
    data.bevel_depth=r
    data.bevel_resolution=4
    data.resolution_u=4
    spline=data.splines.new(type='POLY')
    spline.points.add(len(points)-1)
    for node,p in zip(spline.points,points):
        node.co=(p.x,p.y,p.z,1)
    data.materials.append(mat)
    obj=bpy.data.objects.new("Stroke",data)
    sc.collection.objects.link(obj)
    obj.parent=parent
    if endcaps:
        oval(parent,points[0],r,mat)
        oval(parent,points[-1],r,mat)
    return obj

# shell, trim, LED, yaw, head tilt, antenna slant
SPECS={
    'atlas':('3285FF','1359C2','49D9FF', 15, 0,-12),
    'nova' :('A477FF','6540C3','E5ADFF',-14,-4, 17),
    'byte' :('FFA31A','DD5910','FFCD6A',-16, 0,-7),
    'sage' :('10B595','076969','4CFFE0', 18, 3,-15),
    'milo' :('FF7DA8','C5366B','FFAAC7',-18,-4, 10),
    'echo' :('16C5E4','106AB6','69EFFF', 16, 4,-13),
    'quinn':('FE5F4F','B72644','FFB09A',-10, 0, 7),
    'pip'  :('7DCE42','1D893C','B3FF89', 12, 6,-18)
}
def bot(name,pose='',phase=0):
    gait=math.sin(phase)
    lift=(math.cos(phase)**2)

    ready=name.endswith('-ready')
    name=name.removesuffix('-ready')
    blink=pose=='-alt'
    typing=pose=='-type'
    neutral=name in ('pip','quinn') and ready
    coworker=name in ('sage','milo','pip') and not ready
    base,dark,led,yaw,roll,angle=SPECS[name]
    shell=plastic(base,.335,.415,.12)
    trim=plastic(dark,.34)
    led=plastic(led,.25,.16,.03,1.27)
    root=g(name,rot=(0,0,57 + 3*gait))
    roll=2*gait
    angle+=gait*7
    body=g("Body",root,(0,0,.068*lift))
    h=g("Helmet",root,(0,-.041,1.918+.085*lift),(-12+(1.6 if blink else .25 if typing else 0),roll+(1.2 if blink else .32 if typing else 0),0))
    oval(h,(0,0,0),(1.205,.9,.82),shell,3.05)
    oval(h,(0,-.644,-.02),(1.108,.322,.722),trim,3.4)
    oval(h,(0,-.673,-.028),(1.083,.326,.699),rim,3.41)
    oval(h,(0,-.685,-.023),(1.045,.359,.663),screen,3.05)
    def face(x,z):
        y=-.685-.359*max(0,1-abs(x/1.045)**3.05-abs((z+.023)/.663)**3.05)**(1/3.05)
        return (x,y,z)
    for s in (-1,1):
        # Headset
        oval(h,(s*1.165,.026,-.058),(.159,.406,.409),charcoal,2.65)
        oval(h,(s*1.257,.024,-.058),(.14,.366,.367),trim,2.56)
        oval(h,(s*1.315,.026,-.06),(.115,.302,.303),shell,2.45)
        oval(h,(s*1.417,.024,-.06),(.032,.15,.15),white if name in ('echo','nova','quinn') else trim,2.45)
        oval(h,(s*1.442,.024,-.06),(.015,.083,.083),led)
        # Eye expressions
        xx=s*.423
        if blink or (name=='pip' and not neutral):
            tube(h,[face(xx+.134*q/9,.025+(.10 if name=='pip' else -.016)*(1-(q/9)**2)) for q in range(-9,10)],.049,led)
        else:
            oval(h,face(xx,.049),(.109,.033,.195),led,2.36)
            oval(h,face(xx,.049),(.086,.042,.173),light,2.33)
        oval(h,face(s*.661,-.188),(.102,.022,.042),blush,2.05,rot=(0,0,10*s))
    if name=='quinn' and not neutral:
        tube(h,[face(.102*q/10,-.22+.074*(1-(q/10)**2)) for q in range(-10,11)],.033,smile)
    elif name in ('pip','milo'):
        tube(h,[face(.141*q/10,-.16-.095*(1-(q/10)**2)) for q in range(-10,11)],.037,smile)
    else:
        tube(h,[face(.108*q/10,-.152-.069*(1-(q/10)**2)) for q in range(-10,11)],.033,smile)
    # Antenna
    ant=g("Aerial",h,(0,.07,.775),(10,angle,0))
    oval(ant,(0,0,0),(.143,.132,.093),trim,2.8)
    tube(ant,[(0,0,.032),(0,0,.346)],.042,charcoal)
    oval(ant,(0,0,.366),.15,shell)
    oval(ant,(-.052,-.103,.059),.04,white)
    # Body and feet
    oval(body,(0,0,1.136),(.342,.34,.25),charcoal,2.85)
    oval(body,(0,0,.736),(.626,.481,.473),shell,2.59)
    oval(body,(0,-.395,.74),(.428,.116,.274),white,2.71,(-7,0,0))
    oval(body,(0,-.494,.742),(.156,.032,.109),trim,2.8,(-7,0,0))
    oval(body,(0,-.522,.752),(.069,.018,.05),led,2.45)
    for s in (-1,1):
        # Maintain one foot planted while the opposite foot lifts and advances.
        stride=s*gait
        bend=max(0,s*math.cos(phase))
        dz=.185*bend
        y=-.37*stride
        ankle=Vector((s*.31,y,.212+dz-.068*lift))
        hip=Vector((s*.30,0,.49))
        shin=oval(body,(ankle+hip)*.5,(.16,.172,.095+.5*(ankle-hip).length),charcoal,2.4)
        shin.rotation_euler=(hip-ankle).to_track_quat("Z","Y").to_euler()
        foot=g('foot',root,(s*.324,y, .142+dz), (11*stride*bend,0,s*4))
        oval(foot,(0,-.13,-.053),(.272,.381,.094),sole,2.71)
        oval(foot,(0,-.133,.034),(.278,.388,.159),shell,2.82)
        oval(foot,(0,-.393,.009),(.239,.139,.108),white,2.67)
        oval(body,(s*.60,-.053,.782),.181,trim)
        wrist=Vector((s*.73,-.125+stride*.49,.449+.14*stride**2))
        shoulder=Vector((s*.611,-.091,.796))
        tube(body,[shoulder,wrist],.123,charcoal)
        forearm=oval(body,(shoulder+wrist)*.5,(.149,.149,(wrist-shoulder).length*.426),shell,2.36)
        forearm.rotation_euler=(wrist-shoulder).to_track_quat('Z','Y').to_euler()
        oval(body,wrist,(.183,.192,.172),white,2.44)
        oval(body,wrist+Vector((-s*.132,-.016,.031)),(.086,.108,.11),white)
    return root


def cycle(key):
    size=sc.render.resolution_x
    sheet=Image.new('RGBA',(size*8,size))
    for f in range(8):
        node=bot(key,phase=f*math.pi/4)
        sc.render.filepath=str(ROOT/'pose.png')
        bpy.ops.render.render(write_still=True)
        im=Image.open(sc.render.filepath).convert('RGBA')
        sheet.paste(im,(f*size,0))
        bpy.data.batch_remove(ids=list(node.children_recursive)+[node])
    sheet.save(DEST/(key+'-walk.webp'),quality=94,method=5)
    print("CYCLE",key,flush=True)
for key in sys.argv[1:] or ['atlas','nova','byte','sage','milo','echo','quinn-ready','pip-ready']:
    cycle(key)
