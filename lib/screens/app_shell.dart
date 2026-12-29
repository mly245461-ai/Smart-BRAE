import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/reading.dart';
import '../services/mqtt_service.dart';

const pink = Color(0xFFB83280);
const plum = Color(0xFF81245C);

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final mqtt = MqttService();
  SharedPreferences? prefs;
  Reading? latest;
  List<Reading> history = [];
  String status = 'Disconnected';
  int tab = 0;
  bool ar = true, married = false, family = false, examined = false, symptoms = false;
  double threshold = 1.0;
  final name = TextEditingController();
  final email = TextEditingController();
  final age = TextEditingController();
  bool registered = false;

  String t(String a, String e) => ar ? a : e;

  @override
  void initState() {
    super.initState();
    mqtt.onStatus = (s) {
      if (mounted) setState(() => status = s);
    };
    mqtt.onReading = (r) {
      if (mounted) setState(() => addReading(r));
    };
    load();
  }

  @override
  void dispose() {
    mqtt.disconnect();
    super.dispose();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      prefs = p;
      ar = p.getBool('ar') ?? true;
      name.text = p.getString('name') ?? '';
      email.text = p.getString('email') ?? '';
      age.text = p.getString('age') ?? '';
      married = p.getBool('married') ?? false;
      family = p.getBool('family') ?? false;
      examined = p.getBool('examined') ?? false;
      symptoms = p.getBool('symptoms') ?? false;
      threshold = p.getDouble('threshold') ?? 1.0;
      registered = p.getBool('registered') ?? false;
      for (final item in p.getStringList('history') ?? <String>[]) {
        final r = Reading.tryParse(jsonDecode(item));
        if (r != null) history.add(r);
      }
    });
  }

  void addReading(Reading r) {
    latest = r;
    if (history.isNotEmpty && r.time.difference(history.first.time).inSeconds.abs() < 10) return;
    history.insert(0, r);
    if (history.length > 200) history.removeLast();
    prefs?.setStringList('history', history.map((e) => jsonEncode(e.toJson())).toList());
  }

  void save() {
    final years = int.tryParse(age.text);
    if (name.text.trim().isEmpty || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.text.trim()) || years == null || years < 1 || years > 120) {
      toast(t('اكتبي الاسم وبريد صحيح والعمر', 'Enter name, a valid email and age'));
      return;
    }
    final p = prefs!;
    p.setString('name', name.text.trim());
    p.setString('email', email.text.trim());
    p.setString('age', age.text);
    p.setBool('married', married);
    p.setBool('family', family);
    p.setBool('examined', examined);
    p.setBool('symptoms', symptoms);
    p.setDouble('threshold', threshold);
    p.setBool('registered', true);
    setState(() => registered = true);
    toast(t('تم الحفظ', 'Saved'));
  }

  void toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  List<String> advice() {
    final years = int.tryParse(age.text) ?? 0;
    return [
      if (symptoms) t('عندك أعراض: راجعي طبيباً قريباً مهما كانت القراءات', 'You have symptoms: see a doctor soon, whatever the readings show'),
      if (family) t('تاريخ عائلي: ناقشي مع طبيبك متى تبدئين الفحص', 'Family history: ask your doctor when to start screening'),
      if (years >= 40) t('اسألي طبيبك عن الماموغرام الدوري', 'Ask your doctor about regular mammograms'),
      if (years < 40) t('تعرفي على شكل ثديك الطبيعي وانتبهي لأي تغير', 'Know what is normal for you and watch for changes'),
      if (!examined) t('لم تفحصي من قبل: يفيدك فحص سريري', 'No exam yet: a clinical breast exam is worthwhile'),
    ];
  }

  List<String> alertsFor(Reading r) => [
        if (r.difference >= threshold) t('فرق حرارة ${r.difference.toStringAsFixed(2)}°: أعيدي القياس، وإن تكرر راجعي طبيباً', 'Difference ${r.difference.toStringAsFixed(2)}°: measure again; if it repeats, see a doctor'),
        if (r.sensorFault) t('حساس مفصول', 'Sensor fault'),
        if (r.batteryPercent != null && r.batteryPercent! < 20) t('البطارية منخفضة', 'Low battery'),
        if (r.motion) t('حركة أثناء القياس', 'Motion during reading'),
      ];

  String stamp(DateTime d) => '${d.day}/${d.month}  ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  String deg(double? v) => v == null ? '--' : '${v.toStringAsFixed(1)}°';

  Widget box(Widget child) => Card(color: Colors.white, margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(16), child: child));

  Widget tile(String label, String value, IconData icon) => Expanded(
      child: box(Column(children: [
        Icon(icon, color: pink),
        Text(value, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: plum)),
        Text(label),
      ])));

  Widget home() => ListView(padding: const EdgeInsets.all(16), children: [
        Text('${t('مرحباً', 'Hello')} ${name.text} 🎀', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: plum)),
        const SizedBox(height: 12),
        Row(children: [tile(t('اليسار', 'Left'), deg(latest?.left), Icons.thermostat), tile(t('اليمين', 'Right'), deg(latest?.right), Icons.thermostat)]),
        Row(children: [tile('ΔT', deg(latest?.difference), Icons.compare_arrows), tile(t('البطارية', 'Battery'), latest?.batteryPercent == null ? '--' : '${latest!.batteryPercent}%', Icons.battery_std)]),
        Row(children: [tile(t('الجو', 'Ambient'), deg(latest?.ambient), Icons.wb_sunny_outlined), tile(t('الرطوبة', 'Humidity'), latest == null ? '--' : '${latest!.humidity.round()}%', Icons.water_drop_outlined)]),
        if (advice().isNotEmpty)
          box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final a in advice()) Text('• $a')])),
        Row(children: [
          Expanded(child: FilledButton.tonalIcon(onPressed: () => open(Assistant(state: this)), icon: const Icon(Icons.smart_toy_outlined), label: Text(t('المساعد', 'Assistant')))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton.tonalIcon(onPressed: () => open(reference()), icon: const Icon(Icons.menu_book_outlined), label: Text(t('المرجع', 'Guide')))),
        ]),
      ]);

  Widget historyPage() => ListView(padding: const EdgeInsets.all(16), children: [
        if (history.isEmpty) Center(child: Text(t('لا توجد قراءات', 'No readings yet'))),
        if (history.length > 1) ...[
          box(SizedBox(height: 180, child: CustomPaint(size: Size.infinite, painter: Chart(history.take(30).toList().reversed.toList())))),
          Text(t('وردي: اليسار  •  بنفسجي: اليمين', 'Pink: left  •  Purple: right'), textAlign: TextAlign.center),
        ],
        for (final r in history)
          box(Text('${stamp(r.time)}   ${t('ي', 'L')} ${deg(r.left)}   ${t('م', 'R')} ${deg(r.right)}   ΔT ${deg(r.difference)}')),
      ]);

  Widget alertsPage() {
    final items = [for (final r in history) for (final a in alertsFor(r)) '${stamp(r.time)}\n$a'];
    return ListView(padding: const EdgeInsets.all(16), children: [
      if (items.isEmpty) Center(child: Text(t('لا توجد تنبيهات', 'No alerts'))),
      for (final i in items) box(Text(i)),
    ]);
  }

  Widget field(TextEditingController c, String label, [TextInputType? type]) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(controller: c, keyboardType: type, decoration: InputDecoration(labelText: label, filled: true, fillColor: Colors.white, border: const OutlineInputBorder())));

  Widget toggle(String label, bool value, void Function(bool) set) =>
      SwitchListTile(title: Text(label), value: value, onChanged: (v) => setState(() => set(v)));

  Widget profile() {
    final online = mqtt.isConnected;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<bool>(
        segments: const [ButtonSegment(value: true, label: Text('العربية')), ButtonSegment(value: false, label: Text('English'))],
        selected: {ar},
        onSelectionChanged: (s) => setState(() {
          ar = s.first;
          prefs?.setBool('ar', ar);
        }),
      ),
      const SizedBox(height: 14),
      if (registered) ...[
        FilledButton.icon(
          onPressed: status == 'Connecting...' ? null : () => online ? mqtt.disconnect() : mqtt.connect(),
          icon: Icon(online ? Icons.link_off : Icons.wifi),
          label: Text(online ? t('قطع الاتصال', 'Disconnect') : t('اتصال بالجهاز', 'Connect device')),
        ),
        Center(child: Text(status)),
        const SizedBox(height: 14),
      ],
      field(name, t('الاسم', 'Name')),
      field(email, t('البريد الإلكتروني', 'Email'), TextInputType.emailAddress),
      field(age, t('العمر', 'Age'), TextInputType.number),
      toggle(t('متزوجة', 'Married'), married, (v) => married = v),
      toggle(t('سرطان ثدي في العائلة', 'Breast cancer in family'), family, (v) => family = v),
      toggle(t('فحصتي الثدي من قبل', 'Had a breast exam before'), examined, (v) => examined = v),
      toggle(t('كتلة أو إفرازات أو تغير بالجلد', 'Lump, discharge or skin change'), symptoms, (v) => symptoms = v),
      Text('${t('حد التنبيه التجريبي', 'Experimental alert limit')}: ${threshold.toStringAsFixed(1)}°'),
      Slider(value: threshold, min: 0.5, max: 3, divisions: 25, onChanged: (v) => setState(() => threshold = v)),
      FilledButton(onPressed: save, child: Text(registered ? t('حفظ', 'Save') : t('ابدأ', 'Start'))),
    ]);
  }

  Widget page(String title, Widget body) => Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(appBar: AppBar(title: Text(title), centerTitle: true), body: SafeArea(child: body)));

  void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));

  Widget reference() => page(t('المرجع الطبي', 'Medical guide'), ListView(padding: const EdgeInsets.all(16), children: [
        for (final s in [
          t('علامات تستدعي الطبيب: كتلة، إفرازات من الحلمة، انكماش أو تغير في الجلد أو الشكل.', 'See a doctor for: a lump, nipple discharge, dimpling, or changes in skin or shape.'),
          t('الماموغرام هو الفحص الأساسي للكشف المبكر. العمر والتكرار يحددهما طبيبك.', 'Mammography is the main screening test. Your doctor advises when and how often.'),
          t('القياس الحراري لا يشخص السرطان ولا يغني عن الماموغرام. القراءة الطبيعية لا تنفي المرض.', 'Thermal readings cannot diagnose cancer or replace mammography. A normal reading does not rule it out.'),
        ]) box(Text(s)),
      ]));

  @override
  Widget build(BuildContext context) {
    if (prefs == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!registered) return page('Smart-BR 🎀', profile());
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: const Text('Smart-BR', style: TextStyle(color: plum, fontWeight: FontWeight.bold)), centerTitle: true,
            actions: [Icon(mqtt.isConnected ? Icons.wifi : Icons.wifi_off, color: pink), const SizedBox(width: 16)]),
        body: [home, alertsPage, historyPage, profile][tab](),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: [
            NavigationDestination(icon: const Icon(Icons.home_outlined), label: t('الرئيسية', 'Home')),
            NavigationDestination(icon: const Icon(Icons.notifications_outlined), label: t('التنبيهات', 'Alerts')),
            NavigationDestination(icon: const Icon(Icons.show_chart), label: t('السجل', 'History')),
            NavigationDestination(icon: const Icon(Icons.person_outline), label: t('ملفي', 'Profile')),
          ],
        ),
      ),
    );
  }
}

class Assistant extends StatefulWidget {
  final _AppShellState state;
  const Assistant({super.key, required this.state});
  @override
  State<Assistant> createState() => _AssistantState();
}

class _AssistantState extends State<Assistant> {
  String answer = '';

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final r = s.latest;
    final questions = {
      s.t('ما معنى قراءتي؟', 'What does my reading mean?'): r == null
          ? s.t('لا توجد قراءة بعد.', 'No reading yet.')
          : s.alertsFor(r).isEmpty
              ? s.t('لا تنبيه على آخر قراءة. هذا لا ينفي وجود مشكلة.', 'No alert on the last reading. This does not rule out a problem.')
              : s.alertsFor(r).join('\n'),
      s.t('ما هو فرق الحرارة؟', 'What is ΔT?'): s.t('الفرق بين متوسط حرارة الجانبين. له أسباب كثيرة وليس تشخيصاً.', 'The gap between the two sides. It has many causes and is not a diagnosis.'),
      s.t('كيف أقيس صح؟', 'How do I measure well?'): s.t('اجلسي بهدوء 15 دقيقة في غرفة معتدلة ولا تتحركي أثناء القياس.', 'Rest 15 minutes in a mild room and keep still while measuring.'),
      s.t('متى أراجع الطبيب؟', 'When should I see a doctor?'): s.t('عند أي كتلة أو تغير، أو إذا تكرر التنبيه.', 'For any lump or change, or if alerts repeat.'),
    };
    return s.page(s.t('المساعد الذكي', 'Assistant'), ListView(padding: const EdgeInsets.all(16), children: [
      for (final q in questions.entries)
        OutlinedButton(onPressed: () => setState(() => answer = q.value), child: Text(q.key)),
      if (answer.isNotEmpty) s.box(Text(answer)),
    ]));
  }
}

class Chart extends CustomPainter {
  final List<Reading> data;
  Chart(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final all = [for (final r in data) ...[r.left, r.right]];
    final low = all.reduce((a, b) => a < b ? a : b) - 0.2;
    final high = all.reduce((a, b) => a > b ? a : b) + 0.2;
    void line(double Function(Reading) value, Color color) {
      final path = Path();
      for (var i = 0; i < data.length; i++) {
        final x = size.width * i / (data.length - 1);
        final y = size.height * (1 - (value(data[i]) - low) / (high - low));
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 3);
    }

    for (final v in [low, high]) {
      final label = TextPainter(text: TextSpan(text: v.toStringAsFixed(1), style: const TextStyle(color: Colors.black54, fontSize: 11)), textDirection: TextDirection.ltr)..layout();
      label.paint(canvas, Offset(0, v == high ? 0 : size.height - label.height));
    }
    line((r) => r.left, pink);
    line((r) => r.right, Colors.deepPurple);
  }

  @override
  bool shouldRepaint(Chart old) => true;
}
