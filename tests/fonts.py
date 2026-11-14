#!/usr/bin/env python3
"""Check actual glyph rendering with installed Nerd and Korean/CJK fonts.

Requires a display, even with hidden windows. Uses only Python's standard library.
Pass --font and --cjk-font to also exercise explicit overrides with spaced paths.
"""
import argparse
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zlib


def chunk(kind, data):
    return (struct.pack('>I', len(data)) + kind + data
            + struct.pack('>I', zlib.crc32(kind + data)))


def fixture():
    header = struct.pack('>IIBBBBB', 32, 24, 8, 6, 0, 0, 0)
    pixels = (b'\0' + bytes([20, 100, 200, 255]) * 32) * 24
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
            + chunk(b'IDAT', zlib.compress(pixels)) + chunk(b'IEND', b''))


def paeth(a, b, c):
    p = a + b - c
    return min((a, b, c), key=lambda value: abs(p - value))


def text_pixels(path, bounds):
    """Decode a PNG capture and retain only a logical text rectangle."""
    data = path.read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    position, compressed = 8, bytearray()
    while position < len(data):
        length = struct.unpack_from('>I', data, position)[0]
        kind = data[position + 4:position + 8]
        body = data[position + 8:position + 8 + length]
        if kind == b'IHDR':
            width, height, depth, color, _, _, interlace = struct.unpack('>IIBBBBB', body)
            assert depth == 8 and color in (2, 6) and interlace == 0
        elif kind == b'IDAT':
            compressed.extend(body)
        position += length + 12
    channels = 4 if color == 6 else 3
    left, top, right, bottom = bounds
    left, right = round(left * width / 1000), round(right * width / 1000)
    top, bottom = round(top * height / 720), round(bottom * height / 720)
    stride = width * channels
    raw = zlib.decompress(compressed)
    previous, result = bytearray(stride), bytearray()
    for y in range(bottom):
        position = y * (stride + 1)
        mode = raw[position]
        current = bytearray(raw[position + 1:position + 1 + stride])
        assert mode <= 4
        for i in range(stride):
            a = current[i - channels] if i >= channels else 0
            b = previous[i]
            c = previous[i - channels] if i >= channels else 0
            predictor = (0, a, b, (a + b) // 2, paeth(a, b, c))[mode]
            current[i] = (current[i] + predictor) & 255
        if y >= top:
            result.extend(current[left * channels:right * channels])
        previous = current
    return bytes(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('viewer', type=Path)
    parser.add_argument('--platform', choices=['auto', 'wayland', 'x11'], default='auto')
    parser.add_argument('--font', type=Path)
    parser.add_argument('--cjk-font', type=Path)
    args = parser.parse_args()
    viewer = args.viewer.resolve()
    with tempfile.TemporaryDirectory(prefix='siv-fonts-') as temporary:
        root = Path(temporary)
        inputs = root / 'images'
        inputs.mkdir()

        def render(name, options=(), broken=False):
            source = inputs / f'{name}.png'
            source.write_bytes(b'not an image' if broken else fixture())
            capture = root / 'capture.png'
            capture.unlink(missing_ok=True)
            command = [str(viewer), '--platform', args.platform, '--headless',
                       '--screenshot', str(capture), *map(str, options), str(source)]
            result = subprocess.run(command, capture_output=True, text=True, timeout=30)
            assert result.returncode == (1 if broken else 0), (command, result.stdout, result.stderr)
            bounds = (12, 698, 984, 720) if broken else (462, 10, 984, 36)
            return text_pixels(capture, bounds)

        # Two different characters must not become the same missing-glyph box.
        for label, first, second in [
            ('Korean', '가', '힣'),
            ('Korean jamo', 'ᄀ', 'ᄂ'),
            ('Japanese', 'あ', 'ゆ'),
            ('Chinese', '汉', '语'),
            ('Nerd Font symbols', '\ue0b0', '\uf07b'),
        ]:
            assert render(first) != render(second), f'{label} glyphs are missing or identical'
        assert render('가', broken=True) != render('힣', broken=True), 'Korean error text is missing'

        baseline = render('한글 中文 日本語')
        assert render('한글 中文 日本語', ('--font', root / 'missing.ttf',
                                        '--cjk-font', root / 'missing.otf')) == baseline

        overrides = []
        for option, path in [('--font', args.font), ('--cjk-font', args.cjk_font)]:
            if path:
                copied = root / f'{option[2:]} with spaces{path.suffix}'
                shutil.copyfile(path, copied)
                overrides.extend([option, copied])
                assert render('가', overrides) != render('힣', overrides), f'{option} broke Korean fallback'
        print('Font captures passed: Korean, jamo, Japanese, Chinese, Nerd Font symbols, '
              'error text and unavailable overrides' + ('; explicit overrides passed' if overrides else ''))


if __name__ == '__main__':
    main()
