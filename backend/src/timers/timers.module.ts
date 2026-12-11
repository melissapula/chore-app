import { Module } from '@nestjs/common';
import { ReminderSecretGuard } from '../reminders/reminder-secret.guard';
import { TimersController } from './timers.controller';
import { TimersService } from './timers.service';

@Module({
    controllers: [TimersController],
    providers: [TimersService, ReminderSecretGuard],
})
export class TimersModule {}
