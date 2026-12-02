import 'dart:convert';
import 'package:http/http.dart' as http;

class ErpException implements Exception {
  final String message;
  final int? status;
  ErpException(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Minimal Frappe / ERPNext REST client using API key + secret
/// (User > API Access > Generate Keys).
class ErpClient {
  final String baseUrl;
  final String apiKey;
  final String apiSecret;
  final Duration timeout;

  ErpClient(String url, this.apiKey, this.apiSecret, {this.timeout = const Duration(seconds: 30)})
      : baseUrl = url.trim().replaceAll(RegExp(r'/+$'), '');

  /// Client with no credentials, for the login call.
  ErpClient.guest(String url) : this(url, '', '');

  Map<String, String> get _headers => {
        if (apiKey.isNotEmpty) 'Authorization': 'token $apiKey:$apiSecret',
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      };

  Future<String> loggedUser() async {
    final r = await call('frappe.auth.get_logged_user');
    return r.toString();
  }

  Future<List<Map<String, dynamic>>> getList(
    String doctype, {
    List<String> fields = const ['name'],
    List<List<dynamic>> filters = const [],
    String? parent,
    String? orderBy,
    int limit = 0, // 0 = all rows
  }) async {
    final q = <String, String>{
      'fields': jsonEncode(fields),
      'filters': jsonEncode(filters),
      'limit_page_length': '$limit',
      if (parent != null) 'parent': parent,
      if (orderBy != null) 'order_by': orderBy,
    };
    final data = await _send('GET', '/api/resource/${Uri.encodeComponent(doctype)}', query: q);
    return (data as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> getDoc(String doctype, String name) async {
    final data = await _send('GET', '/api/resource/${Uri.encodeComponent(doctype)}/${Uri.encodeComponent(name)}');
    return Map<String, dynamic>.from(data as Map);
  }

  /// Inserts a document. Pass docstatus: 1 inside [doc] to submit in one call.
  Future<Map<String, dynamic>> insert(String doctype, Map<String, dynamic> doc) async {
    final data = await _send('POST', '/api/resource/${Uri.encodeComponent(doctype)}', body: doc);
    return Map<String, dynamic>.from(data as Map);
  }

  /// POST a whitelisted method with a JSON body; returns its `message`.
  Future<dynamic> post(String method, Map<String, dynamic> body) => _send('POST', '/api/method/$method', body: body, key: 'message');

  Future<dynamic> call(String method, [Map<String, String>? params]) =>
      _send('GET', '/api/method/$method', query: params, key: 'message');

  Future<dynamic> _send(String verb, String path, {Map<String, String>? query, Object? body, String key = 'data'}) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    late http.Response res;
    try {
      res = verb == 'GET'
          ? await http.get(uri, headers: _headers).timeout(timeout)
          : await http.post(uri, headers: _headers, body: jsonEncode(body)).timeout(timeout);
    } catch (e) {
      throw ErpException('Cannot reach server: $e');
    }
    dynamic json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw ErpException('Unexpected response (${res.statusCode})', res.statusCode);
    }
    if (res.statusCode >= 400) throw ErpException(_errorText(json, res.statusCode), res.statusCode);
    return (json as Map)[key];
  }

  static String _errorText(dynamic json, int status) {
    if (json is Map) {
      final sm = json['_server_messages'];
      if (sm is String) {
        try {
          final msgs = (jsonDecode(sm) as List).map((m) {
            final d = jsonDecode(m as String);
            return d is Map ? (d['message'] ?? '').toString() : d.toString();
          });
          final text = msgs.join('\n').replaceAll(RegExp(r'<[^>]*>'), '');
          if (text.trim().isNotEmpty) return text;
        } catch (_) {}
      }
      if (json['exception'] != null) return json['exception'].toString();
      if (json['message'] != null) return json['message'].toString();
    }
    return 'Server error $status';
  }
}
