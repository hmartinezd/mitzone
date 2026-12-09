import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../domain/device_token.dart';
import '../domain/device_token_repository.dart';
import '../domain/push_route_resolver.dart';

/// Best-effort FCM lifecycle; invoke only after authenticated app readiness.
class PushNotificationService with WidgetsBindingObserver {
  PushNotificationService(this.repository, this.userId);
  final DeviceTokenRepository repository;
  final String userId;
  StreamSubscription<String>? _refresh;
  final List<StreamSubscription<dynamic>> _messageSubscriptions = [];
  String? _token;
  bool _disposed = false;
  bool _unregistering = false;
  FirebaseMessaging? _messaging;
  Future<void> Function(Map<String, dynamic>)? onTap;
  Future<void> Function()? onForeground;

  Future<AuthorizationStatus> start() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      if (_disposed) return AuthorizationStatus.notDetermined;
      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;
      WidgetsBinding.instance.addObserver(this);
      _messageSubscriptions.add(
        FirebaseMessaging.onMessage.listen((_) => onForeground?.call()),
      );
      _messageSubscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => onTap?.call(message.data),
        ),
      );
      final initial = await messaging.getInitialMessage();
      if (_disposed) return AuthorizationStatus.notDetermined;
      if (initial != null) await onTap?.call(initial.data);
      final settings = await messaging.requestPermission(provisional: true);
      if (_disposed || !_permitsDelivery(settings.authorizationStatus)) {
        return settings.authorizationStatus;
      }
      await _register(await messaging.getToken());
      if (!_disposed) {
        _refresh = messaging.onTokenRefresh.listen((token) {
          unawaited(_syncPermission(token: token));
        });
      }
      return settings.authorizationStatus;
    } on Object catch (error) {
      if (kDebugMode) {
        debugPrint('Push setup unavailable: ${error.runtimeType}');
      }
      return AuthorizationStatus.notDetermined;
    }
  }

  static String? route(Map<String, dynamic> data) =>
      PushRouteResolver.resolve(data);

  bool _permitsDelivery(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_syncPermission());
  }

  Future<void> _syncPermission({String? token}) async {
    final messaging = _messaging;
    if (_disposed || _unregistering || messaging == null) return;
    try {
      final settings = await messaging.getNotificationSettings();
      if (_disposed) return;
      if (_permitsDelivery(settings.authorizationStatus)) {
        await _register(token ?? await messaging.getToken());
      } else if (_token case final registered?) {
        await repository.remove(userId, registered);
        if (_token == registered) _token = null;
      }
    } catch (_) {
      // OS permission still controls delivery while registration is unavailable.
    }
  }

  Future<void> _register(String? token) async {
    if (_disposed ||
        _unregistering ||
        token == null ||
        token.isEmpty ||
        token == _token) {
      return;
    }
    final previous = _token;
    await repository.register(
      userId,
      DeviceToken(
        token: token,
        platform: defaultTargetPlatform == TargetPlatform.iOS
            ? DevicePlatform.ios
            : DevicePlatform.android,
      ),
    );
    if (_disposed || _unregistering) {
      await _removeRegistration(token);
      return;
    }
    _token = token;
    if (previous != null) await repository.remove(userId, previous);
  }

  Future<void> _removeRegistration(String token) async {
    try {
      await repository.remove(userId, token);
    } catch (_) {
      // Auth can already have been revoked during disposal.
    }
  }

  Future<void> unregister() async {
    _unregistering = true;
    final messaging = _messaging;
    final token = _token;
    _token = null;
    if (token != null) await _removeRegistration(token);
    if (messaging == null) return;
    try {
      await messaging.deleteToken();
    } catch (_) {
      // The owner-scoped server registration is removed independently.
    }
  }

  void restoreRegistration() {
    _unregistering = false;
    unawaited(_syncPermission());
  }

  Future<void> dispose() async {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    await _refresh?.cancel();
    for (final subscription in _messageSubscriptions) {
      await subscription.cancel();
    }
    if (_token case final token?) await _removeRegistration(token);
  }
}
