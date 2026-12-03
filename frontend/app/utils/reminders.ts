// Parent-set chore reminders (migration 0026): the form a parent fills in on
// /reminders, the row it writes, and the labels on the list. Days are 0 = Sunday
// … 6 = Saturday, as in recurrence.ts.

// The migration's reminders_remind_at check: the 30-minute send window never
// crosses local midnight. "HH:MM" strings compare correctly as text.
export const EARLIEST_REMIND_AT = '05:00';
export const LATEST_REMIND_AT = '22:00';
// The migration's reminders_message check.
export const MAX_REMINDER_MESSAGE = 120;

/** Stored "HH:MM:SS" (or the time input's "HH:MM") → "7:30 AM". */
export function formatRemindAt(time: string): string {
    const [h = 0, m = 0] = time.split(':').map(Number);
    const suffix = h < 12 ? 'AM' : 'PM';
    const hour12 = h % 12 === 0 ? 12 : h % 12;
    return `${hour12}:${String(m).padStart(2, '0')} ${suffix}`;
}

/** What the /reminders form edits. time is the time input's "HH:MM". */
export interface ReminderForm {
    kidIds: string[];
    days: number[];
    time: string;
    message: string;
}

/** The first thing wrong with the form, or null when it can be saved. */
export function reminderFormError(form: ReminderForm): string | null {
    if (form.kidIds.length === 0) return 'Pick at least one kid.';
    if (form.days.length === 0) return 'Pick at least one day.';
    const time = form.time.slice(0, 5);
    if (
        time.length < 5 ||
        time < EARLIEST_REMIND_AT ||
        time > LATEST_REMIND_AT
    ) {
        return `Pick a time between ${formatRemindAt(EARLIEST_REMIND_AT)} and ${formatRemindAt(LATEST_REMIND_AT)}.`;
    }
    if (form.message.trim().length > MAX_REMINDER_MESSAGE) {
        return `Keep the message to ${MAX_REMINDER_MESSAGE} characters.`;
    }
    return null;
}

/** The reminders columns the form sets (household_id and created_by aside). */
export interface ReminderBody {
    days: number[];
    remind_at: string;
    message: string | null;
}

/** The row to insert or update. A blank message is stored as null. */
export function reminderBody(form: ReminderForm): ReminderBody {
    const message = form.message.trim();
    return {
        days: [...form.days],
        remind_at: form.time,
        message: message || null,
    };
}

/** One row of the kid_push_status() RPC. */
export interface KidPushStatus {
    kid_id: string;
    has_push: boolean;
}

/**
 * The chosen kids who have no push subscription on any device, for the "won't
 * get this" warning. A kid the status list doesn't mention counts as no push:
 * warning by mistake is cheaper than a reminder that silently never arrives.
 */
export function kidsWithoutPush(
    kidIds: readonly string[],
    status: readonly KidPushStatus[],
): string[] {
    const withPush = new Set(
        status.filter((s) => s.has_push).map((s) => s.kid_id),
    );
    return kidIds.filter((id) => !withPush.has(id));
}

/** The edit form for a saved reminder and the kids it is for. */
export function reminderFormFrom(
    row: ReminderBody,
    kidIds: readonly string[],
): ReminderForm {
    return {
        kidIds: [...kidIds],
        days: [...row.days],
        time: row.remind_at.slice(0, 5),
        message: row.message ?? '',
    };
}
