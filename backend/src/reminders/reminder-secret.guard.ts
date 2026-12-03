import {
    CanActivate,
    ExecutionContext,
    Injectable,
    NotFoundException,
    UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createHash, timingSafeEqual } from 'node:crypto';
import type { Request } from 'express';

export const REMINDER_SECRET_HEADER = 'x-reminder-secret';

/** Hash first so the compare is constant-time whatever the lengths. */
function digest(value: string): Buffer {
    return createHash('sha256').update(value).digest();
}

/**
 * Guards the reminder dispatch ping (pg_cron → pg_net → here). There is no
 * user JWT: the caller proves itself with a shared secret held in Supabase
 * Vault and in REMINDER_DISPATCH_SECRET. With the env var unset the route
 * doesn't exist (404), so an unconfigured deploy can't be poked.
 */
@Injectable()
export class ReminderSecretGuard implements CanActivate {
    constructor(private readonly config: ConfigService) {}

    canActivate(context: ExecutionContext): boolean {
        const expected = this.config.get<string>('REMINDER_DISPATCH_SECRET');
        if (!expected) throw new NotFoundException();

        const req = context.switchToHttp().getRequest<Request>();
        const given = req.headers[REMINDER_SECRET_HEADER];
        if (
            typeof given !== 'string' ||
            !timingSafeEqual(digest(given), digest(expected))
        ) {
            throw new UnauthorizedException('Invalid dispatch secret');
        }
        return true;
    }
}
