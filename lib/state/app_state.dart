import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../data/erpnext_client.dart';
import '../data/local_store.dart';
import '../services/tracker.dart';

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
  String userId = ''; // ERPNext user (email) - owner of unsent items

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
  Map<String, dynamic> erpInvoices = {}; // name -> Sales Invoice as ERPNext has it now
  List<Map<String, dynamic>> notices = []; // invoice changes made in ERPNext
  DateTime? lastSync;

  // ---------- ui / sync state ----------
  int tab = 0;
  bool syncing = false;
  String? syncError;

  // ---------- cart ----------
  String? cartCustomer;
  final Map<String, double> cart = {}; // item_code -> qty
  final Map<String, double> cartRates = {}; // item_code -> price typed by the driver

  // ================= lifecycle =================
  // ---------- speed: caches cleared whenever documents or masters change ----------
  List<Map<String, dynamic>>? _docsCache;
  Map<String, double>? _unsyncedQty; // item_code -> qty on unsent invoices
  Map<String, double>? _mostSoldCache;
  Map<String, Map<String, dynamic>>? _itemIndex;
  List<dynamic>? _itemIndexFor;
  bool _cartOnly = false;
  StreamSubscription? _docsWatch;

  void _invalidate() {
    _openForCache.clear();
    _outstandingCache.clear();
    _docsCache = null;
    _unsyncedQty = null;
    _mostSoldCache = null;
  }

  @override
  void notifyListeners() {
    // a tap on + / − only changes the cart: keep the stock and document caches
    if (!_cartOnly) _invalidate();
    _cartOnly = false;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _docsWatch?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    _docsWatch ??= LocalStore.docs.watch().listen((_) => _invalidate());
    final s = LocalStore.settings;
    url = s.get('url', defaultValue: '');
    apiKey = s.get('apiKey', defaultValue: '');
    apiSecret = await _secure.read(key: 'apiSecret') ?? '';
    posProfile = s.get('posProfile', defaultValue: '');
    territory = s.get('territory', defaultValue: '');
    lowStockAt = (s.get('lowStockAt', defaultValue: 10) as num).toDouble();
    user = s.get('user', defaultValue: '');
    userId = s.get('userId', defaultValue: s.get('username', defaultValue: '')) as String;
    _loadMasters();
    notifyListeners();
  }

  // ---------- licence (checked by the van_sales app with the provider's licence server) ----------
  static const appVersion = '1.0.0';
  Map<String, dynamic> license = {};

  /// Random ID for this phone, made once; the licence counts phones by it.
  String get deviceId {
    var id = LocalStore.settings.get('device_id') as String?;
    if (id == null) {
      id = const Uuid().v4();
      LocalStore.settings.put('device_id', id);
    }
    return id;
  }

  /// Sites without the licence update send nothing: treat as fine.
  bool get licenseReadOnly => license['read_only'] == true;
  String get licenseMessage => (license['message'] ?? '').toString();
  bool get licenseWarn => licenseReadOnly || licenseMessage.isNotEmpty;

  Map<String, dynamic> get _deviceParams => {'device_id': deviceId, 'app_version': appVersion};

  void _loadMasters() {
    final m = LocalStore.master;
    license = LocalStore.map(m.get('license'));
    profile = LocalStore.map(m.get('profile'));
    customers = LocalStore.list(m.get('customers'));
    _addLocalCustomers();
    items = LocalStore.list(m.get('items'));
    itemGroups = LocalStore.list(m.get('item_groups'));
    prices = Map<String, double>.from((m.get('prices') ?? {}) as Map);
    barcodes = Map<String, String>.from((m.get('barcodes') ?? {}) as Map);
    binQty = Map<String, double>.from((m.get('bin') ?? {}) as Map);
    openInvoices = LocalStore.list(m.get('open_invoices'));
    // only invoices made in the van are kept (drop ERPNext-made ones cached before)
    erpInvoices = LocalStore.map(m.get('erp_invoices'))..removeWhere((_, v) => ((v as Map)['van_sales_id'] ?? '').toString().isEmpty && (v['amended_from'] ?? '').toString().isEmpty);
    final vanNames = localDocs.where((d) => d['kind'] == 'invoice').expand((d) => [d['name'], d['amended_from_name']]).whereType<Object>().map((e) => e.toString()).toSet();
    notices = LocalStore.list(m.get('erp_notices'))..removeWhere((n) => !vanNames.contains((n['invoice'] ?? '').toString()));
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
      ..user = (res['full_name'] ?? res['user']).toString()
      ..userId = res['user'].toString();
    await _secure.write(key: 'apiSecret', value: apiSecret);
    await LocalStore.settings.putAll({
      'url': this.url,
      'apiKey': apiKey,
      'posProfile': posProfile,
      'territory': this.territory,
      'user': user,
      'username': username.trim(),
      'userId': userId,
    });
    await _restoreParked();
    await _pullMasters();
    notifyListeners();
    if (LocalStore.queue.isNotEmpty) sync();
  }

  String get _owner => '$url|$userId';

  /// Unsent items kept on this phone for OTHER users (sent when they sign in).
  int get parkedForOthers => LocalStore.parked.length;

  /// Signs out. Unsent items are kept on the phone for this user (sent the
  /// next time they sign in here) unless [discard] is true.
  Future<void> signOut({bool discard = false}) async {
    await Tracker.stop();
    try {
      await _flushGps(force: true);
    } catch (_) {}
    if (!discard && LocalStore.queue.isNotEmpty) {
      var order = DateTime.now().microsecondsSinceEpoch;
      for (final key in LocalStore.queue.keys.toList()) {
        final id = LocalStore.queue.get(key) as String;
        final doc = LocalStore.docs.get(id);
        if (doc != null) await LocalStore.parked.put(id, {'owner': _owner, 'order': order++, 'doc': doc});
      }
    }
    await LocalStore.queue.clear();
    await LocalStore.docs.clear();
    await LocalStore.gps.clear();
    await LocalStore.settings.clear();
    await _secure.delete(key: 'apiSecret');
    await LocalStore.master.clear();
    profile = {};
    shift = null;
    cart.clear();
    cartRates.clear();
    cartCustomer = null;
    url = apiKey = apiSecret = posProfile = userId = '';
    notifyListeners();
  }

  /// After sign-in: puts this user's kept items back in the send queue, in order.
  Future<void> _restoreParked() async {
    final mine = LocalStore.parked.toMap().entries.where((e) => LocalStore.map(e.value)['owner'] == _owner).toList()
      ..sort((a, b) => (LocalStore.map(a.value)['order'] as int).compareTo(LocalStore.map(b.value)['order'] as int));
    for (final e in mine) {
      final id = e.key.toString();
      await LocalStore.docs.put(id, LocalStore.map(e.value)['doc']);
      await LocalStore.queue.add(id);
      await LocalStore.parked.delete(e.key);
    }
  }

  /// Deletes items kept for other users (after confirmation in the UI).
  Future<void> clearParked() async {
    await LocalStore.parked.clear();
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

  Map<String, Map<String, dynamic>>? _customerIndex;
  List<dynamic>? _customerIndexFor;
  Map<String, dynamic>? customer(String? name) {
    if (name == null) return null;
    if (!identical(_customerIndexFor, customers) || _customerIndex!.length != customers.length) {
      _customerIndex = {for (final c in customers) c['name'].toString(): c};
      _customerIndexFor = customers;
    }
    return _customerIndex![name];
  }
  String customerName(String? name) =>
      customer(name)?['customer_name'] ?? (name != null && name == walkinCustomer && '${profile['walkin_customer_name'] ?? ''}'.isNotEmpty ? profile['walkin_customer_name'] : name) ?? '';
  Map<String, dynamic>? item(String code) {
    if (!identical(_itemIndexFor, items) || _itemIndex!.length != items.length) {
      _itemIndex = {for (final i in items) i['item_code'].toString(): i};
      _itemIndexFor = items;
    }
    return _itemIndex![code];
  }
  double priceOf(String code) => prices[code] ?? 0;

  List<Map<String, dynamic>> get localDocs => List.of(_docsCache ??= LocalStore.docs.values.map((e) => LocalStore.map(e)).toList());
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
    final unsynced = _unsyncedQty ??= () {
      final m = <String, double>{};
      for (final d in localDocs.where((d) => d['kind'] == 'invoice' && d['status'] != 'synced')) {
        for (final l in LocalStore.list(d['lines'])) {
          final c = l['item_code'].toString();
          m[c] = (m[c] ?? 0) + (l['qty'] as num).toDouble();
        }
      }
      // m holds qty going OUT of the van that ERPNext doesn't know yet
      for (final d in localDocs.where((d) => const {'return', 'damage', 'stock_count'}.contains(d['kind']) && d['status'] != 'synced')) {
        for (final l in LocalStore.list(d['lines'])) {
          final c = l['item_code'].toString();
          final q = switch (d['kind']) {
            'return' => l['condition'] == 'damaged' ? 0.0 : -(l['qty'] as num).toDouble(), // good returns come back in
            'damage' => (l['qty'] as num).toDouble(),
            _ => d['mode'] == 'Adjust stock' ? ((l['system'] as num) - (l['counted'] as num)).toDouble() : 0.0,
          };
          m[c] = (m[c] ?? 0) + q;
        }
      }
      return m;
    }();
    return (binQty[code] ?? 0) - (unsynced[code] ?? 0);
  }

  // ---------- customer balances ----------
  /// Open invoices for a customer: server ones (minus queued payments) + unsynced local ones.
  final Map<String, List<Map<String, dynamic>>> _openForCache = {};
  final Map<String, double> _outstandingCache = {};

  /// Cached: called for every customer on Home, route and balances screens.
  List<Map<String, dynamic>> openFor(String customer) => List.of(_openForCache[customer] ??= _openFor(customer));

  List<Map<String, dynamic>> _openFor(String customer) {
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
    // unsynced returns to credit: off the invoice returned against, else oldest first
    rows.sort((a, b) => (a['date'] ?? '').toString().compareTo((b['date'] ?? '').toString()));
    for (final r in localDocs.where((d) => d['kind'] == 'return' && d['customer'] == customer && d['status'] != 'synced' && d['refund'] == 'credit')) {
      var left = (r['grand'] as num).toDouble().abs();
      for (final row in [...rows.where((x) => x['ref'] == r['against']), ...rows.where((x) => x['ref'] != r['against'])]) {
        if (left <= 0.0005) break;
        final take = min(left, row['amount'] as double);
        row['amount'] = round((row['amount'] as double) - take);
        left -= take;
      }
    }
    rows.removeWhere((r) => (r['amount'] as double) <= 0.0005);
    return rows;
  }

  double outstanding(String customer) =>
      _outstandingCache[customer] ??= round(openFor(customer).fold(0.0, (a, r) => a + (r['amount'] as double)));
  double creditLimit(String customer) => ((this.customer(customer)?['credit_limit'] ?? 0) as num).toDouble();

  // ---------- today ----------
  List<Map<String, dynamic>> get todayDocs => localDocs.where((d) => d['date'] == today).toList();
  double get salesToday => round(todayDocs.where((d) => d['kind'] == 'invoice' && isSale(d)).fold(0.0, (a, d) => a + (d['grand'] as num)));
  /// Cancelled or deleted in ERPNext: left out of reports, dashboard and shift totals.
  static bool isVoid(Map<String, dynamic> d) => d['erp_status'] == 'Cancelled' || d['erp_status'] == 'Deleted';

  /// Counts as a sale in today's totals / reports: not cancelled and not a draft.
  static bool isSale(Map<String, dynamic> d) => !isVoid(d) && d['draft'] != true;

  double get collectedToday => round(todayDocs.where((d) => d['kind'] == 'payment' && !isVoid(d)).fold(0.0, (a, d) => a + (d['amount'] as num)));
  bool visitedToday(String customer) => todayDocs.any((d) => d['customer'] == customer);

  // ================= pictures & POS layout =================
  /// 'grid2' | 'grid3' | 'list', remembered on the phone.
  String get posLayout => LocalStore.settings.get('posLayout', defaultValue: 'list') as String;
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
      cartRates.remove(code);
    } else {
      cart[code] = qty;
    }
    _cartOnly = true;
    notifyListeners();
  }

  /// Price for this sale: the typed price, else the price list.
  double rateOf(String code) => cartRates[code] ?? priceOf(code);
  bool get canChangeRate => (profile['allow_rate_change'] ?? 0) == 1;
  bool rateChanged(String code) => cartRates.containsKey(code);

  /// Typed price; null or the list price puts it back to the price list.
  void setRate(String code, double? rate) {
    if (rate == null || (rate - priceOf(code)).abs() < 0.0005) {
      cartRates.remove(code);
    } else {
      cartRates[code] = round(rate);
    }
    notifyListeners();
  }

  void clearCart() {
    cart.clear();
    cartRates.clear();
    editingDraftId = null;
    cartVehicleNo = '';
    cartVehicleType = '';
    cartWasher = '';
    notifyListeners();
  }

  // ================= car wash mode (POS Profile "Van App Mode") =================
  bool get isCarWash => profile['business_mode'] == 'Car wash';
  String get walkinCustomer => (profile['walkin_customer'] ?? '').toString();
  List<String> get vehicleTypes => [for (final t in (profile['vehicle_types'] as List? ?? [])) t.toString()];
  List<String> get washers => [for (final t in (profile['washers'] as List? ?? [])) t.toString()];
  String cartVehicleNo = '', cartVehicleType = '', cartWasher = '';

  void setVehicle({String? no, String? type, String? washer}) {
    if (no != null) cartVehicleNo = no.toUpperCase().replaceAll(RegExp(r'\s+'), ' ').trimLeft();
    if (type != null) cartVehicleType = type;
    if (washer != null) cartWasher = washer;
    notifyListeners();
  }

  /// Last washes of a plate: ERPNext when online, this phone otherwise.
  Future<List<Map<String, dynamic>>> vehicleHistory(String plate) async {
    final q = plate.trim().toUpperCase();
    if (q.length < 2) return [];
    try {
      final r = await client.call('van_sales.api.vehicle_history', {'pos_profile': posProfile, 'vehicle_no': q});
      return [for (final x in (r as List)) Map<String, dynamic>.from(x as Map)];
    } catch (_) {
      return [
        for (final d in localDocs.where((d) => d['kind'] == 'invoice' && '${d['vehicle_no'] ?? ''}'.contains(q)).toList()
          ..sort((a, b) => '${b['created']}'.compareTo('${a['created']}')))
          {
            'name': d['name'] ?? 'Not synced yet',
            'customer': d['customer'],
            'customer_name': customerName(d['customer']),
            'posting_date': d['date'],
            'grand_total': d['grand'],
            'van_vehicle_no': d['vehicle_no'],
            'van_vehicle_type': d['vehicle_type'],
            'van_washer': d['washer'],
            'items': [for (final l in LocalStore.list(d['lines'])) '${l['item_name']} × ${l['qty']}'],
          }
      ].take(10).toList();
    }
  }

  /// Draft invoice being edited in the sale screens (its localId), or null.
  String? editingDraftId;

  /// Loads a draft invoice into the cart so it can be changed and saved again.
  void editDraft(Map<String, dynamic> d) {
    cart.clear();
    cartRates.clear();
    for (final l in LocalStore.list(d['lines'])) {
      final code = l['item_code'].toString();
      cart[code] = (cart[code] ?? 0) + (l['qty'] as num).toDouble();
      final rate = (l['rate'] as num).toDouble();
      if ((rate - priceOf(code)).abs() >= 0.0005) cartRates[code] = rate;
    }
    cartCustomer = d['customer']?.toString();
    editingDraftId = d['localId'].toString();
    notifyListeners();
  }

  void addItem(String code, [double by = 1]) => setQty(code, (cart[code] ?? 0) + by);
  String? itemByBarcode(String code) => barcodes[code] ?? (item(code) != null ? code : null);

  double get cartNet => round(cart.entries.fold(0.0, (a, e) => a + e.value * rateOf(e.key)));
  double get cartTax => round(cartNet * taxRate / 100);
  double get cartGrand => round(cartNet + cartTax);
  double get cartUnits => cart.values.fold(0.0, (a, b) => a + b);

  /// Returns a message if the cart can't be invoiced, else null.
  String? cartProblem({required bool onCredit}) {
    if (shift == null) return 'Open a shift first.';
    if (cartCustomer == null) return 'Choose a customer first.';
    if (cart.isEmpty) return 'Add at least one item.';
    if (isCarWash && cartVehicleNo.trim().length < 2) return 'Enter the vehicle plate number.';
    for (final e in cart.entries) {
      if (rateOf(e.key) <= 0) return 'No price for ${item(e.key)?['item_name'] ?? e.key} in ${profile['price_list']}.';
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
  /// [draft]: saved in ERPNext as a Draft (not submitted): no stock or
  /// accounting until someone submits it there; no payment is taken.
  Future<String> saveInvoice({required bool onCredit, bool draft = false}) async {
    final problem = cartProblem(onCredit: onCredit && !draft);
    if (problem != null) throw ErpException(problem);
    if (editingDraftId != null) return _saveEditedDraft(onCredit: onCredit, draft: draft);
    final id = _uuid.v4();
    final doc = {
      'kind': 'invoice',
      'localId': id,
      'shift': shift?['name'],
      'on_credit': onCredit,
      'draft': draft,
      'user': user,
      'customer': cartCustomer,
      'date': today,
      if (cartVehicleNo.trim().isNotEmpty) 'vehicle_no': cartVehicleNo.trim(),
      if (cartVehicleType.isNotEmpty) 'vehicle_type': cartVehicleType,
      if (cartWasher.isNotEmpty) 'washer': cartWasher,
      'lines': cart.entries
          .map((e) => {
                'item_code': e.key,
                'item_name': item(e.key)?['item_name'] ?? e.key,
                'qty': e.value,
                'rate': rateOf(e.key),
                'price_list_rate': priceOf(e.key),
                'amount': round(e.value * rateOf(e.key)),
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
    cartRates.clear();
    notifyListeners();
    sync(); // fire and forget; stays queued if offline
    recordVisit(customer: doc['customer'] as String, outcome: 'Sale', amount: cartGrandOf(doc), refKind: 'invoice', ref: 'local:$id');
    return id;
  }

  /// Queues a Payment Entry. [allocations]: [{ref, amount}] where ref is a
  /// server invoice name or 'local:<localId>'.
  Future<Map<String, dynamic>> savePayment({
    required String customer,
    required String mode,
    required double amount,
    required List<Map<String, dynamic>> allocations,
    String referenceNo = '',
    bool visit = true, // false when the payment is part of a sale (the sale is the visit)
  }) async {
    if (amount <= 0) throw ErpException('Enter an amount.');
    final id = _uuid.v4();
    final doc = <String, dynamic>{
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
    };
    final before = outstanding(customer);
    await _enqueue(id, doc);
    notifyListeners();
    sync();
    if (visit) recordVisit(customer: customer, outcome: 'Payment', amount: round(amount), refKind: 'payment', ref: 'local:$id');
    return {...doc, 'balance_before': before, 'user': user};
  }

  double cartGrandOf(Map<String, dynamic> doc) => (doc['grand'] as num).toDouble();

  // ================= visits & GPS =================
  /// Records a customer visit with where it happened (sale, payment or no-sale).
  /// Location lookup never blocks the sale; without GPS the visit is saved anyway.
  Future<void> recordVisit({
    required String customer,
    required String outcome, // Sale | Payment | No sale
    double amount = 0,
    String? reason,
    String? refKind,
    String? ref,
  }) async {
    final pos = await Tracker.here();
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'visit',
      'localId': id,
      'shift': shift?['name'],
      'customer': customer,
      'date': today,
      'outcome': outcome,
      'reason': reason,
      'amount': amount,
      'ref_kind': refKind,
      'ref': ref,
      'visited_at': DateTime.now().toIso8601String(),
      'lat': pos?.latitude,
      'lng': pos?.longitude,
      'acc': pos?.accuracy,
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    notifyListeners();
  }

  /// "No sale" at a shop: saves the visit with the reason and moves on.
  Future<void> noSale(String customer, String reason) async {
    await recordVisit(customer: customer, outcome: 'No sale', reason: reason);
    skip(customer);
    sync();
  }

  void addGpsPoint(double lat, double lng, double acc, double spd) {
    LocalStore.gps.add({
      't': DateTime.now().toIso8601String(),
      'lat': lat,
      'lng': lng,
      'acc': acc,
      'spd': spd,
      'shift': shift?['name'],
      'sent': false,
    });
    notifyListeners();
  }

  /// Today's route points, oldest first.
  List<Map<String, dynamic>> get todayPoints =>
      LocalStore.gps.values.map((e) => LocalStore.map(e)).where((p) => (p['t'] ?? '').toString().startsWith(today)).toList();

  /// Today's visits (sale / payment / no-sale), oldest first.
  List<Map<String, dynamic>> get todayVisits =>
      localDocs.where((d) => d['kind'] == 'visit' && d['date'] == today).toList()
        ..sort((a, b) => (a['visited_at'] ?? '').toString().compareTo((b['visited_at'] ?? '').toString()));

  /// Moves unsent route points into one queued 'gps' batch, and forgets
  /// points older than 3 days.
  Future<void> _flushGps({bool force = false}) async {
    final box = LocalStore.gps;
    final unsent = <dynamic, Map<String, dynamic>>{};
    final cutoff = DateTime.now().subtract(const Duration(days: 3)).toIso8601String();
    for (final k in box.keys.toList()) {
      final p = LocalStore.map(box.get(k));
      if ((p['t'] ?? '').toString().compareTo(cutoff) < 0) {
        await box.delete(k);
      } else if (p['sent'] != true) {
        unsent[k] = p;
      }
    }
    if (unsent.isEmpty) return;
    // send in batches (~every 15 min / 10 points) instead of one tiny upload per point
    final oldest = unsent.values.map((p) => p['t'].toString()).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final oldEnough = DateTime.now().difference(DateTime.parse(oldest)).inMinutes >= 15;
    if (!force && unsent.length < 10 && !oldEnough) return;
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'gps',
      'localId': id,
      'shift': unsent.values.first['shift'] ?? shift?['name'],
      'date': today,
      'points': unsent.values.map((p) => {'t': p['t'], 'lat': p['lat'], 'lng': p['lng'], 'acc': p['acc'], 'spd': p['spd']}).toList(),
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    for (final e in unsent.entries) {
      await box.put(e.key, {...e.value, 'sent': true});
    }
  }

  // ================= driver reports =================
  /// Qty sold per item on this phone's invoices in the last [days] days,
  /// best sellers first (for "Most sold" on the Items step).
  /// Whole company's best sellers (last 30 days) from ERPNext; falls back to
  /// this phone's own sales when the site hasn't sent them yet.
  Map<String, double> mostSold({int days = 30, int limit = 30}) => _mostSoldCache ??= () {
        final server = LocalStore.list(LocalStore.master.get('most_sold'));
        if (server.isNotEmpty) {
          return {for (final r in server) r['item_code'].toString(): ((r['qty'] ?? 0) as num).toDouble()};
        }
        return _mostSold(days, limit);
      }();

  Map<String, double> _mostSold(int days, int limit) {
    final from = _day.format(DateTime.now().subtract(Duration(days: days)));
    final totals = <String, double>{};
    for (final d in localDocs) {
      if (d['kind'] != 'invoice' || isVoid(d) || d['is_return'] == true) continue;
      if ((d['date'] ?? '').toString().compareTo(from) < 0) continue;
      for (final l in LocalStore.list(d['lines'])) {
        final code = l['item_code'].toString();
        totals[code] = (totals[code] ?? 0) + (l['qty'] as num).toDouble();
      }
    }
    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted.take(limit)) e.key: e.value};
  }

  /// Rows behind a number on My reports. kind: sold | collected | credit |
  /// visits | no_sale | item. Offline: worked out from this phone's documents.
  Future<Map<String, dynamic>> reportDetails(String period, String kind, {String? itemCode}) async {
    try {
      final r = await client.call('van_sales.api.my_report_details',
          {'pos_profile': posProfile, 'period': period, 'kind': kind, if (itemCode != null) 'item_code': itemCode});
      return {...Map<String, dynamic>.from(r as Map), 'online': true};
    } catch (_) {
      return {'rows': _localDetails(period, kind, itemCode), 'online': false};
    }
  }

  /// Full document for a report row: from the phone when it was made here,
  /// otherwise fetched from ERPNext. Null when it can't be found / no signal.
  Future<Map<String, dynamic>?> docForRow(Map<String, dynamic> row) async {
    final ids = [row['localId'], row['van_sales_id']].whereType<Object>().map((e) => e.toString()).where((e) => e.isNotEmpty);
    for (final id in ids) {
      final d = localDoc(id);
      if (d != null) return d;
    }
    final ref = (row['ref'] ?? '').toString();
    if (ref.isEmpty || ref == 'Not synced yet') return null;
    final mine = localDocs.where((d) => d['name'] == ref).firstOrNull;
    if (mine != null) return mine;
    if (row['doctype'] == 'Payment Entry') {
      final pe = await client.getDoc('Payment Entry', ref);
      return {
        'kind': 'payment',
        'source': 'erpnext',
        'localId': pe['name'],
        'name': pe['name'],
        'customer': pe['party'],
        'date': pe['posting_date'],
        'created': '${pe['posting_date']}T${(pe['creation'] ?? '').toString().length >= 19 ? pe['creation'].toString().substring(11, 19) : '00:00:00'}',
        'amount': (pe['paid_amount'] as num).toDouble(),
        'mode': pe['mode_of_payment'],
        'reference_no': pe['reference_no'] ?? '',
        'allocations': [
          for (final r in (pe['references'] as List? ?? []))
            {'ref': r['reference_name'], 'label': r['reference_name'], 'amount': ((r['allocated_amount'] ?? 0) as num).toDouble()}
        ],
        'status': 'synced',
        'erp_status': pe['docstatus'] == 2 ? 'Cancelled' : null,
        'user': pe['owner'],
      };
    }
    return erpToDoc(await client.getDoc('Sales Invoice', ref));
  }

  List<Map<String, dynamic>> _localDetails(String period, String kind, String? itemCode) {
    final now = DateTime.now();
    final from = period == 'week'
        ? now.subtract(const Duration(days: 6))
        : period == 'month'
            ? DateTime(now.year, now.month, 1)
            : now;
    final start = _day.format(from);
    bool inRange(Map<String, dynamic> d) => (d['date'] ?? '').toString().compareTo(start) >= 0 && (d['date'] ?? '').toString().compareTo(today) <= 0;
    String time(Map<String, dynamic> d) => (d['created'] ?? d['visited_at'] ?? '').toString().length >= 16 ? (d['created'] ?? d['visited_at']).toString().substring(11, 16) : '';
    final docs = localDocs.where(inRange).toList()..sort((a, b) => (b['created'] ?? b['visited_at'] ?? '').toString().compareTo((a['created'] ?? a['visited_at'] ?? '').toString()));
    final invoices = docs.where((d) => d['kind'] == 'invoice' && isSale(d) && d['is_return'] != true);
    switch (kind) {
      case 'sold':
      case 'credit':
        return invoices
            .where((d) => kind == 'sold' || d['on_credit'] == true)
            .map((d) => {
                  'title': customerName(d['customer']),
                  'ref': d['name'] ?? 'Not synced yet',
                  'localId': d['localId'],
                  'doctype': 'Sales Invoice',
                  'date': d['date'],
                  'time': time(d),
                  'amount': (d['grand'] as num).toDouble(),
                  'status': d['on_credit'] == true ? 'Credit' : 'Paid',
                })
            .toList();
      case 'collected':
        return docs
            .where((d) => d['kind'] == 'payment' && !isVoid(d))
            .map((d) => {
                  'title': customerName(d['customer']),
                  'ref': d['name'] ?? 'Not synced yet',
                  'localId': d['localId'],
                  'doctype': 'Payment Entry',
                  'date': d['date'],
                  'time': time(d),
                  'amount': (d['amount'] as num).toDouble(),
                  'mode': d['mode'],
                  'reference_no': d['reference_no'],
                })
            .toList();
      case 'visits':
      case 'no_sale':
        return docs
            .where((d) => d['kind'] == 'visit' && (kind == 'visits' || d['outcome'] == 'No sale'))
            .map((d) => {
                  'title': customerName(d['customer']),
                  'date': d['date'],
                  'time': time(d),
                  'amount': ((d['amount'] ?? 0) as num).toDouble(),
                  'outcome': d['outcome'],
                  'reason': d['reason'],
                })
            .toList();
      case 'item':
        return [
          for (final d in invoices)
            for (final l in LocalStore.list(d['lines']).where((l) => l['item_code'] == itemCode))
              {
                'title': customerName(d['customer']),
                'ref': d['name'] ?? 'Not synced yet',
                'localId': d['localId'],
                'doctype': 'Sales Invoice',
                'date': d['date'],
                'qty': (l['qty'] as num).toDouble(),
                'rate': (l['rate'] as num).toDouble(),
                'amount': (l['amount'] as num).toDouble(),
              }
        ];
    }
    return [];
  }

  /// From ERPNext (today / week / month). Offline: today's numbers from the phone.
  Future<Map<String, dynamic>> myReport(String period) async {
    try {
      final r = await client.call('van_sales.api.my_report', {'pos_profile': posProfile, 'period': period});
      return {...Map<String, dynamic>.from(r as Map), 'online': true};
    } catch (e) {
      if (period != 'today') rethrow;
      return localTodayReport();
    }
  }

  // ================= date-range reports (daily sales / stock sales / collection) =================
  static String ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// kind: sales | stock | collection. From ERPNext; offline, sales and
  /// collection are worked out from this phone (stock needs signal).
  Future<Map<String, dynamic>> rangeReport(String kind, DateTime from, DateTime to) async {
    final method = switch (kind) {
      'sales' => 'van_sales.api.daily_sales_report',
      'stock' => 'van_sales.api.stock_sales_report',
      _ => 'van_sales.api.collection_report',
    };
    try {
      final r = await client.call(method, {'pos_profile': posProfile, 'from_date': ymd(from), 'to_date': ymd(to)});
      return {...Map<String, dynamic>.from(r as Map), 'online': true};
    } catch (e) {
      if (kind == 'stock') rethrow;
      return _localRangeReport(kind, ymd(from), ymd(to));
    }
  }

  Map<String, dynamic> _localRangeReport(String kind, String from, String to) {
    bool inRange(Map<String, dynamic> d) {
      final dt = (d['date'] ?? '').toString();
      return dt.compareTo(from) >= 0 && dt.compareTo(to) <= 0;
    }

    if (kind == 'sales') {
      final inv = localDocs.where((d) => d['kind'] == 'invoice' && isSale(d) && inRange(d)).toList()
        ..sort((a, b) => '${a['created']}'.compareTo('${b['created']}'));
      final days = <String, Map<String, dynamic>>{};
      final rows = <Map<String, dynamic>>[];
      for (final d in inv) {
        final grand = (d['grand'] as num).toDouble();
        final credit = d['on_credit'] == true ? grand : 0.0;
        final qty = LocalStore.list(d['lines']).fold(0.0, (a, l) => a + (l['qty'] as num).toDouble());
        final day = days.putIfAbsent(d['date'], () => {'date': d['date'], 'invoices': 0, 'net': 0.0, 'tax': 0.0, 'grand': 0.0, 'credit': 0.0, 'paid': 0.0, 'qty': 0.0});
        day['invoices'] = (day['invoices'] as int) + 1;
        for (final (k, v) in [('net', (d['net'] as num? ?? 0).toDouble()), ('tax', (d['tax'] as num? ?? 0).toDouble()), ('grand', grand), ('credit', credit), ('paid', grand - credit), ('qty', qty)]) {
          day[k] = (day[k] as double) + v;
        }
        rows.add({
          'title': customerName(d['customer']),
          'ref': d['name'] ?? 'Not synced yet',
          'localId': d['localId'],
          'date': d['date'],
          'time': '${d['created'] ?? ''}'.length >= 16 ? '${d['created']}'.substring(11, 16) : '',
          'net': d['net'],
          'tax': d['tax'],
          'amount': grand,
          'outstanding': credit,
          'doctype': 'Sales Invoice',
        });
      }
      final list = days.values.toList()..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
      final tot = {for (final k in ['invoices', 'net', 'tax', 'grand', 'credit', 'paid', 'qty']) k: list.fold<num>(0, (a, d) => a + (d[k] as num))};
      return {'from': from, 'to': to, 'days': list, 'rows': rows, 'totals': tot, 'online': false};
    }
    final pays = localDocs.where((d) => d['kind'] == 'payment' && !isVoid(d) && inRange(d)).toList()
      ..sort((a, b) => '${a['created']}'.compareTo('${b['created']}'));
    final modes = <String, double>{};
    final days = <String, Map<String, dynamic>>{};
    final rows = <Map<String, dynamic>>[];
    for (final d in pays) {
      final amt = (d['amount'] as num).toDouble();
      modes[d['mode']] = (modes[d['mode']] ?? 0) + amt;
      final day = days.putIfAbsent(d['date'], () => {'date': d['date'], 'count': 0, 'amount': 0.0});
      day['count'] = (day['count'] as int) + 1;
      day['amount'] = (day['amount'] as double) + amt;
      rows.add({
        'title': customerName(d['customer']),
        'ref': d['name'] ?? 'Not synced yet',
        'localId': d['localId'],
        'date': d['date'],
        'time': '${d['created'] ?? ''}'.length >= 16 ? '${d['created']}'.substring(11, 16) : '',
        'amount': amt,
        'mode': d['mode'],
        'reference_no': d['reference_no'],
        'doctype': 'Payment Entry',
      });
    }
    final m = modes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {
      'from': from,
      'to': to,
      'rows': rows,
      'modes': [for (final e in m) {'mode': e.key, 'amount': e.value}],
      'days': days.values.toList()..sort((a, b) => '${a['date']}'.compareTo('${b['date']}')),
      'totals': {'count': rows.length, 'amount': modes.values.fold(0.0, (a, b) => a + b)},
      'online': false,
    };
  }

  Map<String, dynamic> localTodayReport() {
    final inv = todayDocs.where((d) => d['kind'] == 'invoice' && isSale(d)).toList();
    final items = <String, Map<String, dynamic>>{};
    for (final d in inv) {
      for (final l in LocalStore.list(d['lines'])) {
        final it = items.putIfAbsent(l['item_code'], () => {'item_code': l['item_code'], 'item_name': l['item_name'], 'qty': 0.0, 'amount': 0.0});
        it['qty'] = (it['qty'] as double) + (l['qty'] as num).toDouble();
        it['amount'] = (it['amount'] as double) + (l['amount'] as num).toDouble();
      }
    }
    final best = items.values.toList()..sort((a, b) => (b['amount'] as double).compareTo(a['amount'] as double));
    final shops = {...inv.map((d) => d['customer']), ...todayVisits.map((v) => v['customer'])};
    return {
      'period': 'today',
      'sold': salesToday,
      'sold_change': null,
      'collected': collectedToday,
      'credit_given': round(inv.where((d) => d['on_credit'] == true).fold(0.0, (a, d) => a + (d['grand'] as num))),
      'invoices': inv.length,
      'on_account': inv.where((d) => d['on_credit'] == true).length,
      'shops_visited': shops.length,
      'no_sale_visits': todayVisits.where((v) => v['outcome'] == 'No sale').length,
      'by_day': [
        {'date': today, 'amount': salesToday}
      ],
      'best_sellers': best.take(5).toList(),
      'online': false,
    };
  }

  /// What customers owe, split by how late (for "Who owes me").
  ({double total, double notDue, double late, double veryLate, List<Map<String, dynamic>> rows}) balances() {
    final now = DateTime.now();
    double notDue = 0, late = 0, veryLate = 0;
    final rows = <Map<String, dynamic>>[];
    for (final c in customers) {
      final open = openFor(c['name']);
      if (open.isEmpty) continue;
      var maxLate = 0;
      for (final r in open) {
        final due = DateTime.tryParse((r['due_date'] ?? '').toString());
        final days = due == null ? 0 : now.difference(due).inDays;
        final amt = r['amount'] as double;
        if (days <= 0) {
          notDue += amt;
        } else if (days <= 30) {
          late += amt;
        } else {
          veryLate += amt;
        }
        if (days > maxLate) maxLate = days;
      }
      rows.add({'customer': c['name'], 'amount': outstanding(c['name']), 'days_late': maxLate, 'invoices': open.length});
    }
    rows.sort((a, b) => (b['days_late'] as int).compareTo(a['days_late'] as int));
    return (total: round(notDue + late + veryLate), notDue: round(notDue), late: round(late), veryLate: round(veryLate), rows: rows);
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

  // ================= UAE e-invoicing (einvoice_erpgulf / ASP) =================
  /// Off | Auto on sync | Manual from app (POS Profile "Van E-Invoice").
  String get einvoiceMode => (profile['einvoice_mode'] ?? 'Off').toString();
  bool get einvoiceOn => einvoiceMode != 'Off';
  static const _einvKeys = ['einv_status', 'einv_sent', 'einv_reporting', 'einv_document_id'];

  void _applyEinv(Map<String, dynamic> d, Map<String, dynamic> from) {
    for (final k in _einvKeys) {
      if (from.containsKey(k)) d[k] = from[k];
    }
  }

  /// Van invoices and returns that are (or should be) e-invoices: in ERPNext, submitted, not cancelled.
  List<Map<String, dynamic>> get einvoiceDocs => localDocs
      .where((d) => (d['kind'] == 'invoice' || d['kind'] == 'return') && d['status'] == 'synced' && d['draft'] != true && !isVoid(d) && (d['name'] ?? '').toString().isNotEmpty)
      .toList()
    ..sort((a, b) => '${b['created']}'.compareTo('${a['created']}'));

  /// Not sent | Sent | Reported | Rejected | Failed, with a chip colour.
  ({String label, String kind}) einvoiceStatus(Map<String, dynamic> d) {
    if (d['status'] != 'synced' || (d['name'] ?? '').toString().isEmpty) return (label: 'E-invoice after sync', kind: 'neutral');
    final st = (d['einv_status'] ?? (einvoiceMode == 'Auto on sync' ? 'Queued' : 'Not sent')).toString();
    return switch (st) {
      'Reported' => (label: 'E-invoice reported', kind: 'good'),
      'Sent' => (label: 'E-invoice sent', kind: 'warn'),
      'Queued' => (label: 'E-invoice queued', kind: 'neutral'),
      'Rejected' => (label: 'E-invoice rejected', kind: 'bad'),
      'Failed' => (label: 'E-invoice failed', kind: 'bad'),
      _ => (label: 'E-invoice not sent', kind: 'warn'),
    };
  }

  bool einvoiceCanSend(Map<String, dynamic> d) =>
      einvoiceOn && d['status'] == 'synced' && (d['name'] ?? '').toString().isNotEmpty && d['draft'] != true && !isVoid(d) && !const {'Sent', 'Reported'}.contains(d['einv_status']);

  Future<void> _saveEinv(String name, Map<String, dynamic> r) async {
    final d = _localByName(name);
    if (d == null) return;
    _applyEinv(d, r);
    await LocalStore.docs.put(d['localId'], d);
  }

  /// Sends one invoice / return to the ASP now. Returns a line for the driver.
  Future<String> sendEinvoice(Map<String, dynamic> d) async {
    if (!einvoiceCanSend(d)) throw ErpException('This invoice can\'t be sent as an e-invoice now.');
    final r = Map<String, dynamic>.from(await client.post('van_sales.einvoice.send', {'pos_profile': posProfile, 'invoice': d['name']}) as Map);
    await _saveEinv(d['name'], r);
    notifyListeners();
    final st = einvoiceStatus({...d, ...r});
    final msg = (r['message'] ?? '').toString().trim();
    return msg.isEmpty ? st.label : '${st.label} · $msg';
  }

  /// Sends every unsent / failed e-invoice. Returns (sent, failed).
  Future<(int, int)> sendAllEinvoices() async {
    var ok = 0, bad = 0;
    for (final d in einvoiceDocs.where(einvoiceCanSend).toList()) {
      try {
        await sendEinvoice(d);
        final now = _localByName(d['name']);
        if (now?['einv_status'] == 'Sent' || now?['einv_status'] == 'Reported') {
          ok++;
        } else {
          bad++;
        }
      } catch (_) {
        bad++;
      }
    }
    return (ok, bad);
  }

  /// Asks ERPNext (and the ASP for ones not final) for the latest status.
  Future<void> refreshEinvoices([List<Map<String, dynamic>>? docs]) async {
    final names = (docs ?? einvoiceDocs.where((d) => !const {'Reported', 'Rejected'}.contains(d['einv_status'])).take(50).toList())
        .map((d) => d['name'].toString())
        .toList();
    if (names.isEmpty) return;
    final res = await client.call('van_sales.einvoice.status', {'pos_profile': posProfile, 'invoices': jsonEncode(names), 'refresh': '1'});
    for (final r in (res as List? ?? []).cast<Map>()) {
      await _saveEinv(r['name'].toString(), Map<String, dynamic>.from(r));
    }
    notifyListeners();
  }

  // ================= sales return / damaged stock / stock count =================
  String get damagedWarehouse => (profile['damaged_warehouse'] ?? '').toString();
  String get stockCountMode => (profile['stock_count_mode'] ?? 'Supervisor review').toString();

  /// The customer's van invoices on this phone that can still be returned
  /// against (synced, submitted, not cancelled, last 60 days), newest first.
  List<Map<String, dynamic>> returnableInvoices(String customer) {
    final cutoff = _day.format(DateTime.now().subtract(const Duration(days: 60)));
    return localDocs
        .where((d) => d['kind'] == 'invoice' && d['customer'] == customer && isSale(d) && d['is_return'] != true && '${d['date']}'.compareTo(cutoff) >= 0)
        .toList()
      ..sort((a, b) => '${b['created']}'.compareTo('${a['created']}'));
  }

  /// Qty already returned on this phone against an invoice (ref = name or local:id), per item.
  Map<String, double> returnedAgainst(String ref) {
    final m = <String, double>{};
    for (final r in localDocs.where((d) => d['kind'] == 'return' && d['against'] == ref && !isVoid(d))) {
      for (final l in LocalStore.list(r['lines'])) {
        m[l['item_code']] = (m[l['item_code']] ?? 0) + (l['qty'] as num).toDouble();
      }
    }
    return m;
  }

  /// Queues a customer return (credit note). [lines]: {item_code, item_name, qty, rate, condition: good|damaged}.
  /// [refund]: 'credit' (off what they owe) or a payment mode (paid back now).
  Future<String> saveReturn({
    required String customer,
    String? against,
    required List<Map<String, dynamic>> lines,
    required String refund,
    String reason = '',
  }) async {
    final rows = lines.where((l) => (l['qty'] as num) > 0).toList();
    if (rows.isEmpty) throw ErpException('Add at least one item to return.');
    if (rows.any((l) => l['condition'] == 'damaged') && damagedWarehouse.isEmpty) {
      throw ErpException('Damaged returns need a Van Damaged Warehouse on the POS Profile. Ask the office to set it.');
    }
    for (final l in rows) {
      l['amount'] = round((l['qty'] as num) * (l['rate'] as num));
    }
    final net = round(rows.fold(0.0, (a, l) => a + (l['amount'] as num).toDouble()));
    final tax = round(net * taxRate / 100);
    final id = _uuid.v4();
    final doc = {
      'kind': 'return',
      'localId': id,
      'shift': shift?['name'],
      'user': user,
      'customer': customer,
      'against': against,
      'refund': refund,
      'reason': reason,
      'date': today,
      'lines': rows,
      'net': net,
      'tax': tax,
      'grand': round(net + tax),
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    };
    await _enqueue(id, doc);
    notifyListeners();
    sync();
    return id;
  }

  /// Queues damaged / expired van stock: moved to the damaged warehouse (or written off).
  Future<String> saveDamage(Map<String, double> qty, {String reason = ''}) async {
    final rows = qty.entries.where((e) => e.value > 0).toList();
    if (rows.isEmpty) throw ErpException('Enter the damaged quantity.');
    for (final e in rows) {
      if (e.value > onVan(e.key) + 0.0005) throw ErpException('Only ${onVan(e.key)} of ${item(e.key)?['item_name'] ?? e.key} on the van.');
    }
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'damage',
      'localId': id,
      'shift': shift?['name'],
      'user': user,
      'date': today,
      'reason': reason,
      'to': damagedWarehouse.isEmpty ? 'Written off' : damagedWarehouse,
      'lines': [
        for (final e in rows) {'item_code': e.key, 'item_name': item(e.key)?['item_name'] ?? e.key, 'qty': e.value, 'rate': priceOf(e.key), 'reason': reason}
      ],
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    notifyListeners();
    sync();
    return id;
  }

  /// Queues the end-of-day physical count. [counted]: item → qty found on the van.
  /// Lines carry the phone's expected qty and the variance (qty and value at selling price).
  Future<String> saveStockCount(Map<String, double> counted, {String note = ''}) async {
    if (counted.isEmpty) throw ErpException('Count at least one item.');
    final id = _uuid.v4();
    final lines = [
      for (final e in counted.entries)
        {
          'item_code': e.key,
          'item_name': item(e.key)?['item_name'] ?? e.key,
          'system': onVan(e.key),
          'counted': e.value,
          'diff': round(e.value - onVan(e.key)),
          'value': round((e.value - onVan(e.key)) * priceOf(e.key)),
        }
    ];
    await _enqueue(id, {
      'kind': 'stock_count',
      'localId': id,
      'shift': shift?['name'],
      'user': user,
      'date': today,
      'mode': stockCountMode,
      'note': note,
      'lines': lines,
      'variance_value': round(lines.fold(0.0, (a, l) => a + (l['value'] as num).toDouble())),
      'status': 'queued',
      'created': DateTime.now().toIso8601String(),
    });
    notifyListeners();
    sync();
    return id;
  }

  /// Today's returns, damage and counts on this phone (for the shift close / reports).
  List<Map<String, dynamic>> stockDocsToday(String kind) =>
      todayDocs.where((d) => d['kind'] == kind && !isVoid(d)).toList()..sort((a, b) => '${b['created']}'.compareTo('${a['created']}'));

  /// Shift open/close can't be deleted: everything sold in the shift hangs on it.
  static bool canDiscard(Map<String, dynamic> d) => d['kind'] != 'open_shift' && d['kind'] != 'close_shift';

  /// Deletes a document that ERPNext hasn't got yet (waiting or refused).
  /// Any queued payment allocated to it, and its visit, are removed too.
  Future<void> discard(String localId) async {
    final ids = {localId};
    for (final d in localDocs.where((d) => d['status'] != 'synced')) {
      if (d['kind'] == 'payment' && LocalStore.list(d['allocations']).any((a) => a['ref'] == 'local:$localId')) ids.add(d['localId']);
      if (d['kind'] == 'visit' && d['ref'] == 'local:$localId') ids.add(d['localId']);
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

  bool get shiftIsLocal => (shift?['name'] ?? '').toString().startsWith('local:');

  /// True while an offline open/close of a shift is still waiting to sync:
  /// then the phone's shift state wins over what the server says.
  bool get _shiftChangePending => pendingDocs.any((d) => d['kind'] == 'open_shift' || d['kind'] == 'close_shift');

  static bool _isNetwork(Object e) => e is ErpException && e.status == null;

  /// Opens a shift (POS Opening Entry). Without signal the shift starts on the
  /// phone straight away and the Opening Entry is created when back online.
  Future<void> openShift(Map<String, double> opening) async {
    final balances = opening.entries.map((e) => {'mode': e.key, 'amount': e.value}).toList();
    if (!_shiftChangePending) {
      try {
        final res = await client.post('van_sales.api.open_shift', {'pos_profile': posProfile, 'balances': balances});
        shift = Map<String, dynamic>.from(res as Map);
        await LocalStore.master.put('shift', shift);
        notifyListeners();
        return;
      } catch (e) {
        if (!_isNetwork(e)) rethrow;
      }
    }
    final id = _uuid.v4();
    final start = DateTime.now().toIso8601String();
    await _enqueue(id, {
      'kind': 'open_shift',
      'localId': id,
      'date': today,
      'start': start,
      'balances': balances,
      'status': 'queued',
      'created': start,
    });
    shift = {'name': 'local:$id', 'start': start, 'status': 'Open', 'opening': balances, 'offline': true};
    await LocalStore.master.put('shift', shift);
    notifyListeners();
  }

  /// Shift totals worked out from what is saved on this phone.
  Map<String, dynamic> localShiftSummary() {
    final name = shift!['name'];
    final docs = localDocs.where((d) => d['shift'] == name);
    final invoices = docs.where((d) => d['kind'] == 'invoice' && isSale(d)).toList();
    final received = <String, double>{};
    for (final p in docs.where((d) => d['kind'] == 'payment' && !isVoid(d))) {
      received[p['mode']] = (received[p['mode']] ?? 0) + (p['amount'] as num).toDouble();
    }
    final returns = docs.where((d) => d['kind'] == 'return' && !isVoid(d)).toList();
    for (final r in returns.where((r) => r['refund'] != 'credit')) {
      received[r['refund']] = (received[r['refund']] ?? 0) - (r['grand'] as num).toDouble(); // cash paid back
    }
    final returnsTotal = round(returns.fold(0.0, (a, r) => a + (r['grand'] as num).toDouble()));
    final opening = {for (final b in LocalStore.list(shift!['opening'])) b['mode'].toString(): ((b['amount'] ?? 0) as num).toDouble()};
    final modes = <Map<String, dynamic>>[];
    for (final m in {...opening.keys, ...received.keys}) {
      final o = opening[m] ?? 0, r = received[m] ?? 0;
      modes.add({'mode': m, 'opening': o, 'received': r, 'expected': round(o + r)});
    }
    final sales = round(invoices.fold(0.0, (a, d) => a + (d['grand'] as num)) - returnsTotal);
    final collected = round(received.values.fold(0.0, (a, b) => a + b));
    return {
      'shift': shiftIsLocal ? 'Opened offline' : name,
      'start': shift!['start'],
      'invoice_count': invoices.length,
      'sales_total': sales,
      'collected_total': collected,
      'credit_total': sales > collected ? round(sales - collected) : 0.0,
      'return_count': returns.length,
      'returns_total': returnsTotal,
      'modes': modes,
      'online': false,
    };
  }

  /// Shift totals: from ERPNext when online and everything is synced,
  /// otherwise from the phone.
  Future<Map<String, dynamic>> shiftSummary() async {
    if (shift == null) throw ErpException('No open shift.');
    await sync(); // never throws; leaves documents queued when offline
    if (queueLength == 0 && !shiftIsLocal) {
      try {
        final res = await client.call('van_sales.api.shift_summary', {'pos_profile': posProfile, 'opening_entry': shift!['name']});
        return {...Map<String, dynamic>.from(res as Map), 'online': true};
      } catch (_) {
        // fall back to the phone's own totals
      }
    }
    return localShiftSummary();
  }

  /// Closes the shift. Online and fully synced: creates the POS Closing Entry
  /// now. Otherwise the close is saved on the phone and sent when online.
  /// Returns {closing_entry, status: Submitted|Draft|Queued, error}.
  Future<Map<String, dynamic>> closeShift(Map<String, double> counted) async {
    await _flushGps(force: true);
    final closing = counted.entries.map((e) => {'mode': e.key, 'amount': e.value}).toList();
    if (queueLength == 0 && !shiftIsLocal) {
      try {
        final res = Map<String, dynamic>.from(await client.post('van_sales.api.close_shift', {
          'pos_profile': posProfile,
          'opening_entry': shift!['name'],
          'closing': closing,
        }) as Map);
        shift = null;
        await LocalStore.master.delete('shift');
        notifyListeners();
        return res;
      } catch (e) {
        if (!_isNetwork(e)) rethrow;
      }
    }
    final id = _uuid.v4();
    final end = DateTime.now().toIso8601String();
    await _enqueue(id, {
      'kind': 'close_shift',
      'localId': id,
      'date': today,
      'shift': shift!['name'],
      'counted': closing,
      'end': end,
      'status': 'queued',
      'created': end,
    });
    shift = null;
    await LocalStore.master.delete('shift');
    notifyListeners();
    sync();
    return {'closing_entry': null, 'status': 'Queued', 'error': null};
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

  // ---------- new customers added on the phone ----------
  /// Customers added here that ERPNext hasn't got yet stay in the list
  /// (as 'local:<id>') so they can be sold to straight away, even offline.
  void _addLocalCustomers() {
    for (final d in localDocs.where((d) => d['kind'] == 'customer' && d['status'] != 'synced')) {
      final ref = 'local:${d['localId']}';
      if (customers.any((c) => c['name'] == ref)) continue;
      customers = [
        ...customers,
        {
          'name': ref,
          'customer_name': d['customer_name'],
          'mobile_no': d['mobile_no'],
          'tax_id': d['tax_id'],
          'territory': d['territory'],
          'credit_limit': 0,
          'is_new': true,
        }
      ];
    }
  }

  /// Saves a new customer on the phone and queues it for ERPNext.
  /// Returns the name to sell to now ('local:<id>' until it syncs).
  Future<String> addCustomer({required String name, String mobile = '', String taxId = '', String address = '', String city = '', String tradeLicense = '', String emirate = ''}) async {
    final id = _uuid.v4();
    await _enqueue(id, {
      'kind': 'customer',
      'localId': id,
      'customer_name': name.trim(),
      'mobile_no': mobile.trim(),
      'tax_id': taxId.trim(),
      'address_line1': address.trim(),
      'city': city.trim(),
      'trade_license': tradeLicense.trim(),
      'emirate': emirate,
      'territory': territory,
      'date': today,
      'created': DateTime.now().toIso8601String(),
      'status': 'pending',
    });
    _invalidate();
    _addLocalCustomers();
    notifyListeners();
    sync();
    return 'local:$id';
  }

  /// After ERPNext created the customer: use its real name everywhere on the phone.
  Future<void> _customerSynced(String localId, String name, String? customerName) async {
    final ref = 'local:$localId';
    customers = [
      for (final c in customers)
        if (c['name'] == ref) {...c, 'name': name, 'customer_name': customerName ?? c['customer_name'], 'is_new': false} else c
    ];
    await LocalStore.master.put('customers', customers.where((c) => !c['name'].toString().startsWith('local:')).toList());
    for (final d in localDocs.where((d) => d['customer'] == ref)) {
      d['customer'] = name;
      await LocalStore.docs.put(d['localId'], d);
    }
    if (cartCustomer == ref) cartCustomer = name;
    _customerIndexFor = null;
  }

  List<Map<String, dynamic>> _cartLines() => cart.entries
      .map((e) => {
            'item_code': e.key,
            'item_name': item(e.key)?['item_name'] ?? e.key,
            'qty': e.value,
            'rate': rateOf(e.key),
            'price_list_rate': priceOf(e.key),
            'amount': round(e.value * rateOf(e.key)),
          })
      .toList();

  /// Saves the cart back into the draft being edited. Not sent yet: the
  /// queued draft is simply changed. Already in ERPNext: updated there now
  /// (and submitted too unless it stays a draft) — needs signal.
  Future<String> _saveEditedDraft({required bool onCredit, required bool draft}) async {
    final id = editingDraftId!;
    final doc = localDoc(id);
    if (doc == null) throw ErpException('Draft not found on this phone');
    final lines = _cartLines();
    if (doc['status'] == 'synced') {
      final r = Map<String, dynamic>.from(await client.post('van_sales.api.update_draft', {
        'pos_profile': posProfile,
        'name': doc['name'],
        'lines': lines,
        'submit': draft ? 0 : 1,
      }) as Map);
      doc
        ..['erp_status'] = r['status']
        ..['grand'] = ((r['grand_total'] ?? cartGrand) as num).toDouble()
        ..['net'] = ((r['net_total'] ?? cartNet) as num).toDouble()
        ..['tax'] = ((r['total_taxes_and_charges'] ?? cartTax) as num).toDouble()
        ..['outstanding'] = ((r['outstanding_amount'] ?? cartGrand) as num).toDouble()
        ..['server_modified'] = r['modified'];
    } else {
      doc
        ..['net'] = cartNet
        ..['tax'] = cartTax
        ..['grand'] = cartGrand;
    }
    doc
      ..['lines'] = lines
      ..['draft'] = draft
      ..['on_credit'] = onCredit;
    await LocalStore.docs.put(id, doc);
    cart.clear();
    cartRates.clear();
    editingDraftId = null;
    notifyListeners();
    sync();
    return id;
  }

  /// Submit a draft invoice made in the app. Not sent yet: it is simply sent
  /// as a normal (submitted) invoice. Already in ERPNext: submitted there now
  /// (needs signal). Returns a short message for the driver.
  Future<String> submitDraft(Map<String, dynamic> d) async {
    final doc = localDoc(d['localId'].toString()) ?? d;
    if (doc['status'] != 'synced') {
      doc['draft'] = false;
      await LocalStore.docs.put(doc['localId'], doc);
      notifyListeners();
      sync();
      return 'Will be submitted with the next sync';
    }
    final r = Map<String, dynamic>.from(await client.post('van_sales.api.submit_draft', {'pos_profile': posProfile, 'name': doc['name']}) as Map);
    doc
      ..['draft'] = false
      ..['erp_status'] = r['status']
      ..['grand'] = ((r['grand_total'] ?? doc['grand']) as num).toDouble()
      ..['outstanding'] = ((r['outstanding_amount'] ?? doc['grand']) as num).toDouble()
      ..['server_modified'] = r['modified'];
    await LocalStore.docs.put(doc['localId'], doc);
    notifyListeners();
    return 'Submitted in ERPNext';
  }

  Future<void> _enqueue(String id, Map<String, dynamic> doc) async {
    await LocalStore.docs.put(id, doc);
    await LocalStore.queue.add(id);
  }

  // ================= sync =================
  // ================= live sync =================
  DateTime? lastLive;
  bool _live = false;
  bool get isLive => lastLive != null && DateTime.now().difference(lastLive!).inSeconds < 90;

  /// Small, frequent sync (every ~20 s while the app is open): pushes anything
  /// waiting, then pulls only what changed in ERPNext since the last call.
  Future<void> liveSync() async {
    if (_live || syncing || !isConfigured) return;
    final m = LocalStore.master;
    final cursor = m.get('inv_cursor') as String?;
    if (cursor == null) return sync(); // first time: full download
    _live = true;
    try {
      await _flushGps();
      if (LocalStore.queue.isNotEmpty) await _pushQueue();
      final d = Map<String, dynamic>.from(await client.call('van_sales.api.delta', {
        ..._deviceParams,
        'pos_profile': posProfile,
        'since': cursor,
        if (territory.isNotEmpty) 'territory': territory,
      }) as Map);
      await _mergeInvoices(d['invoices'] as List, d['cursor'] as String, firstRun: false);
      await _applyRemoved(d);
      if (d['license'] is Map) {
        license = Map<String, dynamic>.from(d['license'] as Map);
        await m.put('license', license);
      }

      final bin = Map<String, dynamic>.from(d['bin'] as Map);
      if (bin.isNotEmpty) {
        bin.forEach((k, v) => binQty[k] = (v as num).toDouble());
        await m.put('bin', binQty);
      }
      final pr = Map<String, dynamic>.from(d['prices'] as Map);
      if (pr.isNotEmpty) {
        pr.forEach((k, v) => prices[k] = (v as num).toDouble());
        await m.put('prices', prices);
      }
      final changedItems = (d['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (changedItems.isNotEmpty) {
        for (final it in changedItems) {
          items.removeWhere((i) => i['item_code'] == it['item_code']);
          if (it['disabled'] != 1 && it['is_sales_item'] == 1 && it['has_variants'] != 1) {
            items.add({'item_code': it['item_code'], 'item_name': it['item_name'], 'uom': it['uom'], 'item_group': it['item_group'], 'image': it['image']});
          }
        }
        items.sort((a, b) => (a['item_name'] ?? '').toString().compareTo((b['item_name'] ?? '').toString()));
        _itemIndexFor = null; // rebuild the item lookup
        await m.put('items', items);
      }
      final route = (d['route'] as List).map((e) => e.toString()).toSet();
      final changedCustomers = (d['customers'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final before = customers.length;
      customers.removeWhere((c) => !route.contains(c['name']));
      for (final c in changedCustomers) {
        final i = customers.indexWhere((x) => x['name'] == c['name']);
        if (i >= 0) {
          customers[i] = c;
        } else {
          customers.add(c);
        }
      }
      _customerIndexFor = null; // rebuild the customer lookup
      if (changedCustomers.isNotEmpty || customers.length != before) {
        await m.put('customers', customers.where((c) => !c['name'].toString().startsWith('local:')).toList());
      }
      _addLocalCustomers();

      // shift opened/closed on another device or in ERPNext
      final sh = d['shift'] == null ? null : Map<String, dynamic>.from(d['shift'] as Map);
      if (!_shiftChangePending && (sh?['name']) != (shift?['name'])) {
        shift = sh;
        sh == null ? await m.delete('shift') : await m.put('shift', sh);
      }
      lastLive = DateTime.now();
      syncError = null;
    } catch (_) {
      // offline or server busy: the next tick tries again; nothing is lost
    } finally {
      _live = false;
      notifyListeners();
    }
  }

  Future<void> sync() async {
    if (syncing || !isConfigured) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      await _flushGps();
      await _pushQueue();
      String? changesError;
      try {
        await _pullChanges();
      } catch (e) {
        changesError = 'Invoice updates: $e'; // don't block the rest of the sync
      }
      await _pullMasters();
      syncError = changesError;
      if (changesError == null) lastLive = DateTime.now();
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
    final results = await client.post('van_sales.api.push', {'pos_profile': posProfile, 'docs': docs, ..._deviceParams}) as List;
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
        if (r['grand_total'] != null) doc['grand'] = (r['grand_total'] as num).toDouble().abs();
        if (r['refund_entry'] != null) doc['refund_entry'] = r['refund_entry'];
        if (doc['kind'] == 'stock_count') {
          doc['server_variance'] = r['variance'];
          doc['variance_value'] = r['variance_value'];
        }
        await LocalStore.docs.put(id, doc);
        await LocalStore.queue.delete(keys[i]);
        if (doc['kind'] == 'customer') await _customerSynced(id!, r['name'].toString(), r['customer_name']?.toString());
        if (doc['kind'] == 'open_shift') {
          // re-point everything made in the offline shift to the real POS Opening Entry
          for (final d in localDocs.where((d) => d['shift'] == 'local:$id')) {
            d['shift'] = r['name'];
            await LocalStore.docs.put(d['localId'], d);
          }
          if (shift?['name'] == 'local:$id') {
            shift = {...shift!, 'name': r['name'], 'offline': false};
            await LocalStore.master.put('shift', shift);
          }
        }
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

  /// Live stock of one item in every warehouse of the company (needs network).
  Future<List<Map<String, dynamic>>> itemStock(String itemCode) async {
    final res = await client.call('van_sales.api.item_stock', {'pos_profile': posProfile, 'item_code': itemCode});
    final rows = (Map<String, dynamic>.from(res as Map)['warehouses'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    // keep the van figure fresh too
    for (final r in rows) {
      if (r['is_van'] == true) binQty[itemCode] = (r['actual_qty'] as num).toDouble();
    }
    return rows;
  }

  // ================= invoice changes from ERPNext =================
  int get unseenNotices => notices.where((n) => n['seen'] != true).length;

  Future<void> markNoticesSeen() async {
    for (final n in notices) {
      n['seen'] = true;
    }
    await LocalStore.master.put('erp_notices', notices);
    notifyListeners();
  }

  Map<String, dynamic>? _localByName(String? name) {
    if (name == null || name.isEmpty) return null;
    for (final d in localDocs) {
      if ((d['kind'] == 'invoice' || d['kind'] == 'payment' || d['kind'] == 'return') && (d['name'] == name || d['amended_from_name'] == name)) return d;
    }
    return null;
  }

  static String _linesKey(List lines) =>
      lines.map((l) => '${l['item_code']}|${(l['qty'] as num).toDouble()}|${(l['rate'] as num).toDouble()}').join(';');

  /// Copies ERPNext's current version onto the phone's copy of a van invoice.
  /// Returns a description when something meaningful changed, else null.
  String? _applyServer(Map<String, dynamic> d, Map<String, dynamic> inv) {
    _applyEinv(d, inv);
    if ((inv['van_vehicle_no'] ?? '').toString().isNotEmpty) d['vehicle_no'] = inv['van_vehicle_no'];
    if (d['kind'] == 'return') {
      final cancelled = inv['docstatus'] == 2 && d['erp_status'] != 'Cancelled';
      d
        ..['name'] = inv['name']
        ..['grand'] = ((inv['grand_total'] ?? d['grand']) as num).toDouble().abs()
        ..['erp_status'] = inv['docstatus'] == 2 ? 'Cancelled' : inv['status']
        ..['server_modified'] = inv['modified'];
      if (cancelled) d['changed_note'] = 'Return cancelled in ERPNext';
      return cancelled ? d['changed_note'] as String : null;
    }
    final items = (inv['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final known = d['server_modified'] != null;
    String? what;
    if (inv['docstatus'] == 2 && d['erp_status'] != 'Cancelled') {
      what = 'Cancelled in ERPNext';
    } else if (known && d['server_modified'] != inv['modified']) {
      final oldGrand = (d['grand'] as num).toDouble(), newGrand = (inv['grand_total'] as num).toDouble();
      if ((oldGrand - newGrand).abs() >= 0.0005) {
        what = 'Amount changed in ERPNext: ${money(oldGrand)} → ${money(newGrand)}';
      } else if (items.isNotEmpty && _linesKey(items) != _linesKey(d['lines'] as List)) {
        what = 'Items changed in ERPNext';
      }
    }
    d
      ..['name'] = inv['name']
      ..['grand'] = (inv['grand_total'] as num).toDouble()
      ..['net'] = (inv['net_total'] as num).toDouble()
      ..['tax'] = ((inv['total_taxes_and_charges'] ?? 0) as num).toDouble()
      ..['outstanding'] = ((inv['outstanding_amount'] ?? 0) as num).toDouble()
      ..['erp_status'] = inv['docstatus'] == 2 ? 'Cancelled' : inv['status']
      ..['draft'] = inv['docstatus'] == 0
      ..['server_modified'] = inv['modified'];
    if (items.isNotEmpty && inv['docstatus'] != 2) d['lines'] = items;
    if (what != null) d['changed_note'] = what;
    return what;
  }

  /// Pulls Sales Invoices created/changed in ERPNext since the last sync.
  Future<void> _pullChanges() async {
    final m = LocalStore.master;
    final cursor = m.get('inv_cursor') as String?;
    final firstRun = cursor == null;
    final res = Map<String, dynamic>.from(await client.call('van_sales.api.changes', {
      'pos_profile': posProfile,
      if (cursor != null) 'since': cursor,
      if (territory.isNotEmpty) 'territory': territory,
    }) as Map);
    await _mergeInvoices(res['invoices'] as List, res['cursor'] as String, firstRun: firstRun);
    await _applyRemoved(res);
  }

  /// Van invoices / payments deleted or cancelled in ERPNext: marked on the
  /// phone so reports, dashboard, balances and shift totals stop counting them.
  Future<void> _applyRemoved(Map<String, dynamic> res) async {
    final gone = <(String, String, String)>[]; // van_sales_id, name, status
    for (final r in (res['deleted'] as List? ?? [])) {
      gone.add(((r['van_sales_id'] ?? '').toString(), (r['name'] ?? '').toString(), 'Deleted'));
    }
    for (final r in (res['cancelled_payments'] as List? ?? [])) {
      gone.add(((r['van_sales_id'] ?? '').toString(), (r['name'] ?? '').toString(), 'Cancelled'));
    }
    if (gone.isEmpty) return;
    final list = List<Map<String, dynamic>>.from(notices);
    var changed = false;
    for (final (id, name, status) in gone) {
      final d = (id.isNotEmpty ? localDoc(id) : null) ?? _localByName(name);
      openInvoices.removeWhere((i) => i['name'] == name);
      erpInvoices.remove(name);
      if (d == null || d['erp_status'] == status) continue;
      d['erp_status'] = status;
      if (d['kind'] == 'invoice') d['outstanding'] = 0.0;
      await LocalStore.docs.put(d['localId'], d);
      list.add({
        'at': DateTime.now().toIso8601String(),
        'invoice': d['name'] ?? name,
        'customer': d['customer'],
        'text': '${d['kind'] == 'payment' ? 'Payment' : 'Invoice'} ${status.toLowerCase()} in ERPNext',
        'seen': false,
      });
      changed = true;
    }
    notices = list.length > 50 ? list.sublist(list.length - 50) : list;
    await LocalStore.master.putAll({'open_invoices': openInvoices, 'erp_invoices': erpInvoices, 'erp_notices': notices});
    if (changed) notifyListeners();
  }

  /// Applies invoices that changed in ERPNext to the phone's data and records
  /// a notice for each meaningful change. [cursor] is stored for the next call.
  Future<void> _mergeInvoices(List invoices, String cursor, {required bool firstRun}) async {
    final m = LocalStore.master;
    final all = Map<String, dynamic>.from(erpInvoices);
    final list = List<Map<String, dynamic>>.from(notices);
    void note(Map<String, dynamic> inv, String text) {
      if (firstRun) return;
      list.add({'at': DateTime.now().toIso8601String(), 'invoice': inv['name'], 'customer': inv['customer'], 'text': text, 'seen': false});
    }

    for (final raw in invoices) {
      final inv = Map<String, dynamic>.from(raw as Map);
      all[inv['name']] = inv;

      // 1. invoice made on this phone (or its amendment made in ERPNext)
      final localId = (inv['van_sales_id'] ?? '').toString();
      var local = localId.isNotEmpty ? localDoc(localId) : null;
      if (local == null && (inv['amended_from'] ?? '').toString().isNotEmpty) {
        local = _localByName(inv['amended_from']);
        if (local != null && inv['docstatus'] == 1) {
          local['amended_from_name'] = inv['amended_from'];
          local['server_modified'] = null; // treat the amendment as a fresh version
          _applyServer(local, inv);
          local['changed_note'] = 'Amended in ERPNext: ${inv['amended_from']} → ${inv['name']}';
          note(inv, local['changed_note']);
          await LocalStore.docs.put(local['localId'], local);
          continue;
        }
      }
      if (local != null) {
        final what = _applyServer(local, inv);
        if (what != null) note(inv, what);
        await LocalStore.docs.put(local['localId'], local);
        continue;
      }

      // 2. invoice made directly in ERPNext: not brought into the van app
      all.remove(inv['name']);
    }

    // keep ~45 days and the last 50 notices
    final cutoff = _day.format(DateTime.now().subtract(const Duration(days: 45)));
    all.removeWhere((_, v) => ((v as Map)['posting_date'] ?? '').toString().compareTo(cutoff) < 0);
    final trimmed = list.length > 50 ? list.sublist(list.length - 50) : list;
    _updateOpenInvoices(invoices);
    await m.putAll({'erp_invoices': all, 'erp_notices': trimmed, 'inv_cursor': cursor, 'open_invoices': openInvoices});
    erpInvoices = all;
    notices = trimmed;
  }

  /// Keeps the cached "open invoices" (what customers owe) in step with ERPNext.
  void _updateOpenInvoices(List invoices) {
    final route = customers.map((c) => c['name']).toSet();
    for (final raw in invoices) {
      final inv = Map<String, dynamic>.from(raw as Map);
      openInvoices.removeWhere((o) => o['name'] == inv['name']);
      final out = ((inv['outstanding_amount'] ?? 0) as num).toDouble();
      if (inv['docstatus'] == 1 && out > 0 && route.contains(inv['customer'])) {
        openInvoices.add({
          'name': inv['name'],
          'customer': inv['customer'],
          'posting_date': inv['posting_date'],
          'due_date': inv['due_date'],
          'outstanding_amount': out,
        });
      }
    }
    openInvoices.sort((a, b) => (a['posting_date'] ?? '').toString().compareTo((b['posting_date'] ?? '').toString()));
  }

  /// Every invoice for the Invoices screen: made on this phone + made in ERPNext.
  List<Map<String, dynamic>> get allInvoices {
    final out = <Map<String, dynamic>>[];
    for (final d in localDocs.where((d) => d['kind'] == 'invoice')) {
      out.add({...d, 'source': 'van'});
    }
    // invoices made directly in ERPNext are not shown in the van app
    out.sort((a, b) => (b['created'] ?? '').toString().compareTo((a['created'] ?? '').toString()));
    return out;
  }

  /// Shapes an ERPNext invoice like a local invoice doc (for list + printing).
  Map<String, dynamic> erpToDoc(Map<String, dynamic> inv) => {
        'kind': 'invoice',
        'source': 'erpnext',
        'localId': inv['name'],
        'name': inv['name'],
        'customer': inv['customer'],
        'date': inv['posting_date'],
        'created': '${inv['posting_date']}T${(inv['posting_time'] ?? '00:00:00').toString().split('.').first}',
        'lines': inv['items'] ?? [],
        'net': (inv['net_total'] as num).toDouble(),
        'tax': ((inv['total_taxes_and_charges'] ?? 0) as num).toDouble(),
        'grand': (inv['grand_total'] as num).toDouble(),
        'outstanding': ((inv['outstanding_amount'] ?? 0) as num).toDouble(),
        'on_credit': ((inv['outstanding_amount'] ?? 0) as num) > 0,
        'is_return': inv['is_return'] == 1,
        'erp_status': inv['docstatus'] == 2 ? 'Cancelled' : inv['status'],
        'status': 'synced',
        'user': inv['owner'],
        if (inv['van_vehicle_no'] != null) 'vehicle_no': inv['van_vehicle_no'],
        if (inv['van_vehicle_type'] != null) 'vehicle_type': inv['van_vehicle_type'],
        if (inv['van_washer'] != null) 'washer': inv['van_washer'],
      };

  /// Plain-language status for an invoice row.
  ({String label, String kind}) invoiceStatus(Map<String, dynamic> d) {
    if (d['status'] == 'error') return (label: 'Refused by ERPNext', kind: 'bad');
    if (d['status'] != 'synced') return (label: 'Waiting to sync', kind: 'warn');
    final st = (d['erp_status'] ?? '').toString();
    if (st == 'Cancelled') return (label: 'Cancelled', kind: 'bad');
    if (st == 'Deleted') return (label: 'Deleted in ERPNext', kind: 'bad');
    if (d['draft'] == true) return (label: 'Draft in ERPNext', kind: 'warn');
    if (d['is_return'] == true || st == 'Return' || st == 'Credit Note Issued') return (label: st == 'Credit Note Issued' ? 'Returned' : 'Return', kind: 'neutral');
    final out = (d['outstanding'] as num?)?.toDouble();
    if (out == null) return (label: 'Saved', kind: 'good');
    if (out <= 0.0005) return (label: 'Paid', kind: 'good');
    if (out < (d['grand'] as num).toDouble() - 0.0005) return (label: 'Partly paid', kind: 'warn');
    return (label: st == 'Overdue' ? 'Overdue' : 'Unpaid', kind: st == 'Overdue' ? 'warn' : 'neutral');
  }

  Future<void> _pullMasters() async {
    final b = Map<String, dynamic>.from(
      await client.call('van_sales.api.bootstrap', {'pos_profile': posProfile, if (territory.isNotEmpty) 'territory': territory, ..._deviceParams}) as Map,
    );
    double d(dynamic v) => (v as num? ?? 0).toDouble();
    await LocalStore.master.putAll({
      'profile': b['profile'],
      'license': b['license'] ?? {},
      'most_sold': b['most_sold'] ?? [],
      'customers': b['customers'],
      'items': b['items'],
      'item_groups': b['item_groups'] ?? [],
      'prices': (b['prices'] as Map).map((k, v) => MapEntry(k.toString(), d(v))),
      'barcodes': (b['barcodes'] as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
      'bin': (b['bin'] as Map).map((k, v) => MapEntry(k.toString(), d(v))),
      'open_invoices': b['open_invoices'],
      'shift': _shiftChangePending ? shift : b['shift'],
      'last_sync': DateTime.now().toIso8601String(),
    });
    _loadMasters();
  }
}
