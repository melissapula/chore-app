import { Controller, HttpCode, Post, UseGuards } from '@nestjs/common';
import { ReminderSecretGuard } from '../reminders/reminder-secret.guard';
import { TimersService } from './timers.service';

@Controller('timers')
export class TimersController {
    constructor(private readonly timers: TimersService) {}

    /**
     * pg_cron's ping when a finish-timer runs out (migration 0030).
     * Secret-guarded, no user JWT; reuses the reminder dispatch secret.
     */
    @Post('dispatch')
    @HttpCode(200)
    @UseGuards(ReminderSecretGuard)
    dispatch() {
        return this.timers.dispatch();
    }
}
