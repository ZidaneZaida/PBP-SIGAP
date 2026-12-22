import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'core/network/session_events.dart';
import 'core/network/token_manager.dart';
import 'core/services/alert_audio_service.dart';
import 'core/services/push_notification_service.dart';
import 'core/theme/app_colors.dart';
import 'features/auth/presentation/screens/login_screen.dart';
import 'features/dashboard/presentation/screens/dashboard_screen.dart';
import 'features/landing/presentation/screens/web_landing_screen.dart';
import 'features/splash/presentation/screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final isLoggedIn = await TokenManager.isLoggedIn();
  final user = await TokenManager.getUserData();
  final userName = user?['full_name'] as String? ?? 'Warga Padang';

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

    // Ketuk notifikasi gempa => buka Beranda di tab Peringatan. Hanya memasang
    // handler; Firebase diinisialisasi di `main()` untuk pengguna yang sudah
    // masuk atau oleh layar Login/Register setelah autentikasi, agar tamu tidak
    // diminta izin notifikasi.
    PushNotificationService.onNotificationTap = _handleNotificationTap;
    PushNotificationService.onForegroundMessage = _handleForegroundMessage;

    // Inisialisasi FCM setelah frame pertama agar dialog izin POST_NOTIFICATIONS
    // Android 13+ tampil di atas Activity yang sudah aktif.
    if (widget.isUserLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(PushNotificationService().init());
      });
    }
  }

  /// Menampilkan notifikasi heads-up, bunyi alarm, dan banner saat FCM tiba di foreground.
  void _handleForegroundMessage(RemoteMessage message) {
    final title = message.notification?.title ?? 'Peringatan SIGAP';
    final body = message.notification?.body ?? '';
    unawaited(
      PushNotificationService.showLocalAlertNotification(
        title: title,
        body: body,
      ),
    );
    unawaited(AlertAudioService.instance.playAlertChime());
    final text = body.isEmpty ? title : '$title — $body';
    _scaffoldMessengerKey.currentState
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
          backgroundColor: const Color(0xFFB91C1C),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Lihat',
            textColor: Colors.white,
            onPressed: () => _handleNotificationTap(message),
          ),
        ),
      );
  }

  /// Membuka tab Peringatan saat pengguna mengetuk notifikasi gempa.
  ///
  /// Notifikasi hanya dikirim ke perangkat pengguna yang sudah masuk, sehingga
  /// tombol mode darurat di layar login tetap dapat dipakai guest.
  void _handleNotificationTap(RemoteMessage message) {
    _navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashboardScreen(initialTab: 1)),
      (_) => false,
    );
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
      home: kIsWeb
          ? (widget.isUserLoggedIn
              ? DashboardScreen(userName: widget.userName)
              : const WebLandingScreen())
          : SplashScreen(
              isUserLoggedIn: widget.isUserLoggedIn,
              userName: widget.userName,
            ),
    );
  }
}
