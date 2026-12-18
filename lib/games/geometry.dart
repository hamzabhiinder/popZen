import 'dart:math' as math;
import 'dart:ui';

/// Result of cutting a convex polygon with a line.
class SplitResult {
  const SplitResult(this.left, this.right);

  /// Points on the side the normal (-dy, dx) of a->b points away from / to.
  final List<Offset> left;
  final List<Offset> right;
  bool get isCut => left.length >= 3 && right.length >= 3;
}

double _side(Offset p, Offset a, Offset n) =>
    (p.dx - a.dx) * n.dx + (p.dy - a.dy) * n.dy;

/// Splits convex polygon [poly] by the infinite line through [a] and [b]
/// (Sutherland–Hodgman against both half-planes). Both halves of a convex
/// polygon are convex. Returns empty lists when the line misses the polygon.
SplitResult splitPolygon(List<Offset> poly, Offset a, Offset b) {
  final d = b - a;
  final len = d.distance;
  if (len < 1e-6) return const SplitResult([], []);
  final n = Offset(-d.dy / len, d.dx / len);

  final left = <Offset>[];
  final right = <Offset>[];
  for (var i = 0; i < poly.length; i++) {
    final p = poly[i];
    final q = poly[(i + 1) % poly.length];
    final sp = _side(p, a, n);
    final sq = _side(q, a, n);

    if (sp >= 0) left.add(p);
    if (sp <= 0) right.add(p);

    if ((sp > 0 && sq < 0) || (sp < 0 && sq > 0)) {
      final t = sp / (sp - sq);
      final x = Offset(p.dx + (q.dx - p.dx) * t, p.dy + (q.dy - p.dy) * t);
      left.add(x);
      right.add(x);
    }
  }
  if (left.length < 3 || right.length < 3) return const SplitResult([], []);
  return SplitResult(left, right);
}

/// Number of times the segment a-b crosses the polygon's edges.
int segmentCrossings(List<Offset> poly, Offset a, Offset b) {
  var count = 0;
  for (var i = 0; i < poly.length; i++) {
    if (_segmentsIntersect(a, b, poly[i], poly[(i + 1) % poly.length])) count++;
  }
  return count;
}

bool _segmentsIntersect(Offset p1, Offset p2, Offset p3, Offset p4) {
  double cross(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  final d1 = cross(p3, p4, p1);
  final d2 = cross(p3, p4, p2);
  final d3 = cross(p1, p2, p3);
  final d4 = cross(p1, p2, p4);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
      ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

double polygonArea(List<Offset> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[(i + 1) % p.length];
    s += p[i].dx * q.dy - q.dx * p[i].dy;
  }
  return s.abs() / 2;
}

Offset polygonCentroid(List<Offset> p) {
  var cx = 0.0, cy = 0.0, a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[(i + 1) % p.length];
    final cr = p[i].dx * q.dy - q.dx * p[i].dy;
    a += cr;
    cx += (p[i].dx + q.dx) * cr;
    cy += (p[i].dy + q.dy) * cr;
  }
  if (a.abs() < 1e-9) {
    var sx = 0.0, sy = 0.0;
    for (final o in p) {
      sx += o.dx;
      sy += o.dy;
    }
    return Offset(sx / p.length, sy / p.length);
  }
  a *= 0.5;
  return Offset(cx / (6 * a), cy / (6 * a));
}

Offset rotate(Offset o, double angle) {
  final c = math.cos(angle), s = math.sin(angle);
  return Offset(o.dx * c - o.dy * s, o.dx * s + o.dy * c);
}
