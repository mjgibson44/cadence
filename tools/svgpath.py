"""Flattens an SVG path (or basic shape) to absolute M/L/C/Z commands.

Xcode's asset-catalog SVG support is a subset of the spec, and the icons this
app already ships — exported one at a time from Figma — are all plain cubic
paths. Rather than find out at runtime which of Feather's and Lucide's
constructs survive the import, everything is reduced to the same four
commands those exports use.
"""

import math
import re

_NUMBER = re.compile(r"[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?")
_TOKEN = re.compile(r"([MmLlHhVvCcSsQqTtAaZz])|" + _NUMBER.pattern)


def _tokens(d):
    for match in _TOKEN.finditer(d):
        text = match.group(0)
        yield text if match.group(1) else float(text)


def _fmt(value):
    """Three decimals is finer than a 24-unit grid can show, without the
    twelve-digit tails float arithmetic leaves behind."""
    text = f"{value:.3f}".rstrip("0").rstrip(".")
    return "0" if text in ("", "-0") else text


class _Builder:
    def __init__(self):
        self.parts = []

    def move(self, x, y):
        self.parts.append(f"M{_fmt(x)} {_fmt(y)}")

    def line(self, x, y):
        self.parts.append(f"L{_fmt(x)} {_fmt(y)}")

    def curve(self, x1, y1, x2, y2, x, y):
        self.parts.append(
            f"C{_fmt(x1)} {_fmt(y1)} {_fmt(x2)} {_fmt(y2)} {_fmt(x)} {_fmt(y)}"
        )

    def close(self):
        self.parts.append("Z")

    def result(self):
        return "".join(self.parts)


def _arc_to_curves(out, x0, y0, rx, ry, rotation, large_arc, sweep, x, y):
    """Endpoint-parameterised arc to cubics, per the SVG 1.1 implementation
    notes (F.6.5), one cubic per <=90 degrees of sweep."""
    if x0 == x and y0 == y:
        return x0, y0
    rx, ry = abs(rx), abs(ry)
    if rx == 0 or ry == 0:
        out.line(x, y)
        return x, y

    phi = math.radians(rotation)
    cos_phi, sin_phi = math.cos(phi), math.sin(phi)
    dx2, dy2 = (x0 - x) / 2, (y0 - y) / 2
    x1 = cos_phi * dx2 + sin_phi * dy2
    y1 = -sin_phi * dx2 + cos_phi * dy2

    # Scale up radii that are too small to join the two endpoints.
    lam = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
    if lam > 1:
        scale = math.sqrt(lam)
        rx, ry = rx * scale, ry * scale

    denom = rx * rx * y1 * y1 + ry * ry * x1 * x1
    numer = rx * rx * ry * ry - denom
    factor = math.sqrt(max(0.0, numer / denom)) if denom else 0.0
    if large_arc == sweep:
        factor = -factor
    cx1 = factor * rx * y1 / ry
    cy1 = -factor * ry * x1 / rx
    cx = cos_phi * cx1 - sin_phi * cy1 + (x0 + x) / 2
    cy = sin_phi * cx1 + cos_phi * cy1 + (y0 + y) / 2

    def angle(ux, uy, vx, vy):
        dot = ux * vx + uy * vy
        det = ux * vy - uy * vx
        return math.atan2(det, dot)

    start = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
    sweep_angle = angle(
        (x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry
    )
    if not sweep and sweep_angle > 0:
        sweep_angle -= 2 * math.pi
    elif sweep and sweep_angle < 0:
        sweep_angle += 2 * math.pi

    segments = max(1, int(math.ceil(abs(sweep_angle) / (math.pi / 2))))
    delta = sweep_angle / segments
    # Control-point distance for a cubic approximating `delta` radians.
    alpha = 4 / 3 * math.tan(delta / 4)

    theta = start
    px, py = x0, y0
    for index in range(segments):
        theta2 = theta + delta

        def point(t):
            cos_t, sin_t = math.cos(t), math.sin(t)
            return (
                cx + rx * cos_phi * cos_t - ry * sin_phi * sin_t,
                cy + rx * sin_phi * cos_t + ry * cos_phi * sin_t,
            )

        def derivative(t):
            cos_t, sin_t = math.cos(t), math.sin(t)
            return (
                -rx * cos_phi * sin_t - ry * sin_phi * cos_t,
                -rx * sin_phi * sin_t + ry * cos_phi * cos_t,
            )

        ex, ey = point(theta2)
        d1x, d1y = derivative(theta)
        d2x, d2y = derivative(theta2)
        # Last segment lands on the declared endpoint exactly, so rounding
        # through the trig can't leave a subpath a hair open.
        if index == segments - 1:
            ex, ey = x, y
        out.curve(px + alpha * d1x, py + alpha * d1y,
                  ex - alpha * d2x, ey - alpha * d2y, ex, ey)
        px, py = ex, ey
        theta = theta2
    return x, y


def flatten_path(d):
    """SVG path data -> the same shape as absolute M/L/C/Z."""
    out = _Builder()
    stream = list(_tokens(d))
    index = 0
    command = None
    x = y = start_x = start_y = 0.0
    # Reflection points for the S/T shorthands.
    last_c2 = last_q = None

    def take(count):
        nonlocal index
        values = stream[index:index + count]
        index += count
        if len(values) < count or any(isinstance(v, str) for v in values):
            raise ValueError(f"malformed path data near {d[:60]!r}")
        return values

    while index < len(stream):
        if isinstance(stream[index], str):
            command = stream[index]
            index += 1
            if command in "Zz":
                out.close()
                x, y = start_x, start_y
                last_c2 = last_q = None
                continue
        elif command is None:
            raise ValueError("path data does not start with a command")
        elif command in ("M", "m"):
            # Repeated coordinates after a moveto are implicit linetos.
            command = "L" if command == "M" else "l"

        relative = command.islower()
        upper = command.upper()

        if upper == "M":
            dx, dy = take(2)
            x, y = (x + dx, y + dy) if relative else (dx, dy)
            start_x, start_y = x, y
            out.move(x, y)
            last_c2 = last_q = None
        elif upper == "L":
            dx, dy = take(2)
            x, y = (x + dx, y + dy) if relative else (dx, dy)
            out.line(x, y)
            last_c2 = last_q = None
        elif upper == "H":
            (dx,) = take(1)
            x = x + dx if relative else dx
            out.line(x, y)
            last_c2 = last_q = None
        elif upper == "V":
            (dy,) = take(1)
            y = y + dy if relative else dy
            out.line(x, y)
            last_c2 = last_q = None
        elif upper in ("C", "S"):
            if upper == "C":
                a, b, c, e, f, g = take(6)
                x1, y1 = (x + a, y + b) if relative else (a, b)
                x2, y2 = (x + c, y + e) if relative else (c, e)
                nx, ny = (x + f, y + g) if relative else (f, g)
            else:
                c, e, f, g = take(4)
                x1, y1 = (2 * x - last_c2[0], 2 * y - last_c2[1]) if last_c2 else (x, y)
                x2, y2 = (x + c, y + e) if relative else (c, e)
                nx, ny = (x + f, y + g) if relative else (f, g)
            out.curve(x1, y1, x2, y2, nx, ny)
            last_c2, last_q = (x2, y2), None
            x, y = nx, ny
        elif upper in ("Q", "T"):
            if upper == "Q":
                a, b, c, e = take(4)
                qx, qy = (x + a, y + b) if relative else (a, b)
                nx, ny = (x + c, y + e) if relative else (c, e)
            else:
                c, e = take(2)
                qx, qy = (2 * x - last_q[0], 2 * y - last_q[1]) if last_q else (x, y)
                nx, ny = (x + c, y + e) if relative else (c, e)
            # Exact degree elevation: a quadratic is a cubic.
            out.curve(x + 2 / 3 * (qx - x), y + 2 / 3 * (qy - y),
                      nx + 2 / 3 * (qx - nx), ny + 2 / 3 * (qy - ny), nx, ny)
            last_q, last_c2 = (qx, qy), None
            x, y = nx, ny
        elif upper == "A":
            rx, ry, rot, large, sweep, ax, ay = take(7)
            nx, ny = (x + ax, y + ay) if relative else (ax, ay)
            x, y = _arc_to_curves(out, x, y, rx, ry, rot,
                                  bool(round(large)), bool(round(sweep)), nx, ny)
            last_c2 = last_q = None
        else:
            raise ValueError(f"unsupported path command {command!r}")

    return out.result()


def _points(raw):
    values = [float(v) for v in _NUMBER.findall(raw)]
    return list(zip(values[0::2], values[1::2]))


def shape_to_path(tag, attrib):
    """A basic shape element as equivalent path data, or None if `tag` isn't
    one. Rounded rects and ellipses come back as arcs, which flatten_path
    then turns into cubics like everything else."""
    def number(name, default=0.0):
        try:
            return float(attrib.get(name, default))
        except ValueError:
            return default

    if tag == "path":
        return attrib.get("d", "")
    if tag == "line":
        return (f"M{number('x1')} {number('y1')}L{number('x2')} {number('y2')}")
    if tag in ("polyline", "polygon"):
        points = _points(attrib.get("points", ""))
        if not points:
            return ""
        body = "".join(f"L{px} {py}" for px, py in points[1:])
        return f"M{points[0][0]} {points[0][1]}{body}" + ("Z" if tag == "polygon" else "")
    if tag == "circle":
        cx, cy, r = number("cx"), number("cy"), number("r")
        return (f"M{cx - r} {cy}A{r} {r} 0 1 0 {cx + r} {cy}"
                f"A{r} {r} 0 1 0 {cx - r} {cy}Z")
    if tag == "ellipse":
        cx, cy = number("cx"), number("cy")
        rx, ry = number("rx"), number("ry")
        return (f"M{cx - rx} {cy}A{rx} {ry} 0 1 0 {cx + rx} {cy}"
                f"A{rx} {ry} 0 1 0 {cx - rx} {cy}Z")
    if tag == "rect":
        rx_attr, ry_attr = attrib.get("rx"), attrib.get("ry")
        x, y = number("x"), number("y")
        w, h = number("width"), number("height")
        rx = number("rx") if rx_attr is not None else (number("ry") if ry_attr else 0.0)
        ry = number("ry") if ry_attr is not None else rx
        rx, ry = min(rx, w / 2), min(ry, h / 2)
        if rx <= 0 or ry <= 0:
            return f"M{x} {y}L{x + w} {y}L{x + w} {y + h}L{x} {y + h}Z"
        return (
            f"M{x + rx} {y}L{x + w - rx} {y}A{rx} {ry} 0 0 1 {x + w} {y + ry}"
            f"L{x + w} {y + h - ry}A{rx} {ry} 0 0 1 {x + w - rx} {y + h}"
            f"L{x + rx} {y + h}A{rx} {ry} 0 0 1 {x} {y + h - ry}"
            f"L{x} {y + ry}A{rx} {ry} 0 0 1 {x + rx} {y}Z"
        )
    return None
