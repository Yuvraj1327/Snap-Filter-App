"""Render thumbnails / previews of finished GLBs on the clay mannequin (headless Blender). Works for ALL catalogue models,
including the ten originals, because it imports the exported GLB instead of regenerating anything.

    blender -b -P lens_studio/blender/render_previews.py -- --jobs jobs.json [--size 384] [--samples 14]

jobs.json: [{"id": "...", "glb": "path.glb", "front": "out_front.png", "side": "out_side.png"}, ...]
The GLB and its textures are never modified. A preview is a render of THIS model on a plain mannequin head, not a photo of a person.
"""
import json
import sys
from pathlib import Path

import math

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_filters as gf  # noqa: E402


def render_one(job: dict, size: int, samples: int):
    gf.clear_scene()
    gf.build_mannequin()
    bpy.ops.import_scene.gltf(filepath=job["glb"])
    for key, yaw in (("front", 0), ("side", 70)):
        gf.setup_render(Path(job[key]), yaw, size=size, elev_deg=0)
        # frame the part that matters: hairstyles from a bit above and further back, beards closer on the lower face
        target, r = (Vector((0, 0, 0.03)), 0.74) if job.get("kind") == "hair" else (Vector((0, 0, -0.075)), 0.50)
        cam = bpy.context.scene.camera
        a = math.radians(yaw)
        cam.location = target + Vector((math.sin(a) * r, -math.cos(a) * r, 0.0))
        cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
        bpy.context.scene.cycles.samples = samples
        bpy.context.scene.render.image_settings.file_format = "PNG"
        bpy.ops.render.render(write_still=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    jobs = json.loads(Path(argv[argv.index("--jobs") + 1]).read_text())
    size = int(argv[argv.index("--size") + 1]) if "--size" in argv else 384
    samples = int(argv[argv.index("--samples") + 1]) if "--samples" in argv else 14
    for j in jobs:
        render_one(j, size, samples)
        print("rendered", j["id"], flush=True)


if __name__ == "__main__":
    main()
