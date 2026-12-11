#!/usr/bin/env python3
"""Generates map/Map.model.json (Rojo 7 .model.json) for Workspace.Map.

World: a street ("Gearwood Lane") runs along the X axis, with a town Square in its
middle. Six plots sit in two rows of three facing the street. Every plot is built in a
local frame, then placed with a transform:

  local frame: x to the right, z toward the street (the plot "front"), y up.
  plot = 100 (x) by 50 (z). Workshop x 0..40, z 0..36 (40x36), with a yard in front of it
  (z 36..50). Pizzeria x 40..100, z 0..50 (60x50). They share the wall at x = 40,
  which holds the backstage door (z 4..10). The pizzeria has a street door (front wall, x 66..74) and the
  backstage door; the "Grand Opening" Barrier blocks both until bought.
  Plots 1-3: north row (identity). Plots 4-6: south row (rotated 180 degrees).

SPOT / FACING CONVENTION (binding for the services):
  * Every Stage<i> and Pad<i> part has an Attachment named SpotPoint, sitting on the top
    surface of the marker part. The attachment's look direction, i.e. the -Z axis of its
    world CFrame (WorldCFrame.LookVector), points where a bot standing there should face:
      - Stage1..3: from the stage toward the dining hall (the audience), local +z.
      - Pad1..4:   from the wall pad toward the workshop's open floor, local +x.
    Place a bot with  CFrame.lookAlong(att.WorldPosition, att.WorldCFrame.LookVector).
  * BuildStand has StandPoint (top surface centre, facing the open floor/door) and
    CablePoint (above and behind the stand, for the power cable).

All markers (Spawn, DeliveryZone, Pad/Stage spots, Waypoints, HallLights, ...) are
anchored, Transparency 1, CanCollide false, CanQuery false. Services add the
ProximityPrompts at runtime (Ruling R6); none are baked here.
"""
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))

# ---------------------------------------------------------------- palette
def rgb(h):
    h = h.lstrip("#")
    return [round(int(h[i:i + 2], 16) / 255, 4) for i in (0, 2, 4)]

NAVY = rgb("#14204a")
DEEP = rgb("#0c1433")
YELLOW = rgb("#ffc93c")
CREAM = rgb("#f4e9d0")
RED = rgb("#c8323c")
TEAL = rgb("#3fa7a0")
GREY = rgb("#8a93a6")
STEEL = rgb("#5b6577")
WOOD = rgb("#9a6b3f")
GRASS = rgb("#6fae5a")
ASPHALT = rgb("#3a3f4b")
STONE = rgb("#c9c2b0")
WHITE = rgb("#ffffff")
PINK = rgb("#f08aa8")
GREEN = rgb("#3f8f4f")

FLOOR = 0.6          # top of every building floor
WALL_H = 12
PLOT_W, PLOT_D = 100, 50
STREET_HALF = 20     # street occupies z in [-20, 20]
PLOT_X0 = [-160, -50, 60]

part_count = 0


def node(cls, name, props=None, attrs=None, children=None):
    n = {"ClassName": cls, "Name": name}
    props = dict(props) if props else {}
    if attrs:
        # Rojo 7.7 only reads attributes from Properties.Attributes, as typed values
        props["Attributes"] = {k: {"Float64": v} for k, v in attrs.items()}
    if props:
        n["Properties"] = props
    if children:
        n["Children"] = children
    return n


def ry(psi):
    c, s = math.cos(psi), math.sin(psi)
    return [[round(c, 6), 0, round(s, 6)], [0, 1, 0], [round(-s, 6), 0, round(c, 6)]]


def cframe(pos, psi, upright=False):
    """upright: roll 90 degrees about Z first, so a Cylinder (axis = X) stands on end."""
    m = ry(psi)
    if upright:
        c, s = m[0][0], m[0][2]
        m = [[0, -c, s], [1, 0, 0], [0, s, c]]
    # Rojo CFrame: flat 12 numbers, position then the rotation matrix rows
    return [round(v, 4) for v in pos] + [v for row in m for v in row]


class Plot:
    """Local-frame builder for one plot; emits world-space parts."""

    def __init__(self, index):
        self.index = index
        k = (index - 1) % 3
        self.x0 = PLOT_X0[k]
        self.south = index > 3

    def to_world(self, x, z):
        if not self.south:
            return self.x0 + x, -70 + z
        return self.x0 + PLOT_W - x, 70 - z

    def yaw(self, local_yaw):
        return local_yaw + (math.pi if self.south else 0)

    def world_dir(self, dx, dz):
        return (-dx, -dz) if self.south else (dx, dz)

    def part(self, name, x, y, z, sx, sy, sz, color, material="Plastic", yaw=0.0,
             marker=False, shape=None, transparency=None, collide=None, extra=None,
             children=None, attrs=None, upright=False):
        global part_count
        part_count += 1
        wx, wz = self.to_world(x, z)
        props = {
            "Anchored": True,
            "Size": [sx, sy, sz],
            "CFrame": cframe([wx, y, wz], self.yaw(yaw), upright),
            "Color": color,
            "Material": material,
            "TopSurface": "Smooth",
            "BottomSurface": "Smooth",
        }
        if marker:
            props["Transparency"] = 1
            props["CanCollide"] = False
            props["CanQuery"] = False
            props["CanTouch"] = False
            props["CastShadow"] = False
        if transparency is not None:
            props["Transparency"] = transparency
        if collide is not None:
            props["CanCollide"] = collide
        if shape:
            props["Shape"] = shape
        if extra:
            props.update(extra)
        return node("Part", name, props, attrs, children)

    def attachment(self, name, oy, look_local):
        """Attachment on a part (part yaw = plot yaw), looking along look_local (dx, dz)
        given in the plot's local frame. Returns the node; relative yaw cancels the part's
        own yaw only when the part has local yaw 0 (all markers here do)."""
        wdx, wdz = self.world_dir(*look_local)
        att_world = math.atan2(-wdx, -wdz)
        part_world = self.yaw(0.0)
        rel = att_world - part_world
        return node("Attachment", name, {"CFrame": cframe([0, oy, 0], rel)})


def sign_gui(name, text, face, canvas, color=YELLOW, bg=None, textname="Label"):
    label = node("TextLabel", textname, {
        "Size": {"UDim2": [[1, 0], [1, 0]]},
        "BackgroundTransparency": 1 if bg is None else 0,
        "Text": text,
        "TextScaled": True,
        "TextColor3": color,
        "Font": "FredokaOne",
    })
    if bg is not None:
        label["Properties"]["BackgroundColor3"] = bg
    return node("SurfaceGui", name, {"Face": face, "CanvasSize": canvas, "SizingMode": "FixedSize"},
                None, [label])


def wall(p, folder, name, axis, fixed, a0, a1, thick, openings=(), color=CREAM,
         material="Concrete", height=WALL_H):
    """Wall along `axis` ('x': runs along x at z=fixed; 'z': runs along z at x=fixed)
    from a0..a1, with openings (o0, o1, y0, y1) measured from the floor top."""
    segs = []
    cur = a0
    for o0, o1, y0, y1 in sorted(openings):
        if o0 > cur:
            segs.append((cur, o0, 0, height))
        if y0 > 0:
            segs.append((o0, o1, 0, y0))
        if y1 < height:
            segs.append((o0, o1, y1, height))
        cur = o1
    if cur < a1:
        segs.append((cur, a1, 0, height))
    for i, (s0, s1, h0, h1) in enumerate(segs):
        length, h = s1 - s0, h1 - h0
        c = (s0 + s1) / 2
        y = FLOOR + h0 + h / 2
        if axis == "x":
            folder.append(p.part(f"{name}{i}", c, y, fixed, length, h, thick, color, material))
        else:
            folder.append(p.part(f"{name}{i}", fixed, y, c, thick, h, length, color, material))


def build_plot(index):
    p = Plot(index)
    kids = []          # direct children of Plot<i> (markers and named furniture)
    shell = []         # walls and floors
    deco = []          # decor
    hall = []          # tables, etc.

    # ---------------- ground slabs & floors
    shell.append(p.part("WorkshopFloor", 20, FLOOR / 2, 18, 40, FLOOR, 36, GREY, "Concrete"))
    shell.append(p.part("Yard", 20, 0.15, 43, 40, 0.3, 14, STONE, "Slate"))
    shell.append(p.part("PizzeriaFloor", 70, 0.25, 25, 60, 0.5, 50, CREAM, "SmoothPlastic"))
    # 6-stud checker (8 rows of 6.25 studs, 10 columns of 6 studs)
    for r in range(8):
        for c in range(10):
            if (r + c) % 2 == 0:
                shell.append(p.part(f"Tile_{r}_{c}", 43 + c * 6, 0.55, 3.125 + r * 6.25, 6, 0.1, 6.25,
                                    NAVY, "SmoothPlastic"))

    # ---------------- workshop walls
    wk = []
    wall(p, wk, "WBack", "x", 0.5, 0, 40, 1, color=rgb("#aab4c8"))
    wall(p, wk, "WFront", "x", 35.5, 0, 40, 1,
         openings=[(9, 19, 0, 10), (30, 34, 0, 10)], color=rgb("#aab4c8"))
    wall(p, wk, "WWest", "z", 0.5, 0, 36, 1, color=rgb("#aab4c8"))
    # shared wall x=40 with the backstage door z 4..10
    wall(p, wk, "Shared", "z", 40, 0, 50, 1, openings=[(4, 10, 0, 9)], color=CREAM)
    # ---------------- pizzeria walls
    pz = []
    wall(p, pz, "PFront", "x", 49.5, 40.5, 100, 1,
         openings=[(46, 54, 3, 9), (56, 62, 3, 9), (66, 74, 0, 10), (78, 84, 3, 9), (90, 98, 3, 9)], color=CREAM)
    wall(p, pz, "PEast", "z", 99.5, 0, 50, 1, color=CREAM)
    wall(p, pz, "PBack", "x", 0.5, 40.5, 100, 1, color=CREAM)
    for x0, w in ((46, 8), (56, 6), (78, 6), (90, 8)):
        pz.append(p.part(f"Window{x0}", x0 + w / 2, FLOOR + 6, 49.5, w, 6, 0.3,
                         rgb("#9fd8ff"), "Glass", transparency=0.55))
    # navy wainscot and marquee parapet on the pizzeria front
    pz.append(p.part("FrontTrim", 70, FLOOR + 1.2, 50.2, 59, 2.4, 0.4, NAVY, "SmoothPlastic"))
    pz.append(p.part("Marquee", 70, FLOOR + WALL_H + 2.5, 49.5, 40, 5, 0.8, NAVY, "SmoothPlastic",
                     children=[sign_gui("MarqueeText", "GEARWOOD PIZZA", "Back", [1200, 150], YELLOW)]))
    for i in range(27):
        pz.append(p.part(f"Bulb{i}", 51 + i * 1.5, FLOOR + WALL_H + 0.35, 50.0, 0.7, 0.7, 0.7,
                         YELLOW, "Neon", shape="Ball", collide=False))
    wk.append(p.part("RoofTrim", 20, FLOOR + WALL_H + 0.25, 35.5, 40, 0.5, 1.2, NAVY, "SmoothPlastic"))
    # ---------------- roll-up delivery door (raised, ribbed) over the opening
    door_slats = []
    for i in range(4):
        door_slats.append(p.part(f"Slat{i}", 14, FLOOR + 10.4 + i * 0.5, 35.5, 10, 0.4, 0.6, STEEL, "Metal"))
    deco.extend(door_slats)
    deco.append(p.part("RollerBox", 14, FLOOR + 11.5, 35.0, 10.5, 1.4, 1.4, rgb("#aab4c8"), "Metal", yaw=0))
    deco.append(p.part("DeliveryStripe", 14, 0.32, 38, 10, 0.05, 4, YELLOW, "SmoothPlastic", collide=False))
    deco.append(p.part("ManDoorFrame", 32, FLOOR + 10.3, 35.5, 4.6, 0.6, 1.2, NAVY, "SmoothPlastic"))
    # backstage door frame (both sides)
    deco.append(p.part("FrontDoorFrame", 70, FLOOR + 10.3, 49.5, 8.6, 0.6, 1.2, NAVY, "SmoothPlastic"))
    deco.append(p.part("BackstageFrame", 40, FLOOR + 9.3, 7, 1.4, 0.6, 6.6, NAVY, "SmoothPlastic"))
    deco.append(p.part("BackstageSign", 38.9, FLOOR + 10.8, 7, 0.2, 1.4, 5.5, YELLOW, "SmoothPlastic",
                       children=[sign_gui("BackstageText", "BACKSTAGE", "Left", [500, 140], DEEP)]))

    # ---------------- WORKSHOP interior (local x 1..39, z 1..35)
    kids.append(p.part("Spawn", 24, FLOOR + 0.1, 29, 4, 0.2, 4, YELLOW, marker=True))
    kids.append(p.part("DeliveryZone", 14, FLOOR + 0.1, 31, 8, 0.2, 7, YELLOW, marker=True))
    # build stand (visible) with sockets
    kids.append(p.part("BuildStand", 20, FLOOR + 0.5, 16, 8, 1, 8, NAVY, "Metal", children=[
        p.attachment("StandPoint", 0.5, (0, 1)),
        node("Attachment", "CablePoint", {"CFrame": cframe([0, 6, 3.5], 0)}),
    ]))
    for i, (dx, dz) in enumerate([(-3, -3), (3, -3), (-3, 3), (3, 3)]):
        deco.append(p.part(f"StandSocket{i}", 20 + dx, FLOOR + 1.1, 16 + dz, 1, 0.2, 1, TEAL, "Neon", collide=False))
    deco.append(p.part("StandPost", 20, FLOOR + 4, 19.5, 1, 7, 1, STEEL, "Metal"))
    # shelf, computer, fuse box, wall socket, lever
    kids.append(p.part("Shelf", 12, FLOOR + 4, 2.5, 12, 8, 3, WOOD, "Wood"))
    for i in range(3):
        deco.append(p.part(f"ShelfBoard{i}", 12, FLOOR + 1.5 + i * 2.5, 3.9, 11.4, 0.3, 0.4, STEEL, "Metal"))
    kids.append(p.part("Computer", 28, FLOOR + 1.4, 3, 6, 2.8, 3, DEEP, "Metal", children=[
        node("Attachment", "Screen", {"CFrame": cframe([0, 2.5, 1.2], 0)})]))
    deco.append(p.part("ComputerScreen", 28, FLOOR + 4.2, 3.9, 4.4, 2.8, 0.3, TEAL, "Neon", collide=False))
    kids.append(p.part("FuseBox", 35, FLOOR + 4.5, 1.4, 3.5, 4.5, 1.2, RED, "Metal"))
    kids.append(p.part("WallSocket", 39.2, FLOOR + 3.2, 20, 0.5, 1.6, 2.4, YELLOW, "Metal"))
    deco.append(p.part("WallSocketPlate", 39.4, FLOOR + 3.2, 20, 0.2, 2.4, 3.2, STEEL, "Metal"))
    kids.append(p.part("Lever", 37.5, FLOOR + 1.6, 12, 1.2, 3.2, 1.2, STEEL, "Metal", children=[
        p.part("LeverHandle", 37.5, FLOOR + 3.5, 12, 0.6, 0.6, 2.4, RED, "SmoothPlastic", yaw=0)]))
    deco.append(p.part("RecycleBin", 37, FLOOR + 1.6, 30, 3, 3.2, 3, GREEN, "Metal"))
    deco.append(p.part("Workbench", 32, FLOOR + 1.8, 9.5, 6, 3.6, 3, WOOD, "Wood"))
    # display pads on the west wall (visible pedestal + invisible spot marker, facing +x)
    for i in range(4):
        z = 10 + i * 7
        deco.append(p.part(f"PadBase{i+1}", 5, FLOOR + 0.3, z, 6.4, 0.6, 6.4, NAVY, "Metal"))
        deco.append(p.part(f"PadRing{i+1}", 5, FLOOR + 0.62, z, 5.4, 0.05, 5.4, YELLOW, "Neon", collide=False))
        kids.append(p.part(f"Pad{i+1}", 5, FLOOR + 0.8, z, 5, 0.2, 5, YELLOW, marker=True, children=[
            p.attachment("SpotPoint", 0.1, (1, 0))]))

    # ---------------- PIZZERIA interior (local x 41..99, z 1..49)
    # stage along the back wall, raised 2 studs
    stage_top = FLOOR + 2
    deco.append(p.part("StageDeck", 70, FLOOR + 1, 7, 44, 2, 12, rgb("#7a3b2e"), "WoodPlanks"))
    deco.append(p.part("StageFront", 70, FLOOR + 1, 13.1, 44, 2, 0.2, YELLOW, "Neon", collide=False))
    for i in range(3):
        x = 56 + i * 14
        kids.append(p.part(f"Stage{i+1}", x, stage_top + 0.1, 8, 6, 0.2, 6, RED, marker=True, children=[
            p.attachment("SpotPoint", 0.1, (0, 1))]))
        deco.append(p.part(f"StageRing{i+1}", x, stage_top + 0.02, 8, 6, 0.05, 6, YELLOW, "Neon", collide=False))
    # curtains: back drop and side drapes
    for i in range(8):
        deco.append(p.part(f"Curtain{i}", 49.5 + i * 5.9, stage_top + 5, 1.5, 5.4, 10, 0.8,
                           RED if i % 2 == 0 else rgb("#9e2430"), "Fabric"))
    deco.append(p.part("DrapeL", 48.5, stage_top + 5, 7, 1, 10, 11, RED, "Fabric"))
    deco.append(p.part("DrapeR", 91.5, stage_top + 5, 7, 1, 10, 11, RED, "Fabric"))
    deco.append(p.part("Valance", 70, stage_top + 10.3, 11, 44, 1.4, 0.8, YELLOW, "Fabric"))

    # stage lights (fixtures with spotlights aimed down) and hall lights (invisible PointLights)
    sl = []
    for i in range(4):
        x = 52 + i * 12
        sl.append(p.part(f"Light{i+1}", x, FLOOR + 10.8, 11, 1.4, 1.4, 1.4, STEEL, "Metal", children=[
            node("SpotLight", "Spot", {"Face": "Bottom", "Angle": 60, "Range": 30, "Brightness": 2,
                                       "Color": WHITE}),
        ]))
        sl.append(p.part(f"Lens{i+1}", x, FLOOR + 10.0, 11, 1, 0.2, 1, YELLOW, "Neon", collide=False))
    hl = []
    for i, (x, z) in enumerate([(50, 22), (70, 22), (90, 22), (50, 40), (70, 40), (90, 40)]):
        hl.append(p.part(f"HallLight{i+1}", x, FLOOR + 10.5, z, 1, 1, 1, YELLOW, marker=True, children=[
            node("PointLight", "Light", {"Brightness": 1.2, "Range": 26,
                                         "Color": rgb("#ffe2a8"), "Shadows": False})]))
    # tables (3 columns x 3 rows) and audience guests
    for ci, x in enumerate((56, 70, 84)):
        for ri, z in enumerate((26, 35, 43)):
            hall.append(p.part(f"Table{ci}{ri}", x, FLOOR + 2.6, z, 0.4, 6, 6, WOOD, "Wood", shape="Cylinder",
                               upright=True))
            hall.append(p.part(f"TableLeg{ci}{ri}", x, FLOOR + 1.2, z, 1, 2.4, 1, STEEL, "Metal"))
    aud = []
    guests = [(61, 26), (75, 26), (89, 26), (61, 35), (75, 35), (89, 35), (51, 43), (77, 43)]
    colors = [PINK, TEAL, rgb("#e8c547"), rgb("#8fb8ff"), rgb("#ff9f6b"), rgb("#b79cff"), rgb("#7fd18b"), rgb("#f2a1c4")]
    for i, ((x, z), col) in enumerate(zip(guests, colors)):
        aud.append(node("Model", f"Guest{i+1}", None, {"BobPhase": i * 0.7}, [
            p.part("Body", x, FLOOR + 2.0, z, 2.2, 2.4, 1.6, col, "SmoothPlastic", marker=False),
            p.part("Head", x, FLOOR + 4.0, z, 1.8, 1.8, 1.8, rgb("#f3d3b0"), "SmoothPlastic", shape="Ball"),
        ]))
    for g in aud:
        for c in g["Children"]:
            c["Properties"]["CanCollide"] = False
    # waypoints for night wanderers: aisle crossings, all on open floor
    wps = []
    # 4 in the workshop's open floor (clear of furniture, pads, stand), 4 in the dining hall aisles
    wp_pts = [(13, 23), (30, 18), (31, 28), (24, 8), (50, 20), (77, 20), (91, 31), (63, 31)]
    for i, (x, z) in enumerate(wp_pts):
        wps.append(p.part(f"W{i+1}", x, FLOOR + 0.1, z, 2, 0.2, 2, TEAL, marker=True))

    # ---------------- Barrier: BarrierGate blocks the backstage door, BarrierFrontGate the street
    # door (a service removes the whole Barrier model when the pizzeria is bought).
    # BarrierSign (price) faces the workshop at the backstage door; FrontSign faces the street.
    bar = node("Model", "Barrier", None, None, [
        p.part("BarrierGate", 41.5, FLOOR + 4.5, 7, 1, 9, 6.4, YELLOW, "Metal"),
        p.part("BarrierStripe0", 41.0, FLOOR + 2.0, 7, 0.2, 1.4, 6.4, DEEP, "SmoothPlastic", collide=False),
        p.part("BarrierStripe1", 41.0, FLOOR + 5.5, 7, 0.2, 1.4, 6.4, DEEP, "SmoothPlastic", collide=False),
        p.part("BarrierFrontGate", 70, FLOOR + 5, 48.5, 8, 10, 1, YELLOW, "Metal"),
        p.part("BarrierFrontStripe", 70, FLOOR + 3.5, 48.0, 8, 1.4, 0.2, DEEP, "SmoothPlastic", collide=False),
        p.part("FrontSign", 70, FLOOR + 8.0, 50.4, 7, 1.8, 0.3, DEEP, "SmoothPlastic", collide=False, children=[
            sign_gui("FrontGui", "GRAND OPENING SOON", "Back", [700, 180], YELLOW, textname="Text")]),
        p.part("BarrierSign", 38.6, FLOOR + 6.0, 7, 0.3, 2.6, 5.4, DEEP, "SmoothPlastic", collide=False, children=[
            sign_gui("PriceGui", "GRAND OPENING", "Left", [540, 260], YELLOW, textname="Price")]),
    ])
    # ---------------- Sign at the street end of the plot
    sign = p.part("Sign", 20, FLOOR + 4.5, 47, 14, 5, 0.6, NAVY, "SmoothPlastic", children=[
        sign_gui("OwnerLabel", "Empty plot", "Back", [1120, 400], YELLOW)])
    deco.append(p.part("SignPostL", 14, FLOOR + 1.6, 47, 0.8, 3.2, 0.8, STEEL, "Metal"))
    deco.append(p.part("SignPostR", 26, FLOOR + 1.6, 47, 0.8, 3.2, 0.8, STEEL, "Metal"))

    plot = node("Model", f"Plot{index}", None, {"PlotIndex": index}, [
        node("Folder", "Workshop", None, None, wk),
        node("Folder", "Pizzeria", None, None, pz),
        node("Folder", "Floors", None, None, shell),
        node("Folder", "Decor", None, None, deco),
        node("Folder", "Tables", None, None, hall),
        *kids,
        bar, sign,
        node("Folder", "Waypoints", None, None, wps),
        node("Folder", "HallLights", None, None, hl),
        node("Folder", "Audience", None, None, aud),
        node("Folder", "StageLights", None, None, sl),
    ])
    return plot


def build_square():
    parts = []
    global part_count

    def sp(name, x, y, z, sx, sy, sz, color, material="Plastic", shape=None, collide=None, children=None, yaw=0.0, extra=None, marker=False):
        global part_count
        part_count += 1
        props = {"Anchored": True, "Size": [sx, sy, sz], "CFrame": cframe([x, y, z], yaw),
                 "Color": color, "Material": material, "TopSurface": "Smooth", "BottomSurface": "Smooth"}
        if shape:
            props["Shape"] = shape
        if collide is not None:
            props["CanCollide"] = collide
        if marker:
            props.update({"Transparency": 1, "CanCollide": False, "CanQuery": False})
        if extra:
            props.update(extra)
        return node("Part", name, props, None, children)

    parts.append(sp("Ground", 0, -1, 0, 420, 2, 220, GRASS, "Grass"))
    parts.append(sp("Street", 0, 0.1, 0, 360, 0.2, 40, ASPHALT, "Asphalt"))
    parts.append(sp("Plaza", 0, 0.2, 0, 64, 0.2, 40, STONE, "Cobblestone"))
    for i, x in enumerate(v for v in range(-165, 166, 30) if abs(v) > 40):
        parts.append(sp(f"LaneDash{i}", x, 0.22, 0, 8, 0.05, 0.6, YELLOW, collide=False))
    # fountain
    parts.append(sp("FountainBasin", 0, 1.2, 0, 14, 2, 14, STEEL, "Concrete", shape="Cylinder", yaw=0,
                    extra={}))
    parts.append(sp("FountainWater", 0, 2.3, 0, 12, 0.2, 12, rgb("#6ec6ff"), "Glass", shape="Cylinder", collide=False))
    parts.append(sp("FountainPillar", 0, 4, 0, 2, 4, 2, STONE, "Concrete"))
    parts.append(sp("ClockFace", 0, 7, 0, 3.4, 3.4, 0.6, CREAM, "SmoothPlastic", shape="Cylinder"))
    # fountain cylinders need upright rotation (Cylinder axis is X)
    for pr in parts:
        if pr["Name"] in ("FountainBasin", "FountainWater"):
            pr["Properties"]["CFrame"][3:] = [0, -1, 0, 1, 0, 0, 0, 0, 1]
            s = pr["Properties"]["Size"]
            pr["Properties"]["Size"] = [s[1], s[0], s[2]]
        if pr["Name"] == "ClockFace":
            pr["Properties"]["CFrame"][3:] = [0, 0, 1, 0, 1, 0, -1, 0, 0]
            s = pr["Properties"]["Size"]
            pr["Properties"]["Size"] = [s[2], s[1], s[0]]
    # SpawnLocation (Neutral) so Play works before PlotService teleports players
    part_count += 1
    parts.append(node("SpawnLocation", "SquareSpawn", {
        "Anchored": True, "Size": [8, 1, 8], "CFrame": cframe([0, 0.8, 12], 0), "Color": YELLOW,
        "Material": "SmoothPlastic", "Neutral": True, "Duration": 0, "TopSurface": "Smooth",
        "BottomSurface": "Smooth", "Transparency": 0.2,
    }))
    # lamp posts with warm lights
    for i, x in enumerate((-140, -100, -70, 70, 100, 140)):
        for j, z in enumerate((-16, 16)):
            parts.append(sp(f"LampPost{i}{j}", x, 5, z, 0.8, 10, 0.8, DEEP, "Metal"))
            parts.append(sp(f"LampHead{i}{j}", x, 10.4, z, 1.6, 1.6, 1.6, YELLOW, "Neon", shape="Ball", children=[
                node("PointLight", "Light", {"Brightness": 1, "Range": 22, "Color": rgb("#ffe2a8")})]))
    # benches and planters
    for i, x in enumerate((-24, 24)):
        parts.append(sp(f"Bench{i}", x, 1.4, -15, 6, 0.6, 2, WOOD, "Wood"))
        parts.append(sp(f"Planter{i}", x, 1.4, 15, 5, 2, 3, GREEN, "Grass"))
    # welcome sign
    parts.append(sp("WelcomeBoard", 0, 5, -18, 20, 5, 0.6, NAVY, "SmoothPlastic", children=[
        sign_gui("WelcomeGui", "GEARWOOD LANE", "Back", [1000, 250], YELLOW)]))
    parts.append(sp("WelcomePostL", -9, 2.5, -18, 0.8, 5, 0.8, STEEL, "Metal"))
    parts.append(sp("WelcomePostR", 9, 2.5, -18, 0.8, 5, 0.8, STEEL, "Metal"))
    return node("Folder", "Square", None, None, parts)


def main():
    plots = [build_plot(i) for i in range(1, 7)]
    square = build_square()
    root = node("Folder", "Map", None, None, [
        node("Folder", "Plots", None, None, plots),
        square,
    ])
    del root["Name"]  # Rojo names the instance from the project key ("Map")
    out = os.path.join(HERE, "Map.model.json")
    with open(out, "w") as f:
        json.dump(root, f, separators=(",", ":"))
    print(f"wrote {out}: {part_count} parts, {os.path.getsize(out)//1024} KiB")


if __name__ == "__main__":
    main()
