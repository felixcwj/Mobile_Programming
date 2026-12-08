import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/input_length_formatters.dart';
import '../l10n/planit_l10n.dart';

import '../services/firebase_accounts.dart';
import '../services/profile_photo.dart';
import '../services/profile_repository.dart';
import 'home_screen.dart';
import 'profile/profile_widgets.dart';
import '../widgets/planit_notice.dart';
import '../widgets/planit_mascot.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key, this.accounts});

  final FirebaseAccounts? accounts;

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _passwordVisible = false;
  bool _confirmVisible = false;

  static final _idFormat = RegExp(r'^[a-zA-Z0-9_]{4,12}$');
  Timer? _debounce;
  int _revision = 0;
  Future<bool>? _pending;
  bool _taken = false;
  bool _lookupFailed = false;
  bool _advancing = false;

  void _idChanged(String value) {
    _debounce?.cancel();
    _revision++;
    _pending = null;
    setState(() {
      _taken = false;
      _lookupFailed = false;
    });
    final id = value.trim();
    if (_idFormat.hasMatch(id)) {
      _debounce = Timer(const Duration(milliseconds: 400), () => _lookup(id));
    }
  }

  Future<bool> _lookup(String id) =>
      _pending ??= _requestAvailability(id, _revision);

  Future<bool> _requestAvailability(String id, int revision) async {
    try {
      final available = await (widget.accounts ?? FirebaseAccounts()).isIdAvailable(id);
      if (!mounted || revision != _revision) return false;
      setState(() {
        _taken = !available;
        _lookupFailed = false;
      });
      return available;
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _lookupFailed = true);
      }
      return false;
    } finally {
      if (revision == _revision) _pending = null;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _id.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    if (_advancing) return;
    if (_lookupFailed) {
      setState(() => _lookupFailed = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    if (!_formKey.currentState!.validate()) return;
    _debounce?.cancel();
    FocusScope.of(context).unfocus();
    final accounts = widget.accounts ?? FirebaseAccounts();
    final id = _id.text.trim();
    setState(() => _advancing = true);
    final available = await _lookup(id);
    if (!mounted) return;
    setState(() => _advancing = false);
    if (!available || !_formKey.currentState!.validate()) return;
    final email = _email.text.trim();
    final password = _password.text;
    final repository = await Navigator.of(context).push<ProfileRepository>(
      MaterialPageRoute(
        builder: (_) => _SignupProfileScreen(
          register: (nickname, photo) => accounts.register(
            id: id,
            email: email,
            password: password,
            nickname: nickname,
            photo: photo,
          ),
        ),
      ),
    );
    if (!mounted || repository == null) return;
    Navigator.of(context).pushAndRemoveUntil<void>(
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          loginId: id,
          profileRepository: repository,
          accounts: accounts,
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) => _SignupForm(
    title: l10n(context).signUp,
    step: 1,
    formKey: _formKey,
    children: [
      _SignupField(
        label: l10n(context).username,
        maxLength: 12,
        icon: Icons.person_outline_rounded,
        controller: _id,
        onChanged: _idChanged,
        fieldError: _taken
            ? (l10n(context).localeName == 'ko'
                ? '이미 사용 중인 아이디입니다.' : 'This ID is already taken.')
            : _lookupFailed
                ? (l10n(context).localeName == 'ko'
                    ? '아이디를 확인하지 못했습니다. 다음을 눌러 다시 시도해 주세요.'
                    : 'Could not check this ID. Tap Next to try again.')
                : null,
        hint: l10n(context).lettersNumbersOrUnderscores,
        autofillHints: const [AutofillHints.newUsername],
        validator: (value) =>
            _idFormat.hasMatch(value.trim())
            ? null
            : l10n(context).useLettersNumbersOrUnderscores2,
      ),
      _SignupField(
        label: l10n(context).email,
        maxLength: 254,
        icon: Icons.mail_outline_rounded,
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        validator: (value) {
          final email = value.trim();
          final parts = email.split('@');
          if (email.length > 254 || parts.length != 2) {
            return l10n(context).enterAValidEmailAddress;
          }
          final [local, domain] = parts;
          final validLocal = local.isNotEmpty && local.length <= 64 &&
              !local.startsWith('.') && !local.endsWith('.') &&
              !local.contains('..') && !RegExp(r'[\s<>,;:"()\[\]\\]').hasMatch(local);
          final validDomain = RegExp(
            r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+(?:[a-z]{2,63}|xn--[a-z0-9-]{2,59})$',
            caseSensitive: false,
          ).hasMatch(domain);
          return validLocal && validDomain
              ? null
              : l10n(context).enterAValidEmailAddress;
        },
      ),
      _SignupField(
        label: l10n(context).password,
        maxLength: 20,
        icon: Icons.lock_outline_rounded,
        controller: _password,
        hint: l10n(context).signupPasswordLength,
        autofillHints: const [AutofillHints.newPassword],
        obscureText: !_passwordVisible,
        visibilityToggle: () =>
            setState(() => _passwordVisible = !_passwordVisible),
        validator: (value) => value.trim().isNotEmpty && value.runes.length >= 8 && value.runes.length <= 20
            ? null
            : l10n(context).signupPasswordLength,
      ),
      _SignupField(
        label: l10n(context).confirmPassword,
        maxLength: 20,
        icon: Icons.lock_person_outlined,
        obscureText: !_confirmVisible,
        visibilityToggle: () =>
            setState(() => _confirmVisible = !_confirmVisible),
        validator: (value) {
          if (value.isEmpty) return l10n(context).enterYourPasswordAgain;
          if (value != _password.text) {
            return l10n(context).passwordsDoNotMatch2;
          }
          return null;
        },
      ),
      FilledButton(
        onPressed: _advancing ? null : _next,
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(l10n(context).next),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward_rounded, size: 20),
          ],
        ),
      ),
    ],
  );
}

class _SignupProfileScreen extends StatefulWidget {
  const _SignupProfileScreen({required this.register});

  final Future<ProfileRepository> Function(String, Uint8List?) register;

  @override
  State<_SignupProfileScreen> createState() => _SignupProfileScreenState();
}

class _SignupProfileScreenState extends State<_SignupProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nickname = TextEditingController();
  Uint8List? _photo;
  bool _picking = false;
  bool _saving = false;

  @override
  void dispose() {
    _nickname.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    showPlanitNotice(context, Text(message));
  }

  Future<void> _pickPhoto() async {
    setState(() => _picking = true);
    try {
      final photo = await pickProfilePhoto(
        maxBytes: FirebaseProfileRepository.photoLimit,
      );
      if (mounted && photo != null) setState(() => _photo = photo);
    } catch (_) {
      if (mounted) _showMessage(l10n(context).couldNotOpenThePhotoChooseAn3);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _finish() async {
    if (_saving || _picking || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final repository = await widget.register(_nickname.text.trim(), _photo);
      if (!mounted) return;
      Navigator.of(context).pop(repository);
    } on AccountException catch (error) {
      if (!mounted) return;
      final message = switch (error.signupStage) {
        SignupStage.request => l10n(context).signupRequestFailed,
        SignupStage.signIn => l10n(context).signupAutoSignInFailed,
        SignupStage.profile => l10n(context).signupProfileFailed,
        null => displayError(context, error),
      };
      _showMessage(message);
    } catch (_) {
      if (mounted) _showMessage(l10n(context).couldNotCompleteSignUpPleaseTry);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: _SignupForm(
      title: l10n(context).setUpYourProfile,
      step: 2,
      formKey: _formKey,
      children: [
        Center(child: ProfileAvatar(bytes: _photo, radius: 48)),
        const SizedBox(height: 12),
        Center(
          child: OutlinedButton.icon(
            onPressed: _saving || _picking ? null : _pickPhoto,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              _photo == null
                  ? l10n(context).chooseProfilePhoto
                  : l10n(context).changeProfilePhoto,
            ),
          ),
        ),
        const SizedBox(height: 24),
        _SignupField(
          label: l10n(context).nickname,
          maxLength: 12,
          icon: Icons.badge_outlined,
          controller: _nickname,
          enabled: !_saving,
          hint: l10n(context).nicknameLength,
          validator: (value) =>
              value.trim().runes.length >= 2 && value.trim().runes.length <= 12
              ? null
              : l10n(context).enterANicknameWithCharacters,
        ),
        FilledButton(
          onPressed: _saving || _picking ? null : _finish,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: Text(
            _saving ? l10n(context).saving : l10n(context).createAccount,
          ),
        ),
      ],
    ),
  );
}

class _SignupForm extends StatelessWidget {
  const _SignupForm({
    required this.title,
    required this.step,
    required this.formKey,
    required this.children,
  });

  final String title;
  final int step;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ProfilePageScaffold(
    title: title,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final padding = constraints.maxWidth < 360 ? 20.0 : 28.0;
        return SingleChildScrollView(
          key: const ValueKey('signup-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.all(padding),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - padding * 2).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: AutofillGroup(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            step == 1
                                ? l10n(context).accountInformation
                                : l10n(context).profile,
                            style: const TextStyle(
                              color: profileInk,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '$step / 2',
                          style: const TextStyle(
                            color: profileBlue,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: step / 2,
                      minHeight: 5,
                      borderRadius: BorderRadius.circular(8),
                      backgroundColor: profileButton,
                      color: profileBlue,
                    ),
                    const SizedBox(height: 28),
                    if (step == 1) ...[
                      const Center(child: PlanitMascot(size: 64)),
                      const SizedBox(height: 24),
                    ],
                    ...children,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _SignupField extends StatelessWidget {
  const _SignupField({
    required this.label,
    required this.icon,
    required this.validator,
    this.controller,
    this.hint,
    this.onChanged,
    this.fieldError,
    this.keyboardType,
    this.autofillHints,
    this.obscureText = false,
    this.enabled = true,
    this.visibilityToggle,
    required this.maxLength,
  });

  final String label;
  final IconData icon;
  final String? Function(String) validator;
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final String? fieldError;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final bool obscureText;
  final bool enabled;
  final VoidCallback? visibilityToggle;
  final int maxLength;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: TextFormField(
      controller: controller,
      onChanged: onChanged,
      forceErrorText: fieldError,
      inputFormatters: [CodePointLimitFormatter(maxLength)],
      maxLength: maxLength,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      enabled: enabled,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      obscureText: obscureText,
      autocorrect: false,
      enableSuggestions: visibilityToggle == null,
      textInputAction: TextInputAction.next,
      scrollPadding: const EdgeInsets.all(32),
      style: const TextStyle(color: profileInk, fontSize: 14),
      validator: (value) => validator(value ?? ''),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF90A5B5), fontSize: 13),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        prefixIcon: Icon(icon, color: const Color(0xFF6992B0), size: 21),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFDDEBF4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: profileBlue, width: 2),
        ),
        errorMaxLines: 3,
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: Theme.of(context).colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(
            color: Theme.of(context).colorScheme.error,
            width: 2,
          ),
        ),
        suffixIcon: visibilityToggle == null
            ? null
            : IconButton(
                onPressed: visibilityToggle,
                tooltip: obscureText
                    ? l10n(context).showPassword
                    : l10n(context).hidePassword,
                icon: Icon(
                  obscureText ? Icons.visibility_off : Icons.visibility,
                  color: const Color(0xFF6992B0),
                  size: 21,
                ),
              ),
      ),
    ),
  );
}
