"""Render every normalized part (front from -Z + side from +X) to assets/renders/,
plus a contact sheet of all 42 front views.

Usage: python3 tools/mesh/render_parts.py [Name ...]   (default: all)
"""
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import trimesh
from matplotlib.collections import PolyCollection
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
NORM = ROOT / "assets/meshy/normalized"
OUT = ROOT / "assets/renders"
CHARS = ["Pip", "Tinker", "Bramble", "Lulu", "Ollie", "Bruno"]
KINDS = ["Head", "Body", "ArmL", "ArmR", "LegL", "LegR", "Prop"]
BG = "#888888"
LIGHT = np.array([0.3, 0.5, 0.8])  # toward the camera-ish, in view space (x right, y up, z toward viewer)


def load(name):
    return list(trimesh.load(NORM / f"{name}.glb", force="scene").geometry.values())[0]


def project(v, view):
    """Orthographic view. Returns screen xy and depth (bigger = nearer) for world verts.
    front: camera at -Z looking +Z (world +X appears on the LEFT).
    side: camera at +X looking -X (world -Z, the face side, appears on the RIGHT)."""
    x, y, z = v[:, 0], v[:, 1], v[:, 2]
    if view == "front":
        return np.c_[-x, y], -z
    return np.c_[-z, y], x  # side: from +X, face (-Z) points screen-right


def shade(mesh, view):
    n = np.asarray(mesh.face_normals)
    if view == "front":
        vn = np.c_[-n[:, 0], n[:, 1], -n[:, 2]]
    else:
        vn = np.c_[-n[:, 2], n[:, 1], n[:, 0]]
    l = LIGHT / np.linalg.norm(LIGHT)
    return (0.5 + 0.5 * np.clip(vn @ l, 0, 1))[:, None]


def draw(ax, mesh, fc, view, r):
    v = np.asarray(mesh.vertices)
    xy, depth = project(v, view)
    f = np.asarray(mesh.faces)
    order = np.argsort(depth[f].mean(axis=1))  # far to near
    # back-face cull using screen-space winding would break mirrored parts; rely on depth sort
    col = np.clip(fc * shade(mesh, view), 0, 1)
    ax.add_collection(PolyCollection(xy[f][order], facecolors=col[order], edgecolors="none", antialiaseds=False))
    ax.set_xlim(-r, r)
    ax.set_ylim(-r, r)
    ax.set_aspect("equal")
    ax.axis("off")


def render(name):
    m = load(name)
    fc = (m.visual.to_color().vertex_colors[:, :3] / 255.0)[m.faces].mean(axis=1)
    r = 0.62
    fig, axes = plt.subplots(1, 2, figsize=(5, 2.6), facecolor=BG)
    for ax, view in zip(axes, ("front", "side")):
        ax.set_facecolor(BG)
        draw(ax, m, fc, view, r)
        ax.set_title(f"{name} {view}", fontsize=7, color="white")
    plt.subplots_adjust(wspace=0, left=0, right=1, top=0.92, bottom=0)
    OUT.mkdir(parents=True, exist_ok=True)
    fig.savefig(OUT / f"{name}.png", dpi=70, facecolor=BG)
    plt.close(fig)


def contact_sheet():
    cell = 120
    sheet = Image.new("RGB", (cell * len(KINDS), cell * len(CHARS)), BG)
    for row, ch in enumerate(CHARS):
        for col, kind in enumerate(KINDS):
            m = load(f"{kind}_{ch}")
            fc = (m.visual.to_color().vertex_colors[:, :3] / 255.0)[m.faces].mean(axis=1)
            fig = plt.figure(figsize=(1.5, 1.5), facecolor=BG)
            ax = fig.add_axes([0, 0, 1, 1])
            ax.set_facecolor(BG)
            draw(ax, m, fc, "front", 0.58)
            ax.text(-0.57, -0.57, f"{kind}_{ch}", fontsize=5, color="white")
            fig.canvas.draw()
            img = Image.frombuffer("RGBA", fig.canvas.get_width_height(), fig.canvas.buffer_rgba()).convert("RGB")
            sheet.paste(img.resize((cell, cell)), (col * cell, row * cell))
            plt.close(fig)
    sheet.quantize(colors=96).save(OUT / "contact_sheet.png", optimize=True)


def main(argv):
    names = argv or [f"{k}_{c}" for c in CHARS for k in KINDS]
    for n in names:
        render(n)
    if not argv:
        contact_sheet()


if __name__ == "__main__":
    main(sys.argv[1:])
