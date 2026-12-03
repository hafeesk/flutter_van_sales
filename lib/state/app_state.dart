import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../data/erpnext_client.dart';
import '../data/local_store.dart';

/// Single source of truth for the app: settings, cached ERPNext masters,
/// the current cart, and the offline queue of documents to push.
class AppState extends ChangeNotifier {
  static const _uuid = Uuid();
  static const _secure = FlutterSecureStorage();
  static final _day = DateFormat('yyyy-MM-dd');

  // ---------- settings ----------
  String url = '', apiKey = '', apiSecret = '', posProfile = '', territory = '';
  double lowStockAt = 10;
  String user = '';

  bool get isConfigured => url.isNotEmpty && apiKey.isNotEmpty && posProfile.isNotEmpty && profile.isNotEmpty;
  ErpClient get client => ErpClient(url, apiKey, apiSecret);

  // ---------- cached masters ----------
  Map<String, dynamic> profile = {};
  List<Map<String, dynamic>> customers = [];
  List<Map<String, dynamic>> items = [];
  List<Map<String, dynamic>> itemGroups = []; // [{name, image}] image already falls back to parent group
  Map<String, double> prices = {};
  Map<String, String> barcodes = {};
  Map<String, double> binQty = {};
  List<Map<String, dynamic>> openInvoices = [];
  Map<String, dynamic>? shift; // open POS Opening Entry of this user
  DateTime? lastSync;

  // ---------- ui / sync state ----------
  int tab = 0;
  bool syncing = false;
  String? syncError;

  // ---------- cart ----------
  String? cartCustomer;
  final Map<String, double> cart = {}; // item_code -> qty

  // ================= lifecycle =================
  Future<void> load() async {
    final s = LocalStore.settings;
    url = s.get('url', defaultValue: '');
    apiKey = s.get('apiKey', defaultValue: '');
    apiSecret = await _secure.read(key: 'apiSecret') ?? '';
    posProfile = s.get('posProfile', defaultValue: '');
    territory = s.get('territory', defaultValue: '');
    lowStockAt = (s.get('lowStockAt', defaultValue: 10) as num).toDouble();
    user = s.get('user', defaultValue: '');
    _loadMasters();
    notifyListeners();
  }

  void _loadMasters() {
    final m = LocalStore.master;
    profile = LocalStore.map(m.get('profile'));
    customers = LocalStore.list(m.get('customers'));
    items = LocalStore.list(m.get('items'));
    itemGroups = LocalStore.list(m.get('item_groups'));
    prices = Map<String, double>.from((m.get('prices') ?? {}) as Map);
    barcodes = Map<String, String>.from((m.get('barcodes') ?? {}) as Map);
    binQty = Map<String, double>.from((m.get('bin') ?? {}) as Map);
    openInvoices = LocalStore.list(m.get('open_invoices'));
    final sh = m.get('shift');
    shift = sh == null ? null : LocalStore.map(sh);
    final ls = m.get('last_sync');
    lastSync = ls == null ? null : DateTime.tryParse(ls);
  }

  /// Validates credentials, stores settings and performs the first full sync.
  /// Signs in with the user's normal ERPNext username/email and password.
  /// The van_sales app returns API credentials for this user, which are kept
  /// in the phone's secure storage. [chooseProfile] is asked when the user
  /// may use more than one POS Profile (van).
  Future<void> connect({
    required String url,
    required String username,
    required String password,
    required Future<String?> Function(List<Map<String, dynamic>> profiles) chooseProfile,
    String territory = '',
  }) async {
    final guest = ErpClient.guest(url);
    final res = Map<String, dynamic>.from(
      await guest.post('van_sales.api.login', {'usr': username.trim(), 'pwd': password}) as Map,
    );
    final profiles = (res['pos_profiles'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (profiles.isEmpty) throw ErpException('No POS Profile (van) is assigned to this user.');
    final chosen = profiles.length == 1 ? profiles.first['name'] as String : await chooseProfile(profiles);
    if (chosen == null) throw ErpException('Choose a van to continue.');

    this
      ..url = guest.baseUrl
      ..apiKey = res['api_key'] as String
      ..apiSecret = res['api_secret'] as String
      ..posProfile = chosen
      ..territory = territory.trim()
      ..user = (res['full_name'] ?? res['user']).toString();
    await _secure.write(key: 'apiSecret', value: apiSecret);
    await LocalStore.settings.putAll({
      'url': this.url,
      'apiKey': apiKey,
      'posProfile': posProfile,
      'territory': this.territory,
      'user': user,
      'username': username.trim(),
    });
    await _pullMasters();
    notifyListeners();
  }

  Future<void> signOut() async {
    if (LocalStore.queue.isNotEmpty) {
      throw ErpException('Sync pending documents before signing out.');
    }
    await LocalStore.settings.clear();
    await _secure.delete(key: 'apiSecret');
    await LocalStore.master.clear();
    await LocalStore.docs.clear();
    profile = {};
    url = apiKey = apiSecret = posProfile = '';
    notifyListeners();
  }

  void setTab(int i) {
    tab = i;
    notifyListeners();
  }

  // ================= helpers =================
  String get company => profile['company'] ?? '';
  String get warehouse => profile['warehouse'] ?? '';
  String get currency => profile['currency'] ?? '';
  int get precision => const {'OMR', 'BHD', 'KWD', 'JOD', 'TND', 'LYD', 'IQD'}.contains(currency) ? 3 : 2;
  String money(num v) => v.toStringAsFixed(precision);
  double round(num v) => (v * pow(10, precision)).round() / pow(10, precision);
  String get today => _day.format(DateTime.now());

  Map<String, dynamic>? customer(String? name) =>
      name == null ? null : customers.cast<Map<String, dynamic>?>().firstWhere((c) => c!['name'] == name, orElse: () => null);
  String customerName(String? name) => customer(name)?['customer_name'] ?? name ?? '';
  Map<String, dynamic>? item(String code) =>
      items.cast<Map<String, dynamic>?>().firstWhere((i) => i!['item_code'] == code, orElse: () => null);
  double priceOf(String code) => prices[code] ?? 0;

  List<Map<String, dynamic>> get localDocs => LocalStore.docs.values.map((e) => LocalStore.map(e)).toList();
  List<Map<String, dynamic>> get pendingDocs => localDocs.where((d) => d['status'] != 'synced').toList();
  int get queueLength => LocalStore.queue.length;

  /// Net tax rate from the POS profile's tax template ("On Net Total" rows).
  double get taxRate => LocalStore.list(profile['taxes'])
      .where((t) => t['charge_type'] == 'On Net Total' && (t['included_in_print_rate'] ?? 0) == 0)
      .fold(0.0, (a, t) => a + ((t['rate'] ?? 0) as num).toDouble());

  // ---------- stock ----------
  double soldToday(String code) => localDocs
      .where((d) => d['kind'] == 'invoice' && d['date'] == today)
      .expand((d) => LocalStore.list(d['lines']))
      .where((l) => l['item_code'] == code)
      .fold(0.0, (a, l) => a + (l['qty'] as num).toDouble());

  /// Bin qty from the server minus anything sold locally that hasn't synced yet.
  double onVan(String code) {
    final unsynced = localDocs
        .where((d) => d['kind'] == 'invoice' && d['status'] != 'synced')
        .expand((d) => LocalStore.list(d['lines']))
        .where((l) => l['item_code'] == code)
        .fold(0.0, (a, l) => a + (l['qty'] as num).toDouble());
    return (binQty[code] ?? 0) - unsynced;
  }

  // ---------- customer balances ----------
  /// Open invoices for a customer: server ones (minus queued payments) + unsynced local ones.
  List<Map<String, dynamic>> openFor(String customer) {
    final rows = <Map<String, dynamic>>[
      ...openInvoices.where((i) => i['customer'] == customer).map((i) => {
            'ref': i['name'],
            'label': i['name'],
            'date': i['posting_date'],
            'due_date': i['due_date'],
            'amount': (i['outstanding_amount'] as num).toDouble(),
          }),
      ...localDocs.where((d) => d['kind'] == 'invoice' && d['customer'] == customer && d['status'] != 'synced').map((d) => {
            'ref': 'local:${d['localId']}',
            'label': 'Unsynced · ${d['date']}',
            'date': d['date'],
            'due_date': d['date'],
            'amount': (d['grand'] as num).toDouble(),
          }),
    ];
    // subtract allocations of payments not yet synced
    for (final p in localDocs.where((d) => d['kind'] == 'payment' && d['status'] != 'synced')) {
      for (final a in LocalStore.list(p['allocations'])) {
        for (final r in rows) {
          if (r['ref'] == a['ref']) r['amount'] = round((r['amount'] as double) - (a['amount'] as num).toDouble());
        }
      }
    }
    rows.removeWhere((r) => (r['amount'] as double) <= 0.0005);
    rows.sort((a, b) => (a['date'] ?? '').toString().compareTo((b['date'] ?? '').toString()));
    return rows;
  }

  double outstanding(String customer) => round(openFor(customer).fold(0.0, (a, r) => a + (r['amount'] as double)));
  double creditLimit(String customer) => ((this.customer(customer)?['credit_limit'] ?? 0) as num).toDouble();

  // ---------- today ----------
  List<Map<String, dynamic>> get todayDocs => localDocs.where((d) => d['date'] == today).toList();
  double get salesToday => round(todayDocs.where((d) => d['kind'] == 'invoice').fold(0.0, (a, d) => a + (d['grand'] as num)));
  double get collectedToday => round(todayDocs.where((d) => d['kind'] == 'payment').fold(0.0, (a, d) => a + (d['amount'] as num)));
  bool visitedToday(String customer) => todayDocs.any((d) => d['customer'] == customer);

  // ================= pictures & POS layout =================
  /// 'grid2' | 'grid3' | 'list', remembered on the phone.
  String get posLayout => LocalStore.settings.get('posLayout', defaultValue: 'grid2') as String;
  set posLayout(String v) {
    LocalStore.settings.put('posLayout', v);
    notifyListeners();
  }

  Map<String, String> get imageHeaders => {'Authorization': 'token $apiKey:$apiSecret'};

  /// Turns an ERPNext file path into a URL the phone can load (private files
  /// go through van_sales.api.file with token auth). '' = no picture.
  String imageUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$url/api/method/van_sales.api.file?url=${Uri.encodeQueryComponent(path)}';
  }

  String groupImage(String? group) =>
      imageUrl(itemGroups.cast<Map<String, dynamic>?>().firstWhere((g) => g!['name'] == group, orElse: () => null)?['image']);

  /// The item's own picture, else its item group's picture.
  ({String url, bool fromGroup}) itemPicture(Map<String, dynamic> item) {
    final own = imageUrl(item['image']);
    if (own.isNotEmpty) return (url: own, fromGroup: false);
    return (url: groupImage(item['item_group']), fromGroup: true);
  }

  // ================= route helpers (friendly UI) =================
  final Set<String> skipped = {};

  /// Next customer on the route not yet visited or skipped today.
  Map<String, dynamic>? get nextStop {
    for (final c in customers) {
      if (!visitedToday(c['name']) && !skipped.contains(c['name'])) return c;
    }
    return null;
  }

  int get visitedCount => customers.where((c) => visitedToday(c['name'])).length;

  void skip(String customer) {
    skipped.add(customer);
    notifyListeners();
  }

  bool hasOverdue(String customer) => openFor(customer).any((r) => (r['due_date'] ?? '').toString().compareTo(today) < 0);

  /// Plain-language credit status for a customer:
  /// kind = good | warn | bad | neutral.
  ({String label, String kind}) customerStatus(String customer) {
    final limit = creditLimit(customer);
    final owed = outstanding(customer);
    if (hasOverdue(customer)) return (label: 'Overdue — collect first', kind: 'warn');
    if (limit > 0 && owed >= limit) return (label: 'Over credit limit', kind: 'bad');
    if (limit > 0) return (label: 'Can buy on credit', kind: 'good');
    return (label: owed > 0 ? 'Owes ${money(owed)}' : 'No balance', kind: 'neutral');
  }

  /// Credit still available, or null when the customer has no limit set.
  double? creditLeft(String customer) {
    final limit = creditLimit(customer);
    return limit > 0 ? round(limit - outstanding(customer)) : null;
  }

  // ================= cart =================
  void selectCustomer(String? name) {
    cartCustomer = name;
    notifyListeners();
  }

  void setQty(String code, double qty) {
    if (qty <= 0) {
      cart.remove(code);
    } else {
      cart[code] = qty;
    }
    notifyListeners();
  }

  void addItem(String code, [double by = 1]) => setQty(code, (cart[code] ?? 0) + by);
  String? itemByBarcode(String code) => barcodes[code] ?? (item(code) != null ? code : null);

  double get cartNet => round(cart.entries.fold(0.0, (a, e) => a + e.value * priceOf(e.key)));
  double get cartTax => round(cartNet * taxRate / 100);
  double get cartGrand => round(cartNet + cartTax);
  double get cartUnits => cart.values.fold(0.0, (a, b) => a + b);

  /// Returns a message if the cart can't be invoiced, else null.
  String? cartProblem({required bool onCredit}) {
    if (shift == null) return 'Open a shift first.';
    if (cartCustomer == null) return 'Choose a customer first.';
    if (cart.isEmpty) return 'Add at least one item.';
    for (final e in cart.entries) {
      if (priceOf(e.key) <= 0) return 'No price for ${item(e.key)?['item_name'] ?? e.key} in ${profile['price_list']}.';
      if (e.value > onVan(e.key)) return 'Only ${onVan(e.key).toStringAsFixed(0)} of ${item(e.key)?['item_name'] ?? e.key} on the van.';
    }
    if (onCredit) {
      final limit = creditLimit(cartCustomer!);
      if (limit > 0 && outstanding(cartCustomer!) + cartGrand > limit) {
        return 'Credit limit ${money(limit)} would be exceeded. Collect payment instead.';
      }
    }
    return null;
  }

  /// Saves the cart as a local Sales Invoice and queues it. Returns its localId.
  Future<String> saveInvoice({required bool onCredit}) async {
    final problem = cartProblem(onCredit: onCredit);
    if (problem != null) throw ErpException(problem);
    final id = _uuid.v4();
    final doc = {
      'kind': 'invoice',
      'localId': id,
      'shift': shift?['name'],
      'on_credit': onCredit,
      'user': user,
      'customer': cartCustomer,
      'date': today,
      'lines': cart.entries
          .map((e) => {
                'item_code': e.key,
                'item_name': item(e.key)?['item_name'] ?? e.key,
                'qty': e.value,
                'rate': priceOf(e.key),
                'amount': round(e.value * priceOf(e.key)),
              })
          .toList(),
      'net': cartNet,
      'tax': cartTax,
      'grand': cartGrand,
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    };
    await _enqueue(id, doc);
    cart.clear();
    notifyListeners();
    sync(); // fire and forget; stays queued if offline
    return id;
  }

  /// Queues a Payment Entry. [allocations]: [{ref, amount}] where ref is a
  /// server invoice name or 'local:<localId>'.
  Future<void> savePayment({
    required String customer,
    required String mode,
    required double amount,
    required List<Map<String, dynamic>> allocations,
    String referenceNo = '',
  }) async {
    if (amount <= 0) throw ErpException('Enter an amount.');
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'payment',
      'localId': id,
      'shift': shift?['name'],
      'customer': customer,
      'date': today,
      'mode': mode,
      'amount': round(amount),
      'reference_no': referenceNo,
      'allocations': allocations,
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    notifyListeners();
    sync();
  }

  /// Queues a Material Request to refill the van warehouse.
  Future<void> requestReload(Map<String, double> lines) async {
    if (lines.isEmpty) throw ErpException('Nothing to request.');
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'reload',
      'localId': id,
      'date': today,
      'lines': lines.entries.map((e) => {'item_code': e.key, 'qty': e.value}).toList(),
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    notifyListeners();
    sync();
  }

  /// Removes a rejected (status 'error') document so the rest of the queue can sync.
  /// Any queued payment allocated to it is removed too.
  Future<void> discard(String localId) async {
    final ids = {localId};
    for (final d in localDocs.where((d) => d['kind'] == 'payment' && d['status'] != 'synced')) {
      if (LocalStore.list(d['allocations']).any((a) => a['ref'] == 'local:$localId')) ids.add(d['localId']);
    }
    for (final key in LocalStore.queue.keys.toList()) {
      if (ids.contains(LocalStore.queue.get(key))) await LocalStore.queue.delete(key);
    }
    for (final id in ids) {
      await LocalStore.docs.delete(id);
    }
    notifyListeners();
  }

  // ================= shift (POS Opening / Closing Entry) =================
  bool get hasShift => shift != null;

  /// Creates the POS Opening Entry for the signed-in user. Needs network.
  Future<void> openShift(Map<String, double> opening) async {
    final res = await client.post('van_sales.api.open_shift', {
      'pos_profile': posProfile,
      'balances': opening.entries.map((e) => {'mode': e.key, 'amount': e.value}).toList(),
    });
    shift = Map<String, dynamic>.from(res as Map);
    await LocalStore.master.put('shift', shift);
    notifyListeners();
  }

  /// Pushes everything still queued, then returns the server's shift totals.
  Future<Map<String, dynamic>> shiftSummary() async {
    if (shift == null) throw ErpException('No open shift.');
    await sync();
    if (queueLength > 0) {
      throw ErpException('$queueLength document(s) still waiting to sync. Connect to the internet or fix them first.');
    }
    final res = await client.call('van_sales.api.shift_summary', {'pos_profile': posProfile, 'opening_entry': shift!['name']});
    return Map<String, dynamic>.from(res as Map);
  }

  /// Creates the POS Closing Entry with the counted amounts. Returns
  /// {closing_entry, status: Submitted|Draft, error}.
  Future<Map<String, dynamic>> closeShift(Map<String, double> counted) async {
    if (queueLength > 0) throw ErpException('Sync all documents before closing the shift.');
    final res = Map<String, dynamic>.from(await client.post('van_sales.api.close_shift', {
      'pos_profile': posProfile,
      'opening_entry': shift!['name'],
      'closing': counted.entries.map((e) => {'mode': e.key, 'amount': e.value}).toList(),
    }) as Map);
    shift = null;
    await LocalStore.master.delete('shift');
    notifyListeners();
    return res;
  }

  /// A saved local document (invoice/payment) by its localId.
  Map<String, dynamic>? localDoc(String localId) {
    final d = LocalStore.docs.get(localId);
    return d == null ? null : LocalStore.map(d);
  }

  /// Most recent invoice saved on this phone, for "Reprint last".
  Map<String, dynamic>? get lastInvoice {
    final inv = localDocs.where((d) => d['kind'] == 'invoice').toList()
      ..sort((a, b) => (b['created'] ?? '').toString().compareTo((a['created'] ?? '').toString()));
    return inv.isEmpty ? null : inv.first;
  }

  Future<void> _enqueue(String id, Map<String, dynamic> doc) async {
    await LocalStore.docs.put(id, doc);
    await LocalStore.queue.add(id);
  }

  // ================= sync =================
  Future<void> sync() async {
    if (syncing || !isConfigured) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      await _pushQueue();
      await _pullMasters();
    } catch (e) {
      syncError = e.toString();
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _pushQueue() async {
    if (LocalStore.queue.isEmpty) return;
    // Send the whole queue in order to the van_sales Frappe app in one call.
    final keys = LocalStore.queue.keys.toList();
    final ids = keys.map((k) => LocalStore.queue.get(k) as String).toList();
    final docs = ids.map((id) => LocalStore.map(LocalStore.docs.get(id))).toList();
    final results = await client.post('van_sales.api.push', {'pos_profile': posProfile, 'docs': docs}) as List;
    String? firstError;
    for (final r in results.cast<Map>()) {
      final id = r['localId'] as String?;
      final i = ids.indexOf(id ?? '');
      if (i < 0) continue;
      final doc = docs[i];
      if (r['status'] == 'synced') {
        doc
          ..['status'] = 'synced'
          ..['name'] = r['name']
          ..remove('error');
        if (r['grand_total'] != null) doc['grand'] = (r['grand_total'] as num).toDouble();
        await LocalStore.docs.put(id, doc);
        await LocalStore.queue.delete(keys[i]);
      } else if (r['status'] == 'error') {
        doc
          ..['status'] = 'error'
          ..['error'] = r['error'];
        await LocalStore.docs.put(id, doc);
        firstError ??= r['error']?.toString();
      }
    }
    if (firstError != null) throw ErpException(firstError);
  }

  Future<void> _pullMasters() async {
    final b = Map<String, dynamic>.from(
      await client.call('van_sales.api.bootstrap', {'pos_profile': posProfile, if (territory.isNotEmpty) 'territory': territory}) as Map,
    );
    double d(dynamic v) => (v as num? ?? 0).toDouble();
    await LocalStore.master.putAll({
      'profile': b['profile'],
      'customers': b['customers'],
      'items': b['items'],
      'item_groups': b['item_groups'] ?? [],
      'prices': (b['prices'] as Map).map((k, v) => MapEntry(k.toString(), d(v))),
      'barcodes': (b['barcodes'] as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
      'bin': (b['bin'] as Map).map((k, v) => MapEntry(k.toString(), d(v))),
      'open_invoices': b['open_invoices'],
      'shift': b['shift'],
      'last_sync': DateTime.now().toIso8601String(),
    });
    _loadMasters();
  }
}
