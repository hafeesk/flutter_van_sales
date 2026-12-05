import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// "Remember my login": site, username, route and password kept in the
/// phone's secure storage (Android Keystore). Survives sign-out; cleared
/// only by "Forget saved login" or by unticking Remember.
class SavedLogin {
  static const _s = FlutterSecureStorage();

  final String url, username, password, territory;
  final bool remember;
  const SavedLogin({this.url = '', this.username = '', this.password = '', this.territory = '', this.remember = true});

  bool get hasSaved => username.isNotEmpty;

  static Future<SavedLogin> load() async {
    final v = await _s.readAll();
    return SavedLogin(
      url: v['login_url'] ?? '',
      username: v['login_user'] ?? '',
      password: v['login_pwd'] ?? '',
      territory: v['login_territory'] ?? '',
      remember: (v['login_remember'] ?? 'true') == 'true',
    );
  }

  static Future<void> save({required String url, required String username, required String password, required String territory}) async {
    await _s.write(key: 'login_url', value: url.trim());
    await _s.write(key: 'login_user', value: username.trim());
    await _s.write(key: 'login_pwd', value: password);
    await _s.write(key: 'login_territory', value: territory.trim());
    await _s.write(key: 'login_remember', value: 'true');
  }

  /// Keeps the site address (handy for the next person) but forgets the person.
  static Future<void> forget() async {
    for (final k in ['login_user', 'login_pwd', 'login_territory']) {
      await _s.delete(key: k);
    }
    await _s.write(key: 'login_remember', value: 'false');
  }
}
