import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types';
import {
    adminClient,
    bootApp,
    cleanup,
    createParent,
    TestParent,
    uniqueTag,
} from './e2e-harness';

interface IdRow {
    id: string;
}

describe('backend smoke (e2e)', () => {
    let app: INestApplication<App> | undefined;
    let parent: TestParent | undefined;
    const kidIds: string[] = [];

    beforeAll(async () => {
        app = await bootApp();
        parent = await createParent(`smoke-${uniqueTag()}`);
    });

    afterAll(async () => {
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

    it('rejects a request with no bearer token', async () => {
        await http().get('/chore-instances').expect(401);
    });

    it('rejects an invalid token', async () => {
        await http()
            .get('/chore-instances')
            .set('Authorization', 'Bearer nope')
            .expect(401);
    });

    it('lets a parent create a paid chore, spawn it, and see it OPEN in the pool', async () => {
        const chore = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Feed the cat',
                chore_type: 'paid',
                value_cents: 150,
            })
            .expect(201);
        const spawned = await http()
            .post(`/chores/${(chore.body as IdRow).id}/instances`)
            .set('Authorization', asParent())
            .expect(201);
        const instanceId = (spawned.body as IdRow).id;

        const pool = await http()
            .get('/chore-instances')
            .set('Authorization', asParent())
            .expect(200);

        const listed = (pool.body as { id: string; state: string }[]).find(
            (row) => row.id === instanceId,
        );
        expect(listed?.state).toBe('OPEN');
    });

    it('makes a hand-spawned required chore due at the end of the household day', async () => {
        if (!parent) throw new Error('parent was not created');
        // UTC+14: its date differs from the UTC date for most of the day, so a
        // due date taken from the server's clock would land on the wrong day.
        const zone = 'Pacific/Kiritimati';
        const { error: tzErr } = await adminClient()
            .from('households')
            .update({ timezone: zone })
            .eq('id', parent.householdId);
        if (tzErr) throw new Error(`timezone update: ${tzErr.message}`);

        const username = `due_${uniqueTag()}`;
        const kid = await http()
            .post('/kids')
            .set('Authorization', asParent())
            .send({ display_name: username, username, pin: '123456' })
            .expect(201);
        kidIds.push((kid.body as IdRow).id);

        const chore = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Make bed',
                chore_type: 'required',
                assigned_kid_id: (kid.body as IdRow).id,
                due_type: 'end_of_day',
            })
            .expect(201);
        const spawned = await http()
            .post(`/chores/${(chore.body as IdRow).id}/instances`)
            .set('Authorization', asParent())
            .expect(201);

        // sv-SE formats as "YYYY-MM-DD HH:mm:ss".
        const inZone = (d: Date) =>
            d.toLocaleString('sv-SE', { timeZone: zone, hour12: false });
        const today = inZone(new Date()).slice(0, 10);
        const due = new Date((spawned.body as { due_date: string }).due_date);
        expect(inZone(due)).toBe(`${today} 23:59:59`);
    });

    it('puts the pay week on the household calendar, not the server clock', async () => {
        if (!parent) throw new Error('parent was not created');
        // UTC+14 again: for most of the day its date is a day ahead of UTC, so
        // on Sunday (UTC) it is already next Monday there.
        const zone = 'Pacific/Kiritimati';
        const { error: tzErr } = await adminClient()
            .from('households')
            .update({ timezone: zone })
            .eq('id', parent.householdId);
        if (tzErr) throw new Error(`timezone update: ${tzErr.message}`);

        const username = `gate_${uniqueTag()}`;
        const kid = await http()
            .post('/kids')
            .set('Authorization', asParent())
            .send({ display_name: username, username, pin: '123456' })
            .expect(201);
        kidIds.push((kid.body as IdRow).id);

        const res = await http()
            .get('/weekly-gates')
            .set('Authorization', asParent())
            .expect(200);

        const today = new Date().toLocaleDateString('sv-SE', {
            timeZone: zone,
        });
        const local = new Date(`${today}T00:00:00Z`);
        local.setUTCDate(local.getUTCDate() - ((local.getUTCDay() + 6) % 7));
        const monday = local.toISOString().slice(0, 10);
        const gates = res.body as { week_start: string }[];
        expect(gates.length).toBeGreaterThan(0);
        expect(gates.every((g) => g.week_start === monday)).toBe(true);

        // Earnings at 00:30 on two Kiritimati Mondays, which are still Sunday
        // in UTC. The first opens the week of Nov 2; the second opens the next
        // week. A UTC week would count the second and miss the first.
        const kidId = (kid.body as IdRow).id;
        const { error: ledErr } = await adminClient()
            .from('ledger_entries')
            .insert([
                {
                    household_id: parent.householdId,
                    kid_id: kidId,
                    delta_cents: 100,
                    reason: 'chore_approved',
                    created_at: '2026-11-01T10:30:00Z',
                },
                {
                    household_id: parent.householdId,
                    kid_id: kidId,
                    delta_cents: 7,
                    reason: 'chore_approved',
                    created_at: '2026-11-08T10:30:00Z',
                },
            ]);
        if (ledErr) throw new Error(`ledger insert: ${ledErr.message}`);

        const past = await http()
            .get('/weekly-gates?week=2026-11-04')
            .set('Authorization', asParent())
            .expect(200);
        const mine = (
            past.body as {
                kid_id: string;
                week_start: string;
                earned_cents: number;
            }[]
        ).find((g) => g.kid_id === kidId);
        expect(mine?.week_start).toBe('2026-11-02');
        expect(mine?.earned_cents).toBe(100);
    });

    it('rejects a malformed week', async () => {
        await http()
            .get('/weekly-gates?week=next-tuesday')
            .set('Authorization', asParent())
            .expect(400);
    });

    it('strips unknown fields from a create payload', async () => {
        // Without the global ValidationPipe's whitelist, PostgREST would reject
        // the unknown column and this would be a 400.
        const res = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({ title: 'Water plants', chore_type: 'paid', is_admin: true })
            .expect(201);

        expect(res.body).not.toHaveProperty('is_admin');
    });

    it('stores repeat days on create and clears them on edit', async () => {
        const created = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({ title: 'Dishes', chore_type: 'paid', repeat_days: [5, 1] })
            .expect(201);
        expect(created.body).toMatchObject({
            recurrence: 'weekly',
            recurrence_config: { days: [1, 5] },
        });

        const edited = await http()
            .patch(`/chores/${(created.body as IdRow).id}`)
            .set('Authorization', asParent())
            .send({ repeat_days: [] })
            .expect(200);
        expect(edited.body).toMatchObject({
            recurrence: 'once',
            recurrence_config: null,
        });
    });

    it('rejects an out-of-range repeat day', async () => {
        await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({ title: 'Dishes', chore_type: 'paid', repeat_days: [7] })
            .expect(400);
    });

    it('stores an every-other-week schedule with its start date', async () => {
        const res = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Change sheets',
                chore_type: 'paid',
                repeat_days: [6],
                repeat_every_weeks: 2,
                repeat_start: '2026-12-05',
            })
            .expect(201);
        expect(res.body).toMatchObject({
            recurrence: 'weekly',
            recurrence_config: { days: [6], every: 2, start: '2026-12-05' },
        });
    });

    it('refuses every other week without a start date', async () => {
        await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Change sheets',
                chore_type: 'paid',
                repeat_days: [6],
                repeat_every_weeks: 2,
            })
            .expect(400);
    });

    it('refuses an edit that changes the interval without the days', async () => {
        const created = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({ title: 'Dishes', chore_type: 'paid', repeat_days: [1] })
            .expect(201);
        await http()
            .patch(`/chores/${(created.body as IdRow).id}`)
            .set('Authorization', asParent())
            .send({ repeat_every_weeks: 2, repeat_start: '2026-12-07' })
            .expect(400);
    });
});
