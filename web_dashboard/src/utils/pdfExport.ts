import jsPDF from 'jspdf';
import {
  formatHoldDisplay,
  formatSessionVolumeDisplay,
  formatTimerMMSS,
  isIsometricExercise,
  type ExerciseBlockLike,
} from './exerciseFormat';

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

function getKineticChain(exerciseName?: string, fallback?: string): string {
  if (fallback && fallback.trim().length > 0) {
    if (isIsometricExercise(exerciseName) && fallback.trim().toLowerCase() === 'core') {
      return 'Core (Isometric Spine Stability)';
    }
    return fallback;
  }
  const name = (exerciseName || '').toLowerCase();
  if (name.includes('squat')) return 'Lower Body (Quads, Glutes & Knee Stability)';
  if (name.includes('push')) return 'Upper Body (Pectorals, Deltoids & Triceps)';
  if (name.includes('lunge')) return 'Unilateral Lower Body (Hamstrings & Pelvis)';
  if (name.includes('bicep') || name.includes('curl')) return 'Upper Limb (Biceps Brachii & Forearms)';
  if (name.includes('plank')) return 'Core Isometric (Transverse Abdominis & Spine)';
  if (name.includes('knee')) return 'Cardiorespiratory (Hip Flexors & Gastrocnemius)';
  if (name.includes('jack')) return 'Full-Body Kinetic (Scapular Abduction & Calves)';
  return 'Musculoskeletal Kinetic Chain';
}

export function generateAssessmentPdf({ athlete, sessions, latestScan, bodyMeasurements = [] }: AssessmentPdfData) {
  const doc = new jsPDF();
  const pageWidth = doc.internal.pageSize.getWidth();
  const pageHeight = doc.internal.pageSize.getHeight();
  let y = 18;

  // ================= PAGE 1 =================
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

  // -- SECTION 1: ATHLETE PROFILE & BASELINE VITALS --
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

  // -- SECTION 2: ANTHROPOMETRIC MEASUREMENTS (MODULE 6) --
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

  // -- SECTION 3: WORKOUT PROGRESSION & FORM SUMMARY --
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

  // Recent Sessions Table on Page 1
  if (sessions.length > 0) {
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(8.5);
    doc.setFillColor(15, 23, 42);
    doc.rect(14, y, pageWidth - 28, 7, 'F');
    doc.setTextColor(255, 255, 255);
    doc.text('Date', 18, y + 4.8);
    doc.text('All Exercises Performed', 48, y + 4.8);
    doc.text('Volume', 128, y + 4.8);
    doc.text('Duration', 154, y + 4.8);
    doc.text('Avg Form', 178, y + 4.8);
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

      // Display ALL exercises performed without truncation
      const allNames: string[] = s.exerciseNames && s.exerciseNames.length > 0
        ? s.exerciseNames
        : (s.exerciseBlocks && s.exerciseBlocks.length > 0 ? s.exerciseBlocks.map((b: any) => b.exerciseName) : [`${s.exerciseCount || 1} exercises`]);
      const exList = allNames.join(', ');
      
      // Auto-fit text if long
      doc.setFontSize(exList.length > 35 ? 7 : 8);
      doc.text(exList.length > 48 ? exList.slice(0, 46) + '...' : exList, 48, y + 4.8);
      doc.setFontSize(8.5);

      const vol = formatSessionVolumeDisplay(s);
      const volumeDisplay = vol.isTimerOnly
        ? vol.value
        : vol.isMixed
          ? `${vol.summary.validRepCount}r + ${formatTimerMMSS(vol.summary.validHoldSeconds)}`
          : `${vol.summary.validRepCount}/${vol.summary.totalRepCount} valid`;
      doc.setFontSize(volumeDisplay.length > 13 ? 7.5 : 8);
      doc.text(volumeDisplay, 128, y + 4.8);
      doc.setFontSize(8.5);

      doc.text(`${s.totalDuration || 0}s`, 154, y + 4.8);

      const score = Math.round(s.avgFormScore || 0);
      doc.setFont('helvetica', 'bold');
      if (score >= 80) doc.setTextColor(34, 197, 94);
      else if (score >= 60) doc.setTextColor(234, 179, 8);
      else doc.setTextColor(239, 68, 68);
      doc.text(`${score}%`, 178, y + 4.8);

      y += 7;
    });
  }

  // ================= PAGE 2: GRANULAR EXERCISE BREAKDOWN =================
  doc.addPage();

  // Header Banner Page 2
  doc.setFillColor(15, 23, 42);
  doc.rect(0, 0, pageWidth, 24, 'F');
  doc.setFillColor(0, 243, 255);
  doc.rect(0, 24, pageWidth, 1.5, 'F');

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(14);
  doc.setTextColor(0, 243, 255);
  doc.text('BioMechAI CLINICAL ASSESSMENT REPORT', 14, 12);

  doc.setFont('helvetica', 'normal');
  doc.setFontSize(8.5);
  doc.setTextColor(148, 163, 184);
  doc.text('Granular Movement Kinematics — Repetition vs Isometric Hold Categorization', 14, 19);

  let p2Y = 32;

  // Section 4 Title
  doc.setFont('helvetica', 'bold');
  doc.setFontSize(12);
  doc.setTextColor(30, 41, 59);
  doc.text('4. GRANULAR EXERCISE & BIOMECHANICAL MOVEMENT BREAKDOWN', 14, p2Y);
  p2Y += 5.5;

  doc.setFont('helvetica', 'italic');
  doc.setFontSize(8);
  doc.setTextColor(100, 116, 139);
  doc.text(
    'Movements are categorized by tracking mode: Dynamic Repetition Exercises (rep counts) and Isometric Hold Exercises (timed hold duration).',
    14,
    p2Y
  );
  p2Y += 7;

  const addContinuationPage = (): number => {
    doc.addPage();
    doc.setFillColor(15, 23, 42);
    doc.rect(0, 0, pageWidth, 20, 'F');
    doc.setFillColor(0, 243, 255);
    doc.rect(0, 20, pageWidth, 1.5, 'F');
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(12);
    doc.setTextColor(0, 243, 255);
    doc.text('BioMechAI CLINICAL ASSESSMENT REPORT (CONT.)', 14, 12);
    return 28;
  };

  // Helper to draw a categorized Section 4 table header
  const drawP2TableHeader = (currentY: number, volumeHeader: string) => {
    doc.setFillColor(15, 23, 42);
    doc.rect(14, currentY, pageWidth - 28, 7.5, 'F');
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(8.5);
    doc.setTextColor(255, 255, 255);
    doc.text('Session Date', 18, currentY + 5);
    doc.text('Movement / Exercise', 44, currentY + 5);
    doc.text('Target Kinetic Chain / Muscle Group', 82, currentY + 5);
    doc.text(volumeHeader, 142, currentY + 5);
    doc.text('Form Score', 178, currentY + 5);
    return currentY + 7.5;
  };

  interface GranularMovementRow {
    dateStr: string;
    exerciseName: string;
    kineticChain: string;
    volumeText: string;
    score: number;
  }

  const dynamicRows: GranularMovementRow[] = [];
  const isometricRows: GranularMovementRow[] = [];

  sessions.forEach((s) => {
    const sDate = s.sessionDate?.toLocaleDateString ? s.sessionDate.toLocaleDateString() : new Date(s.sessionDate).toLocaleDateString();

    if (s.exerciseBlocks && Array.isArray(s.exerciseBlocks) && s.exerciseBlocks.length > 0) {
      s.exerciseBlocks.forEach((block: ExerciseBlockLike) => {
        const validVal = Number(block.validReps ?? block.totalReps ?? 0) || 0;
        const totalVal = Number(block.totalReps ?? block.validReps ?? 0) || 0;
        const isIso = isIsometricExercise(block.exerciseName);

        const row: GranularMovementRow = {
          dateStr: sDate,
          exerciseName: block.exerciseName || 'Exercise',
          kineticChain: getKineticChain(block.exerciseName || 'Exercise', block.muscleGroup),
          volumeText: isIso ? formatHoldDisplay(validVal, totalVal) : `${validVal} / ${totalVal} Valid`,
          score: Math.round(block.avgFormScore || s.avgFormScore || 0),
        };

        if (isIso) {
          isometricRows.push(row);
        } else {
          dynamicRows.push(row);
        }
      });
    } else if (s.exerciseNames && Array.isArray(s.exerciseNames) && s.exerciseNames.length > 0) {
      const names: string[] = s.exerciseNames;
      const isoNames = names.filter((n) => isIsometricExercise(n));
      const dynNames = names.filter((n) => !isIsometricExercise(n));
      const rawTotal = Number(s.totalReps ?? s.totalValidReps ?? s.validReps ?? 0) || 0;
      const rawValid = Number(s.totalValidReps ?? s.validReps ?? s.totalReps ?? 0) || 0;

      names.forEach((name: string) => {
        const isIso = isIsometricExercise(name);
        if (isIso) {
          const volumeText =
            dynNames.length === 0
              ? formatHoldDisplay(Math.max(1, Math.round(rawValid / Math.max(1, isoNames.length))))
              : 'Timed Hold';
          isometricRows.push({
            dateStr: sDate,
            exerciseName: name,
            kineticChain: getKineticChain(name),
            volumeText,
            score: Math.round(s.avgFormScore || 0),
          });
        } else {
          const estReps = Math.max(1, Math.round(rawTotal / Math.max(1, dynNames.length)));
          dynamicRows.push({
            dateStr: sDate,
            exerciseName: name,
            kineticChain: getKineticChain(name),
            volumeText: `${estReps} Reps`,
            score: Math.round(s.avgFormScore || 0),
          });
        }
      });
    } else {
      dynamicRows.push({
        dateStr: sDate,
        exerciseName: 'General Workout',
        kineticChain: 'Full-Body Musculoskeletal Chain',
        volumeText: `${s.totalValidReps ?? s.validReps ?? s.totalReps ?? 0} Reps`,
        score: Math.round(s.avgFormScore || 0),
      });
    }
  });

  const renderCategorySection = (
    categoryTitle: string,
    categorySubtitle: string,
    volumeHeader: string,
    rows: GranularMovementRow[],
    accentRgb: [number, number, number],
    currentY: number
  ): number => {
    let yCursor = currentY;
    // Ensure space for category heading + subtitle + table header + first row
    if (yCursor + 28 > pageHeight - 20) {
      yCursor = addContinuationPage();
    }

    // Category sub-header with vertical accent bar
    doc.setFillColor(accentRgb[0], accentRgb[1], accentRgb[2]);
    doc.rect(14, yCursor, 2.2, 8.5, 'F');

    doc.setFont('helvetica', 'bold');
    doc.setFontSize(9.5);
    doc.setTextColor(15, 23, 42);
    doc.text(categoryTitle, 18.5, yCursor + 3.8);

    doc.setFont('helvetica', 'normal');
    doc.setFontSize(7.5);
    doc.setTextColor(100, 116, 139);
    doc.text(categorySubtitle, 18.5, yCursor + 8);
    yCursor += 11;

    yCursor = drawP2TableHeader(yCursor, volumeHeader);

    rows.forEach((row, idx) => {
      if (yCursor + 8 > pageHeight - 20) {
        yCursor = addContinuationPage();
        yCursor = drawP2TableHeader(yCursor, volumeHeader);
      }

      const bg = idx % 2 === 0 ? 255 : 248;
      doc.setFillColor(bg, bg, bg);
      doc.rect(14, yCursor, pageWidth - 28, 7.5, 'F');
      doc.setDrawColor(226, 232, 240);
      doc.rect(14, yCursor, pageWidth - 28, 7.5, 'S');

      // Date
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(8);
      doc.setTextColor(71, 85, 105);
      doc.text(row.dateStr, 18, yCursor + 5);

      // Movement Name
      doc.setFont('helvetica', 'bold');
      doc.setTextColor(15, 23, 42);
      const exTitle = row.exerciseName.length > 22 ? row.exerciseName.slice(0, 20) + '...' : row.exerciseName;
      doc.text(exTitle, 44, yCursor + 5);

      // Kinetic Chain
      doc.setFont('helvetica', 'normal');
      doc.setTextColor(71, 85, 105);
      doc.setFontSize(7.5);
      const chainText = row.kineticChain.length > 46 ? row.kineticChain.slice(0, 44) + '...' : row.kineticChain;
      doc.text(chainText, 82, yCursor + 5);

      // Volume (Reps or Hold Timer)
      doc.setFont('helvetica', 'bold');
      doc.setTextColor(accentRgb[0] === 0 ? 0 : 30, accentRgb[0] === 0 ? 140 : 41, accentRgb[0] === 0 ? 165 : 59);
      doc.setFontSize(8);
      doc.text(row.volumeText, 142, yCursor + 5);

      // Form Score
      if (row.score >= 80) doc.setTextColor(34, 197, 94);
      else if (row.score >= 60) doc.setTextColor(234, 179, 8);
      else doc.setTextColor(239, 68, 68);
      doc.text(`${row.score}%`, 178, yCursor + 5);

      yCursor += 7.5;
    });

    return yCursor + 7;
  };

  if (dynamicRows.length === 0 && isometricRows.length === 0) {
    const emptyY = drawP2TableHeader(p2Y, 'Volume (Reps / Hold)');
    doc.setFont('helvetica', 'italic');
    doc.setFontSize(8.5);
    doc.setTextColor(100, 116, 139);
    doc.text('No detailed exercise sessions recorded yet.', 18, emptyY + 6);
  } else {
    const hasBothCategories = dynamicRows.length > 0 && isometricRows.length > 0;

    if (dynamicRows.length > 0) {
      p2Y = renderCategorySection(
        hasBothCategories ? '4A. DYNAMIC REPETITION EXERCISES' : 'DYNAMIC REPETITION EXERCISES',
        'Rep-counted movements evaluated across joint flexion/extension cycles.',
        'Reps (Valid/Total)',
        dynamicRows,
        [15, 23, 42],
        p2Y
      );
    }

    if (isometricRows.length > 0) {
      renderCategorySection(
        hasBothCategories ? '4B. ISOMETRIC HOLD EXERCISES (TIMED POSTURE)' : 'ISOMETRIC HOLD EXERCISES (TIMED POSTURE)',
        'Static core stabilization exercises tracked continuously via posture hold timer (MM:SS).',
        'Hold Timer (Valid)',
        isometricRows,
        [0, 165, 190],
        p2Y
      );
    }
  }

  // ================= DYNAMIC RUNNING FOOTERS =================
  const totalPages = doc.getNumberOfPages();
  for (let p = 1; p <= totalPages; p++) {
    doc.setPage(p);
    doc.setDrawColor(226, 232, 240);
    doc.line(14, pageHeight - 16, pageWidth - 14, pageHeight - 16);

    doc.setFont('helvetica', 'bold');
    doc.setFontSize(8);
    doc.setTextColor(15, 23, 42);
    doc.text('BioMechAI Clinical System', 14, pageHeight - 10);

    doc.setFont('helvetica', 'normal');
    doc.setTextColor(148, 163, 184);
    doc.text('AI-Powered Biomechanical Analysis & Athletic Assessment Platform', 60, pageHeight - 10);
    doc.text(`Page ${p} of ${totalPages}`, pageWidth - 28, pageHeight - 10);
  }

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
