import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/ads_service.dart';
import '../services/sound_service.dart';
import '../services/stats_service.dart';
import '../services/unlock_flow.dart';
import '../services/unlock_service.dart';

// ───────────────────────── Boards ─────────────────────────

class PopBoard {
  const PopBoard({
    required this.id,
    required this.name,
    required this.rows,
    required this.colorOf,
    required this.bg,
    this.locked = false,
  });

  final String id;
  final String name;

  /// '#' = bubble, '.' = empty.
  final List<String> rows;

  /// Colour for the bubble at (col,row).
  final Color Function(int c, int r, int cols, int rowsN) colorOf;
  final List<Color> bg; // top, bottom
  final bool locked;

  int get cols => rows.first.length;
  int get rowCount => rows.length;
  bool has(int c, int r) => rows[r][c] == '#';
}

List<String> _grid(int c, int r) => List.filled(r, '#' * c);

Color _hsv(double h, [double s = 0.62, double v = 1.0]) =>
    HSVColor.fromAHSV(1, h % 360, s, v).toColor();

final _boards = <PopBoard>[
  PopBoard(
    id: 'rainbow',
    name: 'Rainbow',
    rows: _grid(5, 7),
    colorOf: (c, r, cols, rows) => _hsv(r / rows * 300),
    bg: const [Color(0xFF2A1F4D), Color(0xFF1A1433)],
  ),
  PopBoard(
    id: 'candy',
    name: 'Candy',
    rows: _grid(5, 7),
    colorOf: (c, r, cols, rows) => (c + r).isEven
        ? const Color(0xFFFF6FA5)
        : const Color(0xFF7FE3FF),
    bg: const [Color(0xFF4A2147), Color(0xFF2B1230)],
  ),
  PopBoard(
    id: 'heart',
    name: 'Heart',
    locked: true,
    rows: const [
      '.##.##.',
      '#######',
      '#######',
      '#######',
      '.#####.',
      '..###..',
      '...#...',
    ],
    colorOf: (c, r, cols, rows) => _hsv(345 + r * 6.0, 0.75 - r * 0.04),
    bg: const [Color(0xFF4A1226), Color(0xFF260A14)],
  ),
  PopBoard(
    id: 'circle',
    name: 'Circle',
    locked: true,
    rows: const [
      '..###..',
      '.#####.',
      '#######',
      '#######',
      '#######',
      '.#####.',
      '..###..',
    ],
    colorOf: (c, r, cols, rows) {
      final d = math.sqrt(math.pow(c - 3, 2) + math.pow(r - 3, 2));
      return _hsv(d * 70 + 170);
    },
    bg: const [Color(0xFF0F3A4A), Color(0xFF081F28)],
  ),
  PopBoard(
    id: 'galaxy',
    name: 'Galaxy',
    locked: true,
    rows: const [
      '...#...',
      '..###..',
      '.#####.',
      '#######',
      '.#####.',
      '..###..',
      '...#...',
    ],
    colorOf: (c, r, cols, rows) =>
        (c + r).isEven ? _hsv(270, 0.55) : _hsv(190, 0.7),
    bg: const [Color(0xFF1B1040), Color(0xFF0A0620)],
  ),
];

// ───────────────────────── Game objects ─────────────────────────

class _Bubble {
  _Bubble(this.center, this.color, this.spawnAt);
  Offset center;
  final Color color;
  double spawnAt;
  double? poppedAt;
  bool get popped => poppedAt != null;
}

class _Particle {
  _Particle(this.pos, this.vel, this.color, this.size, this.born, this.life,
      {this.rect = false, this.spin = 0});
  final Offset pos;
  final Offset vel;
  final Color color;
  final double size;
  final double born;
  final double life;
  final bool rect;
  final double spin;
}

class _Ring {
  _Ring(this.center, this.color, this.born, this.radius);
  final Offset center;
  final Color color;
  final double born;
  final double radius;
}

// ───────────────────────── Screen ─────────────────────────

class PopItScreen extends StatefulWidget {
  const PopItScreen({super.key});

  @override
  State<PopItScreen> createState() => _PopItScreenState();
}

class _PopItScreenState extends State<PopItScreen>
    with SingleTickerProviderStateMixin {
  static const _comboWindow = 0.9; // seconds to keep a combo alive
  static const _gravity = 900.0;

  final _rng = math.Random();
  final _clock = Stopwatch()..start();
  final _frame = ValueNotifier<int>(0);
  late final Ticker _ticker;

  PopBoard _board = _boards.first;
  Size _canvas = Size.zero;
  double _radius = 20;
  List<_Bubble> _bubbles = [];
  final _particles = <_Particle>[];
  final _rings = <_Ring>[];

  int _combo = 0;
  int _bestComboSession = 0;
  double _lastPop = -10;
  int _unsavedPops = 0;
  int _cleared = 0;
  double? _boardStart;
  double? _boardTime;
  bool _newBest = false;
  bool _clearing = false;
  Offset? _lastPointer;

  double get _now => _clock.elapsedMicroseconds / 1e6;

  @override
  void initState() {
    super.initState();
    _cleared = StatsService.instance.boardsCleared;
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _flushStats();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _flushStats() {
    if (_unsavedPops > 0) {
      StatsService.instance.addPops(_unsavedPops);
      _unsavedPops = 0;
    }
    StatsService.instance.setBestCombo(_bestComboSession);
  }

  void _onTick(Duration _) {
    final now = _now;
    _particles.removeWhere((p) => now - p.born > p.life);
    _rings.removeWhere((r) => now - r.born > 0.5);
    if (_combo > 0 && now - _lastPop > _comboWindow) {
      setState(() => _combo = 0);
    }
    _frame.value++;
  }

  // ── layout ──

  void _layout(Size s) {
    if (s == _canvas && _bubbles.isNotEmpty) return;
    _canvas = s;
    _buildBoard(animate: false);
  }

  void _buildBoard({required bool animate}) {
    final b = _board;
    final cell = math.min(_canvas.width / b.cols, _canvas.height / b.rowCount);
    _radius = cell * 0.40;
    final origin = Offset(
      (_canvas.width - cell * b.cols) / 2,
      (_canvas.height - cell * b.rowCount) / 2,
    );
    final now = _now;
    final list = <_Bubble>[];
    var i = 0;
    for (var r = 0; r < b.rowCount; r++) {
      for (var c = 0; c < b.cols; c++) {
        if (!b.has(c, r)) continue;
        final center = origin + Offset((c + 0.5) * cell, (r + 0.5) * cell);
        // Staggered "pop in" when a board refreshes.
        list.add(_Bubble(center, b.colorOf(c, r, b.cols, b.rowCount),
            animate ? now + 0.02 * i : now - 1));
        i++;
      }
    }
    _bubbles = list;
    _boardStart = null;
    _boardTime = null;
    _newBest = false;
    _clearing = false;
  }

  // ── input ──

  void _pointerDown(Offset p) {
    _lastPointer = p;
    _popAt(p);
  }

  void _pointerMove(Offset p) {
    final from = _lastPointer;
    _lastPointer = p;
    if (from == null) return;
    // Sample along the segment so fast swipes don't skip bubbles.
    final dist = (p - from).distance;
    final steps = math.max(1, (dist / (_radius * 0.5)).ceil());
    for (var i = 1; i <= steps; i++) {
      _popAt(Offset.lerp(from, p, i / steps)!);
    }
  }

  void _popAt(Offset p) {
    if (_clearing) return;
    final now = _now;
    for (final b in _bubbles) {
      if (b.popped || now < b.spawnAt) continue;
      if ((b.center - p).distance <= _radius * 1.05) {
        _pop(b, now);
        return;
      }
    }
  }

  void _pop(_Bubble b, double now) {
    b.poppedAt = now;
    _boardStart ??= now;

    _combo = (now - _lastPop <= _comboWindow) ? _combo + 1 : 1;
    _lastPop = now;
    _bestComboSession = math.max(_bestComboSession, _combo);
    _unsavedPops++;

    SoundService.instance.pop(math.min(_combo - 1, SoundService.popNotes - 1));
    HapticFeedback.lightImpact();

    // Burst + ring, bigger for bigger combos.
    final n = 7 + math.min(_combo, 10);
    for (var i = 0; i < n; i++) {
      final a = _rng.nextDouble() * math.pi * 2;
      final sp = 90 + _rng.nextDouble() * 170;
      _particles.add(_Particle(
        b.center,
        Offset(math.cos(a), math.sin(a)) * sp,
        Color.lerp(b.color, Colors.white, _rng.nextDouble() * 0.5)!,
        2 + _rng.nextDouble() * 3.5,
        now,
        0.45 + _rng.nextDouble() * 0.3,
      ));
    }
    _rings.add(_Ring(b.center, b.color, now, _radius));

    if (_bubbles.every((x) => x.popped)) {
      _clearBoard(now);
    } else {
      setState(() {});
    }
  }

  Future<void> _clearBoard(double now) async {
    _clearing = true;
    final t = now - (_boardStart ?? now);
    _boardTime = t;
    _cleared++;
    _flushStats();
    StatsService.instance.addBoardCleared();
    SoundService.instance.clear();
    HapticFeedback.heavyImpact();

    // Confetti from the top.
    for (var i = 0; i < 90; i++) {
      _particles.add(_Particle(
        Offset(_rng.nextDouble() * _canvas.width, -10),
        Offset((_rng.nextDouble() - 0.5) * 220, 80 + _rng.nextDouble() * 260),
        _hsv(_rng.nextDouble() * 360, 0.7),
        5 + _rng.nextDouble() * 5,
        now,
        1.6 + _rng.nextDouble() * 0.8,
        rect: true,
        spin: (_rng.nextDouble() - 0.5) * 12,
      ));
    }
    if (mounted) setState(() {}); // show the banner right away

    final record = await StatsService.instance.submitTime(_board.id, t);
    if (mounted && record) setState(() => _newBest = true);

    await Future<void>.delayed(const Duration(milliseconds: 1900));
    if (!mounted) return;
    setState(() => _buildBoard(animate: true));
  }

  Future<void> _selectBoard(PopBoard b) async {
    final ok = !b.locked || UnlockService.instance.isUnlocked(b.id)
        ? true
        : await unlockWithRewardedAd(context, id: b.id, name: '${b.name} board');
    if (!ok || !mounted) return;
    setState(() {
      _board = b;
      _combo = 0;
      _buildBoard(animate: true);
    });
  }

  bool _isUnlocked(PopBoard b) =>
      !b.locked || UnlockService.instance.isUnlocked(b.id);

  // ── UI ──

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) AdsService.instance.maybeShowInterstitial();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pop-It'),
          backgroundColor: Colors.transparent,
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
                    for (final b in _boards)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: _board.id == b.id,
                          avatar: _isUnlocked(b)
                              ? null
                              : const Icon(Icons.lock_rounded, size: 16),
                          label: Text(b.name),
                          onSelected: (_) => _selectBoard(b),
                        ),
                      ),
                  ],
                ),
              ),
              _Hud(
                combo: _combo,
                pops: StatsService.instance.totalPops + _unsavedPops,
                cleared: _cleared,
                frame: _frame,
                lastPop: () => _lastPop,
                now: () => _now,
                comboWindow: _comboWindow,
              ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: _board.bg,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: LayoutBuilder(builder: (context, box) {
                      _layout(box.biggest);
                      return Stack(
                        children: [
                          Listener(
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (e) => _pointerDown(e.localPosition),
                            onPointerMove: (e) => _pointerMove(e.localPosition),
                            onPointerUp: (_) => _lastPointer = null,
                            onPointerCancel: (_) => _lastPointer = null,
                            child: CustomPaint(
                              key: const ValueKey('board'),
                              size: box.biggest,
                              painter: _BoardPainter(this, _frame),
                            ),
                          ),
                          if (_clearing && _boardTime != null)
                            Center(child: _ClearBanner(
                              time: _boardTime!,
                              best: StatsService.instance.bestTime(_board.id),
                              newBest: _newBest,
                            )),
                        ],
                      );
                    }),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ValueListenableBuilder<int>(
                  valueListenable: _frame,
                  builder: (_, _, _) {
                    final start = _boardStart;
                    final t = _boardTime ??
                        (start == null ? 0.0 : _now - start);
                    final best = StatsService.instance.bestTime(_board.id);
                    return Text(
                      'Time ${t.toStringAsFixed(1)}s'
                      '${best != null ? '   ·   Best ${best.toStringAsFixed(1)}s' : ''}',
                      style: const TextStyle(
                          color: Colors.white70, fontWeight: FontWeight.w600),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hud extends StatelessWidget {
  const _Hud({
    required this.combo,
    required this.pops,
    required this.cleared,
    required this.frame,
    required this.lastPop,
    required this.now,
    required this.comboWindow,
  });
  final int combo;
  final int pops;
  final int cleared;
  final ValueListenable<int> frame;
  final double Function() lastPop;
  final double Function() now;
  final double comboWindow;

  @override
  Widget build(BuildContext context) {
    final hot = Color.lerp(
        const Color(0xFFFFD740), const Color(0xFFFF5252), math.min(combo, 15) / 15)!;
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            _stat('Pops', '$pops'),
            Expanded(
              child: Center(
                child: combo < 2
                    ? const SizedBox.shrink()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TweenAnimationBuilder<double>(
                            key: ValueKey(combo),
                            tween: Tween(begin: 1.5, end: 1.0),
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutBack,
                            builder: (_, s, child) =>
                                Transform.scale(scale: s, child: child),
                            child: Text('x$combo COMBO',
                                style: TextStyle(
                                    color: hot,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1)),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: 110,
                            child: ValueListenableBuilder<int>(
                              valueListenable: frame,
                              builder: (_, _, _) {
                                final left = 1 -
                                    ((now() - lastPop()) / comboWindow)
                                        .clamp(0.0, 1.0);
                                return ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: left,
                                    minHeight: 5,
                                    color: hot,
                                    backgroundColor: Colors.white12,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            _stat('Boards', '$cleared', end: true),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, {bool end = false}) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment:
            end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      );
}

class _ClearBanner extends StatelessWidget {
  const _ClearBanner(
      {required this.time, required this.best, required this.newBest});
  final double time;
  final double? best;
  final bool newBest;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 450),
      curve: Curves.elasticOut,
      builder: (_, s, child) => Transform.scale(scale: s, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('CLEARED!',
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFFFFD740))),
            const SizedBox(height: 4),
            Text('${time.toStringAsFixed(1)} seconds',
                style: const TextStyle(fontSize: 18)),
            if (newBest)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('NEW BEST!',
                    style: TextStyle(
                        color: Color(0xFF69F0AE),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2)),
              ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Painter ─────────────────────────

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.s, Listenable repaint) : super(repaint: repaint);
  final _PopItScreenState s;

  double _easeOutBack(double t) {
    const c1 = 1.70158, c3 = c1 + 1;
    final x = t - 1;
    return 1 + c3 * x * x * x + c1 * x * x;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = s._now;
    final r0 = s._radius;

    for (final b in s._bubbles) {
      // Spawn (pop-in) animation.
      final spawn = ((now - b.spawnAt) / 0.35).clamp(0.0, 1.0);
      if (now < b.spawnAt) continue;
      var scale = _easeOutBack(spawn);

      // Pop animation: bounce down into a concave dent.
      var k = 0.0; // 0 = raised, 1 = dented
      if (b.poppedAt != null) {
        final t = now - b.poppedAt!;
        k = Curves.easeOut.transform((t / 0.16).clamp(0.0, 1.0));
        scale *= 1 + 0.14 * math.sin(math.pi * (t / 0.2).clamp(0.0, 1.0)) - 0.12 * k;
      }
      final r = r0 * scale;
      final c = b.center;
      final base = b.color;

      // Rim / base ring.
      canvas.drawCircle(
          c + Offset(0, r0 * 0.10 * (1 - k)),
          r * 1.06,
          Paint()..color = Colors.black.withValues(alpha: 0.30 * (1 - k * 0.6)));

      final light = Color.lerp(base, Colors.white, 0.5)!;
      final dark = Color.lerp(base, Colors.black, 0.45)!;
      final shader = RadialGradient(
        center: Alignment.lerp(
            const Alignment(-0.35, -0.4), const Alignment(0.3, 0.35), k)!,
        radius: 0.95,
        colors: [
          Color.lerp(light, dark, k)!,
          Color.lerp(base, Color.lerp(base, Colors.black, 0.2)!, k)!,
          Color.lerp(Color.lerp(base, Colors.black, 0.25)!, light, k * 0.6)!,
        ],
        stops: const [0.0, 0.6, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
      canvas.drawCircle(c, r, Paint()..shader = shader);

      // Highlight (raised) fades out as it dents.
      if (k < 0.99) {
        canvas.drawOval(
          Rect.fromCenter(
              center: c + Offset(-r * 0.3, -r * 0.4),
              width: r * 0.55,
              height: r * 0.32),
          Paint()..color = Colors.white.withValues(alpha: 0.55 * (1 - k)),
        );
      }
      // Dent edge for popped bubbles.
      if (k > 0) {
        canvas.drawCircle(
          c,
          r * 0.96,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = Colors.black.withValues(alpha: 0.28 * k),
        );
      }
    }

    // Expanding rings.
    for (final ring in s._rings) {
      final u = ((now - ring.born) / 0.5).clamp(0.0, 1.0);
      canvas.drawCircle(
        ring.center,
        ring.radius * (1 + 1.1 * Curves.easeOut.transform(u)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - u) + 0.5
          ..color = ring.color.withValues(alpha: 0.7 * (1 - u)),
      );
    }

    // Particles (analytic motion: no per-frame mutation).
    for (final p in s._particles) {
      final t = now - p.born;
      final u = t / p.life;
      if (u < 0 || u > 1) continue;
      final pos = p.pos +
          p.vel * t +
          Offset(0, 0.5 * _PopItScreenState._gravity * t * t * (p.rect ? 0.25 : 0.4));
      final paint = Paint()
        ..color = p.color.withValues(alpha: (1 - u * u).clamp(0.0, 1.0));
      if (p.rect) {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(p.spin * t);
        canvas.drawRect(
            Rect.fromCenter(
                center: Offset.zero, width: p.size, height: p.size * 0.55),
            paint);
        canvas.restore();
      } else {
        canvas.drawCircle(pos, p.size * (1 - u * 0.6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BoardPainter old) => false; // repaints via _frame
}
