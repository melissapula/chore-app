import { describe, expect, it } from 'vitest';
import {
    formatRemindAt,
    kidsWithoutPush,
    reminderBody,
    reminderFormError,
    reminderFormFrom,
    type ReminderForm,
} from './reminders';

const valid: ReminderForm = {
    kidIds: ['kid-1'],
    days: [1, 3, 5],
    time: '07:30',
    message: '',
};

describe('formatRemindAt', () => {
    it.each([
        ['07:30:00', '7:30 AM'],
        ['12:00:00', '12:00 PM'],
        ['21:05:00', '9:05 PM'],
    ])('shows %s as "%s"', (stored, label) => {
        expect(formatRemindAt(stored)).toBe(label);
    });
});

describe('reminderFormError', () => {
    it('asks for a kid when none is picked', () => {
        expect(reminderFormError({ ...valid, kidIds: [] })).toBe(
            'Pick at least one kid.',
        );
    });

    it('asks for a day when none is picked', () => {
        expect(reminderFormError({ ...valid, days: [] })).toBe(
            'Pick at least one day.',
        );
    });

    it.each(['', '04:59', '22:01'])(
        'rejects a time of "%s" outside 5:00 AM to 10:00 PM',
        (time) => {
            expect(reminderFormError({ ...valid, time })).toBe(
                'Pick a time between 5:00 AM and 10:00 PM.',
            );
        },
    );

    it.each(['05:00', '22:00'])('accepts the edge time %s', (time) => {
        expect(reminderFormError({ ...valid, time })).toBeNull();
    });

    it('rejects a message over 120 characters', () => {
        expect(reminderFormError({ ...valid, message: 'a'.repeat(121) })).toBe(
            'Keep the message to 120 characters.',
        );
    });

    it('accepts a 120-character message with spaces around it', () => {
        const message = `  ${'a'.repeat(120)}  `;
        expect(reminderFormError({ ...valid, message })).toBeNull();
    });
});

describe('reminderBody', () => {
    it('saves a blank message as no message', () => {
        expect(reminderBody({ ...valid, message: '   ' })).toEqual({
            days: [1, 3, 5],
            remind_at: '07:30',
            message: null,
        });
    });

    it('saves the message without spaces around it', () => {
        expect(
            reminderBody({ ...valid, message: '  Rooms first!  ' }).message,
        ).toBe('Rooms first!');
    });
});

describe('kidsWithoutPush', () => {
    const status = [
        { kid_id: 'ava', has_push: true },
        { kid_id: 'ben', has_push: false },
        { kid_id: 'cal', has_push: false },
    ];

    it('lists only the chosen kids who have no push subscription', () => {
        expect(kidsWithoutPush(['ava', 'ben'], status)).toEqual(['ben']);
    });

    it('counts a kid missing from the status list as having no push', () => {
        expect(kidsWithoutPush(['dee'], status)).toEqual(['dee']);
    });
});

describe('reminderFormFrom', () => {
    it('fills the edit form from a saved reminder', () => {
        expect(
            reminderFormFrom(
                { days: [0, 6], remind_at: '18:15:00', message: null },
                ['ava', 'ben'],
            ),
        ).toEqual({
            kidIds: ['ava', 'ben'],
            days: [0, 6],
            time: '18:15',
            message: '',
        });
    });
});
