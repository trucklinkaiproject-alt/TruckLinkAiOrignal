import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit() : super(ThemeMode.light) {
    loadTheme();
  }

  static const String _globalKey = 'trucklink_theme_mode_global';

  String _keyForUser(String? uid) {
    final effectiveUid = (uid != null && uid.isNotEmpty)
        ? uid
        : FirebaseAuth.instance.currentUser?.uid;
    if (effectiveUid != null && effectiveUid.isNotEmpty) {
      return 'trucklink_theme_mode_$effectiveUid';
    }
    return _globalKey;
  }

  Future<void> loadTheme({String? uid}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _keyForUser(uid);
      final raw = prefs.getString(key) ?? prefs.getString(_globalKey);
      if (raw == 'dark') {
        emit(ThemeMode.dark);
      } else {
        emit(ThemeMode.light);
      }
    } catch (_) {
      // Keep current theme cleanly if preferences fail
    }
  }

  Future<void> setDarkMode(bool isDark, {String? uid}) async {
    final mode = isDark ? ThemeMode.dark : ThemeMode.light;
    emit(mode);
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = isDark ? 'dark' : 'light';
      await prefs.setString(_keyForUser(uid), val);
      await prefs.setString(_globalKey, val);
    } catch (_) {}
  }

  Future<void> toggleTheme({String? uid}) async {
    await setDarkMode(state != ThemeMode.dark, uid: uid);
  }

  bool get isDarkMode => state == ThemeMode.dark;
}

