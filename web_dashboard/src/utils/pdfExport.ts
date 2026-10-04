import jsPDF from 'jspdf';

export interface AssessmentPdfData {
  athlete: {
    name?: string;
    email?: string;
    fitnessGoal?: string;
    heightCm?: number;
    weightKg?: number;
    bmi?: number;
  };
  sessions: any[];
  latestScan?: {
    shoulderWidthCm?: number;
    hipWidthCm?: number;
    torsoLengthCm?: number;
    armSpanCm?: number;
    heightCm?: number;
  };
  bodyMeasurements?: Array<{
    heightCm?: number;
    weightKg?: number;
  }>;
}

export function generateAssessmentPdf({ athlete, sessions, latestScan, bodyMeasurements = [] }: AssessmentPdfData) {
  const doc = new jsPDF();
  const pageWidth = doc.internal.pageSize.getWidth();
  const pageHeight = doc.internal.pageSize.getHeight();
  let y = 18;

  // Brand Header Banner
  doc.setFillColor(15, 23, 42); // #0f172a
  doc.rect(0, 0, pageWidth, 38, 'F');

  // Cyan Accent Line
  doc.setFillColor(0, 243, 255); // #00f3ff
  doc.rect(0, 38, pageWidth, 2, 'F');

  // Title & Subtitle
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(18);
  doc.setTextColor(0, 243, 255);
  doc.text('BioMechAI CLINICAL ASSESSMENT REPORT', 14, 16);

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(9);
  doc.setTextColor(148, 163, 184);
  doc.text('Computer Vision Kinematics & Monocular Anthropometric Tracking', 14, 23);
  doc.text(
    `Official Assessment | Generated on: ${new Date().toLocaleDateString('en-US', {
      day: 'numeric',
      month: 'short',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    })}`,
    14,
    30
  );

  y = 48;

  // ── SECTION 1: ATHLETE PROFILE & BASELINE VITALS ──
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(12);
  doc.setTextColor(30, 41, 59);
  doc.text('1. ATHLETE PROFILE & BASELINE VITALS', 14, y);
  y += 6;

  const heightVal = athlete.heightCm || latestScan?.heightCm || bodyMeasurements[0]?.heightCm || 175;
  const weightVal = athlete.weightKg || bodyMeasurements[0]?.weightKg || 70;
  const bmiVal = athlete.bmi || Number((weightVal / Math.pow(heightVal / 100, 2)).toFixed(1));
  const devineBase = 50.0 + 0.9 * (heightVal - 152);
  const devineMin = (devineBase * 0.95).toFixed(1);
  const devineMax = (devineBase * 1.08).toFixed(1);

  const vitals = [
    ['Athlete Name:', athlete.name || 'N/A', 'Fitness Goal:', athlete.fitnessGoal || 'General Fitness'],
    ['Account Email:', athlete.email || 'N/A', 'Assessment Date:', new Date().toLocaleDateString()],
    ['Body Height:', `${heightVal} cm`, 'Current Weight:', `${weightVal} kg`],
    ['Calculated BMI:', `${bmiVal} kg/m²`, 'Devine Ideal Range:', `${devineMin} - ${devineMax} kg`],
  ];

  doc.setFontSize(8.5);
  doc.setDrawColor(226, 232, 240);

  vitals.forEach((row) => {
    doc.setFillColor(248, 250, 252);
    doc.rect(14, y, pageWidth - 28, 7.5, 'F');
    doc.rect(14, y, pageWidth - 28, 7.5, 'S');

    doc.setFont('helvetica', 'bold');
    doc.setTextColor(71, 85, 105);
    doc.text(row[0], 18, y + 5);

    doc.setFont('helvetica', 'normal');
    doc.setTextColor(15, 23, 42);
    doc.text(String(row[1]), 56, y + 5);

    doc.setFont('helvetica', 'bold');
    doc.setTextColor(71, 85, 105);
    doc.text(row[2], 110, y + 5);

    doc.setFont('helvetica', 'normal');
    doc.setTextColor(15, 23, 42);
    doc.text(String(row[3]), 155, y + 5);

    y += 7.5;
  });

  y += 8;

  // ── SECTION 2: ANTHROPOMETRIC MEASUREMENTS (MODULE 6) ──
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(12);
  doc.setTextColor(30, 41, 59);
  doc.text('2. ANTHROPOMETRIC SCAN MEASUREMENTS (PHOTOGRAMMETRY)', 14, y);
  y += 5.5;

  doc.setFont('helvetica', 'italic');
  doc.setFontSize(8);
  doc.setTextColor(100, 116, 139);
  doc.text(
    'Calibrated via monocular pose estimation using standing height anchor (scale = heightCm / bodyPx). Genuine joint distances.',
    14,
    y
  );
  y += 5.5;

  // Table Header
  doc.setFillColor(15, 23, 42);
  doc.rect(14, y, pageWidth - 28, 7.5, 'F');
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(8.5);
  doc.setTextColor(255, 255, 255);
  doc.text('Anatomical Lever', 18, y + 5);
  doc.text('Measured Dimension', 75, y + 5);
  doc.text('Biomechanical Role / Functional Significance', 125, y + 5);
  y += 7.5;

  const anthropometryData = [
    {
      name: 'Biacromial Shoulder Width',
      value: latestScan?.shoulderWidthCm ? `${latestScan.shoulderWidthCm.toFixed(1)} cm` : 'Pending Auto-Scan',
      role: 'Upper torso structural frame; posture & push leverage',
    },
    {
      name: 'Bi-iliac Hip Width',
      value: latestScan?.hipWidthCm ? `${latestScan.hipWidthCm.toFixed(1)} cm` : 'Pending Auto-Scan',
      role: 'Pelvic stability anchor; squat base & knee tracking',
    },
    {
      name: 'Suprasternal-Hip Torso Length',
      value: latestScan?.torsoLengthCm ? `${latestScan.torsoLengthCm.toFixed(1)} cm` : 'Pending Auto-Scan',
      role: 'Moment arm during sagittal spine extension & planks',
    },
    {
      name: 'Total Wrist-to-Wrist Arm Span',
      value: latestScan?.armSpanCm ? `${latestScan.armSpanCm.toFixed(1)} cm` : 'Pending Auto-Scan',
      role: 'Ape index & mechanical advantage in upper body reps',
    },
  ];

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(8.5);
  anthropometryData.forEach((item, idx) => {
    const bg = idx % 2 === 0 ? 255 : 248;
    doc.setFillColor(bg, bg, bg);
    doc.rect(14, y, pageWidth - 28, 7.5, 'F');
    doc.setDrawColor(226, 232, 240);
    doc.rect(14, y, pageWidth - 28, 7.5, 'S');

    doc.setFont('helvetica', 'bold');
    doc.setTextColor(30, 41, 59);
    doc.text(item.name, 18, y + 5);

    doc.setFont('helvetica', 'bold');
    doc.setTextColor(0, 150, 170);
    doc.text(item.value, 75, y + 5);

    doc.setFont('helvetica', 'normal');
    doc.setTextColor(71, 85, 105);
    doc.text(item.role, 125, y + 5);

    y += 7.5;
  });

  y += 8;

  // ── SECTION 3: WORKOUT PROGRESSION & FORM SUMMARY ──
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(12);
  doc.setTextColor(30, 41, 59);
  doc.text('3. WORKOUT PROGRESSION & FORM PERFORMANCE SUMMARY', 14, y);
  y += 5.5;

  const totalWorkouts = sessions.length;
  const avgScore =
    totalWorkouts > 0
      ? Math.round(sessions.reduce((acc, s) => acc + (s.avgFormScore || 0), 0) / totalWorkouts)
      : 0;

  doc.setFillColor(241, 245, 249);
  doc.rect(14, y, pageWidth - 28, 12, 'F');
  doc.setDrawColor(203, 213, 225);
  doc.rect(14, y, pageWidth - 28, 12, 'S');

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(8.5);
  doc.setTextColor(30, 41, 59);
  doc.text(`Total Sessions Logged: ${totalWorkouts}`, 20, y + 5);
  doc.text(`Cumulative Avg Form Score: ${avgScore}%`, 80, y + 5);
  doc.text(`Attendance Status: ${totalWorkouts >= 3 ? 'Active & Consistent' : 'Building Baseline'}`, 140, y + 5);

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(7.5);
  doc.setTextColor(100, 116, 139);
  doc.text(
    'Form score evaluated across closed-chain joint angles via real-time 3D pose kinematics & injury prevention rules.',
    20,
    y + 9.5
  );

  y += 16;

  // Recent Sessions Table
  if (sessions.length > 0) {
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(8.5);
    doc.setFillColor(15, 23, 42);
    doc.rect(14, y, pageWidth - 28, 7, 'F');
    doc.setTextColor(255, 255, 255);
    doc.text('Date', 18, y + 4.8);
    doc.text('Exercises Performed', 60, y + 4.8);
    doc.text('Duration', 135, y + 4.8);
    doc.text('Avg Form Score', 165, y + 4.8);
    y += 7;

    doc.setFont('helvetica', 'normal');
    sessions.slice(0, 5).forEach((s, idx) => {
      const bg = idx % 2 === 0 ? 255 : 248;
      doc.setFillColor(bg, bg, bg);
      doc.rect(14, y, pageWidth - 28, 7, 'F');
      doc.setDrawColor(226, 232, 240);
      doc.rect(14, y, pageWidth - 28, 7.5, 'S');

      doc.setFont('helvetica', 'normal');
      doc.setTextColor(30, 41, 59);
      const sDate = s.sessionDate?.toLocaleDateString ? s.sessionDate.toLocaleDateString() : new Date(s.sessionDate).toLocaleDateString();
      doc.text(sDate, 18, y + 4.8);

      const exList =
        s.exerciseNames && s.exerciseNames.length > 0
          ? s.exerciseNames.slice(0, 2).join(', ') + (s.exerciseNames.length > 2 ? '...' : '')
          : `${s.exerciseCount || 1} exercises`;
      doc.text(exList, 60, y + 4.8);

      doc.text(`${s.totalDuration || 0}s`, 135, y + 4.8);

      const score = Math.round(s.avgFormScore || 0);
      doc.setFont('helvetica', 'bold');
      if (score >= 80) doc.setTextColor(34, 197, 94);
      else if (score >= 60) doc.setTextColor(234, 179, 8);
      else doc.setTextColor(239, 68, 68);
      doc.text(`${score}%`, 165, y + 4.8);

      y += 7;
    });
  }

  // Page Footer
  doc.setDrawColor(226, 232, 240);
  doc.line(14, pageHeight - 16, pageWidth - 14, pageHeight - 16);

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(8);
  doc.setTextColor(15, 23, 42);
  doc.text('BioMechAI Clinical System', 14, pageHeight - 10);

  doc.setFont('helvetica', 'normal');
  doc.setTextColor(148, 163, 184);
  doc.text('AI-Powered Biomechanical Analysis & Athletic Assessment Platform', 62, pageHeight - 10);
  doc.text(`Page 1 of 1`, pageWidth - 28, pageHeight - 10);

  // Save PDF using DOM-attached anchor (Fixes Chromium blob UUID download bug)
  const cleanName = (athlete.name || 'Athlete').replace(/[^a-zA-Z0-9]/g, '_');
  const filename = `BioMechAI_Assessment_${cleanName}.pdf`;

  try {
    const blob = doc.output('blob');
    const pdfBlob = new Blob([blob], { type: 'application/pdf' });
    const blobUrl = URL.createObjectURL(pdfBlob);

    const downloadLink = document.createElement('a');
    downloadLink.href = blobUrl;
    downloadLink.download = filename;
    downloadLink.style.display = 'none';
    document.body.appendChild(downloadLink);
    downloadLink.click();

    setTimeout(() => {
      if (document.body.contains(downloadLink)) {
        document.body.removeChild(downloadLink);
      }
      URL.revokeObjectURL(blobUrl);
    }, 1500);
  } catch (err) {
    console.warn("Direct DOM blob download fallback to doc.save:", err);
    doc.save(filename);
  }
}
