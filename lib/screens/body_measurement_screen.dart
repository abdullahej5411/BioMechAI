import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart';
import '../utils/app_theme.dart';

/// Module 6: Body Measurement & Transformation Tracking
class BodyMeasurementScreen extends StatefulWidget {
  const BodyMeasurementScreen({Key? key}) : super(key: key);
  @override
  State<BodyMeasurementScreen> createState() => _BodyMeasurementScreenState();
}

class _BodyMeasurementScreenState extends State<BodyMeasurementScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isSaving = false;
  List<Map<String, dynamic>> _history = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadHistory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid = auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('body_measurements')
          .orderBy('recordedAt', descending: true)
          .limit(20).get();
      setState(() {
        _history = snap.docs.map((d) => d.data()).toList();
        _isLoading = false;
        if (_history.isNotEmpty) {
          _weightCtrl.text = (_history.first['weightKg'] ?? '').toString();
          _heightCtrl.text = (_history.first['heightCm'] ?? '').toString();
        } else {
          final user = auth.currentUser;
          if (user != null) {
            if (user.weightKg > 0) _weightCtrl.text = user.weightKg.toStringAsFixed(1);
            if (user.heightCm > 0) _heightCtrl.text = user.heightCm.toStringAsFixed(0);
          }
        }
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  double _computeBMI(double w, double h) {
    if (h <= 0) return 0;
    final hm = h / 100.0;
    return w / (hm * hm);
  }

  String _bmiCategory(double bmi) {
    if (bmi <= 0) return '—';
    if (bmi < 18.5) return 'Underweight';
    if (bmi < 25.0) return 'Normal';
    if (bmi < 30.0) return 'Overweight';
    return 'Obese';
  }

  Color _bmiColor(double bmi) {
    if (bmi <= 0) return AppTheme.muted;
    if (bmi < 18.5) return AppTheme.blue;
    if (bmi < 25.0) return AppTheme.green;
    if (bmi < 30.0) return AppTheme.yellow;
    return AppTheme.red;
  }

  /// Devine formula: ideal weight range (kg) for given height.
  Map<String, double> _idealWeightRange(double heightCm) {
    if (heightCm < 100) return {'min': 0, 'max': 0, 'ideal': 0};
    final inchesOver5ft = (heightCm / 2.54) - 60;
    final ideal = 50.0 + 2.3 * inchesOver5ft.clamp(0, 24);
    return {'min': ideal - 5, 'max': ideal + 5, 'ideal': ideal};
  }

  Future<void> _saveMeasurement() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid = auth.currentUser?.uid;
    if (uid == null) return;
    final weight = double.parse(_weightCtrl.text.trim());
    final height = double.parse(_heightCtrl.text.trim());
    final bmi = _computeBMI(weight, height);
    setState(() => _isSaving = true);
    try {
      final record = {
        'weightKg': weight,
        'heightCm': height,
        'bmi': double.parse(bmi.toStringAsFixed(2)),
        'bmiCategory': _bmiCategory(bmi),
        'recordedAt': Timestamp.fromDate(DateTime.now()),
      };
      await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('body_measurements').add(record);
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'weightKg': weight,
        'heightCm': height,
        'bmi': double.parse(bmi.toStringAsFixed(2)),
      });
      await auth.reloadUser();
      await _loadHistory();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Measurement saved!'), backgroundColor: AppTheme.green));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving: ' + e.toString()), backgroundColor: AppTheme.red));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Body Measurements'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppTheme.blue,
          unselectedLabelColor: AppTheme.muted,
          indicatorColor: AppTheme.blue,
          tabs: const [
            Tab(icon: Icon(Icons.monitor_weight_outlined), text: 'Log Measurement'),
            Tab(icon: Icon(Icons.trending_up), text: 'Progress'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.blue))
          : TabBarView(
              controller: _tabController,
              children: [_buildLogTab(), _buildProgressTab()],
            ),
    );
  }

  // ── TAB 1: Log Measurement ───────────────────────────────────────────────
  Widget _buildLogTab() {
    final weight = double.tryParse(_weightCtrl.text) ?? 0;
    final height = double.tryParse(_heightCtrl.text) ?? 0;
    final bmi = _computeBMI(weight, height);
    final category = _bmiCategory(bmi);
    final bmiColor = _bmiColor(bmi);
    final ideal = height > 0 ? _idealWeightRange(height) : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _card(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('Record Measurement', Icons.edit_note),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: TextFormField(
                    controller: _weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: AppTheme.text),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg)',
                      prefixIcon: Icon(Icons.monitor_weight_outlined, color: AppTheme.blue),
                      suffixText: 'kg',
                    ),
                    validator: (v) {
                      final val = double.tryParse(v ?? '');
                      if (val == null || val < 20 || val > 300) return 'Enter valid weight';
                      return null;
                    },
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: TextFormField(
                    controller: _heightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: AppTheme.text),
                    decoration: const InputDecoration(
                      labelText: 'Height (cm)',
                      prefixIcon: Icon(Icons.height, color: AppTheme.green),
                      suffixText: 'cm',
                    ),
                    validator: (v) {
                      final val = double.tryParse(v ?? '');
                      if (val == null || val < 50 || val > 280) return 'Enter valid height';
                      return null;
                    },
                  )),
                ]),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveMeasurement,
                    icon: _isSaving
                        ? const SizedBox(width: 18, height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.bg))
                        : const Icon(Icons.save_outlined),
                    label: Text(_isSaving ? 'Saving...' : 'Save Measurement'),
                  ),
                ),
              ],
            )),
            if (bmi > 0) ...[
              const SizedBox(height: 16),
              _card(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionTitle('BMI Analysis', Icons.analytics_outlined),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(bmi.toStringAsFixed(1),
                          style: TextStyle(color: bmiColor, fontSize: 48, fontWeight: FontWeight.bold)),
                        Text(category,
                          style: TextStyle(color: bmiColor, fontSize: 18, fontWeight: FontWeight.w600)),
                      ]),
                      SizedBox(width: 80, height: 80, child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CircularProgressIndicator(
                            value: ((bmi - 10) / 30).clamp(0.0, 1.0),
                            strokeWidth: 8,
                            backgroundColor: AppTheme.border,
                            valueColor: AlwaysStoppedAnimation(bmiColor),
                          ),
                          Icon(Icons.person_outline, color: bmiColor, size: 28),
                        ],
                      )),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(height: 12,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      gradient: const LinearGradient(colors: [AppTheme.blue, AppTheme.green, AppTheme.yellow, AppTheme.red]),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    _bmiLabel('Under\n18.5', AppTheme.blue),
                    _bmiLabel('Normal\n18.5-25', AppTheme.green),
                    _bmiLabel('Over\n25-30', AppTheme.yellow),
                    _bmiLabel('Obese\n30+', AppTheme.red),
                  ]),
                ],
              )),
              if (ideal != null && (ideal['ideal'] ?? 0) > 0) ...[
                const SizedBox(height: 16),
                _card(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle('Ideal Weight Range', Icons.flag_outlined),
                    const SizedBox(height: 8),
                    Text('Based on height ' + height.toStringAsFixed(0) + ' cm (Devine Formula)',
                      style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
                    const SizedBox(height: 16),
                    Row(children: [
                      Expanded(child: _metricTile('Min', ideal['min']!.toStringAsFixed(1) + ' kg', AppTheme.blue, Icons.arrow_downward)),
                      const SizedBox(width: 10),
                      Expanded(child: _metricTile('Ideal', ideal['ideal']!.toStringAsFixed(1) + ' kg', AppTheme.green, Icons.stars_outlined)),
                      const SizedBox(width: 10),
                      Expanded(child: _metricTile('Max', ideal['max']!.toStringAsFixed(1) + ' kg', AppTheme.yellow, Icons.arrow_upward)),
                    ]),
                    const SizedBox(height: 12),
                    Builder(builder: (ctx) {
                      final diff = weight - (ideal['ideal'] ?? weight);
                      final ok = diff.abs() < 5;
                      String msg;
                      if (ok) {
                        msg = 'You are within your ideal weight range!';
                      } else if (diff > 0) {
                        msg = 'You are ' + diff.toStringAsFixed(1) + ' kg above your ideal weight.';
                      } else {
                        msg = 'You are ' + (-diff).toStringAsFixed(1) + ' kg below your ideal weight.';
                      }
                      final col = ok ? AppTheme.green : AppTheme.yellow;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: col.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: col.withOpacity(0.4)),
                        ),
                        child: Row(children: [
                          Icon(ok ? Icons.check_circle_outline : Icons.info_outline, color: col, size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(msg, style: TextStyle(color: col, fontSize: 13, fontWeight: FontWeight.w500))),
                        ]),
                      );
                    }),
                  ],
                )),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // ── TAB 2: Progress & History ────────────────────────────────────────────
  Widget _buildProgressTab() {
    if (_history.isEmpty) {
      return const Center(child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.trending_up, size: 64, color: AppTheme.muted),
            SizedBox(height: 16),
            Text('No measurements logged yet.', style: TextStyle(color: AppTheme.muted, fontSize: 16)),
            SizedBox(height: 8),
            Text('Log your first measurement in the Log tab to start tracking progress.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.muted, fontSize: 13)),
          ],
        ),
      ));
    }

    final latest = _history.first;
    final oldest = _history.last;
    final wLatest = ((latest['weightKg'] as num?) ?? 0).toDouble();
    final wOldest = ((oldest['weightKg'] as num?) ?? 0).toDouble();
    final bLatest = ((latest['bmi'] as num?) ?? 0).toDouble();
    final bOldest = ((oldest['bmi'] as num?) ?? 0).toDouble();
    final weightDelta = wLatest - wOldest;
    final bmiDelta = bLatest - bOldest;

    String wDeltaStr;
    if (weightDelta == 0) { wDeltaStr = 'No change'; }
    else if (weightDelta > 0) { wDeltaStr = '+' + weightDelta.toStringAsFixed(1) + ' kg'; }
    else { wDeltaStr = weightDelta.toStringAsFixed(1) + ' kg'; }

    String bDeltaStr;
    if (bmiDelta == 0) { bDeltaStr = 'No change'; }
    else if (bmiDelta > 0) { bDeltaStr = '+' + bmiDelta.toStringAsFixed(2); }
    else { bDeltaStr = bmiDelta.toStringAsFixed(2); }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _card(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Transformation Summary', Icons.compare_arrows),
              const SizedBox(height: 4),
              Text(_history.length.toString() + ' measurement' + (_history.length > 1 ? 's' : '') + ' recorded',
                style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _deltaTile('Weight Change', wDeltaStr,
                  weightDelta < 0 ? AppTheme.green : weightDelta > 0 ? AppTheme.red : AppTheme.muted,
                  weightDelta < 0 ? Icons.trending_down : weightDelta > 0 ? Icons.trending_up : Icons.trending_flat)),
                const SizedBox(width: 12),
                Expanded(child: _deltaTile('BMI Change', bDeltaStr,
                  bmiDelta < 0 ? AppTheme.green : bmiDelta > 0 ? AppTheme.red : AppTheme.muted,
                  bmiDelta < 0 ? Icons.trending_down : bmiDelta > 0 ? Icons.trending_up : Icons.trending_flat)),
              ]),
            ],
          )),
          const SizedBox(height: 16),
          _card(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Weight History', Icons.bar_chart),
              const SizedBox(height: 16),
              _buildWeightChart(),
            ],
          )),
          const SizedBox(height: 16),
          _sectionTitle('Measurement Log', Icons.history),
          const SizedBox(height: 8),
          ..._buildHistoryList(),
        ],
      ),
    );
  }

  List<Widget> _buildHistoryList() {
    return _history.asMap().entries.map((entry) {
      final i = entry.key;
      final record = entry.value;
      final ts = (record['recordedAt'] as Timestamp?)?.toDate();
      final weightKg = ((record['weightKg'] as num?) ?? 0).toDouble();
      final bmi = ((record['bmi'] as num?) ?? 0).toDouble();
      final category = (record['bmiCategory']?.toString()) ?? _bmiCategory(bmi);
      final bmiCol = _bmiColor(bmi);
      String? deltaStr;
      if (i < _history.length - 1) {
        final prev = ((_history[i + 1]['weightKg'] as num?) ?? weightKg).toDouble();
        final d = weightKg - prev;
        if (d.abs() > 0.05) {
          deltaStr = (d > 0 ? '+' : '') + d.toStringAsFixed(1) + ' kg';
        }
      }
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: i == 0 ? AppTheme.blue.withOpacity(0.08) : AppTheme.card2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: i == 0 ? AppTheme.blue.withOpacity(0.3) : AppTheme.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(color: bmiCol.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
              child: Center(child: Text(bmi.toStringAsFixed(1),
                style: TextStyle(color: bmiCol, fontSize: 13, fontWeight: FontWeight.bold))),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text(weightKg.toStringAsFixed(1) + ' kg',
                    style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold)),
                  if (deltaStr != null) ...[
                    const SizedBox(width: 8),
                    Text(deltaStr, style: TextStyle(
                      color: deltaStr.startsWith('+') ? AppTheme.red : AppTheme.green,
                      fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                  if (i == 0) Container(
                    margin: const EdgeInsets.only(left: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.blue.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text('Latest', style: TextStyle(color: AppTheme.blue, fontSize: 11)),
                  ),
                ]),
                Text(category + ' BMI  •  ' + (ts != null ? _fmt(ts) : '—'),
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
              ],
            )),
          ]),
        ),
      );
    }).toList();
  }

  Widget _buildWeightChart() {
    if (_history.length < 2) {
      return const Text('Add 2+ measurements to see the chart.',
        style: TextStyle(color: AppTheme.muted, fontSize: 13));
    }
    final chartData = _history.reversed.take(8).toList();
    final weights = chartData.map((r) => ((r['weightKg'] as num?) ?? 0).toDouble()).toList();
    final minW = weights.reduce((a, b) => a < b ? a : b) - 2;
    final maxW = weights.reduce((a, b) => a > b ? a : b) + 2;
    final range = maxW - minW;
    return SizedBox(
      height: 120,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: chartData.asMap().entries.map((entry) {
          final i = entry.key;
          final w = ((entry.value['weightKg'] as num?) ?? 0).toDouble();
          final ts = (entry.value['recordedAt'] as Timestamp?)?.toDate();
          final hp = range > 0 ? ((w - minW) / range).clamp(0.1, 1.0) : 0.5;
          final isLast = i == chartData.length - 1;
          return Expanded(child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (isLast) Text(w.toStringAsFixed(1),
                style: const TextStyle(color: AppTheme.blue, fontSize: 10, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                height: 80 * hp,
                decoration: BoxDecoration(
                  color: isLast ? AppTheme.blue : AppTheme.blue.withOpacity(0.35),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ),
              const SizedBox(height: 4),
              Text(ts != null ? ts.day.toString() + '/' + ts.month.toString() : '',
                style: const TextStyle(color: AppTheme.muted, fontSize: 9)),
            ],
          ));
        }).toList(),
      ),
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────
  Widget _card({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppTheme.card2,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppTheme.border),
    ),
    child: child,
  );

  Widget _sectionTitle(String t, IconData i) => Row(children: [
    Icon(i, color: AppTheme.blue, size: 18),
    const SizedBox(width: 8),
    Text(t, style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold)),
  ]);

  Widget _metricTile(String label, String value, Color color, IconData icon) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: color.withOpacity(0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withOpacity(0.25)),
    ),
    child: Column(children: [
      Icon(icon, color: color, size: 16),
      const SizedBox(height: 4),
      Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 10), textAlign: TextAlign.center),
    ]),
  );

  Widget _deltaTile(String label, String value, Color color, IconData icon) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withOpacity(0.08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withOpacity(0.25)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 6),
        Expanded(child: Text(value,
          style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.bold),
          overflow: TextOverflow.ellipsis)),
      ]),
      const SizedBox(height: 4),
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
    ]),
  );

  Widget _bmiLabel(String label, Color color) => Text(label,
    textAlign: TextAlign.center,
    style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w500));

  String _fmt(DateTime dt) {
    const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return dt.day.toString() + ' ' + m[dt.month - 1] + ' ' + dt.year.toString().substring(2);
  }
}
