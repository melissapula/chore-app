import {
    ExecutionContext,
    NotFoundException,
    UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { ReminderSecretGuard } from './reminder-secret.guard';

const SECRET = 'a-long-random-dispatch-secret';

function guardWith(secret: string | undefined) {
    const config = { get: () => secret } as unknown as ConfigService;
    return new ReminderSecretGuard(config);
}

function contextWith(headers: Record<string, string>): ExecutionContext {
    return {
        switchToHttp: () => ({ getRequest: () => ({ headers }) }),
    } as unknown as ExecutionContext;
}

describe('ReminderSecretGuard', () => {
    it('lets the request through when x-reminder-secret matches', () => {
        const guard = guardWith(SECRET);

        expect(
            guard.canActivate(contextWith({ 'x-reminder-secret': SECRET })),
        ).toBe(true);
    });

    it('rejects a wrong secret with 401', () => {
        const guard = guardWith(SECRET);

        expect(() =>
            guard.canActivate(contextWith({ 'x-reminder-secret': 'nope' })),
        ).toThrow(UnauthorizedException);
    });

    it('rejects a missing secret header with 401', () => {
        const guard = guardWith(SECRET);

        expect(() => guard.canActivate(contextWith({}))).toThrow(
            UnauthorizedException,
        );
    });

    it('answers 404 when REMINDER_DISPATCH_SECRET is not set, even for an empty header', () => {
        const guard = guardWith(undefined);

        expect(() =>
            guard.canActivate(contextWith({ 'x-reminder-secret': '' })),
        ).toThrow(NotFoundException);
    });

    it('answers 404 when REMINDER_DISPATCH_SECRET is empty', () => {
        const guard = guardWith('');

        expect(() =>
            guard.canActivate(contextWith({ 'x-reminder-secret': '' })),
        ).toThrow(NotFoundException);
    });
});
