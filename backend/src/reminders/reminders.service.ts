import { Injectable, Logger } from '@nestjs/common';
import { SupabaseService } from '../supabase/supabase.service';
import { PushService } from '../push/push.service';
import { DbResult } from '../db-types';

const REMINDER_TITLE = 'Quest reminder 🔔';
const DEFAULT_MESSAGE = 'You still have quests to finish today.';
const REMINDER_URL = '/dashboard';
/** Chore titles named in the push; the rest are counted. */
const TITLES_SHOWN = 3;

/** One row of claim_due_reminders() (migration 0026). */
interface ClaimedReminder {
    kid_id: string;
    /** Null when the parent left the message blank. */
    message: string | null;
    open_titles: string[];
}

export interface DispatchResult {
    notified: number;
}

/** "2 left: Make bed, Feed cat" or "5 left: A, B, C and 2 more". */
function leftLine(titles: string[]): string {
    const shown = titles.slice(0, TITLES_SHOWN).join(', ');
    const more = titles.length - TITLES_SHOWN;
    const tail = more > 0 ? ` and ${more} more` : '';
    return `${titles.length} left: ${shown}${tail}`;
}

/**
 * Parent-set chore reminders (SPEC, reminders). pg_cron pings
 * POST /reminders/dispatch only when a reminder is due; this claims every due
 * reminder in one atomic UPDATE (so overlapping pings can't double-send) and
 * pushes each kid who still has open chores. Kids with nothing open were
 * already filtered out by the database.
 */
@Injectable()
export class RemindersService {
    private readonly logger = new Logger(RemindersService.name);

    constructor(
        private readonly supabase: SupabaseService,
        private readonly push: PushService,
    ) {}

    async dispatch(): Promise<DispatchResult> {
        const { data, error } = (await this.supabase
            .serviceClient()
            .rpc('claim_due_reminders')) as DbResult<ClaimedReminder[]>;
        if (error) throw new Error(`claim_due_reminders: ${error.message}`);

        const claimed = data ?? [];
        await Promise.all(
            claimed.map((r) =>
                this.push.notifyUsers([r.kid_id], {
                    title: REMINDER_TITLE,
                    body: `${r.message ?? DEFAULT_MESSAGE}\n${leftLine(r.open_titles)}`,
                    url: REMINDER_URL,
                }),
            ),
        );
        if (claimed.length) {
            this.logger.log(`Sent ${claimed.length} chore reminder(s)`);
        }
        return { notified: claimed.length };
    }
}
