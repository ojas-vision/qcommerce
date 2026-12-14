import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'models.dart';

/// An API error with the server's human-readable message (RFC 7807 "title") and stable code.
class ApiException implements Exception {
  final int status;
  final String message;
  final String? code;
  ApiException(this.status, this.message, [this.code]);
  @override
  String toString() => message;
}

/// Signed-in user, tokens, and the HTTP plumbing that uses them.
///
/// * Access tokens last 30 minutes; [send] refreshes automatically when one expires or a call returns 401.
/// * [activeRole] is the role whose screens are showing. A user with several roles switches between them.
/// * For a hardened production app store tokens in flutter_secure_storage instead of shared_preferences.
class Session extends ChangeNotifier {
  static const _key = 'ojas.session';
  static const _roleKey = 'ojas.activeRole';

  final http.Client _http = http.Client();
  String? _access;
  DateTime? _accessExpires;
  String? _refresh;
  AppUser? user;
  Role? activeRole;
  bool ready = false;
  Future<bool>? _refreshing;

  bool get isLoggedIn => user != null;
  String? get accessToken => _access;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        _apply(jsonDecode(raw));
        final saved = prefs.getString(_roleKey);
        activeRole = user!.roles.firstWhere((r) => roleToApi(r) == saved,
            orElse: () => _defaultRole(user!));
      } catch (_) {
        await prefs.remove(_key);
      }
    }
    ready = true;
    notifyListeners();
  }

  // ───────────── Auth flow ─────────────

  /// Returns the dev OTP when the server is in development mode, otherwise null.
  Future<String?> requestOtp(String phone) async {
    final res = await send('POST', '/api/auth/otp/request',
        body: {'phone': phone}, auth: false);
    return res['devCode'] as String?;
  }

  Future<void> verifyOtp(String phone, String code, {String? name}) async {
    final res = await send('POST', '/api/auth/otp/verify',
        body: {'phone': phone, 'code': code, 'name': name}, auth: false);
    await _save(res);
    activeRole = _defaultRole(user!);
    notifyListeners();
  }

  /// Runs right before sign-out while the tokens still work (e.g. to stop push to this phone).
  Future<void> Function()? beforeLogout;

  Future<void> logout() async {
    try {
      await beforeLogout?.call();
    } catch (_) {/* signing out must always work */}
    final token = _refresh;
    _access = _refresh = null;
    user = null;
    activeRole = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    notifyListeners();
    if (token != null) {
      unawaited(send('POST', '/api/auth/logout',
              body: {'refreshToken': token}, auth: false)
          .catchError((_) => null));
    }
  }

  Future<void> switchRole(Role role) async {
    if (!(user?.roles.contains(role) ?? false)) return;
    activeRole = role;
    (await SharedPreferences.getInstance())
        .setString(_roleKey, roleToApi(role));
    notifyListeners();
  }

  /// Re-reads roles from the server (after an admin changes them).
  Future<void> reloadRoles() async {
    if (await _doRefresh() && !(user!.roles.contains(activeRole))) {
      activeRole = _defaultRole(user!);
    }
    notifyListeners();
  }

  Role _defaultRole(AppUser u) {
    for (final r in [Role.admin, Role.storeStaff, Role.rider, Role.customer]) {
      if (u.roles.contains(r)) return r;
    }
    return Role.customer;
  }

  // ───────────── HTTP ─────────────

  Future<dynamic> get(String path, [Map<String, dynamic>? query]) =>
      send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) =>
      send('POST', path, body: body ?? {});
  Future<dynamic> put(String path, Object body,
          [Map<String, dynamic>? query]) =>
      send('PUT', path, body: body, query: query);
  Future<dynamic> delete(String path) => send('DELETE', path);

  Future<dynamic> send(String method, String path,
      {Object? body,
      Map<String, dynamic>? query,
      bool auth = true,
      bool retried = false}) async {
    if (auth &&
        _access != null &&
        _accessExpires != null &&
        _accessExpires!
            .isBefore(DateTime.now().add(const Duration(seconds: 30)))) {
      await _doRefresh();
    }
    final q = query?.map((k, v) => MapEntry(k, v?.toString() ?? ''))
      ?..removeWhere((k, v) => v.isEmpty);
    final uri = Uri.parse('${AppConfig.apiBaseUrl}$path')
        .replace(queryParameters: (q?.isEmpty ?? true) ? null : q);
    final req = http.Request(method, uri)
      ..headers['Accept'] = 'application/json';
    if (auth && _access != null)
      req.headers['Authorization'] = 'Bearer $_access';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }

    http.Response res;
    try {
      // 70 s: a sleeping Render free-tier service can take ~50 s to wake up.
      res = await http.Response.fromStream(
          await _http.send(req).timeout(const Duration(seconds: 70)));
    } on TimeoutException {
      throw ApiException(
          0, 'The server took too long to answer. Please try again.');
    } catch (_) {
      throw ApiException(0,
          'Cannot reach Ojas. Check your connection (API: ${AppConfig.apiBaseUrl}).');
    }

    if (res.statusCode == 401 && auth && !retried && _refresh != null) {
      if (await _doRefresh())
        return send(method, path,
            body: body, query: query, auth: auth, retried: true);
      await logout();
    }
    final text = utf8.decode(res.bodyBytes);
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 400) {
      String message = 'Request failed (${res.statusCode}).';
      if (data is Map) {
        if (data['errors'] is Map) {
          message =
              (data['errors'] as Map).values.expand((e) => e as List).join(' ');
        } else if (data['title'] is String) {
          message = data['title'];
        }
      }
      if (res.statusCode == 429)
        message = 'Too many attempts. Wait a minute and try again.';
      throw ApiException(res.statusCode, message,
          data is Map ? data['code'] as String? : null);
    }
    return data;
  }

  Future<bool> _doRefresh() {
    final token = _refresh;
    if (token == null) return Future.value(false);
    return _refreshing ??= () async {
      try {
        final res = await send('POST', '/api/auth/refresh',
            body: {'refreshToken': token}, auth: false);
        await _save(res);
        return true;
      } catch (_) {
        return false;
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<void> _save(Map<String, dynamic> res) async {
    _apply(res);
    (await SharedPreferences.getInstance()).setString(_key, jsonEncode(res));
    notifyListeners();
  }

  void _apply(Map<String, dynamic> res) {
    _access = res['accessToken'];
    _accessExpires = DateTime.parse(res['accessTokenExpiresAt']);
    _refresh = res['refreshToken'];
    user = AppUser.fromJson(res['user']);
  }
}
