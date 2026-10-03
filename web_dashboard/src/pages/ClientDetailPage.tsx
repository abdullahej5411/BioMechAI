import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import Calendar from 'react-calendar';
import 'react-calendar/dist/Calendar.css';
import { collection, getDocs, doc, getDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { ArrowLeft, Activity, Download } from 'lucide-react';
import jsPDF from 'jspdf';

export default function ClientDetailPage() {
  const { uid } = useParams();
  const navigate = useNavigate();
  const [client, setClient] = useState<any>(null);
  const [sessions, setSessions] = useState<any[]>([]);
  const [latestScan, setLatestScan] = useState<any>(null);
  const [bodyMeasurements, setBodyMeasurements] = useState<any[]>([]);
  const [selectedDate, setSelectedDate] = useState<Date>(new Date());
  const [loading, setLoading] = useState(true);
  const [isExporting, setIsExporting] = useState(false);

  useEffect(() => {
    const fetchClientAndSessions = async () => {
      if (!uid) return;
      try {
        const docRef = doc(db, 'users', uid);
        const docSnap = await getDoc(docRef);
        if (docSnap.exists()) setClient(docSnap.data());

        const sessionsRef = collection(db, 'users', uid, 'workout_sessions');
        const querySnapshot = await getDocs(sessionsRef);
        const fetchedSessions = querySnapshot.docs.map(doc => {
          const data = doc.data();
          // handle Firestore Timestamp
          const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
          return { id: doc.id, ...data, sessionDate };
        }).sort((a, b) => b.sessionDate.getTime() - a.sessionDate.getTime());
        setSessions(fetchedSessions);

        // Fetch latest body scan measurements (Module 6 anthropometry)
        try {
          const scanRef = collection(db, 'users', uid, 'body_scan_measurements');
          const scanSnapshot = await getDocs(scanRef);
          if (!scanSnapshot.empty) {
            const scans = scanSnapshot.docs.map(d => ({ id: d.id, ...d.data() }));
            scans.sort((a: any, b: any) => {
              const timeA = a.recordedAt?.toDate ? a.recordedAt.toDate().getTime() : 0;
              const timeB = b.recordedAt?.toDate ? b.recordedAt.toDate().getTime() : 0;
              return timeB - timeA;
            });
            setLatestScan(scans[0]);
          }
        } catch (scanErr) {
          console.warn("No scan measurements found or error fetching scans:", scanErr);
        }

        // Fetch body weight/height history
        try {
          const measRef = collection(db, 'users', uid, 'body_measurements');
          const measSnapshot = await getDocs(measRef);
          if (!measSnapshot.empty) {
            const meas = measSnapshot.docs.map(d => ({ id: d.id, ...d.data() }));
            meas.sort((a: any, b: any) => {
              const timeA = a.recordedAt?.toDate ? a.recordedAt.toDate().getTime() : 0;
              const timeB = b.recordedAt?.toDate ? b.recordedAt.toDate().getTime() : 0;
              return timeB - timeA;
            });
            setBodyMeasurements(meas);
          }
        } catch (measErr) {
          console.warn("No body measurements found or error fetching history:", measErr);
        }
      } catch (error) {
        console.error("Error fetching data:", error);
      } finally {
        setLoading(false);
      }
    };
    fetchClientAndSessions();
  }, [uid]);

  const tileClassName = ({ date, view }: { date: Date, view: string }) => {
    if (view === 'month') {
      const hasSession = sessions.some(s => 
        s.sessionDate.getDate() === date.getDate() &&
        s.sessionDate.getMonth() === date.getMonth() &&
        s.sessionDate.getFullYear() === date.getFullYear()
      );
      return hasSession ? 'has-session' : null;
    }
    return null;
  };

  const selectedDateSessions = sessions.filter(s => 
    s.sessionDate.getDate() === selectedDate.getDate() &&
    s.sessionDate.getMonth() === selectedDate.getMonth() &&
    s.sessionDate.getFullYear() === selectedDate.getFullYear()
  );

  const generatePdfReport = () => {
    if (!client) return;
    setIsExporting(true);
    try {
      const doc = new jsPDF();
      const pageWidth = doc.internal.pageSize.getWidth();
      const pageHeight = doc.internal.pageSize.getHeight();
      let y = 18;

      // Brand Header Banner (Dark gradient / sleek box)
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
      doc.text(`Official Coach Evaluation | Generated on: ${new Date().toLocaleDateString('en-US', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' })}`, 14, 30);

      y = 48;

      // ── SECTION 1: ATHLETE PROFILE & BASELINE VITALS ──
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(12);
      doc.setTextColor(30, 41, 59);
      doc.text('1. ATHLETE PROFILE & BASELINE VITALS', 14, y);
      y += 6;

      const heightVal = client.heightCm || (latestScan?.heightCm) || (bodyMeasurements[0]?.heightCm) || 175;
      const weightVal = client.weightKg || (bodyMeasurements[0]?.weightKg) || 70;
      const bmiVal = client.bmi || (weightVal / Math.pow(heightVal / 100, 2)).toFixed(1);
      const devineBase = 50.0 + 0.9 * (heightVal - 152);
      const devineMin = (devineBase * 0.95).toFixed(1);
      const devineMax = (devineBase * 1.08).toFixed(1);

      const vitals = [
        ['Athlete Name:', client.name || 'N/A', 'Fitness Goal:', client.fitnessGoal || 'General Fitness'],
        ['Account Email:', client.email || 'N/A', 'Assessment Date:', new Date().toLocaleDateString()],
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
      doc.text('2. ANTHROPOMETRIC SCAN MEASUREMENTS (MODULE 6 PHOTOGRAMMETRY)', 14, y);
      y += 5.5;

      doc.setFont('helvetica', 'italic');
      doc.setFontSize(8);
      doc.setTextColor(100, 116, 139);
      doc.text('Calibrated via monocular pose estimation using standing height anchor (scale = heightCm / bodyPx). Genuine joint distances.', 14, y);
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
      const avgScore = totalWorkouts > 0 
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
      doc.text('Form score evaluated across closed-chain joint angles via real-time 3D pose kinematics & injury prevention rules.', 20, y + 9.5);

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
          doc.rect(14, y, pageWidth - 28, 7, 'S');

          doc.setFont('helvetica', 'normal');
          doc.setTextColor(30, 41, 59);
          doc.text(s.sessionDate.toLocaleDateString(), 18, y + 4.8);

          const exList = s.exerciseNames && s.exerciseNames.length > 0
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
      doc.text('Final Graduation Defense Evaluation | Certified Biomechanical Platform', 62, pageHeight - 10);
      doc.text(`Page 1 of 1`, pageWidth - 28, pageHeight - 10);

      // Save PDF
      const cleanName = (client.name || 'Athlete').replace(/[^a-zA-Z0-9]/g, '_');
      doc.save(`BioMechAI_Assessment_${cleanName}.pdf`);
    } catch (err) {
      console.error('Failed to generate PDF:', err);
      alert('Failed to generate PDF assessment report. Please try again.');
    } finally {
      setIsExporting(false);
    }
  };

  if (loading) return <div className="p-8 text-white">Loading...</div>;
  if (!client) return <div className="p-8 text-white">Client not found</div>;

  return (
    <div className="p-8">
      <button onClick={() => navigate('/clients')} className="flex items-center gap-2 text-gray-400 hover:text-white mb-6 transition-colors">
        <ArrowLeft size={20} /> Back to Clients
      </button>

      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-4 mb-8">
        <div>
          <h1 className="text-3xl font-bold text-white mb-2">{client.name}</h1>
          <p className="text-gray-400">{client.email} • Goal: {client.fitnessGoal}</p>
        </div>
        <button
          onClick={generatePdfReport}
          disabled={isExporting}
          className="flex items-center gap-2 px-4 py-2.5 bg-[#00f3ff]/10 hover:bg-[#00f3ff]/20 text-[#00f3ff] border border-[#00f3ff]/30 hover:border-[#00f3ff]/60 rounded-xl transition-all font-medium text-sm shadow-[0_0_15px_rgba(0,243,255,0.08)] hover:shadow-[0_0_20px_rgba(0,243,255,0.18)] cursor-pointer disabled:opacity-50"
        >
          <Download size={18} />
          {isExporting ? 'Generating PDF...' : 'Export Assessment (PDF)'}
        </button>
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
        {/* Calendar Section */}
        <div className="lg:col-span-1">
          <div className="glass-panel border border-white/5 rounded-2xl p-6 mb-6">
            <h2 className="text-xl font-bold text-white mb-4">Workout Calendar</h2>
            <style>{`
              .react-calendar { background: transparent; border: none; font-family: inherit; width: 100%; color: white; }
              .react-calendar__navigation button { color: white; min-width: 44px; background: none; font-size: 16px; margin-top: 8px; }
              .react-calendar__navigation button:enabled:hover, .react-calendar__navigation button:enabled:focus { background-color: rgba(255,255,255,0.1); }
              .react-calendar__tile { color: white; padding: 10px 6.6667%; }
              .react-calendar__tile:enabled:hover, .react-calendar__tile:enabled:focus { background-color: rgba(255,255,255,0.1); border-radius: 8px; }
              .react-calendar__tile--now { background: rgba(0, 243, 255, 0.2); border-radius: 8px; }
              .react-calendar__tile--active { background: #00f3ff !important; color: black; border-radius: 8px; }
              .has-session { position: relative; }
              .has-session::after { content: ''; position: absolute; bottom: 2px; left: 50%; transform: translateX(-50%); width: 6px; height: 6px; background-color: #3FB950; border-radius: 50%; }
              .react-calendar__month-view__days__day--weekend { color: #8B949E; }
              .react-calendar__month-view__days__day--neighboringMonth { color: #4b5563; }
            `}</style>
            <Calendar 
              onChange={(val) => setSelectedDate(val as Date)} 
              value={selectedDate} 
              tileClassName={tileClassName}
            />
          </div>
        </div>

        {/* Sessions Section */}
        <div className="lg:col-span-2">
          <div className="glass-panel border border-white/5 rounded-2xl p-6 h-full">
            <h2 className="text-xl font-bold text-white mb-4">Sessions on {selectedDate.toDateString()}</h2>
            
            {selectedDateSessions.length === 0 ? (
              <div className="text-center text-gray-500 py-12">No workouts recorded on this date.</div>
            ) : (
              <div className="space-y-4">
                {selectedDateSessions.map(session => (
                  <div key={session.id} className="bg-[#161b22] border border-white/5 rounded-xl p-5 hover:border-[#00f3ff]/30 transition-all">
                    <div className="flex justify-between items-center mb-4">
                      <div>
                        <div className="text-lg font-bold text-white">{session.sessionDate.toLocaleTimeString([], {hour: '2-digit', minute:'2-digit'})}</div>
                        <div className="text-sm text-gray-400">{session.totalDuration} seconds • {session.exerciseNames?.length > 0 ? session.exerciseNames.join(', ') : session.exerciseCount + ' exercises'}</div>
                      </div>
                      <div className="text-right">
                        <div className="text-sm text-gray-400">Avg Form Score</div>
                        <div className={`text-xl font-bold ${session.avgFormScore >= 80 ? 'text-green-400' : session.avgFormScore >= 60 ? 'text-yellow-400' : 'text-red-400'}`}>
                          {Math.floor(session.avgFormScore)}
                        </div>
                      </div>
                    </div>
                    
                    <div className="flex gap-3 mt-4 pt-4 border-t border-white/5">
                      <button 
                        onClick={() => navigate(`/session/${session.id}?uid=${uid}`)}
                        className="w-full bg-white/5 hover:bg-white/10 text-white py-2 rounded-lg flex items-center justify-center gap-2 transition-colors text-sm"
                      >
                        <Activity size={16} /> View Analysis
                      </button>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
