import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types';
import { DbResult } from '../src/db-types';
import { PushService } from '../src/push/push.service';
import {
    adminClient,
    bootApp,
    cleanup,
    createParent,
    TestParent,
    uniqueTag,
} from './e2e-harness';

const DISPATCH_SECRET = `e2e-timer-secret-${uniqueTag()}`;
const FIVE_MINUTES_MS = 5 * 60 * 1000;

interface IdRow {
    id: string;
}

describe('timer dispatch (e2e)', () => {
    let app: INestApplication<App> | undefined;
    let parent: TestParent | undefined;
    let instanceId = '';
    let notifyHouseholdParents:
        | jest.SpyInstance<
              Promise<void>,
              Parameters<PushService['notifyHouseholdParents']>
          >
        | undefined;

    beforeAll(async () => {
        process.env.REMINDER_DISPATCH_SECRET = DISPATCH_SECRET;
        app = await bootApp();
        notifyHouseholdParents = jest
            .spyOn(app.get(PushService), 'notifyHouseholdParents')
            .mockResolvedValue(undefined);

        parent = await createParent(`timer-${uniqueTag()}`);
        const admin = adminClient();

        const { data: chore, error: choreErr } = (await admin
            .from('chores')
            .insert({
                household_id: parent.householdId,
                title: 'Vacuum',
                chore_type: 'paid',
                value_cents: 100,
            })
            .select('id')
            .single()) as DbResult<IdRow>;
        if (choreErr || !chore) {
            throw new Error(`chore insert: ${choreErr?.message}`);
        }

        // A started chore whose finish-timer ran out five minutes ago.
        const now = Date.now();
        const { data: inst, error: instErr } = (await admin
            .from('chore_instances')
            .insert({
                household_id: parent.householdId,
                chore_id: chore.id,
                state: 'IN_PROGRESS',
                value_cents_snapshot: 100,
                started_at: new Date(now - 2 * FIVE_MINUTES_MS).toISOString(),
                finish_deadline: new Date(now - FIVE_MINUTES_MS).toISOString(),
            })
            .select('id')
            .single()) as DbResult<IdRow>;
        if (instErr || !inst) {
            throw new Error(`instance insert: ${instErr?.message}`);
        }
        instanceId = inst.id;
    });

    afterAll(async () => {
        delete process.env.REMINDER_DISPATCH_SECRET;
        if (parent) await cleanup([parent.householdId], [parent.userId]);
        await app?.close();
    });

    function http() {
        if (!app) throw new Error('app did not boot');
        return request(app.getHttpServer());
    }

    /** Pushes aimed at this spec's household (other data may be due too). */
    function callsForHousehold() {
        if (!notifyHouseholdParents) throw new Error('push spy missing');
        if (!parent) throw new Error('parent was not created');
        const householdId = parent.householdId;
        return notifyHouseholdParents.mock.calls.filter(
            ([id]) => id === householdId,
        );
    }

    async function finishNotifiedAt(): Promise<string | null> {
        const { data, error } = (await adminClient()
            .from('chore_instances')
            .select('finish_notified_at')
            .eq('id', instanceId)
            .single()) as DbResult<{ finish_notified_at: string | null }>;
        if (error || !data) {
            throw new Error(`instance read: ${error?.message}`);
        }
        return data.finish_notified_at;
    }

    it('rejects a wrong secret with 401 and claims nothing', async () => {
        await http()
            .post('/timers/dispatch')
            .set('x-reminder-secret', 'wrong')
            .expect(401);

        expect(await finishNotifiedAt()).toBeNull();
        expect(callsForHousehold()).toHaveLength(0);
    });

    it("pushes the household's parents and stamps the timer", async () => {
        await http()
            .post('/timers/dispatch')
            .set('x-reminder-secret', DISPATCH_SECRET)
            .expect(200);

        expect(callsForHousehold()).toEqual([
            [
                parent?.householdId,
                {
                    title: 'Timer expired ⏰',
                    body: 'Vacuum ran out of time — decide what to do.',
                    url: '/chores',
                },
            ],
        ]);
        expect(await finishNotifiedAt()).not.toBeNull();
    });

    it('does not push again for the same timer', async () => {
        await http()
            .post('/timers/dispatch')
            .set('x-reminder-secret', DISPATCH_SECRET)
            .expect(200);

        expect(callsForHousehold()).toHaveLength(1);
    });
});
