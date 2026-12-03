import { HttpException } from '@nestjs/common';
import { RemindersService } from './reminders.service';
import { PushService } from '../push/push.service';
import { fakeSupabase, FakeReply } from '../testing/fake-supabase';

function remindersWith(claimed: FakeReply) {
    const fake = fakeSupabase({ claim_due_reminders: [claimed] });
    const notifyUsers = jest.fn().mockResolvedValue(undefined);
    const push = { notifyUsers } as unknown as PushService;
    return { reminders: new RemindersService(fake.service, push), notifyUsers };
}

describe('RemindersService.dispatch', () => {
    it('sends one push per claimed kid, listing what is left', async () => {
        const { reminders, notifyUsers } = remindersWith({
            data: [
                {
                    kid_id: 'kid-a',
                    message: 'Rooms before screens!',
                    open_titles: ['Make bed', 'Feed cat'],
                },
                { kid_id: 'kid-b', message: null, open_titles: ['Dishes'] },
            ],
        });

        const result = await reminders.dispatch();

        expect(result).toEqual({ notified: 2 });
        expect(notifyUsers).toHaveBeenCalledTimes(2);
        expect(notifyUsers).toHaveBeenCalledWith(['kid-a'], {
            title: 'Quest reminder 🔔',
            body: 'Rooms before screens!\n2 left: Make bed, Feed cat',
            url: '/dashboard',
        });
    });

    it('uses a default line when the reminder has no message', async () => {
        const { reminders, notifyUsers } = remindersWith({
            data: [{ kid_id: 'kid-b', message: null, open_titles: ['Dishes'] }],
        });

        await reminders.dispatch();

        expect(notifyUsers).toHaveBeenCalledWith(['kid-b'], {
            title: 'Quest reminder 🔔',
            body: 'You still have quests to finish today.\n1 left: Dishes',
            url: '/dashboard',
        });
    });

    it('names the first three chores and counts the rest', async () => {
        const { reminders, notifyUsers } = remindersWith({
            data: [
                {
                    kid_id: 'kid-a',
                    message: 'Go go go',
                    open_titles: ['A', 'B', 'C', 'D', 'E'],
                },
            ],
        });

        await reminders.dispatch();

        expect(notifyUsers).toHaveBeenCalledWith(
            ['kid-a'],
            expect.objectContaining({
                body: 'Go go go\n5 left: A, B, C and 2 more',
            }),
        );
    });

    it('sends nothing when no reminder is due', async () => {
        const { reminders, notifyUsers } = remindersWith({ data: [] });

        const result = await reminders.dispatch();

        expect(result).toEqual({ notified: 0 });
        expect(notifyUsers).not.toHaveBeenCalled();
    });

    it('surfaces a claim failure as a server fault and sends nothing', async () => {
        const { reminders, notifyUsers } = remindersWith({
            error: { message: 'connection terminated' },
        });

        const err: unknown = await reminders.dispatch().then(
            () => undefined,
            (e: unknown) => e,
        );

        expect(err).toBeInstanceOf(Error);
        expect(err).not.toBeInstanceOf(HttpException);
        expect(notifyUsers).not.toHaveBeenCalled();
    });
});
