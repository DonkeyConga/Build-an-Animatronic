"""Combine the 42 normalized parts into dist/AnimatronicParts.glb (one named mesh per part).

Run normalize.py first. Usage: python3 tools/mesh/pack.py
"""
from pathlib import Path

import trimesh

ROOT = Path(__file__).resolve().parents[2]
NORM = ROOT / "assets/meshy/normalized"
OUT = ROOT / "dist/AnimatronicParts.glb"
CHARS = ["Pip", "Tinker", "Bramble", "Lulu", "Ollie", "Bruno"]
KINDS = ["Head", "Body", "ArmL", "ArmR", "LegL", "LegR", "Prop"]


def main():
    scene = trimesh.Scene()
    for ch in CHARS:
        for kind in KINDS:
            name = f"{kind}_{ch}"
            mesh = list(trimesh.load(NORM / f"{name}.glb", force="scene").geometry.values())[0]
            scene.add_geometry(mesh, node_name=name, geom_name=name)
    OUT.parent.mkdir(exist_ok=True)
    scene.export(OUT)
    print(f"wrote {OUT} ({OUT.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
