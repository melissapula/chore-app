import { Controller, HttpCode, Post, UseGuards } from '@nestjs/common';
import { ReminderSecretGuard } from './reminder-secret.guard';
import { RemindersService } from './reminders.service';

@Controller('reminders')
export class RemindersController {
    constructor(private readonly reminders: RemindersService) {}

    /** pg_cron's ping (migration 0026). Secret-guarded, no user JWT. */
    @Post('dispatch')
    @HttpCode(200)
    @UseGuards(ReminderSecretGuard)
    dispatch() {
        return this.reminders.dispatch();
    }
}
