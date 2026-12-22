# blender -b -P fit_preview.py -- <canonical.obj> <glb> <ox> <oy> <oz> <out_prefix>
import bpy, sys, math
from mathutils import Vector
args = sys.argv[sys.argv.index('--') + 1:]
obj_path, glb_path, ox, oy, oz, out = args[0], args[1], float(args[2]), float(args[3]), float(args[4]), args[5]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.wm.obj_import(filepath=obj_path)            # default axes == glTF import axes
face = [o for o in bpy.context.selected_objects][0]
mat = bpy.data.materials.new('skin'); mat.use_nodes = True
mat.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.85, 0.62, 0.5, 1)
face.data.materials.append(mat)
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=glb_path)
new = [o for o in bpy.data.objects if o not in before]
fit = bpy.data.objects.new('fit', None); scene.collection.objects.link(fit)
for o in new:
    if o.parent is None: o.parent = fit
fit.scale = (100, 100, 100)
fit.location = (ox, -oz, oy)                          # glTF (x,y,z) -> Blender (x,-z,y)
scene.render.engine = 'CYCLES'; scene.cycles.samples = 24; scene.cycles.device = 'CPU'
scene.render.resolution_x = 520; scene.render.resolution_y = 560
w = bpy.data.worlds.new('w'); w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (0.8, 0.82, 0.86, 1); scene.world = w
sun = bpy.data.lights.new('sun', 'SUN'); sun.energy = 4; so = bpy.data.objects.new('sun', sun); scene.collection.objects.link(so); so.rotation_euler = (math.radians(50), 0, math.radians(30))
cam = bpy.data.cameras.new('cam'); cam.type = 'ORTHO'; cam.ortho_scale = 30
co = bpy.data.objects.new('cam', cam); scene.collection.objects.link(co); scene.camera = co
target = Vector((0, 0, 4))
for name, yaw, elev in (('front', 0, 0), ('three_quarter', 40, 10), ('side', 90, 0)):
    d = 60
    pos = Vector((d * math.sin(math.radians(yaw)) * math.cos(math.radians(elev)), -d * math.cos(math.radians(yaw)) * math.cos(math.radians(elev)), d * math.sin(math.radians(elev)))) + target
    co.location = pos
    co.rotation_euler = (target - pos).to_track_quat('-Z', 'Y').to_euler()
    scene.render.filepath = f'{out}_{name}.png'
    bpy.ops.render.render(write_still=True)
print('done')
