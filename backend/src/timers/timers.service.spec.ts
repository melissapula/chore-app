import { HttpException } from '@nestjs/common';
import { TimersService } from './timers.service';
import { PushService } from '../push/push.service';
import { fakeSupabase, FakeReply } from '../testing/fake-supabase';

function timersWith(claimed: FakeReply) {
    const fake = fakeSupabase({ claim_overdue_finish_timers: [claimed] });
    const notifyHouseholdParents = jest.fn().mockResolvedValue(undefined);
    const push = { notifyHouseholdParents } as unknown as PushService;
    return {
        timers: new TimersService(fake.service, push),
        notifyHouseholdParents,
    };
}

describe('TimersService.dispatch', () => {
    it("pushes each claimed timer to its household's parents", async () => {
        const { timers, notifyHouseholdParents } = timersWith({
            data: [
                {
                    instance_id: 'i-1',
                    household_id: 'house-a',
                    title: 'Vacuum',
                },
                { instance_id: 'i-2', household_id: 'house-b', title: 'Sweep' },
            ],
        });

        const result = await timers.dispatch();

        expect(result).toEqual({ notified: 2 });
        expect(notifyHouseholdParents).toHaveBeenCalledTimes(2);
        expect(notifyHouseholdParents).toHaveBeenCalledWith('house-a', {
            title: 'Timer expired ⏰',
            body: 'Vacuum ran out of time — decide what to do.',
            url: '/chores',
        });
        expect(notifyHouseholdParents).toHaveBeenCalledWith('house-b', {
            title: 'Timer expired ⏰',
            body: 'Sweep ran out of time — decide what to do.',
            url: '/chores',
        });
    });

    it('names the chore "A chore" when the title is missing', async () => {
        const { timers, notifyHouseholdParents } = timersWith({
            data: [
                { instance_id: 'i-1', household_id: 'house-a', title: null },
            ],
        });

        await timers.dispatch();

        expect(notifyHouseholdParents).toHaveBeenCalledWith(
            'house-a',
            expect.objectContaining({
                body: 'A chore ran out of time — decide what to do.',
            }),
        );
    });

    it('sends nothing when no timer has expired', async () => {
        const { timers, notifyHouseholdParents } = timersWith({ data: [] });

        const result = await timers.dispatch();

        expect(result).toEqual({ notified: 0 });
        expect(notifyHouseholdParents).not.toHaveBeenCalled();
    });

    it('surfaces a claim failure as a server fault and sends nothing', async () => {
        const { timers, notifyHouseholdParents } = timersWith({
            error: { message: 'connection terminated' },
        });

        const err: unknown = await timers.dispatch().then(
            () => undefined,
            (e: unknown) => e,
        );

        expect(err).toBeInstanceOf(Error);
        expect(err).not.toBeInstanceOf(HttpException);
        expect(notifyHouseholdParents).not.toHaveBeenCalled();
    });
});
