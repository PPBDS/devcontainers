# Python checks for the finished image: the stack imports, imageio uses the
# system ffmpeg, and images and animations are written for real.
import os, subprocess, sys, tempfile

assert sys.version_info[:2] == (3, 12), sys.version

import numpy, pandas, seaborn, sklearn, statsmodels, ipykernel, plotly, altair  # noqa: E401,F401
import folium, itables, shiny, shinylive, skimage, imageio, imageio_ffmpeg     # noqa: E401,F401
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.animation import FFMpegWriter, FuncAnimation, PillowWriter
from PIL import Image

exe = imageio_ffmpeg.get_ffmpeg_exe()
assert exe == "/usr/bin/ffmpeg", exe
subprocess.run([exe, "-version"], check=True, capture_output=True)

d = tempfile.mkdtemp()
png = os.path.join(d, "a.png")
Image.new("RGB", (20, 10), "red").save(png)
assert Image.open(png).size == (20, 10)

fig, ax = plt.subplots(figsize=(1, 1))
(line,) = ax.plot([], [])
anim = FuncAnimation(fig, lambda i: line.set_data([0, i], [0, i]), frames=3)
for name, writer in (("a.gif", PillowWriter(fps=2)), ("a.mp4", FFMpegWriter(fps=2))):
    out = os.path.join(d, name)
    anim.save(out, writer=writer)
    assert os.path.getsize(out) > 0, name
print("OK   python stack, ffmpeg at", exe, "and gif/mp4 animation")
