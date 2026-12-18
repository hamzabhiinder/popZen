import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';

/// Low-latency sound effects. Several players per sound are used round-robin
/// so rapid pops can overlap instead of cutting each other off.
class SoundService {
  SoundService._();
  static final SoundService instance = SoundService._();

  static const popNotes = 10; // pop_0 .. pop_9 (pentatonic, low -> high)
  static const _poolSize = 8;

  final _players = <AudioPlayer>[];
  int _next = 0;
  bool enabled = true;
  final _rng = math.Random();

  Future<void> init() async {
    for (var i = 0; i < _poolSize; i++) {
      final p = AudioPlayer();
      await p.setPlayerMode(PlayerMode.lowLatency);
      await p.setReleaseMode(ReleaseMode.stop);
      _players.add(p);
    }
  }

  Future<void> _play(String name, double volume) async {
    if (!enabled || _players.isEmpty) return;
    final p = _players[_next];
    _next = (_next + 1) % _players.length;
    try {
      await p.play(AssetSource('sounds/$name.wav'), volume: volume.clamp(0, 1));
    } catch (_) {
      // Audio must never crash gameplay.
    }
  }

  /// [note] 0..9; higher note = higher pitch.
  void pop(int note) =>
      _play('pop_${note.clamp(0, popNotes - 1)}', 0.9);

  void squish({double volume = 0.8}) =>
      _play('squish_${_rng.nextInt(3)}', volume);

  void sand({double volume = 0.7}) => _play('sand_${_rng.nextInt(3)}', volume);
  void slice() => _play('slice', 0.9);
  void thud({double volume = 0.8}) => _play('thud', volume);
  void crumb() => _play('crumb', 0.8);

  void snap() => _play('snap', 0.9);
  void clear() => _play('clear', 1.0);
  void unlock() => _play('unlock', 1.0);
}
