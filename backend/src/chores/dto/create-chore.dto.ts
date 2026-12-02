import {
    IsArray,
    IsBoolean,
    IsIn,
    IsInt,
    IsNotEmpty,
    IsOptional,
    IsString,
    IsUUID,
    Min,
} from 'class-validator';
import { IsEveryWeeks, IsRepeatDays, IsRepeatStart } from '../recurrence';

/**
 * Create a chore template (SPEC §4, chores). Covers both types; the service and
 * DB constraints enforce the required-chore invariants (value 0, has assignee,
 * has due_type).
 */
export class CreateChoreDto {
    @IsString()
    @IsNotEmpty()
    title!: string;

    // §4 gamified name kids see; falls back to title.
    @IsOptional()
    @IsString()
    quest_title?: string;

    @IsIn(['paid', 'required'])
    chore_type!: 'paid' | 'required';

    @IsOptional()
    @IsString()
    icon_emoji?: string;

    @IsOptional()
    @IsInt()
    @Min(0)
    value_cents?: number;

    @IsOptional()
    @IsInt()
    @Min(1)
    est_minutes?: number;

    @IsOptional()
    @IsString()
    category?: string;

    // §3 days it repeats on (0 = Sunday); omitted or empty = one-time.
    // Mapped to recurrence / recurrence_config by the service.
    @IsOptional()
    @IsRepeatDays()
    repeat_days?: number[];

    // §3 weeks between "on" weeks (1 = every week); needs repeat_start above 1.
    @IsOptional()
    @IsEveryWeeks()
    repeat_every_weeks?: number;

    // §3 YYYY-MM-DD the schedule counts from; nothing spawns before it.
    @IsOptional()
    @IsRepeatStart()
    repeat_start?: string;

    @IsOptional()
    @IsInt()
    @Min(1)
    start_timer_mins?: number;

    @IsOptional()
    @IsInt()
    @Min(1)
    finish_timer_mins?: number;

    @IsOptional()
    @IsBoolean()
    gates_pay?: boolean;

    @IsOptional()
    @IsBoolean()
    is_risky?: boolean;

    @IsOptional()
    @IsUUID()
    assigned_kid_id?: string;

    @IsOptional()
    @IsArray()
    @IsUUID('all', { each: true })
    eligible_kid_ids?: string[];

    @IsOptional()
    @IsIn(['end_of_day', 'end_of_week'])
    due_type?: 'end_of_day' | 'end_of_week';
}
