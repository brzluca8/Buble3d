"""Optimises, rigs and animates a character GLB for Lerion (Blender / bpy, headless).

    <python with bpy> tools/lerik_meshy/build_lerik_meshy.py -- \
        --input model.glb --output assets/characters/lerik_meshy/lerik_meshy_rigged.glb \
        [--target 12000] [--landmarks tools/lerik_meshy/landmarks_lerik.json] [--texture 1024] \
        [--no-rig] [--report report.json]

Steps (each one reported):
  1. import the GLB, join its meshes, normalise it: feet at y = 0, height 1.64 (the size of the
     current Lerik before the board's 1.2 scale), centred, facing +Z in Godot;
  2. weld duplicated vertices, recompute outward normals, decimate to --target triangles
     (UV coordinates are interpolated by Blender's collapse decimation), smooth shading;
  3. resize the embedded textures to --texture pixels (Android memory);
  4. unless --no-rig: build a humanoid armature from the landmarks file (hips, spine, chest, neck,
     head, ears, arms, hands, legs, feet, tail), bind with automatic (heat) weights and report the
     vertices that got no weight;
  5. author the clips Idle, Walk, Run, Celebrate, Surprise as actions and export them with the
     skin into one GLB (Godot imports an AnimationPlayer with these names).
The input is never modified. Run tools/lerik_meshy/inspect_glb.py first: a corrupted input
(triangle soup) is rejected here too, because decimation and heat weights need a real surface."""
import json
import math
import sys

import bpy  # noqa: I001  (bpy must be imported before bmesh)
import bmesh
from mathutils import Vector

HEIGHT = 1.64
FPS = 30


def args():
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
    opts = {'target': 12000, 'texture': 1024, 'rig': True, 'landmarks': None, 'report': None}
    i = 0
    while i < len(argv):
        key = argv[i]
        if key == '--no-rig':
            opts['rig'] = False
            i += 1
            continue
        opts[key.lstrip('-')] = argv[i + 1]
        i += 2
    opts['target'] = int(opts['target'])
    opts['texture'] = int(opts['texture'])
    return opts


def percentile(values, q):
    values = sorted(values)
    return values[min(len(values) - 1, max(0, int(q*(len(values) - 1))))]


def import_model(path, report):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
    # Remember which source part every vertex came from (models built from separate parts).
    for o in meshes:
        group = o.vertex_groups.new(name='__part__' + o.name.split('.')[0])
        group.add(list(range(len(o.data.vertices))), 1.0, 'REPLACE')
    for o in bpy.context.scene.objects:
        o.select_set(o in meshes)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM')
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.context.scene.objects):
        if o is not body:
            bpy.data.objects.remove(o)
    body.name = 'Lerik'
    body.data.name = 'Lerik'
    report['input_triangles'] = sum(len(p.vertices) - 2 for p in body.data.polygons)
    report['input_parts'] = len(meshes)
    return body


def normalise(body, report):
    """Feet on the ground, HEIGHT tall, centred (robust to a few stray vertices)."""
    zs = [v.co.z for v in body.data.vertices]
    xs = [v.co.x for v in body.data.vertices]
    ys = [v.co.y for v in body.data.vertices]
    bottom, top = percentile(zs, 0.001), percentile(zs, 0.999)
    scale = HEIGHT/(top - bottom)
    cx, cy = (percentile(xs, 0.01) + percentile(xs, 0.99))/2, (percentile(ys, 0.01) + percentile(ys, 0.99))/2
    for v in body.data.vertices:
        v.co = Vector(((v.co.x - cx)*scale, (v.co.y - cy)*scale, (v.co.z - bottom)*scale))
    report['scale'] = round(scale, 5)


def clean_and_decimate(body, target, report):
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_area() < 1e-12], context='FACES')
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    report['open_edges_after_weld'] = sum(1 for e in bm.edges if e.is_boundary)
    report['edges_after_weld'] = len(bm.edges)
    bm.to_mesh(body.data)
    bm.free()
    tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
    if tris > target:
        mod = body.modifiers.new('decimate', 'DECIMATE')
        mod.decimate_type = 'COLLAPSE'
        mod.ratio = target/tris
        mod.use_collapse_triangulate = True
        bpy.context.view_layer.objects.active = body
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth()
    report['output_triangles'] = sum(len(p.vertices) - 2 for p in body.data.polygons)


def use_vertex_colours(body):
    """Models painted with vertex colours (no base colour texture): make every material read the
    colour attribute, so the exporter keeps COLOR_0 and Godot shows the colours."""
    if not body.data.color_attributes:
        return
    name = body.data.color_attributes[0].name
    for mat in body.data.materials:
        if mat is None or not mat.use_nodes:
            continue
        bsdf = next((n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
        if bsdf is None or bsdf.inputs['Base Color'].is_linked:
            continue
        attr = mat.node_tree.nodes.new('ShaderNodeVertexColor')
        attr.layer_name = name
        mat.node_tree.links.new(attr.outputs['Color'], bsdf.inputs['Base Color'])


def resize_textures(size, report):
    sizes = []
    for img in bpy.data.images:
        if img.size[0] > size:
            img.scale(size, size)
        sizes.append(list(img.size))
    report['textures'] = sizes


def build_armature(marks):
    arm_data = bpy.data.armatures.new('Schelet')
    rig = bpy.data.objects.new('Schelet', arm_data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='EDIT')
    bones = {}
    for name, spec in marks['bones'].items():
        b = arm_data.edit_bones.new(name)
        b.head = Vector(spec['head'])
        b.tail = Vector(spec['tail'])
        b.roll = 0.0
        bones[name] = (b, spec.get('parent'), spec.get('connect', False))
    for name, (b, parent, connect) in bones.items():
        if parent:
            b.parent = bones[parent][0]
            b.use_connect = connect
    for name, spec in marks['bones'].items():
        if not spec.get('deform', True):
            arm_data.edit_bones[name].use_deform = False
    bpy.ops.object.mode_set(mode='OBJECT')
    return rig


def segment_weights(v, segments):
    """Blend of the two closest bone segments (1/d^4)."""
    dists = []
    for name, h, t in segments:
        d = t - h
        u = max(0.0, min(1.0, (v - h).dot(d)/max(1e-9, d.dot(d))))
        dists.append(((h + d*u - v).length, name))
    dists.sort()
    w = [1.0/max(1e-4, d)**4 for d, _ in dists[:2]]
    return [(name, wi/sum(w)) for (d, name), wi in zip(dists[:2], w)]


def bind_parts(body, rig, part_bones, report):
    """Models made of separate rigid parts: each part may only follow its own bones."""
    parts = {g.index: g.name[len('__part__'):] for g in body.vertex_groups if g.name.startswith('__part__')}
    segs = {b.name: (b.name, b.head_local.copy(), b.tail_local.copy()) for b in rig.data.bones if b.use_deform}
    for name in segs:
        body.vertex_groups.new(name=name)
    missing = set()
    for v in body.data.vertices:
        part = next((parts[g.group] for g in v.groups if g.group in parts), None)
        allowed = part_bones.get(part)
        if not allowed:
            missing.add(part)
            allowed = list(segs)
        for name, w in segment_weights(v.co, [segs[b] for b in allowed]):
            body.vertex_groups[name].add([v.index], w, 'REPLACE')
    bpy.ops.object.select_all(action='DESELECT')
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type='ARMATURE')
    report['weights'] = 'per part (landmarks part_bones)' + (', parts without a rule: %s' % sorted(map(str, missing)) if missing else '')
    report['unweighted_vertices'] = 0
    report['vertices'] = len(body.data.vertices)


def bind(body, rig, report, part_bones=None):
    parts = [g for g in body.vertex_groups if g.name.startswith('__part__')]
    if part_bones and len(parts) > 1:
        bind_parts(body, rig, part_bones, report)
        return
    bpy.ops.object.select_all(action='DESELECT')
    body.select_set(True)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.parent_set(type='ARMATURE_AUTO')
    report['weights'] = 'automatic (bone heat)'
    groups = {g.index for g in body.vertex_groups if not g.name.startswith('__part__')}
    unweighted = sum(1 for v in body.data.vertices if not any(g.group in groups and g.weight > 1e-4 for g in v.groups))
    report['unweighted_vertices'] = unweighted
    report['vertices'] = len(body.data.vertices)
    if unweighted:
        # Heat weighting failed for these vertices (open, overlapping or self-intersecting geometry).
        # Fallback, reported and never hidden: blend the two closest bone segments (1/d^4).
        segments = [(b.name, b.head_local.copy(), b.tail_local.copy()) for b in rig.data.bones if b.use_deform]
        for name, _, _ in segments:
            if name not in body.vertex_groups:
                body.vertex_groups.new(name=name)
        for v in body.data.vertices:
            if any(g.group in groups and g.weight > 1e-4 for g in v.groups):
                continue
            for name, w in segment_weights(v.co, segments):
                body.vertex_groups[name].add([v.index], w, 'REPLACE')
        report['fallback'] = 'closest bone segments (heat weighting failed for %d vertices)' % unweighted


def key(rig, frame, pose):
    """pose: {bone: (rx, ry, rz) degrees} plus optional 'hips_loc': (x, y, z) metres."""
    for name, value in pose.items():
        if name == 'hips_loc':
            pb = rig.pose.bones['hips']
            pb.location = Vector(value)
            pb.keyframe_insert('location', frame=frame)
            continue
        pb = rig.pose.bones[name]
        pb.rotation_mode = 'XYZ'
        pb.rotation_euler = [math.radians(a) for a in value]
        pb.keyframe_insert('rotation_euler', frame=frame)


def author_clips(rig, clips):
    rig.animation_data_create()
    names = []
    for name, spec in clips.items():
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data.action = action
        bones = set()
        for _, pose in spec['keys']:
            bones.update(pose)
        for frame, pose in spec['keys']:
            full = {b: (0.0, 0.0, 0.0) for b in bones if b != 'hips_loc'}
            if 'hips_loc' in bones:
                full['hips_loc'] = (0.0, 0.0, 0.0)
            full.update(pose)
            key(rig, frame, full)
        action.frame_range = (spec['keys'][0][0], spec['keys'][-1][0])
        names.append(name)
    rig.animation_data.action = None
    return names


def main():
    opts = args()
    report = {'input': opts['input']}
    body = import_model(opts['input'], report)
    normalise(body, report)
    clean_and_decimate(body, opts['target'], report)
    if report['open_edges_after_weld'] > 0.2*report['edges_after_weld']:
        report['error'] = 'input is a triangle soup (%d of %d edges open): not decimated, not rigged' % (
            report['open_edges_after_weld'], report['edges_after_weld'])
        print(json.dumps(report, indent=1))
        if opts['report']:
            json.dump(report, open(opts['report'], 'w'), indent=1)
        sys.exit(2)
    resize_textures(opts['texture'], report)
    clips = []
    if opts['rig']:
        marks = json.load(open(opts['landmarks']))
        rig = build_armature(marks)
        bind(body, rig, report, marks.get('part_bones'))
        for g in [g for g in body.vertex_groups if g.name.startswith('__part__')]:
            body.vertex_groups.remove(g)
        clips = author_clips(rig, marks['clips'])
        bpy.context.scene.render.fps = FPS
    report['clips'] = clips
    use_vertex_colours(body)
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(export_vertex_color='MATERIAL',filepath=opts['output'], export_format='GLB', export_animations=bool(clips),
                              export_animation_mode='ACTIONS', export_skins=True, export_yup=True,
                              export_image_format='JPEG' if opts['texture'] <= 1024 else 'AUTO')
    report['output'] = opts['output']
    print(json.dumps(report, indent=1))
    if opts['report']:
        json.dump(report, open(opts['report'], 'w'), indent=1)


main()
