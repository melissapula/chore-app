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

const DISPATCH_SECRET = `e2e-reminder-secret-${uniqueTag()}`;
const KID_PIN = '123456';
const LOCAL_NOON = 12;
const HOUR_MS = 60 * 60 * 1000;

interface IdRow {
    id: string;
}

/**
 * The household's "now" has to sit inside the 05:00-22:00 reminder range
 * whatever the wall clock says, so pick a fixed-offset zone where it is about
 * noon. Etc/GMT signs are inverted: Etc/GMT-5 is UTC+5.
 */
function zoneNearNoon(now: Date) {
    const offset = LOCAL_NOON - now.getUTCHours();
    const zone =
        offset === 0
            ? 'Etc/GMT'
            : `Etc/GMT${offset > 0 ? '-' : '+'}${Math.abs(offset)}`;
    const local = new Date(now.getTime() + offset * HOUR_MS);
    return { zone, local };
}

function hhmm(d: Date): string {
    const pad = (n: number) => String(n).padStart(2, '0');
    return `${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

describe('reminder dispatch (e2e)', () => {
    let app: INestApplication<App> | undefined;
    let parent: TestParent | undefined;
    const kidIds: string[] = [];
    let busyKidId = '';
    let freeKidId = '';
    let reminderId = '';
    let localDate = '';
    let notifyUsers:
        | jest.SpyInstance<
              Promise<void>,
              Parameters<PushService['notifyUsers']>
          >
        | undefined;

    beforeAll(async () => {
        process.env.REMINDER_DISPATCH_SECRET = DISPATCH_SECRET;
        app = await bootApp();
        notifyUsers = jest
            .spyOn(app.get(PushService), 'notifyUsers')
            .mockResolvedValue(undefined);

        const tag = uniqueTag();
        parent = await createParent(`remind-${tag}`);
        busyKidId = await addKid(`busy_${tag}`);
        freeKidId = await addKid(`free_${tag}`);

        const { zone, local } = zoneNearNoon(new Date());
        localDate = local.toISOString().slice(0, 10);
        const admin = adminClient();
        const { error: tzErr } = await admin
            .from('households')
            .update({ timezone: zone })
            .eq('id', parent.householdId);
        if (tzErr) throw new Error(`timezone update: ${tzErr.message}`);

        // The busy kid has an ASSIGNED required chore; the free kid has none.
        const chore = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Make bed',
                chore_type: 'required',
                assigned_kid_id: busyKidId,
                due_type: 'end_of_day',
            })
            .expect(201);
        await http()
            .post(`/chores/${(chore.body as IdRow).id}/instances`)
            .set('Authorization', asParent())
            .expect(201);

        // Due a minute ago, today, for both kids.
        const remindAt = hhmm(new Date(local.getTime() - 60 * 1000));
        const { data: reminder, error: remErr } = (await admin
            .from('reminders')
            .insert({
                household_id: parent.householdId,
                created_by: parent.userId,
                days: [local.getUTCDay()],
                remind_at: remindAt,
                message: 'Rooms before screens!',
            })
            .select('id')
            .single()) as DbResult<IdRow>;
        if (remErr || !reminder) {
            throw new Error(`reminder insert: ${remErr?.message}`);
        }
        reminderId = reminder.id;
        const { error: kidsErr } = await admin.from('reminder_kids').insert([
            { reminder_id: reminderId, kid_id: busyKidId },
            { reminder_id: reminderId, kid_id: freeKidId },
        ]);
        if (kidsErr) throw new Error(`reminder_kids: ${kidsErr.message}`);
    });

    afterAll(async () => {
        delete process.env.REMINDER_DISPATCH_SECRET;
        if (parent)
            await cleanup([parent.householdId], [parent.userId, ...kidIds]);
        await app?.close();
    });

    function http() {
        if (!app) throw new Error('app did not boot');
        return request(app.getHttpServer());
    }

    function asParent() {
        if (!parent) throw new Error('parent was not created');
        return `Bearer ${parent.token}`;
    }

    async function addKid(username: string): Promise<string> {
        const res = await http()
            .post('/kids')
            .set('Authorization', asParent())
            .send({ display_name: username, username, pin: KID_PIN })
            .expect(201);
        const id = (res.body as IdRow).id;
        kidIds.push(id);
        return id;
    }

    /** notifyUsers calls aimed at this spec's kids (other data may be due too). */
    function callsFor(kidId: string) {
        if (!notifyUsers) throw new Error('push spy missing');
        return notifyUsers.mock.calls.filter(([ids]) => ids.includes(kidId));
    }

    async function lastRunOn(): Promise<string | null> {
        const { data, error } = (await adminClient()
            .from('reminders')
            .select('last_run_on')
            .eq('id', reminderId)
            .single()) as DbResult<{ last_run_on: string | null }>;
        if (error || !data) {
            throw new Error(`reminder read: ${error?.message}`);
        }
        return data.last_run_on;
    }

    it('rejects a wrong secret with 401 and claims nothing', async () => {
        await http()
            .post('/reminders/dispatch')
            .set('x-reminder-secret', 'wrong')
            .expect(401);

        expect(await lastRunOn()).toBeNull();
        expect(callsFor(busyKidId)).toHaveLength(0);
    });

    it('pushes the kid with open chores, skips the kid with none, and stamps the day', async () => {
        await http()
            .post('/reminders/dispatch')
            .set('x-reminder-secret', DISPATCH_SECRET)
            .expect(200);

        expect(callsFor(busyKidId)).toEqual([
            [
                [busyKidId],
                {
                    title: 'Quest reminder 🔔',
                    body: 'Rooms before screens!\n1 left: Make bed',
                    url: '/dashboard',
                },
            ],
        ]);
        expect(callsFor(freeKidId)).toHaveLength(0);
        expect(await lastRunOn()).toBe(localDate);
    });

    it('does not push again for the same reminder the same day', async () => {
        await http()
            .post('/reminders/dispatch')
            .set('x-reminder-secret', DISPATCH_SECRET)
            .expect(200);

        expect(callsFor(busyKidId)).toHaveLength(1);
    });
});
