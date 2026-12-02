import { describe, expect, it } from 'vitest';
import { CHORE_PRESETS, filterPresets } from './chorePresets';

describe('CHORE_PRESETS', () => {
    it('has a unique fun name per preset (the picker keys selection on it)', () => {
        const titles = CHORE_PRESETS.map((p) => p.title);
        expect(new Set(titles).size).toBe(titles.length);
    });

    it('includes the former Required-tab quick picks', () => {
        const plains = CHORE_PRESETS.map((p) => p.plain);
        expect(plains).toEqual(
            expect.arrayContaining([
                'Put dirty clothes in the hamper',
                'Tidy your bedroom',
                'Do your homework',
                'Practice your instrument',
            ]),
        );
    });
});

describe('filterPresets', () => {
    it('returns every preset for a blank query', () => {
        expect(filterPresets('   ')).toHaveLength(CHORE_PRESETS.length);
    });

    it('matches the plain name, ignoring case', () => {
        const titles = filterPresets('HOMEWORK').map((p) => p.title);
        expect(titles).toEqual(["Complete the scholar's trial"]);
    });

    it('matches the fun name', () => {
        const plains = filterPresets('bardic').map((p) => p.plain);
        expect(plains).toEqual(['Practice your instrument']);
    });

    it('returns nothing when no name matches', () => {
        expect(filterPresets('zzz-no-such-chore')).toEqual([]);
    });
});
