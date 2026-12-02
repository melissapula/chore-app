import {
    ArrayMaxSize,
    ArrayUnique,
    IsArray,
    IsInt,
    IsISO8601,
    Max,
    Min,
} from 'class-validator';
import { applyDecorators, BadRequestException } from '@nestjs/common';

/** Longest gap between "on" weeks (SPEC §3): every 1-4 weeks. */
export const MAX_EVERY_WEEKS = 4;

/**
 * Days of the week a chore repeats on (SPEC §3): 0 = Sunday … 6 = Saturday,
 * matching Postgres extract(dow). An empty list means a one-time chore.
 */
export function IsRepeatDays(): PropertyDecorator {
    return applyDecorators(
        IsArray(),
        ArrayMaxSize(7),
        ArrayUnique(),
        IsInt({ each: true }),
        Min(0, { each: true }),
        Max(6, { each: true }),
    );
}

/** How many weeks apart the "on" weeks are: 1 = every week. */
export function IsEveryWeeks(): PropertyDecorator {
    return applyDecorators(IsInt(), Min(1), Max(MAX_EVERY_WEEKS));
}

/** The date the schedule counts from, as YYYY-MM-DD. */
export function IsRepeatStart(): PropertyDecorator {
    return applyDecorators(IsISO8601({ strict: true, strictSeparator: true }));
}

export interface RepeatConfig {
    days: number[];
    every?: number;
    start?: string;
}

export interface RecurrenceColumns {
    recurrence: 'once' | 'weekly';
    recurrence_config: RepeatConfig | null;
}

export interface RepeatInput {
    days: readonly number[];
    everyWeeks?: number;
    start?: string;
}

/**
 * The DB columns for a repeat schedule (migration 0024's check). No days means
 * a one-time chore, whatever else was sent. `every` is stored only above 1, and
 * a start date is required then, since it decides which weeks are "on".
 */
export function recurrenceColumns(input: RepeatInput): RecurrenceColumns {
    const { days, everyWeeks = 1, start } = input;
    if (days.length === 0) {
        return { recurrence: 'once', recurrence_config: null };
    }
    if (everyWeeks > 1 && !start) {
        throw new BadRequestException(
            'A chore that repeats every few weeks needs a start date',
        );
    }
    return {
        recurrence: 'weekly',
        recurrence_config: {
            days: [...days].sort((a, b) => a - b),
            ...(everyWeeks > 1 ? { every: everyWeeks } : {}),
            ...(start ? { start: start.slice(0, 10) } : {}),
        },
    };
}
