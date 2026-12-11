import { Injectable, Logger } from '@nestjs/common';
import { SupabaseService } from '../supabase/supabase.service';
import { PushService } from '../push/push.service';
import { DbResult } from '../db-types';

const TIMER_EXPIRED_TITLE = 'Timer expired ⏰';
const TIMER_EXPIRED_URL = '/chores';
const UNNAMED_CHORE = 'A chore';

/** One row of claim_overdue_finish_timers() (migration 0030). */
interface ClaimedTimer {
    instance_id: string;
    household_id: string;
    title: string | null;
}

export interface DispatchResult {
    notified: number;
}

/**
 * Finish-timer notifications (SPEC §4).
 *
 * Timers are STORED DEADLINES. The per-minute sweep that compares them to
 * now() runs inside the database, in pg_cron (migration 0030), so it keeps
 * running while this backend sleeps. The one step the database can't do is
 * the web push, which must be signed with the VAPID key only the backend
 * holds: when a finish-timer runs out, pg_cron pings POST /timers/dispatch and
 * this claims the expired timers in one atomic UPDATE (so overlapping pings
 * can't double-send) and tells each household's parents. No state change:
 * the parent decides what to do.
 */
@Injectable()
export class TimersService {
    private readonly logger = new Logger(TimersService.name);

    constructor(
        private readonly supabase: SupabaseService,
        private readonly push: PushService,
    ) {}

    async dispatch(): Promise<DispatchResult> {
        const { data, error } = (await this.supabase
            .serviceClient()
            .rpc('claim_overdue_finish_timers')) as DbResult<ClaimedTimer[]>;
        if (error)
            throw new Error(`claim_overdue_finish_timers: ${error.message}`);

        const claimed = data ?? [];
        await Promise.all(
            claimed.map((t) =>
                this.push.notifyHouseholdParents(t.household_id, {
                    title: TIMER_EXPIRED_TITLE,
                    body: `${t.title ?? UNNAMED_CHORE} ran out of time — decide what to do.`,
                    url: TIMER_EXPIRED_URL,
                }),
            ),
        );
        if (claimed.length) {
            this.logger.log(
                `${claimed.length} finish-timer(s) expired — notified parents`,
            );
        }
        return { notified: claimed.length };
    }
}
