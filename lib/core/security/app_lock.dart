import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

class AppLockService {
  static const _storage = FlutterSecureStorage();
  static const _key = 'fintrack.biometric_lock.enabled.v1';
  static final enabled = ValueNotifier<bool>(false);
  static final _auth = LocalAuthentication();
  static bool _sessionAuthenticated = false;

  static Future<bool> readEnabled() async {
    final value = await _storage.read(key: _key) == 'true';
    enabled.value = value;
    return value;
  }

  static Future<bool> configure(bool value) async {
    if (value) {
      final supported = await _auth.isDeviceSupported();
      if (!supported)
        throw StateError('Set up a device PIN or biometric unlock first.');
      final authenticated = await _auth.authenticate(
        localizedReason: 'Confirm to enable FinTrack app lock',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      if (!authenticated) return false;
      _sessionAuthenticated = true;
    }
    await _storage.write(key: _key, value: value ? 'true' : 'false');
    enabled.value = value;
    if (!value) _sessionAuthenticated = false;
    return true;
  }

  static Future<bool> authenticate() async {
    try {
      final passed = await _auth.authenticate(
        localizedReason: 'Unlock FinTrack',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      _sessionAuthenticated = passed;
      return passed;
    } catch (_) {
      _sessionAuthenticated = false;
      return false;
    }
  }

  static bool takeSessionAuthentication() {
    final value = _sessionAuthenticated;
    _sessionAuthenticated = false;
    return value;
  }
}

class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _loading = true;
  bool _locked = true;
  bool _authenticating = false;
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockService.enabled.addListener(_settingChanged);
    _initialize();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLockService.enabled.removeListener(_settingChanged);
    super.dispose();
  }

  Future<void> _initialize() async {
    final enabled = await AppLockService.readEnabled();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _locked = enabled;
    });
    if (enabled) {
      if (AppLockService.takeSessionAuthentication()) {
        setState(() => _locked = false);
      } else {
        await _unlock();
      }
    }
  }

  void _settingChanged() {
    final enabled = AppLockService.enabled.value;
    if (!enabled) {
      if (mounted) setState(() => _locked = false);
      return;
    }
    if (AppLockService.takeSessionAuthentication()) {
      if (mounted) setState(() => _locked = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!AppLockService.enabled.value) return;
    if (state == AppLifecycleState.paused && !_authenticating) {
      _wasBackgrounded = true;
      if (mounted) setState(() => _locked = true);
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    _authenticating = true;
    final ok = await AppLockService.authenticate();
    _authenticating = false;
    if (mounted) setState(() => _locked = !ok);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || (AppLockService.enabled.value && _locked)) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 12),
              const Text(
                'FinTrack is locked',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _unlock,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Unlock'),
              ),
            ],
          ),
        ),
      );
    }
    return widget.child;
  }
}
