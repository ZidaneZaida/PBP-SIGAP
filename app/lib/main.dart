import 'dart:async';
import 'package:flutter/material.dart';
import 'core/network/session_events.dart';
import 'core/network/token_manager.dart';
import 'core/services/push_notification_service.dart';
import 'core/theme/app_colors.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/splash/presentation/screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final isLoggedIn = await TokenManager.isLoggedIn();
  final user = await TokenManager.getUserData();
  final userName = user?['full_name'] as String? ?? 'Warga Padang';

  // Push FCM hanya untuk pengguna yang sudah masuk (endpoint butuh JWT).
  if (isLoggedIn) {
    unawaited(PushNotificationService().init());
  }

  runApp(SigapApp(
    isUserLoggedIn: isLoggedIn,
    userName: userName,
  ));
}

/// Root widget aplikasi SIGAP dengan pendengar sesi JWT berakhir global.
class SigapApp extends StatefulWidget {
  final bool isUserLoggedIn;
  final String userName;

  const SigapApp({
    super.key,
    this.isUserLoggedIn = false,
    this.userName = 'Warga Padang',
  });

  @override
  State<SigapApp> createState() => _SigapAppState();
}

class _SigapAppState extends State<SigapApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<void>? _sessionSub;

  @override
  void initState() {
    super.initState();
    _sessionSub = SessionEvents.instance.onExpired.listen((_) {
      _handleSessionExpired();
    });
  }

  /// Mengarahkan pengguna ke layar Login saat refresh token sudah tidak berlaku.
  void _handleSessionExpired() {
    _navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
    _scaffoldMessengerKey.currentState
      ?..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text('Sesi Anda telah berakhir. Silakan masuk kembali.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  void dispose() {
    _sessionSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      title: 'SIGAP - Siaga Bencana Kota Padang',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.backgroundCream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primaryDark,
          primary: AppColors.primary,
          secondary: AppColors.mintAccent,
          surface: AppColors.backgroundCream,
          brightness: Brightness.light,
        ),
      ),
      home: SplashScreen(
        isUserLoggedIn: widget.isUserLoggedIn,
        userName: widget.userName,
      ),
    );
  }
}
