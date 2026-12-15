// Cheque Print - chek par naam, tareekh, rakam (ank + shabd) print karne wala app.
//
// Kaise kaam karta hai:
//  1. Poora cheque (sirf kaale akshar) Flutter canvas par banta hai -> isse Hindi/English
//     dono sahi shape me aate hain (koi font file nahi chahiye).
//  2. Woh high-resolution image PDF me jaati hai, PDF ka size = asli cheque ka size (mm).
//  3. PDF Android ke system print dialog se jaata hai -> koi bhi printer (WiFi/USB/Mopria/
//     HP/Epson/Canon/Brother...) chalega, alag driver nahi chahiye.
//  4. Sirf kaala text hota hai, cheque ka design print nahi hota, isliye colour printer par
//     bhi sirf kaali syahi lagti hai (print dialog me "Black & white" chunein).

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Settings (sab naap mm me)
// ---------------------------------------------------------------------------

const kDefaults = <String, double>{
  'w': 202, 'h': 92, // cheque ka size
  'offX': 0, 'offY': 0, // sab kuch ek saath khiskane ke liye
  'a4': 0, 'a4X': 5, 'a4Y': 10, // A4 mode
  'boxed': 1, 'dateX': 150, 'dateY': 6, 'dateSize': 11, 'dateGap': 5,
  'payX': 30, 'payY': 20, 'paySize': 11,
  'wordsX': 30, 'wordsY': 29, 'wordsSize': 10, 'wordsW': 120,
  'amtX': 150, 'amtY': 36, 'amtSize': 12, 'rupee': 1,
  'crossX': 12, 'crossY': 12,
};

class Cfg extends ChangeNotifier {
  Map<String, Map<String, double>> profiles = {};
  String active = 'Default';
  late SharedPreferences _p;

  Map<String, double> get _cur => profiles[active]!;
  double operator [](String k) => _cur[k] ?? kDefaults[k]!;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    final raw = _p.getString('profiles');
    if (raw != null) {
      try {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        profiles = m.map((n, d) => MapEntry(
            n,
            (d as Map<String, dynamic>)
                .map((k, x) => MapEntry(k, (x as num).toDouble()))));
      } catch (_) {
        profiles = {};
      }
    }
    if (profiles.isEmpty) profiles['Default'] = <String, double>{};
    active = _p.getString('active') ?? profiles.keys.first;
    if (!profiles.containsKey(active)) active = profiles.keys.first;
  }

  void _save() {
    _p.setString('profiles', jsonEncode(profiles));
    _p.setString('active', active);
    notifyListeners();
  }

  void set(String k, double x) {
    _cur[k] = x;
    _save();
  }

  bool addProfile(String name) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return false;
    // Profile names are unique ignoring letter case and surrounding spaces.
    final duplicate = profiles.keys.any(
      (existing) => existing.trim().toLowerCase() == cleanName.toLowerCase(),
    );
    if (duplicate) return false;

    // Copy the current calibration without modifying the existing profile.
    final copy = Map<String, double>.of(_cur);
    profiles[cleanName] = copy;
    active = cleanName;
    _save();
    return true;
  }

  void deleteActive() {
    if (profiles.length < 2) return;
    profiles.remove(active);
    active = profiles.keys.first;
    _save();
  }

  void select(String name) {
    active = name;
    _save();
  }
}

// ---------------------------------------------------------------------------
// Cheque ka data + rakam shabdon me
// ---------------------------------------------------------------------------

String two(int n) => n.toString().padLeft(2, '0');

(int, int)? splitAmount(String s) {
  // Strict validation: never silently truncate paise or accept malformed commas.
  final t = s.trim();
  if (t.isEmpty) return null;

  final parts = t.split('.');
  if (parts.length > 2) return null;

  final whole = parts.first;
  final validPlain = RegExp(r'^[0-9]+$').hasMatch(whole);
  final validIndianGrouped =
      RegExp(r'^[0-9]{1,2}(?:,[0-9]{2})*,[0-9]{3}$').hasMatch(whole);
  if (!validPlain && !validIndianGrouped) return null;

  var paiseText = '0';
  if (parts.length == 2) {
    // A decimal point must be followed by one or two digits.
    if (!RegExp(r'^[0-9]{1,2}$').hasMatch(parts[1])) return null;
    paiseText = parts[1].padRight(2, '0');
  }

  final r = int.tryParse(whole.replaceAll(',', ''));
  final p = int.tryParse(paiseText);
  if (r == null || p == null) return null;

  // Keep the supported amount range within the Indian number-word formatter.
  if (r > 999999999999) return null;
  if (r == 0 && p == 0) return null;
  return (r, p);
}

String inr(int n) {
  final s = n.toString();
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '${groups.join(',')},$last3';
}

const _on = [
  '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
  'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
  'Seventeen', 'Eighteen', 'Nineteen'
];
const _tn = [
  '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty',
  'Ninety'
];

String _en99(int n) {
  if (n < 20) return _on[n];
  final u = n % 10;
  return u == 0 ? _tn[n ~/ 10] : '${_tn[n ~/ 10]} ${_on[u]}';
}

String _en999(int n) {
  final h = n ~/ 100, r = n % 100;
  final p = <String>[];
  if (h > 0) p.add('${_on[h]} Hundred');
  if (r > 0) p.add(_en99(r));
  return p.join(' ');
}

String enWords(int n) {
  if (n == 0) return 'Zero';
  final p = <String>[];
  final cr = n ~/ 10000000;
  if (cr > 0) p.add('${enWords(cr)} Crore');
  final lk = (n % 10000000) ~/ 100000;
  if (lk > 0) p.add('${_en99(lk)} Lakh');
  final th = (n % 100000) ~/ 1000;
  if (th > 0) p.add('${_en99(th)} Thousand');
  final r = n % 1000;
  if (r > 0) p.add(_en999(r));
  return p.join(' ');
}

const _hi = [
  'शून्य', 'एक', 'दो', 'तीन', 'चार', 'पाँच', 'छह', 'सात', 'आठ', 'नौ', //
  'दस', 'ग्यारह', 'बारह', 'तेरह', 'चौदह', 'पंद्रह', 'सोलह', 'सत्रह', 'अठारह',
  'उन्नीस', //
  'बीस', 'इक्कीस', 'बाईस', 'तेईस', 'चौबीस', 'पच्चीस', 'छब्बीस', 'सत्ताईस',
  'अट्ठाईस', 'उनतीस', //
  'तीस', 'इकतीस', 'बत्तीस', 'तैंतीस', 'चौंतीस', 'पैंतीस', 'छत्तीस', 'सैंतीस',
  'अड़तीस', 'उनतालीस', //
  'चालीस', 'इकतालीस', 'बयालीस', 'तैंतालीस', 'चौवालीस', 'पैंतालीस', 'छियालीस',
  'सैंतालीस', 'अड़तालीस', 'उनचास', //
  'पचास', 'इक्यावन', 'बावन', 'तिरपन', 'चौवन', 'पचपन', 'छप्पन', 'सत्तावन',
  'अट्ठावन', 'उनसठ', //
  'साठ', 'इकसठ', 'बासठ', 'तिरसठ', 'चौंसठ', 'पैंसठ', 'छियासठ', 'सड़सठ',
  'अड़सठ', 'उनहत्तर', //
  'सत्तर', 'इकहत्तर', 'बहत्तर', 'तिहत्तर', 'चौहत्तर', 'पचहत्तर', 'छिहत्तर',
  'सतहत्तर', 'अठहत्तर', 'उनासी', //
  'अस्सी', 'इक्यासी', 'बयासी', 'तिरासी', 'चौरासी', 'पचासी', 'छियासी',
  'सत्तासी', 'अट्ठासी', 'नवासी', //
  'नब्बे', 'इक्यानवे', 'बानवे', 'तिरानवे', 'चौरानवे', 'पंचानवे', 'छियानवे',
  'सत्तानवे', 'अट्ठानवे', 'निन्यानवे',
];

String hiWords(int n) {
  if (n == 0) return _hi[0];
  final p = <String>[];
  final cr = n ~/ 10000000;
  if (cr > 0) p.add('${hiWords(cr)} करोड़');
  final lk = (n % 10000000) ~/ 100000;
  if (lk > 0) p.add('${_hi[lk]} लाख');
  final th = (n % 100000) ~/ 1000;
  if (th > 0) p.add('${_hi[th]} हज़ार');
  final h = (n % 1000) ~/ 100;
  if (h > 0) p.add('${_hi[h]} सौ');
  final r = n % 100;
  if (r > 0) p.add(_hi[r]);
  return p.join(' ');
}

String amountWords(int r, int p, bool hindi) {
  if (hindi) {
    if (r == 0) return '${hiWords(p)} पैसे मात्र';
    var s = '${hiWords(r)} रुपये';
    if (p > 0) s += ' और ${hiWords(p)} पैसे';
    return '$s मात्र';
  }
  if (r == 0) return '${enWords(p)} Paise Only';
  var s = 'Rupees ${enWords(r)}';
  if (p > 0) s += ' and ${enWords(p)} Paise';
  return '$s Only';
}

class Data {
  String payee = '';
  String amount = '';
  DateTime date = DateTime.now();
  bool hindi = false;
  bool cross = true;
  String crossText = 'A/c Payee';

  Data();

  factory Data.sample() {
    final d = Data();
    d.payee = 'SAMPLE PAYEE NAME';
    d.amount = '12345.50';
    return d;
  }

  (int, int)? get parsed => splitAmount(amount);

  String get words {
    final a = parsed;
    return a == null ? '' : amountWords(a.$1, a.$2, hindi);
  }

  String figures(bool rupee) {
    final a = parsed;
    if (a == null) return '';
    final sym = rupee ? '₹ ' : '';
    final paise = a.$2 > 0 ? '.${two(a.$2)}' : '';
    return '$sym${inr(a.$1)}$paise/-';
  }
}

// ---------------------------------------------------------------------------
// Cheque ki drawing (preview + print dono yahi use karte hain)
// k = pixels per mm
// ---------------------------------------------------------------------------

TextPainter _tp(String s, double pt, double k,
    {double? maxW,
    FontWeight w = FontWeight.w500,
    Color color = Colors.black}) {
  final t = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        color: color,
        fontSize: pt * 0.3528 * k,
        fontWeight: w,
        height: 1.3,
      ),
    ),
    textDirection: TextDirection.ltr,
  );
  t.layout(maxWidth: maxW == null ? double.infinity : maxW * k);
  return t;
}

void _guides(Canvas cv, double k, double W, double H) {
  final thin = Paint()
    ..color = Colors.black45
    ..strokeWidth = 0.1 * k
    ..style = PaintingStyle.stroke;
  final bold = Paint()
    ..color = Colors.black
    ..strokeWidth = 0.3 * k
    ..style = PaintingStyle.stroke;
  for (var x = 10.0; x < W; x += 10) {
    cv.drawLine(Offset(x * k, 0), Offset(x * k, H * k), thin);
  }
  for (var y = 10.0; y < H; y += 10) {
    cv.drawLine(Offset(0, y * k), Offset(W * k, y * k), thin);
  }
  cv.drawRect(Rect.fromLTWH(0, 0, W * k, H * k), bold);
  for (var x = 20.0; x < W; x += 20) {
    _tp(x.toInt().toString(), 6, k, color: Colors.black54)
        .paint(cv, Offset((x + 0.5) * k, 0.5 * k));
  }
  for (var y = 20.0; y < H; y += 20) {
    _tp(y.toInt().toString(), 6, k, color: Colors.black54)
        .paint(cv, Offset(0.5 * k, (y + 0.5) * k));
  }
}

void paintCheque(Canvas cv, double k, Cfg c, Data d, {bool test = false}) {
  final W = c['w'], H = c['h'];
  cv.drawRect(Rect.fromLTWH(0, 0, W * k, H * k), Paint()..color = Colors.white);
  if (test) _guides(cv, k, W, H);

  final ox = c['offX'], oy = c['offY'];

  void put(String s, double x, double y, double pt, {double? maxW}) {
    if (s.isEmpty) return;
    _tp(s, pt, k, maxW: maxW).paint(cv, Offset((x + ox) * k, (y + oy) * k));
  }

  // Tareekh
  final dt = d.date;
  if (c['boxed'] == 1) {
    final ds = '${two(dt.day)}${two(dt.month)}${dt.year}';
    final gap = c['dateGap'];
    for (var i = 0; i < ds.length; i++) {
      final t = _tp(ds[i], c['dateSize'], k);
      t.paint(
          cv,
          Offset((c['dateX'] + ox + i * gap) * k + (gap * k - t.width) / 2,
              (c['dateY'] + oy) * k));
    }
  } else {
    put('${two(dt.day)}-${two(dt.month)}-${dt.year}', c['dateX'], c['dateY'],
        c['dateSize']);
  }

  // Payee, shabd, ank
  put(d.payee.trim(), c['payX'], c['payY'], c['paySize']);
  put(d.words, c['wordsX'], c['wordsY'], c['wordsSize'], maxW: c['wordsW']);
  put(d.figures(c['rupee'] == 1), c['amtX'], c['amtY'], c['amtSize']);

  // A/c Payee crossing
  if (d.cross && d.crossText.trim().isNotEmpty) {
    cv.save();
    cv.translate((c['crossX'] + ox) * k, (c['crossY'] + oy) * k);
    cv.rotate(-0.45);
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = 0.3 * k
      ..style = PaintingStyle.stroke;
    final t = _tp(d.crossText.trim(), 9, k);
    final wd = t.width + 4 * k;
    cv.drawLine(Offset.zero, Offset(wd, 0), p);
    cv.drawLine(Offset(0, 6.5 * k), Offset(wd, 6.5 * k), p);
    t.paint(cv, Offset(2 * k, 6.5 * k / 2 - t.height / 2));
    cv.restore();
  }
}

class ChequePainter extends CustomPainter {
  final Cfg c;
  final Data d;
  final bool test;
  ChequePainter(this.c, this.d, {this.test = false});

  @override
  void paint(Canvas canvas, Size size) {
    paintCheque(canvas, size.width / c['w'], c, d, test: test);
  }

  @override
  bool shouldRepaint(covariant ChequePainter old) => true;
}

Future<Uint8List> renderPng(Cfg c, Data d,
    {bool test = false, double dpi = 400}) async {
  final k = dpi / 25.4;
  final w = (c['w'] * k).round(), h = (c['h'] * k).round();
  final rec = ui.PictureRecorder();
  final canvas =
      Canvas(rec, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
  paintCheque(canvas, k, c, d, test: test);
  final img = await rec.endRecording().toImage(w, h);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

PdfPageFormat pageFormatFor(Cfg c) {
  if (c['a4'] == 1) {
    return PdfPageFormat(PdfPageFormat.a4.width, PdfPageFormat.a4.height,
        marginAll: 0);
  }
  return PdfPageFormat(c['w'] * PdfPageFormat.mm, c['h'] * PdfPageFormat.mm,
      marginAll: 0);
}

Future<Uint8List> makePdf(Uint8List png, Cfg c) async {
  final doc = pw.Document();
  final img = pw.MemoryImage(png);
  final mm = PdfPageFormat.mm;
  final cw = c['w'] * mm, ch = c['h'] * mm;
  final fmt = pageFormatFor(c);
  if (c['a4'] == 1) {
    doc.addPage(pw.Page(
      pageFormat: fmt,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.SizedBox(
        width: fmt.width,
        height: fmt.height,
        child: pw.Stack(children: [
          pw.Positioned(
            left: c['a4X'] * mm,
            top: c['a4Y'] * mm,
            child: pw.Image(img, width: cw, height: ch, fit: pw.BoxFit.fill),
          ),
        ]),
      ),
    ));
  } else {
    doc.addPage(pw.Page(
      pageFormat: fmt,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Image(img, fit: pw.BoxFit.fill),
    ));
  }
  return doc.save();
}

// ---------------------------------------------------------------------------
// UI
// ---------------------------------------------------------------------------

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cfg = Cfg();
  await cfg.load();
  runApp(App(cfg: cfg));
}

class App extends StatelessWidget {
  final Cfg cfg;
  const App({super.key, required this.cfg});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cheque Print',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: Home(cfg: cfg),
    );
  }
}

class Home extends StatefulWidget {
  final Cfg cfg;
  const Home({super.key, required this.cfg});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final d = Data();
  bool busy = false;
  Cfg get c => widget.cfg;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickDate() async {
    final p = await showDatePicker(
      context: context,
      initialDate: d.date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (p != null) setState(() => d.date = p);
  }

  Future<void> _print({required bool test}) async {
    if (!test) {
      if (d.payee.trim().isEmpty) return _snack('पाने वाले का नाम भरिए');
      if (d.parsed == null) return _snack('सही रकम भरिए');
    }
    setState(() => busy = true);
    try {
      final data = test ? Data.sample() : d;
      final png = await renderPng(c, data, test: test);
      final pdf = await makePdf(png, c);
      await Printing.layoutPdf(
        name: test ? 'Cheque test' : 'Cheque',
        format: pageFormatFor(c),
        dynamicLayout: false,
        onLayout: (_) async => pdf,
      );
    } catch (e) {
      _snack('Print नहीं हो पाया: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final w = d.words;
        return Scaffold(
          appBar: AppBar(
            title: const Text('चेक प्रिंट'),
            actions: [
              IconButton(
                icon: const Icon(Icons.tune),
                tooltip: 'Calibration / सेटिंग',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => SettingsPage(cfg: c)),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AspectRatio(
                aspectRatio: c['w'] / c['h'],
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.black26),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 6)
                    ],
                  ),
                  child: CustomPaint(painter: ChequePainter(c, d)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text('प्रोफ़ाइल: ${c.active}',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              TextField(
                decoration: const InputDecoration(
                    labelText: 'पाने वाले का नाम (Payee)',
                    border: OutlineInputBorder()),
                textCapitalization: TextCapitalization.words,
                onChanged: (v) => setState(() => d.payee = v),
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(
                    labelText: 'रकम (₹)', border: OutlineInputBorder()),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))
                ],
                onChanged: (v) => setState(() => d.amount = v),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    'तारीख: ${two(d.date.day)}-${two(d.date.month)}-${d.date.year}'),
                trailing: const Icon(Icons.calendar_month),
                onTap: _pickDate,
              ),
              Row(
                children: [
                  const Text('शब्दों में: '),
                  const SizedBox(width: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('English')),
                      ButtonSegment(value: true, label: Text('हिंदी')),
                    ],
                    selected: {d.hindi},
                    onSelectionChanged: (s) =>
                        setState(() => d.hindi = s.first),
                  ),
                ],
              ),
              if (w.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(w, style: Theme.of(context).textTheme.bodyMedium),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('A/c Payee (क्रॉस)'),
                value: d.cross,
                onChanged: (v) => setState(() => d.cross = v),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: busy ? null : () => _print(test: false),
                icon: const Icon(Icons.print),
                label: const Text('चेक प्रिंट करें'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: busy ? null : () => _print(test: true),
                icon: const Icon(Icons.grid_on),
                label: const Text('टेस्ट प्रिंट (सादे काग़ज़ पर)'),
              ),
              const SizedBox(height: 8),
              Text(
                'Print dialog में: Colour = Black & white, Scale = 100% / Actual size, '
                'Paper = Custom/Cheque size चुनें। रंगीन printer में भी सिर्फ़ काली स्याही लगेगी।',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Settings / Calibration
// ---------------------------------------------------------------------------

class _NumRow extends StatelessWidget {
  final String label;
  final double value;
  final double step;
  final ValueChanged<double> onChanged;
  const _NumRow(
      {required this.label,
      required this.value,
      required this.step,
      required this.onChanged});

  double _r(double x) => (x * 10).round() / 10;

  Future<void> _type(BuildContext context) async {
    final t = TextEditingController(text: value.toStringAsFixed(1));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(
          controller: t,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('रद्द')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, double.tryParse(t.text)),
              child: const Text('ठीक')),
        ],
      ),
    );
    if (v != null) onChanged(_r(v));
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: () => onChanged(_r(value - step))),
          InkWell(
            onTap: () => _type(context),
            child: SizedBox(
              width: 56,
              child: Text(value.toStringAsFixed(1),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => onChanged(_r(value + step))),
        ],
      ),
    );
  }
}

Future<void> _newProfile(BuildContext context, Cfg cfg) async {
  final t = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('नई प्रोफ़ाइल (बैंक / printer का नाम)'),
      content: TextField(controller: t, autofocus: true),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('रद्द')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, t.text.trim()),
            child: const Text('बनाएँ')),
      ],
    ),
  );
  if (name != null && name.trim().isNotEmpty) {
    final created = cfg.addProfile(name);
    if (!created && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('इस नाम की प्रोफ़ाइल पहले से मौजूद है')),
      );
    }
  }
}

class SettingsPage extends StatelessWidget {
  final Cfg cfg;
  const SettingsPage({super.key, required this.cfg});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cfg,
      builder: (context, _) {
        final sample = Data.sample();

        Widget n(String label, String key, {double step = 0.5}) => _NumRow(
              label: label,
              value: cfg[key],
              step: step,
              onChanged: (x) => cfg.set(key, x),
            );
        Widget sw(String label, String key) => SwitchListTile(
              dense: true,
              title: Text(label),
              value: cfg[key] == 1,
              onChanged: (x) => cfg.set(key, x ? 1 : 0),
            );
        Widget h(String t) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(t, style: Theme.of(context).textTheme.titleSmall),
            );

        return Scaffold(
          appBar: AppBar(title: const Text('Calibration / सेटिंग')),
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: AspectRatio(
                  aspectRatio: cfg['w'] / cfg['h'],
                  child: DecoratedBox(
                    decoration:
                        BoxDecoration(border: Border.all(color: Colors.black26)),
                    child: CustomPaint(
                        painter: ChequePainter(cfg, sample, test: true)),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    h('प्रोफ़ाइल (हर बैंक / printer की अलग सेटिंग)'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: DropdownButton<String>(
                              isExpanded: true,
                              value: cfg.active,
                              items: cfg.profiles.keys
                                  .map((e) => DropdownMenuItem(
                                      value: e, child: Text(e)))
                                  .toList(),
                              onChanged: (x) {
                                if (x != null) cfg.select(x);
                              },
                            ),
                          ),
                          IconButton(
                              icon: const Icon(Icons.add),
                              tooltip: 'नई प्रोफ़ाइल',
                              onPressed: () => _newProfile(context, cfg)),
                          IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'यह प्रोफ़ाइल हटाएँ',
                              onPressed: cfg.deleteActive),
                        ],
                      ),
                    ),
                    h('काग़ज़'),
                    sw('A4 काग़ज़ पर print (चेक A4 पर चिपका/रखा हो)', 'a4'),
                    if (cfg['a4'] == 1) ...[
                      n('A4 पर चेक: बाएँ से (mm)', 'a4X'),
                      n('A4 पर चेक: ऊपर से (mm)', 'a4Y'),
                    ],
                    n('चेक की चौड़ाई (mm)', 'w', step: 1),
                    n('चेक की ऊँचाई (mm)', 'h', step: 1),
                    h('सब कुछ एक साथ खिसकाएँ'),
                    n('दाएँ ← → बाएँ (mm)', 'offX'),
                    n('नीचे ↓ ऊपर ↑ (mm)', 'offY'),
                    h('तारीख'),
                    sw('हर अंक अलग डिब्बे में (DDMMYYYY)', 'boxed'),
                    n('बाएँ से (mm)', 'dateX'),
                    n('ऊपर से (mm)', 'dateY'),
                    n('अक्षर का साइज़ (pt)', 'dateSize'),
                    n('अंकों के बीच दूरी (mm)', 'dateGap', step: 0.1),
                    h('पाने वाले का नाम'),
                    n('बाएँ से (mm)', 'payX'),
                    n('ऊपर से (mm)', 'payY'),
                    n('अक्षर का साइज़ (pt)', 'paySize'),
                    h('रकम शब्दों में'),
                    n('बाएँ से (mm)', 'wordsX'),
                    n('ऊपर से (mm)', 'wordsY'),
                    n('अक्षर का साइज़ (pt)', 'wordsSize'),
                    n('लाइन की चौड़ाई (mm)', 'wordsW', step: 1),
                    h('रकम अंकों में'),
                    sw('₹ चिह्न छापें', 'rupee'),
                    n('बाएँ से (mm)', 'amtX'),
                    n('ऊपर से (mm)', 'amtY'),
                    n('अक्षर का साइज़ (pt)', 'amtSize'),
                    h('A/c Payee क्रॉस'),
                    n('बाएँ से (mm)', 'crossX'),
                    n('ऊपर से (mm)', 'crossY'),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
