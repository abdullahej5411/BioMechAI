import { useState, useEffect, useMemo } from 'react';
import { useNavigate } from 'react-router-dom';
import { collection, query, where, getDocs, doc, updateDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { useAuth } from '../context/AuthContext';
import { 
  Bell, 
  CheckCircle2, 
  MessageSquare, 
  Dumbbell, 
  ArrowRight, 
  Mail, 
  UserCheck, 
  X, 
} from 'lucide-react';
import { motion } from 'framer-motion';
import {
  formatSessionVolumeDisplay,
  formatTimerMMSS,
  type ExerciseBlockLike,
} from '../utils/exerciseFormat';
import { enrichSessionsWithExerciseBlocks } from '../utils/sessionEnricher';

interface WorkoutSessionDoc {
  id: string;
  sessionDate?: { toDate?: () => Date } | string | number | Date;
  trainerFeedback?: string;
  avgFormScore?: number;
  exerciseCount?: number;
  exerciseNames?: string[];
  exerciseBlocks?: ExerciseBlockLike[];
  totalValidReps?: number;
  validReps?: number;
  totalReps?: number;
}

interface NotificationItem {
  id: string;
  type: 'workout' | 'feedback' | 'invite' | 'alert';
  title: string;
  subtitle: string;
  timestamp: Date;
  isRead: boolean;
  link?: string;
  athleteName?: string;
  athleteUid?: string;
  sessionId?: string;
  formScore?: number;
  totalReps?: number;
  feedbackSnippet?: string;
  pendingInvite?: any;
}

export default function NotificationsPage() {
  const navigate = useNavigate();
  const { currentUser, userProfile, refreshProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';

  const [notifications, setNotifications] = useState<NotificationItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [activeFilter, setActiveFilter] = useState<'all' | 'unread' | 'workouts' | 'feedback'>('all');
  const [actionLoading, setActionLoading] = useState<string | null>(null);
  const [toastMessage, setToastMessage] = useState<string | null>(null);

  useEffect(() => {
    const fetchNotifications = async () => {
      if (!currentUser) return;
      const uid = currentUser.uid;

      try {
        const items: NotificationItem[] = [];

        if (isCoach) {
          // COACH VIEW: Fetch workouts from assigned athletes
          const athletesQuery = query(
            collection(db, 'users'),
            where('role', '==', 'user'),
            where('trainerId', '==', uid)
          );
          const athletesSnap = await getDocs(athletesQuery);
          
          for (const aDoc of athletesSnap.docs) {
            const athleteData = aDoc.data();
            const athleteUid = aDoc.id;
            const athleteName = athleteData.name || athleteData.email || 'Athlete';

            try {
              const sessionsRef = collection(db, 'users', athleteUid, 'workout_sessions');
              const sSnap = await getDocs(sessionsRef);
              const rawSessions: WorkoutSessionDoc[] = sSnap.docs.map((sDoc) => ({
                id: sDoc.id,
                ...(sDoc.data() as Omit<WorkoutSessionDoc, 'id'>),
              }));
              const enrichedSessions = await enrichSessionsWithExerciseBlocks(athleteUid, rawSessions, {
                plankOnly: true,
              });

              enrichedSessions.forEach((s) => {
                const rawDate = s.sessionDate;
                const sessionDate =
                  rawDate && typeof rawDate === 'object' && 'toDate' in rawDate && typeof rawDate.toDate === 'function'
                    ? rawDate.toDate()
                    : rawDate
                      ? new Date(rawDate as string | number | Date)
                      : new Date();
                const hasFeedback = Boolean(s.trainerFeedback && s.trainerFeedback.trim().length > 0);
                const score = Math.round(s.avgFormScore || 0);
                const exCount = s.exerciseCount || s.exerciseNames?.length || 1;
                const exLabel = `${exCount} ${exCount === 1 ? 'exercise' : 'exercises'}`;
                const vol = formatSessionVolumeDisplay(s);
                const volumePhrase = vol.isTimerOnly
                  ? vol.value
                  : vol.isMixed
                    ? `${vol.summary.validRepCount}/${vol.summary.totalRepCount} valid reps • ${formatTimerMMSS(vol.summary.validHoldSeconds)} plank hold`
                    : `${vol.summary.validRepCount}/${vol.summary.totalRepCount} valid reps`;

                items.push({
                  id: `coach_session_${s.id}`,
                  type: 'workout',
                  title: `${athleteName} completed a workout`,
                  subtitle: `${exLabel} • ${volumePhrase} (${score}% form)`,
                  timestamp: sessionDate,
                  isRead: hasFeedback,
                  link: `/session/${s.id}?uid=${athleteUid}`,
                  athleteName,
                  athleteUid,
                  sessionId: s.id,
                  formScore: score,
                  totalReps: s.totalReps,
                  feedbackSnippet: s.trainerFeedback,
                });
              });
            } catch (err) {
              console.warn(`Could not load sessions for athlete ${athleteUid}:`, err);
            }
          }
        } else {
          // ATHLETE VIEW: Fetch coach feedback & pending invitations
          // 1. Pending coach request
          if (userProfile?.pendingCoachRequest) {
            items.push({
              id: `invite_${userProfile.pendingCoachRequest.coachId}`,
              type: 'invite',
              title: `Coaching Invitation from ${userProfile.pendingCoachRequest.coachName}`,
              subtitle: `${userProfile.pendingCoachRequest.coachEmail} invited you to join their athlete roster.`,
              timestamp: new Date(),
              isRead: false,
              pendingInvite: userProfile.pendingCoachRequest,
            });
          }

          // 2. Workout feedback from coach
          try {
            const sessionsRef = collection(db, 'users', uid, 'workout_sessions');
            const sSnap = await getDocs(sessionsRef);

            sSnap.forEach(sDoc => {
              const s = sDoc.data();
              if (s.trainerFeedback && s.trainerFeedback.trim().length > 0) {
                const sessionDate = s.sessionDate?.toDate ? s.sessionDate.toDate() : (s.sessionDate ? new Date(s.sessionDate) : new Date());
                items.push({
                  id: `feedback_${sDoc.id}`,
                  type: 'feedback',
                  title: `Feedback received from ${userProfile?.trainerName || 'your coach'}`,
                  subtitle: s.trainerFeedback,
                  timestamp: sessionDate,
                  isRead: false,
                  link: `/session/${sDoc.id}?uid=${uid}`,
                  sessionId: sDoc.id,
                  feedbackSnippet: s.trainerFeedback,
                  formScore: Math.round(s.avgFormScore || 0),
                  totalReps: s.totalReps,
                });
              }
            });
          } catch (err) {
            console.warn("Could not load athlete feedback sessions:", err);
          }
        }

        // Sort descending by timestamp
        items.sort((a, b) => b.timestamp.getTime() - a.timestamp.getTime());
        setNotifications(items);
      } catch (e) {
        console.error("Error fetching notifications:", e);
      } finally {
        setLoading(false);
      }
    };

    fetchNotifications();
  }, [currentUser, isCoach, userProfile]);

  const filteredNotifications = useMemo(() => {
    if (activeFilter === 'unread') return notifications.filter(n => !n.isRead);
    if (activeFilter === 'workouts') return notifications.filter(n => n.type === 'workout');
    if (activeFilter === 'feedback') return notifications.filter(n => n.type === 'feedback');
    return notifications;
  }, [notifications, activeFilter]);

  const unreadCount = useMemo(() => {
    return notifications.filter(n => !n.isRead).length;
  }, [notifications]);

  const handleAcceptInvite = async (coachRequest: any) => {
    if (!currentUser) return;
    setActionLoading('accept');
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        trainerId: coachRequest.coachId,
        trainerName: coachRequest.coachName,
        pendingCoachRequest: null
      });
      if (refreshProfile) await refreshProfile();
      setToastMessage("Connected with coach! You can now receive form feedback.");
      setTimeout(() => setToastMessage(null), 3500);
      setNotifications(prev => prev.filter(n => n.type !== 'invite'));
    } catch (err) {
      console.error(err);
      alert("Failed to accept invitation. Please try again.");
    } finally {
      setActionLoading(null);
    }
  };

  const handleDeclineInvite = async () => {
    if (!currentUser) return;
    setActionLoading('decline');
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        pendingCoachRequest: null
      });
      if (refreshProfile) await refreshProfile();
      setToastMessage("Coaching invitation declined.");
      setTimeout(() => setToastMessage(null), 3500);
      setNotifications(prev => prev.filter(n => n.type !== 'invite'));
    } catch (err) {
      console.error(err);
      alert("Failed to decline invitation.");
    } finally {
      setActionLoading(null);
    }
  };

  if (loading) {
    return (
      <div className="p-8 flex items-center justify-center min-h-[60vh]">
        <div className="flex flex-col items-center gap-3">
          <div className="w-10 h-10 border-2 border-[#00f3ff] border-t-transparent rounded-full animate-spin"></div>
          <p className="text-gray-400 text-sm">Loading notification center...</p>
        </div>
      </div>
    );
  }

  return (
    <div className="p-4 sm:p-6 lg:p-8 max-w-5xl mx-auto space-y-6">
      {/* Toast Alert */}
      {toastMessage && (
        <div className="fixed top-6 right-6 z-50 bg-[#090b10]/95 border border-[#00f3ff]/60 text-white px-5 sm:px-6 py-3.5 sm:py-4 rounded-xl shadow-[0_0_25px_rgba(0,243,255,0.25)] flex items-center gap-3 backdrop-blur-md transition-all duration-300">
          <CheckCircle2 className="text-[#00f3ff]" size={20} />
          <span className="font-semibold text-xs sm:text-sm">{toastMessage}</span>
        </div>
      )}

      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 pb-4 border-b border-white/5">
        <div>
          <h1 className="text-2xl sm:text-3xl font-bold text-white tracking-tight flex items-center gap-3">
            <Bell className="text-[#00f3ff]" size={26} />
            <span>Notification Center</span>
            {unreadCount > 0 && (
              <span className="text-xs px-2.5 py-0.5 rounded-full bg-[#00f3ff] text-black font-bold">
                {unreadCount} New
              </span>
            )}
          </h1>
          <p className="text-xs sm:text-sm text-gray-400 mt-1">
            {isCoach 
              ? 'Stay updated on athlete workout completions, rep compliance, and form reviews.' 
              : 'View updates from your coach, feedback notes, and session assessments.'}
          </p>
        </div>

        {/* Filter Chips */}
        <div className="flex flex-wrap items-center gap-1.5 self-start sm:self-auto">
          <button
            onClick={() => setActiveFilter('all')}
            className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all cursor-pointer ${
              activeFilter === 'all' 
                ? 'bg-[#00f3ff]/15 text-[#00f3ff] border border-[#00f3ff]/30 shadow-[0_0_10px_rgba(0,243,255,0.15)]' 
                : 'bg-white/5 text-gray-400 hover:text-white border border-white/5'
            }`}
          >
            All ({notifications.length})
          </button>
          <button
            onClick={() => setActiveFilter('unread')}
            className={`px-3 py-1.5 rounded-xl text-xs font-semibold transition-all cursor-pointer ${
              activeFilter === 'unread' 
                ? 'bg-[#00f3ff]/15 text-[#00f3ff] border border-[#00f3ff]/30 shadow-[0_0_10px_rgba(0,243,255,0.15)]' 
                : 'bg-white/5 text-gray-400 hover:text-white border border-white/5'
            }`}
          >
            Pending Action ({unreadCount})
          </button>
        </div>
      </div>

      {/* Notifications List */}
      {filteredNotifications.length === 0 ? (
        <div className="glass-panel border border-white/5 rounded-2xl p-10 text-center space-y-3">
          <div className="w-12 h-12 rounded-2xl bg-white/5 text-gray-500 flex items-center justify-center mx-auto">
            <Bell size={24} />
          </div>
          <h3 className="text-base font-bold text-white">No Notifications Available</h3>
          <p className="text-xs text-gray-400 max-w-sm mx-auto leading-relaxed">
            {isCoach 
              ? 'When your assigned athletes record workout sessions in the mobile app, alerts will appear here.' 
              : 'When your coach reviews your workout form or sends personal coaching notes, they will appear here.'}
          </p>
        </div>
      ) : (
        <div className="space-y-3">
          {filteredNotifications.map((item) => {
            return (
              <motion.div
                key={item.id}
                initial={{ opacity: 0, y: 10 }}
                animate={{ opacity: 1, y: 0 }}
                className={`glass-panel border rounded-2xl p-5 transition-all duration-200 ${
                  !item.isRead 
                    ? 'border-[#00f3ff]/30 bg-[#00f3ff]/[0.02] shadow-[0_0_20px_rgba(0,243,255,0.06)]' 
                    : 'border-white/5 hover:border-white/10'
                }`}
              >
                {/* Case 1: Coaching Invitation */}
                {item.type === 'invite' && (
                  <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                    <div className="flex items-start gap-3.5">
                      <div className="w-10 h-10 rounded-xl bg-[#00f3ff]/15 text-[#00f3ff] flex items-center justify-center shrink-0 border border-[#00f3ff]/30">
                        <Mail size={20} />
                      </div>
                      <div className="space-y-1">
                        <div className="flex items-center gap-2">
                          <h4 className="text-sm font-bold text-white">{item.title}</h4>
                          <span className="text-[10px] px-2 py-0.5 rounded-full bg-amber-400/20 text-amber-300 border border-amber-400/30 font-semibold">
                            Action Required
                          </span>
                        </div>
                        <p className="text-xs text-gray-300 leading-relaxed">{item.subtitle}</p>
                      </div>
                    </div>

                    <div className="flex items-center gap-2.5 self-end sm:self-center shrink-0">
                      <button
                        onClick={handleDeclineInvite}
                        disabled={actionLoading === 'decline'}
                        className="px-3 py-1.5 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold flex items-center gap-1 cursor-pointer disabled:opacity-50"
                      >
                        <X size={14} /> Decline
                      </button>
                      <button
                        onClick={() => handleAcceptInvite(item.pendingInvite)}
                        disabled={actionLoading === 'accept'}
                        className="btn-primary px-4 py-1.5 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer shadow-[0_0_15px_rgba(0,243,255,0.2)] disabled:opacity-50"
                      >
                        <UserCheck size={14} /> {actionLoading === 'accept' ? 'Connecting...' : 'Accept'}
                      </button>
                    </div>
                  </div>
                )}

                {/* Case 2: Workout Completed (Coach View) */}
                {item.type === 'workout' && (
                  <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
                    <div className="flex items-start gap-3.5">
                      <div className="w-10 h-10 rounded-xl bg-purple-500/15 text-purple-400 flex items-center justify-center shrink-0 border border-purple-500/30">
                        <Dumbbell size={20} />
                      </div>
                      <div className="space-y-1">
                        <div className="flex flex-wrap items-center gap-2">
                          <h4 className="text-sm font-bold text-white">{item.title}</h4>
                          <span className="text-[10px] text-gray-500">•</span>
                          <span className="text-xs text-gray-400 font-medium">
                            {item.timestamp.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' })} at {item.timestamp.toLocaleTimeString('en-US', { hour: '2-digit', minute: '2-digit' })}
                          </span>
                        </div>
                        <p className="text-xs text-gray-300 leading-relaxed">{item.subtitle}</p>
                        {item.feedbackSnippet && (
                          <div className="mt-2 p-2.5 rounded-lg bg-white/5 border border-white/5 text-xs text-gray-400">
                            <span className="text-[#00f3ff] font-semibold">Your Note: </span>
                            <span className="italic truncate block">{item.feedbackSnippet}</span>
                          </div>
                        )}
                      </div>
                    </div>

                    <div className="flex items-center gap-3 self-end md:self-center shrink-0">
                      {!item.isRead ? (
                        <span className="text-[11px] px-2.5 py-1 rounded-full bg-amber-500/15 text-amber-300 border border-amber-500/30 font-semibold">
                          Needs Evaluation
                        </span>
                      ) : (
                        <span className="text-[11px] px-2.5 py-1 rounded-full bg-emerald-500/15 text-emerald-400 border border-emerald-500/30 font-semibold flex items-center gap-1">
                          <CheckCircle2 size={11} /> Feedback Sent
                        </span>
                      )}

                      {item.link && (
                        <button
                          onClick={() => navigate(item.link!)}
                          className="px-3.5 py-2 rounded-xl text-xs font-bold bg-[#00f3ff]/10 hover:bg-[#00f3ff]/20 text-[#00f3ff] border border-[#00f3ff]/30 transition-all flex items-center gap-1.5 cursor-pointer shadow-sm"
                        >
                          <span>Review Session</span>
                          <ArrowRight size={13} />
                        </button>
                      )}
                    </div>
                  </div>
                )}

                {/* Case 3: Coach Feedback (Athlete View) */}
                {item.type === 'feedback' && (
                  <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
                    <div className="flex items-start gap-3.5">
                      <div className="w-10 h-10 rounded-xl bg-[#00f3ff]/15 text-[#00f3ff] flex items-center justify-center shrink-0 border border-[#00f3ff]/30 shadow-[0_0_10px_rgba(0,243,255,0.15)]">
                        <MessageSquare size={20} />
                      </div>
                      <div className="space-y-1.5">
                        <div className="flex flex-wrap items-center gap-2">
                          <h4 className="text-sm font-bold text-white">{item.title}</h4>
                          <span className="text-[10px] text-gray-500">•</span>
                          <span className="text-xs text-gray-400 font-medium">
                            {item.timestamp.toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' })}
                          </span>
                        </div>
                        <p className="text-xs sm:text-sm text-gray-200 whitespace-pre-wrap leading-relaxed bg-[#00f3ff]/5 p-3 rounded-xl border border-[#00f3ff]/15">
                          {item.subtitle}
                        </p>
                      </div>
                    </div>

                    <div className="self-end md:self-center shrink-0">
                      {item.link && (
                        <button
                          onClick={() => navigate(item.link!)}
                          className="px-4 py-2 rounded-xl text-xs font-bold bg-[#00f3ff] text-black hover:bg-[#00d0fa] hover:shadow-[0_0_15px_rgba(0,243,255,0.3)] transition-all flex items-center gap-1.5 cursor-pointer"
                        >
                          <span>View Session</span>
                          <ArrowRight size={14} />
                        </button>
                      )}
                    </div>
                  </div>
                )}
              </motion.div>
            );
          })}
        </div>
      )}
    </div>
  );
}
