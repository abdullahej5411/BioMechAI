import { NavLink, useNavigate } from 'react-router-dom';
import { auth } from '../firebase';
import { signOut } from 'firebase/auth';
import { LayoutDashboard, Users, Settings, LogOut, X, Shield, Activity, Bell } from 'lucide-react';
import { useAuth } from '../context/AuthContext';

export default function Sidebar({ onClose }: { onClose?: () => void }) {
  const navigate = useNavigate();
  const { userProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';

  const handleSignOut = async () => {
    await signOut(auth);
    navigate('/auth');
  };

  return (
    <div className="w-[280px] md:w-64 glass-panel border-r border-white/5 flex flex-col min-h-screen bg-[#090b10]/95 backdrop-blur-xl">
      {/* Brand Header */}
      <div className="p-6 border-b border-white/5 flex items-center justify-between gap-3">
        <div className="flex items-center gap-3 cursor-pointer hover:opacity-80 transition-opacity" onClick={() => { navigate('/'); if (onClose) onClose(); }}>
          <div className="w-10 h-10 rounded-full bg-[#090b10] flex items-center justify-center shadow-[0_0_15px_rgba(0,243,255,0.3)] overflow-hidden border border-[#00f3ff]/30">
            <img src="/logo.png" alt="Logo" className="w-full h-full object-cover scale-[1.05]" />
          </div>
          <div>
            <h1 className="text-xl font-bold tracking-wider text-white">
              BioMech<span className="text-[#00f3ff]">AI</span>
            </h1>
            <div className="flex items-center gap-1.5 mt-0.5">
              {isCoach ? (
                <span className="text-[10px] font-semibold uppercase tracking-wider text-[#9d00ff] bg-[#9d00ff]/10 px-2 py-0.5 rounded-full border border-[#9d00ff]/30 flex items-center gap-1">
                  <Shield size={10} /> Coach
                </span>
              ) : (
                <span className="text-[10px] font-semibold uppercase tracking-wider text-[#00f3ff] bg-[#00f3ff]/10 px-2 py-0.5 rounded-full border border-[#00f3ff]/30 flex items-center gap-1">
                  <Activity size={10} /> Athlete
                </span>
              )}
            </div>
          </div>
        </div>
        {onClose && (
          <button onClick={onClose} className="md:hidden text-gray-400 hover:text-white cursor-pointer">
            <X size={24} />
          </button>
        )}
      </div>
      
      {/* Navigation Links */}
      <div className="flex-1 p-4 flex flex-col gap-2 mt-2">
        <div className="text-xs font-semibold text-gray-500 uppercase tracking-widest px-4 mb-2">Menu</div>
        
        <NavLink to="/" end className={({isActive}) => `nav-link ${isActive ? 'active' : ''}`}>
          <LayoutDashboard size={20} />
          <span>Dashboard</span>
        </NavLink>
        
        <NavLink to="/notifications" className={({isActive}) => `nav-link ${isActive ? 'active' : ''}`}>
          <Bell size={20} />
          <span>Notifications</span>
        </NavLink>
        
        {/* Only Coaches have the Clients Management portal */}
        {isCoach && (
          <NavLink to="/clients" className={({isActive}) => `nav-link ${isActive ? 'active' : ''}`}>
            <Users size={20} />
            <span>Clients</span>
          </NavLink>
        )}
        
        <NavLink to="/profile" className={({isActive}) => `nav-link ${isActive ? 'active' : ''}`}>
          <Settings size={20} />
          <span>Settings</span>
        </NavLink>
      </div>

      {/* User Info & Sign Out Footer */}
      <div className="p-4 border-t border-white/5 space-y-3">
        <div className="px-3 py-2 rounded-xl bg-white/[0.02] border border-white/5 flex items-center gap-3">
          <div className="w-8 h-8 rounded-full bg-gradient-to-tr from-[#00f3ff] to-[#9d00ff] p-0.5 shrink-0">
            <div className="w-full h-full bg-[#090b10] rounded-full flex items-center justify-center text-xs font-bold text-white overflow-hidden">
              {userProfile?.profilePhotoUrl ? (
                <img src={userProfile.profilePhotoUrl} alt="Avatar" className="w-full h-full object-cover" />
              ) : (
                (userProfile?.name || userProfile?.email || 'U').charAt(0).toUpperCase()
              )}
            </div>
          </div>
          <div className="truncate">
            <p className="text-xs font-semibold text-white truncate">{userProfile?.name || 'Athlete'}</p>
            <p className="text-[11px] text-gray-500 truncate">{userProfile?.email}</p>
          </div>
        </div>

        <button 
          onClick={handleSignOut}
          className="w-full flex items-center justify-center gap-2 py-2.5 px-4 rounded-xl text-xs font-medium text-gray-400 hover:text-white hover:bg-white/5 transition-all cursor-pointer"
        >
          <LogOut size={16} />
          <span>Sign Out</span>
        </button>
      </div>
    </div>
  );
}
