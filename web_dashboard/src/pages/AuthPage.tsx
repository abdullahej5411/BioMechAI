import React, { useState, useRef, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { auth, db } from '../firebase';
import { 
  signInWithEmailAndPassword, 
  createUserWithEmailAndPassword, 
  sendEmailVerification, 
  signOut 
} from 'firebase/auth';
import { doc, setDoc, serverTimestamp } from 'firebase/firestore';
import { motion, AnimatePresence } from 'framer-motion';
import { Mail, Lock, User, ArrowRight, Shield, Activity, Target, ChevronDown, Check } from 'lucide-react';

export default function AuthPage() {
  const [isLogin, setIsLogin] = useState(true);
  
  // Common Credentials
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [name, setName] = useState('');
  const [role, setRole] = useState<'trainer' | 'user'>('trainer');

  // Athlete-Specific Biometrics
  const [height, setHeight] = useState('');
  const [weight, setWeight] = useState('');
  const [age, setAge] = useState('');
  const [fitnessGoal, setFitnessGoal] = useState('General Fitness');
  const [isGoalOpen, setIsGoalOpen] = useState(false);
  const goalDropdownRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const handleClickOutside = (event: MouseEvent) => {
      if (goalDropdownRef.current && !goalDropdownRef.current.contains(event.target as Node)) {
        setIsGoalOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);
  
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [msg, setMsg] = useState('');
  const [showResend, setShowResend] = useState(false);
  const [resendLoading, setResendLoading] = useState(false);
  
  const navigate = useNavigate();

  const fitnessGoals = [
    'General Fitness',
    'Weight Loss',
    'Muscle Gain',
    'Endurance',
    'Flexibility'
  ];

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    setMsg('');
    setShowResend(false);
    setLoading(true);

    try {
      if (isLogin) {
        const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
        
        // Strict Email Verification Guard
        if (!cred.user.emailVerified) {
          await signOut(auth);
          setError(`Your email (${email.trim()}) is not verified yet. Please check your inbox (or spam folder) and click the activation link before signing in.`);
          setShowResend(true);
          return;
        }

        navigate('/');
      } else {
        if (!name.trim()) throw new Error('Please enter your full name.');
        if (password.length < 6) throw new Error('Password must be at least 6 characters long.');
        if (password !== confirmPassword) throw new Error('Passwords do not match. Please verify your password.');

        const cred = await createUserWithEmailAndPassword(auth, email.trim(), password);
        
        if (role === 'trainer') {
          // Coach Account: Professional Profile
          await setDoc(doc(db, 'users', cred.user.uid), {
            email: email.trim().toLowerCase(),
            name: name.trim(),
            role: 'trainer',
            createdAt: serverTimestamp()
          });
        } else {
          // Athlete Account: Biometric & Fitness Profile (Mirrors Mobile App)
          const h = parseFloat(height) || 175.0;
          const w = parseFloat(weight) || 70.0;
          const a = parseInt(age) || 25;
          const bmi = Number((w / Math.pow(h / 100, 2)).toFixed(1));

          await setDoc(doc(db, 'users', cred.user.uid), {
            email: email.trim().toLowerCase(),
            name: name.trim(),
            role: 'user',
            heightCm: h,
            weightKg: w,
            age: a,
            fitnessGoal,
            bmi,
            createdAt: serverTimestamp()
          });
        }

        // Send Email Verification and immediately sign out
        await sendEmailVerification(cred.user);
        await signOut(auth);

        // Switch to sign-in view and prompt user
        setIsLogin(true);
        setPassword('');
        setConfirmPassword('');
        setMsg(`Account created successfully! A verification link has been sent to ${email.trim()}. Please click the link in your email to activate your account before signing in.`);
        setShowResend(true);
      }
    } catch (err: any) {
      setError(err.message || 'Authentication failed');
    } finally {
      setLoading(false);
    }
  };

  const handleResendVerification = async () => {
    if (!email.trim()) {
      setError('Please enter your email address to resend the verification link.');
      return;
    }
    if (!password) {
      setError('Please enter your password so we can authenticate and resend your activation link.');
      return;
    }

    setResendLoading(true);
    setError('');
    setMsg('');

    try {
      const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
      if (cred.user.emailVerified) {
        navigate('/');
        return;
      }
      await sendEmailVerification(cred.user);
      await signOut(auth);
      setMsg(`A new verification link has been sent to ${email.trim()}. Please check your inbox and spam folder.`);
      setShowResend(false);
    } catch (err: any) {
      setError(err.message || 'Failed to resend verification email.');
    } finally {
      setResendLoading(false);
    }
  };

  return (
    <div className="min-h-screen bg-[#090b10] flex items-center justify-center relative overflow-y-auto p-4 sm:p-6">
      {/* Background Neon Orbs */}
      <div className="absolute top-1/4 left-1/4 w-[400px] h-[400px] bg-[#00f3ff] rounded-full blur-[120px] opacity-20 animate-pulse pointer-events-none"></div>
      <div className="absolute bottom-1/4 right-1/4 w-[500px] h-[500px] bg-[#9d00ff] rounded-full blur-[150px] opacity-10 pointer-events-none"></div>

      <motion.div 
        initial={{ opacity: 0, y: 20 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.6, ease: [0.22, 1, 0.36, 1] }}
        className="w-full max-w-[420px] relative z-10 my-auto"
      >
        <div className="glass-panel rounded-2xl p-6 sm:p-7 shadow-2xl relative border border-white/10">
          
          <div className="flex flex-col items-center mb-5">
            <div className="w-14 h-14 rounded-full bg-[#090b10] flex items-center justify-center shadow-[0_0_25px_rgba(0,243,255,0.35)] mb-2.5 overflow-hidden border-2 border-[#00f3ff]/30">
              <img src="/logo.png" alt="BioMechAI Logo" className="w-full h-full object-cover scale-[1.05]" />
            </div>
            <h1 className="text-2xl font-bold tracking-tight text-white">
              BioMech<span className="text-[#00f3ff]">AI</span>
            </h1>
            <p className="text-gray-400 text-xs sm:text-sm text-center font-normal mt-0.5">
              {isLogin ? 'Sign in to your portal' : 'Create your account'}
            </p>
          </div>

          <AnimatePresence mode="wait">
            {error && (
              <motion.div initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} className="bg-red-500/10 border border-red-500/30 text-red-400 p-3 rounded-xl mb-4 text-xs sm:text-sm text-center">
                <div>{error}</div>
                {showResend && isLogin && (
                  <button
                    type="button"
                    onClick={handleResendVerification}
                    disabled={resendLoading}
                    className="mt-2 text-xs text-[#00f3ff] hover:text-white underline underline-offset-4 transition-colors font-medium cursor-pointer disabled:opacity-50 block mx-auto"
                  >
                    {resendLoading ? 'Sending link...' : "Didn't receive it? Resend Verification Email"}
                  </button>
                )}
              </motion.div>
            )}
            {msg && (
              <motion.div initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} className="bg-[#00f3ff]/10 border border-[#00f3ff]/30 text-[#00f3ff] p-3 rounded-xl mb-4 text-xs sm:text-sm text-center">
                {msg}
              </motion.div>
            )}
          </AnimatePresence>

          <form onSubmit={handleSubmit} className="space-y-3">
            <AnimatePresence>
              {!isLogin && (
                <>
                  {/* Role Selector Segment */}
                  <motion.div initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} className="mb-3.5">
                    <div className="text-center mb-1.5">
                      <span className="text-[11px] font-semibold text-gray-400 uppercase tracking-widest">
                        Sign Up As
                      </span>
                    </div>
                    <div className="grid grid-cols-2 gap-1.5 p-1 bg-black/40 border border-white/10 rounded-xl">
                      <button
                        type="button"
                        onClick={() => setRole('trainer')}
                        className={`py-2 rounded-lg text-xs sm:text-sm font-medium flex items-center justify-center gap-1.5 transition-all cursor-pointer ${
                          role === 'trainer'
                            ? 'bg-[#00f3ff] text-black font-semibold shadow-[0_0_15px_rgba(0,243,255,0.35)]'
                            : 'text-gray-400 hover:text-white'
                        }`}
                      >
                        <Shield size={15} /> Coach / Trainer
                      </button>
                      <button
                        type="button"
                        onClick={() => setRole('user')}
                        className={`py-2 rounded-lg text-xs sm:text-sm font-medium flex items-center justify-center gap-1.5 transition-all cursor-pointer ${
                          role === 'user'
                            ? 'bg-[#00f3ff] text-black font-semibold shadow-[0_0_15px_rgba(0,243,255,0.35)]'
                            : 'text-gray-400 hover:text-white'
                        }`}
                      >
                        <Activity size={15} /> Athlete
                      </button>
                    </div>
                  </motion.div>

                  {/* Full Name */}
                  <motion.div initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} className="relative">
                    <User className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" size={18} />
                    <input 
                      type="text" 
                      placeholder="Full Name" 
                      value={name} 
                      onChange={e => setName(e.target.value)} 
                      className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                      required 
                    />
                  </motion.div>
                </>
              )}
            </AnimatePresence>

            {/* Email Address */}
            <div className="relative">
              <Mail className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" size={18} />
              <input 
                type="email" 
                placeholder="Email Address" 
                value={email} 
                onChange={e => setEmail(e.target.value)} 
                className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                required 
              />
            </div>

            {/* Password */}
            <div className="relative">
              <Lock className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" size={18} />
              <input 
                type="password" 
                placeholder="Password" 
                value={password} 
                onChange={e => setPassword(e.target.value)} 
                className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                required 
              />
            </div>

            {/* Confirm Password (Registration Only) */}
            <AnimatePresence>
              {!isLogin && (
                <motion.div initial={{ opacity: 0, height: 0 }} animate={{ opacity: 1, height: 'auto' }} exit={{ opacity: 0, height: 0 }} className="relative">
                  <Lock className="absolute left-3.5 top-1/2 -translate-y-1/2 text-gray-400 pointer-events-none" size={18} />
                  <input 
                    type="password" 
                    placeholder="Confirm Password" 
                    value={confirmPassword} 
                    onChange={e => setConfirmPassword(e.target.value)} 
                    className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 pl-10 pr-4 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                    required 
                  />
                </motion.div>
              )}
            </AnimatePresence>

            {/* Athlete-Specific Biometric Fields (Mirrors Mobile App) */}
            <AnimatePresence>
              {!isLogin && role === 'user' && (
                <motion.div 
                  initial={{ opacity: 0, height: 0 }} 
                  animate={{ opacity: 1, height: 'auto' }} 
                  exit={{ opacity: 0, height: 0 }} 
                  className="space-y-3 pt-1 border-t border-white/5"
                >
                  {/* Height & Weight Row */}
                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <input 
                        type="number" 
                        placeholder="Height (cm)" 
                        value={height} 
                        onChange={e => setHeight(e.target.value)} 
                        className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                        required 
                      />
                    </div>
                    <div>
                      <input 
                        type="number" 
                        placeholder="Weight (kg)" 
                        value={weight} 
                        onChange={e => setWeight(e.target.value)} 
                        className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                        required 
                      />
                    </div>
                  </div>

                  {/* Age Input */}
                  <div>
                    <input 
                      type="number" 
                      placeholder="Age" 
                      value={age} 
                      onChange={e => setAge(e.target.value)} 
                      className="w-full bg-black/40 border border-white/10 rounded-xl py-2.5 px-3.5 text-sm text-white focus:border-[#00f3ff] focus:shadow-[0_0_15px_rgba(0,243,255,0.2)] outline-none transition-all placeholder:text-gray-500" 
                      required 
                    />
                  </div>

                  {/* Fitness Goal Custom Dropdown */}
                  <div className="relative" ref={goalDropdownRef}>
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
                      <span className="truncate font-normal text-white">{fitnessGoal}</span>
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
                          })}
                        </motion.div>
                      )}
                    </AnimatePresence>
                  </div>
                </motion.div>
              )}
            </AnimatePresence>

            {isLogin && (
              <div className="flex justify-end pt-0.5">
                <button type="button" onClick={() => navigate('/forgot-password')} className="text-xs text-[#00f3ff] hover:text-white transition-colors cursor-pointer">
                  Forgot password?
                </button>
              </div>
            )}

            <button disabled={loading} type="submit" className="w-full btn-primary py-3 rounded-xl flex items-center justify-center gap-2 mt-4 text-base font-semibold disabled:opacity-50 cursor-pointer">
              {loading ? 'Processing...' : (isLogin ? 'Sign In' : 'Create Account')}
              {!loading && <ArrowRight size={18} />}
            </button>
          </form>

          <div className="mt-5 text-center border-t border-white/5 pt-3.5">
            <p className="text-xs text-gray-400">
              {isLogin ? "Don't have an account? " : "Already have an account? "}
              <button 
                onClick={() => { 
                  setIsLogin(!isLogin); 
                  setError(''); 
                  setMsg(''); 
                  setShowResend(false); 
                }} 
                className="text-[#00f3ff] font-semibold hover:text-white transition-colors ml-1 cursor-pointer"
              >
                {isLogin ? 'Sign Up' : 'Sign In'}
              </button>
            </p>
          </div>

        </div>
      </motion.div>
    </div>
  );
}
