import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ───────────────────────── رنگ‌ها ─────────────────────────
const kInk = Color(0xFF1B2A41); // سرمه‌ای تیره
const kPaper = Color(0xFFF2F5F7); // پس‌زمینه
const kGreen = Color(0xFF14866D); // طلبکار (او به شما بدهکار است)
const kRed = Color(0xFFC8493A); // بدهکار (شما به او بدهکارید)

// ───────────────────────── ابزارها ─────────────────────────
const _en = '0123456789';
const _fa = '۰۱۲۳۴۵۶۷۸۹';

String toFa(String s) {
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(_en[i], _fa[i]);
  }
  return s;
}

String fromFa(String s) {
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(_fa[i], _en[i]);
  }
  // ارقام عربی
  const ar = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(ar[i], _en[i]);
  }
  return s;
}

String money(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write('٬');
    buf.write(s[i]);
  }
  return toFa(buf.toString());
}

String faDate(DateTime d) {
  final j = Jalali.fromDateTime(d);
  return toFa(
      '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}');
}

// ───────────────────────── مدل‌ها ─────────────────────────
/// given = پرداخت به او (او بدهکارتر می‌شود)
/// received = دریافت از او (بدهی او کم می‌شود)
enum TxType { given, received }

class Txn {
  final String id;
  final int amount;
  final TxType type;
  final String note;
  final DateTime date;

  Txn({
    required this.id,
    required this.amount,
    required this.type,
    required this.note,
    required this.date,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'type': type.name,
        'note': note,
        'date': date.toIso8601String(),
      };

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
        id: j['id'],
        amount: j['amount'],
        type: j['type'] == 'given' ? TxType.given : TxType.received,
        note: j['note'] ?? '',
        date: DateTime.parse(j['date']),
      );
}

class Person {
  final String id;
  String name;
  String phone;
  final List<Txn> txns;

  Person({
    required this.id,
    required this.name,
    this.phone = '',
    List<Txn>? txns,
  }) : txns = txns ?? [];

  /// مثبت: او به شما بدهکار است — منفی: شما به او بدهکارید
  int get balance => txns.fold(
      0, (s, t) => s + (t.type == TxType.given ? t.amount : -t.amount));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'txns': txns.map((e) => e.toJson()).toList(),
      };

  factory Person.fromJson(Map<String, dynamic> j) => Person(
        id: j['id'],
        name: j['name'],
        phone: j['phone'] ?? '',
        txns: (j['txns'] as List)
            .map((e) => Txn.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

// ───────────────────────── ذخیره‌سازی ─────────────────────────
class Store extends ChangeNotifier {
  static const _key = 'ledger_v1';
  final List<Person> people = [];
  bool loaded = false;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null) {
      final list = jsonDecode(raw) as List;
      people
        ..clear()
        ..addAll(
            list.map((e) => Person.fromJson(Map<String, dynamic>.from(e))));
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(people.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  String _id() => DateTime.now().microsecondsSinceEpoch.toString();

  Future<void> addPerson(String name, String phone) async {
    people.add(Person(id: _id(), name: name, phone: phone));
    await _save();
  }

  Future<void> editPerson(Person p, String name, String phone) async {
    p.name = name;
    p.phone = phone;
    await _save();
  }

  Future<void> deletePerson(Person p) async {
    people.remove(p);
    await _save();
  }

  Future<void> addTxn(Person p, int amount, TxType type, String note,
      DateTime date) async {
    p.txns.add(Txn(
        id: _id(), amount: amount, type: type, note: note, date: date));
    p.txns.sort((a, b) => b.date.compareTo(a.date));
    await _save();
  }

  Future<void> deleteTxn(Person p, Txn t) async {
    p.txns.remove(t);
    await _save();
  }

  int get totalOwedToMe => people.fold(0, (s, p) => s + (p.balance > 0 ? p.balance : 0));
  int get totalIOwe => people.fold(0, (s, p) => s + (p.balance < 0 ? -p.balance : 0));
}

final store = Store();

// ───────────────────────── برنامه ─────────────────────────
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  runApp(const LedgerApp());
}

class LedgerApp extends StatelessWidget {
  const LedgerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'حساب و کتاب',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kInk, primary: kInk),
        scaffoldBackgroundColor: kPaper,
        appBarTheme: const AppBarTheme(
          backgroundColor: kInk,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const HomePage(),
    );
  }
}

// ───────────────────────── صفحه اصلی ─────────────────────────
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final people = [...store.people]
          ..sort((a, b) => b.balance.abs().compareTo(a.balance.abs()));
        return Scaffold(
          appBar: AppBar(
            title: const Text('حساب و کتاب',
                style: TextStyle(fontWeight: FontWeight.bold)),
            centerTitle: false,
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: kInk,
            foregroundColor: Colors.white,
            onPressed: () => showPersonSheet(context),
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('حساب جدید'),
          ),
          body: Column(
            children: [
              _Summary(),
              Expanded(
                child: people.isEmpty
                    ? const _Empty()
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        itemCount: people.length,
                        itemBuilder: (_, i) => _PersonTile(person: people[i]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Summary extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      decoration: const BoxDecoration(
        color: kInk,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SumBox(
              label: 'طلب شما',
              value: store.totalOwedToMe,
              color: const Color(0xFF5FD3B3),
            ),
          ),
          Container(width: 1, height: 44, color: Colors.white24),
          Expanded(
            child: _SumBox(
              label: 'بدهی شما',
              value: store.totalIOwe,
              color: const Color(0xFFFF9C8F),
            ),
          ),
        ],
      ),
    );
  }
}

class _SumBox extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  const _SumBox(
      {required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 6),
        Text(money(value),
            style: TextStyle(
                color: color, fontSize: 24, fontWeight: FontWeight.bold)),
        const Text('تومان',
            style: TextStyle(color: Colors.white54, fontSize: 11)),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_rounded, size: 64, color: Colors.black26),
            SizedBox(height: 12),
            Text('هنوز حسابی ثبت نشده',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            SizedBox(height: 6),
            Text('با دکمه «حساب جدید» اولین نفر را اضافه کنید.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  final Person person;
  const _PersonTile({required this.person});

  @override
  Widget build(BuildContext context) {
    final b = person.balance;
    final color = b > 0 ? kGreen : (b < 0 ? kRed : Colors.black45);
    final status = b > 0
        ? 'بدهکار به شما'
        : (b < 0 ? 'طلبکار از شما' : 'تسویه');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => PersonPage(person: person)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: color.withOpacity(0.12),
                  child: Text(
                    person.name.trim().isEmpty ? '?' : person.name.trim()[0],
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 18),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(person.name,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('${toFa(person.txns.length.toString())} تراکنش',
                          style: const TextStyle(
                              color: Colors.black45, fontSize: 12)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(money(b),
                        style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
                    Text(status, style: TextStyle(color: color, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── صفحه جزئیات شخص ─────────────────────────
class PersonPage extends StatelessWidget {
  final Person person;
  const PersonPage({super.key, required this.person});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final b = person.balance;
        final color = b > 0
            ? const Color(0xFF5FD3B3)
            : (b < 0 ? const Color(0xFFFF9C8F) : Colors.white);
        final status = b > 0
            ? '${person.name} به شما بدهکار است'
            : (b < 0 ? 'شما به ${person.name} بدهکارید' : 'حساب تسویه است');
        return Scaffold(
          appBar: AppBar(
            title: Text(person.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => showPersonSheet(context, person: person),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final ok = await confirm(context, 'حذف حساب',
                      'حساب «${person.name}» با همه تراکنش‌هایش حذف شود؟');
                  if (ok && context.mounted) {
                    await store.deletePerson(person);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
              ),
            ],
          ),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
                decoration: const BoxDecoration(
                  color: kInk,
                  borderRadius:
                      BorderRadius.vertical(bottom: Radius.circular(28)),
                ),
                child: Column(
                  children: [
                    Text(status,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 14)),
                    const SizedBox(height: 8),
                    Text('${money(b)} تومان',
                        style: TextStyle(
                            color: color,
                            fontSize: 32,
                            fontWeight: FontWeight.bold)),
                    if (person.phone.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(toFa(person.phone),
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12)),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: person.txns.isEmpty
                    ? const Center(
                        child: Text('هنوز تراکنشی ثبت نشده',
                            style: TextStyle(color: Colors.black54)))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                        itemCount: person.txns.length,
                        itemBuilder: (_, i) =>
                            _TxnTile(person: person, txn: person.txns[i]),
                      ),
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kRed,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () =>
                          showTxnSheet(context, person, TxType.given),
                      icon: const Icon(Icons.north_east),
                      label: const Text('پرداخت به او'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: kGreen,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () =>
                          showTxnSheet(context, person, TxType.received),
                      icon: const Icon(Icons.south_west),
                      label: const Text('دریافت از او'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TxnTile extends StatelessWidget {
  final Person person;
  final Txn txn;
  const _TxnTile({required this.person, required this.txn});

  @override
  Widget build(BuildContext context) {
    final given = txn.type == TxType.given;
    final color = given ? kRed : kGreen;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onLongPress: () async {
            final ok = await confirm(
                context, 'حذف تراکنش', 'این تراکنش حذف شود؟');
            if (ok) await store.deleteTxn(person, txn);
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(given ? Icons.north_east : Icons.south_west,
                      color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(given ? 'پرداخت به او' : 'دریافت از او',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14)),
                      if (txn.note.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(txn.note,
                            style: const TextStyle(
                                color: Colors.black54, fontSize: 13)),
                      ],
                      const SizedBox(height: 4),
                      Text(faDate(txn.date),
                          style: const TextStyle(
                              color: Colors.black38, fontSize: 12)),
                    ],
                  ),
                ),
                Text(money(txn.amount),
                    style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── فرم‌ها ─────────────────────────
Future<bool> confirm(BuildContext context, String title, String body) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف', style: TextStyle(color: kRed))),
        ],
      ),
    ),
  );
  return r ?? false;
}

void showPersonSheet(BuildContext context, {Person? person}) {
  final name = TextEditingController(text: person?.name ?? '');
  final phone = TextEditingController(text: person?.phone ?? '');
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPaper,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(person == null ? 'حساب جدید' : 'ویرایش حساب',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'نام'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration:
                  const InputDecoration(labelText: 'شماره تماس (اختیاری)'),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kInk,
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: () async {
                final n = name.text.trim();
                if (n.isEmpty) return;
                if (person == null) {
                  await store.addPerson(n, phone.text.trim());
                } else {
                  await store.editPerson(person, n, phone.text.trim());
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('ذخیره'),
            ),
          ],
        ),
      ),
    ),
  );
}

void showTxnSheet(BuildContext context, Person person, TxType type) {
  final amount = TextEditingController();
  final note = TextEditingController();
  var date = DateTime.now();
  final given = type == TxType.given;
  final color = given ? kRed : kGreen;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPaper,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(given ? 'پرداخت به ${person.name}' : 'دریافت از ${person.name}',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: color)),
              const SizedBox(height: 16),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'مبلغ', suffixText: 'تومان'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'توضیحات'),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () async {
                  final d = await showDatePicker(
                    context: ctx,
                    initialDate: date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => date = d);
                },
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_outlined, size: 18),
                      const SizedBox(width: 10),
                      Text('تاریخ: ${faDate(date)}'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: color,
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: () async {
                  final v = int.tryParse(
                      fromFa(amount.text).replaceAll(RegExp(r'[^0-9]'), ''));
                  if (v == null || v <= 0) return;
                  await store.addTxn(person, v, type, note.text.trim(), date);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('ثبت'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
