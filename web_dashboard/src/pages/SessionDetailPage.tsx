import { useState, useEffect, useMemo } from 'react';
import { useParams, useSearchParams, useNavigate } from 'react-router-dom';
import { collection, doc, getDoc, getDocs, updateDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { 
  ArrowLeft, 
  Send, 
  CheckCircle2, 
  XCircle, 
  AlertTriangle, 
  Dumbbell, 
  Clock, 
 
  MessageSquare, 
  Sparkles,
  Award
} from 'lucide-react';

interface RepData {
  id: string;
  repNumber: number;
  exerciseName?: string;
  isValid: boolean;
  formScore: number;
  errorsDetected?: string[];
  primaryAngle?: number;
  timestamp?: any;
}

interface ExerciseBlockData {
  id: string;
  exerciseName: string;
  muscleGroup?: string;
  category?: string;
  totalReps?: number;
  validReps?: number;
  avgFormScore?: number;
}

interface ExerciseGroup {
  exerciseName: string;
  muscleGroup: string;
  category: string;
  totalReps: number;
  validReps: number;
  avgFormScore: number;
  reps: RepData[];
}

const EXERCISE_METADATA: Record<string, { muscle: string; category: string }> = {
  'Squat': { muscle: 'Quadriceps & Glutes', category: 'Lower Body Compound' },
  'Push-Up': { muscle: 'Chest & Triceps', category: 'Upper Body Compound' },
  'Bicep Curl': { muscle: 'Biceps & Forearms', category: 'Upper Body Isolation' },
  'Lunge': { muscle: 'Quadriceps & Hamstrings', category: 'Unilateral Lower Body' },
  'Plank': { muscle: 'Core & Abdominals', category: 'Isometric Stability' },
  'High Knees': { muscle: 'Hip Flexors & Calves', category: 'Cardio Conditioning' },
  'Jumping Jack': { muscle: 'Full Body & Calves', category: 'Plyometrics' },
};

export default function SessionDetailPage() {
  const { sessionId } = useParams();
  const [searchParams] = useSearchParams();
  const uid = searchParams.get('uid');
  const navigate = useNavigate();

  const [client, setClient] = useState<any>(null);
  const [session, setSession] = useState<any>(null);
  const [reps, setReps] = useState<RepData[]>([]);
  const [exerciseBlocks, setExerciseBlocks] = useState<ExerciseBlockData[]>([]);
  const [loading, setLoading] = useState(true);
  const [feedbackText, setFeedbackText] = useState('');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  useEffect(() => {
    const fetchData = async () => {
      if (!uid || !sessionId) return;
      try {
        // Fetch client info
        try {
          const clientDocRef = doc(db, 'users', uid);
          const clientSnap = await getDoc(clientDocRef);
          if (clientSnap.exists()) {
            setClient(clientSnap.data());
          }
        } catch (e) {
          console.warn("Could not fetch client doc:", e);
        }

        // Fetch session
        const docRef = doc(db, 'users', uid, 'workout_sessions', sessionId);
        const docSnap = await getDoc(docRef);
        if (docSnap.exists()) {
          const data = docSnap.data();
          const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : (data.sessionDate ? new Date(data.sessionDate) : new Date());
          setSession({ ...data, sessionDate });
        }

        // Fetch exercise blocks (if recorded)
        try {
          const exercisesRef = collection(db, 'users', uid, 'workout_sessions', sessionId, 'exercises');
          const exercisesSnap = await getDocs(exercisesRef);
          if (!exercisesSnap.empty) {
            const blocks = exercisesSnap.docs.map(d => ({ id: d.id, ...d.data() } as ExerciseBlockData));
            setExerciseBlocks(blocks);
          }
        } catch (e) {
          console.warn("No exercises subcollection found:", e);
        }

        // Fetch reps
        const repsRef = collection(db, 'users', uid, 'workout_sessions', sessionId, 'reps');
        const repsSnap = await getDocs(repsRef);
        const fetchedReps = repsSnap.docs.map(d => ({ id: d.id, ...d.data() } as RepData));
        setReps(fetchedReps);
        
      } catch (error) {
        console.error("Error fetching session details:", error);
      } finally {
        setLoading(false);
      }
    };
    fetchData();
  }, [uid, sessionId]);

  // Group reps by exerciseName for clean, structured display
  const exerciseGroups: ExerciseGroup[] = useMemo(() => {
    if (!reps || reps.length === 0) {
      // If no reps subcollection exists, check if exerciseBlocks exist
      if (exerciseBlocks.length > 0) {
        return exerciseBlocks.map(block => {
          const meta = EXERCISE_METADATA[block.exerciseName] || { 
            muscle: block.muscleGroup || 'Full Body', 
            category: block.category || 'General Strength' 
          };
          return {
            exerciseName: block.exerciseName,
            muscleGroup: meta.muscle,
            category: meta.category,
            totalReps: block.totalReps || 0,
            validReps: block.validReps || 0,
            avgFormScore: block.avgFormScore || 0,
            reps: [],
          };
        });
      }
      return [];
    }

    const groupMap = new Map<string, RepData[]>();
    
    // Sort all reps chronologically by timestamp or repNumber
    const sortedReps = [...reps].sort((a, b) => {
      const timeA = a.timestamp?.toDate ? a.timestamp.toDate().getTime() : 0;
      const timeB = b.timestamp?.toDate ? b.timestamp.toDate().getTime() : 0;
      if (timeA !== 0 && timeB !== 0) return timeA - timeB;
      return a.repNumber - b.repNumber;
    });

    sortedReps.forEach(rep => {
      const name = rep.exerciseName && rep.exerciseName.trim().length > 0 
        ? rep.exerciseName.trim() 
        : 'General Exercise';
      if (!groupMap.has(name)) {
        groupMap.set(name, []);
      }
      groupMap.get(name)!.push(rep);
    });

    const groups: ExerciseGroup[] = [];
    groupMap.forEach((repList, exName) => {
      // Find matching block if available
      const matchingBlock = exerciseBlocks.find(b => b.exerciseName.toLowerCase() === exName.toLowerCase());
      const meta = EXERCISE_METADATA[exName] || {
        muscle: matchingBlock?.muscleGroup || 'General Musculature',
        category: matchingBlock?.category || 'Strength Movement',
      };

      const validCount = repList.filter(r => r.isValid).length;
      const totalScore = repList.reduce((sum, r) => sum + (r.formScore || 0), 0);
      const avgScore = repList.length > 0 ? totalScore / repList.length : 0;

      // Re-index reps chronologically within this exercise group (Rep 1, Rep 2, Rep 3...)
      const indexedReps = repList.map((r, idx) => ({
        ...r,
        repNumber: idx + 1,
      }));

      groups.push({
        exerciseName: exName,
        muscleGroup: meta.muscle,
        category: meta.category,
        totalReps: repList.length,
        validReps: validCount,
        avgFormScore: avgScore,
        reps: indexedReps,
      });
    });

    return groups;
  }, [reps, exerciseBlocks]);

  const handleSaveSessionFeedback = async () => {
    if (!feedbackText.trim() || !uid || !sessionId) return;
    setIsSubmitting(true);
    try {
      const docRef = doc(db, 'users', uid, 'workout_sessions', sessionId);
      await updateDoc(docRef, {
        trainerFeedback: feedbackText.trim()
      });
      setSession((prev: any) => ({...prev, trainerFeedback: feedbackText.trim()}));
      setFeedbackText('');
      setToastMessage('Feedback delivered to athlete app!');
      setTimeout(() => setToastMessage(null), 3500);
    } catch (e) {
      console.error(e);
      setToastMessage('Failed to deliver feedback. Please retry.');
      setTimeout(() => setToastMessage(null), 3500);
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleInsertQuickTag = (tagText: string) => {
    setFeedbackText(prev => {
      if (!prev.trim()) return tagText;
      return prev.trimEnd() + '\n' + tagText;
    });
  };

  if (loading) {
    return (
      <div className="p-8 flex items-center justify-center min-h-[60vh]">
        <div className="flex flex-col items-center gap-3">
          <div className="w-10 h-10 border-2 border-[#00f3ff] border-t-transparent rounded-full animate-spin"></div>
          <p className="text-gray-400 text-sm">Loading session telemetry...</p>
        </div>
      </div>
    );
  }

  if (!session) {
    return (
      <div className="p-8">
        <button onClick={() => navigate(`/client/${uid}`)} className="flex items-center gap-2 text-gray-400 hover:text-white mb-6 transition-colors">
          <ArrowLeft size={20} /> Back to Client
        </button>
        <div className="glass-panel border border-white/5 rounded-2xl p-8 text-center text-gray-400">
          Session not found or has been removed.
        </div>
      </div>
    );
  }

  const overallScore = Math.round(session.avgFormScore || 0);

  return (
    <div className="p-8 max-w-7xl mx-auto">
      {/* Toast Alert */}
      {toastMessage && (
        <div className="fixed top-6 right-6 z-50 bg-[#090b10]/95 border border-[#00f3ff]/60 text-white px-6 py-4 rounded-xl shadow-[0_0_25px_rgba(0,243,255,0.25)] flex items-center gap-3 backdrop-blur-md transition-all duration-300">
          <CheckCircle2 className="text-[#00f3ff]" size={22} />
          <span className="font-semibold text-sm">{toastMessage}</span>
        </div>
      )}

      {/* Top Navigation & Breadcrumbs */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 mb-6">
        <button 
          onClick={() => navigate(`/client/${uid}`)} 
          className="inline-flex items-center gap-2 text-gray-400 hover:text-white transition-colors text-sm font-medium"
        >
          <ArrowLeft size={18} /> Back to {client?.name ? `${client.name}'s Profile` : 'Client Profile'}
        </button>
        
        <div className="flex items-center gap-2 text-xs text-gray-400">
          <span className="w-2 h-2 rounded-full bg-emerald-400"></span>
          <span>Validated Biomechanical Telemetry</span>
        </div>
      </div>

      {/* Session Title Header */}
      <div className="mb-6">
        <div className="flex flex-col sm:flex-row sm:items-baseline justify-between gap-2">
          <div>
            <h1 className="text-2xl sm:text-3xl font-bold text-white tracking-tight flex items-center gap-3">
              <span>{client?.name ? `${client.name}'s Session` : 'Workout Session'}</span>
              <span className="text-xs px-2.5 py-1 rounded-full bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/30 font-semibold tracking-normal">
                {session.exerciseNames?.length ? `${session.exerciseNames.length} Exercises` : `${exerciseGroups.length} Exercises`}
              </span>
            </h1>
            <p className="text-gray-400 text-sm mt-1">
              {session.sessionDate ? session.sessionDate.toLocaleDateString('en-US', { weekday: 'long', year: 'numeric', month: 'short', day: 'numeric' }) : 'Recent Session'} 
              {' • '}
              {session.sessionDate ? session.sessionDate.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' }) : ''}
            </p>
          </div>
        </div>
      </div>

      {/* KPI Performance Summary Row */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4 mb-8">
        {/* KPI 1: Overall Form Score */}
        <div className="glass-panel border border-white/5 rounded-2xl p-5 relative overflow-hidden">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs text-gray-400 font-semibold uppercase tracking-wider">Avg Form Score</span>
            <Award className={overallScore >= 80 ? "text-emerald-400" : overallScore >= 60 ? "text-amber-400" : "text-rose-400"} size={18} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className={`text-3xl font-black ${
              overallScore >= 80 ? 'text-emerald-400' : overallScore >= 60 ? 'text-amber-400' : 'text-rose-400'
            }`}>
              {overallScore}%
            </span>
            <span className="text-xs text-gray-500 font-medium">overall rating</span>
          </div>
          <div className="mt-3 w-full bg-white/5 rounded-full h-1.5 overflow-hidden">
            <div 
              className={`h-full rounded-full ${
                overallScore >= 80 ? 'bg-gradient-to-r from-emerald-500 to-teal-400' : overallScore >= 60 ? 'bg-gradient-to-r from-amber-500 to-orange-400' : 'bg-gradient-to-r from-rose-500 to-red-400'
              }`}
              style={{ width: `${Math.min(100, Math.max(0, overallScore))}%` }}
            />
          </div>
        </div>

        {/* KPI 2: Total Valid Reps */}
        <div className="glass-panel border border-white/5 rounded-2xl p-5">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs text-gray-400 font-semibold uppercase tracking-wider">Valid Reps</span>
            <CheckCircle2 className="text-emerald-400" size={18} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-3xl font-black text-white">{session.totalValidReps || 0}</span>
            <span className="text-sm text-gray-400">/ {session.totalReps || 0} reps</span>
          </div>
          <p className="text-xs text-gray-500 mt-3">
            {session.totalReps > 0 
              ? `${Math.round(((session.totalValidReps || 0) / session.totalReps) * 100)}% valid compliance`
              : 'Zero form faults logged'}
          </p>
        </div>

        {/* KPI 3: Duration */}
        <div className="glass-panel border border-white/5 rounded-2xl p-5">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs text-gray-400 font-semibold uppercase tracking-wider">Total Duration</span>
            <Clock className="text-[#00f3ff]" size={18} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-3xl font-black text-white">
              {session.totalDuration ? `${session.totalDuration}s` : '0s'}
            </span>
            <span className="text-xs text-gray-500 font-medium">
              {session.totalDuration && session.totalDuration >= 60 
                ? `(${Math.floor(session.totalDuration / 60)}m ${session.totalDuration % 60}s)` 
                : 'active time'}
            </span>
          </div>
          <p className="text-xs text-gray-500 mt-3">Continuous session tracking</p>
        </div>

        {/* KPI 4: Exercises Performed */}
        <div className="glass-panel border border-white/5 rounded-2xl p-5">
          <div className="flex items-center justify-between mb-2">
            <span className="text-xs text-gray-400 font-semibold uppercase tracking-wider">Movements</span>
            <Dumbbell className="text-purple-400" size={18} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-3xl font-black text-white">{exerciseGroups.length}</span>
            <span className="text-xs text-gray-500 font-medium">exercises completed</span>
          </div>
          <div className="flex flex-wrap gap-1 mt-3">
            {exerciseGroups.slice(0, 3).map((g, idx) => (
              <span key={idx} className="text-[10px] px-1.5 py-0.5 rounded bg-white/5 text-gray-300 font-medium truncate max-w-[80px]">
                {g.exerciseName}
              </span>
            ))}
          </div>
        </div>
      </div>

      {/* Main Content Grid: Exercise Breakdown Tables (Left) & Feedback Hub (Right) */}
      <div className="grid grid-cols-1 xl:grid-cols-12 gap-8 items-start">
        {/* Left Column (7 cols): Separate Exercise Tables */}
        <div className="xl:col-span-7 space-y-6">
          <div className="flex items-center justify-between">
            <h2 className="text-xl font-bold text-white flex items-center gap-2">
              <Dumbbell className="text-[#00f3ff]" size={20} />
              <span>Exercise Breakdown</span>
            </h2>
            <span className="text-xs text-gray-400">
              {exerciseGroups.length} separate movement {exerciseGroups.length === 1 ? 'block' : 'blocks'}
            </span>
          </div>

          {exerciseGroups.length === 0 ? (
            <div className="glass-panel border border-white/5 rounded-2xl p-8 text-center text-gray-500">
              No exercise telemetry recorded for this session.
            </div>
          ) : (
            exerciseGroups.map((group, gIdx) => {
              const groupAvg = Math.round(group.avgFormScore);
              return (
                <div key={gIdx} className="glass-panel border border-white/5 rounded-2xl p-6 shadow-xl">
                  {/* Card Header for Exercise */}
                  <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-4 border-b border-white/10 gap-3">
                    <div>
                      <div className="flex items-center gap-2.5">
                        <span className="w-2.5 h-2.5 rounded-full bg-[#00f3ff] shadow-[0_0_8px_#00f3ff]"></span>
                        <h3 className="text-lg font-bold text-white tracking-tight">{group.exerciseName}</h3>
                      </div>
                      <div className="flex items-center gap-2 mt-1">
                        <span className="text-xs text-gray-400">{group.muscleGroup}</span>
                        <span className="text-gray-600">•</span>
                        <span className="text-xs text-[#00f3ff]/80 font-medium">{group.category}</span>
                      </div>
                    </div>

                    <div className="flex items-center gap-3">
                      <div className="text-right">
                        <span className="text-xs text-gray-400 block font-medium">Compliance</span>
                        <span className="text-xs font-bold text-white">
                          {group.validReps} / {group.totalReps} Valid
                        </span>
                      </div>
                      <span className={`px-2.5 py-1 rounded-full text-xs font-bold border ${
                        groupAvg >= 80 
                          ? 'bg-emerald-500/15 text-emerald-400 border-emerald-500/30' 
                          : groupAvg >= 60 
                            ? 'bg-amber-500/15 text-amber-400 border-amber-500/30' 
                            : 'bg-rose-500/15 text-rose-400 border-rose-500/30'
                      }`}>
                        {groupAvg}% Form
                      </span>
                    </div>
                  </div>

                  {/* Rep-by-Rep Table */}
                  <div className="overflow-x-auto mt-2">
                    <table className="w-full text-left border-collapse">
                      <thead>
                        <tr className="border-b border-white/5">
                          <th className="py-3 px-2 text-gray-400 font-semibold text-xs uppercase tracking-wider">Rep #</th>
                          <th className="py-3 px-2 text-gray-400 font-semibold text-xs uppercase tracking-wider">Status</th>
                          <th className="py-3 px-2 text-gray-400 font-semibold text-xs uppercase tracking-wider">Score</th>
                          <th className="py-3 px-2 text-gray-400 font-semibold text-xs uppercase tracking-wider">Biomechanical Analysis</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-white/5">
                        {group.reps.map((rep) => {
                          const repScore = Math.round(rep.formScore || 0);
                          const hasErrors = rep.errorsDetected && rep.errorsDetected.length > 0;
                          return (
                            <tr key={rep.id} className="hover:bg-white/[0.02] transition-colors">
                              {/* Rep Number */}
                              <td className="py-3.5 px-2 text-white font-bold text-sm">
                                <span className="inline-flex items-center justify-center w-7 h-7 rounded-lg bg-white/5 border border-white/10 text-gray-200">
                                  {rep.repNumber}
                                </span>
                              </td>

                              {/* Status Badge */}
                              <td className="py-3.5 px-2">
                                {rep.isValid ? (
                                  <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-semibold bg-emerald-500/10 text-emerald-400 border border-emerald-500/25 shadow-[0_0_10px_rgba(16,185,129,0.15)]">
                                    <CheckCircle2 size={13} className="text-emerald-400" />
                                    <span>Valid</span>
                                  </span>
                                ) : (
                                  <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-semibold bg-rose-500/10 text-rose-400 border border-rose-500/25 shadow-[0_0_10px_rgba(244,63,94,0.15)]">
                                    <XCircle size={13} className="text-rose-400" />
                                    <span>Fault</span>
                                  </span>
                                )}
                              </td>

                              {/* Score Gradient Pill */}
                              <td className="py-3.5 px-2">
                                <span className={`inline-block px-2.5 py-1 rounded-full text-xs font-bold border ${
                                  repScore >= 80 
                                    ? 'bg-gradient-to-r from-emerald-500/20 to-teal-500/20 text-emerald-300 border-emerald-500/30' 
                                    : repScore >= 60 
                                      ? 'bg-gradient-to-r from-amber-500/20 to-orange-500/20 text-amber-300 border-amber-500/30' 
                                      : 'bg-gradient-to-r from-rose-500/20 to-red-500/20 text-rose-300 border-rose-500/30'
                                }`}>
                                  {repScore}%
                                </span>
                              </td>

                              {/* Biomechanical Issues / Form Notes */}
                              <td className="py-3.5 px-2 text-sm">
                                {hasErrors ? (
                                  <div className="flex flex-wrap gap-1.5">
                                    {rep.errorsDetected!.map((err, errIdx) => (
                                      <span key={errIdx} className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded text-xs font-medium bg-amber-500/10 text-amber-300 border border-amber-500/25">
                                        <AlertTriangle size={11} className="text-amber-400" />
                                        <span>{err}</span>
                                      </span>
                                    ))}
                                  </div>
                                ) : !rep.isValid ? (
                                  <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded text-xs font-medium bg-rose-500/10 text-rose-300 border border-rose-500/25">
                                    <AlertTriangle size={11} className="text-rose-400" />
                                    <span>Form breakdown / sub-threshold depth</span>
                                  </span>
                                ) : (
                                  <span className="text-gray-400 text-xs font-medium inline-flex items-center gap-1.5">
                                    <span className="w-1.5 h-1.5 rounded-full bg-emerald-400"></span>
                                    Clean Form & Stable Joint Alignment
                                  </span>
                                )}
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                </div>
              );
            })
          )}
        </div>

        {/* Right Column (5 cols): Coach Feedback Hub */}
        <div className="xl:col-span-5 space-y-6">
          <div className="glass-panel border border-white/5 rounded-2xl p-6 xl:sticky xl:top-6 shadow-xl">
            <div className="flex items-center justify-between mb-4">
              <h3 className="text-white font-bold flex items-center gap-2">
                <MessageSquare className="text-[#00f3ff]" size={18} />
                <span>Session Feedback (Sent to App)</span>
              </h3>
              <span className="text-[11px] px-2 py-0.5 rounded bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/20 font-semibold">
                Direct Sync
              </span>
            </div>

            <p className="text-gray-400 text-xs mb-4">
              Notes entered here are instantly delivered to the athlete's phone, triggering the notification bell badge and session feedback highlight card.
            </p>

            {/* Previously Sent Feedback Box */}
            {session.trainerFeedback && (
              <div className="mb-5 p-4 bg-[#00f3ff]/10 border border-[#00f3ff]/30 rounded-xl relative overflow-hidden">
                <div className="flex items-center justify-between mb-1.5">
                  <div className="flex items-center gap-1.5 text-[#00f3ff] text-xs font-bold uppercase tracking-wider">
                    <CheckCircle2 size={13} />
                    <span>Delivered to Athlete:</span>
                  </div>
                </div>
                <p className="text-white text-sm whitespace-pre-wrap leading-relaxed">
                  {session.trainerFeedback}
                </p>
              </div>
            )}

            {/* Smart Quick-Tag Prompts */}
            <div className="mb-3">
              <div className="flex items-center justify-between mb-2">
                <span className="text-xs text-gray-400 font-semibold uppercase tracking-wider flex items-center gap-1">
                  <Sparkles size={12} className="text-[#00f3ff]" />
                  <span>Quick Exercise Prompts:</span>
                </span>
                <span className="text-[10px] text-gray-500">Tap to insert</span>
              </div>
              <div className="flex flex-wrap gap-1.5">
                {exerciseGroups.map((g, idx) => (
                  <button
                    key={idx}
                    type="button"
                    onClick={() => handleInsertQuickTag(`• ${g.exerciseName}: `)}
                    className="text-xs px-2.5 py-1 rounded-lg bg-white/5 hover:bg-white/10 text-gray-300 hover:text-white border border-white/10 transition-colors flex items-center gap-1"
                  >
                    <span>+ {g.exerciseName}</span>
                  </button>
                ))}
                <button
                  type="button"
                  onClick={() => handleInsertQuickTag('• Great joint alignment and rep cadence!')}
                  className="text-xs px-2.5 py-1 rounded-lg bg-emerald-500/10 hover:bg-emerald-500/20 text-emerald-300 border border-emerald-500/20 transition-colors"
                >
                  + Praise Form
                </button>
                <button
                  type="button"
                  onClick={() => handleInsertQuickTag('• Watch elbow flare and keep core braced.')}
                  className="text-xs px-2.5 py-1 rounded-lg bg-amber-500/10 hover:bg-amber-500/20 text-amber-300 border border-amber-500/20 transition-colors"
                >
                  + Posture Cue
                </button>
              </div>
            </div>

            {/* Feedback Textarea */}
            <textarea 
              value={feedbackText}
              onChange={e => setFeedbackText(e.target.value)}
              placeholder="Write feedback for this session. Use the quick tags above or write custom coaching instructions..."
              className="w-full bg-[#161b22] border border-white/10 rounded-xl px-4 py-3 text-white placeholder-gray-500 focus:outline-none focus:border-[#00f3ff] min-h-[140px] resize-y mb-4 text-sm leading-relaxed"
            />

            {/* Action Bar */}
            <div className="flex items-center justify-between">
              <span className="text-xs text-gray-500">
                {feedbackText.trim().length} characters
              </span>
              <button 
                onClick={handleSaveSessionFeedback}
                disabled={isSubmitting || !feedbackText.trim()}
                className={`px-5 py-2.5 rounded-xl font-bold flex items-center gap-2 text-sm transition-all duration-200 ${
                  isSubmitting || !feedbackText.trim()
                    ? 'bg-gray-800 text-gray-500 cursor-not-allowed border border-white/5'
                    : 'bg-[#00f3ff] text-black hover:bg-[#00d0fa] hover:shadow-[0_0_15px_rgba(0,243,255,0.4)] cursor-pointer'
                }`}
              >
                {isSubmitting ? (
                  <>
                    <div className="w-4 h-4 border-2 border-black border-t-transparent rounded-full animate-spin"></div>
                    <span>Sending...</span>
                  </>
                ) : (
                  <>
                    <span>Send Feedback</span>
                    <Send size={15} />
                  </>
                )}
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
