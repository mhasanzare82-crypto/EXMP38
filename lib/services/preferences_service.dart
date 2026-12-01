import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  static const _pinsKey = 'pinned_paths_v1';
  static const _recentKey = 'recent_paths_v1';

  Future<List<String>> loadPins() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_pinsKey) ?? <String>[];
  }

  Future<void> savePins(List<String> paths) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_pinsKey, paths.toSet().toList());
  }

  Future<List<String>> loadRecent() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_recentKey) ?? <String>[];
  }

  Future<void> saveRecent(List<String> paths) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentKey, paths.toSet().toList());
  }
}
