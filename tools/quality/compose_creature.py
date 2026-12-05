#!/usr/bin/env python
"""Joins the frames of `sc_lobo.gd` into one strip per clip, a GIF and an MP4 per clip (ART-78).

    python tools/quality/compose_creature.py --frames build/lobo_frames --out <folder> [--poses 8]

For each clip folder in --frames (with `side_NNN.png` and `front_NNN.png`) it writes to --out:
  <clip>_strip.png   two rows (side, front three-quarter) of N poses evenly spread over the clip, labeled
  <clip>.gif         both cameras side by side (loops; the looping clips are repeated 3 times in the mp4)
  <clip>.mp4         same, H.264, for the devlog
It needs Pillow and ffmpeg on the PATH.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw

LOOPING = ("Idle", "Walk", "Trot", "Run")
CELL = (480, 270)


def strip(clip_dir: str, clip: str, poses: int, out: str) -> None:
	side = sorted(glob.glob(os.path.join(clip_dir, "side_*.png")))
	front = sorted(glob.glob(os.path.join(clip_dir, "front_*.png")))
	n = len(side)
	idx = [round(i * (n - 1) / (poses - 1)) for i in range(poses)]
	sheet = Image.new("RGB", (CELL[0] * poses, CELL[1] * 2), (40, 42, 46))
	draw = ImageDraw.Draw(sheet)
	for col, i in enumerate(idx):
		for row, files in enumerate((side, front)):
			im = Image.open(files[i]).convert("RGB")
			w, h = im.size
			# Crop the middle band where the animal is, then fit the cell.
			box = (int(w * 0.12), int(h * 0.08), int(w * 0.88), int(h * 0.92))
			im = im.crop(box).resize(CELL, Image.LANCZOS)
			sheet.paste(im, (col * CELL[0], row * CELL[1]))
		draw.text((col * CELL[0] + 8, 6), "%s  %d/%d  %.2fs" % (clip, i + 1, n, i / 30.0), fill=(255, 255, 255))
	sheet.save(os.path.join(out, "%s_strip.png" % clip))


def video(clip_dir: str, clip: str, out: str) -> None:
	ff = shutil.which("ffmpeg")
	if ff is None:
		print("ffmpeg not found: no gif/mp4")
		return
	loops = 3 if clip in LOOPING else 1
	common = ["-framerate", "30", "-stream_loop", str(loops - 1)]
	inputs = common + ["-i", os.path.join(clip_dir, "side_%03d.png")] + common + ["-i", os.path.join(clip_dir, "front_%03d.png")]
	flt = "[0:v]crop=iw*0.76:ih*0.84:iw*0.12:ih*0.08,scale=640:-2[a];[1:v]crop=iw*0.76:ih*0.84:iw*0.12:ih*0.08,scale=640:-2[b];[a][b]hstack=inputs=2"
	subprocess.run([ff, "-y", "-loglevel", "error"] + inputs + ["-filter_complex", flt + ",format=yuv420p",
			"-c:v", "libx264", "-crf", "20", os.path.join(out, "%s.mp4" % clip)], check=True)
	subprocess.run([ff, "-y", "-loglevel", "error"] + inputs + ["-filter_complex",
			flt.replace("scale=640", "scale=420") + ",split[s0][s1];[s0]palettegen=max_colors=96[p];[s1][p]paletteuse=dither=bayer:bayer_scale=4",
			"-loop", "0", os.path.join(out, "%s.gif" % clip)], check=True)


def main() -> None:
	ap = argparse.ArgumentParser()
	ap.add_argument("--frames", required=True)
	ap.add_argument("--out", required=True)
	ap.add_argument("--poses", type=int, default=8)
	args = ap.parse_args()
	os.makedirs(args.out, exist_ok=True)
	for clip_dir in sorted(glob.glob(os.path.join(args.frames, "*", ""))):
		clip = os.path.basename(os.path.normpath(clip_dir))
		if not glob.glob(os.path.join(clip_dir, "side_*.png")):
			continue
		strip(clip_dir, clip, args.poses, args.out)
		video(clip_dir, clip, args.out)
		print("ok", clip)


if __name__ == "__main__":
	sys.exit(main())
