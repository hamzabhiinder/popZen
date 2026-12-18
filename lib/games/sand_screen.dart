import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/ads_service.dart';
import '../services/sound_service.dart';
import '../services/unlock_flow.dart';
import '../services/unlock_service.dart';

class SandColor {
  const SandColor(this.id, this.name, this.light, this.mid, this.dark,
      {this.locked = false});
  final String id;
  final String name;
  final Color light;
  final Color mid;
  final Color dark;
  final bool locked;
}

const _sandColors = <SandColor>[
  SandColor('sand_classic', 'Classic', Color(0xFFFFE2A8), Color(0xFFE8C27A),
      Color(0xFFB8914F)),
  SandColor('sand_pink', 'Candy', Color(0xFFFFC1DC), Color(0xFFFF8FC0),
      Color(0xFFC75A92),
      locked: true),
  SandColor('sand_teal', 'Lagoon', Color(0xFFA8F0E6), Color(0xFF5FD6C4),
      Color(0xFF2E9A8B),
      locked: true),
  SandColor('sand_purple', 'Dusk', Color(0xFFD9C2FF), Color(0xFFA67CFF),
      Color(0xFF6A4BC4),
      locked: true),
];

enum SandTool { dig, pour, smooth }

class _Grain {
  _Grain(this.pos, this.vel, this.volume);
  Offset pos;
  Offset vel;
  final double volume;
}

/// Kinetic-sand sandbox on a 1-D height field. Digging removes sand and
/// flings it as grains that land back on the surface (volume is conserved);
/// a steep angle of repose lets it hold shape like real kinetic sand.
class SandScreen extends StatefulWidget {
  const SandScreen({super.key});

  @override
  State<SandScreen> createState() => _SandScreenState();
}

class _SandScreenState extends State<SandScreen>
    with SingleTickerProviderStateMixin {
  static const _colW = 4.0;
  static const _radius = 26.0;
  static const _maxGrains = 700;

  final _rng = math.Random(11);
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker;

  SandColor _color = _sandColors.first;
  SandTool _tool = SandTool.dig;
  Size _canvas = Size.zero;
  double _floor = 0;
  List<double> _h = [];
  List<List<Offset>> _dots = []; // per column: (depth, size)
  final _grains = <_Grain>[];

  Offset? _touch;
  Offset? _last;
  double _lastTick = 0;
  double _lastSound = 0;

  // Driven by the ticker so it follows frame time (and fake time in tests).
  double _time = 0;
  double get _now => _time;
  int get _n => _h.length;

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
    _floor = s.height;
    _reset();
  }

  void _reset() {
    final n = (_canvas.width / _colW).ceil() + 1;
    _h = List.generate(n, (i) {
      final x = i * _colW;
      final u = (x - _canvas.width / 2) / (_canvas.width * 0.30);
      return 28 + _canvas.height * 0.28 * math.exp(-math.pow(u, 4));
    });
    _dots = List.generate(
      n,
      (_) => [
        for (var k = 0; k < 7; k++)
          Offset(_rng.nextDouble() * 220, 0.8 + _rng.nextDouble() * 1.8),
      ],
    );
    _grains.clear();
  }

  // ── physics ──

  void _tick() {
    final now = _now;
    final dt = (now - _lastTick).clamp(0.0, 1 / 30);
    _lastTick = now;
    if (_h.isEmpty) return;

    // Pour: grains rain from the finger while held.
    if (_touch != null && _tool == SandTool.pour) {
      for (var i = 0; i < 4; i++) {
        _grains.add(_Grain(
          _touch! + Offset((_rng.nextDouble() - 0.5) * 14, 0),
          Offset((_rng.nextDouble() - 0.5) * 30, 80),
          10,
        ));
      }
      _sound(0.5, 0.11);
    }
    if (_touch != null && _tool == SandTool.smooth) {
      _smooth(_touch!);
    }

    // Grains.
    for (var i = _grains.length - 1; i >= 0; i--) {
      final g = _grains[i];
      g.vel = Offset(g.vel.dx, g.vel.dy + 1500 * dt);
      g.pos += g.vel * dt;
      final col = (g.pos.dx / _colW).floor().clamp(0, _n - 1);
      if (g.pos.dy >= _floor - _h[col] || g.pos.dy > _floor) {
        _deposit(col, g.volume);
        _grains.removeAt(i);
      }
    }

    // Slump to the angle of repose (steep: kinetic sand is cohesive).
    const maxDiff = _colW * 2.4;
    for (var pass = 0; pass < 3; pass++) {
      for (var i = 0; i < _n - 1; i++) {
        final d = _h[i] - _h[i + 1];
        if (d.abs() > maxDiff) {
          final move = (d.abs() - maxDiff) * 0.25 * d.sign;
          _h[i] -= move;
          _h[i + 1] += move;
        }
      }
    }
    _frame.value++;
  }

  void _deposit(int col, double volume) {
    final amount = volume / _colW;
    _h[col] += amount * 0.6;
    if (col > 0) _h[col - 1] += amount * 0.2;
    if (col < _n - 1) _h[col + 1] += amount * 0.2;
  }

  void _sound(double volume, double minGap) {
    final now = _now;
    if (now - _lastSound < minGap) return;
    _lastSound = now;
    SoundService.instance.sand(volume: volume.clamp(0.2, 0.9));
  }

  // ── tools ──

  /// Circular plough: lowers the surface under the finger, throws the
  /// removed sand sideways as grains and builds a small berm.
  void _dig(Offset at, Offset dir, double speed) {
    var removed = 0.0;
    final c0 = ((at.dx - _radius) / _colW).floor().clamp(0, _n - 1);
    final c1 = ((at.dx + _radius) / _colW).ceil().clamp(0, _n - 1);
    for (var i = c0; i <= c1; i++) {
      final dx = i * _colW - at.dx;
      if (dx.abs() >= _radius) continue;
      final circleBottom = at.dy + math.sqrt(_radius * _radius - dx * dx);
      final capH = _floor - circleBottom;
      if (capH < _h[i] && capH > 8) {
        removed += (_h[i] - capH) * _colW;
        _h[i] = capH;
      }
    }
    if (removed < 1) return;

    // Berm right at the edge of the tool, rest flies as grains.
    final berm = removed * 0.3;
    final side = dir.dx >= 0 ? 1 : -1;
    final bc = ((at.dx + side * (_radius + 6)) / _colW).floor().clamp(0, _n - 1);
    _deposit(bc, berm);

    var rest = removed - berm;
    while (rest > 0.5) {
      final v = math.min(rest, 12.0);
      rest -= v;
      if (_grains.length >= _maxGrains) {
        _deposit(((at.dx + (_rng.nextDouble() - 0.5) * 80) / _colW)
            .floor()
            .clamp(0, _n - 1), v);
        continue;
      }
      _grains.add(_Grain(
        at + Offset((_rng.nextDouble() - 0.5) * _radius, -_radius * 0.3),
        Offset(dir.dx * speed * 0.4 + (_rng.nextDouble() - 0.5) * 260,
            -90 - _rng.nextDouble() * 220),
        v,
      ));
    }
    _sound((removed / 60).clamp(0.3, 0.9), 0.09);
  }

  void _smooth(Offset at) {
    final c0 = ((at.dx - _radius * 1.4) / _colW).floor().clamp(1, _n - 2);
    final c1 = ((at.dx + _radius * 1.4) / _colW).ceil().clamp(1, _n - 2);
    final src = List<double>.of(_h);
    for (var i = c0; i <= c1; i++) {
      final avg = (src[i - 1] + src[i] * 2 + src[i + 1]) / 4;
      _h[i] = src[i] + (avg - src[i]) * 0.5;
    }
    _sound(0.35, 0.16);
  }

  // ── input ──

  void _down(Offset p) {
    _touch = p;
    _last = p;
    HapticFeedback.lightImpact();
    if (_tool == SandTool.dig) _dig(p, Offset.zero, 0);
  }

  void _move(Offset p) {
    final from = _last ?? p;
    _touch = p;
    _last = p;
    if (_tool != SandTool.dig) return;
    final d = p - from;
    final dist = d.distance;
    if (dist < 0.5) return;
    final dir = d / dist;
    final steps = math.max(1, (dist / (_radius * 0.5)).ceil());
    for (var i = 1; i <= steps; i++) {
      _dig(Offset.lerp(from, p, i / steps)!, dir, dist / steps * 60);
    }
  }

  void _up() {
    _touch = null;
    _last = null;
  }

  bool _isUnlocked(SandColor c) =>
      !c.locked || UnlockService.instance.isUnlocked(c.id);

  Future<void> _selectColor(SandColor c) async {
    if (!_isUnlocked(c)) {
      final ok = await unlockWithRewardedAd(context, id: c.id, name: c.name);
      if (!ok || !mounted) return;
    }
    setState(() => _color = c);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) AdsService.instance.maybeShowInterstitial();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Kinetic Sand'),
          backgroundColor: Colors.transparent,
          actions: [
            IconButton(
              tooltip: 'Reset',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(_reset),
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
                    for (final c in _sandColors)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _color.id == c.id,
                          avatar: _isUnlocked(c)
                              ? CircleAvatar(backgroundColor: c.mid)
                              : const Icon(Icons.lock_rounded, size: 16),
                          label: Text(c.name),
                          onSelected: (_) => _selectColor(c),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: const Color(0xFF1C1830),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: LayoutBuilder(builder: (context, box) {
                      _layout(box.biggest);
                      return Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) => _down(e.localPosition),
                        onPointerMove: (e) => _move(e.localPosition),
                        onPointerUp: (_) => _up(),
                        onPointerCancel: (_) => _up(),
                        child: CustomPaint(
                          key: const ValueKey('sand-canvas'),
                          size: box.biggest,
                          painter: _SandPainter(this, _frame),
                        ),
                      );
                    }),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SegmentedButton<SandTool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                        value: SandTool.dig,
                        icon: Icon(Icons.gesture_rounded),
                        label: Text('Dig')),
                    ButtonSegment(
                        value: SandTool.pour,
                        icon: Icon(Icons.grain_rounded),
                        label: Text('Pour')),
                    ButtonSegment(
                        value: SandTool.smooth,
                        icon: Icon(Icons.waves_rounded),
                        label: Text('Smooth')),
                  ],
                  selected: {_tool},
                  onSelectionChanged: (s) => setState(() => _tool = s.first),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SandPainter extends CustomPainter {
  _SandPainter(this.s, Listenable repaint) : super(repaint: repaint);
  final _SandScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    final h = s._h;
    if (h.isEmpty) return;
    final c = s._color;
    const colW = _SandScreenState._colW;
    final floor = s._floor;

    final body = Path()..moveTo(0, floor);
    for (var i = 0; i < h.length; i++) {
      body.lineTo(i * colW, floor - h[i]);
    }
    body.lineTo((h.length - 1) * colW, floor);
    body.close();

    final top = body.getBounds().top;
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.light, c.mid, c.dark],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromLTRB(0, top, size.width, floor)),
    );

    // Grain texture: dots ride with the surface, so digging looks real.
    final light = Paint()..color = Colors.white.withValues(alpha: 0.35);
    final dark = Paint()..color = c.dark.withValues(alpha: 0.55);
    for (var i = 0; i < h.length; i++) {
      final surface = floor - h[i];
      final dots = s._dots[i];
      for (var k = 0; k < dots.length; k++) {
        final y = surface + 3 + dots[k].dx % math.max(8.0, h[i] - 4);
        if (y >= floor) continue;
        canvas.drawCircle(Offset(i * colW + (k * 1.7) % colW, y), dots[k].dy,
            k.isEven ? light : dark);
      }
    }

    // Bright rim along the surface.
    final rim = Path()..moveTo(0, floor - h[0]);
    for (var i = 1; i < h.length; i++) {
      rim.lineTo(i * colW, floor - h[i]);
    }
    canvas.drawPath(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(c.light, Colors.white, 0.5)!.withValues(alpha: 0.9),
    );

    // Flying grains.
    final gp = Paint()..color = c.light;
    for (final g in s._grains) {
      canvas.drawCircle(g.pos, 1.2 + g.volume * 0.12, gp);
    }

    // Tool cursor.
    final t = s._touch;
    if (t != null) {
      canvas.drawCircle(
        t,
        _SandScreenState._radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(_SandPainter old) => false;
}
