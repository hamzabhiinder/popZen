import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/ads_service.dart';
import '../services/sound_service.dart';
import '../services/unlock_flow.dart';
import '../services/unlock_service.dart';
import 'geometry.dart';

class CutMaterial {
  const CutMaterial(this.id, this.name, this.top, this.bottom,
      {this.alpha = 1, this.locked = false, this.wobble = 0.12});
  final String id;
  final String name;
  final Color top;
  final Color bottom;
  final double alpha;
  final bool locked;
  final double wobble; // how much it squashes on impact
}

const _materials = <CutMaterial>[
  CutMaterial('cut_soap', 'Soap', Color(0xFFFFB3D9), Color(0xFFC79BFF)),
  CutMaterial('cut_jelly', 'Jelly', Color(0xFFFF6B6B), Color(0xFFFF3D81),
      alpha: 0.82, locked: true, wobble: 0.32),
  CutMaterial('cut_ice', 'Ice', Color(0xFFE3F7FF), Color(0xFF7EC8F0),
      alpha: 0.9, locked: true, wobble: 0.04),
  CutMaterial('cut_gold', 'Gold', Color(0xFFFFE27A), Color(0xFFD9962B),
      locked: true, wobble: 0.06),
];

class _Piece {
  _Piece(this.pts, this.pos, {this.vel = Offset.zero, this.omega = 0});
  List<Offset> pts; // local, relative to centroid
  Offset pos;
  Offset vel;
  double angle = 0;
  double omega;
  double squash = 0;
  double squashV = 0;
  bool resting = false;

  List<Offset> get world => [for (final p in pts) pos + rotate(p, angle)];
}

class _Shard {
  _Shard(this.pos, this.vel, this.size, this.born);
  Offset pos;
  Offset vel;
  final double size;
  final double born;
}

class _Trail {
  _Trail(this.p, this.t);
  final Offset p;
  final double t;
}

class CutScreen extends StatefulWidget {
  const CutScreen({super.key});

  @override
  State<CutScreen> createState() => _CutScreenState();
}

class _CutScreenState extends State<CutScreen>
    with SingleTickerProviderStateMixin {
  static const _gravity = 1800.0;
  static const _maxPieces = 70;
  static const _minArea = 140.0;

  final _rng = math.Random();
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker;

  CutMaterial _mat = _materials.first;
  Size _canvas = Size.zero;
  double _floor = 0;
  final _pieces = <_Piece>[];
  final _shards = <_Shard>[];
  final _trail = <_Trail>[];
  Offset? _swipeStart;
  int _cuts = 0;
  double _lastTick = 0;
  double _lastThud = 0;

  // Driven by the ticker so it follows frame time (and fake time in tests).
  double _time = 0;
  double get _now => _time;

  @override
  void initState() {
    super.initState();
    _lastTick = _now;
    _ticker = createTicker((elapsed) {
      _time = elapsed.inMicroseconds / 1e6;
      _tick();
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _layout(Size s) {
    if (s == _canvas) return;
    _canvas = s;
    _floor = s.height * 0.8;
    _newBlock();
  }

  void _newBlock() {
    _pieces.clear();
    _shards.clear();
    _cuts = 0;
    final w = _canvas.width * 0.58;
    final h = _canvas.width * 0.30;
    const c = 10.0; // chamfer
    final pts = <Offset>[
      Offset(-w / 2 + c, -h / 2),
      Offset(w / 2 - c, -h / 2),
      Offset(w / 2, -h / 2 + c),
      Offset(w / 2, h / 2 - c),
      Offset(w / 2 - c, h / 2),
      Offset(-w / 2 + c, h / 2),
      Offset(-w / 2, h / 2 - c),
      Offset(-w / 2, -h / 2 + c),
    ];
    final p = _Piece(pts, Offset(_canvas.width / 2, -h));
    p.vel = const Offset(0, 200);
    _pieces.add(p);
  }

  // ── physics ──

  void _tick() {
    final now = _now;
    final dt = (now - _lastTick).clamp(0.0, 1 / 30);
    _lastTick = now;

    for (final p in _pieces) {
      if (p.resting) continue;
      p.vel = Offset(p.vel.dx, p.vel.dy + _gravity * dt);
      p.pos += p.vel * dt;
      p.angle += p.omega * dt;

      // Walls.
      if (p.pos.dx < 20 && p.vel.dx < 0) p.vel = Offset(-p.vel.dx * 0.4, p.vel.dy);
      if (p.pos.dx > _canvas.width - 20 && p.vel.dx > 0) {
        p.vel = Offset(-p.vel.dx * 0.4, p.vel.dy);
      }

      // Floor.
      final w = p.world;
      var maxY = -1e9;
      for (final q in w) {
        maxY = math.max(maxY, q.dy);
      }
      if (maxY > _floor) {
        p.pos = Offset(p.pos.dx, p.pos.dy - (maxY - _floor));
        final impact = p.vel.dy;
        if (impact > 140) {
          p.squashV += impact * 0.012 * (_mat.wobble + 0.05);
          if (now - _lastThud > 0.06) {
            _lastThud = now;
            SoundService.instance.thud(volume: (impact / 1200).clamp(0.25, 0.9));
          }
        }
        p.vel = Offset(p.vel.dx * 0.7, -impact * 0.22);
        p.omega *= 0.55;

        // Settle onto the flattest face: level the lowest edge.
        final sorted = [...w]..sort((a, b) => b.dy.compareTo(a.dy));
        final e = sorted[1] - sorted[0];
        var delta = -math.atan2(e.dy, e.dx);
        while (delta > math.pi / 2) {
          delta -= math.pi;
        }
        while (delta < -math.pi / 2) {
          delta += math.pi;
        }
        p.angle += delta * 0.4;
        if (p.vel.distance < 40 && p.omega.abs() < 0.3 && delta.abs() < 0.03) {
          p.resting = true;
          p.vel = Offset.zero;
          p.omega = 0;
        }
      }
    }

    // Jelly-like squash spring (visual only).
    for (final p in _pieces) {
      p.squashV += (-p.squash * 260 - p.squashV * 8) * dt;
      p.squash += p.squashV * dt;
    }

    // Shards.
    for (final s in _shards) {
      s.vel = Offset(s.vel.dx, s.vel.dy + _gravity * 0.7 * dt);
      s.pos += s.vel * dt;
      if (s.pos.dy > _floor) {
        s.pos = Offset(s.pos.dx, _floor);
        s.vel = Offset(s.vel.dx * 0.3, 0);
      }
    }
    _shards.removeWhere((s) => now - s.born > 1.2);
    _trail.removeWhere((t) => now - t.t > 0.25);
    _frame.value++;
  }

  // ── cutting ──

  void _down(Offset p) {
    _swipeStart = p;
    _trail
      ..clear()
      ..add(_Trail(p, _now));
  }

  void _move(Offset p) {
    _trail.add(_Trail(p, _now));
    final start = _swipeStart;
    if (start == null) return;
    final d = p - start;
    if (d.distance < 28) return;
    final dir = d / d.distance;
    // Slightly extended so a swipe ending just outside still counts.
    final a = start - dir * 6;
    final b = p + dir * 6;
    if (_tryCut(a, b)) _swipeStart = p;
  }

  void _up() => _swipeStart = null;

  bool _tryCut(Offset a, Offset b) {
    var did = false;
    for (final piece in List<_Piece>.of(_pieces)) {
      final w = piece.world;
      if (segmentCrossings(w, a, b) < 2) continue;
      final r = splitPolygon(w, a, b);
      if (!r.isCut) continue;
      _applyCut(piece, r, a, b);
      did = true;
    }
    if (did) {
      _cuts++;
      SoundService.instance.slice();
      HapticFeedback.mediumImpact();
      if (mounted) setState(() {});
    }
    return did;
  }

  void _applyCut(_Piece parent, SplitResult r, Offset a, Offset b) {
    final d = b - a;
    final n = Offset(-d.dy, d.dx) / d.distance;
    _pieces.remove(parent);

    // Crumbs along the cut edge (points shared by both halves).
    final shared = r.left.where((p) => r.right.contains(p)).toList();
    if (shared.length >= 2) {
      for (var i = 0; i < 12; i++) {
        final t = _rng.nextDouble();
        final pos = Offset.lerp(shared.first, shared.last, t)!;
        _shards.add(_Shard(
            pos,
            Offset((_rng.nextDouble() - 0.5) * 160, -40 - _rng.nextDouble() * 140),
            2 + _rng.nextDouble() * 3,
            _now));
      }
    }

    var crumbSound = false;
    for (final side in [1.0, -1.0]) {
      final pts = side > 0 ? r.left : r.right;
      if (polygonArea(pts) < _minArea) {
        crumbSound = true;
        continue;
      }
      final c = polygonCentroid(pts);
      final np = _Piece(
        [for (final p in pts) p - c],
        c,
        vel: parent.vel + n * side * (50 + _rng.nextDouble() * 50) +
            Offset(0, -60 - _rng.nextDouble() * 60),
        omega: parent.omega + side * (0.4 + _rng.nextDouble() * 1.4),
      )..squashV = 3.0 * (_mat.wobble + 0.1);
      _pieces.add(np);
    }
    if (crumbSound) SoundService.instance.crumb();

    while (_pieces.length > _maxPieces) {
      _pieces.sort((x, y) => polygonArea(x.pts).compareTo(polygonArea(y.pts)));
      _pieces.removeAt(0);
    }
  }

  bool _isUnlocked(CutMaterial m) =>
      !m.locked || UnlockService.instance.isUnlocked(m.id);

  Future<void> _selectMaterial(CutMaterial m) async {
    if (!_isUnlocked(m)) {
      final ok = await unlockWithRewardedAd(context, id: m.id, name: m.name);
      if (!ok || !mounted) return;
    }
    setState(() {
      _mat = m;
      _newBlock();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) AdsService.instance.maybeShowInterstitial();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Cut It'),
          backgroundColor: Colors.transparent,
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('$_cuts cuts',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final m in _materials)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _mat.id == m.id,
                          avatar: _isUnlocked(m)
                              ? CircleAvatar(backgroundColor: m.top)
                              : const Icon(Icons.lock_rounded, size: 16),
                          label: Text(m.name),
                          onSelected: (_) => _selectMaterial(m),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  _layout(box.biggest);
                  return Stack(
                    children: [
                      Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) => _down(e.localPosition),
                        onPointerMove: (e) => _move(e.localPosition),
                        onPointerUp: (_) => _up(),
                        onPointerCancel: (_) => _up(),
                        child: ClipRect(
                          child: CustomPaint(
                            key: const ValueKey('cut-canvas'),
                            size: box.biggest,
                            painter: _CutPainter(this, _frame),
                          ),
                        ),
                      ),
                      if (_cuts == 0)
                        const Positioned(
                          top: 24,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Text('Swipe across the block to slice',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.white60, fontSize: 16)),
                          ),
                        ),
                    ],
                  );
                }),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12, top: 4),
                child: FilledButton.tonalIcon(
                  onPressed: () => setState(_newBlock),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('New block'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CutPainter extends CustomPainter {
  _CutPainter(this.s, Listenable repaint) : super(repaint: repaint);
  final _CutScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    final now = s._now;
    final floor = s._floor;
    final m = s._mat;

    // Table.
    final table = Rect.fromLTWH(0, floor, size.width, size.height - floor);
    canvas.drawRect(
      table,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B2640), Color(0xFF181526)],
        ).createShader(table),
    );
    canvas.drawLine(
      Offset(0, floor),
      Offset(size.width, floor),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 2,
    );

    for (final p in s._pieces) {
      final w = p.world;
      var minX = 1e9, maxX = -1e9;
      for (final q in w) {
        minX = math.min(minX, q.dx);
        maxX = math.max(maxX, q.dx);
      }
      // Soft contact shadow.
      final lift = (floor - (w.map((e) => e.dy).reduce(math.max))).clamp(0.0, 200.0);
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset((minX + maxX) / 2, floor + 5),
            width: (maxX - minX) * (0.95 - lift / 600),
            height: 12),
        Paint()..color = Colors.black.withValues(alpha: 0.35 * (1 - lift / 220)),
      );

      canvas.save();
      canvas.translate(p.pos.dx, p.pos.dy);
      canvas.rotate(p.angle);
      canvas.scale(1 + p.squash * 0.6, 1 - p.squash);
      final path = Path()..addPolygon(p.pts, true);
      final b = path.getBounds();

      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              m.top.withValues(alpha: m.alpha),
              m.bottom.withValues(alpha: m.alpha),
            ],
          ).createShader(b),
      );

      canvas.save();
      canvas.clipPath(path);
      // Glossy band + decorative streaks.
      canvas.drawRect(
        Rect.fromLTWH(b.left, b.top, b.width, b.height * 0.28),
        Paint()..color = Colors.white.withValues(alpha: 0.18),
      );
      if (m.id == 'cut_ice') {
        final streak = Paint()
          ..color = Colors.white.withValues(alpha: 0.35)
          ..strokeWidth = 2;
        for (var i = 0; i < 4; i++) {
          final x = b.left + b.width * (0.15 + i * 0.22);
          canvas.drawLine(Offset(x, b.top), Offset(x - b.height * 0.5, b.bottom), streak);
        }
      }
      if (m.id == 'cut_gold') {
        canvas.drawRect(
          Rect.fromLTWH(b.left, b.bottom - b.height * 0.22, b.width, b.height * 0.22),
          Paint()..color = Colors.black.withValues(alpha: 0.12),
        );
      }
      canvas.restore();

      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.4),
      );
      canvas.restore();
    }

    // Crumbs.
    for (final sh in s._shards) {
      final u = ((now - sh.born) / 1.2).clamp(0.0, 1.0);
      canvas.drawRect(
        Rect.fromCenter(center: sh.pos, width: sh.size, height: sh.size),
        Paint()..color = m.top.withValues(alpha: 1 - u * u),
      );
    }

    // Knife trail.
    if (s._trail.length > 1) {
      for (var i = 1; i < s._trail.length; i++) {
        final a = s._trail[i - 1], b = s._trail[i];
        final u = ((now - b.t) / 0.25).clamp(0.0, 1.0);
        canvas.drawLine(
          a.p,
          b.p,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 4 * (1 - u) + 1
            ..color = Colors.white.withValues(alpha: 0.9 * (1 - u)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CutPainter old) => false;
}
