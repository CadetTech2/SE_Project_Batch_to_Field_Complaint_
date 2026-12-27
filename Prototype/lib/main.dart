import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'api.dart';

const ink = Color(0xff173c34),
    green = Color(0xff287c5e),
    mint = Color(0xffe1f1e5),
    canvas = Color(0xfff3f6f1);
const roles = [
  'Admin',
  'Management',
  'Production',
  'QC',
  'Sales / Dispatch',
  'Distributor',
  'Sub-distributor',
  'Dealer',
  'Field Team',
  'Farmer / Customer',
  'R&D',
];
const staff = [
  'Admin',
  'Management',
  'Production',
  'QC',
  'Sales / Dispatch',
  'Field Team',
  'R&D',
];
const invRoles = [
  'Admin',
  'Production',
  'Sales / Dispatch',
  'Distributor',
  'Sub-distributor',
  'Dealer',
];
const regRoles = ['Admin', 'Field Team', 'Dealer', 'Farmer / Customer'];
const investigateRoles = ['Admin', 'Management', 'QC', 'Field Team', 'R&D'];
const analysisRoles = [
  'Admin',
  'Management',
  'Production',
  'QC',
  'R&D',
  'Field Team',
  'Sales / Dispatch',
];
const statuses = [
  'Submitted',
  'Assigned',
  'Under investigation',
  'Resolved',
  'Closed',
  'Reopened',
];
typedef RowData = Map<String, dynamic>;
String s(dynamic v) => v?.toString() ?? '';
String today() => DateTime.now().toIso8601String().substring(0, 10);
List<RowData> maps(dynamic v) =>
    (v as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
Map<String, String> opts(List<RowData> rows, String key) => {
  for (final x in rows) s(x['id']): s(x[key]),
};
Map<String, String> choices(List<String> values) => {
  for (final x in values) x: x,
};
void main() => runApp(const VGreenApp());

class VGreenApp extends StatelessWidget {
  const VGreenApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'VAN-VGreen | Field Intelligence',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: canvas,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xfff8faf7),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
    ),
    home: const Workspace(),
  );
}

class F {
  final String key, label;
  final Map<String, String>? options;
  final bool required, num, date, multi, secret;
  const F(
    this.key,
    this.label, {
    this.options,
    this.required = true,
    this.num = false,
    this.date = false,
    this.multi = false,
    this.secret = false,
  });
}

class Workspace extends StatefulWidget {
  const Workspace({super.key});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  final api = Api();
  RowData? user;
  RowData data = {};
  String page = 'Overview', error = '';
  bool busy = false, hide = true;
  final email = TextEditingController(text: 'admin@vgreen.local'),
      password = TextEditingController(text: 'Demo@123'),
      query = TextEditingController(),
      batchSearch = TextEditingController();
  RowData? trace;
  String statusFilter = '', dimension = 'Product';
  final filters = <String, String>{};
  String from = '', to = '';
  String get role => s(user?['role']);
  bool allowed(List<String> rs) => rs.contains(role);
  List<RowData> rows(String k) => maps(data[k]);
  String label(String group, dynamic id, [String key = 'name']) {
    final m = rows(group).where((x) => x['id'] == id);
    return m.isEmpty ? s(id) : s(m.first[key]);
  }

  String product(dynamic id) => label('products', id);
  String batch(dynamic id) => label('batches', id, 'number');
  String loc(dynamic id) =>
      id == 'factory' ? 'Manufacturing warehouse' : label('participants', id);
  Map<String, String> batchOpts() => {
    for (final b in rows('batches'))
      s(b['id']): s(b['number']) + ' • ' + product(b['productId']),
  };
  Map<String, String> locations() => {
    'factory': 'Manufacturing warehouse',
    ...opts(
      rows('participants')
          .where(
            (x) => [
              'Distributor',
              'Sub-distributor',
              'Dealer',
            ].contains(x['role']),
          )
          .toList(),
      'name',
    ),
  };
  bool get allInv => ['Admin', 'Sales / Dispatch'].contains(role);
  String get ownLoc => role == 'Production' ? 'factory' : s(user?['id']);
  Map<String, IconData> get nav => {
    'Overview': Icons.dashboard_outlined,
    'Trace batch': Icons.qr_code_scanner,
    'Products & batches': Icons.eco_outlined,
    if (allowed(invRoles)) 'Inventory': Icons.inventory_2_outlined,
    'Complaints': Icons.assignment_outlined,
    if (allowed(analysisRoles)) 'Analytics': Icons.insights_outlined,
    if (role == 'Admin') 'Administration': Icons.admin_panel_settings_outlined,
  };
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    query.dispose();
    batchSearch.dispose();
    super.dispose();
  }

  void toast(String msg, {bool fail = false}) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: fail ? Colors.red.shade800 : ink,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> reload() async {
    try {
      final r = await api.request('/snapshot');
      if (mounted)
        setState(() {
          data = Map<String, dynamic>.from(r);
          if (data['me'] != null) user = Map<String, dynamic>.from(data['me']);
          if (!nav.containsKey(page)) page = 'Overview';
        });
    } on ApiException catch (e) {
      if (e.status == 401) {
        api.token = '';
        if (mounted) setState(() => user = null);
      }
      toast(e.message, fail: true);
    }
  }

  Future<void> login() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final r = await api.request(
        '/login',
        body: {'email': email.text, 'password': password.text},
      );
      api.token = r['token'];
      final x = await api.request('/snapshot');
      if (mounted)
        setState(() {
          user = Map<String, dynamic>.from(r['user']);
          data = Map<String, dynamic>.from(x);
          page = 'Overview';
        });
    } catch (e) {
      api.token = '';
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> logout() async {
    try {
      await api.request('/logout', body: {});
    } catch (_) {}
    api.token = '';
    if (mounted)
      setState(() {
        user = null;
        data = {};
        trace = null;
        query.clear();
        batchSearch.clear();
        error = '';
      });
  }

  void go(String p) {
    setState(() {
      page = p;
      query.clear();
    });
  }

  Future<void> confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text(
          'All saved changes and evidence photos on this phone will be deleted and the fictional demo data will be restored. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset demo data'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await api.resetDemoData();
      api.token = '';
      if (mounted)
        setState(() {
          user = null;
          data = {};
          trace = null;
          page = 'Overview';
          error = '';
        });
      toast('Demo data reset. Sign in again.');
    } catch (e) {
      toast(e.toString(), fail: true);
    }
  }

  Future<String?> save(RowData d) async {
    try {
      final result = await api.request('/operation', body: d);
      await reload();
      toast('Saved successfully • ' + s(result['id']));
      return null;
    } on ApiException catch (e) {
      toast(e.message, fail: true);
      if (e.status == 401) {
        api.token = '';
        if (mounted) setState(() => user = null);
      }
      return e.message;
    }
  }

  Future<void> form(
    String title,
    List<F> fields, {
    RowData initial = const {},
    RowData fixed = const {},
    bool photos = false,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => RecordForm(
        title: title,
        fields: fields,
        initial: initial,
        fixed: fixed,
        photos: photos,
        onSave: save,
      ),
    );
  }

  Widget panel(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xffdfe8df)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x080e3726),
          blurRadius: 14,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: child,
  );
  Widget heading(String title, String sub, [List<Widget> buttons = const []]) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 29,
                fontWeight: FontWeight.w900,
                color: ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 5),
            Text(sub, style: const TextStyle(color: Colors.black54)),
            if (buttons.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: buttons),
            ],
          ],
        ),
      );
  Widget section(String t) => Padding(
    padding: const EdgeInsets.only(top: 19, bottom: 10),
    child: Text(
      t,
      style: const TextStyle(
        fontWeight: FontWeight.w800,
        color: ink,
        fontSize: 18,
      ),
    ),
  );
  Widget btn(String t, IconData i, VoidCallback f, {bool secondary = false}) =>
      secondary
      ? OutlinedButton.icon(
          onPressed: f,
          icon: Icon(i, size: 18),
          label: Text(t),
        )
      : FilledButton.icon(
          onPressed: f,
          icon: Icon(i, size: 18),
          label: Text(t),
        );
  Widget empty(String t) => panel(
    Column(
      children: [
        const Icon(Icons.inbox_outlined, color: Colors.black26, size: 36),
        const SizedBox(height: 8),
        Text(
          t,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.black54),
        ),
      ],
    ),
  );
  Widget chip(String t) {
    final c = ['Resolved', 'Closed', 'Pass', 'Active', 'Verified'].contains(t)
        ? green
        : ['Fail', 'Inactive'].contains(t)
        ? Colors.red.shade700
        : ['Under investigation', 'Pending', 'Reopened'].contains(t)
        ? Colors.orange.shade900
        : Colors.blueGrey.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withOpacity(.09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        t,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c),
      ),
    );
  }

  Widget item(
    String title,
    String sub, {
    Widget? trailing,
    VoidCallback? tap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xffe0e8df)),
          borderRadius: BorderRadius.circular(13),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        subtitle: Text(
          sub,
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
            color: Colors.black54,
          ),
        ),
        trailing:
            trailing ??
            (tap == null
                ? null
                : const Icon(Icons.chevron_right, color: green)),
        onTap: tap,
      ),
    ),
  );
  Widget grid(List<Widget> children, {double min = 245}) => LayoutBuilder(
    builder: (ctx, c) {
      final n = (c.maxWidth / min).floor().clamp(1, 4).toInt();
      final w = (c.maxWidth - (n - 1) * 12) / n;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final x in children) SizedBox(width: w, child: x)],
      );
    },
  );
  Widget details(RowData d) => LayoutBuilder(
    builder: (ctx, c) {
      final cols = c.maxWidth >= 660 ? 3 : (c.maxWidth >= 300 ? 2 : 1);
      final w = (c.maxWidth - (cols - 1) * 16) / cols;
      return Wrap(
        spacing: 16,
        runSpacing: 14,
        children: [
          for (final x in d.entries)
            SizedBox(
              width: w,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    x.key,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.black54,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s(x.value).isEmpty ? 'Not recorded' : s(x.value),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
  Widget audit(RowData x) => details({
    'Created by': x['createdBy'],
    'Created at': x['createdAt'],
    'Updated by': x['updatedBy'],
    'Updated at': x['updatedAt'],
  });
  Widget search(String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: TextField(
      controller: query,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: hint,
        suffixIcon: IconButton(
          onPressed: () {
            query.clear();
            setState(() {});
          },
          icon: const Icon(Icons.clear),
        ),
      ),
    ),
  );
  bool match(RowData x) =>
      query.text.trim().isEmpty ||
      jsonEncode(x).toLowerCase().contains(query.text.toLowerCase());
  Widget select(
    String name,
    String value,
    Map<String, String> values,
    ValueChanged<String> onChange,
  ) => DropdownButtonFormField<String>(
    value: values.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: name),
    items: values.entries
        .map(
          (x) => DropdownMenuItem(
            value: x.key,
            child: Text(x.value, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: (x) {
      if (x != null) onChange(x);
    },
  );
  @override
  Widget build(BuildContext ctx) {
    if (user == null) return loginView();
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 950;
        return Scaffold(
          appBar: wide
              ? null
              : AppBar(
                  title: const Text('VAN-VGreen'),
                  backgroundColor: ink,
                  foregroundColor: Colors.white,
                  actions: [
                    IconButton(
                      onPressed: reload,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      onPressed: logout,
                      icon: const Icon(Icons.logout),
                    ),
                  ],
                ),
          drawer: wide
              ? null
              : Drawer(backgroundColor: ink, child: sidebar(true)),
          body: Row(
            children: [
              if (wide) SizedBox(width: 232, child: sidebar(false)),
              Expanded(
                child: Column(
                  children: [
                    if (wide)
                      Container(
                        height: 65,
                        color: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.location_on_outlined,
                              color: green,
                            ),
                            const Text(
                              '  Offline field operations',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: reload,
                              icon: const Icon(Icons.refresh),
                            ),
                            const CircleAvatar(
                              backgroundColor: mint,
                              child: Icon(Icons.person, color: green),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s(user!['name']),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  role,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: reload,
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.all(wide ? 28 : 16),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1250),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  content(),
                                  const SizedBox(height: 25),
                                  const Text(
                                    'VAN-VGreen • Offline demonstration workspace',
                                    style: TextStyle(
                                      color: Colors.black45,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: page == 'Overview'
                      ? 0
                      : page == 'Trace batch'
                      ? 1
                      : page == 'Complaints'
                      ? 2
                      : 3,
                  onDestinationSelected: (i) {
                    if (i < 3) {
                      go(['Overview', 'Trace batch', 'Complaints'][i]);
                    } else {
                      showModalBottomSheet(
                        context: context,
                        showDragHandle: true,
                        builder: (ctx) => SafeArea(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final n in nav.entries)
                                ListTile(
                                  leading: Icon(n.value),
                                  title: Text(n.key),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    go(n.key);
                                  },
                                ),
                            ],
                          ),
                        ),
                      );
                    }
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.qr_code_scanner),
                      label: 'Trace',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.assignment_outlined),
                      label: 'Complaints',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.apps),
                      label: 'More',
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget sidebar(bool mobile) => Container(
    color: ink,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 24, 12, 20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xffcce9b8),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.spa, color: ink),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'VAN-VGreen',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                      Text(
                        'FIELD INTELLIGENCE',
                        style: TextStyle(
                          color: Colors.white60,
                          letterSpacing: 1.3,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(18),
            child: Text(
              'WORKSPACE',
              style: TextStyle(
                color: Colors.white60,
                fontSize: 10,
                letterSpacing: 2,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (final n in nav.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: page == n.key
                          ? const Color(0xff366554)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: ListTile(
                        leading: Icon(n.value, color: Colors.white70),
                        title: Text(
                          n.key,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                        onTap: () {
                          if (mobile) Navigator.pop(context);
                          go(n.key);
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(17),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Offline workspace • ' + role,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                TextButton.icon(
                  onPressed: logout,
                  icon: const Icon(Icons.logout, color: Colors.white70),
                  label: const Text(
                    'Sign out',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Widget loginView() => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth > 800;
          final pad = c.maxWidth < 420 ? 16.0 : 24.0;
          final sign = Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.spa, color: green, size: 32),
                          SizedBox(width: 9),
                          Text(
                            'VAN-VGreen',
                            style: TextStyle(
                              fontSize: 22,
                              color: ink,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Welcome back',
                        style: TextStyle(
                          color: ink,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Text(
                        'Sign in with your authorized account.',
                        style: TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 20),
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                      ),
                      const SizedBox(height: 13),
                      TextField(
                        controller: password,
                        obscureText: hide,
                        onSubmitted: (_) => login(),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => hide = !hide),
                            icon: Icon(
                              hide ? Icons.visibility_off : Icons.visibility,
                            ),
                          ),
                        ),
                      ),
                      if (error.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: busy ? null : login,
                          child: busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Sign in'),
                        ),
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'DEMO ACCOUNTS',
                        style: TextStyle(
                          color: green,
                          fontSize: 11,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Text(
                        'Choose a role • Password: Demo@123',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final x in const {
                            'Admin': 'admin',
                            'Field': 'field',
                            'QC': 'qc',
                            'Dealer': 'dealer',
                            'Management': 'management',
                            'Production': 'production',
                            'Dispatch': 'sales',
                            'Distributor': 'distributor',
                            'Sub-distributor': 'subdistributor',
                            'Farmer': 'farmer',
                            'R&D': 'rd',
                          }.entries)
                            ActionChip(
                              label: Text(x.key),
                              onPressed: () {
                                email.text = x.value + '@vgreen.local';
                                password.text = 'Demo@123';
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Row(
                        children: [
                          Icon(
                            Icons.phone_android_outlined,
                            size: 16,
                            color: green,
                          ),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Offline exhibition prototype \u2022 Data stays on this phone',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: confirmReset,
                          icon: const Icon(Icons.restart_alt, size: 16),
                          label: const Text('Reset demo data'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          return wide
              ? Row(
                  children: [
                    Expanded(
                      child: Container(
                        color: ink,
                        padding: const EdgeInsets.all(48),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.spa, color: Color(0xffcce9b8), size: 62),
                            SizedBox(height: 28),
                            Text(
                              'From batch\nto field.',
                              style: TextStyle(
                                fontSize: 56,
                                height: 1.02,
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 22),
                            Text(
                              'Connect production, quality, distribution and field complaints in one intelligent workspace.',
                              style: TextStyle(
                                color: Color(0xffc5ded0),
                                fontSize: 19,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(child: sign),
                  ],
                )
              : sign;
        },
      ),
    ),
  );
  Widget content() {
    switch (page) {
      case 'Trace batch':
        return tracePage();
      case 'Products & batches':
        return productsPage();
      case 'Inventory':
        return inventoryPage();
      case 'Complaints':
        return complaintsPage();
      case 'Analytics':
        return analyticsPage();
      case 'Administration':
        return adminPage();
      default:
        return overview();
    }
  }

  Widget stat(String name, String value, IconData icon) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  color: Colors.black54,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            CircleAvatar(
              backgroundColor: mint,
              child: Icon(icon, color: green, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          value,
          style: const TextStyle(
            fontSize: 35,
            fontWeight: FontWeight.w900,
            color: ink,
          ),
        ),
      ],
    ),
  );
  Widget overview() {
    final cs = rows('complaints');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Operations overview', 'Welcome, ' + s(user!['name']) + '.'),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: ink,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Track a product’s journey',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Search a registered batch or scan its QR code.',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xffcce9b8),
                  foregroundColor: ink,
                ),
                onPressed: () => go('Trace batch'),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Trace a batch'),
              ),
            ],
          ),
        ),
        section('At a glance'),
        grid([
          stat(
            'Registered batches',
            s(rows('batches').length),
            Icons.qr_code_2,
          ),
          stat(
            'Accessible complaints',
            s(cs.length),
            Icons.assignment_outlined,
          ),
          stat(
            'Open cases',
            s(
              cs
                  .where((x) => !['Resolved', 'Closed'].contains(x['status']))
                  .length,
            ),
            Icons.pending_actions,
          ),
          if (allowed(invRoles))
            stat(
              'Stock units',
              rows('inventory')
                  .fold<double>(
                    0,
                    (a, x) => a + (x['quantity'] as num).toDouble(),
                  )
                  .toStringAsFixed(1),
              Icons.inventory_2_outlined,
            ),
        ], min: 190),
        section('Quick actions'),
        grid([
          for (final n in nav.entries.where((x) => x.key != 'Overview'))
            panel(
              InkWell(
                onTap: () => go(n.key),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: mint,
                      child: Icon(n.value, color: green),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        n.key,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: green),
                  ],
                ),
              ),
            ),
        ], min: 220),
        section('Recent complaints'),
        if (cs.isEmpty)
          empty('No accessible complaints.')
        else
          for (final c in cs.reversed.take(4))
            item(
              s(c['id']) + ' • ' + product(c['productId']),
              s(c['crop']) + ' · ' + s(c['location']),
              trailing: chip(s(c['status'])),
              tap: () => complaintDetail(c),
            ),
      ],
    );
  }

  Future<String?> scan() => showDialog<String>(
    context: context,
    builder: (ctx) => const ScannerDialog(),
  );
  Future<void> lookup(String key) async {
    if (key.trim().isEmpty) {
      toast('Enter a batch number or scan a QR code.', fail: true);
      return;
    }
    setState(() {
      trace = null;
      busy = true;
    });
    try {
      final r = await api.request(
        '/trace?key=' + Uri.encodeQueryComponent(key.trim()),
      );
      if (mounted) setState(() => trace = Map<String, dynamic>.from(r));
    } catch (e) {
      toast(e.toString(), fail: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void qr(RowData b) => showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text('Batch QR • ' + s(b['number'])),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: 'vg:batch:' + s(b['id']),
              size: 220,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 8),
            SelectableText('vg:batch:' + s(b['id'])),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Clipboard.setData(ClipboardData(text: 'vg:batch:' + s(b['id']))),
          child: const Text('Copy payload'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  Widget tracePage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading(
        'Batch traceability',
        'Follow a registered product from production to field.',
      ),
      panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: batchSearch,
              onSubmitted: lookup,
              decoration: const InputDecoration(
                labelText: 'Batch number or QR value',
                hintText: 'VG-2026-101',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                btn(
                  'Search batch',
                  Icons.search,
                  () => lookup(batchSearch.text),
                ),
                btn('Scan QR', Icons.qr_code_scanner, () async {
                  final v = await scan();
                  if (v != null) {
                    batchSearch.text = v;
                    await lookup(v);
                  }
                }, secondary: true),
              ],
            ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      if (trace != null)
        traceView(trace!)
      else ...[
        section('Registered batches'),
        for (final b in rows('batches'))
          item(
            s(b['number']),
            product(b['productId']) + ' • ' + s(b['productionDate']),
            tap: () {
              batchSearch.text = s(b['number']);
              lookup(batchSearch.text);
            },
          ),
      ],
    ],
  );
  Widget traceView(RowData t) {
    final b = Map<String, dynamic>.from(t['batch']),
        p = Map<String, dynamic>.from(t['product']);
    final pr = maps(t['production']),
        qc = maps(t['qc']),
        tx = maps(t['transactions']),
        dealers = maps(t['dealers']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        section('Batch found'),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s(b['number']),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: ink,
                      ),
                    ),
                  ),
                  chip('Verified'),
                ],
              ),
              const SizedBox(height: 12),
              details({
                'Product': p['name'],
                'Category': p['category'],
                'Production date': b['productionDate'],
                'Initial stock': b['initialStock'],
                'Description': p['description'],
                'Batch details': b['details'],
              }),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  btn(
                    'View batch QR',
                    Icons.qr_code,
                    () => qr(b),
                    secondary: true,
                  ),
                  btn(
                    'Trace report',
                    Icons.description_outlined,
                    () => detailDialog(
                      'Batch traceability report',
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          details({
                            'Batch': b['number'],
                            'Product': p['name'],
                            'Production records': pr.length,
                            'QC records': qc.length,
                            'Transactions': tx.length,
                            'Associated dealers': dealers.length,
                          }),
                          const SizedBox(height: 12),
                          for (final r in tx)
                            item(
                              s(r['kind']) + ' • ' + s(r['reference']),
                              s(r['quantity']) + ' units • ' + s(r['date']),
                            ),
                          TextButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(
                                  text: const JsonEncoder.withIndent(
                                    '  ',
                                  ).convert(t),
                                ),
                              );
                              toast('Traceability report copied');
                            },
                            icon: const Icon(Icons.copy),
                            label: const Text('Copy full report'),
                          ),
                        ],
                      ),
                    ),
                    secondary: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        section('1. Production & raw materials'),
        if (pr.isEmpty)
          empty('No production records.')
        else
          for (final r in pr)
            panel(
              details({
                'Date': r['date'],
                'Production': r['details'],
                'Raw materials': r['rawMaterial'],
              }),
            ),
        section('2. Quality control'),
        if (qc.isEmpty)
          empty('No QC information.')
        else
          for (final r in qc)
            item(
              s(r['test']) + ' • ' + s(r['measurement']),
              s(r['date']) + ' • ' + s(r['remarks']),
              trailing: chip(s(r['status'])),
            ),
        section('3. Distribution history'),
        if (tx.isEmpty)
          empty('No distribution records available.')
        else
          for (final r in tx)
            item(
              s(r['kind']) + ' • ' + s(r['quantity']) + ' units',
              s(r['date']) +
                  ' • ' +
                  loc(r['source']) +
                  ' → ' +
                  loc(r['destination']) +
                  '\n' +
                  s(r['reference']),
            ),
        section('4. Associated dealers'),
        if (dealers.isEmpty)
          empty('No associated dealers.')
        else
          for (final d in dealers)
            item(s(d['name']), s(d['location']) + ' • ' + s(d['phone'])),
        section('Record audit'),
        panel(audit(b)),
      ],
    );
  }

  void productForm([RowData? x]) => form(
    x == null ? 'Register product' : 'Update product',
    const [
      F('name', 'Product name'),
      F('category', 'Category'),
      F('description', 'Description', multi: true),
    ],
    initial: x ?? {},
    fixed: {'action': 'product', if (x != null) 'id': x['id']},
  );
  void batchForm([RowData? x]) => form(
    x == null ? 'Create product batch' : 'Update batch',
    [
      F('productId', 'Product', options: opts(rows('products'), 'name')),
      const F('number', 'Unique batch number'),
      const F('productionDate', 'Production date', date: true),
      const F('details', 'Production details', multi: true),
    ],
    initial: x ?? {'productionDate': today()},
    fixed: {'action': 'batch', if (x != null) 'id': x['id']},
  );
  void productionForm(RowData b, [RowData? x]) => form(
    x == null ? 'Record production' : 'Update production',
    const [
      F('date', 'Record date', date: true),
      F('details', 'Production details', multi: true),
      F('rawMaterial', 'Raw material source', required: false),
    ],
    initial: x ?? {'date': today()},
    fixed: {
      'action': 'production',
      'batchId': b['id'],
      if (x != null) 'id': x['id'],
    },
  );
  void qcForm(RowData b, [RowData? x]) => form(
    x == null ? 'Record QC result' : 'Update QC result',
    [
      const F('test', 'Test name'),
      const F('measurement', 'Test measurement / result'),
      const F('date', 'Test date', date: true),
      F('status', 'QC status', options: choices(['Pass', 'Fail', 'Pending'])),
      const F('remarks', 'Remarks', required: false, multi: true),
    ],
    initial: x ?? {'date': today(), 'status': 'Pending'},
    fixed: {'action': 'qc', 'batchId': b['id'], if (x != null) 'id': x['id']},
  );
  Future<void> detailDialog(String title, Widget body) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 690),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: body),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  void batchDetail(RowData b) {
    final pr = rows(
      'production',
    ).where((x) => x['batchId'] == b['id']).toList();
    final qc = rows('qc').where((x) => x['batchId'] == b['id']).toList();
    detailDialog(
      s(b['number']),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          details({
            'Product': product(b['productId']),
            'Production date': b['productionDate'],
            'Description': b['details'],
            'Initial stock': b['initialStock'],
          }),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              btn('QR code', Icons.qr_code, () => qr(b), secondary: true),
              btn('Full trace', Icons.route, () {
                Navigator.pop(context);
                go('Trace batch');
                batchSearch.text = s(b['number']);
                lookup(batchSearch.text);
              }, secondary: true),
              if (allowed(['Admin', 'Production'])) ...[
                btn('Edit batch', Icons.edit, () {
                  Navigator.pop(context);
                  batchForm(b);
                }, secondary: true),
                btn('Add production', Icons.add, () {
                  Navigator.pop(context);
                  productionForm(b);
                }),
                if (b['initialStock'] == 0)
                  btn('Initial stock', Icons.inventory, () {
                    Navigator.pop(context);
                    transactionForm('Initial stock', batchId: s(b['id']));
                  }),
              ],
              if (allowed(['Admin', 'QC']))
                btn('Add QC result', Icons.science, () {
                  Navigator.pop(context);
                  qcForm(b);
                }),
            ],
          ),
          section('Production history'),
          if (pr.isEmpty)
            empty('No production records.')
          else
            for (final x in pr)
              item(
                s(x['date']),
                s(x['details']) + ' • ' + s(x['rawMaterial']),
                tap: allowed(['Admin', 'Production'])
                    ? () {
                        Navigator.pop(context);
                        productionForm(b, x);
                      }
                    : null,
              ),
          section('QC history'),
          if (qc.isEmpty)
            empty('No QC records.')
          else
            for (final x in qc)
              item(
                s(x['test']),
                s(x['measurement']) + ' • ' + s(x['date']),
                trailing: chip(s(x['status'])),
                tap: allowed(['Admin', 'QC'])
                    ? () {
                        Navigator.pop(context);
                        qcForm(b, x);
                      }
                    : null,
              ),
          section('Audit'),
          audit(b),
        ],
      ),
    );
  }

  Widget productsPage() {
    final ps = rows('products').where(match).toList(),
        bs = rows('batches')
            .where(
              (x) =>
                  match(x) ||
                  product(
                    x['productId'],
                  ).toLowerCase().contains(query.text.toLowerCase()),
            )
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'Products & batches',
          'Manage product master data, production and quality records.',
          [
            if (allowed(['Admin', 'Production'])) ...[
              btn('New product', Icons.add, () => productForm()),
              btn('New batch', Icons.add, () => batchForm(), secondary: true),
            ],
          ],
        ),
        search('Search product name, ID or batch number'),
        section('Products'),
        if (ps.isEmpty)
          empty('No matching products.')
        else
          for (final x in ps)
            item(
              s(x['name']),
              s(x['id']) + ' • ' + s(x['category']),
              tap: () => detailDialog(
                s(x['name']),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    details({
                      'Product ID': x['id'],
                      'Category': x['category'],
                      'Description': x['description'],
                    }),
                    section('Audit'),
                    audit(x),
                    if (allowed(['Admin', 'Production'])) ...[
                      const SizedBox(height: 15),
                      btn('Edit product', Icons.edit, () {
                        Navigator.pop(context);
                        productForm(x);
                      }),
                    ],
                  ],
                ),
              ),
            ),
        section('Batch records'),
        if (bs.isEmpty)
          empty('No matching batches.')
        else
          for (final b in bs)
            item(
              s(b['number']),
              product(b['productId']) + ' • ' + s(b['productionDate']),
              tap: () => batchDetail(b),
            ),
      ],
    );
  }

  void dealerForm([RowData? x]) => form(
    x == null ? 'Register dealer' : 'Update dealer',
    [
      const F('name', 'Dealer / distributor name'),
      const F('location', 'Location'),
      const F('phone', 'Contact'),
      F(
        'userId',
        'Linked participant account',
        options: opts(
          rows('participants')
              .where(
                (x) => [
                  'Dealer',
                  'Distributor',
                  'Sub-distributor',
                ].contains(x['role']),
              )
              .toList(),
          'name',
        ),
      ),
    ],
    initial: x ?? {},
    fixed: {'action': 'dealer', if (x != null) 'id': x['id']},
  );
  Future<void> transactionForm(String kind, {String? batchId}) async {
    final locs = locations();
    final mine = allInv ? locs : {ownLoc: loc(ownLoc)};
    if (kind == 'Receipt') {
      final available = rows('transactions')
          .where(
            (x) =>
                x['kind'] == 'Dispatch' &&
                (allInv || x['destination'] == ownLoc),
          )
          .toList();
      if (available.isEmpty) {
        toast('No incoming dispatch records.', fail: true);
        return;
      }
      await form(
        'Receive stock',
        [
          F('batchId', 'Verify batch', options: batchOpts()),
          F(
            'dispatchReference',
            'Incoming dispatch',
            options: {
              for (final x in available)
                s(x['reference']):
                    s(x['reference']) +
                    ' • ' +
                    batch(x['batchId']) +
                    ' • ' +
                    s(x['quantity']) +
                    ' units',
            },
          ),
          const F('quantity', 'Received quantity', num: true),
          const F('reference', 'Unique receipt reference'),
          const F('date', 'Receipt date', date: true),
          const F('notes', 'Notes', required: false),
        ],
        initial: {'date': today(), if (batchId != null) 'batchId': batchId},
        fixed: {
          'action': 'transaction',
          'kind': kind,
          'source': '',
          'destination': '',
        },
      );
      return;
    }
    await form(
      kind,
      [
        F('batchId', 'Batch', options: batchOpts()),
        if (kind != 'Initial stock')
          F(
            'source',
            'Source inventory',
            options: kind == 'Sale'
                ? Map.fromEntries(mine.entries.where((x) => x.key != 'factory'))
                : mine,
          ),
        if (kind == 'Dispatch')
          F(
            'destination',
            'Receiving participant',
            options: Map.fromEntries(
              locs.entries.where((x) => x.key != 'factory'),
            ),
          ),
        if (kind == 'Sale') const F('destination', 'Customer / sale reference'),
        const F('quantity', 'Quantity', num: true),
        const F('reference', 'Unique transaction reference'),
        const F('date', 'Transaction date', date: true),
        const F('notes', 'Notes', required: false),
      ],
      initial: {
        'date': today(),
        if (batchId != null) 'batchId': batchId,
        if (!allInv) 'source': ownLoc,
      },
      fixed: {
        'action': 'transaction',
        'kind': kind,
        if (kind == 'Initial stock') ...{
          'source': '',
          'destination': 'factory',
        },
      },
    );
  }

  Widget inventoryPage() {
    final stock = rows('inventory')
        .where(
          (x) =>
              match(x) ||
              batch(
                x['batchId'],
              ).toLowerCase().contains(query.text.toLowerCase()) ||
              loc(
                x['location'],
              ).toLowerCase().contains(query.text.toLowerCase()),
        )
        .toList();
    final tx = rows('transactions')
        .where(
          (x) =>
              match(x) ||
              batch(
                x['batchId'],
              ).toLowerCase().contains(query.text.toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'Inventory & distribution',
          'Receive, dispatch and sell stock with traceable transaction references.',
          [
            if (allowed(['Admin', 'Production']))
              btn(
                'Initial stock',
                Icons.add_box,
                () => transactionForm('Initial stock'),
              ),
            btn(
              'Dispatch',
              Icons.local_shipping_outlined,
              () => transactionForm('Dispatch'),
            ),
            btn(
              'Receive',
              Icons.move_to_inbox_outlined,
              () => transactionForm('Receipt'),
              secondary: true,
            ),
            if (allowed(['Admin', 'Dealer']))
              btn(
                'Record sale',
                Icons.point_of_sale,
                () => transactionForm('Sale'),
                secondary: true,
              ),
            btn('Scan incoming batch', Icons.qr_code_scanner, () async {
              final v = await scan();
              if (v != null) {
                try {
                  final r = await api.request(
                    '/trace?key=' + Uri.encodeQueryComponent(v),
                  );
                  toast('Verified ' + s(r['batch']['number']));
                  await transactionForm(
                    'Receipt',
                    batchId: s(r['batch']['id']),
                  );
                } catch (e) {
                  toast(e.toString(), fail: true);
                }
              }
            }, secondary: true),
          ],
        ),
        search('Search inventory location, batch or transaction'),
        section('Stock balances'),
        if (stock.isEmpty)
          empty('No matching stock balances.')
        else
          grid([
            for (final x in stock)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      batch(x['batchId']),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    Text(
                      loc(x['location']),
                      style: const TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      s(x['quantity']) + ' units',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: green,
                      ),
                    ),
                  ],
                ),
              ),
          ]),
        section('Transaction history'),
        if (tx.isEmpty)
          empty('No transactions found.')
        else
          for (final x in tx.reversed)
            item(
              s(x['kind']) + ' • ' + s(x['reference']),
              batch(x['batchId']) +
                  ' • ' +
                  s(x['quantity']) +
                  ' units • ' +
                  s(x['date']) +
                  '\n' +
                  loc(x['source']) +
                  ' → ' +
                  loc(x['destination']),
              tap: () => detailDialog(
                s(x['reference']),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    details({
                      'Type': x['kind'],
                      'Batch': batch(x['batchId']),
                      'Quantity': x['quantity'],
                      'From': loc(x['source']),
                      'To': loc(x['destination']),
                      'Date': x['date'],
                      'Notes': x['notes'],
                      'Dispatch reference': x['dispatchReference'],
                    }),
                    section('Audit'),
                    audit(x),
                  ],
                ),
              ),
            ),
        section('Dealers & distributors'),
        if (allowed(['Admin', 'Sales / Dispatch']))
          btn('Register dealer', Icons.person_add, () => dealerForm()),
        const SizedBox(height: 10),
        if (rows('dealers').isEmpty)
          empty('No dealer records.')
        else
          for (final d in rows('dealers'))
            item(
              s(d['name']),
              s(d['location']) + ' • ' + s(d['phone']),
              tap: () => detailDialog(
                s(d['name']),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    details({
                      'Location': d['location'],
                      'Contact': d['phone'],
                      'Account': loc(d['userId']),
                    }),
                    if (allowed(['Admin', 'Sales / Dispatch']))
                      btn('Edit dealer', Icons.edit, () {
                        Navigator.pop(context);
                        dealerForm(d);
                      }),
                    section('Distribution history'),
                    for (final x in rows('transactions').where(
                      (x) =>
                          x['source'] == d['userId'] ||
                          x['destination'] == d['userId'],
                    ))
                      item(
                        s(x['kind']) + ' • ' + batch(x['batchId']),
                        s(x['quantity']) + ' units • ' + s(x['date']),
                      ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Future<void> complaintForm({
    String? selectedBatch,
    String? selectedProduct,
  }) => form(
    'Register field complaint',
    [
      const F('farmer', 'Farmer / customer name'),
      const F('contact', 'Customer contact'),
      F('productId', 'Product', options: opts(rows('products'), 'name')),
      F('batchId', 'Product batch', options: batchOpts()),
      const F('crop', 'Crop'),
      const F('location', 'Field location / district'),
      F(
        'dealerId',
        'Dealer (if known)',
        options: {'': 'Not listed', ...opts(rows('dealers'), 'name')},
        required: false,
      ),
      const F('source', 'Dealer / purchase source'),
      const F('dose', 'Applied dose', num: true),
      F(
        'unit',
        'Dose unit',
        options: choices([
          'kg/acre',
          'kg/hectare',
          'g/plant',
          'L/acre',
          'L/hectare',
          'Other',
        ]),
      ),
      const F('applicationDate', 'Application date', date: true),
      F(
        'method',
        'Application method',
        options: choices([
          'Broadcast',
          'Foliar spray',
          'Fertigation',
          'Band placement',
          'Other',
        ]),
      ),
      F('season', 'Season', options: choices(['Rabi', 'Kharif', 'Other'])),
      const F('description', 'Describe the field issue', multi: true),
    ],
    initial: {
      'applicationDate': today(),
      if (selectedBatch != null) 'batchId': selectedBatch,
      if (selectedProduct != null) 'productId': selectedProduct,
    },
    fixed: {'action': 'complaint'},
    photos: true,
  );
  Widget complaintsPage() {
    final list = rows('complaints')
        .where(
          (x) =>
              (match(x) ||
                  product(
                    x['productId'],
                  ).toLowerCase().contains(query.text.toLowerCase()) ||
                  batch(
                    x['batchId'],
                  ).toLowerCase().contains(query.text.toLowerCase())) &&
              (statusFilter.isEmpty || x['status'] == statusFilter) &&
              (filters['complaintProduct']?.isEmpty != false ||
                  x['productId'] == filters['complaintProduct']) &&
              (filters['complaintBatch']?.isEmpty != false ||
                  x['batchId'] == filters['complaintBatch']) &&
              (filters['complaintLocation']?.isEmpty != false ||
                  x['location'] == filters['complaintLocation']),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'Field complaints',
          'Register, track and investigate product performance reports.',
          [
            if (allowed(regRoles)) ...[
              btn('New complaint', Icons.add, () => complaintForm()),
              btn('Scan for complaint', Icons.qr_code_scanner, () async {
                final v = await scan();
                if (v != null) {
                  try {
                    final r = await api.request(
                      '/trace?key=' + Uri.encodeQueryComponent(v),
                    );
                    await complaintForm(
                      selectedBatch: s(r['batch']['id']),
                      selectedProduct: s(r['product']['id']),
                    );
                  } catch (e) {
                    toast(e.toString(), fail: true);
                  }
                }
              }, secondary: true),
            ],
          ],
        ),
        search('Search complaint ID, batch, product or location'),
        grid([
          select('Status', statusFilter, {
            '': 'All statuses',
            ...choices(statuses),
          }, (v) => setState(() => statusFilter = v)),
          select('Product', filters['complaintProduct'] ?? '', {
            '': 'All products',
            ...opts(rows('products'), 'name'),
          }, (v) => setState(() => filters['complaintProduct'] = v)),
          select('Batch', filters['complaintBatch'] ?? '', {
            '': 'All batches',
            ...batchOpts(),
          }, (v) => setState(() => filters['complaintBatch'] = v)),
          select('Location', filters['complaintLocation'] ?? '', {
            '': 'All locations',
            ...choices(
              rows('complaints').map((x) => s(x['location'])).toSet().toList(),
            ),
          }, (v) => setState(() => filters['complaintLocation'] = v)),
        ], min: 190),
        section('Complaint records (' + s(list.length) + ')'),
        if (list.isEmpty)
          empty('No matching complaints.')
        else
          for (final c in list.reversed)
            item(
              s(c['id']) + ' • ' + product(c['productId']),
              batch(c['batchId']) +
                  ' · ' +
                  s(c['crop']) +
                  ' · ' +
                  s(c['location']) +
                  '\n' +
                  s(c['createdAt']).split('T').first,
              trailing: chip(s(c['status'])),
              tap: () => complaintDetail(c),
            ),
      ],
    );
  }

  void investigate(
    RowData c,
    String event,
    List<F> fields, [
    RowData initial = const {},
  ]) {
    Navigator.pop(context);
    form(
      event,
      fields,
      initial: initial,
      fixed: {'action': 'investigation', 'id': c['id'], 'event': event},
    );
  }

  Future<void> evidence(RowData e) async {
    try {
      final r = await api.request(
        '/evidence?id=' + Uri.encodeQueryComponent(s(e['id'])),
      );
      final bytes = base64Decode(s(r['data']));
      if (mounted)
        detailDialog(
          s(e['name']),
          Image.memory(
            bytes,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                const Text('Image cannot be displayed.'),
          ),
        );
    } catch (x) {
      toast(x.toString(), fail: true);
    }
  }

  void complaintDetail(RowData c) {
    final closed = ['Closed', 'Resolved'].contains(c['status']);
    detailDialog(
      s(c['id']),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          chip(s(c['status'])),
          const SizedBox(height: 12),
          details({
            'Farmer': c['farmer'],
            'Contact': c['contact'],
            'Product': product(c['productId']),
            'Batch': batch(c['batchId']),
            'Crop': c['crop'],
            'Location': c['location'],
            'Dealer/source': c['source'],
            'Dose': s(c['dose']) + ' ' + s(c['unit']),
            'Application date': c['applicationDate'],
            'Method': c['method'],
            'Season': c['season'],
            'Description': c['description'],
            'Assigned to': label('assignees', c['assignee']),
          }),
          section('Evidence'),
          if (maps(c['evidence']).isEmpty)
            const Text('No photographs attached.')
          else
            for (final x in maps(c['evidence']))
              item(s(x['name']), s(x['mime']), tap: () => evidence(x)),
          section('Investigation'),
          details({
            'Findings / possible causes': c['findings'],
            'Corrective action': c['correctiveAction'],
            'Resolution': c['resolution'],
          }),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              btn('Linked batch history', Icons.route, () {
                Navigator.pop(context);
                go('Trace batch');
                batchSearch.text = batch(c['batchId']);
                lookup(s(c['batchId']));
              }, secondary: true),
              if (allowed(investigateRoles)) ...[
                if (!closed) ...[
                  btn(
                    'Assign',
                    Icons.person_add,
                    () => investigate(c, 'Assign', [
                      F(
                        'assignee',
                        'Investigation officer',
                        options: opts(rows('assignees'), 'name'),
                      ),
                    ]),
                  ),
                  btn(
                    'Findings',
                    Icons.note_alt_outlined,
                    () => investigate(
                      c,
                      'Findings',
                      const [
                        F(
                          'findings',
                          'Observations, reviewed records and possible causes',
                          multi: true,
                        ),
                      ],
                      {'findings': c['findings']},
                    ),
                    secondary: true,
                  ),
                  btn(
                    'Corrective action',
                    Icons.checklist,
                    () => investigate(
                      c,
                      'Corrective action',
                      const [
                        F('correctiveAction', 'Corrective action', multi: true),
                      ],
                      {'correctiveAction': c['correctiveAction']},
                    ),
                    secondary: true,
                  ),
                  if (c['status'] != 'Under investigation')
                    btn(
                      'Start investigation',
                      Icons.play_arrow,
                      () => investigate(
                        c,
                        'Status',
                        [
                          F(
                            'status',
                            'New status',
                            options: choices(['Under investigation']),
                          ),
                        ],
                        {'status': 'Under investigation'},
                      ),
                      secondary: true,
                    ),
                  if (c['status'] == 'Under investigation')
                    btn(
                      'Resolve',
                      Icons.check_circle,
                      () => investigate(c, 'Resolve', const [
                        F('resolution', 'Resolution details', multi: true),
                      ]),
                    ),
                ],
                if (c['status'] == 'Resolved')
                  btn(
                    'Close',
                    Icons.done_all,
                    () => investigate(
                      c,
                      'Status',
                      [
                        F('status', 'New status', options: choices(['Closed'])),
                      ],
                      {'status': 'Closed'},
                    ),
                  ),
                if (closed)
                  btn(
                    'Reopen',
                    Icons.replay,
                    () => investigate(c, 'Reopen', const [
                      F('reason', 'Reason for reopening', multi: true),
                    ]),
                    secondary: true,
                  ),
              ],
            ],
          ),
          section('Investigation and status timeline'),
          for (final x in maps(c['history']).reversed)
            item(
              s(x['action']),
              s(x['by']) +
                  ' • ' +
                  s(x['at']) +
                  '\n' +
                  s(x['details'] ?? x['assignee']),
            ),
          section('Audit'),
          audit(c),
        ],
      ),
    );
  }

  Map<String, String> dimKeys = {
    'Product': 'productId',
    'Batch': 'batchId',
    'Location': 'location',
    'Crop': 'crop',
    'Dealer': 'dealerId',
    'Season': 'season',
    'Status': 'status',
    'Application method': 'method',
    'Dose unit': 'unit',
  };
  String dimensionValue(RowData c, String dim) {
    final id = c[dimKeys[dim]];
    switch (dim) {
      case 'Product':
        return product(id);
      case 'Batch':
        return batch(id);
      case 'Dealer':
        return s(id).isEmpty ? s(c['source']) : label('dealers', id);
      default:
        return s(id);
    }
  }

  Widget analyticsPage() {
    final all = rows('complaints');
    final filtered = all.where((c) {
      for (final d in dimKeys.keys.take(6)) {
        final v = filters[d] ?? '';
        if (v.isNotEmpty && dimensionValue(c, d) != v) return false;
      }
      final date = s(c['createdAt']).split('T').first;
      if (from.isNotEmpty && date.compareTo(from) < 0) return false;
      if (to.isNotEmpty && date.compareTo(to) > 0) return false;
      return true;
    }).toList();
    final grouped = <String, int>{};
    for (final c in filtered) {
      final k = dimensionValue(c, dimension);
      grouped[k] = (grouped[k] ?? 0) + 1;
    }
    final sorted = grouped.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final patterns = <String, int>{};
    for (final c in filtered) {
      final k = [
        'Product',
        'Batch',
        'Location',
        'Crop',
        'Dealer',
        'Season',
      ].map((d) => dimensionValue(c, d)).join(' · ');
      patterns[k] = (patterns[k] ?? 0) + 1;
    }
    final max = sorted.isEmpty ? 1 : sorted.first.value;
    final avg = filtered.isEmpty
        ? 0
        : filtered.fold<double>(
                0,
                (a, c) => a + (c['dose'] as num).toDouble(),
              ) /
              filtered.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'Complaint intelligence',
          'Explore observed trends. Counts are not proof of product defects.',
          [
            btn(
              'View report',
              Icons.description,
              () => detailDialog(
                'Analytical report',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Filtered complaints: ' +
                          s(filtered.length) +
                          ' • Grouped by ' +
                          dimension,
                    ),
                    const SizedBox(height: 10),
                    for (final x in sorted)
                      item(x.key, s(x.value) + ' complaints'),
                    TextButton.icon(
                      onPressed: () {
                        final csv =
                            'Category,Complaint count\n' +
                            sorted
                                .map(
                                  (x) =>
                                      '"' +
                                      x.key.replaceAll('"', '""') +
                                      '",' +
                                      s(x.value),
                                )
                                .join('\n');
                        Clipboard.setData(ClipboardData(text: csv));
                        toast('Report CSV copied');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy CSV'),
                    ),
                  ],
                ),
              ),
            ),
            btn(
              'Clear filters',
              Icons.filter_alt_off,
              () => setState(() {
                filters.clear();
                from = '';
                to = '';
              }),
              secondary: true,
            ),
          ],
        ),
        grid([
          stat('Matching complaints', s(filtered.length), Icons.assignment),
          stat(
            'Open cases',
            s(
              filtered
                  .where((x) => !['Resolved', 'Closed'].contains(x['status']))
                  .length,
            ),
            Icons.pending_actions,
          ),
          stat(
            'Resolved / closed',
            s(
              filtered
                  .where((x) => ['Resolved', 'Closed'].contains(x['status']))
                  .length,
            ),
            Icons.check_circle_outline,
          ),
        ], min: 190),
        section('Filters'),
        grid([
          for (final d in dimKeys.keys.take(6))
            select(d, filters[d] ?? '', {
              '': 'All',
              ...choices(all.map((x) => dimensionValue(x, d)).toSet().toList()),
            }, (v) => setState(() => filters[d] = v)),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (d != null)
                setState(() => from = d.toIso8601String().substring(0, 10));
            },
            icon: const Icon(Icons.date_range),
            label: Text(from.isEmpty ? 'From submission date' : from),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (d != null)
                setState(() => to = d.toIso8601String().substring(0, 10));
            },
            icon: const Icon(Icons.date_range),
            label: Text(to.isEmpty ? 'To submission date' : to),
          ),
        ], min: 185),
        section('Complaints by category'),
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              select(
                'Group by',
                dimension,
                choices(dimKeys.keys.toList()),
                (v) => setState(() => dimension = v),
              ),
              const SizedBox(height: 18),
              if (sorted.isEmpty)
                const Text('No matching data was found.')
              else
                for (final x in sorted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                x.key,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(s(x.value)),
                          ],
                        ),
                        const SizedBox(height: 7),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: LinearProgressIndicator(
                            value: x.value / max,
                            minHeight: 12,
                            backgroundColor: mint,
                            color: green,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        section('Recurring patterns'),
        if (patterns.values.every((x) => x < 2))
          empty('No repeated combination in the filtered data.')
        else
          for (final x in patterns.entries.where((x) => x.value >= 2))
            item(
              x.key,
              s(x.value) + ' complaints • requires human investigation',
            ),
        section('Field insights'),
        if (filtered.isEmpty)
          empty('No field insights for current filters.')
        else
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Application methods: ' +
                      filtered.map((x) => s(x['method'])).toSet().join(', '),
                ),
                const SizedBox(height: 8),
                Text(
                  'Dose reporting: ' +
                      filtered.map((x) => s(x['unit'])).toSet().join(', '),
                ),
                if (filtered.map((x) => x['unit']).toSet().length == 1)
                  Text(
                    'Mean recorded dose: ' +
                        avg.toStringAsFixed(2) +
                        ' ' +
                        s(filtered.first['unit']),
                  ),
                const SizedBox(height: 10),
                const Text(
                  'Observational summaries only; investigate field conditions and QC before drawing conclusions.',
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
      ],
    );
  }

  void userForm([RowData? x]) => form(
    x == null ? 'Create account' : 'Update account',
    [
      const F('name', 'Full name'),
      const F('email', 'Email address'),
      F('role', 'Role', options: choices(roles)),
      F(
        'active',
        'Account status',
        options: const {'true': 'Active', 'false': 'Inactive'},
      ),
      F(
        'password',
        x == null ? 'Password (8+ characters)' : 'New password (optional)',
        required: x == null,
        secret: true,
      ),
    ],
    initial: x == null ? {'active': 'true'} : {...x, 'active': s(x['active'])},
    fixed: {'action': 'user', if (x != null) 'id': x['id']},
  );
  Widget adminPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      heading(
        'Administration',
        'Manage users, access permissions and reference records.',
        [
          btn('Create account', Icons.person_add, () => userForm()),
          btn(
            'Master data',
            Icons.eco,
            () => go('Products & batches'),
            secondary: true,
          ),
          btn(
            'Dealer records',
            Icons.storefront,
            () => go('Inventory'),
            secondary: true,
          ),
          btn(
            'Reset demo data',
            Icons.restart_alt,
            confirmReset,
            secondary: true,
          ),
        ],
      ),
      search('Search users by name, email or role'),
      section('User accounts'),
      for (final u in rows('users').where(match))
        item(
          s(u['name']),
          s(u['email']) + ' • ' + s(u['role']),
          trailing: chip(u['active'] == true ? 'Active' : 'Inactive'),
          tap: () => userForm(u),
        ),
      section('Account security'),
      panel(
        const Text(
          'Offline prototype: accounts, roles and all data are stored only on this phone. Passwords are stored as salted hashes. Use Reset demo data before exhibition rehearsal to restore the fictional demo records.',
        ),
      ),
    ],
  );
}

class ScannerDialog extends StatefulWidget {
  const ScannerDialog({super.key});
  @override
  State<ScannerDialog> createState() => _ScannerDialogState();
}

class _ScannerDialogState extends State<ScannerDialog> {
  bool done = false;
  final controller = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: const Text('Scan batch QR'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MobileScanner(
                  controller: controller,
                  onDetect: (capture) {
                    if (done || capture.barcodes.isEmpty) return;
                    final v = capture.barcodes.first.rawValue;
                    if (v != null && v.isNotEmpty) {
                      done = true;
                      Navigator.pop(ctx, v);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Allow camera access, or use batch search.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Cancel'),
      ),
    ],
  );
}

class RecordForm extends StatefulWidget {
  final String title;
  final List<F> fields;
  final RowData initial, fixed;
  final bool photos;
  final Future<String?> Function(RowData) onSave;
  const RecordForm({
    super.key,
    required this.title,
    required this.fields,
    required this.initial,
    required this.fixed,
    required this.photos,
    required this.onSave,
  });
  @override
  State<RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<RecordForm> {
  final key = GlobalKey<FormState>();
  final controls = <String, TextEditingController>{};
  final selected = <String, String>{};
  final images = <RowData>[];
  bool saving = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final v = s(widget.initial[f.key]);
      if (f.options != null) {
        selected[f.key] = f.options!.containsKey(v) ? v : '';
      } else {
        controls[f.key] = TextEditingController(text: v);
      }
    }
  }

  @override
  void dispose() {
    for (final c in controls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pick(bool camera) async {
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (camera) {
        final x = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1400,
          imageQuality: 80,
        );
        files = x == null ? [] : [x];
      } else {
        files = await picker.pickMultiImage(maxWidth: 1400, imageQuality: 80);
      }
      for (final f in files) {
        if (images.length >= 5) break;
        final bytes = await f.readAsBytes();
        if (bytes.length > 3 * 1024 * 1024) {
          setState(() => error = 'Each photograph must be at most 3 MB.');
          continue;
        }
        if (mounted)
          setState(
            () => images.add({'name': f.name, 'data': base64Encode(bytes)}),
          );
      }
    } catch (e) {
      if (mounted)
        setState(() => error = 'Unable to select image: ' + e.toString());
    }
  }

  Future<void> submit() async {
    if (!(key.currentState?.validate() ?? false)) return;
    setState(() {
      saving = true;
      error = '';
    });
    final out = <String, dynamic>{...widget.fixed};
    for (final f in widget.fields) {
      var v = f.options != null
          ? (selected[f.key] ?? '')
          : controls[f.key]!.text.trim();
      out[f.key] = f.num
          ? double.tryParse(v)
          : f.key == 'active'
          ? v == 'true'
          : v;
    }
    if (widget.photos) out['evidence'] = images;
    final problem = await widget.onSave(out);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        saving = false;
        error = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Text(
      widget.title,
      style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
    ),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 490),
      child: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 13),
                    child: f.options != null
                        ? DropdownButtonFormField<String>(
                            isExpanded: true,
                            value: f.options!.containsKey(selected[f.key])
                                ? selected[f.key]
                                : null,
                            decoration: InputDecoration(
                              labelText: f.label + (f.required ? ' *' : ''),
                            ),
                            items: f.options!.entries
                                .map(
                                  (x) => DropdownMenuItem(
                                    value: x.key,
                                    child: Text(
                                      x.value,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: saving
                                ? null
                                : (x) =>
                                      setState(() => selected[f.key] = x ?? ''),
                            validator: (v) =>
                                f.required && (v == null || v.isEmpty)
                                ? 'Required'
                                : null,
                          )
                        : TextFormField(
                            controller: controls[f.key],
                            enabled: !saving,
                            obscureText: f.secret,
                            maxLines: f.multi ? 3 : 1,
                            readOnly: f.date,
                            keyboardType: f.num
                                ? const TextInputType.numberWithOptions(
                                    decimal: true,
                                  )
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: f.label + (f.required ? ' *' : ''),
                              suffixIcon: f.date
                                  ? const Icon(Icons.calendar_today_outlined)
                                  : null,
                            ),
                            onTap: f.date
                                ? () async {
                                    final d = await showDatePicker(
                                      context: context,
                                      initialDate:
                                          DateTime.tryParse(
                                            controls[f.key]!.text,
                                          ) ??
                                          DateTime.now(),
                                      firstDate: DateTime(2000),
                                      lastDate: DateTime.now(),
                                    );
                                    if (d != null)
                                      controls[f.key]!.text = d
                                          .toIso8601String()
                                          .substring(0, 10);
                                  }
                                : null,
                            validator: (v) {
                              if (f.required && (v == null || v.trim().isEmpty))
                                return 'Required';
                              if (f.num &&
                                  ((double.tryParse(v ?? '') ?? 0) <= 0))
                                return 'Enter a positive number';
                              return null;
                            },
                          ),
                  ),
                if (widget.photos) ...[
                  const Text(
                    'Supporting photographs (optional, max 5, each at most 3 MB)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: saving ? null : () => pick(false),
                        icon: const Icon(Icons.photo_library),
                        label: const Text('Choose images'),
                      ),
                      OutlinedButton.icon(
                        onPressed: saving ? null : () => pick(true),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Camera'),
                      ),
                    ],
                  ),
                  for (int i = 0; i < images.length; i++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Image.memory(
                        base64Decode(s(images[i]['data'])),
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                      ),
                      title: Text(
                        s(images[i]['name']),
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        onPressed: saving
                            ? null
                            : () => setState(() => images.removeAt(i)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                ],
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: saving ? null : submit,
        child: saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Text('Save record'),
      ),
    ],
  );
}
