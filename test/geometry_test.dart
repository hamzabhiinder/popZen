import 'package:flutter_test/flutter_test.dart';
import 'package:popzen/games/geometry.dart';

void main() {
  const square = [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10)];

  test('vertical cut splits a square into two equal rectangles', () {
    final r = splitPolygon(square, const Offset(5, -5), const Offset(5, 15));
    expect(r.isCut, isTrue);
    expect(polygonArea(r.left), closeTo(50, 1e-6));
    expect(polygonArea(r.right), closeTo(50, 1e-6));
    // Cutting must conserve total area.
    expect(polygonArea(r.left) + polygonArea(r.right), closeTo(100, 1e-6));
  });

  test('diagonal cut gives two triangles', () {
    final r = splitPolygon(square, const Offset(0, 0), const Offset(10, 10));
    expect(r.isCut, isTrue);
    expect(polygonArea(r.left), closeTo(50, 1e-6));
    expect(polygonArea(r.right), closeTo(50, 1e-6));
  });

  test('line that misses the polygon does not cut', () {
    final r = splitPolygon(square, const Offset(20, -5), const Offset(20, 15));
    expect(r.isCut, isFalse);
  });

  test('segment crossings counts full pass-through only as 2', () {
    expect(segmentCrossings(square, const Offset(-5, 5), const Offset(15, 5)), 2);
    expect(segmentCrossings(square, const Offset(5, 5), const Offset(15, 5)), 1);
    expect(segmentCrossings(square, const Offset(-5, 20), const Offset(15, 20)), 0);
  });

  test('centroid of a square is its centre', () {
    final c = polygonCentroid(square);
    expect(c.dx, closeTo(5, 1e-9));
    expect(c.dy, closeTo(5, 1e-9));
  });
}
