import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import '../providers/auth_provider.dart';
import '../utils/app_theme.dart';

// Module 6: Body Measurement & Transformation Tracking
// TAB 1 - Log Measurement : Manual weight/height entry, BMI gauge, Devine ideal-weight.
// TAB 2 - Progress        : Weight history bar chart + measurement log.
// TAB 3 - Body Scan       : Live camera + MediaPipe pose -> pixel-ruler anthropometry.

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

  // Camera scan state
  CameraController? _camCtrl;
  final PoseDetector _poseDetector = PoseDetector(
    options: PoseDetectorOptions(model: PoseDetectionModel.base, mode: PoseDetectionMode.single),
  );
  bool _cameraReady = false;
  bool _isScanning = false;
  bool _scanDone = false;
  Map<String, double>? _scanResults;
  String _scanStatus = 'Stand 2 m from camera, full body visible, then tap Scan.';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index == 2 && !_cameraReady) _initCamera();
      else if (_tabController.index != 2) _disposeCamera();
    });
    _loadHistory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _disposeCamera();
    _poseDetector.close();
    super.dispose();
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;
    final cam = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );
    final ctrl = CameraController(cam, ResolutionPreset.medium, enableAudio: false);
    try {
      await ctrl.initialize();
      if (mounted) setState(() { _camCtrl = ctrl; _cameraReady = true; });
    } catch (e) { debugPrint('Camera init error: $e'); }
  }

  Future<void> _disposeCamera() async {
    _cameraReady = false;
    final ctrl = _camCtrl;
    _camCtrl = null;
    await ctrl?.dispose();
  }

  Future<void> _runBodyScan() async {
    if (_isScanning || _camCtrl == null || !_cameraReady) return;
    final heightCm = double.tryParse(_heightCtrl.text.trim()) ?? 0;
    if (heightCm < 100 || heightCm > 280) {
      setState(() => _scanStatus = 'Enter your height in the Log tab first!');
      _tabController.animateTo(0);
      return;
    }
    setState(() { _isScanning = true; _scanStatus = 'Scanning... hold still!'; });
    try {
      final xFile = await _camCtrl!.takePicture();
      final inputImage = InputImage.fromFilePath(xFile.path);
      final poses = await _poseDetector.processImage(inputImage);
      if (poses.isEmpty) {
        setState(() { _isScanning = false; _scanStatus = 'No body detected. Make sure your full body is visible.'; });
        return;
      }
      final pose = poses.first;
      final lm = pose.landmarks;
      final nose      = lm[PoseLandmarkType.nose];
      final lShoulder = lm[PoseLandmarkType.leftShoulder];
      final rShoulder = lm[PoseLandmarkType.rightShoulder];
      final lHip      = lm[PoseLandmarkType.leftHip];
      final rHip      = lm[PoseLandmarkType.rightHip];
      final lWrist    = lm[PoseLandmarkType.leftWrist];
      final rWrist    = lm[PoseLandmarkType.rightWrist];
      final lAnkle    = lm[PoseLandmarkType.leftAnkle];
      final rAnkle    = lm[PoseLandmarkType.rightAnkle];
      if (nose == null || lShoulder == null || rShoulder == null || lHip == null || rHip == null || lAnkle == null || rAnkle == null) {
        setState(() { _isScanning = false; _scanStatus = 'Some joints not detected. Step back and try again.'; });
        return;
      }
      final ankleY = (lAnkle.y + rAnkle.y) / 2.0;
      final bodyPx = (ankleY - nose.y).abs();
      if (bodyPx < 10) {
        setState(() { _isScanning = false; _scanStatus = 'Body too small in frame. Step back further.'; });
        return;
      }
      final scale = heightCm / bodyPx;
      final shoulderWidthPx = _dist2D(lShoulder, rShoulder);
      final hipWidthPx      = _dist2D(lHip, rHip);
      final torsoLengthPx   = ((lHip.y + rHip.y) / 2.0 - (lShoulder.y + rShoulder.y) / 2.0).abs();
      final shoulderWidthCm = shoulderWidthPx * scale;
      final hipWidthCm      = hipWidthPx * scale;
      final torsoLengthCm   = torsoLengthPx * scale;
      if (shoulderWidthCm < 25 || shoulderWidthCm > 80 || hipWidthCm < 20 || hipWidthCm > 80) {
        setState(() { _isScanning = false; _scanStatus = 'Measurements out of expected range. Try better lighting.'; });
        return;
      }
      final results = <String, double>{
        'shoulderWidthCm': double.parse(shoulderWidthCm.toStringAsFixed(1)),
        'hipWidthCm':      double.parse(hipWidthCm.toStringAsFixed(1)),
        'torsoLengthCm':   double.parse(torsoLengthCm.toStringAsFixed(1)),
      };
      if (lWrist != null && rWrist != null) {
        results['armSpanCm'] = double.parse((_dist2D(lWrist, rWrist) * scale).toStringAsFixed(1));
      }
      setState(() { _isScanning = false; _scanDone = true; _scanResults = results; _scanStatus = 'Scan complete! Review and tap Save.'; });
    } catch (e) {
      setState(() { _isScanning = false; _scanStatus = 'Error: ${e.toString().substring(0, min(80, e.toString().length))}'; });
    }
  }

  double _dist2D(PoseLandmark a, PoseLandmark b) {
    final dx = a.x - b.x; final dy = a.y - b.y;
    return sqrt(dx * dx + dy * dy);
  }

  Future<void> _saveScanResults() async {
    if (_scanResults == null) return;
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid  = auth.currentUser?.uid;
    if (uid == null) return;
    setState(() => _isSaving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).collection('body_scan_measurements').add({
        ..._scanResults!,
        'heightCm':   double.tryParse(_heightCtrl.text.trim()) ?? 0,
        'recordedAt': Timestamp.fromDate(DateTime.now()),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Body scan saved!'), backgroundColor: AppTheme.green));
        setState(() { _scanDone = false; _scanResults = null; _scanStatus = 'Stand 2 m from camera, full body visible, then tap Scan.'; });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save error: $e'), backgroundColor: AppTheme.red));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _loadHistory() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid  = auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final snap = await FirebaseFirestore.instance.collection('users').doc(uid).collection('body_measurements').orderBy('recordedAt', descending: true).limit(20).get();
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
    } catch (e) { setState(() => _isLoading = false); }
  }

  double _computeBMI(double w, double h) { if (h <= 0) return 0; final hm = h / 100.0; return w / (hm * hm); }
  String _bmiCategory(double bmi) { if (bmi <= 0) return '-'; if (bmi < 18.5) return 'Underweight'; if (bmi < 25.0) return 'Normal'; if (bmi < 30.0) return 'Overweight'; return 'Obese'; }
  Color _bmiColor(double bmi) { if (bmi <= 0) return AppTheme.muted; if (bmi < 18.5) return AppTheme.blue; if (bmi < 25.0) return AppTheme.green; if (bmi < 30.0) return AppTheme.yellow; return AppTheme.red; }
  Map<String, double> _idealWeightRange(double h) { if (h < 100) return {'min': 0, 'max': 0, 'ideal': 0}; final io = (h / 2.54) - 60; final ideal = 50.0 + 2.3 * io.clamp(0, 24); return {'min': ideal - 5, 'max': ideal + 5, 'ideal': ideal}; }

  Future<void> _saveMeasurement() async {
    if (!_formKey.currentState!.validate()) return;
    final auth   = Provider.of<AuthProvider>(context, listen: false);
    final uid    = auth.currentUser?.uid;
    if (uid == null) return;
    final weight = double.parse(_weightCtrl.text.trim());
    final height = double.parse(_heightCtrl.text.trim());
    final bmi    = _computeBMI(weight, height);
    setState(() => _isSaving = true);
    try {
      final record = { 'weightKg': weight, 'heightCm': height, 'bmi': double.parse(bmi.toStringAsFixed(2)), 'bmiCategory': _bmiCategory(bmi), 'recordedAt': Timestamp.fromDate(DateTime.now()) };
      await FirebaseFirestore.instance.collection('users').doc(uid).collection('body_measurements').add(record);
      await FirebaseFirestore.instance.collection('users').doc(uid).update({'weightKg': weight, 'heightCm': height, 'bmi': double.parse(bmi.toStringAsFixed(2))});
      await auth.reloadUser();
      await _loadHistory();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Measurement saved!'), backgroundColor: AppTheme.green));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error saving: $e'), backgroundColor: AppTheme.red));
    } finally { if (mounted) setState(() => _isSaving = false); }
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
            Tab(icon: Icon(Icons.monitor_weight_outlined), text: 'Log'),
            Tab(icon: Icon(Icons.trending_up), text: 'Progress'),
            Tab(icon: Icon(Icons.camera_alt_outlined), text: 'Body Scan'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.blue))
          : TabBarView(controller: _tabController, children: [_buildLogTab(), _buildProgressTab(), _buildScanTab()]),
    );
  }

  Widget _buildLogTab() {
    final weight = double.tryParse(_weightCtrl.text) ?? 0;
    final height = double.tryParse(_heightCtrl.text) ?? 0;
    final bmi    = _computeBMI(weight, height);
    final bmiColor = _bmiColor(bmi);
    final ideal  = height > 0 ? _idealWeightRange(height) : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Record Measurement', Icons.edit_note),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: TextFormField(
                controller: _weightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: AppTheme.text),
                decoration: const InputDecoration(labelText: 'Weight (kg)', prefixIcon: Icon(Icons.monitor_weight_outlined, color: AppTheme.blue), suffixText: 'kg'),
                validator: (v) { final val = double.tryParse(v ?? ''); if (val == null || val < 20 || val > 300) return 'Enter valid weight'; return null; },
              )),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(
                controller: _heightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: AppTheme.text),
                decoration: const InputDecoration(labelText: 'Height (cm)', prefixIcon: Icon(Icons.height, color: AppTheme.green), suffixText: 'cm'),
                validator: (v) { final val = double.tryParse(v ?? ''); if (val == null || val < 50 || val > 280) return 'Enter valid height'; return null; },
              )),
            ]),
            const SizedBox(height: 20),
            SizedBox(width: double.infinity, child: ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveMeasurement,
              icon: _isSaving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.bg)) : const Icon(Icons.save_outlined),
              label: Text(_isSaving ? 'Saving...' : 'Save Measurement'),
            )),
          ])),
          if (bmi > 0) ...[
            const SizedBox(height: 16),
            _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionTitle('BMI Analysis', Icons.analytics_outlined),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(bmi.toStringAsFixed(1), style: TextStyle(color: bmiColor, fontSize: 48, fontWeight: FontWeight.bold)),
                  Text(_bmiCategory(bmi), style: TextStyle(color: bmiColor, fontSize: 18, fontWeight: FontWeight.w600)),
                ]),
                SizedBox(width: 80, height: 80, child: Stack(alignment: Alignment.center, children: [
                  CircularProgressIndicator(value: ((bmi - 10) / 30).clamp(0.0, 1.0), strokeWidth: 8, backgroundColor: AppTheme.border, valueColor: AlwaysStoppedAnimation(bmiColor)),
                  Icon(Icons.person_outline, color: bmiColor, size: 28),
                ])),
              ]),
              const SizedBox(height: 16),
              Container(height: 12, decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: const LinearGradient(colors: [AppTheme.blue, AppTheme.green, AppTheme.yellow, AppTheme.red]))),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _bmiLabel('Under\n18.5', AppTheme.blue),
                _bmiLabel('Normal\n18.5-25', AppTheme.green),
                _bmiLabel('Over\n25-30', AppTheme.yellow),
                _bmiLabel('Obese\n30+', AppTheme.red),
              ]),
            ])),
            if (ideal != null && (ideal['ideal'] ?? 0) > 0) ...[
              const SizedBox(height: 16),
              _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _sectionTitle('Ideal Weight Range', Icons.flag_outlined),
                const SizedBox(height: 8),
                Text('Based on height ${height.toStringAsFixed(0)} cm (Devine Formula)', style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _metricTile('Min', '${ideal['min']!.toStringAsFixed(1)} kg', AppTheme.blue, Icons.arrow_downward)),
                  const SizedBox(width: 8),
                  Expanded(child: _metricTile('Ideal', '${ideal['ideal']!.toStringAsFixed(1)} kg', AppTheme.green, Icons.check_circle_outline)),
                  const SizedBox(width: 8),
                  Expanded(child: _metricTile('Max', '${ideal['max']!.toStringAsFixed(1)} kg', AppTheme.yellow, Icons.arrow_upward)),
                ]),
              ])),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _buildProgressTab() {
    if (_history.isEmpty) return const Center(child: Text('No measurements yet.\nLog your first one in the Log tab.', textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted, fontSize: 15)));
    final latest   = _history.first;
    final latestW  = ((latest['weightKg'] as num?) ?? 0).toDouble();
    final latestH  = ((latest['heightCm'] as num?) ?? 0).toDouble();
    final latestBmi= ((latest['bmi'] as num?) ?? 0).toDouble();
    double? deltaW;
    if (_history.length > 1) { final prev = ((_history[1]['weightKg'] as num?) ?? latestW).toDouble(); deltaW = latestW - prev; }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Current Stats', Icons.person_outline),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _metricTile('Weight', '${latestW.toStringAsFixed(1)} kg', AppTheme.blue, Icons.monitor_weight_outlined)),
            const SizedBox(width: 8),
            Expanded(child: _metricTile('Height', '${latestH.toStringAsFixed(0)} cm', AppTheme.purple, Icons.height)),
            const SizedBox(width: 8),
            Expanded(child: _metricTile('BMI', latestBmi.toStringAsFixed(1), _bmiColor(latestBmi), Icons.analytics_outlined)),
          ]),
          if (deltaW != null) ...[
            const SizedBox(height: 16),
            _deltaTile('Change from last entry', '${deltaW >= 0 ? '+' : ''}${deltaW.toStringAsFixed(1)} kg', deltaW > 0 ? AppTheme.red : AppTheme.green, deltaW > 0 ? Icons.trending_up : Icons.trending_down),
          ],
        ])),
        const SizedBox(height: 16),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Weight History', Icons.bar_chart),
          const SizedBox(height: 16),
          _buildWeightChart(),
        ])),
        const SizedBox(height: 16),
        _sectionTitle('Measurement Log', Icons.history),
        const SizedBox(height: 8),
        ..._buildHistoryList(),
      ]),
    );
  }

  Widget _buildScanTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('AI Camera Body Scan', Icons.camera_alt_outlined),
          const SizedBox(height: 10),
          const Text('- Stand 2 metres from camera.\n- Full body (head to feet) must be visible.\n- Stand straight, arms slightly out.\n- Ensure good lighting.', style: TextStyle(color: AppTheme.muted, fontSize: 13, height: 1.6)),
        ])),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          decoration: BoxDecoration(color: AppTheme.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppTheme.border)),
          child: Row(children: [
            Icon(_scanDone ? Icons.check_circle : (_isScanning ? Icons.hourglass_top : Icons.info_outline), color: _scanDone ? AppTheme.green : (_isScanning ? AppTheme.yellow : AppTheme.blue), size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(_scanStatus, style: const TextStyle(color: AppTheme.text, fontSize: 13))),
          ]),
        ),
        const SizedBox(height: 16),
        if (_cameraReady && _camCtrl != null)
          ClipRRect(borderRadius: BorderRadius.circular(16), child: AspectRatio(aspectRatio: 9 / 16, child: CameraPreview(_camCtrl!)))
        else
          Container(
            width: double.infinity, height: 300,
            decoration: BoxDecoration(color: AppTheme.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.border)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.camera_alt_outlined, color: AppTheme.muted, size: 48),
              const SizedBox(height: 12),
              const Text('Camera initialising...', style: TextStyle(color: AppTheme.muted, fontSize: 14)),
              const SizedBox(height: 16),
              ElevatedButton.icon(onPressed: _initCamera, icon: const Icon(Icons.refresh), label: const Text('Enable Camera')),
            ]),
          ),
        const SizedBox(height: 20),
        SizedBox(width: double.infinity, child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.purple, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 16)),
          onPressed: _isScanning ? null : _runBodyScan,
          icon: _isScanning ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.accessibility_new),
          label: Text(_isScanning ? 'Scanning...' : 'Scan My Body'),
        )),
        if (_scanDone && _scanResults != null) ...[
          const SizedBox(height: 20),
          _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Scan Results', Icons.straighten),
            const SizedBox(height: 12),
            const Text('Your entered height is used as the pixel-ruler calibration.', style: TextStyle(color: AppTheme.muted, fontSize: 12)),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 2.2,
              children: [
                _scanResultTile('Shoulder Width', '${_scanResults!['shoulderWidthCm']!.toStringAsFixed(1)} cm', AppTheme.blue, Icons.accessibility_new),
                _scanResultTile('Hip Width', '${_scanResults!['hipWidthCm']!.toStringAsFixed(1)} cm', AppTheme.purple, Icons.airline_seat_recline_normal),
                _scanResultTile('Torso Length', '${_scanResults!['torsoLengthCm']!.toStringAsFixed(1)} cm', AppTheme.orange, Icons.straighten),
                if (_scanResults!.containsKey('armSpanCm'))
                  _scanResultTile('Arm Span', '${_scanResults!['armSpanCm']!.toStringAsFixed(1)} cm', AppTheme.green, Icons.open_in_full),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green),
              onPressed: _isSaving ? null : _saveScanResults,
              icon: _isSaving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.bg)) : const Icon(Icons.save_outlined),
              label: Text(_isSaving ? 'Saving...' : 'Save Scan to Profile'),
            )),
          ])),
        ],
        const SizedBox(height: 16),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('How It Works', Icons.help_outline),
          const SizedBox(height: 10),
          const Text('BioMechAI uses Google ML Kit to detect 33 body joint positions from the camera image. Your entered height acts as a pixel-to-cm ruler:\n\n  cm = pixel_distance x (height_cm / body_height_pixels)\n\nThis is the same pixel-ruler principle used in clinical gait labs and sports biomechanics research.', style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.7)),
        ])),
      ]),
    );
  }

  List<Widget> _buildHistoryList() {
    return _history.asMap().entries.map((entry) {
      final i = entry.key; final record = entry.value;
      final ts = (record['recordedAt'] as Timestamp?)?.toDate();
      final w  = ((record['weightKg'] as num?) ?? 0).toDouble();
      final bmi= ((record['bmi'] as num?) ?? 0).toDouble();
      final cat= (record['bmiCategory']?.toString()) ?? _bmiCategory(bmi);
      final col= _bmiColor(bmi);
      String? deltaStr;
      if (i < _history.length - 1) { final prev = ((_history[i+1]['weightKg'] as num?) ?? w).toDouble(); final d = w - prev; if (d.abs() > 0.05) deltaStr = (d > 0 ? '+' : '') + d.toStringAsFixed(1) + ' kg'; }
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(color: i == 0 ? AppTheme.blue.withOpacity(0.08) : AppTheme.card2, borderRadius: BorderRadius.circular(12), border: Border.all(color: i == 0 ? AppTheme.blue.withOpacity(0.3) : AppTheme.border)),
        child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: col.withOpacity(0.15), borderRadius: BorderRadius.circular(10)), child: Center(child: Text(bmi.toStringAsFixed(1), style: TextStyle(color: col, fontSize: 13, fontWeight: FontWeight.bold)))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${w.toStringAsFixed(1)} kg', style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold)),
              if (deltaStr != null) ...[const SizedBox(width: 8), Text(deltaStr, style: TextStyle(color: deltaStr.startsWith('+') ? AppTheme.red : AppTheme.green, fontSize: 13, fontWeight: FontWeight.w500))],
              if (i == 0) Container(margin: const EdgeInsets.only(left: 8), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: AppTheme.blue.withOpacity(0.2), borderRadius: BorderRadius.circular(4)), child: const Text('Latest', style: TextStyle(color: AppTheme.blue, fontSize: 11))),
            ]),
            Text('$cat BMI  -  ${ts != null ? _fmt(ts) : '-'}', style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
          ])),
        ])),
      );
    }).toList();
  }

  Widget _buildWeightChart() {
    if (_history.length < 2) return const Text('Add 2+ measurements to see the chart.', style: TextStyle(color: AppTheme.muted, fontSize: 13));
    final chartData = _history.reversed.take(8).toList();
    final weights   = chartData.map((r) => ((r['weightKg'] as num?) ?? 0).toDouble()).toList();
    final minW      = weights.reduce((a, b) => a < b ? a : b) - 2;
    final maxW      = weights.reduce((a, b) => a > b ? a : b) + 2;
    final range     = maxW - minW;
    return SizedBox(height: 120, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: chartData.asMap().entries.map((entry) {
      final i = entry.key; final w = ((entry.value['weightKg'] as num?) ?? 0).toDouble(); final ts = (entry.value['recordedAt'] as Timestamp?)?.toDate();
      final hp = range > 0 ? ((w - minW) / range).clamp(0.1, 1.0) : 0.5; final isLast = i == chartData.length - 1;
      return Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (isLast) Text(w.toStringAsFixed(1), style: const TextStyle(color: AppTheme.blue, fontSize: 10, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Container(margin: const EdgeInsets.symmetric(horizontal: 2), height: 80 * hp, decoration: BoxDecoration(color: isLast ? AppTheme.blue : AppTheme.blue.withOpacity(0.35), borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
        const SizedBox(height: 4),
        Text(ts != null ? '${ts.day}/${ts.month}' : '', style: const TextStyle(color: AppTheme.muted, fontSize: 9)),
      ]));
    }).toList()));
  }

  Widget _card({required Widget child}) => Container(width: double.infinity, padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: AppTheme.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.border)), child: child);
  Widget _sectionTitle(String t, IconData i) => Row(children: [Icon(i, color: AppTheme.blue, size: 18), const SizedBox(width: 8), Text(t, style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold))]);
  Widget _metricTile(String label, String value, Color color, IconData icon) => Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withOpacity(0.25))), child: Column(children: [Icon(icon, color: color, size: 16), const SizedBox(height: 4), Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold), textAlign: TextAlign.center), Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 10), textAlign: TextAlign.center)]));
  Widget _deltaTile(String label, String value, Color color, IconData icon) => Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(0.25))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(icon, color: color, size: 18), const SizedBox(width: 6), Expanded(child: Text(value, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis))]), const SizedBox(height: 4), Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 12))]));
  Widget _scanResultTile(String label, String value, Color color, IconData icon) => Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(0.3))), child: Row(children: [Icon(icon, color: color, size: 20), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)), Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 10))]))]));
  Widget _bmiLabel(String label, Color color) => Text(label, textAlign: TextAlign.center, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w500));
  String _fmt(DateTime dt) { const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec']; return '${dt.day} ${m[dt.month - 1]} ${dt.year.toString().substring(2)}'; }
}
