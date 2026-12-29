/// VMI ProTrack — Final Liquid Glass Login Experience (Design Freeze).
///
/// Reproduces the approved design over the exact supplied factory background
/// (`assets/images/vmi_login_background.jpg`) with:
///  - Zero scrolling across all standard viewports (1920x1080 down to 390x844)
///  - Prominent future-ready Employee Identification card (circular photo/initials
///    avatar + bold name + verified checkmark + Employee ID)
///  - Luminous Apple-inspired frosted Liquid Glass surface & edge reflections
///  - Bulletproof auto-lookup -> unfocus code -> PIN entry sequence with stale
///    lookup protection & shake animation on incorrect PIN
///  - 100% preserved Supabase auth, device authorization, RBAC, and EN/HI/MR
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/localization/app_strings.dart';
import '../../core/security/rbac.dart';
import '../../core/widgets/async_action_button.dart';
import '../../data/demo/demo_seed.dart';
import '../../data/demo/demo_state.dart';

enum _ActiveInputTarget { employeeCode, pin }

class VmiUnifiedLoginScreen extends ConsumerStatefulWidget {
  const VmiUnifiedLoginScreen({
    super.key,
    this.openAdminOnLoad = false,
  });

  final bool openAdminOnLoad;

  @override
  ConsumerState<VmiUnifiedLoginScreen> createState() =>
      _VmiUnifiedLoginScreenState();
}

class _VmiUnifiedLoginScreenState extends ConsumerState<VmiUnifiedLoginScreen>
    with TickerProviderStateMixin {
  final TextEditingController _codeCtrl = TextEditingController();
  final FocusNode _codeFocus = FocusNode();
  final FocusNode _keyboardFocus = FocusNode();
  Timer? _lookupDebounce;
  int _lookupSeq = 0;

  late final AnimationController _enterCtrl;
  late final Animation<double> _bgFade;
  late final Animation<double> _panelFade;
  late final Animation<Offset> _panelSlide;

  late final AnimationController _shakeCtrl;
  late final Animation<double> _shakeOffset;

  String _pin = '';
  String? _liveMatchedName;
  String? _liveMatchedCode;
  String? _livePhotoUrl;
  String? _lookupError;
  bool _lookingUp = false;
  bool _submitting = false;
  String? _loginError;
  bool _adminDialogOpen = false;
  _ActiveInputTarget _activeTarget = _ActiveInputTarget.employeeCode;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _bgFade = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOut);
    _panelFade = CurvedAnimation(
      parent: _enterCtrl,
      curve: const Interval(0.10, 1.0, curve: Curves.easeOutCubic),
    );
    _panelSlide = Tween<Offset>(
      begin: const Offset(0, 0.025),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _enterCtrl,
      curve: const Interval(0.10, 1.0, curve: Curves.easeOutCubic),
    ));

    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _shakeOffset = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -10), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -10, end: 10), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 10, end: -7), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -7, end: 7), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 7, end: 0), weight: 1),
    ]).animate(CurvedAnimation(parent: _shakeCtrl, curve: Curves.easeInOut));

    _codeFocus.addListener(() {
      if (_codeFocus.hasFocus &&
          _activeTarget != _ActiveInputTarget.employeeCode) {
        setState(() => _activeTarget = _ActiveInputTarget.employeeCode);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _enterCtrl.value = 1.0;
      } else {
        _enterCtrl.forward();
      }
      if (!AppConfig.isDemo) {
        ref.read(demoAppProvider.notifier).refreshKioskStatus();
      }
      if (widget.openAdminOnLoad && mounted) {
        _openAdminLoginModal();
      }
    });
  }

  @override
  void dispose() {
    _lookupDebounce?.cancel();
    _enterCtrl.dispose();
    _shakeCtrl.dispose();
    _codeCtrl.dispose();
    _codeFocus.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  String? _resolveMatchedName() {
    final code = _codeCtrl.text.trim();
    if (AppConfig.isDemo) {
      final emp = ref
          .read(demoAppProvider)
          .employees
          .where((e) => e.code == code && e.isActive)
          .firstOrNull;
      return emp?.name;
    }
    return _liveMatchedCode == code ? _liveMatchedName : null;
  }

  void _triggerShake() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _shakeCtrl.forward(from: 0);
  }

  void _onCodeChanged(String val, {bool fromKeypad = false}) {
    final trimmed = val.trim();
    _lookupSeq++;
    // Always clear PIN and previous identity immediately when code changes.
    setState(() {
      _pin = '';
      _loginError = null;
      _lookupError = null;
      _liveMatchedName = null;
      _liveMatchedCode = null;
      _livePhotoUrl = null;
      _activeTarget = _ActiveInputTarget.employeeCode;
    });

    if (AppConfig.isDemo) {
      final emp = ref
          .read(demoAppProvider)
          .employees
          .where((e) => e.code == trimmed && e.isActive)
          .firstOrNull;
      if (emp != null) {
        _codeFocus.unfocus();
        _keyboardFocus.requestFocus();
        setState(() => _activeTarget = _ActiveInputTarget.pin);
      }
      return;
    }

    _lookupDebounce?.cancel();
    if (trimmed.isEmpty) {
      setState(() => _lookingUp = false);
      return;
    }

    _lookupDebounce = Timer(
      Duration(milliseconds: fromKeypad ? 260 : 320),
      () => _performLiveLookup(trimmed, _lookupSeq),
    );
  }

  Future<void> _performLiveLookup(String code, int seq) async {
    if (AppConfig.isDemo || code.isEmpty) return;
    if (_codeCtrl.text.trim() != code || seq != _lookupSeq) return;
    setState(() {
      _lookingUp = true;
      _lookupError = null;
    });
    ({String? fullName, String? photoUrl}) profile;
    try {
      profile = await ref
          .read(demoAppProvider.notifier)
          .lookupEmployeeProfileLive(code);
    } catch (_) {
      if (!mounted || seq != _lookupSeq || _codeCtrl.text.trim() != code) return;
      setState(() {
        _lookingUp = false;
        _lookupError = _msgConnectionError(ref.read(demoAppProvider).language);
      });
      return;
    }
    final name = profile.fullName;
    if (!mounted || seq != _lookupSeq || _codeCtrl.text.trim() != code) return;
    final lang = ref.read(demoAppProvider).language;
    setState(() {
      _lookingUp = false;
      _liveMatchedName = name;
      _liveMatchedCode = name != null ? code : null;
      _livePhotoUrl = name != null ? profile.photoUrl : null;
      _lookupError = name == null ? _msgCodeNotFound(lang) : null;
      if (name != null) {
        // Automatically move focus from Employee Code -> 4-digit PIN entry.
        _activeTarget = _ActiveInputTarget.pin;
      }
    });
    if (name != null) {
      _codeFocus.unfocus();
      _keyboardFocus.requestFocus();
    }
  }

  void _handleDigit(String digit) {
    if (_submitting) return;
    setState(() => _loginError = null);

    final matched = _resolveMatchedName();
    final writePin = matched != null && _activeTarget == _ActiveInputTarget.pin;

    if (writePin) {
      if (_pin.length >= 4) return;
      setState(() => _pin += digit);
      return;
    }

    if (_codeCtrl.text.length >= 12) return;
    final next = _codeCtrl.text + digit;
    _codeCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _onCodeChanged(next, fromKeypad: true);
  }

  void _handleBackspace() {
    if (_submitting) return;
    setState(() => _loginError = null);
    if (_pin.isNotEmpty) {
      setState(() => _pin = _pin.substring(0, _pin.length - 1));
      return;
    }
    final cur = _codeCtrl.text;
    if (cur.isNotEmpty) {
      final next = cur.substring(0, cur.length - 1);
      _codeCtrl.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      _onCodeChanged(next, fromKeypad: true);
    }
  }

  void _handleClear() {
    if (_submitting) return;
    setState(() {
      _loginError = null;
      if (_pin.isNotEmpty) {
        _pin = '';
      } else {
        _lookupSeq++;
        _lookupDebounce?.cancel();
        _lookingUp = false;
        _pin = '';
        _liveMatchedName = null;
        _liveMatchedCode = null;
        _livePhotoUrl = null;
        _lookupError = null;
        _codeCtrl.clear();
        _activeTarget = _ActiveInputTarget.employeeCode;
      }
    });
  }

  String _friendlyAuthError(Object? err, AppLanguage lang) {
    final lower = (err ?? '').toString().toLowerCase();
    if (lower.contains('lock')) {
      return switch (lang) {
        AppLanguage.hi => 'बहुत अधिक गलत प्रयास। कृपया कुछ देर बाद प्रयास करें।',
        AppLanguage.mr => 'अनेक चुकीचे प्रयत्न. कृपया थोड्या वेळाने प्रयत्न करा.',
        AppLanguage.en => 'Account temporarily locked. Try again later.',
      };
    }
    if (lower.contains('business unit') || lower.contains('not been assigned')) {
      return switch (lang) {
        AppLanguage.hi => 'आपकी बिज़नेस यूनिट असाइन नहीं की गई है। सुपरवाइज़र से संपर्क करें।',
        AppLanguage.mr => 'तुमचे बिझनेस युनिट नेमलेले नाही. सुपरवायझरशी संपर्क साधा.',
        AppLanguage.en => 'Business unit not assigned. Contact your supervisor.',
      };
    }
    if (lower.contains('device') && lower.contains('not authorized')) {
      return _msgDeviceUnauthorized(lang);
    }
    if (lower.contains('timeout') ||
        lower.contains('socket') ||
        lower.contains('connection') ||
        lower.contains('network')) {
      return _msgConnectionError(lang);
    }
    if (lower.contains('pin')) {
      return _msgIncorrectPin(lang);
    }
    if (lower.contains('not found') || lower.contains('invalid employee')) {
      return _msgCodeNotFound(lang);
    }
    if (lower.contains('different') ||
        lower.contains('too many') ||
        lower.contains('4 digits')) {
      return err.toString().replaceFirst('Exception: ', '');
    }
    return _msgIncorrectPin(lang);
  }

  Future<void> _submitEmployeeLogin() async {
    if (_submitting) return;
    final lang = ref.read(demoAppProvider).language;
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _loginError = _msgEnterCode(lang));
      return;
    }
    if (_resolveMatchedName() == null) {
      setState(() => _loginError = _msgCodeNotFound(lang));
      return;
    }
    if (_pin.length != 4) {
      setState(() => _loginError = _msgEnterPin(lang));
      _triggerShake();
      return;
    }
    setState(() {
      _submitting = true;
      _loginError = null;
    });

    if (!AppConfig.isDemo) {
      final err = await ref
          .read(demoAppProvider.notifier)
          .loginEmployeeLive(code, _pin);
      if (!mounted) return;
      if (err != null) {
        setState(() {
          _submitting = false;
          _loginError = _friendlyAuthError(err, lang);
          _pin = '';
        });
        _triggerShake();
        return;
      }
      setState(() => _submitting = false);
      context.go('/employee/dashboard');
      return;
    }

    final ok = ref.read(demoAppProvider.notifier).loginEmployee(code, _pin);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _submitting = false;
        _loginError = _msgIncorrectPin(lang);
        _pin = '';
      });
      _triggerShake();
      return;
    }
    setState(() => _submitting = false);
    context.go('/employee/dashboard');
  }

  Future<void> _openAdminLoginModal() async {
    if (_adminDialogOpen) return;
    _adminDialogOpen = true;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Admin Login',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => const _LiquidGlassAdminModal(),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
    _adminDialogOpen = false;
  }

  Future<void> _openEmployeePinResetModal() async {
    final initialCode = _codeCtrl.text.trim();
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Reset PIN',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) =>
          _LiquidGlassEmployeePinResetModal(initialCode: initialCode),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
    if (!mounted) return;
    setState(() {
      _pin = '';
      _loginError = null;
    });
  }

  void _openPortraitZoomModal({
    required String name,
    required String code,
    required String photoUrl,
  }) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Image.network(
                      photoUrl,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.person, size: 72, color: Color(0xFF9CA3AF)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.verified_rounded,
                      color: Color(0xFF16A34A),
                      size: 18,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Employee ID – $code',
                  style: const TextStyle(
                    color: Color(0xFF4B5563),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openDeviceSetupModal() async {
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Device Setup',
      barrierColor: Colors.black.withValues(alpha: 0.36),
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, _, _) => const _LiquidGlassDeviceSetupModal(),
      transitionBuilder: (_, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _adminDialogOpen) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_pin.length == 4) {
        _submitEmployeeLogin();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_codeFocus.hasFocus) return KeyEventResult.ignored;

    final ch = event.character;
    if (ch != null && RegExp(r'^[0-9]$').hasMatch(ch)) {
      _handleDigit(ch);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _handleBackspace();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(demoAppProvider);
    final code = _codeCtrl.text.trim();
    final demoMatched = AppConfig.isDemo
        ? app.employees.where((e) => e.code == code && e.isActive).firstOrNull
        : null;
    final matchedName = AppConfig.isDemo
        ? demoMatched?.name
        : (_liveMatchedCode == code ? _liveMatchedName : null);
    final isKioskAuthorized = AppConfig.isDemo || app.kiosk != null;
    final canLogin = !_submitting &&
        _pin.length == 4 &&
        matchedName != null &&
        isKioskAuthorized;

    final mq = MediaQuery.of(context);
    final keyboardOpen = mq.viewInsets.bottom > 80;
    final highTextScale = mq.textScaler.scale(14) > 18;

    return Focus(
      focusNode: _keyboardFocus,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1D2F),
        resizeToAvoidBottomInset: true,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final h = constraints.maxHeight;
            final isDesktopWide = w >= 1100;
            final isLandscapeTablet = w >= 860 && w < 1100;
            final isStacked = w < 860;

            // Clean warm-white floating card — slightly wider proportion
            // with ZERO scrolling at 1920x1080, 1366x768, 1280x720, 1280x800,
            // 1024x768, 800x1280, and 390x844!
            final double panelWidth = isDesktopWide
                ? (w * 0.29).clamp(376.0, 468.0)
                : isLandscapeTablet
                    ? (w * 0.40).clamp(350.0, 420.0)
                    : (w - (w < 440 ? 28 : 110)).clamp(310.0, 450.0);

            final double outerPadV = isStacked
                ? (h < 760 ? 12.0 : 20.0)
                : (h * 0.036).clamp(16.0, 42.0);
            final double rightMargin = isDesktopWide ? (w * 0.056) : 28.0;
            final double panelRadius = isDesktopWide
                ? 22.0
                : isLandscapeTablet
                    ? 20.0
                    : 18.0;
            final double panelPadH = isDesktopWide
                ? 24.0
                : isLandscapeTablet
                    ? 22.0
                    : (w < 440 ? 18.0 : 22.0);
            final double panelPadV = isDesktopWide
                ? 22.0
                : (h < 760 ? 16.0 : 20.0);

            final double brandScale = (w / 1920.0).clamp(0.55, 1.05);
            final double titleSize = isStacked
                ? (w < 460 ? 26 : 36)
                : (58 * brandScale).clamp(34, 62);
            final double companySize = isStacked
                ? (w < 460 ? 12.5 : 17)
                : (28 * brandScale).clamp(16, 30);

            final double brandReserveH = isStacked
                ? (w < 460 ? 60.0 : 96.0)
                : 0.0;
            final double stackedGapH = isStacked ? (w < 460 ? 10.0 : 20.0) : 0.0;
            final double rawPanelInnerH =
                h - outerPadV * 2 - brandReserveH - stackedGapH - panelPadV * 2;
            final double availPanelH =
                (h - outerPadV * 2 - brandReserveH - stackedGapH)
                    .clamp(420.0, 960.0);
            final bool needsScrollFallback =
                keyboardOpen || highTextScale || rawPanelInnerH < 500;

            final Alignment bgAlignment = isStacked
                ? const Alignment(-0.56, -0.1)
                : isLandscapeTablet
                    ? const Alignment(-0.32, 0.0)
                    : Alignment.center;

            final panelBody = _buildGlassContent(
              app: app,
              code: code,
              matchedName: matchedName,
              isKioskAuthorized: isKioskAuthorized,
              canLogin: canLogin,
              panelInnerHeight: availPanelH - panelPadV * 2,
              isStacked: isStacked,
              isMobile: w < 460,
            );

            final wrappedGlassPanel = _LiquidGlassPanel(
              radius: panelRadius,
              padding: EdgeInsets.symmetric(
                horizontal: panelPadH,
                vertical: panelPadV,
              ),
              child: needsScrollFallback
                  ? SingleChildScrollView(child: panelBody)
                  : panelBody,
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Exact Approved Full-Screen Factory Background (Image 2)
                FadeTransition(
                  opacity: _bgFade,
                  child: Image.asset(
                    'assets/images/vmi_login_background.jpg',
                    fit: BoxFit.cover,
                    alignment: bgAlignment,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.high,
                  ),
                ),

                // 2. Subtle Upper-Left Scrim ONLY behind Branding
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: isStacked
                              ? const Alignment(0.0, -0.9)
                              : const Alignment(-0.88, -0.85),
                          radius: isStacked ? 1.15 : 0.90,
                          colors: [
                            const Color(0xFF0A1422).withValues(alpha: 0.40),
                            const Color(0xFF0A1422).withValues(alpha: 0.12),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.50, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Responsive Single-Screen Layout (NO scrollbar!)
                if (!isStacked) ...[
                  Positioned(
                    left: (w * 0.036).clamp(32.0, 72.0),
                    top: (h * 0.048).clamp(24.0, 60.0),
                    child: FadeTransition(
                      opacity: _bgFade,
                      child: _MinimalBrandHeader(
                        titleSize: titleSize,
                        companySize: companySize,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: rightMargin,
                        top: outerPadV,
                        bottom: outerPadV,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (w >= 960 &&
                              isKioskAuthorized &&
                              matchedName != null &&
                              _livePhotoUrl != null &&
                              _livePhotoUrl!.trim().isNotEmpty) ...[
                            _BigEmployeePortraitSpotlight(
                              key: ValueKey('spot_${code}_$_livePhotoUrl'),
                              name: matchedName,
                              code: code,
                              photoUrl: _livePhotoUrl!,
                              compact: w < 1260 || h < 740,
                              onTap: () => _openPortraitZoomModal(
                                name: matchedName,
                                code: code,
                                photoUrl: _livePhotoUrl!,
                              ),
                            ),
                            SizedBox(width: w < 1260 ? 16 : 24),
                          ],
                          FadeTransition(
                            opacity: _panelFade,
                            child: SlideTransition(
                              position: _panelSlide,
                              child: SizedBox(
                                width: panelWidth,
                                child: wrappedGlassPanel,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: w < 440 ? 14 : 28,
                        vertical: w < 460 ? 10 : 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FadeTransition(
                              opacity: _bgFade,
                              child: _MinimalBrandHeader(
                                titleSize: titleSize,
                                companySize: companySize,
                              ),
                            ),
                          ),
                          SizedBox(height: w < 460 ? 10 : 20),
                          Flexible(
                            child: FadeTransition(
                              opacity: _panelFade,
                              child: SlideTransition(
                                position: _panelSlide,
                                child: SizedBox(
                                  width: panelWidth,
                                  child: wrappedGlassPanel,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // 4. Discreet Non-Production Indicator (outside main panel)
                if (AppConfig.environment == AppEnv.dev)
                  Positioned(
                    left: 14,
                    bottom: 10,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16),
                          ),
                        ),
                        child: const Text(
                          'Test Environment',
                          style: TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Dynamically calculates EVERY internal height & gap from [panelInnerHeight]
  /// so the entire login panel fits cleanly on ONE screen with ZERO overflow
  /// and ZERO unnecessary empty space below Admin Login.
  Widget _buildGlassContent({
    required DemoAppState app,
    required String code,
    required String? matchedName,
    required bool isKioskAuthorized,
    required bool canLogin,
    required double panelInnerHeight,
    required bool isStacked,
    required bool isMobile,
  }) {
    final compact = panelInnerHeight < 680;
    final veryCompact = panelInnerHeight < 580;

    final double headingSize = veryCompact
        ? 19.0
        : compact
            ? 20.5
            : isStacked
                ? 20.5
                : 22.0;
    final double fieldHeight = veryCompact
        ? 38.0
        : compact
            ? 40.0
            : 43.0;
    final double identitySlotHeight = veryCompact
        ? 56.0
        : compact
            ? 62.0
            : 68.0;
    final double keyHeight = veryCompact
        ? 36.0
        : compact
            ? 38.0
            : 41.0;
    final double keyGap = veryCompact
        ? 6.0
        : compact
            ? 7.0
            : 8.0;
    final double digitFont = veryCompact
        ? 15.0
        : compact
            ? 16.0
            : 17.0;
    final double loginHeight = veryCompact
        ? 38.0
        : compact
            ? 40.0
            : 43.0;
    final double gapSm = veryCompact ? 6.0 : (compact ? 7.0 : 8.0);
    final double gapMd = veryCompact ? 9.0 : (compact ? 11.0 : 14.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Discreet Top-Right Language Switcher + Centered Reference-Style Heading
        Align(
          alignment: Alignment.centerRight,
          child: _GlassLanguageSelector(
            current: app.language,
            compact: isMobile,
            onSelected: (lang) =>
                ref.read(demoAppProvider.notifier).setLanguage(lang),
          ),
        ),
        SizedBox(height: veryCompact ? 4 : 6),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _localizedHeading(app.language),
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFF111827),
                fontSize: headingSize,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
                height: 1.15,
              ),
            ),
          ),
        ),
        SizedBox(height: gapMd),

        if (!isKioskAuthorized) ...[
          _buildUnauthorizedContent(app.language),
        ] else ...[
          // 2. Clean Form Label + Pure White Employee Code Input
          Text(
            _localizedEmployeeCodePlaceholder(app.language),
            style: const TextStyle(
              color: Color(0xFF374151),
              fontSize: 12.0,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 5),
          _GlassEmployeeCodeField(
            controller: _codeCtrl,
            focusNode: _codeFocus,
            placeholder: _localizedEmployeeCodePlaceholder(app.language),
            isActive: _activeTarget == _ActiveInputTarget.employeeCode,
            isLoading: _lookingUp,
            isMatched: matchedName != null,
            height: fieldHeight,
            fontSize: veryCompact ? 13.0 : 14.0,
            onTap: () => setState(
              () => _activeTarget = _ActiveInputTarget.employeeCode,
            ),
            onChanged: (v) => _onCodeChanged(v),
          ),

          // 3. Employee Identification Slot (hidden cleanly when no code entered!)
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: (!_lookingUp && matchedName == null && _lookupError == null)
                ? const SizedBox.shrink(key: ValueKey('id_empty'))
                : Padding(
                    padding: EdgeInsets.only(top: gapSm),
                    child: SizedBox(
                      height: identitySlotHeight,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeIn,
                        child: _lookingUp
                            ? Container(
                                key: const ValueKey('id_loading'),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: Colors.white,
                                  border: Border.all(
                                    color: const Color(0xFFE5E7EB),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Color(0xFF2563EB),
                                      ),
                                    ),
                                    SizedBox(width: 10),
                                    Text(
                                      'Finding employee...',
                                      style: TextStyle(
                                        color: Color(0xFF4B5563),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : matchedName != null
                                ? _EmployeeIdentityCard(
                                    key: ValueKey('id_${code}_$matchedName'),
                                    name: matchedName,
                                    code: code,
                                    photoUrl: _livePhotoUrl,
                                    compact: compact,
                                    veryCompact: veryCompact,
                                    onTapPhoto: (_livePhotoUrl != null &&
                                            _livePhotoUrl!.trim().isNotEmpty)
                                        ? () => _openPortraitZoomModal(
                                              name: matchedName,
                                              code: code,
                                              photoUrl: _livePhotoUrl!,
                                            )
                                        : null,
                                  )
                                : Container(
                                    key: ValueKey('id_err_$_lookupError'),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      color: const Color(0xFFFEF2F2),
                                      border: Border.all(
                                        color: const Color(0xFFFECACA),
                                      ),
                                    ),
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.error_outline_rounded,
                                          color: Color(0xFFDC2626),
                                          size: 16,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _lookupError ?? '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFB91C1C),
                                              fontSize: 12.0,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                      ),
                    ),
                  ),
          ),

          SizedBox(height: gapMd),

          // 4. Clean PIN Label + Circular Indicators (with shake on incorrect PIN!)
          GestureDetector(
            onTap: () {
              _codeFocus.unfocus();
              _keyboardFocus.requestFocus();
              setState(() => _activeTarget = _ActiveInputTarget.pin);
            },
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        _localizedPinLabel(app.language),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF374151),
                          fontSize: 12.0,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: _openEmployeePinResetModal,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 1,
                        ),
                        child: Text(
                          _localizedResetPinLabel(app.language),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF2563EB),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: veryCompact ? 7 : 9),
                AnimatedBuilder(
                  animation: _shakeOffset,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(_shakeOffset.value, 0),
                    child: child,
                  ),
                  child: _CircularPinIndicators(
                    length: _pin.length,
                    size: veryCompact ? 13 : 15,
                  ),
                ),
              ],
            ),
          ),

          // Reserved error slot (no jump when incorrect PIN shows!)
          SizedBox(
            height: veryCompact ? 17 : 20,
            child: Center(
              child: _loginError != null
                  ? Text(
                      _loginError!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),

          // 5. Clean White Tactile Numeric Keypad (1–9, Clear, 0, Backspace)
          _LiquidGlassKeypad(
            buttonHeight: keyHeight,
            spacing: keyGap,
            digitFontSize: digitFont,
            clearLabel: _localizedClearLabel(app.language),
            onDigit: _handleDigit,
            onClear: _handleClear,
            onBackspace: _handleBackspace,
          ),

          SizedBox(height: gapMd),

          // 6. Primary Solid Action Button (matches reference card proportion)
          _LiquidBlueLoginButton(
            label: _localizedLoginLabel(app.language),
            loadingLabel: 'Signing In...',
            loading: _submitting,
            enabled: canLogin,
            height: loginHeight,
            onPressed: _submitEmployeeLogin,
          ),
        ],

        // 7. Reference-Style "─── or ───" Divider + White Secondary Admin Login Button
        SizedBox(height: veryCompact ? 9 : 11),
        Row(
          children: [
            const Expanded(
              child: Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'or',
                style: TextStyle(
                  color: const Color(0xFF9CA3AF),
                  fontSize: veryCompact ? 11.0 : 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const Expanded(
              child: Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
            ),
          ],
        ),
        SizedBox(height: veryCompact ? 9 : 11),
        _GlassTextLink(
          icon: Icons.lock_outline_rounded,
          label: 'Admin Login',
          height: veryCompact ? 36 : 40,
          fontSize: veryCompact ? 12.5 : 13.0,
          onTap: _openAdminLoginModal,
        ),
      ],
    );
  }

  Widget _buildUnauthorizedContent(AppLanguage lang) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: const Color(0xFFEFF6FF),
              border: Border.all(
                color: const Color(0xFFBFDBFE),
                width: 1.0,
              ),
            ),
            child: const Icon(
              Icons.tablet_android_rounded,
              color: Color(0xFF2563EB),
              size: 24,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Device not authorized',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF111827),
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _msgDeviceUnauthorized(lang),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF6B7280),
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          _LiquidBlueLoginButton(
            label: 'Authorize Device',
            loadingLabel: 'Opening...',
            loading: false,
            enabled: true,
            height: 40,
            onPressed: _openDeviceSetupModal,
          ),
        ],
      ),
    );
  }

  String _localizedHeading(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Employee Login',
        AppLanguage.hi => 'कर्मचारी लॉगिन',
        AppLanguage.mr => 'कर्मचारी लॉगिन',
      };

  String _localizedEmployeeCodePlaceholder(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Employee code',
        AppLanguage.hi => 'कर्मचारी कोड',
        AppLanguage.mr => 'कर्मचारी कोड',
      };

  String _localizedPinLabel(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Enter 4-digit PIN',
        AppLanguage.hi => '4-अंकों का पिन दर्ज करें',
        AppLanguage.mr => '4-अंकी पिन टाका',
      };

  String _localizedClearLabel(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Clear',
        AppLanguage.hi => 'साफ़',
        AppLanguage.mr => 'पुसा',
      };

  String _localizedLoginLabel(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Login',
        AppLanguage.hi => 'लॉगिन',
        AppLanguage.mr => 'लॉगिन',
      };

  String _localizedResetPinLabel(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Reset PIN?',
        AppLanguage.hi => 'पिन रीसेट?',
        AppLanguage.mr => 'पिन रीसेट?',
      };

  String _msgCodeNotFound(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Employee code not found.',
        AppLanguage.hi => 'कर्मचारी कोड नहीं मिला।',
        AppLanguage.mr => 'कर्मचारी कोड सापडला नाही.',
      };

  String _msgIncorrectPin(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Incorrect PIN. Please try again.',
        AppLanguage.hi => 'गलत पिन। कृपया पुनः प्रयास करें।',
        AppLanguage.mr => 'चुकीचा पिन. कृपया पुन्हा प्रयत्न करा.',
      };

  String _msgEnterCode(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Please enter your employee code.',
        AppLanguage.hi => 'कृपया कर्मचारी कोड दर्ज करें।',
        AppLanguage.mr => 'कृपया कर्मचारी कोड टाका.',
      };

  String _msgEnterPin(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Please enter your 4-digit PIN.',
        AppLanguage.hi => 'कृपया 4-अंकों का पिन दर्ज करें।',
        AppLanguage.mr => 'कृपया 4-अंकी पिन टाका.',
      };

  String _msgDeviceUnauthorized(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Contact your administrator to authorize this device.',
        AppLanguage.hi => 'इस डिवाइस को अधिकृत करने के लिए प्रशासक से संपर्क करें।',
        AppLanguage.mr => 'हे उपकरण अधिकृत करण्यासाठी प्रशासकाशी संपर्क साधा.',
      };

  String _msgConnectionError(AppLanguage lang) => switch (lang) {
        AppLanguage.en => 'Unable to connect. Please check your internet connection.',
        AppLanguage.hi => 'कनेक्ट नहीं हो पा रहा। इंटरनेट जांचें।',
        AppLanguage.mr => 'कनेक्ट होत नाही. इंटरनेट तपासा.',
      };
}

// =============================================================================
// REUSABLE EMPLOYEE IDENTIFICATION CARD & FUTURE-READY AVATAR
// =============================================================================
class _BigEmployeePortraitSpotlight extends StatelessWidget {
  const _BigEmployeePortraitSpotlight({
    super.key,
    required this.name,
    required this.code,
    required this.photoUrl,
    required this.compact,
    required this.onTap,
  });

  final String name;
  final String code;
  final String photoUrl;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cardWidth = compact ? 200.0 : 238.0;
    final photoHeight = compact ? 210.0 : 254.0;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.scale(
          scale: 0.94 + (0.06 * t),
          child: child,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: cardWidth,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: Colors.white,
                width: 2.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.24),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: photoHeight,
                    child: Image.network(
                      photoUrl,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, _, _) => Container(
                        color: const Color(0xFFF3F4F6),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.person_rounded,
                          size: 64,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFF111827),
                          fontSize: compact ? 15.5 : 17.0,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.25,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      Icons.verified_rounded,
                      color: Color(0xFF16A34A),
                      size: 16,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Employee ID – $code',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF4B5563),
                    fontSize: 12.0,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmployeeIdentityCard extends StatelessWidget {
  const _EmployeeIdentityCard({
    super.key,
    required this.name,
    required this.code,
    this.photoUrl,
    required this.compact,
    required this.veryCompact,
    this.onTapPhoto,
  });

  final String name;
  final String code;
  final String? photoUrl;
  final bool compact;
  final bool veryCompact;
  final VoidCallback? onTapPhoto;

  @override
  Widget build(BuildContext context) {
    final avatarSize = veryCompact ? 42.0 : (compact ? 48.0 : 54.0);
    final nameSize = veryCompact ? 15.0 : (compact ? 16.0 : 17.0);
    final idSize = veryCompact ? 11.0 : 12.0;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: veryCompact ? 9 : 11,
        vertical: veryCompact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: const Color(0xFFF0FDF4),
        border: Border.all(
          color: const Color(0xFFBBF7D0),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: onTapPhoto,
            child: _EmployeeAvatar(
              code: code,
              name: name,
              photoUrl: photoUrl,
              size: avatarSize,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFF111827),
                          fontSize: nameSize,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.25,
                          height: 1.1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      Icons.verified_rounded,
                      color: Color(0xFF16A34A),
                      size: 15,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Employee ID – $code',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFF4B5563),
                    fontSize: idSize,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Future-ready circular employee profile avatar:
/// - Displays an authorized photo URL automatically when available.
/// - Gracefully falls back to bold white initial on distinct professional colors.
class _EmployeeAvatar extends StatelessWidget {
  const _EmployeeAvatar({
    required this.code,
    required this.name,
    this.photoUrl,
    required this.size,
  });

  final String code;
  final String name;
  final String? photoUrl;
  final double size;

  static Color _colorFor(String code, String name) => switch (code.trim()) {
        '001' => const Color(0xFF0E7490), // Deep Teal (Ramkumar)
        '002' => const Color(0xFF4338CA), // Royal Indigo (Ravi)
        '003' => const Color(0xFF047857), // Emerald (Ashok)
        '004' => const Color(0xFFB45309), // Warm Bronze (Sunil)
        _ => const [
            Color(0xFF0E7490),
            Color(0xFF4338CA),
            Color(0xFF047857),
            Color(0xFFB45309),
            Color(0xFF1D4ED8),
            Color(0xFF6D28D9),
          ][name.codeUnits.fold<int>(0, (a, b) => a + b) % 6],
      };

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final bg = _colorFor(code, name);

    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.75),
          width: 1.8,
        ),
        boxShadow: [
          BoxShadow(
            color: bg.withValues(alpha: 0.45),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.46,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    if (photoUrl == null || photoUrl!.trim().isEmpty) return fallback;

    return ClipOval(
      child: Image.network(
        photoUrl!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

// =============================================================================
// MINIMAL BRANDING (Upper-Left)
// =============================================================================
class _MinimalBrandHeader extends StatelessWidget {
  const _MinimalBrandHeader({
    required this.titleSize,
    required this.companySize,
  });

  final double titleSize;
  final double companySize;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'VMI ProTrack',
          style: TextStyle(
            color: Colors.white,
            fontSize: titleSize,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.0,
            height: 1.05,
            shadows: const [
              Shadow(
                color: Color(0x66000000),
                blurRadius: 18,
                offset: Offset(0, 3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Vijaya Manohar Industries Pvt. Ltd.',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.96),
            fontSize: companySize,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
            height: 1.18,
            shadows: const [
              Shadow(
                color: Color(0x66000000),
                blurRadius: 14,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// WARM-WHITE FLOATING LOGIN CARD (Clean Editorial Style)
// =============================================================================
class _LiquidGlassPanel extends StatelessWidget {
  const _LiquidGlassPanel({
    required this.radius,
    required this.padding,
    required this.child,
  });

  final double radius;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFAF6F1),
        borderRadius: borderRadius,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.72),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.20),
            blurRadius: 40,
            spreadRadius: 0,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.08),
            blurRadius: 10,
            spreadRadius: 0,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

// =============================================================================
// LIGHT LANGUAGE SELECTOR
// =============================================================================
class _GlassLanguageSelector extends StatelessWidget {
  const _GlassLanguageSelector({
    required this.current,
    required this.onSelected,
    this.compact = false,
  });

  final AppLanguage current;
  final ValueChanged<AppLanguage> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        popupMenuTheme: PopupMenuThemeData(
          color: Colors.white,
          elevation: 6,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
        ),
      ),
      child: PopupMenuButton<AppLanguage>(
        tooltip: 'Change language',
        initialValue: current,
        onSelected: onSelected,
        itemBuilder: (_) => AppLanguage.values
            .map(
              (lang) => PopupMenuItem<AppLanguage>(
                value: lang,
                child: Row(
                  children: [
                    Text(
                      lang.nativeName,
                      style: const TextStyle(
                        color: Color(0xFF1F2937),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (lang == current) ...[
                      const Spacer(),
                      const Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: Color(0xFF2563EB),
                      ),
                    ],
                  ],
                ),
              ),
            )
            .toList(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: Colors.white,
            border: Border.all(
              color: const Color(0xFFE5E7EB),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.language_rounded,
                  color: Color(0xFF6B7280), size: 13.5),
              const SizedBox(width: 5),
              Text(
                compact ? current.shortCode : current.nativeName,
                style: const TextStyle(
                  color: Color(0xFF374151),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 1),
              const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: Color(0xFF6B7280),
                size: 14,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// GLASS EMPLOYEE CODE FIELD
// =============================================================================
class _GlassEmployeeCodeField extends StatelessWidget {
  const _GlassEmployeeCodeField({
    required this.controller,
    required this.focusNode,
    required this.placeholder,
    required this.isActive,
    required this.isLoading,
    required this.isMatched,
    required this.height,
    required this.fontSize,
    required this.onTap,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String placeholder;
  final bool isActive;
  final bool isLoading;
  final bool isMatched;
  final double height;
  final double fontSize;
  final VoidCallback onTap;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final borderColor = isMatched
        ? const Color(0xFF16A34A)
        : isActive
            ? const Color(0xFF2563EB)
            : const Color(0xFFE5E7EB);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Colors.white,
        border: Border.all(
          color: borderColor,
          width: isActive || isMatched ? 1.3 : 1.0,
        ),
        boxShadow: isActive && !isMatched
            ? [
                BoxShadow(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      child: Row(
        children: [
          Icon(
            Icons.person_outline_rounded,
            color: isMatched
                ? const Color(0xFF16A34A)
                : isActive
                    ? const Color(0xFF2563EB)
                    : const Color(0xFF6B7280),
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const Key('employee_code_field'),
              controller: controller,
              focusNode: focusNode,
              onTap: onTap,
              onChanged: onChanged,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.next,
              cursorColor: const Color(0xFF2563EB),
              style: TextStyle(
                color: const Color(0xFF111827),
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.4,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: placeholder,
                hintStyle: TextStyle(
                  color: const Color(0xFF9CA3AF),
                  fontSize: fontSize - 0.5,
                  fontWeight: FontWeight.w400,
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (isLoading)
            const SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF2563EB),
              ),
            )
          else if (controller.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: const Icon(
                Icons.close_rounded,
                color: Color(0xFF9CA3AF),
                size: 17,
              ),
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// FOUR CIRCULAR PIN INDICATORS
// =============================================================================
class _CircularPinIndicators extends StatelessWidget {
  const _CircularPinIndicators({required this.length, this.size = 22});
  final int length;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'PIN digits entered: $length of 4',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(4, (i) {
          final filled = i < length;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? const Color(0xFF2563EB) : Colors.white,
              border: Border.all(
                color: filled
                    ? const Color(0xFF2563EB)
                    : const Color(0xFFCBD5E1),
                width: filled ? 1.5 : 1.5,
              ),
              boxShadow: filled
                  ? [
                      BoxShadow(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.30),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
          );
        }),
      ),
    );
  }
}

// =============================================================================
// LIQUID GLASS NUMERIC KEYPAD
// =============================================================================
class _LiquidGlassKeypad extends StatelessWidget {
  const _LiquidGlassKeypad({
    required this.buttonHeight,
    required this.spacing,
    required this.digitFontSize,
    required this.clearLabel,
    required this.onDigit,
    required this.onClear,
    required this.onBackspace,
  });

  final double buttonHeight;
  final double spacing;
  final double digitFontSize;
  final String clearLabel;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    Widget row(List<Widget> children) => Padding(
          padding: EdgeInsets.only(bottom: spacing),
          child: Row(
            children: [
              Expanded(child: children[0]),
              SizedBox(width: spacing),
              Expanded(child: children[1]),
              SizedBox(width: spacing),
              Expanded(child: children[2]),
            ],
          ),
        );

    Widget numKey(String d) => _GlassKeyPill(
          height: buttonHeight,
          semanticLabel: d,
          onTap: () => onDigit(d),
          child: Text(
            d,
            style: TextStyle(
              color: const Color(0xFF111827),
              fontSize: digitFontSize,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row([numKey('1'), numKey('2'), numKey('3')]),
        row([numKey('4'), numKey('5'), numKey('6')]),
        row([numKey('7'), numKey('8'), numKey('9')]),
        Row(
          children: [
            Expanded(
              child: _GlassKeyPill(
                height: buttonHeight,
                semanticLabel: clearLabel,
                onTap: onClear,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      clearLabel,
                      style: TextStyle(
                        color: const Color(0xFF4B5563),
                        fontSize: (digitFontSize * 0.74).clamp(11.0, 12.5),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: spacing),
            Expanded(child: numKey('0')),
            SizedBox(width: spacing),
            Expanded(
              child: _GlassKeyPill(
                height: buttonHeight,
                semanticLabel: 'Backspace',
                onTap: onBackspace,
                child: Icon(
                  Icons.backspace_outlined,
                  color: const Color(0xFF4B5563),
                  size: (digitFontSize * 1.05).clamp(16.0, 19.0),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GlassKeyPill extends StatefulWidget {
  const _GlassKeyPill({
    required this.height,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
  });

  final double height;
  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_GlassKeyPill> createState() => _GlassKeyPillState();
}

class _GlassKeyPillState extends State<_GlassKeyPill> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: widget.semanticLabel,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) {
            setState(() => _pressed = false);
            widget.onTap();
          },
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              height: widget.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: radius,
                color: _pressed
                    ? const Color(0xFFE5E7EB)
                    : _hovered
                        ? const Color(0xFFF3F4F6)
                        : Colors.white,
                border: Border.all(
                  color: _pressed || _hovered
                      ? const Color(0xFFD1D5DB)
                      : const Color(0xFFE5E7EB),
                  width: 1.0,
                ),
                boxShadow: _pressed
                    ? null
                    : [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        ),
                      ],
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// VIBRANT LIQUID BLUE PILL BUTTON (#00A2FF -> #005CFF)
// =============================================================================
class _LiquidBlueLoginButton extends StatefulWidget {
  const _LiquidBlueLoginButton({
    required this.label,
    required this.loadingLabel,
    required this.loading,
    required this.enabled,
    required this.height,
    required this.onPressed,
  });

  final String label;
  final String loadingLabel;
  final bool loading;
  final bool enabled;
  final double height;
  final VoidCallback onPressed;

  @override
  State<_LiquidBlueLoginButton> createState() => _LiquidBlueLoginButtonState();
}

class _LiquidBlueLoginButtonState extends State<_LiquidBlueLoginButton> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && !widget.loading;
    final radius = BorderRadius.circular(10);
    return Semantics(
      button: true,
      enabled: active,
      excludeSemantics: true,
      label: widget.loading ? widget.loadingLabel : widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: active ? (_) => setState(() => _pressed = true) : null,
          onTapUp: active
              ? (_) {
                  setState(() => _pressed = false);
                  widget.onPressed();
                }
              : null,
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.985 : 1.0,
            duration: const Duration(milliseconds: 90),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: widget.height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: radius,
                color: widget.enabled || widget.loading
                    ? (_hovered
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF2563EB))
                    : const Color(0xFFE2E8F0),
                boxShadow: active || widget.loading
                    ? [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withValues(
                            alpha: _hovered ? 0.32 : 0.22,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ]
                    : null,
              ),
              child: widget.loading
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.0,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          widget.loadingLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      widget.label,
                      style: TextStyle(
                        color: widget.enabled
                            ? Colors.white
                            : const Color(0xFF64748B),
                        fontSize: (widget.height * 0.34).clamp(13.0, 14.5),
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.15,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassTextLink extends StatefulWidget {
  const _GlassTextLink({
    required this.icon,
    required this.label,
    required this.onTap,
    this.height = 40,
    this.fontSize = 13.0,
  });

  final IconData icon;
  final String label;
  final double height;
  final double fontSize;
  final VoidCallback onTap;

  @override
  State<_GlassTextLink> createState() => _GlassTextLinkState();
}

class _GlassTextLinkState extends State<_GlassTextLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: widget.height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: _hovered ? const Color(0xFFF9FAFB) : Colors.white,
            border: Border.all(
              color: _hovered
                  ? const Color(0xFFD1D5DB)
                  : const Color(0xFFE5E7EB),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.03),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                color: const Color(0xFF374151),
                size: widget.fontSize + 2.5,
              ),
              const SizedBox(width: 7),
              Text(
                widget.label,
                style: TextStyle(
                  color: const Color(0xFF1F2937),
                  fontSize: widget.fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// LIQUID GLASS ADMIN LOGIN MODAL
// =============================================================================
class _LiquidGlassAdminModal extends ConsumerStatefulWidget {
  const _LiquidGlassAdminModal();

  @override
  ConsumerState<_LiquidGlassAdminModal> createState() =>
      _LiquidGlassAdminModalState();
}

class _LiquidGlassAdminModalState
    extends ConsumerState<_LiquidGlassAdminModal> {
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final u = _userCtrl.text.trim();
    final p = _passCtrl.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _error = 'Please enter your username and password.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    if (AppConfig.isDemo) {
      final acct = DemoSeed.managementAccounts().first;
      ref.read(demoAppProvider.notifier).loginManagementSession(acct);
      if (mounted) {
        Navigator.of(context).pop();
        context.go(RoleDashboardConfig.forRole(acct.role).homeRoute);
      }
      return;
    }

    final err =
        await ref.read(demoAppProvider.notifier).loginManagementLive(u, p);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _loading = false;
        _error = friendlyErrorMessage(err);
      });
      return;
    }
    final role = ref.read(demoAppProvider).session?.role;
    setState(() => _loading = false);
    Navigator.of(context).pop();
    if (role != null) {
      context.go(RoleDashboardConfig.forRole(role).homeRoute);
    }
  }

  Future<void> _forgotPassword() async {
    final emailCtrl = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Password'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enter your registered administrator email address to receive a password reset link.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: emailCtrl,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email address',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, emailCtrl.text.trim()),
            child: const Text('Send Reset Link'),
          ),
        ],
      ),
    );
    emailCtrl.dispose();
    if (email == null || email.isEmpty || !mounted) return;
    if (!email.contains('@')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(demoAppProvider.notifier).requestPasswordResetLive(email);
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If that email is registered, a password reset link has been sent.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = friendlyErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: _LiquidGlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            color: const Color(0xFFEFF6FF),
                            border: Border.all(
                              color: const Color(0xFFBFDBFE),
                            ),
                          ),
                          child: const Icon(Icons.lock_outline_rounded,
                              color: Color(0xFF2563EB), size: 17),
                        ),
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Text(
                            'Admin Login',
                            style: TextStyle(
                              color: Color(0xFF111827),
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded,
                              color: Color(0xFF6B7280), size: 20),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: Color(0xFFE5E7EB)),
                    const SizedBox(height: 16),
                    const Text(
                      'Username',
                      style: TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 12.0,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 5),
                    _glassModalField(
                      key: const Key('mgmt_username_field'),
                      controller: _userCtrl,
                      label: 'Enter your username',
                      icon: Icons.person_outline_rounded,
                      autofocus: true,
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Password',
                      style: TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 12.0,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 5),
                    _glassModalField(
                      key: const Key('mgmt_password_field'),
                      controller: _passCtrl,
                      label: 'Enter your password',
                      icon: Icons.lock_outline_rounded,
                      obscureText: _obscure,
                      onSubmitted: (_) => _submit(),
                      trailing: IconButton(
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: const Color(0xFF6B7280),
                          size: 18,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Color(0xFFDC2626),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    _LiquidBlueLoginButton(
                      label: 'Login',
                      loadingLabel: 'Signing In...',
                      loading: _loading,
                      enabled: !_loading,
                      height: 43,
                      onPressed: _submit,
                    ),
                    if (!AppConfig.isDemo) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _loading ? null : _forgotPassword,
                          child: const Text(
                            'Forgot password?',
                            style: TextStyle(
                              color: Color(0xFF2563EB),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (AppConfig.isDemo) ...[
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: Color(0xFFE5E7EB)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: DemoSeed.managementAccounts()
                            .map(
                              (a) => ActionChip(
                                backgroundColor: Colors.white,
                                side: const BorderSide(
                                  color: Color(0xFFE5E7EB),
                                ),
                                label: Text(
                                  a.role.label,
                                  style: const TextStyle(
                                    color: Color(0xFF374151),
                                    fontSize: 11.5,
                                  ),
                                ),
                                onPressed: () {
                                  ref
                                      .read(demoAppProvider.notifier)
                                      .loginManagementSession(a);
                                  Navigator.of(context).pop();
                                  context.go(RoleDashboardConfig.forRole(a.role)
                                      .homeRoute);
                                },
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// LIQUID GLASS TABLET AUTHORIZATION MODAL
// =============================================================================
class _LiquidGlassDeviceSetupModal extends ConsumerStatefulWidget {
  const _LiquidGlassDeviceSetupModal();

  @override
  ConsumerState<_LiquidGlassDeviceSetupModal> createState() =>
      _LiquidGlassDeviceSetupModalState();
}

class _LiquidGlassDeviceSetupModalState
    extends ConsumerState<_LiquidGlassDeviceSetupModal> {
  final TextEditingController _tokenCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _enroll() async {
    if (_loading) return;
    final tok = _tokenCtrl.text.trim();
    if (tok.isEmpty) {
      setState(() => _error = 'Please enter the authorization code.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final err = await ref.read(demoAppProvider.notifier).enrollKioskLive(tok);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _loading = false;
        _error = friendlyErrorMessage(err);
      });
      return;
    }
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Device authorized successfully.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: _LiquidGlassPanel(
              radius: 20,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Authorize Device',
                          style: TextStyle(
                            color: Color(0xFF111827),
                            fontSize: 18.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded,
                            color: Color(0xFF6B7280), size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Divider(height: 1, color: Color(0xFFE5E7EB)),
                  const SizedBox(height: 16),
                  _glassModalField(
                    controller: _tokenCtrl,
                    label: 'Authorization code',
                    icon: Icons.vpn_key_outlined,
                    autofocus: true,
                    obscureText: true,
                    onSubmitted: (_) => _enroll(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _LiquidBlueLoginButton(
                    label: 'Authorize Device',
                    loadingLabel: 'Authorizing...',
                    loading: _loading,
                    enabled: !_loading,
                    height: 43,
                    onPressed: _enroll,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassEmployeePinResetModal extends ConsumerStatefulWidget {
  const _LiquidGlassEmployeePinResetModal({this.initialCode = ''});

  final String initialCode;

  @override
  ConsumerState<_LiquidGlassEmployeePinResetModal> createState() =>
      _LiquidGlassEmployeePinResetModalState();
}

class _LiquidGlassEmployeePinResetModalState
    extends ConsumerState<_LiquidGlassEmployeePinResetModal> {
  late final TextEditingController _codeCtrl;
  final TextEditingController _currentPinCtrl = TextEditingController();
  final TextEditingController _newPinCtrl = TextEditingController();
  final TextEditingController _confirmPinCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _codeCtrl = TextEditingController(text: widget.initialCode);
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _currentPinCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final code = _codeCtrl.text.trim();
    final currentPin = _currentPinCtrl.text.trim();
    final newPin = _newPinCtrl.text.trim();
    final confirmPin = _confirmPinCtrl.text.trim();

    if (code.isEmpty) {
      setState(() => _error = 'Please enter your Employee Code.');
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(currentPin)) {
      setState(() => _error = 'Enter your 4-digit Current PIN.');
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(newPin)) {
      setState(() => _error = 'New PIN must be exactly 4 digits.');
      return;
    }
    if (newPin != confirmPin) {
      setState(() => _error = 'New PIN and Confirm PIN do not match.');
      return;
    }
    if (newPin == currentPin) {
      setState(() => _error = 'New PIN must be different from your current PIN.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final String? err;
    if (AppConfig.isDemo) {
      err = ref.read(demoAppProvider.notifier).changeEmployeePinDemo(
            employeeCode: code,
            currentPin: currentPin,
            newPin: newPin,
          );
    } else {
      err = await ref.read(demoAppProvider.notifier).changeEmployeePinLive(
            code: code,
            currentPin: currentPin,
            newPin: newPin,
          );
    }

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _loading = false;
        _error = err;
      });
      return;
    }
    setState(() {
      _loading = false;
      _done = true;
      _currentPinCtrl.clear();
      _newPinCtrl.clear();
      _confirmPinCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final pinFormatters = <TextInputFormatter>[
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(4),
    ];

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 400,
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 22),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.06),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.16),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: const Color(0xFFEFF6FF),
                      ),
                      child: const Icon(
                        Icons.pin_outlined,
                        color: Color(0xFF2563EB),
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Reset Employee PIN',
                        style: TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_done) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF16A34A),
                          size: 22,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Your PIN has been updated. Please sign in using your new 4-digit PIN.',
                            style: TextStyle(
                              color: Color(0xFF166534),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _LiquidBlueLoginButton(
                    label: 'Back to Login',
                    loadingLabel: 'Closing...',
                    loading: false,
                    enabled: true,
                    height: 43,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Text(
                      'First time? Use your 4-digit Employee ID as Current PIN (e.g. ID 3 → 0003, ID 870 → 0870).',
                      style: TextStyle(
                        color: Color(0xFF374151),
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _glassModalField(
                    controller: _codeCtrl,
                    label: 'Employee Code',
                    icon: Icons.badge_outlined,
                    autofocus: widget.initialCode.isEmpty,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 10),
                  _glassModalField(
                    controller: _currentPinCtrl,
                    label: 'Current 4-digit PIN',
                    icon: Icons.lock_outline_rounded,
                    obscureText: _obscure,
                    autofocus: widget.initialCode.isNotEmpty,
                    keyboardType: TextInputType.number,
                    inputFormatters: pinFormatters,
                    textInputAction: TextInputAction.next,
                    trailing: IconButton(
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                        color: const Color(0xFF6B7280),
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _glassModalField(
                    controller: _newPinCtrl,
                    label: 'New 4-digit PIN',
                    icon: Icons.password_outlined,
                    obscureText: _obscure,
                    keyboardType: TextInputType.number,
                    inputFormatters: pinFormatters,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 10),
                  _glassModalField(
                    controller: _confirmPinCtrl,
                    label: 'Confirm New 4-digit PIN',
                    icon: Icons.check_circle_outline_rounded,
                    obscureText: _obscure,
                    keyboardType: TextInputType.number,
                    inputFormatters: pinFormatters,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _LiquidBlueLoginButton(
                    label: 'Update PIN',
                    loadingLabel: 'Updating...',
                    loading: _loading,
                    enabled: !_loading,
                    height: 43,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Forgot your custom PIN? Ask your Plant Head / Admin to reset it from Master Data → Employees → Reset PIN.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF6B7280),
                      fontSize: 11.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _glassModalField({
  Key? key,
  required TextEditingController controller,
  required String label,
  required IconData icon,
  bool autofocus = false,
  bool obscureText = false,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
  TextInputAction? textInputAction,
  ValueChanged<String>? onSubmitted,
  Widget? trailing,
}) {
  return Container(
    height: 44,
    padding: const EdgeInsets.only(left: 12, right: 4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      color: Colors.white,
      border: Border.all(
        color: const Color(0xFFE5E7EB),
        width: 1.0,
      ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.03),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ],
    ),
    child: Row(
      children: [
        Icon(icon, color: const Color(0xFF6B7280), size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            key: key,
            controller: controller,
            autofocus: autofocus,
            obscureText: obscureText,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            textInputAction: textInputAction,
            onSubmitted: onSubmitted,
            cursorColor: const Color(0xFF2563EB),
            style: const TextStyle(
              color: Color(0xFF111827),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: label,
              hintStyle: const TextStyle(
                color: Color(0xFF9CA3AF),
                fontSize: 13.5,
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
