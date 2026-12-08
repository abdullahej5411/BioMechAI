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
  Timer,
  MessageSquare, 
  Sparkles,
  Award,
  Shield
} from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import {
  formatHoldDisplay,
  formatTimerMMSS,
  isIsometricExercise,
  summarizeSessionVolume,
} from '../utils/exerciseFormat';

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
  isIsometric: boolean;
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
  const navigate = useNavigate();
  const { currentUser, userProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';

  // Determine effective UID: from search param or current logged in user
  const effectiveUid = searchParams.get('uid') || currentUser?.uid;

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
      if (!effectiveUid || !sessionId) return;
      try {
        // Fetch client or user info
        try {
          const clientDocRef = doc(db, 'users', effectiveUid);
          const clientSnap = await getDoc(clientDocRef);
          if (clientSnap.exists()) {
            setClient(clientSnap.data());
          }
        } catch (e) {
          console.warn("Could not fetch client doc:", e);
        }

        // Fetch session
        const docRef = doc(db, 'users', effectiveUid, 'workout_sessions', sessionId);
        const docSnap = await getDoc(docRef);
        if (docSnap.exists()) {
          const data = docSnap.data();
          const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : (data.sessionDate ? new Date(data.sessionDate) : new Date());
          setSession({ ...data, sessionDate });
        }

        // Fetch exercise blocks (if recorded)
        try {
          const exercisesRef = collection(db, 'users', effectiveUid, 'workout_sessions', sessionId, 'exercises');
          const exercisesSnap = await getDocs(exercisesRef);
          if (!exercisesSnap.empty) {
            const blocks = exercisesSnap.docs.map(d => ({ id: d.id, ...d.data() } as ExerciseBlockData));
            setExerciseBlocks(blocks);
          }
        } catch (e) {
          console.warn("No exercises subcollection found:", e);
        }

        // Fetch reps
        const repsRef = collection(db, 'users', effectiveUid, 'workout_sessions', sessionId, 'reps');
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
  }, [effectiveUid, sessionId]);

  // Robust merging: Guarantees ALL exercises and ALL reps from both blocks & rep logs are shown
  const exerciseGroups: ExerciseGroup[] = useMemo(() => {
    const allNamesSet = new Set<string>();

    exerciseBlocks.forEach(b => {
      if (b.exerciseName && b.exerciseName.trim().length > 0) {
        allNamesSet.add(b.exerciseName.trim());
      }
    });

    reps.forEach(r => {
      if (r.exerciseName && r.exerciseName.trim().length > 0) {
        allNamesSet.add(r.exerciseName.trim());
      }
    });

    if (session?.exerciseNames && Array.isArray(session.exerciseNames)) {
      session.exerciseNames.forEach((n: string) => {
        if (n && n.trim().length > 0) allNamesSet.add(n.trim());
      });
    }

    if (allNamesSet.size === 0) {
      return [];
    }

    // Map existing reps by exerciseName (case-insensitive key)
    const repsByExercise = new Map<string, RepData[]>();
    const sortedReps = [...reps].sort((a, b) => {
      const timeA = a.timestamp?.toDate ? a.timestamp.toDate().getTime() : 0;
      const timeB = b.timestamp?.toDate ? b.timestamp.toDate().getTime() : 0;
      if (timeA !== 0 && timeB !== 0) return timeA - timeB;
      return (a.repNumber || 0) - (b.repNumber || 0);
    });

    sortedReps.forEach(rep => {
      const name = rep.exerciseName?.trim() || 'General Exercise';
      const key = name.toLowerCase();
      if (!repsByExercise.has(key)) {
        repsByExercise.set(key, []);
      }
      repsByExercise.get(key)!.push(rep);
    });

    const groups: ExerciseGroup[] = [];

    // For each distinct exercise, build the complete group
    allNamesSet.forEach(exName => {
      const key = exName.toLowerCase();
      const isIsometric = isIsometricExercise(exName);
      const existingReps = repsByExercise.get(key) || [];
      const matchingBlocks = exerciseBlocks.filter(b => b.exerciseName?.toLowerCase() === key);
      const primaryBlock = matchingBlocks[0];
      
      const meta = EXERCISE_METADATA[exName] || {
        muscle: primaryBlock?.muscleGroup || 'General Musculature',
        category: primaryBlock?.category || (isIsometric ? 'Isometric Stability' : 'Strength Movement'),
      };

      const blockTotal = matchingBlocks.reduce((sum, b) => sum + (b.totalReps ?? 0), 0);
      const blockValid = matchingBlocks.reduce((sum, b) => sum + (b.validReps ?? b.totalReps ?? 0), 0);
      const totalWeight = matchingBlocks.reduce((sum, b) => sum + Math.max(1, b.totalReps ?? 0), 0);
      const blockScore = matchingBlocks.length > 0
        ? matchingBlocks.reduce(
            (sum, b) => sum + (b.avgFormScore ?? (session?.avgFormScore || 90)) * Math.max(1, b.totalReps ?? 0),
            0
          ) / totalWeight
        : (session?.avgFormScore || 90);

      // Isometric holds (Plank) log duration seconds in totalReps/validReps without per-rep records.
      if (isIsometric) {
        groups.push({
          exerciseName: exName,
          muscleGroup: meta.muscle,
          category: meta.category,
          isIsometric: true,
          totalReps: blockTotal,
          validReps: blockValid,
          avgFormScore: blockScore,
          reps: [],
        });
        return;
      }

      let finalReps: RepData[] = [];

      if (existingReps.length > 0) {
        finalReps = existingReps.map((r, idx) => ({
          ...r,
          repNumber: idx + 1,
        }));

        // If block recorded more reps than individual docs saved (e.g. network cutoff), supplement the rest
        if (blockTotal > finalReps.length) {
          const missingCount = blockTotal - finalReps.length;
          const currentValid = finalReps.filter(r => r.isValid).length;
          let remainingValid = Math.max(0, blockValid - currentValid);

          for (let i = 0; i < missingCount; i++) {
            const isValid = remainingValid > 0;
            if (isValid) remainingValid--;
            finalReps.push({
              id: `supp_${key}_${finalReps.length + 1}`,
              repNumber: finalReps.length + 1,
              exerciseName: exName,
              isValid: isValid,
              formScore: blockScore,
              errorsDetected: isValid ? [] : ['Sub-threshold range / form breakdown'],
            });
          }
        }
      } else if (blockTotal > 0) {
        // No individual rep docs, generate from verified block summary
        let remainingValid = blockValid;
        for (let i = 0; i < blockTotal; i++) {
          const isValid = remainingValid > 0;
          if (isValid) remainingValid--;
          finalReps.push({
            id: `block_${key}_${i + 1}`,
            repNumber: i + 1,
            exerciseName: exName,
            isValid: isValid,
            formScore: blockScore,
            errorsDetected: isValid ? [] : ['Form breakdown'],
          });
        }
      }

      const totalCount = finalReps.length > 0 ? finalReps.length : (blockTotal || 0);
      const validCount = finalReps.length > 0 
        ? finalReps.filter(r => r.isValid).length 
        : blockValid;
      const avgScore = finalReps.length > 0 
        ? finalReps.reduce((s, r) => s + (r.formScore || 0), 0) / finalReps.length 
        : blockScore;

      groups.push({
        exerciseName: exName,
        muscleGroup: meta.muscle,
        category: meta.category,
        isIsometric: false,
        totalReps: totalCount,
        validReps: validCount,
        avgFormScore: avgScore,
        reps: finalReps,
      });
    });

    return groups;
  }, [reps, exerciseBlocks, session]);

  const handleSaveSessionFeedback = async () => {
    if (!feedbackText.trim() || !effectiveUid || !sessionId) return;
    setIsSubmitting(true);
    try {
      const docRef = doc(db, 'users', effectiveUid, 'workout_sessions', sessionId);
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

  const sessionVolume = useMemo(() => {
    if (exerciseGroups.length > 0 && exerciseGroups.some(g => g.totalReps > 0 || g.validReps > 0)) {
      return summarizeSessionVolume({ exerciseBlocks: exerciseGroups });
    }
    return session
      ? summarizeSessionVolume(session)
      : {
          hasDynamic: true,
          hasIsometric: false,
          validRepCount: 0,
          totalRepCount: 0,
          validHoldSeconds: 0,
          totalHoldSeconds: 0,
        };
  }, [exerciseGroups, session]);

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
      <div className="p-4 sm:p-8 max-w-7xl mx-auto">
        <button 
          onClick={() => navigate(isCoach ? (effectiveUid ? `/client/${effectiveUid}` : '/clients') : '/')} 
          className="flex items-center gap-2 text-gray-400 hover:text-white mb-6 transition-colors text-sm"
        >
          <ArrowLeft size={18} /> {isCoach ? 'Back to Client' : 'Back to Dashboard'}
        </button>
        <div className="glass-panel border border-white/5 rounded-2xl p-8 text-center text-gray-400">
          Session not found or has been removed.
        </div>
      </div>
    );
  }

  const overallScore = Math.round(session.avgFormScore || 0);

  return (
    <div className="p-4 sm:p-6 lg:p-8 max-w-7xl mx-auto space-y-6">
      {/* Toast Alert */}
      {toastMessage && (
        <div className="fixed top-6 right-6 z-50 bg-[#090b10]/95 border border-[#00f3ff]/60 text-white px-5 sm:px-6 py-3.5 sm:py-4 rounded-xl shadow-[0_0_25px_rgba(0,243,255,0.25)] flex items-center gap-3 backdrop-blur-md transition-all duration-300">
          <CheckCircle2 className="text-[#00f3ff]" size={20} />
          <span className="font-semibold text-xs sm:text-sm">{toastMessage}</span>
        </div>
      )}

      {/* Top Navigation & Breadcrumbs */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <button 
          onClick={() => navigate(isCoach ? (effectiveUid ? `/client/${effectiveUid}` : '/clients') : '/')} 
          className="inline-flex items-center gap-2 text-gray-400 hover:text-white transition-colors text-xs sm:text-sm font-medium self-start"
        >
          <ArrowLeft size={18} /> 
          <span>
            {isCoach 
              ? (client?.name ? `Back to ${client.name}'s Profile` : 'Back to Client Profile')
              : 'Back to Dashboard'}
          </span>
        </button>
        
        <div className="flex items-center gap-2 text-xs text-gray-400">
          <span className="w-2 h-2 rounded-full bg-emerald-400 shadow-[0_0_6px_#10b981]"></span>
          <span>Validated Biomechanical Telemetry</span>
        </div>
      </div>

      {/* Session Title Header */}
      <div>
        <div className="flex flex-col sm:flex-row sm:items-baseline justify-between gap-2">
          <div>
            <h1 className="text-xl sm:text-2xl lg:text-3xl font-bold text-white tracking-tight flex flex-wrap items-center gap-2.5">
              <span>
                {isCoach 
                  ? (client?.name ? `${client.name}'s Session` : 'Workout Session') 
                  : 'Your Workout Session'}
              </span>
              <span className="text-xs px-2.5 py-1 rounded-full bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/30 font-semibold">
                {exerciseGroups.length} Exercises
              </span>
            </h1>
            <p className="text-gray-400 text-xs sm:text-sm mt-1">
              {session.sessionDate ? session.sessionDate.toLocaleDateString('en-US', { weekday: 'long', year: 'numeric', month: 'short', day: 'numeric' }) : 'Recent Session'} 
              {' • '}
              {session.sessionDate ? session.sessionDate.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' }) : ''}
            </p>
          </div>
        </div>
      </div>

      {/* KPI Performance Summary Row */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4">
        {/* KPI 1: Overall Form Score */}
        <div className="glass-panel border border-white/5 rounded-2xl p-4 sm:p-5 relative overflow-hidden min-w-0">
          <div className="flex items-center justify-between mb-2">
            <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Avg Form Score</span>
            <Award className={overallScore >= 80 ? "text-emerald-400" : overallScore >= 60 ? "text-amber-400" : "text-rose-400"} size={16} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className={`text-2xl sm:text-3xl font-black ${
              overallScore >= 80 ? 'text-emerald-400' : overallScore >= 60 ? 'text-amber-400' : 'text-rose-400'
            }`}>
              {overallScore}%
            </span>
            <span className="text-[11px] text-gray-500 font-medium">overall rating</span>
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

        {/* KPI 2: Valid Reps or Plank Hold Timer */}
        <div className="glass-panel border border-white/5 rounded-2xl p-4 sm:p-5 min-w-0">
          {sessionVolume.hasIsometric && !sessionVolume.hasDynamic ? (
            <>
              <div className="flex items-center justify-between mb-2">
                <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Plank Hold Timer</span>
                <Timer className="text-[#00f3ff]" size={16} />
              </div>
              <div className="flex items-baseline gap-1.5 sm:gap-2">
                <span className="text-2xl sm:text-3xl font-black text-[#00f3ff]">
                  {formatTimerMMSS(sessionVolume.validHoldSeconds)}
                </span>
                <span className="text-xs sm:text-sm text-gray-400">
                  ({sessionVolume.validHoldSeconds}s hold)
                </span>
              </div>
              <p className="text-[11px] text-gray-500 mt-3 truncate">
                {sessionVolume.totalHoldSeconds > sessionVolume.validHoldSeconds
                  ? `${Math.round((sessionVolume.validHoldSeconds / sessionVolume.totalHoldSeconds) * 100)}% valid hold alignment`
                  : 'Continuous valid isometric hold'}
              </p>
            </>
          ) : sessionVolume.hasIsometric && sessionVolume.hasDynamic ? (
            <>
              <div className="flex items-center justify-between mb-2">
                <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Reps &amp; Hold Timer</span>
                <CheckCircle2 className="text-emerald-400" size={16} />
              </div>
              <div className="flex flex-wrap items-baseline gap-x-2 gap-y-0.5">
                <span className="text-2xl sm:text-3xl font-black text-white">{sessionVolume.validRepCount}</span>
                <span className="text-xs sm:text-sm text-gray-400">/ {sessionVolume.totalRepCount} reps</span>
                <span className="text-gray-600">•</span>
                <span className="text-xl sm:text-2xl font-black text-[#00f3ff]">
                  {formatTimerMMSS(sessionVolume.validHoldSeconds)}
                </span>
                <span className="text-xs text-gray-400">hold</span>
              </div>
              <p className="text-[11px] text-gray-500 mt-3 truncate">
                {sessionVolume.totalRepCount > 0
                  ? `${Math.round((sessionVolume.validRepCount / sessionVolume.totalRepCount) * 100)}% rep compliance • ${sessionVolume.validHoldSeconds}s plank`
                  : `${sessionVolume.validHoldSeconds}s isometric hold`}
              </p>
            </>
          ) : (
            <>
              <div className="flex items-center justify-between mb-2">
                <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Valid Reps</span>
                <CheckCircle2 className="text-emerald-400" size={16} />
              </div>
              <div className="flex items-baseline gap-1.5 sm:gap-2">
                <span className="text-2xl sm:text-3xl font-black text-white">{sessionVolume.validRepCount}</span>
                <span className="text-xs sm:text-sm text-gray-400">/ {sessionVolume.totalRepCount} reps</span>
              </div>
              <p className="text-[11px] text-gray-500 mt-3 truncate">
                {sessionVolume.totalRepCount > 0 
                  ? `${Math.round((sessionVolume.validRepCount / sessionVolume.totalRepCount) * 100)}% valid compliance`
                  : 'Zero form faults logged'}
              </p>
            </>
          )}
        </div>

        {/* KPI 3: Duration */}
        <div className="glass-panel border border-white/5 rounded-2xl p-4 sm:p-5 min-w-0">
          <div className="flex items-center justify-between mb-2">
            <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Total Duration</span>
            <Clock className="text-[#00f3ff]" size={16} />
          </div>
          <div className="flex items-baseline gap-2">
            <span className="text-2xl sm:text-3xl font-black text-white">
              {session.totalDuration ? `${session.totalDuration}s` : '0s'}
            </span>
            <span className="text-[11px] text-gray-500 font-medium">
              {session.totalDuration && session.totalDuration >= 60 
                ? `(${Math.floor(session.totalDuration / 60)}m ${session.totalDuration % 60}s)` 
                : 'active time'}
            </span>
          </div>
          <p className="text-[11px] text-gray-500 mt-3 truncate">Continuous session tracking</p>
        </div>

        {/* KPI 4: Exercises Performed */}
        <div className="glass-panel border border-white/5 rounded-2xl p-4 sm:p-5 min-w-0">
          <div className="flex items-center justify-between mb-2">
            <span className="text-[11px] sm:text-xs text-gray-400 font-semibold uppercase tracking-wider">Movements</span>
            <Dumbbell className="text-purple-400" size={16} />
          </div>
          <div className="flex items-baseline gap-2 min-w-0">
            <span className="text-2xl sm:text-3xl font-black text-white">{exerciseGroups.length}</span>
            <span className="text-[11px] text-gray-500 font-medium truncate">exercises completed</span>
          </div>
          <div className="flex flex-wrap gap-1 mt-3">
            {exerciseGroups.slice(0, 4).map((g, idx) => (
              <span key={idx} className="text-[10px] px-1.5 py-0.5 rounded bg-white/5 text-gray-300 font-medium truncate max-w-[90px]">
                {g.exerciseName}
              </span>
            ))}
          </div>
        </div>
      </div>

      {/* Main Content Grid: Exercise Breakdown Tables (Left) & Feedback Hub (Right) */}
      <div className="grid grid-cols-1 xl:grid-cols-12 gap-6 sm:gap-8 items-start">
        {/* Left Column (7 cols): Separate Exercise Tables */}
        <div className="xl:col-span-7 space-y-6 min-w-0">
          <div className="flex items-center justify-between">
            <h2 className="text-lg sm:text-xl font-bold text-white flex items-center gap-2">
              <Dumbbell className="text-[#00f3ff]" size={18} />
              <span>Exercise Breakdown</span>
            </h2>
            <span className="text-xs text-gray-400">
              {exerciseGroups.length} separate movement {exerciseGroups.length === 1 ? 'block' : 'blocks'}
            </span>
          </div>

          {exerciseGroups.length === 0 ? (
            <div className="glass-panel border border-white/5 rounded-2xl p-8 text-center text-gray-500 text-sm">
              No exercise telemetry recorded for this session.
            </div>
          ) : (
            (() => {
              const isoGroups = exerciseGroups.filter(g => g.isIsometric);
              const dynGroups = exerciseGroups.filter(g => !g.isIsometric);
              const categorizedSections =
                isoGroups.length > 0 && dynGroups.length > 0
                  ? [
                      {
                        key: 'isometric',
                        title: 'Isometric Hold Exercises (Timer)',
                        badge: `${isoGroups.length} timed hold`,
                        accent: 'text-[#00f3ff] border-[#00f3ff]/30 bg-[#00f3ff]/10',
                        items: isoGroups,
                      },
                      {
                        key: 'dynamic',
                        title: 'Dynamic Repetition Exercises (Rep-Counted)',
                        badge: `${dynGroups.length} rep-based`,
                        accent: 'text-emerald-300 border-emerald-500/30 bg-emerald-500/10',
                        items: dynGroups,
                      },
                    ]
                  : [{ key: 'all', title: '', badge: '', accent: '', items: exerciseGroups }];

              return categorizedSections.map((section) => (
                <div key={section.key} className="space-y-4">
                  {section.title && (
                    <div className="flex items-center justify-between gap-2 pt-1">
                      <span className="text-xs font-bold uppercase tracking-wider text-gray-300 flex items-center gap-2 min-w-0">
                        {section.key === 'isometric' ? (
                          <Timer size={14} className="text-[#00f3ff] shrink-0" />
                        ) : (
                          <Dumbbell size={14} className="text-emerald-400 shrink-0" />
                        )}
                        <span>{section.title}</span>
                      </span>
                      <span className={`text-[10px] px-2 py-0.5 rounded-full border font-semibold whitespace-nowrap shrink-0 ${section.accent}`}>
                        {section.badge}
                      </span>
                    </div>
                  )}

                  {section.items.map((group) => {
                    const groupAvg = Math.round(group.avgFormScore);
                    return (
                      <div key={group.exerciseName} className="glass-panel border border-white/5 rounded-2xl p-5 sm:p-6 shadow-xl">
                        {/* Card Header for Exercise */}
                        <div className="flex flex-col sm:flex-row sm:items-center justify-between pb-4 border-b border-white/10 gap-3">
                          <div>
                            <div className="flex flex-wrap items-center gap-2.5">
                              <span className="w-2.5 h-2.5 rounded-full bg-[#00f3ff] shadow-[0_0_8px_#00f3ff]"></span>
                              <h3 className="text-base sm:text-lg font-bold text-white tracking-tight">{group.exerciseName}</h3>
                              {group.isIsometric && (
                                <span className="text-[10px] px-2 py-0.5 rounded-full bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/30 font-semibold">
                                  Isometric Hold
                                </span>
                              )}
                            </div>
                            <div className="flex items-center gap-2 mt-1">
                              <span className="text-xs text-gray-400">{group.muscleGroup}</span>
                              <span className="text-gray-600">•</span>
                              <span className="text-xs text-[#00f3ff]/80 font-medium">{group.category}</span>
                            </div>
                          </div>

                          <div className="flex items-center gap-3 self-start sm:self-auto">
                            <div className="text-left sm:text-right">
                              <span className="text-[11px] text-gray-400 block font-medium">
                                {group.isIsometric ? 'Hold Timer' : 'Compliance'}
                              </span>
                              <span className={`text-xs font-bold ${group.isIsometric ? 'text-[#00f3ff]' : 'text-white'}`}>
                                {group.isIsometric
                                  ? formatHoldDisplay(group.validReps, group.totalReps)
                                  : `${group.validReps} / ${group.totalReps} Valid`}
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

                        {group.isIsometric ? (
                          <div className="mt-4 grid grid-cols-1 sm:grid-cols-3 gap-3">
                            <div className="p-3.5 rounded-xl bg-[#00f3ff]/[0.05] border border-[#00f3ff]/20">
                              <span className="text-[11px] text-gray-400 uppercase tracking-wider font-semibold block mb-1">
                                Plank Hold Timer
                              </span>
                              <div className="flex items-baseline gap-2">
                                <span className="text-2xl font-black text-[#00f3ff]">
                                  {formatTimerMMSS(group.validReps)}
                                </span>
                                <span className="text-xs text-gray-400">
                                  ({group.validReps}s valid)
                                </span>
                              </div>
                            </div>

                            <div className="p-3.5 rounded-xl bg-white/[0.03] border border-white/10">
                              <span className="text-[11px] text-gray-400 uppercase tracking-wider font-semibold block mb-1">
                                Tracking Mode
                              </span>
                              <span className="text-sm font-bold text-white block">
                                Isometric Hold
                              </span>
                              <span className="text-[11px] text-gray-400">
                                Continuous posture timer (non-rep)
                              </span>
                            </div>

                            <div className="p-3.5 rounded-xl bg-white/[0.03] border border-white/10">
                              <span className="text-[11px] text-gray-400 uppercase tracking-wider font-semibold block mb-1">
                                Biomechanical Alignment
                              </span>
                              <span className="text-xs font-medium text-emerald-300 inline-flex items-center gap-1.5">
                                <CheckCircle2 size={13} className="text-emerald-400 shrink-0" />
                                <span>Neutral spine &amp; hip-shoulder alignment ({groupAvg}% score)</span>
                              </span>
                            </div>
                          </div>
                        ) : (
                          /* Rep-by-Rep Table with horizontal scroll defense */
                          <div className="overflow-x-auto mt-2 -mx-2 sm:mx-0 px-2 sm:px-0">
                            <table className="w-full text-left border-collapse min-w-[500px]">
                              <thead>
                                <tr className="border-b border-white/5">
                                  <th className="py-3 px-2 text-gray-400 font-semibold text-[11px] sm:text-xs uppercase tracking-wider">Rep #</th>
                                  <th className="py-3 px-2 text-gray-400 font-semibold text-[11px] sm:text-xs uppercase tracking-wider">Status</th>
                                  <th className="py-3 px-2 text-gray-400 font-semibold text-[11px] sm:text-xs uppercase tracking-wider">Score</th>
                                  <th className="py-3 px-2 text-gray-400 font-semibold text-[11px] sm:text-xs uppercase tracking-wider">Biomechanical Analysis</th>
                                </tr>
                              </thead>
                              <tbody className="divide-y divide-white/5">
                                {group.reps.map((rep) => {
                                  const repScore = Math.round(rep.formScore || 0);
                                  const hasErrors = rep.errorsDetected && rep.errorsDetected.length > 0;
                                  return (
                                    <tr key={rep.id} className="hover:bg-white/[0.02] transition-colors">
                                      {/* Rep Number */}
                                      <td className="py-3 px-2 text-white font-bold text-sm">
                                        <span className="inline-flex items-center justify-center w-6 h-6 sm:w-7 sm:h-7 rounded-lg bg-white/5 border border-white/10 text-gray-200 text-xs sm:text-sm">
                                          {rep.repNumber}
                                        </span>
                                      </td>

                                      {/* Status Badge */}
                                      <td className="py-3 px-2">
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
                                      <td className="py-3 px-2">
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
                                      <td className="py-3 px-2 text-xs sm:text-sm">
                                        {hasErrors ? (
                                          <div className="flex flex-wrap gap-1.5">
                                            {rep.errorsDetected!.map((err, errIdx) => (
                                              <span key={errIdx} className="inline-flex items-center gap-1 px-2 py-0.5 rounded text-[11px] sm:text-xs font-medium bg-amber-500/10 text-amber-300 border border-amber-500/25">
                                                <AlertTriangle size={11} className="text-amber-400" />
                                                <span>{err}</span>
                                              </span>
                                            ))}
                                          </div>
                                        ) : !rep.isValid ? (
                                          <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded text-[11px] sm:text-xs font-medium bg-rose-500/10 text-rose-300 border border-rose-500/25">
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
                        )}
                      </div>
                    );
                  })}
                </div>
              ));
            })()
          )}
        </div>

        {/* Right Column (5 cols): Feedback Panel (Role Aware) */}
        <div className="xl:col-span-5 space-y-6 min-w-0">
          {isCoach ? (
            /* COACH VIEW: Interactive Feedback Composer */
            <div className="glass-panel border border-white/5 rounded-2xl p-5 sm:p-6 xl:sticky xl:top-6 shadow-xl">
              <div className="flex items-center justify-between gap-2 mb-4">
                <h3 className="text-white font-bold flex items-center gap-1.5 text-[12px] sm:text-sm xl:text-[13px] 2xl:text-[15px] whitespace-nowrap min-w-0">
                  <MessageSquare className="text-[#00f3ff] shrink-0" size={16} />
                  <span className="truncate">Session Feedback (Sent to App)</span>
                </h3>
                <span className="text-[10.5px] sm:text-[11px] px-2 py-0.5 rounded bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/20 font-semibold whitespace-nowrap shrink-0">
                  Direct Sync
                </span>
              </div>

              <p className="text-gray-400 text-xs mb-4 leading-relaxed">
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
                  <p className="text-white text-xs sm:text-sm whitespace-pre-wrap leading-relaxed">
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
                      className="text-xs px-2.5 py-1 rounded-lg bg-white/5 hover:bg-white/10 text-gray-300 hover:text-white border border-white/10 transition-colors flex items-center gap-1 cursor-pointer"
                    >
                      <span>+ {g.exerciseName}</span>
                    </button>
                  ))}
                  <button
                    type="button"
                    onClick={() => handleInsertQuickTag('• Great joint alignment and rep cadence!')}
                    className="text-xs px-2.5 py-1 rounded-lg bg-emerald-500/10 hover:bg-emerald-500/20 text-emerald-300 border border-emerald-500/20 transition-colors cursor-pointer"
                  >
                    + Praise Form
                  </button>
                  <button
                    type="button"
                    onClick={() => handleInsertQuickTag('• Watch elbow flare and keep core braced.')}
                    className="text-xs px-2.5 py-1 rounded-lg bg-amber-500/10 hover:bg-amber-500/20 text-amber-300 border border-amber-500/20 transition-colors cursor-pointer"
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
                className="w-full bg-[#161b22] border border-white/10 rounded-xl px-4 py-3 text-white placeholder-gray-500 focus:outline-none focus:border-[#00f3ff] min-h-[140px] resize-y mb-4 text-xs sm:text-sm leading-relaxed"
              />

              {/* Action Bar */}
              <div className="flex items-center justify-between">
                <span className="text-xs text-gray-500">
                  {feedbackText.trim().length} characters
                </span>
                <button 
                  onClick={handleSaveSessionFeedback}
                  disabled={isSubmitting || !feedbackText.trim()}
                  className={`px-4 sm:px-5 py-2.5 rounded-xl font-bold flex items-center gap-2 text-xs sm:text-sm transition-all duration-200 ${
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
          ) : (
            /* ATHLETE VIEW: Coach's Feedback & Assessment Display Card */
            <div className="glass-panel border border-white/5 rounded-2xl p-5 sm:p-6 xl:sticky xl:top-6 shadow-xl space-y-4">
              <div className="flex items-center justify-between gap-2 pb-3 border-b border-white/10">
                <h3 className="text-white font-bold flex items-center gap-2 text-sm sm:text-base whitespace-nowrap min-w-0">
                  <Shield className="text-[#00f3ff] shrink-0" size={18} />
                  <span className="truncate">Coach's Evaluation</span>
                </h3>
                <span className="text-[11px] px-2.5 py-0.5 rounded-full bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/20 font-semibold whitespace-nowrap shrink-0">
                  Personal Feedback
                </span>
              </div>

              {session.trainerFeedback ? (
                <div className="p-4 sm:p-5 bg-gradient-to-b from-[#00f3ff]/10 to-transparent border border-[#00f3ff]/30 rounded-xl relative overflow-hidden space-y-3">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-2 text-[#00f3ff] text-xs font-bold uppercase tracking-wider">
                      <MessageSquare size={14} />
                      <span>Note from Coach {userProfile?.trainerName || client?.trainerName || 'Trainer'}:</span>
                    </div>
                    <span className="text-[10px] px-2 py-0.5 rounded-full bg-emerald-500/10 text-emerald-400 border border-emerald-500/20 font-semibold flex items-center gap-1">
                      <CheckCircle2 size={10} /> Verified Note
                    </span>
                  </div>

                  <p className="text-white text-xs sm:text-sm whitespace-pre-wrap leading-relaxed">
                    {session.trainerFeedback}
                  </p>

                  <div className="pt-3 border-t border-white/10 flex flex-col sm:flex-row sm:items-center justify-between text-[11px] text-gray-400 gap-1">
                    <span>Delivered via Coach Portal</span>
                    <span className="text-[#00f3ff]/80">Apply these form cues to your next workout!</span>
                  </div>
                </div>
              ) : (
                <div className="p-6 text-center border border-dashed border-white/10 rounded-xl bg-white/[0.01] space-y-3">
                  <div className="w-12 h-12 rounded-2xl bg-amber-500/10 border border-amber-500/20 text-amber-400 flex items-center justify-center mx-auto shadow-[0_0_15px_rgba(245,158,11,0.1)]">
                    <Clock size={22} />
                  </div>
                  <div>
                    <h4 className="text-white font-bold text-sm sm:text-base mb-1">Awaiting Coach Review</h4>
                    <p className="text-gray-400 text-xs max-w-sm mx-auto leading-relaxed">
                      {userProfile?.trainerId 
                        ? `Your session data has been synced to your coach (${userProfile.trainerName || 'Assigned Coach'}). Once they evaluate your form, their feedback will appear here and on your phone.`
                        : 'You are currently working out independently. Pair with a certified trainer in Settings to receive personalized form evaluations and rep-by-rep notes.'}
                    </p>
                  </div>
                </div>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
