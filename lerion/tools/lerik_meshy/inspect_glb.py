"""Inspects a character GLB (e.g. an export from Meshy) before it is used in Lerion.

    python3 tools/lerik_meshy/inspect_glb.py <file.glb> [--json report.json]

Reports geometry (triangles, vertices, bounds, likely up axis and facing), materials and
textures, skins and animations, and checks that the triangles really form a surface:
  - shared edges: in a valid mesh almost every edge is used by two triangles; a "triangle
    soup" (each triangle on its own vertices) cannot be smoothed, decimated or rigged;
  - displaced vertices: vertices whose every edge is very long compared with the mesh
    (they produce spikes);
  - texture continuity: triangles whose texture coordinates are stretched far beyond the
    typical texel density (they smear unrelated parts of the texture atlas).
Exit code 0 = usable, 2 = corrupted (the verdict is also in the JSON report).
Only numpy is needed. The file is read, never modified."""
import json
import struct
import sys

import numpy as np

COMPONENT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}


def load(path):
    raw = open(path, 'rb').read()
    magic, version, _ = struct.unpack('<III', raw[:12])
    if magic != 0x46546C67:
        raise SystemExit('Not a binary glTF (GLB) file')
    length, _ = struct.unpack('<II', raw[12:20])
    doc = json.loads(raw[20:20 + length])
    at = 20 + length
    blob = b''
    if at < len(raw):
        size, _ = struct.unpack('<II', raw[at:at + 8])
        blob = raw[at + 8:at + 8 + size]
    return doc, blob


def accessor(doc, blob, index):
    acc = doc['accessors'][index]
    view = doc['bufferViews'][acc['bufferView']]
    start = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
    dtype = np.dtype(COMPONENT[acc['componentType']])
    width = WIDTH[acc['type']]
    stride = view.get('byteStride', 0)
    if stride and stride != dtype.itemsize*width:
        rows = np.frombuffer(blob, np.uint8, count=stride*acc['count'], offset=start).reshape(-1, stride)
        return rows[:, :dtype.itemsize*width].copy().view(dtype).reshape(-1, width)
    return np.frombuffer(blob, dtype, count=acc['count']*width, offset=start).reshape(-1, width)


def surface_checks(points, tris, uv):
    """Edge sharing, displaced vertices and texture stretch for one primitive."""
    edges = np.sort(np.concatenate([tris[:, [0, 1]], tris[:, [1, 2]], tris[:, [2, 0]]]), axis=1)
    # Vertices duplicated along UV seams count as the same point for edge sharing.
    _, weld = np.unique(np.round(points/1e-5).astype(np.int64), axis=0, return_inverse=True)
    weld = weld.ravel()
    welded = np.sort(weld[edges], axis=1)
    welded = welded[welded[:, 0] != welded[:, 1]]
    _, counts = np.unique(welded, axis=0, return_counts=True)
    open_edges = float((counts == 1).sum())/max(1, len(counts))
    lengths = np.linalg.norm(points[edges[:, 0]] - points[edges[:, 1]], axis=1)
    size = float(np.linalg.norm(points.max(0) - points.min(0)))
    shortest = np.full(len(points), np.inf)
    np.minimum.at(shortest, edges[:, 0], lengths)
    np.minimum.at(shortest, edges[:, 1], lengths)
    used = np.isfinite(shortest)
    typical = float(np.median(shortest[used])) if used.any() else 0.0
    displaced = float((shortest[used] > max(20*typical, 0.01*size)).mean()) if used.any() else 0.0
    stretch = None
    if uv is not None:
        a = points[tris]
        area3 = np.linalg.norm(np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0]), axis=1)
        t = uv[tris]
        area2 = np.abs((t[:, 1, 0] - t[:, 0, 0])*(t[:, 2, 1] - t[:, 0, 1]) - (t[:, 2, 0] - t[:, 0, 0])*(t[:, 1, 1] - t[:, 0, 1]))
        ok = area3 > 1e-12
        ratio = np.sqrt(area2[ok]/area3[ok])
        med = float(np.median(ratio)) if ok.any() else 0.0
        stretch = float(((ratio > 3*med) | (ratio < med/3)).mean()) if med > 0 else 1.0
    return {'open_edge_ratio': round(open_edges, 4), 'displaced_vertex_ratio': round(displaced, 4),
            'uv_stretched_triangle_ratio': None if stretch is None else round(stretch, 4),
            'vertices_per_triangle': round(len(points)/max(1, len(tris)), 3)}


def inspect(path):
    doc, blob = load(path)
    report = {'file': path, 'generator': doc.get('asset', {}).get('generator'), 'primitives': [],
              'materials': [], 'images': [], 'skins': len(doc.get('skins', [])),
              'animations': [a.get('name', '') for a in doc.get('animations', [])],
              'nodes': [n.get('name', '') for n in doc.get('nodes', [])]}
    for mat in doc.get('materials', []):
        pbr = mat.get('pbrMetallicRoughness', {})
        report['materials'].append({'name': mat.get('name', ''), 'base_color_texture': 'baseColorTexture' in pbr,
                                    'normal_texture': 'normalTexture' in mat, 'metal_rough_texture': 'metallicRoughnessTexture' in pbr,
                                    'metallic': pbr.get('metallicFactor', 1.0), 'roughness': pbr.get('roughnessFactor', 1.0),
                                    'double_sided': mat.get('doubleSided', False)})
    for img in doc.get('images', []):
        report['images'].append({'mime': img.get('mimeType'), 'bytes': doc['bufferViews'][img['bufferView']]['byteLength'] if 'bufferView' in img else None})
    total = 0
    lo, hi = np.full(3, np.inf), np.full(3, -np.inf)
    verdict = []
    for mesh in doc.get('meshes', []):
        for prim in mesh['primitives']:
            pts = accessor(doc, blob, prim['attributes']['POSITION']).astype(np.float64)
            idx = accessor(doc, blob, prim['indices']).astype(np.int64).reshape(-1, 3) if 'indices' in prim else np.arange(len(pts)).reshape(-1, 3)
            uv = accessor(doc, blob, prim['attributes']['TEXCOORD_0']).astype(np.float64) if 'TEXCOORD_0' in prim['attributes'] else None
            checks = surface_checks(pts, idx, uv)
            checks.update({'triangles': len(idx), 'vertices': len(pts), 'attributes': sorted(prim['attributes'])})
            report['primitives'].append(checks)
            total += len(idx)
            lo, hi = np.minimum(lo, pts.min(0)), np.maximum(hi, pts.max(0))
            # Small flat pieces (cards, straps) are legitimately open; a large primitive with a
            # fifth of its edges open is torn apart.
            if checks['open_edge_ratio'] > 0.2 and len(idx) >= 1000:
                verdict.append('%.0f%% of the edges are open: the triangles do not form a connected surface' % (100*checks['open_edge_ratio']))
            if checks['displaced_vertex_ratio'] > 0.005:
                verdict.append('%.1f%% of the vertices are displaced (spikes)' % (100*checks['displaced_vertex_ratio']))
            if checks['uv_stretched_triangle_ratio'] and checks['uv_stretched_triangle_ratio'] > 0.01:
                verdict.append('%.1f%% of the triangles stretch the texture across the atlas' % (100*checks['uv_stretched_triangle_ratio']))
    size = hi - lo
    report.update({'triangles': total, 'bounds_min': lo.round(4).tolist(), 'bounds_max': hi.round(4).tolist(),
                   'size': size.round(4).tolist(), 'up_axis_guess': 'Y' if size[1] >= max(size[0], size[2])*0.9 else 'Z?',
                   'problems': verdict, 'usable': not verdict})
    return report


if __name__ == '__main__':
    args = sys.argv[1:]
    if not args:
        raise SystemExit(__doc__)
    result = inspect(args[0])
    if '--json' in args:
        with open(args[args.index('--json') + 1], 'w') as out:
            json.dump(result, out, indent=1)
    print(json.dumps(result, indent=1))
    sys.exit(0 if result['usable'] else 2)
