import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import type { App } from 'supertest/types';
import { DbResult } from '../src/db-types';
import {
    adminClient,
    bootApp,
    cleanup,
    createParent,
    TestParent,
    uniqueTag,
} from './e2e-harness';

const KID_PIN = '123456';

interface IdRow {
    id: string;
}

describe('removing a kid (e2e)', () => {
    let app: INestApplication<App> | undefined;
    let parent: TestParent | undefined;
    const kidIds: string[] = [];

    beforeAll(async () => {
        app = await bootApp();
        parent = await createParent(`kids-${uniqueTag()}`);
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

    it('removes a kid who has an assigned required chore, and the chore with them', async () => {
        const username = `kid_${uniqueTag()}`;
        const kid = await http()
            .post('/kids')
            .set('Authorization', asParent())
            .send({ display_name: username, username, pin: KID_PIN })
            .expect(201);
        const kidId = (kid.body as IdRow).id;
        kidIds.push(kidId);

        const chore = await http()
            .post('/chores')
            .set('Authorization', asParent())
            .send({
                title: 'Make bed',
                chore_type: 'required',
                assigned_kid_id: kidId,
                due_type: 'end_of_day',
            })
            .expect(201);
        const choreId = (chore.body as IdRow).id;
        await http()
            .post(`/chores/${choreId}/instances`)
            .set('Authorization', asParent())
            .expect(201);

        await http()
            .delete(`/kids/${kidId}`)
            .set('Authorization', asParent())
            .expect(200);
        kidIds.splice(kidIds.indexOf(kidId), 1);

        const admin = adminClient();
        const { data: chores, error: choreErr } = (await admin
            .from('chores')
            .select('id')
            .eq('id', choreId)) as DbResult<IdRow[]>;
        if (choreErr) throw new Error(`chore read: ${choreErr.message}`);
        expect(chores).toEqual([]);

        const { data: instances, error: instErr } = (await admin
            .from('chore_instances')
            .select('id')
            .eq('chore_id', choreId)) as DbResult<IdRow[]>;
        if (instErr) throw new Error(`instance read: ${instErr.message}`);
        expect(instances).toEqual([]);
    });
});
