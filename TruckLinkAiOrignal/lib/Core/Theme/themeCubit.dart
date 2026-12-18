import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';

/// Module-scoped ThemeCubit strictly for the User/Shipper Module.
/// Isolated from Broker, Driver, and Auth/Role Selection screens.
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit() : super(ThemeMode.light);

  static const String _defaultKey = 'trucklink_user_theme_default';

  String _keyForUser(String? uid) {
    final effectiveUid = (uid != null && uid.isNotEmpty)
        ? uid
        : FirebaseAuth.instance.currentUser?.uid;
    if (effectiveUid != null && effectiveUid.isNotEmpty) {
      return 'trucklink_user_theme_$effectiveUid';
    }
    return _defaultKey;
  }

  Future<void> loadTheme({String? uid}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _keyForUser(uid);
      final raw = prefs.getString(key);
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
    } catch (_) {}
  }

  Future<void> toggleTheme({String? uid}) async {
    await setDarkMode(state != ThemeMode.dark, uid: uid);
  }

  bool get isDarkMode => state == ThemeMode.dark;
}

/// Wraps User/Shipper screens in an isolated Theme + nested Navigator so pushed
/// routes, dialogs, and bottom sheets inherit User's theme without leaking.
class UserThemeScope extends StatefulWidget {
  final Widget child;
  const UserThemeScope({super.key, required this.child});

  @override
  State<UserThemeScope> createState() => _UserThemeScopeState();
}

class _UserThemeScopeState extends State<UserThemeScope> {
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ThemeCubit, ThemeMode>(
      builder: (context, mode) {
        return Theme(
          data: mode == ThemeMode.dark
              ? AppTheme.shipperDarkTheme
              : AppTheme.shipperLightTheme,
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && (_navKey.currentState?.canPop() ?? false)) {
                _navKey.currentState?.pop();
              }
            },
            child: Navigator(
              key: _navKey,
              onGenerateRoute: (_) => MaterialPageRoute(
                builder: (_) => widget.child,
              ),
            ),
          ),
        );
      },
    );
  }
}
