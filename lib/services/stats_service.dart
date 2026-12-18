import 'package:shared_preferences/shared_preferences.dart';

/// Persistent player stats: gives people a reason to come back
/// (best times, best combo, totals).
class StatsService {
  StatsService._();
  static final StatsService instance = StatsService._();

  late SharedPreferences _prefs;

  Future<void> init() async => _prefs = await SharedPreferences.getInstance();

  int get totalPops => _prefs.getInt('total_pops') ?? 0;
  int get boardsCleared => _prefs.getInt('boards_cleared') ?? 0;
  int get bestCombo => _prefs.getInt('best_combo') ?? 0;

  Future<void> addPops(int n) => _prefs.setInt('total_pops', totalPops + n);
  Future<void> addBoardCleared() =>
      _prefs.setInt('boards_cleared', boardsCleared + 1);
  Future<void> setBestCombo(int c) async {
    if (c > bestCombo) await _prefs.setInt('best_combo', c);
  }

  /// Best clear time in seconds for a board id, or null.
  double? bestTime(String boardId) => _prefs.getDouble('best_time_$boardId');

  /// Returns true if [seconds] is a new record.
  Future<bool> submitTime(String boardId, double seconds) async {
    final best = bestTime(boardId);
    if (best == null || seconds < best) {
      await _prefs.setDouble('best_time_$boardId', seconds);
      return true;
    }
    return false;
  }
}
