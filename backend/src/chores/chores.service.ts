import {
    BadRequestException,
    ForbiddenException,
    Injectable,
    NotFoundException,
} from '@nestjs/common';
import { SupabaseService } from '../supabase/supabase.service';
import { AuthUser } from '../auth/auth-user.interface';
import { CreateChoreDto } from './dto/create-chore.dto';
import { UpdateChoreDto } from './dto/update-chore.dto';
import { ChoreInstanceRow, ChoreRow, DbResult } from '../db-types';
import { recurrenceColumns } from './recurrence';

@Injectable()
export class ChoresService {
    constructor(private readonly supabase: SupabaseService) {}

    private assertParent(user: AuthUser): void {
        if (user.role !== 'parent') {
            throw new ForbiddenException('Only a parent can manage chores');
        }
    }

    /** Create a chore template. */
    async create(user: AuthUser, dto: CreateChoreDto) {
        this.assertParent(user);

        if (dto.chore_type === 'required') {
            if (!dto.assigned_kid_id) {
                throw new BadRequestException(
                    'Required chores must set assigned_kid_id',
                );
            }
            if (!dto.due_type) {
                throw new BadRequestException(
                    'Required chores must set due_type',
                );
            }
        }

        const { repeat_days, repeat_every_weeks, repeat_start, ...fields } =
            dto;
        const row = {
            ...fields,
            ...recurrenceColumns({
                days: repeat_days ?? [],
                everyWeeks: repeat_every_weeks,
                start: repeat_start,
            }),
            household_id: user.householdId,
            // Required chores are always $0 (SPEC §3a); paid default to 0 if omitted.
            value_cents:
                dto.chore_type === 'required' ? 0 : (dto.value_cents ?? 0),
            // gates_pay is a required-only concept; a paid chore must never carry
            // it (it would pollute the weekly-gate query).
            gates_pay:
                dto.chore_type === 'required'
                    ? (dto.gates_pay ?? false)
                    : false,
        };

        const db = this.supabase.userClient(user.accessToken);
        const { data, error } = (await db
            .from('chores')
            .insert(row)
            .select()
            .single()) as DbResult<ChoreRow>;
        if (error) throw new BadRequestException(error.message);
        return data;
    }

    /** Edit a chore template (parent). Only the provided fields change. */
    async update(user: AuthUser, id: string, dto: UpdateChoreDto) {
        this.assertParent(user);
        if (Object.keys(dto).length === 0) {
            throw new BadRequestException('Nothing to update');
        }
        const { repeat_days, repeat_every_weeks, repeat_start, ...fields } =
            dto;
        // The schedule is replaced whole, so its parts only make sense with days.
        if (
            repeat_days === undefined &&
            (repeat_every_weeks !== undefined || repeat_start !== undefined)
        ) {
            throw new BadRequestException(
                'Send repeat_days with repeat_every_weeks and repeat_start',
            );
        }
        const changes =
            repeat_days === undefined
                ? fields
                : {
                      ...fields,
                      ...recurrenceColumns({
                          days: repeat_days,
                          everyWeeks: repeat_every_weeks,
                          start: repeat_start,
                      }),
                  };
        const db = this.supabase.userClient(user.accessToken);
        const { data, error } = (await db
            .from('chores')
            .update(changes)
            .eq('id', id)
            .select()
            .maybeSingle()) as DbResult<ChoreRow>;
        if (error) throw new BadRequestException(error.message);
        if (!data) throw new NotFoundException('Chore not found');
        return data;
    }

    /** List the household's chore templates. */
    async list(user: AuthUser) {
        const db = this.supabase.userClient(user.accessToken);
        const { data, error } = (await db
            .from('chores')
            .select('*')
            .order('created_at', { ascending: false })) as DbResult<ChoreRow[]>;
        if (error) throw new BadRequestException(error.message);
        return data;
    }

    /**
     * end-of-day / end-of-week due date for a required instance (SPEC §3a), in
     * the household's time zone. The database computes it (required_due_date(),
     * migration 0027) so it is the same instant spawn_recurring() writes.
     */
    private async dueDateFor(
        db: ReturnType<SupabaseService['userClient']>,
        dueType: 'end_of_day' | 'end_of_week',
    ): Promise<string> {
        const { data, error } = (await db.rpc('required_due_date', {
            p_due_type: dueType,
        })) as DbResult<string | null>;
        if (error) throw new BadRequestException(error.message);
        if (!data) {
            throw new BadRequestException('Could not work out the due date');
        }
        return data;
    }

    /**
     * Spawn a live instance from a template.
     *  - Paid:     state OPEN, ready to claim (SPEC §2).
     *  - Required: state ASSIGNED to the template's kid, with a due_date derived
     *              from due_type (SPEC §3a). No timers, no race.
     * Recurring templates are also spawned on their days by the DB's
     * spawn_recurring() (migration 0024); a manual spawn here stays allowed.
     */
    async spawnInstance(user: AuthUser, choreId: string) {
        this.assertParent(user);
        const db = this.supabase.userClient(user.accessToken);

        const { data: template, error: tErr } = (await db
            .from('chores')
            .select(
                'id, chore_type, value_cents, gates_pay, active, assigned_kid_id, due_type',
            )
            .eq('id', choreId)
            .maybeSingle()) as DbResult<
            Pick<
                ChoreRow,
                | 'id'
                | 'chore_type'
                | 'value_cents'
                | 'gates_pay'
                | 'active'
                | 'assigned_kid_id'
                | 'due_type'
            >
        >;
        if (tErr) throw new BadRequestException(tErr.message);
        if (!template) throw new NotFoundException('Chore template not found');
        if (!template.active) {
            throw new BadRequestException('Chore template is inactive');
        }

        // Shared snapshot fields; the flow-specific bits are added per type.
        const base = {
            household_id: user.householdId,
            chore_id: template.id,
            gates_pay: template.gates_pay,
            value_cents_snapshot: template.value_cents,
        };

        let insert: Record<string, unknown>;
        if (template.chore_type === 'required') {
            if (!template.assigned_kid_id || !template.due_type) {
                throw new BadRequestException(
                    'Required template is missing an assignee or due type',
                );
            }
            insert = {
                ...base,
                state: 'ASSIGNED',
                assigned_to: template.assigned_kid_id,
                due_date: await this.dueDateFor(
                    db,
                    template.due_type as 'end_of_day' | 'end_of_week',
                ),
            };
        } else {
            insert = { ...base, state: 'OPEN' };
        }

        const { data, error } = (await db
            .from('chore_instances')
            .insert(insert)
            .select()
            .single()) as DbResult<ChoreInstanceRow>;
        if (error) throw new BadRequestException(error.message);
        return data;
    }
}
