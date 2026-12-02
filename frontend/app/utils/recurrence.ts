// SPEC §3 recurring chores: the repeat schedule a parent picks, how it's sent
// to the API, and the short "🔁 every other Sat" label on a chore card.
// Days are 0 = Sunday … 6 = Saturday, matching the backend and Postgres.

/** The schedule as stored in chores.recurrence_config (migration 0024). */
export interface RepeatConfig {
    days: number[];
    every?: number;
    start?: string;
}

/** The schedule as the form edits it. No days = a one-time chore. */
export interface RepeatState {
    days: number[];
    everyWeeks: number;
    start: string; // YYYY-MM-DD; only sent when everyWeeks > 1
}

/** The API fields for a schedule (POST/PATCH /chores). */
export interface RepeatBody {
    repeat_days: number[];
    repeat_every_weeks?: number;
    repeat_start?: string;
}

export const MAX_EVERY_WEEKS = 4;
export const DAY_SHORT = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
export const DAY_LONG = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
];
// Monday first, the way the week reads on a fridge calendar.
export const DAY_ORDER = [1, 2, 3, 4, 5, 6, 0];

const WEEKDAYS = [1, 2, 3, 4, 5];
const WEEKEND = [0, 6];

/** Today's date on this device as YYYY-MM-DD (local, not UTC). */
export function localToday(now: Date = new Date()): string {
    const m = String(now.getMonth() + 1).padStart(2, '0');
    const d = String(now.getDate()).padStart(2, '0');
    return `${now.getFullYear()}-${m}-${d}`;
}

export function emptyRepeat(today: string): RepeatState {
    return { days: [], everyWeeks: 1, start: today };
}

/** Form state for an existing chore's schedule (edit panel). */
export function repeatFromConfig(
    config: RepeatConfig | null,
    today: string,
): RepeatState {
    if (!config) return emptyRepeat(today);
    return {
        days: [...config.days],
        everyWeeks: config.every ?? 1,
        start: config.start ?? today,
    };
}

/**
 * API fields for a schedule. The start date is sent only when it decides which
 * weeks are "on" (every 2+ weeks); a weekly repeat starts right away.
 */
export function repeatBody(state: RepeatState): RepeatBody {
    if (state.days.length === 0) return { repeat_days: [] };
    if (state.everyWeeks <= 1) return { repeat_days: [...state.days] };
    return {
        repeat_days: [...state.days],
        repeat_every_weeks: state.everyWeeks,
        repeat_start: state.start,
    };
}

function sameDays(days: readonly number[], set: readonly number[]): boolean {
    return days.length === set.length && set.every((d) => days.includes(d));
}

function dayList(days: readonly number[]): string {
    if (days.length === 7) return 'every day';
    if (sameDays(days, WEEKDAYS)) return 'Mon–Fri';
    if (sameDays(days, WEEKEND)) return 'Sat & Sun';
    return DAY_ORDER.filter((d) => days.includes(d))
        .map((d) => DAY_SHORT[d])
        .join(', ');
}

/**
 * Short schedule label without the emoji, or null for a one-time chore:
 * "Mon–Fri", "every day", "every other Sat", "every 3 weeks on Mon, Thu".
 */
export function describeRepeat(config: RepeatConfig | null): string | null {
    if (!config || config.days.length === 0) return null;
    const every = config.every ?? 1;
    const list = dayList(config.days);
    if (every <= 1) return list;
    const gap = every === 2 ? 'every other week' : `every ${every} weeks`;
    if (list === 'every day') return `every day, ${gap}`;
    return every === 2 ? `every other ${list}` : `${gap} on ${list}`;
}
