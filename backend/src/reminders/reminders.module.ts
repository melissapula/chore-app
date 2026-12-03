import { Module } from '@nestjs/common';
import { RemindersController } from './reminders.controller';
import { RemindersService } from './reminders.service';
import { ReminderSecretGuard } from './reminder-secret.guard';

@Module({
    controllers: [RemindersController],
    providers: [RemindersService, ReminderSecretGuard],
})
export class RemindersModule {}
