export interface ExerciseBlockLike {
  exerciseName?: string;
  validReps?: number;
  totalReps?: number;
  avgFormScore?: number;
  muscleGroup?: string;
  category?: string;
}

export interface SessionVolumeLike {
  exerciseNames?: string[];
  exerciseBlocks?: ExerciseBlockLike[];
  totalValidReps?: number;
  validReps?: number;
  totalReps?: number;
  totalDuration?: number;
}

export interface SessionVolumeSummary {
  hasDynamic: boolean;
  hasIsometric: boolean;
  validRepCount: number;
  totalRepCount: number;
  validHoldSeconds: number;
  totalHoldSeconds: number;
}

/**
 * Identifies timed isometric hold movements (currently Plank variants),
 * which store hold duration in seconds inside totalReps/validReps in Firestore.
 */
export function isIsometricExercise(exerciseName?: string): boolean {
  return (exerciseName || '').toLowerCase().includes('plank');
}

/** Formats a second count as a fixed-width MM:SS timer string (e.g. 3 -> "00:03"). */
export function formatTimerMMSS(totalSeconds: number): string {
  const safe = Math.max(0, Math.round(Number(totalSeconds) || 0));
  const mins = Math.floor(safe / 60);
  const secs = safe % 60;
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}

/** Formats an isometric hold duration for tables and summary pills. */
export function formatHoldDisplay(validSeconds: number, totalSeconds?: number): string {
  const valid = Math.max(0, Math.round(Number(validSeconds) || 0));
  const total =
    totalSeconds !== undefined
      ? Math.max(valid, Math.round(Number(totalSeconds) || 0))
      : valid;

  if (valid === total) {
    return `${formatTimerMMSS(valid)} Hold`;
  }
  return `${formatTimerMMSS(valid)} / ${formatTimerMMSS(total)} Hold`;
}

/**
 * Splits a workout session's recorded volume into dynamic rep counts vs isometric
 * hold seconds using exerciseBlocks when loaded, or exerciseNames heuristics otherwise.
 */
export function summarizeSessionVolume(session: SessionVolumeLike): SessionVolumeSummary {
  if (session.exerciseBlocks && Array.isArray(session.exerciseBlocks) && session.exerciseBlocks.length > 0) {
    let hasDynamic = false;
    let hasIsometric = false;
    let validRepCount = 0;
    let totalRepCount = 0;
    let validHoldSeconds = 0;
    let totalHoldSeconds = 0;

    for (const block of session.exerciseBlocks) {
      const totalVal = Math.max(0, Math.round(Number(block.totalReps ?? block.validReps ?? 0) || 0));
      const validVal = Math.max(0, Math.round(Number(block.validReps ?? block.totalReps ?? 0) || 0));

      if (isIsometricExercise(block.exerciseName)) {
        hasIsometric = true;
        validHoldSeconds += validVal;
        totalHoldSeconds += totalVal;
      } else {
        hasDynamic = true;
        validRepCount += validVal;
        totalRepCount += totalVal;
      }
    }

    return {
      hasDynamic,
      hasIsometric,
      validRepCount,
      totalRepCount,
      validHoldSeconds,
      totalHoldSeconds,
    };
  }

  const rawTotal = Math.max(
    0,
    Math.round(Number(session.totalReps ?? session.totalValidReps ?? session.validReps ?? 0) || 0)
  );
  const rawValid = Math.max(
    0,
    Math.round(Number(session.totalValidReps ?? session.validReps ?? session.totalReps ?? 0) || 0)
  );

  const names = (session.exerciseNames || []).filter((n) => typeof n === 'string' && n.trim().length > 0);
  const isometricNames = names.filter((n) => isIsometricExercise(n));

  if (names.length > 0 && isometricNames.length === names.length) {
    return {
      hasDynamic: false,
      hasIsometric: true,
      validRepCount: 0,
      totalRepCount: 0,
      validHoldSeconds: rawValid,
      totalHoldSeconds: rawTotal,
    };
  }

  if (isometricNames.length === 0) {
    return {
      hasDynamic: true,
      hasIsometric: false,
      validRepCount: rawValid,
      totalRepCount: rawTotal,
      validHoldSeconds: 0,
      totalHoldSeconds: 0,
    };
  }

  // Fallback for mixed sessions before exerciseBlocks have been fetched:
  // avoid silently dropping counts while flagging presence of both modes.
  return {
    hasDynamic: true,
    hasIsometric: false,
    validRepCount: rawValid,
    totalRepCount: rawTotal,
    validHoldSeconds: 0,
    totalHoldSeconds: 0,
  };
}

/** Formats session volume consistently for dashboard cards, notifications, and PDF tables. */
export function formatSessionVolumeDisplay(session: SessionVolumeLike): {
  label: string;
  value: string;
  isTimerOnly: boolean;
  isMixed: boolean;
  summary: SessionVolumeSummary;
} {
  const summary = summarizeSessionVolume(session);

  if (summary.hasIsometric && !summary.hasDynamic) {
    return {
      label: 'Plank Timer',
      value: formatHoldDisplay(summary.validHoldSeconds, summary.totalHoldSeconds),
      isTimerOnly: true,
      isMixed: false,
      summary,
    };
  }

  if (summary.hasIsometric && summary.hasDynamic) {
    return {
      label: 'Reps & Hold',
      value: `${summary.validRepCount}/${summary.totalRepCount} reps • ${formatTimerMMSS(summary.validHoldSeconds)}`,
      isTimerOnly: false,
      isMixed: true,
      summary,
    };
  }

  return {
    label: 'Valid Reps',
    value: `${summary.validRepCount} / ${summary.totalRepCount}`,
    isTimerOnly: false,
    isMixed: false,
    summary,
  };
}
