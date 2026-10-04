import { useState, useEffect } from 'react';
import { db } from '../firebase';
import { useNavigate } from 'react-router-dom';
import { Search, ChevronRight, ShieldAlert, Download, LayoutDashboard } from 'lucide-react';
import { collection as firestoreCollection, query as firestoreQuery, where as firestoreWhere, getDocs as firestoreGetDocs } from 'firebase/firestore';
import { useAuth } from '../context/AuthContext';
import { generateAssessmentPdf } from '../utils/pdfExport';

export default function ClientListPage() {
  const { currentUser, userProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';
  const navigate = useNavigate();

  const [clients, setClients] = useState<any[]>([]);
  const [searchTerm, setSearchTerm] = useState('');
  const [loading, setLoading] = useState(true);
  const [isExporting, setIsExporting] = useState(false);

  useEffect(() => {
    if (!currentUser || !isCoach) {
      setLoading(false);
      return;
    }

    const fetchClients = async () => {
      try {
        const q = firestoreQuery(firestoreCollection(db, 'users'), firestoreWhere('role', '==', 'user'));
        const querySnapshot = await firestoreGetDocs(q);
        const fetchedClients = querySnapshot.docs
          .map(doc => ({ id: doc.id, ...doc.data() }))
          .filter(c => c.id !== currentUser.uid); // Exclude self!
        setClients(fetchedClients);
      } catch (error) {
        console.error("Error fetching clients:", error);
      } finally {
        setLoading(false);
      }
    };
    fetchClients();
  }, [currentUser, isCoach]);

  const handleDownloadMyReport = async () => {
    if (!userProfile || !currentUser) return;
    setIsExporting(true);
    try {
      // Fetch own sessions
      const sRef = firestoreCollection(db, 'users', currentUser.uid, 'workout_sessions');
      const snap = await firestoreGetDocs(sRef);
      const sessions = snap.docs.map(d => {
        const data = d.data();
        const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
        return { id: d.id, ...data, sessionDate };
      });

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

  // ── ATHLETE VIEW: BEAUTIFIED TRAINER RESTRICTION SCREEN ──
  if (!isCoach) {
    return (
      <div className="p-8 max-w-4xl mx-auto flex items-center justify-center min-h-[80vh]">
        <div className="glass-panel p-8 sm:p-12 rounded-3xl border border-white/10 text-center max-w-xl shadow-2xl relative overflow-hidden">
          {/* Subtle Ambient Glow */}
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

  // ── COACH VIEW: CLIENT ROSTER ──
  const filteredClients = clients.filter(client => 
    client.name?.toLowerCase().includes(searchTerm.toLowerCase()) || 
    client.email?.toLowerCase().includes(searchTerm.toLowerCase())
  );

  return (
    <div className="p-8 max-w-7xl mx-auto space-y-8">
      <div className="flex flex-col md:flex-row justify-between md:items-center gap-4 mb-2">
        <div>
          <h1 className="text-3xl font-bold text-white mb-2">My Clients</h1>
          <p className="text-gray-400">Manage and monitor all your assigned athletes</p>
        </div>
        
        <div className="relative w-full md:w-72">
          <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400" size={18} />
          <input 
            type="text" 
            placeholder="Search athletes..." 
            value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)}
            className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500"
          />
        </div>
      </div>

      <div className="glass-panel rounded-2xl border border-white/10 overflow-hidden">
        <div className="grid grid-cols-12 gap-4 p-4 border-b border-white/5 text-xs font-semibold text-gray-400 uppercase tracking-wider">
          <div className="col-span-5 md:col-span-4">Athlete</div>
          <div className="col-span-4 md:col-span-4">Fitness Goal</div>
          <div className="col-span-3 md:col-span-4 text-right">Action</div>
        </div>

        {loading ? (
          <div className="p-8 text-center text-gray-500">Loading athletes...</div>
        ) : filteredClients.length === 0 ? (
          <div className="p-8 text-center text-gray-500">
            {searchTerm ? "No athletes match your search." : "No registered athletes found."}
          </div>
        ) : (
          <div className="divide-y divide-white/5">
            {filteredClients.map(client => (
              <div 
                key={client.id}
                onClick={() => navigate(`/client/${client.id}`)}
                className="grid grid-cols-12 gap-4 p-4 items-center hover:bg-white/[0.02] cursor-pointer transition-colors"
              >
                <div className="col-span-5 md:col-span-4 flex items-center gap-3">
                  <div className="w-9 h-9 rounded-full bg-gradient-to-tr from-[#00f3ff] to-[#9d00ff] p-0.5 shrink-0">
                    <div className="w-full h-full bg-[#090b10] rounded-full flex items-center justify-center font-bold text-sm text-white overflow-hidden">
                      {client.profilePhotoUrl ? (
                        <img src={client.profilePhotoUrl} alt="Avatar" className="w-full h-full object-cover" />
                      ) : (
                        (client.name || client.email || 'A').charAt(0).toUpperCase()
                      )}
                    </div>
                  </div>
                  <div className="truncate">
                    <div className="font-semibold text-white text-sm truncate">{client.name || 'Athlete'}</div>
                    <div className="text-xs text-gray-500 truncate">{client.email}</div>
                  </div>
                </div>

                <div className="col-span-4 md:col-span-4">
                  <span className="px-2.5 py-1 rounded-full text-xs font-medium bg-[#00f3ff]/10 text-[#00f3ff] border border-[#00f3ff]/20">
                    {client.fitnessGoal || 'General Fitness'}
                  </span>
                </div>

                <div className="col-span-3 md:col-span-4 flex justify-end">
                  <span className="p-1.5 rounded-lg bg-white/5 text-gray-400 group-hover:text-white">
                    <ChevronRight size={18} />
                  </span>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
