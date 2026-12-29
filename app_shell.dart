import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/reading.dart';
import '../services/mqtt_service.dart';

const blue = Color(0xFF3B8FD4);
const navy = Color(0xFF17446B);
const sky = Color(0xFFE3F2FD);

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
  bool registered = false, editing = false;
  DateTime? lastSeen;
  Timer? ticker;

  bool get live => mqtt.isConnected && lastSeen != null && DateTime.now().difference(lastSeen!).inSeconds < 12;

  String get link => live
      ? t('الجهاز يرسل قراءات', 'Device is sending')
      : mqtt.isConnected
          ? t('متصل بالسيرفر، في انتظار الجهاز', 'Server connected, waiting for device')
          : status.startsWith('Connecting') || status.startsWith('Reconnecting')
              ? t('جاري الاتصال...', 'Connecting...')
              : status == 'Disconnected'
                  ? t('غير متصل', 'Not connected')
                  : t('تعذر الاتصال، تأكدي من الإنترنت', 'Connection failed, check internet');

  String t(String a, String e) => ar ? a : e;

  @override
  void initState() {
    super.initState();
    mqtt.onStatus = (s) {
      if (mounted) setState(() => status = s);
    };
    mqtt.onReading = (r) {
      if (mounted) {
        setState(() {
          lastSeen = DateTime.now();
          addReading(r);
        });
        notify(r);
      }
    };
    ticker = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) setState(() {});
    });
    load();
  }

  @override
  void dispose() {
    ticker?.cancel();
    mqtt.onStatus = null;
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

  int notified = 0;
  bool dialogOpen = false;

  // 2 = alert, 1 = watch, 0 = normal
  int severity(Reading r) => r.level == 2 || r.level == 4 || r.difference >= threshold ? 2 : (r.level == 1 || r.level == 3 ? 1 : 0);

  Future<void> notify(Reading r) async {
    final now = severity(r);
    final rose = now > notified;
    notified = now;
    if (!rose || !registered || dialogOpen) return;
    dialogOpen = true;
    showDialog(
      context: context,
      builder: (c) => Directionality(
        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          icon: Icon(Icons.notifications_active, color: now == 2 ? Colors.orange : blue, size: 40),
          title: Text(now == 2 ? t('تنبيه', 'Alert') : t('للمتابعة', 'Keep watching')),
          content: Text(explain(r)),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(t('فهمت', 'OK')))],
        ),
      ),
    ).then((_) => dialogOpen = false);
    SystemSound.play(SystemSoundType.alert);
    for (var i = 0; i < (now == 2 ? 3 : 1); i++) {
      await HapticFeedback.vibrate();
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }

  String explain(Reading r) {
    final extra = symptoms ? t('\n\nوبما إنك ذكرتي أعراض، راجعي الطبيب قريباً حتى لو القراءة طبيعية.', '\n\nYou reported symptoms, so see a doctor soon even if readings look normal.') : '';
    String text;
    if (r.sensorFault) {
      text = t('في حساس ما قاعد يقرا صح. تأكدي إن الجهاز لابس كويس وأعيدي القياس.', 'A sensor is not reading properly. Check the fit and measure again.');
    } else if (r.level == 4) {
      text = t('الحرارة عالية شديد. ممكن تكون حمى أو التهاب. قيسي حرارة جسمك وراجعي طبيباً اليوم، خصوصاً لو في ألم أو احمرار.', 'Temperature is very high, possibly fever or infection. Check your body temperature and see a doctor today, especially with pain or redness.');
    } else if (severity(r) == 2) {
      text = t('في جهة أدفأ من التانية. ما تخافي، دا ما معناه مرض أكيد. ممكن يكون بسبب الدورة، الرضاعة، التهاب، ضغط على جهة واحدة، أو حساس ما ملامس كويس. ارتاحي 15 دقيقة وأعيدي القياس، ولو اتكرر راجعي الطبيب خلال يومين.', 'One side is warmer. Don\'t panic: this does not mean disease. Causes include your cycle, breastfeeding, inflammation, pressure on one side or a loose sensor. Rest 15 minutes and measure again; if it repeats, see a doctor within two days.');
    } else if (r.level == 3) {
      text = t('الحرارة مرتفعة في الجهتين. غالباً بسبب الجو الحار، الحركة، الدورة، لبس ضيق أو حمى. ما تخافي، ارتاحي في مكان معتدل وأعيدي القياس. لو استمرت أو معاها تعب أو ألم راجعي الطبيب.', 'Both sides are warmer, often from heat, activity, your cycle, tight clothing or fever. Rest somewhere mild and measure again. If it lasts, or you feel unwell or have pain, see a doctor.');
    } else if (r.level == 1) {
      text = t('في فرق بسيط بين الجهتين. ما مقلق براه، بس تابعي وأعيدي القياس بعدين.', 'There is a small difference between sides. On its own it is not worrying; measure again later.');
    } else {
      text = t('القراءة ما فيها تنبيه والجهتين متقاربتين. دا ما بيغني عن الفحص، فانتبهي لأي تغير.', 'No alert and both sides are close. This does not replace an exam, so watch for changes.');
    }
    return text + extra;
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
    setState(() {
      registered = true;
      editing = false;
    });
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
        if (r.level == 1) t('الجهاز: راقبي المنطقة رقم ${r.spot}', 'Device: keep watching spot ${r.spot}'),
        if (r.level == 2) t('الجهاز: فرق مستمر في المنطقة ${r.spot}، راجعي طبيباً خلال 48 ساعة', 'Device: persistent difference at spot ${r.spot}, see a doctor within 48 hours'),
        if (r.level == 3) t('الجهاز: ارتفاع في الجانبين', 'Device: both sides raised'),
        if (r.level == 4) t('الجهاز: حرارة مرتفعة جداً، راجعي طبيباً', 'Device: very high temperature, see a doctor'),
        if (r.difference >= threshold) t('فرق حرارة ${r.difference.toStringAsFixed(2)}°: أعيدي القياس، وإن تكرر راجعي طبيباً', 'Difference ${r.difference.toStringAsFixed(2)}°: measure again; if it repeats, see a doctor'),
        if (r.sensorFault) t('حساس مفصول', 'Sensor fault'),
        if (r.batteryPercent != null && r.batteryPercent! < 20) t('البطارية منخفضة', 'Low battery'),
        if (r.motion) t('حركة أثناء القياس', 'Motion during reading'),
      ];

  String stamp(DateTime d) => '${d.day}/${d.month}  ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  String deg(double? v) => v == null ? '--' : '${v.toStringAsFixed(1)}°';

  Widget box(Widget child, [Color color = Colors.white]) => Card(
      color: color,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: sky)),
      child: Padding(padding: const EdgeInsets.all(16), child: child));

  Widget tile(String label, String value, IconData icon, [double size = 20]) => Expanded(
      child: box(Column(children: [
        Icon(icon, color: blue),
        const SizedBox(height: 6),
        Text(value, textDirection: TextDirection.ltr, style: TextStyle(fontSize: size, fontWeight: FontWeight.bold, color: navy)),
        Text(label, style: const TextStyle(color: Colors.black54)),
      ])));

  Widget home() {
    final high = latest != null && latest!.difference >= threshold;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: const LinearGradient(colors: [blue, Color(0xFF6FB7EC)])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${t('مرحباً', 'Hello')} ${name.text}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 8),
          ActionChip(avatar: Icon(Icons.circle, size: 12, color: live ? Colors.green : Colors.grey), label: Text(link), onPressed: () => setState(() => tab = 3)),
        ]),
      ),
      Row(children: [tile(t('اليسار', 'Left'), deg(latest?.left), Icons.thermostat, 34), const SizedBox(width: 8), tile(t('اليمين', 'Right'), deg(latest?.right), Icons.thermostat, 34)]),
      box(
          Column(children: [
            Text(t('فرق الحرارة ΔT', 'Difference ΔT'), style: const TextStyle(color: Colors.black54)),
            Text(deg(latest?.difference), textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: navy)),
            Text(latest == null ? t('لا توجد قراءة بعد', 'No reading yet') : high ? t('أعلى من حد التنبيه', 'Above the alert limit') : t('تحت حد التنبيه', 'Below the alert limit')),
          ]),
          high ? const Color(0xFFFFF3E0) : sky),
      Row(children: [
        tile(t('الجو', 'Ambient'), deg(latest?.ambient), Icons.wb_sunny_outlined),
        const SizedBox(width: 8),
        tile(t('الرطوبة', 'Humidity'), latest == null ? '--' : '${latest!.humidity.round()}%', Icons.water_drop_outlined),
        const SizedBox(width: 8),
        tile(t('البطارية', 'Battery'), latest?.batteryPercent == null ? '--' : '${latest!.batteryPercent}%', Icons.battery_std),
      ]),
      box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t('نصائح ليك', 'Tips for you'), style: const TextStyle(fontWeight: FontWeight.bold, color: navy)),
        for (final a in advice()) Text('• $a'),
      ])),
      Row(children: [
        Expanded(child: FilledButton.tonalIcon(onPressed: () => open(Assistant(state: this)), icon: const Icon(Icons.smart_toy_outlined), label: Text(t('المساعد', 'Assistant')))),
        const SizedBox(width: 10),
        Expanded(child: FilledButton.tonalIcon(onPressed: () => open(reference()), icon: const Icon(Icons.menu_book_outlined), label: Text(t('المرجع', 'Guide')))),
      ]),
    ]);
  }

  Widget historyPage() => ListView(padding: const EdgeInsets.all(16), children: [
        if (history.isEmpty) Center(child: Text(t('لا توجد قراءات', 'No readings yet'))),
        if (history.length > 1) ...[
          box(SizedBox(height: 180, child: CustomPaint(size: Size.infinite, painter: Chart(history.take(30).toList().reversed.toList())))),
          Text(t('أزرق فاتح: اليسار  •  كحلي: اليمين', 'Light blue: left  •  Navy: right'), textAlign: TextAlign.center),
        ],
        for (final r in history) reading(r),
      ]);

  Widget reading(Reading r) {
    final level = severity(r);
    final color = [Colors.green, Colors.amber.shade800, Colors.deepOrange][level];
    return box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.circle, size: 14, color: color),
        const SizedBox(width: 8),
        Text([t('طبيعية', 'Normal'), t('للمتابعة', 'Watch'), t('تنبيه', 'Alert')][level], style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        const Spacer(),
        Text(stamp(r.time), textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.black54)),
      ]),
      const Divider(),
      Text('${t('اليسار', 'Left')}: ${deg(r.left)}     ${t('اليمين', 'Right')}: ${deg(r.right)}'),
      Text('${t('الفرق', 'Difference')}: ${deg(r.difference)}'),
    ]));
  }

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

  Widget toggle(String label, bool value, void Function(bool) set) => CheckboxListTile(
      title: Text(label), value: value, onChanged: (v) => setState(() => set(v ?? false)));

  Widget language() => SegmentedButton<bool>(
        segments: const [ButtonSegment(value: true, label: Text('العربية')), ButtonSegment(value: false, label: Text('English'))],
        selected: {ar},
        onSelectionChanged: (s) => setState(() {
          ar = s.first;
          prefs?.setBool('ar', ar);
        }),
      );

  Widget form() => ListView(padding: const EdgeInsets.all(20), children: [
        language(),
        const SizedBox(height: 16),
        const Icon(Icons.monitor_heart_outlined, size: 64, color: blue),
        Center(child: Text(t('عرفينا بنفسك', 'Tell us about you'), style: const TextStyle(fontSize: 22, color: navy))),
        const SizedBox(height: 16),
        field(name, t('الاسم', 'Name')),
        field(email, t('البريد الإلكتروني', 'Email'), TextInputType.emailAddress),
        field(age, t('العمر', 'Age'), TextInputType.number),
        box(Column(children: [
          Text(t('علّمي على ما ينطبق عليك', 'Tick what applies to you')),
          toggle(t('متزوجة', 'Married'), married, (v) => married = v),
          toggle(t('سرطان ثدي في العائلة', 'Breast cancer in family'), family, (v) => family = v),
          toggle(t('فحصتي الثدي من قبل', 'Had a breast exam before'), examined, (v) => examined = v),
          toggle(t('كتلة أو إفرازات أو تغير بالجلد', 'Lump, discharge or skin change'), symptoms, (v) => symptoms = v),
        ])),
        if (editing) ...[
          Text('${t('حد التنبيه التجريبي', 'Experimental alert limit')}: ${threshold.toStringAsFixed(1)}°'),
          Slider(value: threshold, min: 0.5, max: 3, divisions: 25, onChanged: (v) => setState(() => threshold = v)),
        ],
        FilledButton(onPressed: save, child: Text(editing ? t('حفظ', 'Save') : t('ابدأ', 'Start'))),
      ]);

  Widget profile() {
    final online = mqtt.isConnected;
    return ListView(padding: const EdgeInsets.all(16), children: [
      box(Column(children: [
        const CircleAvatar(radius: 36, backgroundColor: sky, child: Icon(Icons.person, size: 40, color: blue)),
        const SizedBox(height: 8),
        Text(name.text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy)),
        Text(email.text),
        Text('${t('العمر', 'Age')}: ${age.text}'),
        TextButton.icon(onPressed: () => setState(() => editing = true), icon: const Icon(Icons.edit), label: Text(t('تعديل بياناتي', 'Edit my details'))),
      ])),
      box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(link, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: status == 'Connecting...' ? null : () => online ? mqtt.disconnect() : mqtt.connect(),
          icon: Icon(online ? Icons.link_off : Icons.wifi),
          label: Text(online ? t('قطع الاتصال', 'Disconnect') : t('اتصال بالجهاز', 'Connect device')),
        ),
      ])),
      language(),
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
    if (!registered || editing) return page('Smart-BR', form());
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: const Text('Smart-BR', style: TextStyle(color: navy, fontWeight: FontWeight.bold)), centerTitle: true,
            actions: [Icon(mqtt.isConnected ? Icons.wifi : Icons.wifi_off, color: blue), const SizedBox(width: 16)]),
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
    final r = s.latest ?? (s.history.isEmpty ? null : s.history.first);
    final questions = {
      s.t('ما معنى قراءتي؟', 'What does my reading mean?'): r == null ? s.t('لا توجد قراءة بعد. وصّلي الجهاز أولاً.', 'No reading yet. Connect the device first.') : s.explain(r),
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
    line((r) => r.left, blue);
    line((r) => r.right, navy);
  }

  @override
  bool shouldRepaint(Chart old) => true;
}
