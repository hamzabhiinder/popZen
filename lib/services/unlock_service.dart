import 'package:shared_preferences/shared_preferences.dart';

/// Persists which themes/games the player has unlocked (via rewarded ads).
class UnlockService {
  UnlockService._();
  static final UnlockService instance = UnlockService._();

  static const _key = 'unlocked_ids';
  late SharedPreferences _prefs;
  final Set<String> _unlocked = {};

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _unlocked.addAll(_prefs.getStringList(_key) ?? const []);
  }

  bool isUnlocked(String id) => _unlocked.contains(id);

  Future<void> unlock(String id) async {
    _unlocked.add(id);
    await _prefs.setStringList(_key, _unlocked.toList());
  }
}
