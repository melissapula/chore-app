import {
    IsArray,
    IsBoolean,
    IsIn,
    IsInt,
    IsOptional,
    IsString,
    IsUUID,
    Min,
    ValidateIf,
} from 'class-validator';
import { IsEveryWeeks, IsRepeatDays, IsRepeatStart } from '../recurrence';

/**
 * Edit an existing chore template. All fields optional — only what's sent is
 * changed. `chore_type` is intentionally not editable (a paid chore can't become
 * a required one). DB constraints still enforce the per-type invariants.
 */
export class UpdateChoreDto {
    @IsOptional()
    @IsString()
    title?: string;

    // §4 gamified name (null clears it → kids see the plain title).
    @IsOptional()
    @ValidateIf((_o, v) => v !== null)
    @IsString()
    quest_title?: string | null;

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

    @IsOptional()
    @IsUUID()
    assigned_kid_id?: string;

    @IsOptional()
    @IsIn(['end_of_day', 'end_of_week'])
    due_type?: 'end_of_day' | 'end_of_week';

    @IsOptional()
    @IsBoolean()
    gates_pay?: boolean;

    // §3b risky flag (paid or required).
    @IsOptional()
    @IsBoolean()
    is_risky?: boolean;

    // §3b paid eligibility. null clears it → open to all kids.
    @IsOptional()
    @ValidateIf((_o, v) => v !== null)
    @IsArray()
    @IsUUID('all', { each: true })
    eligible_kid_ids?: string[] | null;

    @IsOptional()
    @IsBoolean()
    active?: boolean;

    // §3 days it repeats on (0 = Sunday); [] makes it one-time again.
    // The schedule is replaced as a whole: send repeat_days with the other two.
    @IsOptional()
    @IsRepeatDays()
    repeat_days?: number[];

    @IsOptional()
    @IsEveryWeeks()
    repeat_every_weeks?: number;

    @IsOptional()
    @IsRepeatStart()
    repeat_start?: string;
}
