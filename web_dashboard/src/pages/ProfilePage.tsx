import React, { useState, useEffect, useRef } from 'react';
import { db, storage } from '../firebase';
import { doc, updateDoc, collection, getDocs } from 'firebase/firestore';
import { ref, uploadBytes, getDownloadURL } from 'firebase/storage';
import { motion, AnimatePresence } from 'framer-motion';
import { 
  User, Mail, Shield, Save, Camera, Phone, Target, UserMinus, UserCheck, X, AlertTriangle, 
  ChevronDown, Check, Download, Award, FileText, Activity, Scale
} from 'lucide-react';
import { useAuth } from '../context/AuthContext';
import { generateAssessmentPdf } from '../utils/pdfExport';

export default function ProfilePage() {
  const { currentUser, userProfile, refreshProfile } = useAuth();
  const isCoach = userProfile?.role === 'trainer';

  // Common Form State
  const [name, setName] = useState('');
  const [contactNumber, setContactNumber] = useState('');
  const [profilePhotoUrl, setProfilePhotoUrl] = useState('');

  // Athlete Biometrics State
  const [heightCm, setHeightCm] = useState<number | string>('');
  const [weightKg, setWeightKg] = useState<number | string>('');
  const [age, setAge] = useState<number | string>('');
  const [fitnessGoal, setFitnessGoal] = useState('General Fitness');
  const [isGoalOpen, setIsGoalOpen] = useState(false);
  const goalDropdownRef = useRef<HTMLDivElement>(null);

  // Coach Professional State
  const [specialization, setSpecialization] = useState('');
  const [bio, setBio] = useState('');

  // UI state
  const [saving, setSaving] = useState(false);
  const [isExporting, setIsExporting] = useState(false);
  const [isDisconnectModalOpen, setIsDisconnectModalOpen] = useState(false);
  const [disconnectLoading, setDisconnectLoading] = useState(false);
  const [coachActionLoading, setCoachActionLoading] = useState(false);
  const [msg, setMsg] = useState('');

  const fitnessGoals = [
    'General Fitness',
    'Weight Loss',
    'Muscle Gain',
    'Endurance',
    'Flexibility'
  ];

  // Sync state when userProfile loads
  useEffect(() => {
    if (userProfile) {
      setName(userProfile.name || '');
      setContactNumber(userProfile.contactNumber || '');
      setProfilePhotoUrl(userProfile.profilePhotoUrl || '');

      if (userProfile.role === 'trainer') {
        setSpecialization(userProfile.specialization || 'Head Biomechanics Coach');
        setBio(userProfile.bio || '');
      } else {
        setHeightCm(userProfile.heightCm || 175);
        setWeightKg(userProfile.weightKg || 70);
        setAge(userProfile.age || 25);
        setFitnessGoal(userProfile.fitnessGoal || 'General Fitness');
      }
    }
  }, [userProfile]);

  // Click outside to close goal dropdown
  useEffect(() => {
    const handleClickOutside = (event: MouseEvent) => {
      if (goalDropdownRef.current && !goalDropdownRef.current.contains(event.target as Node)) {
        setIsGoalOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  // Disconnect from Coach
  const handleConfirmDisconnect = async () => {
    if (!currentUser) return;
    setDisconnectLoading(true);
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        trainerId: null,
        trainerName: null
      });
      setIsDisconnectModalOpen(false);
      setMsg("Successfully disconnected from coach. You are now in independent training mode.");
      if (refreshProfile) await refreshProfile();
    } catch (err) {
      console.error("Error disconnecting from coach:", err);
      alert("Failed to disconnect from coach. Please try again.");
    } finally {
      setDisconnectLoading(false);
    }
  };

  // Accept Coaching Invitation
  const handleAcceptCoachingInvite = async () => {
    if (!currentUser || !userProfile?.pendingCoachRequest) return;
    setCoachActionLoading(true);
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        trainerId: userProfile.pendingCoachRequest.coachId,
        trainerName: userProfile.pendingCoachRequest.coachName,
        pendingCoachRequest: null
      });
      setMsg("Coaching invitation accepted! Your workouts are now connected with your coach.");
      if (refreshProfile) await refreshProfile();
    } catch (err) {
      console.error("Error accepting invite:", err);
      alert("Failed to accept invitation.");
    } finally {
      setCoachActionLoading(false);
    }
  };

  // Decline Coaching Invitation
  const handleDeclineCoachingInvite = async () => {
    if (!currentUser) return;
    setCoachActionLoading(true);
    try {
      await updateDoc(doc(db, 'users', currentUser.uid), {
        pendingCoachRequest: null
      });
      setMsg("Coaching invitation declined.");
      if (refreshProfile) await refreshProfile();
    } catch (err) {
      console.error("Error declining invite:", err);
      alert("Failed to decline invitation.");
    } finally {
      setCoachActionLoading(false);
    }
  };

    // Calculate live BMI for athlete
  const numericHeight = parseFloat(String(heightCm)) || 175;
  const numericWeight = parseFloat(String(weightKg)) || 70;
  const calculatedBmi = Number((numericWeight / Math.pow(numericHeight / 100, 2)).toFixed(1));

  const getBmiCategory = (bmi: number) => {
    if (bmi < 18.5) return { label: 'Underweight', color: 'text-amber-400', bg: 'bg-amber-400/10', border: 'border-amber-400/30' };
    if (bmi < 25) return { label: 'Normal Weight', color: 'text-emerald-400', bg: 'bg-emerald-400/10', border: 'border-emerald-400/30' };
    if (bmi < 30) return { label: 'Overweight', color: 'text-amber-400', bg: 'bg-amber-400/10', border: 'border-amber-400/30' };
    return { label: 'Obese', color: 'text-rose-400', bg: 'bg-rose-400/10', border: 'border-rose-400/30' };
  };

  const bmiCat = getBmiCategory(calculatedBmi);
  const devineBase = 50.0 + 0.9 * (numericHeight - 152);
  const devineMin = (devineBase * 0.95).toFixed(1);
  const devineMax = (devineBase * 1.08).toFixed(1);

  // Save changes to Firestore
  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!currentUser) return;
    setSaving(true);
    setMsg('');

    try {
      const userRef = doc(db, 'users', currentUser.uid);

      if (isCoach) {
        await updateDoc(userRef, {
          name: name.trim(),
          contactNumber: contactNumber.trim(),
          specialization: specialization.trim(),
          bio: bio.trim(),
        });
      } else {
        await updateDoc(userRef, {
          name: name.trim(),
          contactNumber: contactNumber.trim(),
          heightCm: numericHeight,
          weightKg: numericWeight,
          age: parseInt(String(age)) || 25,
          fitnessGoal,
          bmi: calculatedBmi,
        });
      }

      await refreshProfile();
      setMsg('Account settings updated successfully!');
      setTimeout(() => setMsg(''), 3500);
    } catch (err: any) {
      console.error("Error updating profile:", err);
      alert('Error updating profile: ' + (err.message || 'Unknown error'));
    } finally {
      setSaving(false);
    }
  };

  // Profile image upload
  const handleImageUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    if (!e.target.files || e.target.files.length === 0 || !currentUser) return;
    const file = e.target.files[0];
    setSaving(true);
    setMsg('');

    try {
      const storageRef = ref(storage, `profiles/${currentUser.uid}`);
      await uploadBytes(storageRef, file);
      const url = await getDownloadURL(storageRef);
      await updateDoc(doc(db, 'users', currentUser.uid), { profilePhotoUrl: url });
      setProfilePhotoUrl(url);
      await refreshProfile();
      setMsg('Profile photo updated successfully!');
      setTimeout(() => setMsg(''), 3500);
    } catch (err) {
      console.error(err);
      alert('Failed to upload image');
    } finally {
      setSaving(false);
    }
  };

  // Direct assessment PDF download for athletes
  const handleDownloadMyReport = async () => {
    if (!currentUser || !userProfile) return;
    setIsExporting(true);
    try {
      // 1. Fetch workout sessions and enrich with granular exercise blocks
      const sRef = collection(db, 'users', currentUser.uid, 'workout_sessions');
      const snap = await getDocs(sRef);
      const sessions = await Promise.all(snap.docs.map(async (d) => {
        const data = d.data();
        const sessionDate = data.sessionDate?.toDate ? data.sessionDate.toDate() : new Date(data.sessionDate);
        let exerciseBlocks: any[] = [];
        try {
          const exRef = collection(db, 'users', currentUser.uid, 'workout_sessions', d.id, 'exercises');
          const exSnap = await getDocs(exRef);
          if (!exSnap.empty) {
            exerciseBlocks = exSnap.docs.map(ed => ({ id: ed.id, ...ed.data() }));
          }
        } catch {
          // fallback gracefully
        }
        return { id: d.id, ...data, sessionDate, exerciseBlocks };
      }));

      // 2. Fetch latest body scan measurements (anthropometry photogrammetry)
      let latestScan: any = null;
      try {
        const scanRef = collection(db, 'users', currentUser.uid, 'body_scan_measurements');
        const scanSnap = await getDocs(scanRef);
        if (!scanSnap.empty) {
          const scans = scanSnap.docs.map(sd => ({ id: sd.id, ...sd.data() }));
          scans.sort((a: any, b: any) => {
            const timeA = a.recordedAt?.toDate ? a.recordedAt.toDate().getTime() : (a.timestamp?.toDate ? a.timestamp.toDate().getTime() : new Date(a.recordedAt || a.timestamp || 0).getTime());
            const timeB = b.recordedAt?.toDate ? b.recordedAt.toDate().getTime() : (b.timestamp?.toDate ? b.timestamp.toDate().getTime() : new Date(b.recordedAt || b.timestamp || 0).getTime());
            return timeB - timeA;
          });
          latestScan = scans[0];
        }
      } catch (scanErr) {
        console.warn("No scan records found:", scanErr);
      }

      // 3. Fetch body measurements history
      let bodyMeasurements: any[] = [];
      try {
        const measRef = collection(db, 'users', currentUser.uid, 'body_measurements');
        const measSnap = await getDocs(measRef);
        if (!measSnap.empty) {
          bodyMeasurements = measSnap.docs.map(md => ({ id: md.id, ...md.data() }));
          bodyMeasurements.sort((a: any, b: any) => {
            const timeA = a.recordedAt?.toDate ? a.recordedAt.toDate().getTime() : (a.timestamp?.toDate ? a.timestamp.toDate().getTime() : new Date(a.recordedAt || a.timestamp || 0).getTime());
            const timeB = b.recordedAt?.toDate ? b.recordedAt.toDate().getTime() : (b.timestamp?.toDate ? b.timestamp.toDate().getTime() : new Date(b.recordedAt || b.timestamp || 0).getTime());
            return timeB - timeA;
          });
        }
      } catch (measErr) {
        console.warn("No body measurements found:", measErr);
      }

      generateAssessmentPdf({
        athlete: { ...userProfile, heightCm: numericHeight, weightKg: numericWeight, bmi: calculatedBmi, fitnessGoal },
        sessions,
        latestScan,
        bodyMeasurements,
      });
    } catch (err) {
      console.error("Failed to generate PDF:", err);
      alert("Failed to export PDF report. Please try again.");
    } finally {
      setIsExporting(false);
    }
  };

  const containerVariants = { 
    hidden: { opacity: 0, scale: 0.98 }, 
    show: { opacity: 1, scale: 1, transition: { type: "spring" as const, bounce: 0.3 } } 
  };

  return (
    <div className="p-8 max-w-4xl mx-auto space-y-8">
      <div>
        <h1 className="text-3xl font-bold text-white mb-2">Account Settings</h1>
        <p className="text-gray-400">
          {isCoach 
            ? 'Manage your professional coaching profile and BioMechAI preferences.' 
            : 'Manage your athlete profile, biometrics, and assessment preferences.'}
        </p>
      </div>

      <motion.div variants={containerVariants} initial="hidden" animate="show" className="glass-panel rounded-3xl p-6 sm:p-8 border border-white/10 shadow-2xl">
        
        {/* Profile Avatar & Role Badge Header */}
        <div className="flex flex-col sm:flex-row items-center sm:items-start gap-6 mb-8 pb-8 border-b border-white/5 text-center sm:text-left">
          <div className="relative">
            <div className="w-24 h-24 rounded-full bg-gradient-to-tr from-[#00f3ff] to-[#9d00ff] p-1">
              <div className="w-full h-full bg-[#090b10] rounded-full flex items-center justify-center overflow-hidden">
                {profilePhotoUrl ? (
                  <img src={profilePhotoUrl} alt="avatar" className="w-full h-full object-cover" />
                ) : name ? (
                  <img src={`https://api.dicebear.com/7.x/avataaars/svg?seed=${name}`} alt="avatar" />
                ) : (
                  <User size={40} className="text-gray-500" />
                )}
              </div>
            </div>
            <label className="absolute bottom-0 right-0 w-8 h-8 bg-[#161b22] border border-[#00f3ff]/50 rounded-full flex items-center justify-center cursor-pointer hover:bg-[#00f3ff]/20 transition-colors shadow-lg">
              <Camera size={14} className="text-[#00f3ff]" />
              <input type="file" className="hidden" accept="image/*" onChange={handleImageUpload} />
            </label>
          </div>

          <div className="space-y-1.5">
            <h2 className="text-2xl font-bold text-white">{name || 'User'}</h2>
            <div className="flex items-center justify-center sm:justify-start gap-2 mt-1">
              {isCoach ? (
                <span className="px-3 py-1 rounded-full text-xs font-semibold bg-[#9d00ff]/15 text-[#9d00ff] border border-[#9d00ff]/30 flex items-center gap-1.5 shadow-[0_0_15px_rgba(157,0,255,0.2)]">
                  <Shield size={14} /> BioMechAI Certified Coach
                </span>
              ) : (
                <span className="px-3 py-1 rounded-full text-xs font-semibold bg-[#00f3ff]/15 text-[#00f3ff] border border-[#00f3ff]/30 flex items-center gap-1.5 shadow-[0_0_15px_rgba(0,243,255,0.2)]">
                  <Activity size={14} /> BioMechAI Athlete
                </span>
              )}
            </div>
            <p className="text-xs text-gray-500">{currentUser?.email}</p>
          </div>
        </div>

        {/* Success Alert */}
        {msg && (
          <div className="bg-emerald-500/10 text-emerald-400 p-4 rounded-xl mb-6 border border-emerald-500/20 text-sm flex items-center gap-2">
            <Check size={18} />
            <span>{msg}</span>
          </div>
        )}

        <form onSubmit={handleSave} className="space-y-6">
          {/* SECTION 1: ACCOUNT CREDENTIALS (COMMON) */}
          <div>
            <h3 className="text-xs font-semibold uppercase tracking-wider text-gray-400 mb-4 flex items-center gap-2">
              <User size={14} className="text-[#00f3ff]" /> Account Credentials
            </h3>
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div>
                <label className="block text-xs font-medium text-gray-400 mb-1.5">Full Name</label>
                <div className="relative">
                  <User className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-500 pointer-events-none" size={18} />
                  <input 
                    type="text" 
                    value={name} 
                    onChange={e => setName(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500" 
                    required 
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-gray-400 mb-1.5">Email Address</label>
                <div className="relative">
                  <Mail className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-600 pointer-events-none" size={18} />
                  <input 
                    type="email" 
                    value={currentUser?.email || ''} 
                    disabled
                    className="w-full bg-black/60 border border-white/5 rounded-xl py-2.5 pl-10 pr-4 text-sm text-gray-500 cursor-not-allowed" 
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-medium text-gray-400 mb-1.5">Contact Number</label>
                <div className="relative">
                  <Phone className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-500 pointer-events-none" size={18} />
                  <input 
                    type="tel" 
                    value={contactNumber} 
                    onChange={e => setContactNumber(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500" 
                    placeholder="+1 (555) 000-0000"
                  />
                </div>
              </div>
            </div>
          </div>

          {/* SECTION 2: ATHLETE BIOMETRICS & FITNESS (ATHLETE ONLY) */}
          {!isCoach && (
            <div className="pt-6 border-t border-white/5">
              <h3 className="text-xs font-semibold uppercase tracking-wider text-gray-400 mb-4 flex items-center gap-2">
                <Scale size={14} className="text-[#00f3ff]" /> Biometrics & Anthropometric Baseline
              </h3>

              <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mb-4">
                <div>
                  <label className="block text-xs font-medium text-gray-400 mb-1.5">Height (cm)</label>
                  <input 
                    type="number" 
                    value={heightCm} 
                    onChange={e => setHeightCm(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500" 
                    required 
                  />
                </div>

                <div>
                  <label className="block text-xs font-medium text-gray-400 mb-1.5">Weight (kg)</label>
                  <input 
                    type="number" 
                    value={weightKg} 
                    onChange={e => setWeightKg(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500" 
                    required 
                  />
                </div>

                <div>
                  <label className="block text-xs font-medium text-gray-400 mb-1.5">Age</label>
                  <input 
                    type="number" 
                    value={age} 
                    onChange={e => setAge(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] outline-none transition-all placeholder:text-gray-500" 
                    required 
                  />
                </div>
              </div>

              {/* Live BMI & Devine Range KPI Cards */}
              <div className="grid grid-cols-1 md:grid-cols-2 gap-4 p-4 rounded-2xl bg-black/30 border border-white/5 mb-4">
                <div className="flex items-center justify-between">
                  <div>
                    <span className="text-xs text-gray-400 block mb-0.5">Calculated BMI</span>
                    <div className="flex items-baseline gap-2">
                      <span className="text-2xl font-bold text-white">{calculatedBmi}</span>
                      <span className="text-xs text-gray-500">kg/m²</span>
                    </div>
                  </div>
                  <span className={`px-2.5 py-1 rounded-full text-xs font-semibold ${bmiCat.bg} ${bmiCat.color} border ${bmiCat.border}`}>
                    {bmiCat.label}
                  </span>
                </div>

                <div className="border-t md:border-t-0 md:border-l border-white/5 pt-3 md:pt-0 md:pl-4">
                  <span className="text-xs text-gray-400 block mb-0.5">Devine Formula Target Range</span>
                  <div className="flex items-baseline gap-2">
                    <span className="text-xl font-bold text-white">{devineMin} – {devineMax}</span>
                    <span className="text-xs text-gray-500">kg</span>
                  </div>
                </div>
              </div>

              {/* Fitness Goal Custom Dropdown */}
              <div>
                <label className="block text-xs font-medium text-gray-400 mb-1.5">Primary Fitness Goal</label>
                <div className="relative max-w-md" ref={goalDropdownRef}>
                  <button
                    type="button"
                    onClick={() => setIsGoalOpen(!isGoalOpen)}
                    className={`w-full bg-black/40 border ${
                      isGoalOpen 
                        ? 'border-[#00f3ff] shadow-[0_0_15px_rgba(0,243,255,0.25)]' 
                        : 'border-white/10 hover:border-white/20'
                    } rounded-xl py-2.5 pl-10 pr-10 text-sm text-white flex items-center justify-between outline-none transition-all cursor-pointer text-left`}
                  >
                    <Target className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400" size={18} />
                    <span className="truncate">{fitnessGoal}</span>
                    <ChevronDown 
                      className={`absolute right-4 top-1/2 -translate-y-1/2 text-gray-400 transition-transform duration-200 ${
                        isGoalOpen ? 'rotate-180 text-[#00f3ff]' : ''
                      }`} 
                      size={17} 
                    />
                  </button>

                  <AnimatePresence>
                    {isGoalOpen && (
                      <motion.div
                        initial={{ opacity: 0, y: -6, scale: 0.98 }}
                        animate={{ opacity: 1, y: 0, scale: 1 }}
                        exit={{ opacity: 0, y: -6, scale: 0.98 }}
                        transition={{ duration: 0.15 }}
                        className="absolute left-0 right-0 top-full mt-1.5 bg-[#121620]/95 backdrop-blur-xl border border-white/15 rounded-xl shadow-[0_12px_30px_rgba(0,0,0,0.8)] overflow-hidden z-50 p-1.5 space-y-1 max-h-56 overflow-y-auto"
                      >
                        {fitnessGoals.map(goal => {
                          const isSelected = fitnessGoal === goal;
                          return (
                            <button
                              key={goal}
                              type="button"
                              onClick={() => {
                                setFitnessGoal(goal);
                                setIsGoalOpen(false);
                              }}
                              className={`w-full text-left px-3.5 py-2.5 rounded-lg text-sm transition-all flex items-center justify-between cursor-pointer ${
                                isSelected
                                  ? 'bg-[#00f3ff]/15 text-[#00f3ff] font-semibold border border-[#00f3ff]/30'
                                  : 'text-gray-300 hover:bg-white/5 hover:text-white'
                              }`}
                            >
                              <span>{goal}</span>
                              {isSelected && <Check size={16} className="text-[#00f3ff]" />}
                            </button>
                          );
                        })}                      </motion.div>
                    )}
                  </AnimatePresence>
                </div>
              </div>
            </div>
          )}

          {/* SECTION 2: COACH PROFESSIONAL CREDENTIALS (COACH ONLY) */}
          {isCoach && (
            <div className="pt-6 border-t border-white/5">
              <h3 className="text-xs font-semibold uppercase tracking-wider text-gray-400 mb-4 flex items-center gap-2">
                <Award size={14} className="text-[#9d00ff]" /> Professional Coaching Credentials
              </h3>

              <div className="space-y-4">
                <div>
                  <label className="block text-xs font-medium text-gray-400 mb-1.5">Specialization / Coaching Title</label>
                  <input 
                    type="text" 
                    value={specialization} 
                    onChange={e => setSpecialization(e.target.value)} 
                    placeholder="e.g. Head Biomechanics Coach, Strength & Conditioning Specialist"
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#9d00ff] outline-none transition-all placeholder:text-gray-500" 
                  />
                </div>

                <div>
                  <label className="block text-xs font-medium text-gray-400 mb-1.5">Coaching Philosophy & Bio</label>
                  <textarea 
                    rows={4}
                    value={bio} 
                    onChange={e => setBio(e.target.value)} 
                    placeholder="Describe your coaching methodology, clinical focus, and biomechanical guidance philosophy..."
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#9d00ff] outline-none transition-all placeholder:text-gray-500 resize-none" 
                  />
                </div>
              </div>
            </div>
          )}

          {/* SECTION 2.5: COACHING & TRAINER MANAGEMENT (ATHLETE ONLY) */}
          {!isCoach && (
            <div className="pt-6 border-t border-white/5">
              <h3 className="text-xs font-semibold uppercase tracking-wider text-gray-400 mb-4 flex items-center gap-2">
                <Shield size={14} className="text-[#00f3ff]" /> Coaching & Guidance
              </h3>

              {/* Case 1: Active Coach */}
              {userProfile?.trainerId ? (
                <div className="p-5 rounded-2xl bg-black/30 border border-[#00f3ff]/20 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                  <div className="space-y-1">
                    <div className="flex items-center gap-2">
                      <span className="w-2 h-2 rounded-full bg-emerald-400 animate-pulse"></span>
                      <span className="text-xs font-semibold text-emerald-400 uppercase tracking-wider">Active Coaching</span>
                    </div>
                    <div className="text-base font-bold text-white">
                      Coached by {userProfile.trainerName || 'Assigned Trainer'}
                    </div>
                    <p className="text-xs text-gray-400">
                      Your coach can review your workout form scores, rep telemetry, and biomechanical assessment reports.
                    </p>
                  </div>

                  <button
                    type="button"
                    onClick={() => setIsDisconnectModalOpen(true)}
                    className="py-2 px-4 rounded-xl border border-rose-500/30 hover:border-rose-500/60 bg-rose-500/5 hover:bg-rose-500/15 text-rose-400 text-xs font-semibold flex items-center gap-1.5 transition-all cursor-pointer shrink-0"
                  >
                    <UserMinus size={15} />
                    Disconnect from Coach
                  </button>
                </div>
              ) : userProfile?.pendingCoachRequest ? (
                /* Case 2: Pending Invitation */
                <div className="p-5 rounded-2xl bg-amber-500/10 border border-amber-500/30 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                  <div className="space-y-1">
                    <div className="flex items-center gap-2">
                      <span className="w-2 h-2 rounded-full bg-amber-400 animate-pulse"></span>
                      <span className="text-xs font-semibold text-amber-400 uppercase tracking-wider">Pending Coaching Request</span>
                    </div>
                    <div className="text-base font-bold text-white">
                      Invitation from {userProfile.pendingCoachRequest.coachName}
                    </div>
                    <p className="text-xs text-gray-300">
                      {userProfile.pendingCoachRequest.coachEmail} has invited you to join their coaching roster.
                    </p>
                  </div>

                  <div className="flex items-center gap-2 shrink-0">
                    <button
                      type="button"
                      onClick={handleDeclineCoachingInvite}
                      disabled={coachActionLoading}
                      className="py-2 px-3 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold flex items-center gap-1 transition-all cursor-pointer"
                    >
                      <X size={14} /> Decline
                    </button>
                    <button
                      type="button"
                      onClick={handleAcceptCoachingInvite}
                      disabled={coachActionLoading}
                      className="btn-primary py-2 px-4 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer shadow-[0_0_15px_rgba(0,243,255,0.2)]"
                    >
                      <UserCheck size={15} /> Accept Invitation
                    </button>
                  </div>
                </div>
              ) : (
                /* Case 3: Independent Athlete */
                <div className="p-5 rounded-2xl bg-black/30 border border-white/5 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                  <div className="space-y-1">
                    <div className="flex items-center gap-2">
                      <span className="w-2 h-2 rounded-full bg-sky-400"></span>
                      <span className="text-xs font-semibold text-sky-400 uppercase tracking-wider">Self-Guided Athlete</span>
                    </div>
                    <div className="text-sm font-semibold text-white">
                      Independent Training Mode
                    </div>
                    <p className="text-xs text-gray-400">
                      You are training independently. To link with a certified coach, provide your registered email (<span className="text-[#00f3ff]">{currentUser?.email}</span>) to your trainer.
                    </p>
                  </div>
                </div>
              )}
            </div>
          )}

          {/* SECTION 3: ASSESSMENT REPORT BANNER (ATHLETE ONLY) */}
          {!isCoach && (
            <div className="pt-6 border-t border-white/5">
              <div className="p-4 rounded-2xl bg-gradient-to-r from-[#00f3ff]/10 via-[#00f3ff]/5 to-transparent border border-[#00f3ff]/20 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
                <div>
                  <h4 className="text-sm font-semibold text-white flex items-center gap-2 mb-1">
                    <FileText size={16} className="text-[#00f3ff]" />
                    Official Clinical Assessment Report
                  </h4>
                  <p className="text-xs text-gray-400 leading-relaxed">
                    Download your complete PDF assessment report containing full session history, kinematics form scores, and photogrammetry body measurements.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={handleDownloadMyReport}
                  disabled={isExporting}
                  className="px-4 py-2.5 rounded-xl bg-[#00f3ff]/15 hover:bg-[#00f3ff]/25 text-[#00f3ff] border border-[#00f3ff]/40 text-xs font-semibold flex items-center gap-2 shrink-0 transition-all cursor-pointer disabled:opacity-50"
                >
                  <Download size={14} />
                  {isExporting ? 'Generating...' : 'Download PDF'}
                </button>
              </div>
            </div>
          )}

          {/* Form Action Footer */}
          <div className="pt-6 border-t border-white/5 flex justify-end">
            <button 
              type="submit" 
              disabled={saving}
              className="btn-primary py-2.5 px-7 rounded-xl flex items-center gap-2 text-sm font-semibold cursor-pointer disabled:opacity-50"
            >
              <Save size={16} />
              {saving ? 'Saving Changes...' : 'Save Settings'}
            </button>
          </div>
        </form>

              {/* Modal: Confirm Disconnect from Coach */}
        <AnimatePresence>
          {isDisconnectModalOpen && (
            <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/80 backdrop-blur-md">
              <motion.div
                initial={{ opacity: 0, scale: 0.95 }}
                animate={{ opacity: 1, scale: 1 }}
                exit={{ opacity: 0, scale: 0.95 }}
                className="glass-panel w-full max-w-md p-6 sm:p-8 rounded-3xl border border-rose-500/20 shadow-2xl relative"
              >
                <div className="w-12 h-12 rounded-2xl bg-rose-500/10 border border-rose-500/30 text-rose-400 flex items-center justify-center mb-4">
                  <AlertTriangle size={24} />
                </div>

                <h3 className="text-lg font-bold text-white mb-2">Disconnect from Coach?</h3>
                <p className="text-xs sm:text-sm text-gray-300 mb-6 leading-relaxed">
                  Are you sure you want to disconnect from <span className="text-white font-semibold">{userProfile?.trainerName || 'your coach'}</span>?
                  <br /><br />
                  You will transition to independent training mode, and your workout telemetry will no longer be shared with your coach. You can link with a coach again at any time.
                </p>

                <div className="flex items-center justify-end gap-3">
                  <button
                    type="button"
                    onClick={() => setIsDisconnectModalOpen(false)}
                    disabled={disconnectLoading}
                    className="py-2.5 px-4 rounded-xl border border-white/10 hover:bg-white/5 text-gray-300 text-xs font-semibold transition-all cursor-pointer"
                  >
                    Cancel
                  </button>
                  <button
                    type="button"
                    onClick={handleConfirmDisconnect}
                    disabled={disconnectLoading}
                    className="py-2.5 px-5 rounded-xl bg-rose-500 hover:bg-rose-600 text-white text-xs font-semibold transition-all cursor-pointer disabled:opacity-50"
                  >
                    {disconnectLoading ? 'Disconnecting...' : 'Confirm Disconnect'}
                  </button>
                </div>
              </motion.div>
            </div>
          )}
        </AnimatePresence>
      </motion.div>
    </div>
  );
}
