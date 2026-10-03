// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/pose_detection_service.dart';
import '../services/pdf_report_service.dart';
import '../utils/app_theme.dart';

// Scan-tab 5-phase state machine
enum _ScanPhase {
  idle,           // camera closed / intro
  positioning,    // camera live, user positioning
  holdCountdown,  // user at correct distance, counting down
  scanning,       // takePicture + ML-Kit in progress
  done,           // results ready
}

// Body-coverage thresholds: fraction of frame height that nose-to-ankle span covers
const double _kMinCoverage = 0.55;
const double _kMaxCoverage = 0.92;
const double _kIdealMin    = 0.65;
const double _kIdealMax    = 0.85;
const int    _kHoldSeconds = 3;

class BodyMeasurementScreen extends StatefulWidget {
  const BodyMeasurementScreen({super.key});
  @override
  State<BodyMeasurementScreen> createState() => _BodyMeasurementScreenState();
}

class _BodyMeasurementScreenState extends State<BodyMeasurementScreen>
    with TickerProviderStateMixin {

  late TabController _tabController;
  final _formKey    = GlobalKey<FormState>();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();

  List<Map<String, dynamic>> _history = [];
  bool _isLoading = true;
  bool _isSaving  = false;

  // Camera
  List<CameraDescription> _cameras    = [];
  CameraController?        _camCtrl;
  int                      _camIdx    = 0;
  bool                     _cameraReady = false;
  bool                     _isStreaming = false;
  bool                     _processingFrame = false;

  final PoseDetectionService _poseService = PoseDetectionService();
  Pose? _latestPose;

  // Scan state
  _ScanPhase           _phase        = _ScanPhase.idle;
  Map<String, double>? _scanResults;
  String               _guidanceMsg  = 'Tap the camera icon to start the Smart Body Scanner.';
  Color                _guideColor   = AppTheme.blue;
  double?              _poseBodyFraction;
  int                  _countdown    = _kHoldSeconds;
  Timer?               _holdTimer;

  // Animations
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index != 2) _closeCameraIfOpen();
    });
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _loadHistory();
    _initCameras();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _pulseCtrl.dispose();
    _tabController.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _closeCameraIfOpen();
    _poseService.dispose();
    super.dispose();
  }

  Future<void> _initCameras() async {
    try {
      _cameras = await availableCameras();
      _camIdx = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      if (_camIdx < 0) _camIdx = 0;
    } catch (_) {}
  }

  Future<void> _openCamera() async {
    if (_cameras.isEmpty) return;
    await _closeCameraIfOpen();
    final cam  = _cameras[_camIdx];
    final ctrl = CameraController(
      cam,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    try {
      await ctrl.initialize();
    } catch (e) {
      if (mounted) setState(() => _guidanceMsg = 'Camera error: $e');
      return;
    }
    if (!mounted) { ctrl.dispose(); return; }
    setState(() {
      _camCtrl     = ctrl;
      _cameraReady = true;
      _phase       = _ScanPhase.positioning;
      _guidanceMsg = 'Step back until your full body is visible in the frame.';
      _guideColor  = AppTheme.muted;
      _latestPose  = null;
    });
    _startStream();
  }

  Future<void> _closeCameraIfOpen() async {
    _stopStream();
    _holdTimer?.cancel();
    _holdTimer = null;
    final c  = _camCtrl;
    _camCtrl = null;
    _cameraReady = false;
    if (mounted) setState(() {
      _phase           = _ScanPhase.idle;
      _guidanceMsg     = 'Tap the camera icon to start the Smart Body Scanner.';
      _guideColor      = AppTheme.blue;
      _poseBodyFraction = null;
      _latestPose      = null;
    });
    await c?.dispose();
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    _camIdx = (_camIdx + 1) % _cameras.length;
    await _openCamera();
  }

  void _startStream() {
    if (_camCtrl == null || _isStreaming) return;
    _isStreaming = true;
    _camCtrl!.startImageStream(_onCameraImage);
  }

  void _stopStream() {
    _isStreaming = false;
    try { _camCtrl?.stopImageStream(); } catch (_) {}
  }

  void _onCameraImage(CameraImage image) {
    if (_processingFrame) return;
    if (_phase == _ScanPhase.scanning || _phase == _ScanPhase.done) return;
    _processingFrame = true;
    _runPoseLive(image).then((_) => _processingFrame = false);
  }

  Future<void> _runPoseLive(CameraImage image) async {
    try {
      if (_camCtrl == null || _cameras.isEmpty) return;
      final camDesc = _cameras[_camIdx];
      final poses = await _poseService.processFrame(image, camDesc);
      if (!mounted) return;
      if (poses.isEmpty) {
        _latestPose = null;
        _handlePoseUpdate(null);
        return;
      }
      final pose = poses.first;
      final lm     = pose.landmarks;
      final nose   = lm[PoseLandmarkType.nose];
      final lAnkle = lm[PoseLandmarkType.leftAnkle];
      final rAnkle = lm[PoseLandmarkType.rightAnkle];
      if (nose == null || (lAnkle == null && rAnkle == null)) {
        _latestPose = null;
        _handlePoseUpdate(null);
        return;
      }
      final ankleY   = ((lAnkle?.y ?? 0) + (rAnkle?.y ?? 0)) / ((lAnkle != null && rAnkle != null) ? 2 : 1);
      final bodyPx   = (ankleY - nose.y).abs();
      final fraction = bodyPx / image.height;
      _latestPose = pose;
      _handlePoseUpdate(fraction);
    } catch (_) {
      _latestPose = null;
      _handlePoseUpdate(null);
    }
  }

  void _handlePoseUpdate(double? fraction) {
    if (_phase == _ScanPhase.scanning || _phase == _ScanPhase.done) return;
    if (!mounted) return;
    setState(() => _poseBodyFraction = fraction);
    if (fraction == null) {
      _cancelHoldTimer();
      setState(() {
        _phase       = _ScanPhase.positioning;
        _guidanceMsg = 'No body detected. Make sure your full body is in frame.';
        _guideColor  = AppTheme.red;
      });
      return;
    }
    if (fraction < _kMinCoverage) {
      _cancelHoldTimer();
      setState(() {
        _phase       = _ScanPhase.positioning;
        _guidanceMsg = '⬆  Move closer — you\'re too far away!';
        _guideColor  = AppTheme.red;
      });
    } else if (fraction > _kMaxCoverage) {
      _cancelHoldTimer();
      setState(() {
        _phase       = _ScanPhase.positioning;
        _guidanceMsg = '⬇  Step back — you\'re too close!';
        _guideColor  = AppTheme.red;
      });
    } else if (fraction >= _kIdealMin && fraction <= _kIdealMax) {
      if (_phase == _ScanPhase.positioning) _startHoldTimer();
    } else {
      _cancelHoldTimer();
      setState(() {
        _phase       = _ScanPhase.positioning;
        _guidanceMsg = fraction < _kIdealMin ? '⬆  A bit closer...' : '⬇  A bit further back...';
        _guideColor  = AppTheme.yellow;
      });
    }
  }

  void _startHoldTimer() {
    if (_phase == _ScanPhase.holdCountdown) return;
    setState(() {
      _phase       = _ScanPhase.holdCountdown;
      _countdown   = _kHoldSeconds;
      _guidanceMsg = '✅  Perfect! Hold still… $_countdown';
      _guideColor  = AppTheme.green;
    });
    _holdTimer?.cancel();
    _holdTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() {
        _countdown--;
        _guidanceMsg = '✅  Perfect! Hold still… $_countdown';
      });
      if (_countdown <= 0) { t.cancel(); _triggerCapture(); }
    });
  }

  void _cancelHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _countdown = _kHoldSeconds;
  }

  Future<void> _triggerCapture() async {
    if (_phase == _ScanPhase.scanning || _phase == _ScanPhase.done) return;
    _stopStream();
    setState(() {
      _phase       = _ScanPhase.scanning;
      _guidanceMsg = 'Scanning... calculating measurements!';
      _guideColor  = AppTheme.blue;
    });
    await _performScan();
  }

  Future<void> _performScan() async {
    final heightCm = double.tryParse(_heightCtrl.text.trim()) ?? 0;
    if (heightCm < 100 || heightCm > 280) {
      setState(() {
        _phase       = _ScanPhase.idle;
        _guidanceMsg = 'Please enter your height in the Log tab first!';
        _guideColor  = AppTheme.red;
      });
      _tabController.animateTo(0);
      await _closeCameraIfOpen();
      return;
    }

    final pose = _latestPose;
    if (pose == null) {
      _retryWithMessage('No body detected. Ensure full body is visible.');
      return;
    }

    final lm        = pose.landmarks;
    final nose      = lm[PoseLandmarkType.nose];
    final lShoulder = lm[PoseLandmarkType.leftShoulder];
    final rShoulder = lm[PoseLandmarkType.rightShoulder];
    final lHip      = lm[PoseLandmarkType.leftHip];
    final rHip      = lm[PoseLandmarkType.rightHip];
    final lAnkle    = lm[PoseLandmarkType.leftAnkle];
    final rAnkle    = lm[PoseLandmarkType.rightAnkle];
    final lWrist    = lm[PoseLandmarkType.leftWrist];
    final rWrist    = lm[PoseLandmarkType.rightWrist];

    if (nose == null || lShoulder == null || rShoulder == null ||
        lHip == null || rHip == null || (lAnkle == null && rAnkle == null)) {
      _retryWithMessage('Some joints not detected. Try better lighting or step back.');
      return;
    }

    final ankleY        = ((lAnkle?.y ?? 0) + (rAnkle?.y ?? 0)) / ((lAnkle != null && rAnkle != null) ? 2 : 1);
    final bodyPx        = (ankleY - nose.y).abs();
    if (bodyPx < 10) {
      _retryWithMessage('Body too small in frame. Step back further.');
      return;
    }

    final scale           = heightCm / bodyPx;
    final shoulderWidthCm = double.parse((_dist2D(lShoulder, rShoulder) * scale).toStringAsFixed(1));
    final hipWidthCm      = double.parse((_dist2D(lHip, rHip) * scale).toStringAsFixed(1));
    final shoulderY       = (lShoulder.y + rShoulder.y) / 2;
    final hipY            = (lHip.y + rHip.y) / 2;
    final torsoLengthCm   = double.parse(((hipY - shoulderY).abs() * scale).toStringAsFixed(1));

    if (shoulderWidthCm < 20 || shoulderWidthCm > 90 || hipWidthCm < 15 || hipWidthCm > 90) {
      _retryWithMessage('Measurements out of expected range. Try better lighting.');
      return;
    }

    final Map<String, double> results = {
      'shoulderWidthCm': shoulderWidthCm,
      'hipWidthCm':      hipWidthCm,
      'torsoLengthCm':   torsoLengthCm,
    };
    if (lWrist != null && rWrist != null) {
      results['armSpanCm'] = double.parse((_dist2D(lWrist, rWrist) * scale).toStringAsFixed(1));
    }

    setState(() {
      _phase       = _ScanPhase.done;
      _scanResults = results;
      _guidanceMsg = 'Scan complete! Review your results and save below.';
      _guideColor  = AppTheme.green;
    });
  }

  void _retryWithMessage(String msg) {
    if (!mounted) return;
    setState(() {
      _phase       = _ScanPhase.positioning;
      _guidanceMsg = msg;
      _guideColor  = AppTheme.red;
    });
    _startStream();
  }

  double _dist2D(PoseLandmark a, PoseLandmark b) => sqrt(pow(a.x - b.x, 2) + pow(a.y - b.y, 2));

  Future<void> _saveScanResults() async {
    if (_scanResults == null) return;
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid  = auth.currentUser?.uid;
    if (uid == null) return;
    setState(() => _isSaving = true);
    try {
      await FirebaseFirestore.instance
          .collection('users').doc(uid).collection('body_scan_measurements').add({
        ..._scanResults!,
        'heightCm':   double.tryParse(_heightCtrl.text.trim()) ?? 0,
        'recordedAt': Timestamp.fromDate(DateTime.now()),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Body scan saved!'), backgroundColor: AppTheme.green));
        setState(() {
          _scanResults = null;
          _phase       = _ScanPhase.positioning;
          _guidanceMsg = 'Scan saved! Step back to scan again or close the camera.';
          _guideColor  = AppTheme.blue;
        });
        _startStream();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Save error: $e'), backgroundColor: AppTheme.red));
    } finally { if (mounted) setState(() => _isSaving = false); }
  }

  Future<void> _loadHistory() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final uid  = auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users').doc(uid).collection('body_measurements')
          .orderBy('recordedAt', descending: true).limit(20).get();
      setState(() {
        _history   = snap.docs.map((d) => d.data()).toList();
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
    } catch (_) { setState(() => _isLoading = false); }
  }

  double _computeBMI(double w, double h) { if (h <= 0) return 0; return w / pow(h / 100, 2); }
  String _bmiCategory(double b) { if (b <= 0) return '-'; if (b < 18.5) return 'Underweight'; if (b < 25) return 'Normal'; if (b < 30) return 'Overweight'; return 'Obese'; }
  Color  _bmiColor(double b)    { if (b <= 0) return AppTheme.muted; if (b < 18.5) return AppTheme.blue; if (b < 25) return AppTheme.green; if (b < 30) return AppTheme.yellow; return AppTheme.red; }
  Map<String, double> _idealWeightRange(double h) {
    if (h < 100) return {'min': 0, 'max': 0, 'ideal': 0};
    final io = (h / 2.54) - 60; final ideal = 50.0 + 2.3 * io.clamp(0.0, 24.0);
    return {'min': ideal - 5, 'max': ideal + 5, 'ideal': ideal};
  }

  Future<void> _saveMeasurement() async {
    if (!_formKey.currentState!.validate()) return;
    final auth   = Provider.of<AuthProvider>(context, listen: false);
    final uid    = auth.currentUser?.uid; if (uid == null) return;
    final weight = double.parse(_weightCtrl.text.trim());
    final height = double.parse(_heightCtrl.text.trim());
    final bmi    = _computeBMI(weight, height);
    setState(() => _isSaving = true);
    try {
      final rec = {'weightKg': weight, 'heightCm': height,
        'bmi': double.parse(bmi.toStringAsFixed(2)), 'bmiCategory': _bmiCategory(bmi),
        'recordedAt': Timestamp.fromDate(DateTime.now())};
      await FirebaseFirestore.instance.collection('users').doc(uid).collection('body_measurements').add(rec);
      await FirebaseFirestore.instance.collection('users').doc(uid)
          .update({'weightKg': weight, 'heightCm': height, 'bmi': double.parse(bmi.toStringAsFixed(2))});
      await auth.reloadUser(); await _loadHistory();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Measurement saved!'), backgroundColor: AppTheme.green));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving: $e'), backgroundColor: AppTheme.red));
    } finally { if (mounted) setState(() => _isSaving = false); }
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _exportPdfReport() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final user = auth.currentUser;
    final weight = double.tryParse(_weightCtrl.text.trim()) ?? (user?.weightKg ?? 70.0);
    final height = double.tryParse(_heightCtrl.text.trim()) ?? (user?.heightCm ?? 175.0);
    final bmi = _computeBMI(weight, height);
    final ideal = height > 0 ? _idealWeightRange(height) : null;

    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Generating PDF Assessment Report...'),
          duration: Duration(seconds: 1),
          backgroundColor: AppTheme.blue,
        ),
      );

      await PdfReportService.generateAndShareAssessmentReport(
        athleteName: user?.name ?? 'Athlete',
        athleteEmail: user?.email ?? 'athlete@biomechai.com',
        heightCm: height > 0 ? height : 175.0,
        weightKg: weight > 0 ? weight : 70.0,
        bmi: bmi > 0 ? bmi : 22.8,
        bmiCategory: _bmiCategory(bmi > 0 ? bmi : 22.8),
        idealWeight: ideal,
        scanResults: _scanResults,
        history: _history,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error generating PDF: $e'), backgroundColor: AppTheme.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Body Measurements'),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined, color: AppTheme.blue),
            tooltip: 'Download PDF Report',
            onPressed: _exportPdfReport,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppTheme.blue,
          unselectedLabelColor: AppTheme.muted,
          indicatorColor: AppTheme.blue,
          tabs: const [
            Tab(icon: Icon(Icons.monitor_weight_outlined), text: 'Log'),
            Tab(icon: Icon(Icons.trending_up),             text: 'Progress'),
            Tab(icon: Icon(Icons.camera_alt_outlined),     text: 'Body Scan'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.blue))
          : TabBarView(
              controller: _tabController,
              children: [_buildLogTab(), _buildProgressTab(), _buildScanTab()],
            ),
    );
  }

  // ─── LOG TAB ──────────────────────────────────────────────────────────────
  Widget _buildLogTab() {
    final weight   = double.tryParse(_weightCtrl.text) ?? 0;
    final height   = double.tryParse(_heightCtrl.text) ?? 0;
    final bmi      = _computeBMI(weight, height);
    final bmiColor = _bmiColor(bmi);
    final ideal    = height > 0 ? _idealWeightRange(height) : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey, onChanged: () => setState(() {}),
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
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(height: 12, child: Row(children: [
                  Expanded(flex: 185, child: Container(color: AppTheme.blue)),
                  Expanded(flex: 65,  child: Container(color: AppTheme.green)),
                  Expanded(flex: 50,  child: Container(color: AppTheme.yellow)),
                  Expanded(flex: 100, child: Container(color: AppTheme.red)),
                ])),
              ),
              const SizedBox(height: 6),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _bmiLabel('Under\n<18.5',    AppTheme.blue),
                _bmiLabel('Normal\n18.5-25', AppTheme.green),
                _bmiLabel('Over\n25-30',     AppTheme.yellow),
                _bmiLabel('Obese\n>30',      AppTheme.red),
              ]),
            ])),
            if (ideal != null && ideal['ideal']! > 0) ...[
              const SizedBox(height: 16),
              _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _sectionTitle('Ideal Weight (Devine Formula)', Icons.health_and_safety_outlined),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _metricTile('Min',   '${ideal['min']!.toStringAsFixed(1)} kg', AppTheme.blue,   Icons.arrow_downward)),
                  const SizedBox(width: 8),
                  Expanded(child: _metricTile('Ideal', '${ideal['ideal']!.toStringAsFixed(1)} kg', AppTheme.green, Icons.star_outline)),
                  const SizedBox(width: 8),
                  Expanded(child: _metricTile('Max',   '${ideal['max']!.toStringAsFixed(1)} kg', AppTheme.yellow, Icons.arrow_upward)),
                ]),
              ])),
            ],
          ],
          const SizedBox(height: 16),
          if (_history.isNotEmpty)
            _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionTitle('History', Icons.history),
              const SizedBox(height: 12),
              ..._buildHistoryList(),
            ])),
        ]),
      ),
    );
  }

  // ─── PROGRESS TAB ─────────────────────────────────────────────────────────
  Widget _buildProgressTab() {
    if (_history.isEmpty) {
      return const Center(child: Text('No measurements yet.\nGo to Log tab to add one.',
          textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted, fontSize: 15)));
    }
    final latest    = _history.first; final oldest = _history.last;
    final latestW   = ((latest['weightKg'] as num?) ?? 0).toDouble();
    final oldestW   = ((oldest['weightKg'] as num?) ?? 0).toDouble();
    final delta     = latestW - oldestW;
    final deltaStr  = (delta > 0 ? '+' : '') + delta.toStringAsFixed(1) + ' kg';
    final latestBMI = ((latest['bmi'] as num?) ?? 0).toDouble();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Transformation', Icons.compare_arrows),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _deltaTile('Current Weight', '${latestW.toStringAsFixed(1)} kg', AppTheme.blue, Icons.monitor_weight_outlined)),
            const SizedBox(width: 12),
            Expanded(child: _deltaTile('Total Change', deltaStr,
                delta.abs() < 0.1 ? AppTheme.muted : (delta < 0 ? AppTheme.green : AppTheme.red), Icons.trending_up)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _deltaTile('Current BMI', latestBMI.toStringAsFixed(1), _bmiColor(latestBMI), Icons.analytics_outlined)),
            const SizedBox(width: 12),
            Expanded(child: _deltaTile('Sessions Logged', '${_history.length}', AppTheme.purple, Icons.event_note)),
          ]),
        ])),
        const SizedBox(height: 16),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Weight Trend', Icons.show_chart),
          const SizedBox(height: 16),
          _buildWeightChart(),
        ])),
      ]),
    );
  }

  // ─── BODY SCAN TAB ────────────────────────────────────────────────────────
  Widget _buildScanTab() {
    final hasResults = _phase == _ScanPhase.done && _scanResults != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // Camera card
        _card(child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _sectionTitle('Smart Body Scanner', Icons.document_scanner),
            Row(children: [
              if (_cameraReady)
                IconButton(
                  icon: const Icon(Icons.flip_camera_android, color: AppTheme.blue),
                  tooltip: 'Flip camera', onPressed: _flipCamera,
                ),
              IconButton(
                icon: Icon(_cameraReady ? Icons.camera_alt : Icons.camera_alt_outlined,
                    color: _cameraReady ? AppTheme.green : AppTheme.blue),
                tooltip: _cameraReady ? 'Close camera' : 'Open camera',
                onPressed: _cameraReady ? _closeCameraIfOpen : _openCamera,
              ),
            ]),
          ]),
          const SizedBox(height: 12),
          // Camera preview
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 3 / 4,
              child: _cameraReady && _camCtrl != null
                  ? Stack(fit: StackFit.expand, children: [
                      CameraPreview(_camCtrl!),
                      _buildDistanceOverlay(),
                    ])
                  : _buildCameraPlaceholder(),
            ),
          ),
          const SizedBox(height: 14),
          // Guidance banner
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _guideColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _guideColor.withOpacity(0.4)),
            ),
            child: Row(children: [
              Icon(_phaseIcon(), color: _guideColor, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(_guidanceMsg,
                  style: TextStyle(color: _guideColor, fontSize: 13, fontWeight: FontWeight.w600))),
            ]),
          ),
        ])),

        // Results card
        if (hasResults) ...[
          const SizedBox(height: 16),
          _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Scan Results', Icons.bar_chart),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 2.2,
              children: [
                _scanResultTile('Shoulder Width', '${_scanResults!['shoulderWidthCm']!.toStringAsFixed(1)} cm', AppTheme.blue,   Icons.accessibility_new),
                _scanResultTile('Hip Width',      '${_scanResults!['hipWidthCm']!.toStringAsFixed(1)} cm',      AppTheme.purple, Icons.airline_seat_recline_normal),
                _scanResultTile('Torso Length',   '${_scanResults!['torsoLengthCm']!.toStringAsFixed(1)} cm',   AppTheme.orange, Icons.straighten),
                if (_scanResults!.containsKey('armSpanCm'))
                  _scanResultTile('Arm Span', '${_scanResults!['armSpanCm']!.toStringAsFixed(1)} cm', AppTheme.green, Icons.open_in_full),
              ],
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _scanResults = null; _phase = _ScanPhase.positioning;
                    _guidanceMsg = 'Step back until your full body is visible.';
                    _guideColor  = AppTheme.muted;
                  });
                  _startStream();
                },
                icon: const Icon(Icons.refresh), label: const Text('Retry'),
              )),
              const SizedBox(width: 12),
              Expanded(child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green),
                onPressed: _isSaving ? null : _saveScanResults,
                icon: _isSaving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.bg))
                    : const Icon(Icons.save_outlined),
                label: Text(_isSaving ? 'Saving...' : 'Save to Profile'),
              )),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.blue,
                  side: const BorderSide(color: AppTheme.blue),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _exportPdfReport,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Download Assessment Report (PDF)', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ),
          ])),
        ],

        // How it works card
        const SizedBox(height: 16),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('How It Works', Icons.help_outline),
          const SizedBox(height: 10),
          const Text(
            'BioMechAI uses Google ML Kit to detect 33 body joint positions in real-time.\n\n'
            '1.  Open the camera — tap the camera icon above.\n'
            '2.  Stand in front of the camera and move until the frame border turns GREEN.\n'
            '3.  A 3-second countdown starts automatically — no button needed!\n'
            '4.  Hold still. The scan and measurements are taken automatically.\n\n'
            'Tip: Use back camera for best accuracy. Make sure your full body '
            '(head to feet) is visible and the room is well-lit.\n\n'
            'Height calibration: Your entered height is used as a ruler.\n'
            '   cm = pixel_distance x (heightCm / bodyHeightPixels)',
            style: TextStyle(color: AppTheme.muted, fontSize: 12, height: 1.7),
          ),
        ])),
      ]),
    );
  }

  Widget _buildDistanceOverlay() {
    Color borderColor;
    String? centerLabel;
    if (_phase == _ScanPhase.scanning) {
      borderColor = AppTheme.blue; centerLabel = null;
    } else if (_phase == _ScanPhase.holdCountdown) {
      borderColor = AppTheme.green; centerLabel = '$_countdown';
    } else if (_poseBodyFraction == null) {
      borderColor = AppTheme.muted;
    } else if (_poseBodyFraction! >= _kIdealMin && _poseBodyFraction! <= _kIdealMax) {
      borderColor = AppTheme.green;
    } else if (_poseBodyFraction! >= _kMinCoverage && _poseBodyFraction! <= _kMaxCoverage) {
      borderColor = AppTheme.yellow;
    } else {
      borderColor = AppTheme.red;
    }

    return Stack(fit: StackFit.expand, children: [
      Positioned.fill(child: CustomPaint(painter: _BodyFramePainter(color: borderColor))),
      if (centerLabel != null)
        Align(alignment: Alignment.center, child: AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, child) => Transform.scale(
            scale: 0.9 + 0.1 * _pulseCtrl.value, child: child),
          child: Container(
            width: 72, height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, color: borderColor.withOpacity(0.88)),
            child: Center(child: Text('$_countdown',
                style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold))),
          ),
        )),
      if (_phase == _ScanPhase.scanning)
        Positioned.fill(child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
          child: Container(
            color: Colors.black38,
            child: const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 14),
              Text('Analyzing your pose...', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
            ])),
          ),
        )),
    ]);
  }

  Widget _buildCameraPlaceholder() => Container(
    decoration: BoxDecoration(color: AppTheme.card2, border: Border.all(color: AppTheme.border)),
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.camera_alt_outlined, color: AppTheme.muted, size: 60),
      const SizedBox(height: 14),
      const Text('Tap the camera icon above\nto open the Smart Body Scanner.',
          textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted, fontSize: 13)),
      const SizedBox(height: 8),
      const Text('Enter your height in the Log tab first!',
          textAlign: TextAlign.center, style: TextStyle(color: AppTheme.muted, fontSize: 11)),
    ])),
  );

  IconData _phaseIcon() {
    switch (_phase) {
      case _ScanPhase.idle:          return Icons.camera_alt_outlined;
      case _ScanPhase.positioning:   return _guideColor == AppTheme.red ? Icons.warning_amber_rounded : Icons.accessibility_new;
      case _ScanPhase.holdCountdown: return Icons.timer_outlined;
      case _ScanPhase.scanning:      return Icons.hourglass_top;
      case _ScanPhase.done:          return Icons.check_circle_outline;
    }
  }

  // ── history & chart helpers ───────────────────────────────────────────────
  List<Widget> _buildHistoryList() {
    return _history.asMap().entries.map((entry) {
      final i = entry.key; final record = entry.value;
      final ts  = (record['recordedAt'] as Timestamp?)?.toDate();
      final w   = ((record['weightKg'] as num?) ?? 0).toDouble();
      final bmi = ((record['bmi']      as num?) ?? 0).toDouble();
      final cat = (record['bmiCategory']?.toString()) ?? _bmiCategory(bmi);
      final col = _bmiColor(bmi);
      String? deltaStr;
      if (i < _history.length - 1) {
        final prev = ((_history[i + 1]['weightKg'] as num?) ?? w).toDouble();
        final d = w - prev;
        if (d.abs() > 0.05) deltaStr = (d > 0 ? '+' : '') + d.toStringAsFixed(1) + ' kg';
      }
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: i == 0 ? AppTheme.blue.withOpacity(0.08) : AppTheme.card2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: i == 0 ? AppTheme.blue.withOpacity(0.3) : AppTheme.border),
        ),
        child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: col.withOpacity(0.15), borderRadius: BorderRadius.circular(10)),
            child: Center(child: Text(bmi.toStringAsFixed(1), style: TextStyle(color: col, fontSize: 13, fontWeight: FontWeight.bold))),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('${w.toStringAsFixed(1)} kg', style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold)),
              if (deltaStr != null) ...[const SizedBox(width: 8),
                Text(deltaStr, style: TextStyle(color: deltaStr.startsWith('+') ? AppTheme.red : AppTheme.green, fontSize: 13, fontWeight: FontWeight.w500))],
              if (i == 0) Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: AppTheme.blue.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                child: const Text('Latest', style: TextStyle(color: AppTheme.blue, fontSize: 11)),
              ),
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
    return SizedBox(height: 120, child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: chartData.asMap().entries.map((e) {
        final i      = e.key; final w = ((e.value['weightKg'] as num?) ?? 0).toDouble();
        final ts     = (e.value['recordedAt'] as Timestamp?)?.toDate();
        final hp     = range > 0 ? ((w - minW) / range).clamp(0.1, 1.0) : 0.5;
        final isLast = i == chartData.length - 1;
        return Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (isLast) Text(w.toStringAsFixed(1), style: const TextStyle(color: AppTheme.blue, fontSize: 10, fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 2), height: 80 * hp,
            decoration: BoxDecoration(
              color: isLast ? AppTheme.blue : AppTheme.blue.withOpacity(0.35),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ),
          const SizedBox(height: 4),
          Text(ts != null ? '${ts.day}/${ts.month}' : '', style: const TextStyle(color: AppTheme.muted, fontSize: 9)),
        ]));
      }).toList(),
    ));
  }

  // ── shared widget helpers ─────────────────────────────────────────────────
  Widget _card({required Widget child}) => Container(
    width: double.infinity, padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: AppTheme.card2, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppTheme.border)),
    child: child,
  );
  Widget _sectionTitle(String t, IconData i) => Row(children: [
    Icon(i, color: AppTheme.blue, size: 18), const SizedBox(width: 8),
    Text(t, style: const TextStyle(color: AppTheme.text, fontSize: 16, fontWeight: FontWeight.bold)),
  ]);
  Widget _metricTile(String label, String value, Color color, IconData icon) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withOpacity(0.25))),
    child: Column(children: [
      Icon(icon, color: color, size: 16), const SizedBox(height: 4),
      Text(value, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 10), textAlign: TextAlign.center),
    ]),
  );
  Widget _deltaTile(String label, String value, Color color, IconData icon) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(0.25))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, color: color, size: 18), const SizedBox(width: 6), Expanded(child: Text(value, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis))]),
      const SizedBox(height: 4),
      Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 12)),
    ]),
  );
  Widget _scanResultTile(String label, String value, Color color, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(0.3))),
    child: Row(children: [
      Icon(icon, color: color, size: 20), const SizedBox(width: 8),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 10)),
      ])),
    ]),
  );
  Widget _bmiLabel(String label, Color color) => Text(label, textAlign: TextAlign.center, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w500));
  String _fmt(DateTime dt) { const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec']; return '${dt.day} ${m[dt.month - 1]} ${dt.year.toString().substring(2)}'; }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Custom painter: body silhouette + corner-bracket viewfinder
// ─────────────────────────────────────────────────────────────────────────────
class _BodyFramePainter extends CustomPainter {
  final Color color;
  const _BodyFramePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.90)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;

    // Corner bracket length & frame margins
    const len = 32.0;
    final l = size.width  * 0.08;
    final r = size.width  * 0.92;
    final t = size.height * 0.05;
    final b = size.height * 0.95;

    // Top-left bracket
    canvas.drawLine(Offset(l, t + len), Offset(l, t), paint);
    canvas.drawLine(Offset(l, t), Offset(l + len, t), paint);
    // Top-right bracket
    canvas.drawLine(Offset(r - len, t), Offset(r, t), paint);
    canvas.drawLine(Offset(r, t), Offset(r, t + len), paint);
    // Bottom-left bracket
    canvas.drawLine(Offset(l, b - len), Offset(l, b), paint);
    canvas.drawLine(Offset(l, b), Offset(l + len, b), paint);
    // Bottom-right bracket
    canvas.drawLine(Offset(r - len, b), Offset(r, b), paint);
    canvas.drawLine(Offset(r, b), Offset(r, b - len), paint);

    // Subtle head & feet guide marks
    final guidePaint = Paint()
      ..color = color.withOpacity(0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    // Top head guideline marker
    canvas.drawLine(Offset(size.width * 0.32, size.height * 0.12), Offset(size.width * 0.68, size.height * 0.12), guidePaint);
    // Bottom feet guideline marker
    canvas.drawLine(Offset(size.width * 0.28, size.height * 0.88), Offset(size.width * 0.72, size.height * 0.88), guidePaint);
  }

  @override
  bool shouldRepaint(_BodyFramePainter old) => old.color != color;
}
