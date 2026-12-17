"""Make Nosgoth run as a borderless window the size of the Mac's main screen.

Wine can't switch the Mac's resolution, so in fullscreen at any other size the mouse position and
the window don't match what the game expects. play.sh runs this before each start.
usage: set_display.py <BCMPSystemSettings.ini> <width> <height>
"""
import re
import sys

path, width, height = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
if not (640 <= width <= 8192 and 480 <= height <= 8192):
    sys.exit(f"unexpected screen size {width}x{height}")
text = open(path, newline="").read()
start = text.index("[SystemSettings]")
end = text.find("\n[", start)
end = len(text) if end < 0 else end
section = text[start:end]
# draw 1080 lines and scale up, so a bigger screen doesn't cost more than 1920x1080 did
scale = min(100.0, 1080 / height * 100)
for key, value in {
    "Fullscreen": "False",
    "Borderless": "True",
    "ResX": width,
    "ResY": height,
    "ScreenPercentage": f"{scale:.6f}",
    "UpscaleScreenPercentage": "True",
    "UseVsync": "False",
}.items():
    section, n = re.subn(rf"(?m)^{key}=[^\r\n]*", f"{key}={value}", section)
    if n != 1:
        sys.exit(f"{key}: expected once in [SystemSettings], found {n}")
new = text[:start] + section + text[end:]
if new != text:
    open(path, "w", newline="").write(new)
print(f"Display: borderless window {width}x{height}, drawn at {scale:.0f}%")
