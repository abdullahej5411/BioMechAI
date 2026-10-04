import { useEffect, useState, useRef } from 'react';
import { db } from '../firebase';
import { collection, query, where, getDocs, doc, updateDoc } from 'firebase/firestore';
import { XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer, AreaChart, Area } from 'recharts';
import { motion, AnimatePresence } from 'framer-motion';
import { Target, Activity, Flame, Users, ChevronDown, Check, Download, Mail, X, UserCheck, Shield } from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import { generateAssessmentPdf } from '../utils/pdfExport';

export default function DashboardHome() {
  const { currentUser, userProfile, refreshProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';

  const [clients, setClients] = useState<any[]>([]);
  const [selectedClient, setSelectedClient] = useState<any | null>(null);
  const [sessions, setSessions] = useState<any[]>([]);
  const [latestScan, setLatestScan] = useState<any | null>(null);
  const [bodyMeasurements, setBodyMeasurements] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [isExporting, setIsExporting] = useState(false);

  const [isDropdownOpen, setIsDropdownOpen] = useState(false);
  const dropdownRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const handleClickOutside = (event: MouseEvent) => {
      if (dropdownRef.current && !dropdownRef.current.contains(event.target as Node)) {
        setIsDropdownOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  // Fetch data based on role
  useEffect(() => {
    if (!currentUser) return;
    const uid = currentUser.uid;

    if (isCoach) {
      // COACH MODE: Fetch clients (excluding self)
      async function fetchClients() {
        try {
          const q = query(collection(db, 'users'), where('role', '==', 'user'));
          const snap = await getDocs(q);
          const fetched = snap.docs
            .map(d => ({ uid: d.id, ...d.data() }))
            .filter(c => c.uid !== uid && (c as any).trainerId === uid); // ONLY this coach's assigned athletes!

          setClients(fetched);
          
          if (fetched.length > 0) {
            handleSelectClient(fetched[0]);
          } else {
            setLoading(false);
          }
        } catch (err) {
          console.error(err);
          setLoading(false);
        }
      }
      fetchClients();
    } else {
      // ATHLETE MODE: Fetch own workouts directly
      async function fetchOwnData() {
        try {
          // 1. Fetch own workout sessions
          const sRef = collection(db, 'users', uid, 'workout_sessions');
          const snap = await getDocs(sRef);
          const fetchedSessions = snap.docs
            .map(d => {
              const data = d.data();
              const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
              return { id: d.id, ...data, sessionDate };
            })
            .sort((a, b) => a.sessionDate.getTime() - b.sessionDate.getTime());
          setSessions(fetchedSessions);

          // 2. Fetch latest body scan measurements (anthropometry)
          try {
            const scanRef = collection(db, 'users', uid, 'body_scan_measurements');
            const scanSnap = await getDocs(scanRef);
            if (!scanSnap.empty) {
              const scans = scanSnap.docs.map(d => ({ id: d.id, ...d.data() }));
              scans.sort((a: any, b: any) => {
                const timeA = a.recordedAt?.toDate ? a.recordedAt.toDate().getTime() : 0;
                const timeB = b.recordedAt?.toDate ? b.recordedAt.toDate().getTime() : 0;
                return timeB - timeA;
              });
              setLatestScan(scans[0]);
            }
          } catch (e) {
            console.warn("No scan records:", e);
          }

          // 3. Fetch body measurements
          try {
            const measRef = collection(db, 'users', uid, 'body_measurements');
            const measSnap = await getDocs(measRef);
            if (!measSnap.empty) {
              setBodyMeasurements(measSnap.docs.map(d => ({ id: d.id, ...d.data() })));
            }
          } catch (e) {
            console.warn("No measurement records:", e);
          }
        } catch (err) {
          console.error("Error loading athlete data:", err);
        } finally {
          setLoading(false);
        }
      }
      fetchOwnData();
    }
  }, [currentUser, isCoach]);

  const handleSelectClient = async (client: any) => {
    setSelectedClient(client);
    try {
      const q = collection(db, 'users', client.uid, 'workout_sessions');
      const snap = await getDocs(q);
      const fetchedSessions = snap.docs.map(d => {
        const data = d.data();
        const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
        return { id: d.id, ...data, sessionDate };
      }).sort((a, b) => a.sessionDate.getTime() - b.sessionDate.getTime());
      setSessions(fetchedSessions);
    } catch (err) {
      console.error(err);
    } finally {
      setLoading(false);
    }
  };

  const [inviteActionLoading, setInviteActionLoading] = useState(false);

  const handleAcceptInvite = async () => {
    if (!currentUser || !userProfile?.pendingCoachRequest) return;
    setInviteActionLoading(true);
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        trainerId: userProfile.pendingCoachRequest.coachId,
        trainerName: userProfile.pendingCoachRequest.coachName,
        pendingCoachRequest: null
      });
      if (refreshProfile) await refreshProfile();
    } catch (err) {
      console.error("Error accepting invite:", err);
      alert("Failed to accept coaching invitation. Please try again.");
    } finally {
      setInviteActionLoading(false);
    }
  };

  const handleDeclineInvite = async () => {
    if (!currentUser) return;
    setInviteActionLoading(true);
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        pendingCoachRequest: null
      });
      if (refreshProfile) await refreshProfile();
    } catch (err) {
      console.error("Error declining invite:", err);
      alert("Failed to decline coaching invitation.");
    } finally {
      setInviteActionLoading(false);
    }
  };

  const handleExportMyPdf = () => {
    if (!userProfile) return;
    setIsExporting(true);
    try {
      generateAssessmentPdf({
        athlete: userProfile,
        sessions,
        latestScan,
        bodyMeasurements,
      });
    } catch (err) {
      console.error("Failed to export PDF:", err);
      alert("Failed to export PDF. Please try again.");
    } finally {
      setIsExporting(false);
    }
  };

  const totalValidReps = sessions.reduce((acc, s) => acc + (s.totalValidReps || 0), 0);
  const avgScore = sessions.length > 0 
    ? Math.floor(sessions.reduce((acc, s) => acc + (s.avgFormScore || 0), 0) / sessions.length).toFixed(1) 
    : "0.0";

  const chartData = sessions.slice(-10).map((s, i) => ({
    name: `S${i+1}`,
    score: s.avgFormScore || 0,
    reps: s.totalValidReps || 0
  }));

  const containerVariants = {
    hidden: { opacity: 0 },
    show: {
      opacity: 1,
      transition: { staggerChildren: 0.1 }
    }
  };

  const itemVariants = {
    hidden: { opacity: 0, y: 20 },
    show: { opacity: 1, y: 0, transition: { type: "spring" as const, stiffness: 300, damping: 24 } }
  };

  if (loading) {
    return (
      <div className="flex-1 flex items-center justify-center min-h-[60vh]">
        <div className="w-10 h-10 border-4 border-[#00f3ff] border-t-transparent rounded-full animate-spin"></div>
      </div>
    );
  }

  return (
    <motion.div 
      variants={containerVariants} initial="hidden" animate="show"
      className="p-8 max-w-7xl mx-auto space-y-8"
    >
      {/* Pending Coaching Invitation Banner for Athletes */}
      {!isCoach && userProfile?.pendingCoachRequest && (
        <motion.div
          initial={{ opacity: 0, y: -10 }}
          animate={{ opacity: 1, y: 0 }}
          className="glass-panel p-5 sm:p-6 rounded-2xl border border-[#00f3ff]/40 bg-gradient-to-r from-[#00f3ff]/10 via-[#9d00ff]/10 to-black/40 shadow-[0_0_30px_rgba(0,243,255,0.15)] relative overflow-hidden"
        >
          <div className="flex flex-col md:flex-row items-start md:items-center justify-between gap-4">
            <div className="flex items-start sm:items-center gap-4">
              <div className="w-12 h-12 rounded-2xl bg-[#00f3ff]/15 border border-[#00f3ff]/40 text-[#00f3ff] flex items-center justify-center shrink-0 shadow-[0_0_15px_rgba(0,243,255,0.2)]">
                <Mail size={24} />
              </div>
              <div>
                <div className="flex items-center gap-2">
                  <h3 className="text-base sm:text-lg font-bold text-white">
                    Coaching Invitation from {userProfile.pendingCoachRequest.coachName}
                  </h3>
                  <span className="text-[10px] uppercase font-bold tracking-wider px-2 py-0.5 rounded-full bg-amber-400/20 text-amber-300 border border-amber-400/30">
                    Action Required
                  </span>
                </div>
                <p className="text-xs sm:text-sm text-gray-300 mt-1 leading-relaxed">
                  <span className="text-[#00f3ff] font-medium">{userProfile.pendingCoachRequest.coachEmail}</span> has invited you to join their athlete roster. Accepting will grant your coach access to review your workout scores, rep telemetry, and clinical injury reports.
                </p>
              </div>
            </div>

            <div className="flex items-center gap-3 w-full md:w-auto justify-end shrink-0 pt-2 md:pt-0">
              <button
                onClick={handleDeclineInvite}
                disabled={inviteActionLoading}
                className="py-2.5 px-4 rounded-xl border border-white/10 hover:border-white/20 bg-white/5 hover:bg-white/10 text-gray-300 text-xs font-semibold flex items-center gap-1.5 transition-all cursor-pointer disabled:opacity-50"
              >
                <X size={15} />
                Decline
              </button>
              <button
                onClick={handleAcceptInvite}
                disabled={inviteActionLoading}
                className="btn-primary py-2.5 px-5 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer shadow-[0_0_15px_rgba(0,243,255,0.25)] disabled:opacity-50"
              >
                <UserCheck size={16} />
                {inviteActionLoading ? 'Connecting...' : 'Accept Invitation'}
              </button>
            </div>
          </div>
        </motion.div>
      )}
      {/* Top Header Bar */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <div>
          <h1 className="text-3xl font-bold text-white mb-2">
            {isCoach ? 'Trainer Overview' : 'Athlete Overview'}
          </h1>
          <p className="text-gray-400">
            {isCoach 
              ? 'Viewing bio-mechanical data for your selected client.' 
              : 'Viewing your personal bio-mechanical workout data and performance analytics.'}
          </p>
        </div>
        
        {/* COACH: Dropdown Selector to switch athletes */}
        {isCoach && (
          <div className="relative" ref={dropdownRef}>
            <button
              type="button"
              onClick={() => setIsDropdownOpen(!isDropdownOpen)}
              className={`flex items-center gap-3 bg-black/40 border ${
                isDropdownOpen 
                  ? 'border-[#00f3ff] shadow-[0_0_15px_rgba(0,243,255,0.25)]' 
                  : 'border-white/10 hover:border-white/20'
              } py-2 px-3.5 rounded-xl transition-all cursor-pointer text-left`}
            >
              <Users size={18} className="text-[#00f3ff]" />
              <span className="text-sm font-medium text-white max-w-[150px] truncate">
                {selectedClient?.name || selectedClient?.email || 'Select Athlete'}
              </span>
              <ChevronDown 
                size={16} 
                className={`text-gray-400 transition-transform duration-200 ${
                  isDropdownOpen ? 'rotate-180 text-[#00f3ff]' : ''
                }`} 
              />
            </button>

            <AnimatePresence>
              {isDropdownOpen && (
                <motion.div
                  initial={{ opacity: 0, y: -6, scale: 0.98 }}
                  animate={{ opacity: 1, y: 0, scale: 1 }}
                  exit={{ opacity: 0, y: -6, scale: 0.98 }}
                  transition={{ duration: 0.15 }}
                  className="absolute right-0 top-full mt-2 w-64 bg-[#121620]/95 backdrop-blur-xl border border-white/15 rounded-xl shadow-[0_12px_30px_rgba(0,0,0,0.8)] overflow-hidden z-50 p-1.5 space-y-1 max-h-64 overflow-y-auto"
                >
                  <div className="px-3 py-1.5 text-[11px] font-semibold text-gray-400 uppercase tracking-widest border-b border-white/5 mb-1">
                    Select Athlete
                  </div>
                  {clients.length === 0 ? (
                    <div className="px-3 py-2 text-xs text-gray-400 text-center">No other athletes registered yet</div>
                  ) : (
                    clients.map(c => {
                      const isSelected = selectedClient?.uid === c.uid;
                      return (
                        <button
                          key={c.uid}
                          type="button"
                          onClick={() => {
                            handleSelectClient(c);
                            setIsDropdownOpen(false);
                          }}
                          className={`w-full text-left px-3 py-2 rounded-lg text-sm transition-all flex items-center justify-between cursor-pointer ${
                            isSelected
                              ? 'bg-[#00f3ff]/15 text-[#00f3ff] font-semibold border border-[#00f3ff]/30'
                              : 'text-gray-300 hover:bg-white/5 hover:text-white'
                          }`}
                        >
                          <div className="flex items-center gap-2.5 truncate">
                            <div className={`w-6 h-6 rounded-full flex items-center justify-center text-xs font-bold shrink-0 ${
                              isSelected ? 'bg-[#00f3ff] text-black' : 'bg-white/10 text-white'
                            }`}>
                              {(c.name || c.email || 'A').charAt(0).toUpperCase()}
                            </div>
                            <span className="truncate">{c.name || c.email}</span>
                          </div>
                          {isSelected && <Check size={16} className="text-[#00f3ff] shrink-0 ml-2" />}
                        </button>
                      );
                    })
                  )}
                </motion.div>
              )}
            </AnimatePresence>
          </div>
        )}

        {/* ATHLETE: Coaching Status Pill + 1-Click PDF Assessment Download Button */}
        {!isCoach && (
          <div className="flex flex-wrap items-center gap-3">
            <span className={`inline-flex items-center gap-1.5 px-3 py-2 rounded-xl text-xs font-medium border ${
              userProfile?.trainerId
                ? 'bg-[#00f3ff]/10 text-[#00f3ff] border-[#00f3ff]/30 shadow-[0_0_15px_rgba(0,243,255,0.1)]'
                : 'bg-white/5 text-gray-400 border-white/10'
            }`}>
              <Shield size={14} />
              {userProfile?.trainerId 
                ? `Coached by ${userProfile.trainerName || 'Assigned Coach'}` 
                : 'Independent Athlete'}
            </span>

            <button
              onClick={handleExportMyPdf}
              disabled={isExporting}
              className="flex items-center gap-2 px-4 py-2.5 bg-[#00f3ff]/10 hover:bg-[#00f3ff]/20 text-[#00f3ff] border border-[#00f3ff]/30 hover:border-[#00f3ff]/60 rounded-xl transition-all font-medium text-sm shadow-[0_0_15px_rgba(0,243,255,0.08)] hover:shadow-[0_0_20px_rgba(0,243,255,0.18)] cursor-pointer disabled:opacity-50 shrink-0"
            >
              <Download size={16} />
              <span>{isExporting ? 'Generating PDF...' : 'Download Assessment (PDF)'}</span>
            </button>
          </div>
        )}
      </div>

      {/* KPI Cards */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-6">
        <motion.div variants={itemVariants} className="glass-panel glass-panel-hover p-6 rounded-2xl relative overflow-hidden">
          <div className="absolute -right-4 -top-4 text-white/5"><Activity size={100} /></div>
          <div className="flex items-center gap-4 mb-4">
            <div className="p-3 bg-[#00f3ff]/10 rounded-xl text-[#00f3ff]"><Activity size={24} /></div>
            <h3 className="text-gray-400 font-medium">Total Workouts</h3>
          </div>
          <p className="text-4xl font-bold text-white">{sessions.length}</p>
        </motion.div>

        <motion.div variants={itemVariants} className="glass-panel glass-panel-hover p-6 rounded-2xl relative overflow-hidden">
          <div className="absolute -right-4 -top-4 text-white/5"><Target size={100} /></div>
          <div className="flex items-center gap-4 mb-4">
            <div className="p-3 bg-emerald-500/10 rounded-xl text-emerald-400"><Target size={24} /></div>
            <h3 className="text-gray-400 font-medium">Avg Form Score</h3>
          </div>
          <div className="flex items-baseline gap-2">
            <p className="text-4xl font-bold text-white">{avgScore}</p>
            <span className="text-gray-500">/ 100</span>
          </div>
        </motion.div>

        <motion.div variants={itemVariants} className="glass-panel glass-panel-hover p-6 rounded-2xl relative overflow-hidden">
          <div className="absolute -right-4 -top-4 text-white/5"><Flame size={100} /></div>
          <div className="flex items-center gap-4 mb-4">
            <div className="p-3 bg-amber-500/10 rounded-xl text-amber-400"><Flame size={24} /></div>
            <h3 className="text-gray-400 font-medium">Total Valid Reps</h3>
          </div>
          <p className="text-4xl font-bold text-white">{totalValidReps}</p>
        </motion.div>
      </div>

      {/* Form Progression Chart */}
      <motion.div variants={itemVariants} className="glass-panel p-6 rounded-2xl">
        <h2 className="text-xl font-bold text-white mb-2 flex items-center gap-2">
          <span className="w-2 h-6 bg-[#00f3ff] rounded-full inline-block"></span>
          Form Progression
        </h2>
        <p className="text-sm text-gray-400 mb-6">
          This graph tracks your average form score (0-100) across your most recent sessions. The X-axis represents your sessions chronologically (S1 being the oldest shown, up to S10), and the Y-axis shows the overall form quality calculated by the AI for each session. A rising trend indicates improving technique.
        </p>

        {chartData.length === 0 ? (
          <div className="h-64 flex items-center justify-center text-gray-500">
            No workout session data recorded yet.
          </div>
        ) : (
          <div className="h-72 w-full">
            <ResponsiveContainer width="100%" height="100%">
              <AreaChart data={chartData}>
                <defs>
                  <linearGradient id="scoreGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="5%" stopColor="#00f3ff" stopOpacity={0.8}/>
                    <stop offset="95%" stopColor="#00f3ff" stopOpacity={0}/>
                  </linearGradient>
                </defs>
                <CartesianGrid strokeDasharray="3 3" stroke="#ffffff10" />
                <XAxis dataKey="name" stroke="#6b7280" />
                <YAxis stroke="#6b7280" domain={[0, 100]} />
                <Tooltip 
                  contentStyle={{ backgroundColor: '#090b10', borderColor: '#ffffff20', borderRadius: '12px' }}
                  labelStyle={{ color: '#fff' }}
                />
                <Area type="monotone" dataKey="score" stroke="#00f3ff" strokeWidth={3} fillOpacity={1} fill="url(#scoreGrad)" />
              </AreaChart>
            </ResponsiveContainer>
          </div>
        )}
      </motion.div>
    </motion.div>
  );
}
