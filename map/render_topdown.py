#!/usr/bin/env python3
"""Renders map/topdown.png from map/Map.model.json: a top-down check image (X to the right,
world -Z at the top, i.e. north row of plots on top). Markers are drawn as outlined boxes
with labels, SpotPoint / StandPoint attachments as arrows along their look direction."""
import json
import math
import os
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon, FancyArrow

HERE = os.path.dirname(os.path.abspath(__file__))
data = json.load(open(os.path.join(HERE, "Map.model.json")))

LABELS = {"Spawn", "DeliveryZone", "BuildStand", "Shelf", "Computer", "FuseBox", "WallSocket", "Lever",
          "BarrierGate", "Sign"}


def corners(cf, size):
    x, y, z = cf[0:3]
    r = cf[3:12]
    hx, hz = size[0] / 2, size[2] / 2
    pts = []
    for sx, sz in ((-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)):
        pts.append((x + r[0] * sx + r[2] * sz, z + r[6] * sx + r[8] * sz))
    return pts


fig, ax = plt.subplots(figsize=(24, 12), dpi=100)
items = []


def walk(n, path):
    if n["ClassName"] in ("Part", "SpawnLocation"):
        items.append((n, path))
    for c in n.get("Children", []):
        walk(c, path + [n.get("Name", "Map")])


walk(data, [])
labels = []
arrows = []
for n, path in sorted(items, key=lambda t: t[0]["Properties"]["CFrame"][1] + t[0]["Properties"]["Size"][1] / 2):
    pr = n["Properties"]
    size = pr["Size"]
    cf = pr["CFrame"]
    if pr.get("Shape") == "Ball" and size[0] < 1:
        continue
    if "Ground" == n["Name"]:
        continue
    marker = pr.get("Transparency") == 1
    col = pr.get("Color", [0.5, 0.5, 0.5])
    # an upright cylinder has its axis on Y: footprint is the diameter
    if abs(cf[3 + 4]) < 0.99:  # rolled (upright cylinder): footprint from rotated extents
        ex = sum(abs(cf[3 + k]) * size[k] / 2 for k in range(3))
        ez = sum(abs(cf[3 + 6 + k]) * size[k] / 2 for k in range(3))
        pts = [(cf[0] - ex, cf[2] - ez), (cf[0] + ex, cf[2] - ez), (cf[0] + ex, cf[2] + ez), (cf[0] - ex, cf[2] + ez)]
    else:
        pts = corners(cf, size)
    if marker:
        ax.add_patch(Polygon(pts, closed=True, fill=True, facecolor=(1, 0.3, 0.9, 0.25), edgecolor=(0.8, 0, 0.6), lw=0.8))
    else:
        ax.add_patch(Polygon(pts, closed=True, facecolor=col, edgecolor=(0, 0, 0, 0.35), lw=0.3))
    name = n["Name"]
    if name in LABELS or re.fullmatch(r"(Pad|Stage)\d", name):
        labels.append((cf[0], cf[2], name))
    for c in n.get("Children", []):
        if c["ClassName"] == "Attachment" and c["Name"] in ("SpotPoint", "StandPoint"):
            ac = c["Properties"]["CFrame"]
            # world look = -Z axis of (part rotation * attachment rotation)
            r = cf[3:12]
            a = ac[3:12]
            m = [[sum(r[3 * i + k] * a[3 * k + j] for k in range(3)) for j in range(3)] for i in range(3)]
            lx, lz = -m[0][2], -m[2][2]
            arrows.append((cf[0], cf[2], lx, lz))
for x, z, lx, lz in arrows:
    ax.add_patch(FancyArrow(x, z, lx * 4, lz * 4, width=0.5, head_width=1.6, head_length=1.6, color="red", zorder=5))
for x, z, name in labels:
    ax.text(x, z, name, fontsize=5, ha="center", va="center", zorder=6, color="black",
            bbox=dict(boxstyle="round,pad=0.1", fc="white", ec="none", alpha=0.7))
ax.set_xlim(-190, 190)
ax.set_ylim(110, -110)
ax.set_aspect("equal")
ax.set_title("Top-down: north row Plot1-3 (top, left to right), south row Plot4-6 (bottom); street in the middle. "
             "Red arrows = SpotPoint/StandPoint look direction; magenta = invisible markers")
ax.set_facecolor("#6fae5a")
fig.tight_layout()
out = os.path.join(HERE, "topdown.png")
fig.savefig(out)
print("wrote", out)
