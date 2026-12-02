import { describe, expect, it } from 'vitest';
import {
    describeRepeat,
    emptyRepeat,
    localToday,
    repeatBody,
    repeatFromConfig,
} from './recurrence';

describe('describeRepeat', () => {
    it('returns null for a one-time chore', () => {
        expect(describeRepeat(null)).toBeNull();
        expect(describeRepeat({ days: [] })).toBeNull();
    });

    it.each([
        [{ days: [0, 1, 2, 3, 4, 5, 6] }, 'every day'],
        [{ days: [5, 4, 3, 2, 1] }, 'Mon–Fri'],
        [{ days: [6, 0] }, 'Sat & Sun'],
        [{ days: [0, 3, 1] }, 'Mon, Wed, Sun'],
        [{ days: [6], every: 2, start: '2026-12-05' }, 'every other Sat'],
        [
            { days: [1, 4], every: 3, start: '2026-12-07' },
            'every 3 weeks on Mon, Thu',
        ],
        [
            { days: [0, 1, 2, 3, 4, 5, 6], every: 2, start: '2026-12-07' },
            'every day, every other week',
        ],
        [{ days: [2], every: 1, start: '2026-12-08' }, 'Tue'],
    ])('describes %j as "%s"', (config, label) => {
        expect(describeRepeat(config)).toBe(label);
    });
});

describe('repeatBody', () => {
    it('sends only an empty day list for a one-time chore', () => {
        expect(
            repeatBody({ days: [], everyWeeks: 2, start: '2026-12-05' }),
        ).toEqual({ repeat_days: [] });
    });

    it('leaves the start date out of a weekly repeat', () => {
        expect(
            repeatBody({ days: [1, 5], everyWeeks: 1, start: '2026-12-05' }),
        ).toEqual({ repeat_days: [1, 5] });
    });

    it('sends the interval and start date for every few weeks', () => {
        expect(
            repeatBody({ days: [6], everyWeeks: 2, start: '2026-12-05' }),
        ).toEqual({
            repeat_days: [6],
            repeat_every_weeks: 2,
            repeat_start: '2026-12-05',
        });
    });
});

describe('repeatFromConfig', () => {
    it('starts a one-time chore with no days and today as the start', () => {
        expect(repeatFromConfig(null, '2026-12-02')).toEqual(
            emptyRepeat('2026-12-02'),
        );
    });

    it('fills the form from a stored schedule', () => {
        expect(
            repeatFromConfig(
                { days: [6], every: 2, start: '2026-12-05' },
                '2026-12-02',
            ),
        ).toEqual({ days: [6], everyWeeks: 2, start: '2026-12-05' });
    });
});

describe('localToday', () => {
    it('formats the local date, zero-padded', () => {
        expect(localToday(new Date(2026, 0, 5, 23, 30))).toBe('2026-01-05');
    });
});
