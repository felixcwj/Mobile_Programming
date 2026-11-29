import 'package:flutter/material.dart';
import '../l10n/planit_l10n.dart';

import '../services/firebase_accounts.dart';
import 'profile/planit_server_settings.dart';
import '../widgets/planit_mascot.dart';
import 'home_screen.dart';
import 'profile/profile_widgets.dart';
import 'signup_screen.dart';
import '../widgets/planit_notice.dart';
import '../widgets/planit_page_frame.dart';
import '../widgets/planit_loading.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.accounts, this.restoreSession = true});

  final FirebaseAccounts? accounts;
  final bool restoreSession;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final idController = TextEditingController();
  final passwordController = TextEditingController();
  bool isPasswordVisible = false;
  bool _loggingIn = false;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    if (widget.restoreSession && widget.accounts != null) {
      _restoring = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _restore());
    }
  }

  Future<void> _restore() async {
    final accounts = widget.accounts;
    if (!mounted || accounts == null) return;
    try {
      final repository = await accounts.restoreSession();
      if (repository == null) return;
      final profile = await repository.load();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            loginId: profile.loginId,
            profileRepository: repository,
            accounts: accounts,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        showPlanitNotice(context, Text(l10n(context).couldNotLoadServerDataPleaseTry));
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  void dispose() {
    idController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_restoring || _loggingIn) return;
    final id = idController.text.trim();
    final password = passwordController.text;
    if (id.isEmpty || password.isEmpty) {
      showPlanitNotice(
        context,
        Text(l10n(context).enterYourUsernameAndPassword),
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final accounts = widget.accounts;
    if (accounts == null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(loginId: id)),
      );
      return;
    }

    setState(() => _loggingIn = true);
    try {
      final repository = await accounts.signIn(id, password);
      final profile = await repository.load();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            loginId: profile.loginId,
            profileRepository: repository,
            accounts: accounts,
          ),
        ),
      );
    } catch (error) {
      try {
        await accounts.signOut();
      } catch (_) {
        // Keep the original login error visible even if session cleanup fails.
      }
      if (!mounted) return;
      setState(() => _loggingIn = false);
      showPlanitNotice(
        context,
        Text(
          error is AccountException
              ? displayError(context, error)
              : l10n(context).couldNotSignInCheckYourUsername,
        ),
      );
    }
  }

  InputDecoration _decoration(String hint, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF90A5B5), fontSize: 13),
        prefixIcon: Icon(icon, color: const Color(0xFF6992B0), size: 21),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFDDEBF4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFDDEBF4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: profileBlue, width: 1.5),
        ),
      );

  @override
  Widget build(BuildContext context) => Theme(
    data: profileTheme(context).copyWith(
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: profileBlue,
        selectionColor: profileButton,
        selectionHandleColor: profileBlue,
      ),
    ),
    child: Scaffold(
      backgroundColor: const Color(0xFFF0F5F9),
      floatingActionButton: Visibility(
        visible: !_restoring && !_loggingIn,
        child: FloatingActionButton.extended(
          onPressed: () => showPlanitServerSettings(context),
          icon: const Icon(Icons.settings_ethernet),
          label: Text(l10n(context).teamServer),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: PlanitPageFrame(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [profileSurface, Color(0xFFF0F8FE)],
            ),
            child: PlanitLoadingOverlay(
              loading: _restoring || _loggingIn,
              message: l10n(context).loadingAccountDetails,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 600;
                  return SingleChildScrollView(
                    key: const ValueKey('login-scroll'),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: compact ? 20 : 36,
                        ),
                        child: AutofillGroup(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Container(
                                  width: compact ? 60 : 104,
                                  height: compact ? 60 : 104,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [Colors.white, Color(0xFFDFF3FF)],
                                    ),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFFD3EBF9),
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x0E0077CC),
                                        blurRadius: 20,
                                        offset: Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: PlanitMascot(size: compact ? 50 : 86),
                                ),
                              ),
                              SizedBox(height: compact ? 10 : 16),
                              Text.rich(
                                const TextSpan(
                                  children: [
                                    TextSpan(
                                      text: 'Plan',
                                      style: TextStyle(color: profileInk),
                                    ),
                                    TextSpan(
                                      text: 'it',
                                      style: TextStyle(color: profileBlue),
                                    ),
                                  ],
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Fredoka',
                                  fontSize: compact ? 36 : 46,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -1.5,
                                  height: 1.1,
                                ),
                              ),
                              SizedBox(height: compact ? 10 : 14),
                              Text(
                                l10n(context).makePlanningTogetherEasyAndFun,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: profileInk,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.5,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                l10n(context).planABetterDayTogether,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Color(0xFF6C879A),
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                              SizedBox(height: compact ? 20 : 32),
                              Text(
                                l10n(context).username,
                                style: TextStyle(
                                  color: profileInk,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey('login-id'),
                                controller: idController,
                                keyboardType: TextInputType.text,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.username],
                                autocorrect: false,
                                style: const TextStyle(
                                  color: profileInk,
                                  fontSize: 14,
                                ),
                                decoration: _decoration(
                                  l10n(context).enterYourUsername,
                                  Icons.person_outline_rounded,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                l10n(context).password,
                                style: TextStyle(
                                  color: profileInk,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey('login-password'),
                                controller: passwordController,
                                obscureText: !isPasswordVisible,
                                autocorrect: false,
                                enableSuggestions: false,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                scrollPadding: const EdgeInsets.only(
                                  bottom: 96,
                                ),
                                style: const TextStyle(
                                  color: profileInk,
                                  fontSize: 14,
                                ),
                                onSubmitted: (_) => _login(),
                                decoration: _decoration(
                                  l10n(context).enterYourPassword,
                                  Icons.lock_outline_rounded,
                                  suffix: IconButton(
                                    tooltip: isPasswordVisible
                                        ? l10n(context).hidePassword
                                        : l10n(context).showPassword,
                                    icon: Icon(
                                      isPasswordVisible
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      color: const Color(0xFF6992B0),
                                      size: 20,
                                    ),
                                    onPressed: () => setState(
                                      () => isPasswordVisible =
                                          !isPasswordVisible,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(height: compact ? 20 : 24),
                              ElevatedButton(
                                key: const ValueKey('login-submit'),
                                onPressed: _loggingIn ? null : _login,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: profileBlue,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: profileButton,
                                  minimumSize: const Size.fromHeight(52),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      l10n(context).signIn,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Icon(Icons.arrow_forward_rounded, size: 18),
                                  ],
                                ),
                              ),
                              SizedBox(height: compact ? 8 : 16),
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 2,
                                children: [
                                  Text(
                                    l10n(context).newToPlanit,
                                    style: TextStyle(
                                      color: Color(0xFF6C879A),
                                      fontSize: 12,
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _loggingIn
                                        ? null
                                        : () {
                                            FocusScope.of(context).unfocus();
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => SignupScreen(
                                                  accounts: widget.accounts,
                                                ),
                                              ),
                                            );
                                          },
                                    style: TextButton.styleFrom(
                                      foregroundColor: profileBlue,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                    ),
                                    child: Text(
                                      l10n(context).signUp,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
