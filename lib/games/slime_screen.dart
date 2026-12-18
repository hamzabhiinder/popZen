import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/ads_service.dart';
import '../services/sound_service.dart';
import '../services/unlock_flow.dart';
import '../services/unlock_service.dart';

class SlimeColor {
  const SlimeColor(this.id, this.name, this.base, {this.locked = false});
  final String id;
  final String name;
  final Color base;
  final bool locked;
}

const _colors = <SlimeColor>[
  SlimeColor('slime_lime', 'Lime', Color(0xFF76FF03)),
  SlimeColor('slime_pink', 'Bubblegum', Color(0xFFFF4DA6), locked: true),
  SlimeColor('slime_blue', 'Ice', Color(0xFF40C4FF), locked: true),
  SlimeColor('slime_purple', 'Galaxy', Color(0xFFB388FF), locked: true),
];

enum AddIn { none, glitter, beads }

class _AddInInfo {
  const _AddInInfo(this.addIn, this.id, this.name, this.icon,
      {this.locked = false});
  final AddIn addIn;
  final String id;
  final String name;
  final IconData icon;
  final bool locked;
}

const _addIns = <_AddInInfo>[
  _AddInInfo(AddIn.none, 'addin_none', 'Plain', Icons.circle_outlined),
  _AddInInfo(AddIn.glitter, 'addin_glitter', 'Glitter', Icons.auto_awesome),
  _AddInInfo(AddIn.beads, 'addin_beads', 'Beads', Icons.bubble_chart,
      locked: true),
];

/// A bit of glitter / a bead floating inside the slime.
class _Fleck {
  _Fleck(this.angle, this.frac, this.size, this.phase, this.hue);
  final double angle;
  final double frac; // 0..1 of the radius at [angle]
  final double size;
  final double phase;
  final double hue;
}

/// Soft-body blob: [_n] points around a circle, each with a radius that is
/// spring-driven towards a target. A finger poke dents the blob, a drag
/// outside stretches it.
class _SlimeBody {
  static const n = 40;
  final r = List<double>.filled(n, 0);
  final v = List<double>.filled(n, 0);

  void reset(double rest) {
    for (var i = 0; i < n; i++) {
      r[i] = rest;
      v[i] = 0;
    }
  }

  double radiusAt(double angle) {
    final a = (angle % (2 * math.pi) + 2 * math.pi) % (2 * math.pi);
    final f = a / (2 * math.pi) * n;
    final i = f.floor() % n;
    final t = f - f.floor();
    return r[i] * (1 - t) + r[(i + 1) % n] * t;
  }

  /// One physics step. [touch] is relative to the blob centre, or null.
  void step(double rest, Offset? touch) {
    double? d;
    double af = 0;
    if (touch != null) {
      d = touch.distance;
      af = math.atan2(touch.dy, touch.dx);
    }
    final next = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final a = 2 * math.pi * i / n;
      var target = rest;
      if (d != null) {
        final w = math.pow(math.max(0, math.cos(a - af)), 5).toDouble();
        target = rest + (d - rest) * w;
      }
      final avg = (r[(i + n - 1) % n] + r[(i + 1) % n]) / 2;
      final force = (target - r[i]) * 0.14 + (avg - r[i]) * 0.3;
      v[i] = (v[i] + force) * 0.84;
      next[i] = (r[i] + v[i]).clamp(rest * 0.3, rest * 2.6);
    }
    // Keep volume roughly constant: squeeze the rest if mean radius drifts.
    var mean = 0.0;
    for (final x in next) {
      mean += x;
    }
    mean /= n;
    final k = 1 + (rest - mean) / rest * 0.35;
    for (var i = 0; i < n; i++) {
      r[i] = next[i] * k;
    }
  }

  Path path(Offset c) {
    final pts = <Offset>[
      for (var i = 0; i < n; i++)
        c +
            Offset(math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)) *
                r[i],
    ];
    final p = Path();
    Offset mid(Offset a, Offset b) =>
        Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final start = mid(pts[n - 1], pts[0]);
    p.moveTo(start.dx, start.dy);
    for (var i = 0; i < n; i++) {
      final m = mid(pts[i], pts[(i + 1) % n]);
      p.quadraticBezierTo(pts[i].dx, pts[i].dy, m.dx, m.dy);
    }
    p.close();
    return p;
  }
}

class _SlimePainter extends CustomPainter {
  _SlimePainter(this.s, Listenable repaint) : super(repaint: repaint);
  final _SlimeScreenState s;

  @override
  void paint(Canvas canvas, Size size) {
    final body = s._body;
    final color = s._color.base;
    final rest = s._rest;
    final c = size.center(Offset.zero);
    final path = body.path(c);
    final t = s._time;

    // Soft shadow under the slime.
    canvas.drawPath(
      path.shift(const Offset(0, 14)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );

    // Body.
    final bounds = path.getBounds();
    canvas.drawPath(
      path,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.0,
          colors: [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            Color.lerp(color, Colors.black, 0.35)!,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(bounds),
    );

    canvas.save();
    canvas.clipPath(path);

    // Add-ins ride inside the blob.
    for (final f in s._flecks) {
      final rr = body.radiusAt(f.angle) * f.frac;
      final drift = 0.04 * math.sin(t * 0.8 + f.phase);
      final a = f.angle + drift;
      final p = c + Offset(math.cos(a), math.sin(a)) * rr;
      if (s._addIn == AddIn.glitter) {
        final tw = 0.5 + 0.5 * math.sin(t * 6 + f.phase * 7);
        final paint = Paint()
          ..color = HSVColor.fromAHSV(0.35 + 0.65 * tw, f.hue, 0.25, 1).toColor();
        _star(canvas, p, f.size * (0.6 + 0.8 * tw), paint);
      } else if (s._addIn == AddIn.beads) {
        final col = HSVColor.fromAHSV(1, f.hue, 0.6, 1).toColor();
        canvas.drawCircle(p + const Offset(0, 1.5), f.size * 1.4,
            Paint()..color = Colors.black.withValues(alpha: 0.25));
        canvas.drawCircle(p, f.size * 1.4, Paint()..color = col);
        canvas.drawCircle(p + Offset(-f.size * 0.4, -f.size * 0.4), f.size * 0.45,
            Paint()..color = Colors.white.withValues(alpha: 0.7));
      }
    }

    // Glossy highlights.
    canvas.drawOval(
      Rect.fromCenter(
          center: c + Offset(-rest * 0.35, -rest * 0.45),
          width: rest * 0.7,
          height: rest * 0.35),
      Paint()..color = Colors.white.withValues(alpha: 0.4),
    );
    canvas.drawCircle(c + Offset(rest * 0.3, -rest * 0.5), rest * 0.06,
        Paint()..color = Colors.white.withValues(alpha: 0.55));
    canvas.restore();

    // Translucent rim for a gooey look.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  void _star(Canvas canvas, Offset c, double r, Paint paint) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final rad = i.isEven ? r : r * 0.3;
      final pt = c + Offset(math.cos(a), math.sin(a)) * rad;
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    p.close();
    canvas.drawPath(p, paint);
  }

  @override
  bool shouldRepaint(_SlimePainter old) => false; // repaints via ticker
}

class SlimeScreen extends StatefulWidget {
  const SlimeScreen({super.key});

  @override
  State<SlimeScreen> createState() => _SlimeScreenState();
}

class _SlimeScreenState extends State<SlimeScreen>
    with SingleTickerProviderStateMixin {
  final _body = _SlimeBody();
  final _frame = ValueNotifier<int>(0);
  final _clock = Stopwatch()..start();
  final _rng = math.Random(3);
  late final Ticker _ticker;
  late final List<_Fleck> _flecks;

  SlimeColor _color = _colors.first;
  AddIn _addIn = AddIn.none;
  Size _canvas = Size.zero;
  double _rest = 100;
  Offset? _touch; // relative to blob centre
  Offset? _lastLocal;
  int _squishes = 0;
  double _lastSoundAt = 0;
  double _lastHapticAt = 0;
  double _peakStretch = 0;

  double get _time => _clock.elapsedMicroseconds / 1e6;

  @override
  void initState() {
    super.initState();
    _flecks = [
      for (var i = 0; i < 70; i++)
        _Fleck(
          _rng.nextDouble() * math.pi * 2,
          math.sqrt(_rng.nextDouble()) * 0.9,
          1.5 + _rng.nextDouble() * 2.5,
          _rng.nextDouble() * math.pi * 2,
          _rng.nextDouble() * 360,
        ),
    ];
    _ticker = createTicker((_) {
      if (_rest > 0) _body.step(_rest, _touch);
      _frame.value++;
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
    _rest = math.min(s.width, s.height) * 0.26;
    _body.reset(_rest);
  }

  Offset _rel(Offset local) => local - _canvas.center(Offset.zero);

  void _down(Offset local) {
    _lastLocal = local;
    _peakStretch = 0;
    _touch = _rel(local);
    _squishes++;
    setState(() {});
    SoundService.instance.squish();
    HapticFeedback.mediumImpact();
    _lastSoundAt = _time;
  }

  void _move(Offset local) {
    final prev = _lastLocal ?? local;
    _lastLocal = local;
    _touch = _rel(local);
    final d = _touch!.distance;
    _peakStretch = math.max(_peakStretch, d / _rest);

    // Squelch sounds while you're actively stretching/kneading.
    final speed = (local - prev).distance;
    final now = _time;
    if (speed > 6 && now - _lastSoundAt > 0.16) {
      _lastSoundAt = now;
      SoundService.instance.squish(volume: (0.35 + speed / 40).clamp(0.35, 0.9));
    }
    if (speed > 3 && now - _lastHapticAt > 0.05) {
      _lastHapticAt = now;
      HapticFeedback.selectionClick();
    }
  }

  void _up() {
    // Releasing a big stretch snaps back with a plop.
    if (_peakStretch > 1.35 && (_touch?.distance ?? 0) > _rest * 1.2) {
      SoundService.instance.snap();
      HapticFeedback.heavyImpact();
    }
    _touch = null;
    _lastLocal = null;
  }

  bool _isUnlocked(String id, bool locked) =>
      !locked || UnlockService.instance.isUnlocked(id);

  Future<void> _selectColor(SlimeColor c) async {
    if (!_isUnlocked(c.id, c.locked)) {
      final ok = await unlockWithRewardedAd(context, id: c.id, name: c.name);
      if (!ok || !mounted) return;
    }
    setState(() => _color = c);
  }

  Future<void> _selectAddIn(_AddInInfo a) async {
    if (!_isUnlocked(a.id, a.locked)) {
      final ok = await unlockWithRewardedAd(context, id: a.id, name: a.name);
      if (!ok || !mounted) return;
    }
    setState(() => _addIn = a.addIn);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) AdsService.instance.maybeShowInterstitial();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Slime'),
          backgroundColor: Colors.transparent,
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('$_squishes squishes',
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
                    for (final c in _colors)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _color.id == c.id,
                          avatar: _isUnlocked(c.id, c.locked)
                              ? CircleAvatar(backgroundColor: c.base)
                              : const Icon(Icons.lock_rounded, size: 16),
                          label: Text(c.name),
                          onSelected: (_) => _selectColor(c),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  _layout(box.biggest);
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) => _down(e.localPosition),
                    onPointerMove: (e) => _move(e.localPosition),
                    onPointerUp: (_) => _up(),
                    onPointerCancel: (_) => _up(),
                    child: CustomPaint(
                      size: box.biggest,
                      painter: _SlimePainter(this, _frame),
                    ),
                  );
                }),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('Poke, squish and stretch',
                    style: TextStyle(color: Colors.white54)),
              ),
              SizedBox(
                height: 52,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final a in _addIns)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _addIn == a.addIn,
                          avatar: Icon(
                              _isUnlocked(a.id, a.locked)
                                  ? a.icon
                                  : Icons.lock_rounded,
                              size: 16),
                          label: Text('Add-in: ${a.name}'),
                          onSelected: (_) => _selectAddIn(a),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
