import React, { useState, useEffect } from 'react';
import { db } from '../firebase';
import { useNavigate } from 'react-router-dom';
import { 
  Search, ChevronRight, ShieldAlert, Download, LayoutDashboard, 
  UserPlus, UserMinus, X, Mail, CheckCircle2, AlertCircle, Clock, Trash2 
} from 'lucide-react';
import { 
  collection as firestoreCollection, 
  query as firestoreQuery, 
  where as firestoreWhere, 
  getDocs as firestoreGetDocs,
  doc as firestoreDoc,
  updateDoc as firestoreUpdateDoc 
} from 'firebase/firestore';
import { useAuth } from '../context/AuthContext';
import { generateAssessmentPdf } from '../utils/pdfExport';
import { enrichSessionsWithExerciseBlocks } from '../utils/sessionEnricher';
import { motion, AnimatePresence } from 'framer-motion';

export default function ClientListPage() {
  const { currentUser, userProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';
  const navigate = useNavigate();

  // Tab State: 'active' | 'pending'
  const [activeTab, setActiveTab] = useState<'active' | 'pending'>('active');

  // Client and Invite State
  const [activeClients, setActiveClients] = useState<any[]>([]);
  const [pendingInvites, setPendingInvites] = useState<any[]>([]);
  const [searchTerm, setSearchTerm] = useState('');
  const [loading, setLoading] = useState(true);
  const [isExporting, setIsExporting] = useState(false);

  // Invite Modal State
  const [isInviteModalOpen, setIsInviteModalOpen] = useState(false);
  const [inviteEmail, setInviteEmail] = useState('');
  const [inviteLoading, setInviteLoading] = useState(false);
  const [inviteError, setInviteError] = useState('');
  const [inviteSuccess, setInviteSuccess] = useState('');

  // Confirmation Modals State
  const [removeTarget, setRemoveTarget] = useState<any | null>(null);
  const [cancelTarget, setCancelTarget] = useState<any | null>(null);
  const [actionLoading, setActionLoading] = useState(false);

  // Fetch athletes
  const fetchAthletes = async () => {
    if (!currentUser || !isCoach) {
      setLoading(false);
      return;
    }

    try {
      setLoading(true);
      const q = firestoreQuery(firestoreCollection(db, 'users'), firestoreWhere('role', '==', 'user'));
      const querySnapshot = await firestoreGetDocs(q);
      const allAthletes = querySnapshot.docs
        .map(doc => ({ id: doc.id, ...doc.data() } as any))
        .filter((c: any) => c.id !== currentUser.uid);

      // Active: trainerId matches current coach
      const active = allAthletes.filter((c: any) => c.trainerId === currentUser.uid);
      
      // Pending: pendingCoachRequest.coachId matches current coach
      const pending = allAthletes.filter((c: any) => c.pendingCoachRequest?.coachId === currentUser.uid);

      setActiveClients(active);
      setPendingInvites(pending);
    } catch (error) {
      console.error("Error fetching clients:", error);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    fetchAthletes();
  }, [currentUser, isCoach]);

  // Handle Athlete PDF Export (For Athlete restriction screen)
  const handleDownloadMyReport = async () => {
    if (!userProfile || !currentUser) return;
    setIsExporting(true);
    try {
      const sRef = firestoreCollection(db, 'users', currentUser.uid, 'workout_sessions');
      const snap = await firestoreGetDocs(sRef);
      const rawSessions = snap.docs.map(d => {
        const data = d.data();
        const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
        return { id: d.id, ...data, sessionDate };
      });
      const sessions = await enrichSessionsWithExerciseBlocks(currentUser.uid, rawSessions);

      generateAssessmentPdf({
        athlete: userProfile,
        sessions,
      });
    } catch (err) {
      console.error("Failed to generate PDF:", err);
      alert("Failed to export PDF report. Please try again.");
    } finally {
      setIsExporting(false);
    }
  };

  // Handle Send Coaching Invite
  const handleSendInvite = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!currentUser) return;
    const cleanEmail = inviteEmail.trim().toLowerCase();
    if (!cleanEmail) {
      setInviteError("Please enter a valid athlete email address.");
      return;
    }

    if (cleanEmail === currentUser.email?.toLowerCase()) {
      setInviteError("You cannot invite your own coach account as an athlete.");
      return;
    }

    setInviteLoading(true);
    setInviteError('');
    setInviteSuccess('');

    try {
      const q = firestoreQuery(
        firestoreCollection(db, 'users'), 
        firestoreWhere('email', '==', cleanEmail),
        firestoreWhere('role', '==', 'user')
      );
      const snap = await firestoreGetDocs(q);

      if (snap.empty) {
        setInviteError("No athlete account registered with this email. Make sure they signed up on BioMechAI first.");
        setInviteLoading(false);
        return;
      }

      const athleteDoc = snap.docs[0];
      const athleteData = athleteDoc.data();

      // Check if already on this coach's roster
      if (athleteData.trainerId === currentUser.uid) {
        setInviteError(`${athleteData.name || 'This athlete'} is already in your active roster.`);
        setInviteLoading(false);
        return;
      }

      // Check if assigned to another coach
      if (athleteData.trainerId && athleteData.trainerId !== currentUser.uid) {
        setInviteError(`${athleteData.name || 'This athlete'} is currently training with another coach (${athleteData.trainerName || 'Trainer'}).`);
        setInviteLoading(false);
        return;
      }

      // Check if invite already sent
      if (athleteData.pendingCoachRequest?.coachId === currentUser.uid) {
        setInviteError("An invitation is already pending for this athlete.");
        setInviteLoading(false);
        return;
      }

      // Dispatch invite
      await firestoreUpdateDoc(firestoreDoc(db, 'users', athleteDoc.id), {
        pendingCoachRequest: {
          coachId: currentUser.uid,
          coachName: userProfile?.name || 'Coach',
          coachEmail: currentUser.email || '',
          sentAt: new Date().toISOString()
        }
      });

      setInviteSuccess(`Invitation successfully sent to ${athleteData.name || cleanEmail}!`);
      setInviteEmail('');
      setTimeout(() => {
        setIsInviteModalOpen(false);
        setInviteSuccess('');
        fetchAthletes();
      }, 1200);
    } catch (err: any) {
      console.error("Error sending invite:", err);
      setInviteError(err.message || "Failed to dispatch coaching invitation.");
    } finally {
      setInviteLoading(false);
    }
  };

  // Handle Remove Athlete from Roster
  const handleConfirmRemove = async () => {
    if (!removeTarget) return;
    setActionLoading(true);
    try {
      await firestoreUpdateDoc(firestoreDoc(db, 'users', removeTarget.id), {
        trainerId: null,
        trainerName: null
      });
      setRemoveTarget(null);
      await fetchAthletes();
    } catch (err) {
      console.error("Error removing athlete:", err);
      alert("Failed to remove athlete. Please try again.");
    } finally {
      setActionLoading(false);
    }
  };

  // Handle Cancel Pending Invite
  const handleConfirmCancelInvite = async () => {
    if (!cancelTarget) return;
    setActionLoading(true);
    try {
      await firestoreUpdateDoc(firestoreDoc(db, 'users', cancelTarget.id), {
        pendingCoachRequest: null
      });
      setCancelTarget(null);
      await fetchAthletes();
    } catch (err) {
      console.error("Error cancelling invite:", err);
      alert("Failed to cancel invite. Please try again.");
    } finally {
      setActionLoading(false);
    }
  };

  // ══════════════════════════════════════════════════════════════════
  // ATHLETE VIEW: BEAUTIFIED TRAINER RESTRICTION SCREEN
  // ══════════════════════════════════════════════════════════════════
  if (!isCoach) {
    return (
      <div className="p-8 max-w-4xl mx-auto flex items-center justify-center min-h-[80vh]">
        <div className="glass-panel p-8 sm:p-12 rounded-3xl border border-white/10 text-center max-w-xl shadow-2xl relative overflow-hidden">
          <div className="absolute -top-16 left-1/2 -translate-x-1/2 w-48 h-48 bg-[#00f3ff] rounded-full blur-[90px] opacity-20 pointer-events-none"></div>

          <div className="w-16 h-16 rounded-2xl bg-[#00f3ff]/10 border border-[#00f3ff]/30 text-[#00f3ff] flex items-center justify-center mx-auto mb-6 shadow-[0_0_20px_rgba(0,243,255,0.2)]">
            <ShieldAlert size={32} />
          </div>

          <h1 className="text-2xl sm:text-3xl font-bold text-white mb-3">
            Trainer Access Required
          </h1>
          <p className="text-sm sm:text-base text-gray-300 mb-4 leading-relaxed">
            The client roster and athlete feedback console is reserved for certified <span className="text-[#00f3ff] font-semibold">BioMechAI Trainers & Coaches</span>.
          </p>
          <p className="text-xs sm:text-sm text-gray-500 mb-8">
            As an athlete, your personal biomechanical workout scores, form analysis, and clinical assessment reports are available directly on your personal dashboard.
          </p>

          <div className="flex flex-col sm:flex-row items-center justify-center gap-3">
            <button
              onClick={() => navigate('/')}
              className="w-full sm:w-auto btn-primary py-3 px-6 rounded-xl flex items-center justify-center gap-2 text-sm font-semibold cursor-pointer"
            >
              <LayoutDashboard size={18} />
              Return to My Dashboard
            </button>
            <button
              onClick={handleDownloadMyReport}
              disabled={isExporting}
              className="w-full sm:w-auto py-3 px-6 rounded-xl border border-[#00f3ff]/30 hover:border-[#00f3ff]/60 bg-[#00f3ff]/5 hover:bg-[#00f3ff]/15 text-[#00f3ff] flex items-center justify-center gap-2 text-sm font-semibold transition-all cursor-pointer disabled:opacity-50"
            >
              <Download size={18} />
              {isExporting ? 'Generating PDF...' : 'Download My Assessment (PDF)'}
            </button>
          </div>
        </div>
      </div>
    );
  }

  // ══════════════════════════════════════════════════════════════════
  // COACH VIEW: MULTI-TENANT ROSTER & INVITATION CONSOLE
  // ══════════════════════════════════════════════════════════════════
  const filteredActive = activeClients.filter(c => 
    c.name?.toLowerCase().includes(searchTerm.toLowerCase()) || 
    c.email?.toLowerCase().includes(searchTerm.toLowerCase())
  );

  const filteredPending = pendingInvites.filter(c => 
    c.name?.toLowerCase().includes(searchTerm.toLowerCase()) || 
    c.email?.toLowerCase().includes(searchTerm.toLowerCase())
  );

  return (
    <div className="p-8 max-w-7xl mx-auto space-y-8">
      {/* Header & Primary Actions */}
      <div className="flex flex-col md:flex-row justify-between md:items-center gap-4">
        <div>
          <h1 className="text-3xl font-bold text-white mb-2">My Athlete Roster</h1>
          <p className="text-gray-400">Manage your connected athletes and monitor active coaching invites</p>
        </div>

        <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-3">
          {/* Search Box */}
          <div className="relative w-full sm:w-64">
            <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400" size={17} />
            <input 
              type="text" 
              placeholder="Search athletes..." 
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
              className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500"
            />
          </div>

          {/* Invite Athlete Action */}
          <button
            onClick={() => {
              setInviteError('');
              setInviteSuccess('');
              setIsInviteModalOpen(true);
            }}
            className="btn-primary py-2.5 px-5 rounded-xl flex items-center justify-center gap-2 text-sm font-semibold cursor-pointer shrink-0 shadow-[0_0_20px_rgba(0,243,255,0.2)]"
          >
            <UserPlus size={18} />
            + Invite Athlete
          </button>
        </div>
      </div>

      {/* Tabs: Active vs Pending */}
      <div className="flex items-center gap-2 border-b border-white/10 pb-1">
        <button
          onClick={() => setActiveTab('active')}
          className={`flex items-center gap-2 py-2.5 px-5 rounded-xl text-sm font-semibold transition-all cursor-pointer ${
            activeTab === 'active'
              ? 'bg-[#00f3ff]/15 text-[#00f3ff] border border-[#00f3ff]/30 shadow-[0_0_15px_rgba(0,243,255,0.15)]'
              : 'text-gray-400 hover:text-white hover:bg-white/5 border border-transparent'
          }`}
        >
          <span>Active Roster</span>
          <span className={`text-xs px-2 py-0.5 rounded-full ${activeTab === 'active' ? 'bg-[#00f3ff]/30 text-white' : 'bg-white/10 text-gray-400'}`}>
            {activeClients.length}
          </span>
        </button>

        <button
          onClick={() => setActiveTab('pending')}
          className={`flex items-center gap-2 py-2.5 px-5 rounded-xl text-sm font-semibold transition-all cursor-pointer ${
            activeTab === 'pending'
              ? 'bg-[#9d00ff]/15 text-[#c05eff] border border-[#9d00ff]/30 shadow-[0_0_15px_rgba(157,0,255,0.15)]'
              : 'text-gray-400 hover:text-white hover:bg-white/5 border border-transparent'
          }`}
        >
          <Clock size={16} />
          <span>Pending Invitations</span>
          <span className={`text-xs px-2 py-0.5 rounded-full ${activeTab === 'pending' ? 'bg-[#9d00ff]/30 text-white' : 'bg-white/10 text-gray-400'}`}>
            {pendingInvites.length}
          </span>
        </button>
      </div>

      {/* Active Clients Content */}
      {activeTab === 'active' && (
        <div className="glass-panel rounded-2xl border border-white/10 overflow-hidden">
          <div className="grid grid-cols-12 gap-4 p-4 border-b border-white/5 text-xs font-semibold text-gray-400 uppercase tracking-wider">
            <div className="col-span-5 md:col-span-4">Athlete</div>
            <div className="col-span-3 md:col-span-3">Fitness Goal</div>
            <div className="hidden md:block col-span-2">Biometrics</div>
            <div className="col-span-4 md:col-span-3 text-right">Actions</div>
          </div>

          {loading ? (
            <div className="p-12 text-center text-gray-500">Loading your athlete roster...</div>
          ) : filteredActive.length === 0 ? (
            <div className="p-12 text-center space-y-3">
              <div className="w-12 h-12 rounded-full bg-white/5 text-gray-500 flex items-center justify-center mx-auto">
                <UserPlus size={24} />
              </div>
              <div className="text-white font-semibold">No athletes currently on your active roster</div>
              <p className="text-xs text-gray-500 max-w-md mx-auto">
                Invite an athlete using the <span className="text-[#00f3ff] font-medium">+ Invite Athlete</span> button above, or ask them to accept a pending invitation on their app.
              </p>
            </div>
          ) : (
            <div className="divide-y divide-white/5">
              {filteredActive.map(client => (
                <div 
                  key={client.id}
                  className="grid grid-cols-12 gap-4 p-4 items-center hover:bg-white/[0.02] transition-colors"
                >
                  {/* Athlete Info */}
                  <div 
                    onClick={() => navigate(`/client/${client.id}`)}
                    className="col-span-5 md:col-span-4 flex items-center gap-3 cursor-pointer group"
                  >
                    <div className="w-10 h-10 rounded-full bg-gradient-to-tr from-[#00f3ff] to-[#9d00ff] p-0.5 shrink-0 group-hover:scale-105 transition-transform">
                      <div className="w-full h-full bg-[#090b10] rounded-full flex items-center justify-center font-bold text-sm text-white overflow-hidden">
                        {client.profilePhotoUrl ? (
                          <img src={client.profilePhotoUrl} alt="Avatar" className="w-full h-full object-cover" />
                        ) : (
                          (client.name || client.email || 'A').charAt(0).toUpperCase()
                        )}
                      </div>
                    </div>
                    <div className="truncate">
                      <div className="font-semibold text-white text-sm truncate group-hover:text-[#00f3ff] transition-colors">
                        {client.name || 'Athlete'}
                      </div>
                      <div className="text-xs text-gray-500 truncate">{client.email}</div>
                    </div>
                  </div>

                  {/* Fitness Goal */}
                  <div className="col-span-3 md:col-span-3">
                    <span className="px-2.5 py-1 rounded-full text-xs font-medium bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/20">
                      {client.fitnessGoal || 'General Fitness'}
                    </span>
                  </div>

                  {/* Biometrics */}
                  <div className="hidden md:block col-span-2 text-xs text-gray-400">
                    <div>{client.heightCm ? `${client.heightCm} cm` : '—'} • {client.weightKg ? `${client.weightKg} kg` : '—'}</div>
                    <div className="text-gray-500">{client.age ? `${client.age} yrs` : ''}</div>
                  </div>

                  {/* Actions */}
                  <div className="col-span-4 md:col-span-3 flex items-center justify-end gap-2">
                    <button
                      onClick={() => navigate(`/client/${client.id}`)}
                      className="py-1.5 px-3 rounded-lg bg-white/5 hover:bg-[#00f3ff]/10 border border-white/10 hover:border-[#00f3ff]/30 text-xs font-semibold text-white hover:text-[#00f3ff] flex items-center gap-1 transition-all cursor-pointer"
                    >
                      <span>Analytics</span>
                      <ChevronRight size={14} />
                    </button>
                    <button
                      onClick={(e) => {
                        e.stopPropagation();
                        setRemoveTarget(client);
                      }}
                      title="Remove from Roster"
                      className="p-1.5 rounded-lg bg-rose-500/10 hover:bg-rose-500/20 border border-rose-500/20 text-rose-400 hover:text-rose-300 transition-all cursor-pointer"
                    >
                      <UserMinus size={15} />
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Pending Invites Content */}
      {activeTab === 'pending' && (
        <div className="glass-panel rounded-2xl border border-white/10 overflow-hidden">
          <div className="grid grid-cols-12 gap-4 p-4 border-b border-white/5 text-xs font-semibold text-gray-400 uppercase tracking-wider">
            <div className="col-span-5 md:col-span-4">Invited Athlete</div>
            <div className="col-span-4 md:col-span-4">Invitation Status</div>
            <div className="col-span-3 md:col-span-4 text-right">Action</div>
          </div>

          {loading ? (
            <div className="p-12 text-center text-gray-500">Loading pending invitations...</div>
          ) : filteredPending.length === 0 ? (
            <div className="p-12 text-center space-y-2">
              <div className="w-10 h-10 rounded-full bg-white/5 text-gray-500 flex items-center justify-center mx-auto mb-2">
                <Clock size={20} />
              </div>
              <div className="text-white font-semibold">No pending invitations</div>
              <p className="text-xs text-gray-500">When you invite athletes who haven't accepted yet, they will appear here.</p>
            </div>
          ) : (
            <div className="divide-y divide-white/5">
              {filteredPending.map(invite => (
                <div 
                  key={invite.id}
                  className="grid grid-cols-12 gap-4 p-4 items-center hover:bg-white/[0.02] transition-colors"
                >
                  <div className="col-span-5 md:col-span-4 flex items-center gap-3">
                    <div className="w-9 h-9 rounded-full bg-amber-500/10 border border-amber-500/30 text-amber-400 flex items-center justify-center font-bold text-sm shrink-0">
                      <Mail size={16} />
                    </div>
                    <div className="truncate">
                      <div className="font-semibold text-white text-sm truncate">{invite.name || 'Athlete'}</div>
                      <div className="text-xs text-gray-500 truncate">{invite.email}</div>
                    </div>
                  </div>

                  <div className="col-span-4 md:col-span-4">
                    <span className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-medium bg-amber-400/10 text-amber-400 border border-amber-400/20">
                      <span className="w-1.5 h-1.5 rounded-full bg-amber-400 animate-pulse"></span>
                      Awaiting Acceptance
                    </span>
                    <div className="text-[11px] text-gray-500 mt-1">
                      Sent {invite.pendingCoachRequest?.sentAt ? new Date(invite.pendingCoachRequest.sentAt).toLocaleDateString() : 'recently'}
                    </div>
                  </div>

                  <div className="col-span-3 md:col-span-4 flex justify-end">
                    <button
                      onClick={() => setCancelTarget(invite)}
                      className="py-1.5 px-3 rounded-lg border border-rose-500/20 hover:border-rose-500/40 bg-rose-500/5 hover:bg-rose-500/15 text-rose-400 text-xs font-medium flex items-center gap-1.5 transition-all cursor-pointer"
                    >
                      <Trash2 size={13} />
                      Cancel Invite
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* ══════════════════════════════════════════════════════════════ */}
      {/* MODAL 1: INVITE ATHLETE MODAL                                  */}
      {/* ══════════════════════════════════════════════════════════════ */}
      <AnimatePresence>
        {isInviteModalOpen && (
          <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
            <motion.div
              initial={{ opacity: 0, scale: 0.95 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={{ opacity: 0, scale: 0.95 }}
              className="glass-panel w-full max-w-md p-6 sm:p-8 rounded-3xl border border-white/10 shadow-2xl relative overflow-hidden"
            >
              <div className="absolute -top-12 -right-12 w-36 h-36 bg-[#00f3ff] rounded-full blur-[80px] opacity-20 pointer-events-none"></div>

              <div className="flex items-center justify-between mb-6">
                <div className="flex items-center gap-3">
                  <div className="w-10 h-10 rounded-xl bg-[#00f3ff]/10 border border-[#00f3ff]/30 text-[#00f3ff] flex items-center justify-center">
                    <UserPlus size={20} />
                  </div>
                  <div>
                    <h3 className="text-lg font-bold text-white">Invite Athlete</h3>
                    <p className="text-xs text-gray-400">Add an athlete to your coaching roster</p>
                  </div>
                </div>
                <button
                  onClick={() => setIsInviteModalOpen(false)}
                  className="p-1.5 rounded-lg text-gray-400 hover:text-white hover:bg-white/10 transition-colors"
                >
                  <X size={18} />
                </button>
              </div>

              <form onSubmit={handleSendInvite} className="space-y-4">
                <div>
                  <label className="block text-xs font-semibold uppercase tracking-wider text-gray-400 mb-2">
                    Athlete's Registered Email
                  </label>
                  <div className="relative">
                    <Mail className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-500" size={17} />
                    <input
                      type="email"
                      required
                      placeholder="e.g. athlete@gmail.com"
                      value={inviteEmail}
                      onChange={(e) => setInviteEmail(e.target.value)}
                      className="w-full bg-black/50 border border-white/10 rounded-xl py-3 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-600"
                    />
                  </div>
                  <p className="text-[11px] text-gray-500 mt-2">
                    The athlete must already have an account on BioMechAI. An invitation card will appear on their dashboard and mobile app for them to accept.
                  </p>
                </div>

                {inviteError && (
                  <div className="p-3 rounded-xl bg-rose-500/10 border border-rose-500/20 text-rose-400 text-xs flex items-center gap-2">
                    <AlertCircle size={16} className="shrink-0" />
                    <span>{inviteError}</span>
                  </div>
                )}

                {inviteSuccess && (
                  <div className="p-3 rounded-xl bg-emerald-500/10 border border-emerald-500/20 text-emerald-400 text-xs flex items-center gap-2">
                    <CheckCircle2 size={16} className="shrink-0" />
                    <span>{inviteSuccess}</span>
                  </div>
                )}

                <div className="flex items-center justify-end gap-3 pt-2">
                  <button
                    type="button"
                    onClick={() => setIsInviteModalOpen(false)}
                    className="py-2.5 px-4 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold transition-all cursor-pointer"
                  >
                    Cancel
                  </button>
                  <button
                    type="submit"
                    disabled={inviteLoading}
                    className="btn-primary py-2.5 px-5 rounded-xl text-xs font-semibold flex items-center gap-2 cursor-pointer disabled:opacity-50"
                  >
                    {inviteLoading ? 'Dispatching...' : 'Send Coaching Invite'}
                  </button>
                </div>
              </form>
            </motion.div>
          </div>
        )}
      </AnimatePresence>

      {/* ══════════════════════════════════════════════════════════════ */}
      {/* MODAL 2: CONFIRM REMOVE ATHLETE FROM ROSTER                    */}
      {/* ══════════════════════════════════════════════════════════════ */}
      <AnimatePresence>
        {removeTarget && (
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

              <h3 className="text-lg font-bold text-white mb-2">Remove Athlete from Roster?</h3>
              <p className="text-xs sm:text-sm text-gray-300 mb-6 leading-relaxed">
                Are you sure you want to remove <span className="text-white font-semibold">{removeTarget.name || removeTarget.email}</span> from your coaching roster?
                <br /><br />
                They will transition to independent training mode, and their workout telemetry will no longer be shared with your coach portal.
              </p>

              <div className="flex items-center justify-end gap-3">
                <button
                  type="button"
                  onClick={() => setRemoveTarget(null)}
                  disabled={actionLoading}
                  className="py-2.5 px-4 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold transition-all cursor-pointer"
                >
                  Cancel
                </button>
                <button
                  type="button"
                  onClick={handleConfirmRemove}
                  disabled={actionLoading}
                  className="py-2.5 px-5 rounded-xl bg-rose-500 hover:bg-rose-600 text-white text-xs font-semibold transition-all cursor-pointer disabled:opacity-50"
                >
                  {actionLoading ? 'Removing...' : 'Confirm Removal'}
                </button>
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>

      {/* ══════════════════════════════════════════════════════════════ */}
      {/* MODAL 3: CONFIRM CANCEL PENDING INVITATION                    */}
      {/* ══════════════════════════════════════════════════════════════ */}
      <AnimatePresence>
        {cancelTarget && (
          <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
            <motion.div
              initial={{ opacity: 0, scale: 0.95 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={{ opacity: 0, scale: 0.95 }}
              className="glass-panel w-full max-w-md p-6 sm:p-8 rounded-3xl border border-white/10 shadow-2xl relative"
            >
              <div className="w-12 h-12 rounded-2xl bg-amber-500/10 border border-amber-500/30 text-amber-400 flex items-center justify-center mb-4">
                <Trash2 size={24} />
              </div>

              <h3 className="text-lg font-bold text-white mb-2">Cancel Invitation?</h3>
              <p className="text-xs sm:text-sm text-gray-300 mb-6 leading-relaxed">
                Revoke the coaching invitation sent to <span className="text-white font-semibold">{cancelTarget.name || cancelTarget.email}</span>? The pending request card will be removed from their dashboard.
              </p>

              <div className="flex items-center justify-end gap-3">
                <button
                  type="button"
                  onClick={() => setCancelTarget(null)}
                  disabled={actionLoading}
                  className="py-2.5 px-4 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold transition-all cursor-pointer"
                >
                  Keep Invite
                </button>
                <button
                  type="button"
                  onClick={handleConfirmCancelInvite}
                  disabled={actionLoading}
                  className="py-2.5 px-5 rounded-xl bg-rose-500/80 hover:bg-rose-600 text-white text-xs font-semibold transition-all cursor-pointer disabled:opacity-50"
                >
                  {actionLoading ? 'Cancelling...' : 'Revoke Invite'}
                </button>
              </div>
            </motion.div>
          </div>
        )}
      </AnimatePresence>
    </div>
  );
}
