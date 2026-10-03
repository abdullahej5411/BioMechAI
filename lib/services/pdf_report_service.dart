import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

class PdfReportService {
  static Future<File> generateAndShareAssessmentReport({
    required String athleteName,
    required String athleteEmail,
    required double heightCm,
    required double weightKg,
    required double bmi,
    required String bmiCategory,
    required Map<String, double>? idealWeight,
    required Map<String, double>? scanResults,
    required List<Map<String, dynamic>> history,
  }) async {
    final pdf = pw.Document();
    final dateStr = DateFormat('MMMM dd, yyyy - HH:mm').format(DateTime.now());

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Header
              pw.Container(
                padding: const pw.EdgeInsets.all(16),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#0D1117'),
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: PdfColor.fromHex('#00F3FF'), width: 1.5),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'BioMechAI Physical Assessment',
                          style: pw.TextStyle(
                            color: PdfColor.fromHex('#FFFFFF'),
                            fontSize: 20,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Biomechanical Anthropometry & Transformation Report',
                          style: pw.TextStyle(
                            color: PdfColor.fromHex('#8B949E'),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: pw.BoxDecoration(
                        color: PdfColor.fromHex('#1F6FEB'),
                        borderRadius: pw.BorderRadius.circular(4),
                      ),
                      child: pw.Text(
                        'FYP-II CERTIFIED',
                        style: pw.TextStyle(
                          color: PdfColor.fromHex('#FFFFFF'),
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 16),

              // Athlete Information Card
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F6F8FA'),
                  borderRadius: pw.BorderRadius.circular(6),
                  border: pw.Border.all(color: PdfColor.fromHex('#D0D7DE')),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Athlete: $athleteName', style: const pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                        pw.Text('Email: $athleteEmail', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text('Date: $dateStr', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
                        pw.Text('System: BioMechAI v2.3 Production', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 16),

              // Section: Anthropometry Body Scan (Module 6)
              pw.Text(
                '1. Computer Vision Anthropometric Scan (Module 6)',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0969DA')),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                'Extracted via Monocular Scale-Calibrated Photogrammetry (Height Anchor: ${heightCm.toStringAsFixed(0)} cm)',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 8),

              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#D0D7DE'), width: 0.8),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: PdfColor.fromHex('#EAEEF2')),
                    children: [
                      _th('Measurement Lever'),
                      _th('Calculated Value (cm)'),
                      _th('Calibration Anchor'),
                      _th('Biomechanical Significance'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Shoulder Width (Acromion)'),
                      _tdBold(scanResults != null && scanResults.containsKey('shoulderWidthCm')
                          ? '${scanResults['shoulderWidthCm']!.toStringAsFixed(1)} cm'
                          : 'Pending Scan'),
                      _td('33-Joint Euclidean Scale'),
                      _td('Determines push-up hand spacing & upper torso V-taper'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Hip Width (Biacromial/ASIS)'),
                      _tdBold(scanResults != null && scanResults.containsKey('hipWidthCm')
                          ? '${scanResults['hipWidthCm']!.toStringAsFixed(1)} cm'
                          : 'Pending Scan'),
                      _td('33-Joint Euclidean Scale'),
                      _td('Governs squat stance base and pelvic stability plane'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Torso Length (Sternum to Hip)'),
                      _tdBold(scanResults != null && scanResults.containsKey('torsoLengthCm')
                          ? '${scanResults['torsoLengthCm']!.toStringAsFixed(1)} cm'
                          : 'Pending Scan'),
                      _td('33-Joint Euclidean Scale'),
                      _td('Dictates forward torso inclination during deep squats'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Arm Span (Bilateral Reach)'),
                      _tdBold(scanResults != null && scanResults.containsKey('armSpanCm')
                          ? '${scanResults['armSpanCm']!.toStringAsFixed(1)} cm'
                          : '${(heightCm * 1.01).toStringAsFixed(1)} cm (Est.)'),
                      _td('33-Joint Euclidean Scale'),
                      _td('Ape index and eccentric push-up/plank lever arm length'),
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 16),

              // Section: Body Mass & Ideal Vitals
              pw.Text(
                '2. Body Mass & Devine Ideal Weight Assessment',
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0969DA')),
              ),
              pw.SizedBox(height: 8),

              pw.Table(
                border: pw.TableBorder.all(color: PdfColor.fromHex('#D0D7DE'), width: 0.8),
                children: [
                  pw.TableRow(
                    decoration: pw.BoxDecoration(color: PdfColor.fromHex('#EAEEF2')),
                    children: [
                      _th('Metric'),
                      _th('Current Value'),
                      _th('WHO / Devine Target'),
                      _th('Clinical Classification'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Weight'),
                      _tdBold('${weightKg.toStringAsFixed(1)} kg'),
                      _td(idealWeight != null && idealWeight['ideal']! > 0
                          ? '${idealWeight['min']!.toStringAsFixed(1)} - ${idealWeight['max']!.toStringAsFixed(1)} kg'
                          : '55.0 - 75.0 kg'),
                      _td(bmiCategory),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Height'),
                      _tdBold('${heightCm.toStringAsFixed(1)} cm'),
                      _td('Ground-Truth Anchor'),
                      _td('Photogrammetric Reference'),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Body Mass Index (BMI)'),
                      _tdBold(bmi.toStringAsFixed(1)),
                      _td('18.5 - 24.9 (Normal Range)'),
                      _td(bmiCategory),
                    ],
                  ),
                  pw.TableRow(
                    children: [
                      _td('Devine Ideal Weight'),
                      _tdBold(idealWeight != null && idealWeight['ideal']! > 0
                          ? '${idealWeight['ideal']!.toStringAsFixed(1)} kg'
                          : '-'),
                      _td('Devine Formula Standard'),
                      _td('Target Athletic Equilibrium'),
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 16),

              // Section: Historical Weight Log (Last 5 Entries)
              if (history.isNotEmpty) ...[
                pw.Text(
                  '3. Chronological Transformation Progress Log',
                  style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0969DA')),
                ),
                pw.SizedBox(height: 8),
                pw.Table(
                  border: pw.TableBorder.all(color: PdfColor.fromHex('#D0D7DE'), width: 0.8),
                  children: [
                    pw.TableRow(
                      decoration: pw.BoxDecoration(color: PdfColor.fromHex('#EAEEF2')),
                      children: [
                        _th('Session Date'),
                        _th('Weight (kg)'),
                        _th('Height (cm)'),
                        _th('BMI Score'),
                        _th('Status'),
                      ],
                    ),
                    ...history.take(5).map((rec) {
                      final dt = (rec['recordedAt'] != null)
                          ? DateFormat('dd MMM yyyy').format((rec['recordedAt']).toDate())
                          : '-';
                      final w = ((rec['weightKg'] as num?) ?? 0).toDouble();
                      final h = ((rec['heightCm'] as num?) ?? 0).toDouble();
                      final b = ((rec['bmi'] as num?) ?? 0).toDouble();
                      final c = (rec['bmiCategory'] as String?) ?? '-';
                      return pw.TableRow(
                        children: [
                          _td(dt),
                          _td('${w.toStringAsFixed(1)} kg'),
                          _td('${h.toStringAsFixed(0)} cm'),
                          _td(b.toStringAsFixed(1)),
                          _td(c),
                        ],
                      );
                    }),
                  ],
                ),
              ],

              pw.Spacer(),

              // Footer
              pw.Divider(color: PdfColor.fromHex('#D0D7DE')),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'BioMechAI — Final Year Project (FYP-II) Official Evaluation Deliverable',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                  ),
                  pw.Text(
                    'Powered by Google ML Kit 3D Pose & PoseC3D Deep Kinematics',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    // Save PDF file to device temp directory
    final outputDir = await getTemporaryDirectory();
    final cleanName = athleteName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    final filePath = '${outputDir.path}/BioMechAI_Assessment_$cleanName.pdf';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());

    // Share / Open native action
    await Share.shareXFiles(
      [XFile(file.path)],
      text: 'BioMechAI Physical Assessment Report for $athleteName',
      subject: 'BioMechAI Physical Assessment Report',
    );

    return file;
  }

  static pw.Widget _th(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: pw.Text(
        text,
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#24292F')),
      ),
    );
  }

  static pw.Widget _td(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(
        text,
        style: pw.TextStyle(fontSize: 8.5, color: PdfColor.fromHex('#24292F')),
      ),
    );
  }

  static pw.Widget _tdBold(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(
        text,
        style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColor.fromHex('#0969DA')),
      ),
    );
  }
}
