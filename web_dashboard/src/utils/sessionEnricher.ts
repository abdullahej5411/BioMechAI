import { collection, getDocs } from 'firebase/firestore';
import { db } from '../firebase';
import { isIsometricExercise, type ExerciseBlockLike } from './exerciseFormat';

export interface EnrichableSession {
  id: string;
  exerciseNames?: string[];
  exerciseBlocks?: ExerciseBlockLike[];
}

/**
 * Populates the nested `exercises` subcollection onto workout session objects
 * so mixed sessions (dynamic reps + Plank hold timers) report accurate metrics.
 */
export async function enrichSessionsWithExerciseBlocks<T extends EnrichableSession>(
  uid: string,
  sessions: T[],
  options: { plankOnly?: boolean } = {}
): Promise<T[]> {
  if (!uid || sessions.length === 0) return sessions;

  return Promise.all(
    sessions.map(async (session) => {
      if (session.exerciseBlocks && session.exerciseBlocks.length > 0) {
        return session;
      }

      if (options.plankOnly) {
        const names = session.exerciseNames || [];
        if (names.length > 0 && !names.some((n) => isIsometricExercise(n))) {
          return session;
        }
      }

      try {
        const exRef = collection(db, 'users', uid, 'workout_sessions', session.id, 'exercises');
        const exSnap = await getDocs(exRef);
        if (!exSnap.empty) {
          const blocks = exSnap.docs.map((ed) => ({ id: ed.id, ...ed.data() }));
          return { ...session, exerciseBlocks: blocks };
        }
      } catch {
        // Fallback gracefully to top-level session doc counts
      }

      return session;
    })
  );
}
