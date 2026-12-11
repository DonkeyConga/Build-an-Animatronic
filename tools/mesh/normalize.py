"""Normalize raw Meshy GLBs into per-part GLBs in assets/meshy/normalized/.

Per part: optional trim (R10), orient to face -Z with Y up, mirror R -> L for
arms/legs, center on the bounding box, scale to 1 stud tall, shrink textures to
<= 1024 px (JPEG: q90 base color / metal-rough, q92 4:4:4 normal map).
Usage: python3 tools/mesh/normalize.py
"""
import io
import json
import sys
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image
from trimesh import intersections
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "assets/meshy/glb"
OUT = ROOT / "assets/meshy/normalized"
CHARS = ["Pip", "Tinker", "Bramble", "Lulu", "Ollie", "Bruno"]
KINDS = ["Head", "Body", "ArmR", "LegR", "Prop"]
MAX_TRIS = 5000
MAX_TEX = 1024

# Ruling R10: keep only geometry below this fraction of the raw GLB's Y height.
TRIM = {
    "ArmR_Tinker": 0.67, "LegR_Tinker": 0.69, "ArmR_Bruno": 0.66, "LegR_Bruno": 0.64,
    "Body_Tinker": 0.72, "Body_Lulu": 0.72, "ArmR_Lulu": 0.72, "LegR_Lulu": 0.72,
    "ArmR_Ollie": 0.68, "LegR_Ollie": 0.64,
}

# Rotation (degrees about X, Y, Z; applied in that order) taking the raw mesh to
# "faces -Z, Y up, limbs hang down". Raw Meshy GLBs face +Z, hence 180 about Y.
DEFAULT_ROT = (0, 180, 0)
ROT = {
    # "Name": (rx, ry, rz),  filled in after looking at the renders
}


def trim_below(mesh, frac):
    """Keep geometry below frac of the Y height; cap the hole; keep UVs/texture."""
    lo, hi = mesh.bounds[:, 1]
    y = lo + (hi - lo) * frac
    normal, origin = [0, -1, 0], [0, y, 0]
    uv = np.asarray(mesh.visual.uv)
    v, f, uv2 = intersections.slice_faces_plane(
        np.asarray(mesh.vertices), np.asarray(mesh.faces), normal, origin, uv=uv)
    # slice_plane(cap=True) drops the texture visual, but its cap triangulation is
    # what we need: take the faces lying in the cut plane.
    capped = mesh.slice_plane(origin, normal, cap=True)
    cv, cf = np.asarray(capped.vertices), np.asarray(capped.faces)
    on_plane = np.abs(cv[cf][:, :, 1] - y).max(axis=1) < 1e-5
    cap_f = cf[on_plane]
    ring = np.abs(v[:, 1] - y) < 1e-5
    cap_uv = np.median(uv2[ring], axis=0) if ring.any() else uv2.mean(axis=0)
    used, inv = np.unique(cap_f, return_inverse=True)
    v = np.vstack([v, cv[used]])
    uv2 = np.vstack([uv2, np.tile(cap_uv, (len(used), 1))])
    f = np.vstack([f, inv.reshape(-1, 3) + (len(v) - len(used))])
    out = trimesh.Trimesh(v, f, process=False)
    out.visual = TextureVisuals(uv=uv2, material=mesh.visual.material)
    return out


def decimate(mesh, target=MAX_TRIS - 50):
    """Quadric decimation that keeps the texture: UVs are re-projected from the
    original surface (closest point + barycentric interpolation)."""
    from trimesh.proximity import closest_point
    from trimesh.triangles import points_to_barycentric
    small = trimesh.Trimesh(*[np.asarray(a) for a in
                              (mesh.vertices, mesh.faces)], process=False
                            ).simplify_quadric_decimation(face_count=target)
    pts, _, tri = closest_point(mesh, small.vertices)
    bary = points_to_barycentric(mesh.triangles[tri], pts)
    uv = np.asarray(mesh.visual.uv)[mesh.faces[tri]]
    uv = (uv * bary[:, :, None]).sum(axis=1)
    out = trimesh.Trimesh(small.vertices, small.faces, process=False)
    out.visual = TextureVisuals(uv=uv, material=mesh.visual.material)
    return out


def rot_matrix(deg):
    m = np.eye(4)
    for axis, d in zip("xyz", deg):
        m = trimesh.transformations.rotation_matrix(np.radians(d), {"x": [1, 0, 0], "y": [0, 1, 0], "z": [0, 0, 1]}[axis]) @ m
    return m


def shrink_material(mat):
    """Textures to <= MAX_TEX px, all JPEG (R19); the normal map gets no chroma subsampling."""
    new = PBRMaterial(
        name=mat.name, baseColorFactor=mat.baseColorFactor,
        metallicFactor=mat.metallicFactor, roughnessFactor=mat.roughnessFactor,
        emissiveFactor=mat.emissiveFactor, doubleSided=mat.doubleSided,
        alphaMode="OPAQUE")
    def enc(img, quality, subsampling=2):
        img = img.convert("RGB")
        if max(img.size) > MAX_TEX:
            img = img.resize((MAX_TEX, MAX_TEX), Image.LANCZOS)
        b = io.BytesIO()
        img.save(b, "JPEG", quality=quality, subsampling=subsampling)
        b.seek(0)
        out = Image.open(b)
        out.load()
        return out
    if mat.baseColorTexture is not None:
        new.baseColorTexture = enc(mat.baseColorTexture, 90)
    if mat.metallicRoughnessTexture is not None:
        new.metallicRoughnessTexture = enc(mat.metallicRoughnessTexture, 90)
    if mat.normalTexture is not None:
        new.normalTexture = enc(mat.normalTexture, 92, subsampling=0)
    return new


def load_raw(key):
    return list(trimesh.load(RAW / f"{key}.glb", force="scene").geometry.values())[0]


def orient(mesh, key):
    m = mesh.copy()
    m.apply_transform(rot_matrix(ROT.get(key, DEFAULT_ROT)))
    return m


def mirror_x(mesh):
    """Negate X and flip face winding; UVs kept."""
    m = mesh.copy()
    v = np.asarray(m.vertices).copy()
    v[:, 0] *= -1
    m.vertices = v
    m.faces = np.asarray(m.faces)[:, ::-1]
    return m


def center_scale(mesh):
    m = mesh.copy()
    lo, hi = m.bounds
    m.vertices = (np.asarray(m.vertices) - (lo + hi) / 2) / (hi[1] - lo[1])
    return m


def finish(mesh, mat):
    mesh.visual = TextureVisuals(uv=np.asarray(mesh.visual.uv), material=mat)
    assert len(mesh.faces) <= MAX_TRIS, (len(mesh.faces))
    return mesh


def save(mesh, name):
    OUT.mkdir(parents=True, exist_ok=True)
    s = trimesh.Scene()
    s.add_geometry(mesh, node_name=name, geom_name=name)
    s.export(OUT / f"{name}.glb")


def main():
    for ch in CHARS:
        for kind in KINDS:
            key = f"{kind}_{ch}"
            m = load_raw(key)
            if key in TRIM:
                m = trim_below(m, TRIM[key])
            if len(m.faces) > MAX_TRIS:
                m = decimate(m)
            mat = shrink_material(m.visual.material)
            m = center_scale(orient(m, key))
            save(finish(m, mat), key)
            if kind in ("ArmR", "LegR"):
                name = key.replace("R_", "L_", 1)
                save(finish(center_scale(mirror_x(m)), mat), name)
            print(key, len(m.faces), np.round(m.extents, 3))


if __name__ == "__main__":
    sys.exit(main())
