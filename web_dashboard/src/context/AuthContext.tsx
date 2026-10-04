import React, { createContext, useContext, useState, useEffect } from 'react';
import { auth, db } from '../firebase';
import { onAuthStateChanged, type User as FirebaseUser } from 'firebase/auth';
import { doc, onSnapshot, getDoc } from 'firebase/firestore';

export interface PendingCoachRequest {
  coachId: string;
  coachName: string;
  coachEmail: string;
  sentAt: string;
}

export interface UserProfile {
  uid: string;
  email: string;
  name?: string;
  role: 'trainer' | 'user';
  heightCm?: number;
  weightKg?: number;
  age?: number;
  fitnessGoal?: string;
  bmi?: number;
  contactNumber?: string;
  profilePhotoUrl?: string;
  specialization?: string;
  bio?: string;
  trainerId?: string | null;
  trainerName?: string | null;
  pendingCoachRequest?: PendingCoachRequest | null;
  [key: string]: any;
}

interface AuthContextType {
  currentUser: FirebaseUser | null;
  userProfile: UserProfile | null;
  loading: boolean;
  refreshProfile: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType>({
  currentUser: null,
  userProfile: null,
  loading: true,
  refreshProfile: async () => {},
});

export const useAuth = () => useContext(AuthContext);

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [currentUser, setCurrentUser] = useState<FirebaseUser | null>(null);
  const [userProfile, setUserProfile] = useState<UserProfile | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let docUnsub: (() => void) | null = null;

    const authUnsub = onAuthStateChanged(auth, (user) => {
      setCurrentUser(user);

      if (docUnsub) {
        docUnsub();
        docUnsub = null;
      }

      if (user) {
        // Listen to Firestore profile in real-time
        docUnsub = onSnapshot(
          doc(db, 'users', user.uid),
          (snap) => {
            if (snap.exists()) {
              const data = snap.data();
              setUserProfile({
                uid: user.uid,
                email: user.email || '',
                role: data.role === 'trainer' ? 'trainer' : 'user',
                ...data,
              } as UserProfile);
            } else {
              setUserProfile({
                uid: user.uid,
                email: user.email || '',
                role: 'user',
              } as UserProfile);
            }
            setLoading(false);
          },
          (err) => {
            console.error("Error listening to user profile:", err);
            setLoading(false);
          }
        );
      } else {
        setUserProfile(null);
        setLoading(false);
      }
    });

    return () => {
      authUnsub();
      if (docUnsub) docUnsub();
    };
  }, []);

  const refreshProfile = async () => {
    if (currentUser) {
      try {
        const snap = await getDoc(doc(db, 'users', currentUser.uid));
        if (snap.exists()) {
          const data = snap.data();
          setUserProfile({
            uid: currentUser.uid,
            email: currentUser.email || '',
            role: data.role === 'trainer' ? 'trainer' : 'user',
            ...data,
          } as UserProfile);
        }
      } catch (err) {
        console.error("Error refreshing profile:", err);
      }
    }
  };

  return (
    <AuthContext.Provider value={{ currentUser, userProfile, loading, refreshProfile }}>
      {children}
    </AuthContext.Provider>
  );
};
