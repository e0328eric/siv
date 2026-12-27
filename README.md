# siv

A small image viewer written afresh in Glosso, using standard `Image`,
`Gui`, filesystem and process modules. It displays PNG, JPEG and WebP
stills and plays GIF animations. The image codecs are implemented in Glosso.

Build from the repository root:

```sh
build/bin/glosso --std std examples/siv/first.glo
examples/siv/build/siv path/to/image.gif
examples/siv/build/siv path/to/folder
```

The standard `Gui` backend requires native Linux with Wayland or X11 and OpenGL 3.3,
or native Windows x86_64 MSVC/Direct3D 11. Linux automatically chooses
Wayland when available; `--platform wayland` or `--platform x11` explicitly
selects one. HiDPI rendering uses the display's physical framebuffer.

On Windows, `first.glo` links `siv.exe` for the GUI subsystem
(`/subsystem:windows`), so starting it opens no console window. Its output
still reaches a pipe or file when redirected (`siv --help | more`), which the
test scripts rely on. It also compiles `assets/siv.rc` with `glosso rc` and
links `build/siv.res`, embedding `assets/siv.ico` as the icon Explorer and
shortcuts show for `siv.exe`; rebuild after replacing the icon. At startup,
siv loads its window icon from `assets/siv.ico` next to the executable, then
tries `../assets/siv.ico` for the repository's build layout, so replacing the
file and restarting siv changes the window icon without a rebuild. Without
either file, the window uses the embedded icon.

Drop an image or folder into the window, or pass one or more paths on the
command line. A single image adds its neighboring images to the navigation
list; folders are sorted by filename and skip unreadable entries initially.
Opening a bad image reports the error and retains the last displayed image.
The toolbar buttons are clickable and support Tab/Shift+Tab and Enter/Space.

| Input | Action |
| --- | --- |
| Wheel / `+`, `-` | Zoom around the pointer / viewport center |
| Left drag | Pan |
| Left, Right / Page Up, Page Down | Previous / next image, wrapping |
| `F` / Fit button | Fit inside the window, without enlarging small images |
| `1` / 1:1 button | One image pixel per physical display pixel |
| Space / Play, Pause button | Pause or restart animation |
| `N` / Smooth, Pixel button | Toggle linear / nearest filtering |
| `R` | Reload the current image |
| F11 | Toggle fullscreen |
| Escape | Quit |

Transparency displays over a checkerboard. GIF delays and finite/infinite
repeat counts are honored, with a 10ms minimum playback delay. Images are
decoded into RGBA8; there is no color management or HDR display. GIF frames
are fully composed in memory, subject to `Image_Limits` (512 MiB working
pixel/compressed buffers and 1024 frames by default). Oversized GPU textures
are rejected with a visible error.

Text uses an installed Nerd Font (preferring JetBrainsMono, FiraCode or Hack),
with Korean and wider CJK fonts for missing glyphs in filenames and messages.
On Linux, Fontconfig's `fc-match` discovers system and user fonts, including
Nix installations. Korean fallback prefers Noto Sans CJK KR or NanumGothic;
Noto Sans CJK and Unifont provide additional Chinese/Japanese coverage.
Common Linux/Windows font locations are also tried, including Malgun Gothic
on Windows. Install the desired fonts locally; no font assets are bundled.

`--font /path/to/nerd-font.ttf` overrides the UI font while retaining CJK
fallbacks. `--cjk-font /path/to/cjk-font.otf` selects the first fallback
explicitly. Fonts use antialiasing and reload at the display's HiDPI scale.
Use trusted standalone TTF/OTF files: the current `Gui` backend cannot load
TTC collections, so automatic discovery skips them and tries other fonts.
An unavailable override reports a warning and uses automatic discovery.
If no fonts can be loaded, the built-in bitmap labels remain available.
`--nearest` starts with pixel filtering.

For automated checks:

```sh
examples/siv/build/siv --platform wayland --headless --frames 1 \
  --start-frame 0 --screenshot /tmp/siv.png animation.gif
python3 tests/siv.py examples/siv/build/siv --platform wayland
build/bin/glosso --std std tests/siv_model.glo -o /tmp/siv-model --run
```

`--start-frame N` selects and pauses at a zero-based GIF frame. `--frames N`
exits after N frames; `--headless` creates a hidden window and defaults to
one frame. Hidden rendering still requires a display server. `--screenshot`
saves the final frame when used with `--frames` or `--headless`. X11 tests
can run under `xvfb-run -a`.

To check rendered Korean, Chinese, Japanese and Nerd Font glyphs using installed
fonts (including filenames and error messages):

```sh
python3 tests/fonts.py build/siv --platform wayland
```

The capture test also accepts `--font` and `--cjk-font` paths to check explicit
overrides. It compares rendered text pixels, so identical missing-glyph boxes
fail the check.
