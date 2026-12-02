import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { BadRequestException } from '@nestjs/common';
import { recurrenceColumns } from './recurrence';
import { CreateChoreDto } from './dto/create-chore.dto';
import { UpdateChoreDto } from './dto/update-chore.dto';

describe('recurrenceColumns', () => {
    it('maps no days to a one-time chore', () => {
        expect(recurrenceColumns({ days: [] })).toEqual({
            recurrence: 'once',
            recurrence_config: null,
        });
    });

    it('ignores the interval and start date when there are no days', () => {
        expect(
            recurrenceColumns({ days: [], everyWeeks: 2, start: '2026-12-05' }),
        ).toEqual({ recurrence: 'once', recurrence_config: null });
    });

    it('maps days to a sorted weekly config', () => {
        expect(recurrenceColumns({ days: [5, 1, 3] })).toEqual({
            recurrence: 'weekly',
            recurrence_config: { days: [1, 3, 5] },
        });
    });

    it('leaves every out for a weekly repeat', () => {
        expect(
            recurrenceColumns({
                days: [1],
                everyWeeks: 1,
                start: '2026-12-07',
            }),
        ).toEqual({
            recurrence: 'weekly',
            recurrence_config: { days: [1], start: '2026-12-07' },
        });
    });

    it('stores every and start for an every-other-week repeat', () => {
        expect(
            recurrenceColumns({
                days: [6],
                everyWeeks: 2,
                start: '2026-12-05',
            }),
        ).toEqual({
            recurrence: 'weekly',
            recurrence_config: { days: [6], every: 2, start: '2026-12-05' },
        });
    });

    it('rejects an every-few-weeks repeat with no start date', () => {
        expect(() => recurrenceColumns({ days: [6], everyWeeks: 2 })).toThrow(
            BadRequestException,
        );
    });

    it('does not reorder the caller array', () => {
        const days = [5, 1];
        recurrenceColumns({ days });
        expect(days).toEqual([5, 1]);
    });
});

describe('repeat_days validation', () => {
    async function errorsFor<T extends object>(
        dto: new () => T,
        body: unknown,
    ): Promise<string[]> {
        const errors = await validate(plainToInstance(dto, body), {
            whitelist: true,
        });
        return errors.map((e) => e.property);
    }

    const paid = { title: 'Dishes', chore_type: 'paid' };

    it.each([[[]], [[0, 6]], [[0, 1, 2, 3, 4, 5, 6]]])(
        'accepts %j',
        async (days) => {
            expect(
                await errorsFor(CreateChoreDto, { ...paid, repeat_days: days }),
            ).toEqual([]);
            expect(
                await errorsFor(UpdateChoreDto, { repeat_days: days }),
            ).toEqual([]);
        },
    );

    it.each([
        ['an out-of-range day', [7]],
        ['a negative day', [-1]],
        ['a fractional day', [1.5]],
        ['a string day', ['1']],
        ['a repeated day', [1, 1]],
        ['not an array', 3],
    ])('rejects %s', async (_label, days) => {
        expect(
            await errorsFor(CreateChoreDto, { ...paid, repeat_days: days }),
        ).toEqual(['repeat_days']);
        expect(await errorsFor(UpdateChoreDto, { repeat_days: days })).toEqual([
            'repeat_days',
        ]);
    });

    it.each([[1], [4]])('accepts every %d weeks', async (n) => {
        expect(
            await errorsFor(CreateChoreDto, { ...paid, repeat_every_weeks: n }),
        ).toEqual([]);
    });

    it.each([[0], [5], [1.5]])('rejects every %d weeks', async (n) => {
        expect(
            await errorsFor(CreateChoreDto, { ...paid, repeat_every_weeks: n }),
        ).toEqual(['repeat_every_weeks']);
    });

    it.each([['2026-12-05']])('accepts start %s', async (d) => {
        expect(await errorsFor(UpdateChoreDto, { repeat_start: d })).toEqual(
            [],
        );
    });

    it.each([['2026-02-31'], ['12/05/2026'], ['soon']])(
        'rejects start %s',
        async (d) => {
            expect(
                await errorsFor(UpdateChoreDto, { repeat_start: d }),
            ).toEqual(['repeat_start']);
        },
    );
});
