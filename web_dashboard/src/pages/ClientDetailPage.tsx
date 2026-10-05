import { motion, AnimatePresence } from 'framer-motion';
import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import Calendar from 'react-calendar';
import 'react-calendar/dist/Calendar.css';
import { collection, getDocs, doc, getDoc, updateDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { ArrowLeft, Activity, Download, UserMinus } from 'lucide-react';
import { generateAssessmentPdf } from '../utils/pdfExport';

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
  const [isRemoveModalOpen, setIsRemoveModalOpen] = useState(false);
  const [isRemoving, setIsRemoving] = useState(false);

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

        // Fetch latest body scan measurements (anthropometry)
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

    const handleRemoveAthlete = async () => {
    if (!uid) return;
    setIsRemoving(true);
    try {
      await updateDoc(doc(db, 'users', uid), {
        trainerId: null,
        trainerName: null
      });
      navigate('/clients');
    } catch (err) {
      console.error("Error removing athlete:", err);
      alert("Failed to remove athlete. Please try again.");
    } finally {
      setIsRemoving(false);
      setIsRemoveModalOpen(false);
    }
  };

  const generatePdfReport = async () => {
    if (!client || !uid) return;
    setIsExporting(true);
    try {
      const enrichedSessions = await Promise.all(sessions.map(async (s) => {
        if (s.exerciseBlocks && s.exerciseBlocks.length > 0) return s;
        try {
          const exRef = collection(db, 'users', uid, 'workout_sessions', s.id, 'exercises');
          const exSnap = await getDocs(exRef);
          if (!exSnap.empty) {
            const blocks = exSnap.docs.map(ed => ({ id: ed.id, ...ed.data() }));
            return { ...s, exerciseBlocks: blocks };
          }
        } catch {
          // fallback
        }
        return s;
      }));

      generateAssessmentPdf({
        athlete: client,
        sessions: enrichedSessions,
        latestScan,
        bodyMeasurements,
      });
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
        <div className="flex flex-wrap items-center gap-3">
          <button
            onClick={generatePdfReport}
            disabled={isExporting}
            className="flex items-center gap-2 px-4 py-2.5 bg-[#00f3ff]/10 hover:bg-[#00f3ff]/20 text-[#00f3ff] border border-[#00f3ff]/30 hover:border-[#00f3ff]/60 rounded-xl transition-all font-medium text-sm shadow-[0_0_15px_rgba(0,243,255,0.08)] hover:shadow-[0_0_20px_rgba(0,243,255,0.18)] cursor-pointer disabled:opacity-50"
          >
            <Download size={18} />
            {isExporting ? 'Generating PDF...' : 'Export Assessment (PDF)'}
          </button>
          <button
            onClick={() => setIsRemoveModalOpen(true)}
            className="flex items-center gap-2 px-4 py-2.5 bg-rose-500/10 hover:bg-rose-500/20 text-rose-400 border border-rose-500/30 hover:border-rose-500/60 rounded-xl transition-all font-medium text-sm cursor-pointer"
          >
            <UserMinus size={18} />
            Remove from Roster
          </button>
        </div>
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
    
      {/* Confirm Remove from Roster Modal */}
      <AnimatePresence>
        {isRemoveModalOpen && (
          <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
            <motion.div
              initial={{ opacity: 0, scale: 0.95 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={{ opacity: 0, scale: 0.95 }}
              className="glass-panel w-full max-w-md p-6 sm:p-8 rounded-3xl border border-rose-500/20 shadow-2xl relative"
            >
              <div className="w-12 h-12 rounded-2xl bg-rose-500/10 border border-rose-500/30 text-rose-400 flex items-center justify-center mb-4">
                <UserMinus size={24} />
              </div>

              <h3 className="text-lg font-bold text-white mb-2">Remove {client.name} from Roster?</h3>
              <p className="text-xs sm:text-sm text-gray-300 mb-6 leading-relaxed">
                This athlete will return to independent training mode, and their workout sessions and telemetry will no longer be visible on your coach portal.
              </p>

              <div className="flex items-center justify-end gap-3">
                <button
                  type="button"
                  onClick={() => setIsRemoveModalOpen(false)}
                  disabled={isRemoving}
                  className="py-2.5 px-4 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold transition-all cursor-pointer"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  onClick={handleRemoveAthlete}
                  disabled={isRemoving}
                  className="py-2.5 px-5 rounded-xl bg-rose-500 hover:bg-rose-600 text-white text-xs font-semibold transition-all cursor-pointer disabled:opacity-50"
                >
                  {isRemoving ? 'Removing...' : 'Confirm Removal'}
                </button>
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>
    </div>
  );
}