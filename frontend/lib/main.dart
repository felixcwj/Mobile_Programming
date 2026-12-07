import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'l10n/generated/app_localizations.dart';
import 'l10n/language_settings.dart';
import 'screens/login_screen.dart';
import 'screens/profile/profile_widgets.dart';
import 'services/firebase_accounts.dart';
import 'services/planit_api.dart';
import 'services/planit_server_config.dart';

Future<void> main() async {
  // Flutter 엔진 초기화
  WidgetsFlutterBinding.ensureInitialized();

  final language = await LanguageController.load();
  await PlanitServerConfig.load();

  // Firebase 초기화
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // 앱 실행
  runApp(MeetSyncApp(accounts: FirebaseAccounts(), language: language));
}

class MeetSyncApp extends StatefulWidget {
  const MeetSyncApp({
    super.key,
    this.accounts,
    this.language,
    this.initialLocale = const Locale('en'),
    this.home,
  });

  final FirebaseAccounts? accounts;
  final LanguageController? language;
  final Locale initialLocale;
  final Widget? home;

  @override
  State<MeetSyncApp> createState() => _MeetSyncAppState();
}

class _MeetSyncAppState extends State<MeetSyncApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _messages = GlobalKey<ScaffoldMessengerState>();
  bool _returningToLogin = false;

  @override
  void initState() {
    super.initState();
    PlanitApi.sessionExpired.addListener(_expireSession);
  }

  @override
  void dispose() {
    PlanitApi.sessionExpired.removeListener(_expireSession);
    super.dispose();
  }

  Future<void> _expireSession() async {
    final accounts = widget.accounts;
    if (_returningToLogin || accounts == null || _navigator.currentState == null) return;
    _returningToLogin = true;
    try {
      await accounts.signOut();
    } catch (_) {}
    if (!mounted) return;
    final route = MaterialPageRoute<void>(builder: (_) => LoginScreen(accounts: accounts, restoreSession: false));
    final transition = _navigator.currentState!.pushAndRemoveUntil<void>(route, (_) => false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _navigator.currentContext;
      if (mounted && context != null) {
        final strings = AppLocalizations.of(context);
        if (strings != null) {
          _messages.currentState?.showSnackBar(SnackBar(content: Text(strings.sessionExpiredSignInAgain)));
        }
      }
    });
    await transition;
    _returningToLogin = false;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.language;
    if (controller == null) return _app(widget.initialLocale);
    return LanguageScope(
      controller: controller,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _app(controller.locale),
      ),
    );
  }

  Widget _app(Locale locale) {
    PlanitApi.languageCode = locale.languageCode;
    return MaterialApp(
    navigatorKey: _navigator,
    scaffoldMessengerKey: _messages,
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
    debugShowCheckedModeBanner: false,
    theme: planitTheme(ThemeData(useMaterial3: true)),
    home: widget.home ?? LoginScreen(accounts: widget.accounts),
    );
  }
}
