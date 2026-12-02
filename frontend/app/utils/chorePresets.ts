// The one chore preset list, shared by the Paid and Required tabs on /chores
// (via ChorePicker). Each preset is pre-gamified: `title` is the quest-flavored
// name kids see, `plain` is the canonical name used for search and as the saved
// template's `title`. Suggested XP ~ effort (1 XP = 1 cent); the Required tab
// ignores it because required chores are unpaid.
export interface ChorePreset {
    title: string; // gamified, quest-flavored name (what kids see)
    plain: string; // plain name, for search and a subtitle hint
    emoji: string;
    xp: number;
    risky?: boolean; // pre-ticks the SPEC 3b risky warning (e.g. oven cleaner)
}

export const CHORE_PRESETS: readonly ChorePreset[] = [
    {
        title: 'Tame the bed-beast',
        plain: 'Make your bed',
        emoji: '🛏️',
        xp: 10,
    },
    {
        title: 'Defeat the dish goblins',
        plain: 'Do the dishes',
        emoji: '🍽️',
        xp: 30,
    },
    {
        title: 'Load the dish-catapult',
        plain: 'Load the dishwasher',
        emoji: '🍽️',
        xp: 25,
    },
    {
        title: 'Free the dishes from the dungeon',
        plain: 'Unload the dishwasher',
        emoji: '🍽️',
        xp: 25,
    },
    {
        title: 'Banish the trash to the wastelands',
        plain: 'Take out the trash',
        emoji: '🗑️',
        xp: 20,
    },
    {
        title: 'Send scraps to the reforge',
        plain: 'Take out the recycling',
        emoji: '♻️',
        xp: 20,
    },
    {
        title: 'Sweep the floor for booby traps',
        plain: 'Sweep the floor',
        emoji: '🧹',
        xp: 30,
    },
    {
        title: 'Vanquish the dust monsters',
        plain: 'Vacuum',
        emoji: '🧹',
        xp: 40,
    },
    { title: 'Dust the ancient relics', plain: 'Dust', emoji: '🪶', xp: 25 },
    {
        title: 'Wipe out the counter grime',
        plain: 'Wipe the counters',
        emoji: '🧽',
        xp: 20,
    },
    {
        title: 'Cleanse the porcelain throne',
        plain: 'Clean the bathroom',
        emoji: '🚽',
        xp: 60,
    },
    {
        title: 'Reclaim your room from chaos',
        plain: 'Clean your room',
        emoji: '🧸',
        xp: 50,
    },
    {
        title: 'Give the bed-beast fresh armor',
        plain: 'Change the bed sheets',
        emoji: '🛏️',
        xp: 30,
    },
    {
        title: 'Hunt the runaway dishes',
        plain: 'Hunt for dishes (bring stray dishes to the sink)',
        emoji: '🔍',
        xp: 20,
    },
    {
        title: 'Purge the zap-box',
        plain: 'Clean the microwave',
        emoji: '⚡',
        xp: 25,
    },
    {
        title: "Scrub the dragon's furnace",
        plain: 'Clean the oven',
        emoji: '🔥',
        xp: 60,
        risky: true,
    },
    {
        title: 'Clear out the ice cavern',
        plain: 'Clean the fridge (inside)',
        emoji: '🧊',
        xp: 50,
    },
    {
        title: 'Polish the ice fortress walls',
        plain: 'Clean the fridge (outside)',
        emoji: '✨',
        xp: 20,
    },
    {
        title: "Scrub the dish-catapult's insides",
        plain: 'Clean the dishwasher (inside)',
        emoji: '🫧',
        xp: 35,
    },
    {
        title: "Shine the dish-catapult's armor",
        plain: 'Clean the dishwasher (outside)',
        emoji: '🍽️',
        xp: 15,
    },
    {
        title: 'Restore the royal cushions',
        plain: 'Clean the couch cushions',
        emoji: '🛋️',
        xp: 30,
    },
    {
        title: 'Set the feasting table',
        plain: 'Set the table',
        emoji: '🍴',
        xp: 15,
    },
    {
        title: 'Clear the battlefield',
        plain: 'Clear the table',
        emoji: '🧼',
        xp: 15,
    },
    {
        title: 'Feed the loyal beast',
        plain: 'Feed the pet',
        emoji: '🐶',
        xp: 15,
    },
    {
        title: 'Lead the hound pack on patrol',
        plain: 'Walk the dogs',
        emoji: '🐕',
        xp: 40,
    },
    {
        title: "Clear the cat's treasure pits",
        plain: 'Clean the litter boxes',
        emoji: '🐈',
        xp: 30,
    },
    {
        title: 'Conquer the laundry mountain',
        plain: 'Do the laundry',
        emoji: '🧺',
        xp: 40,
    },
    {
        title: 'Marshal the laundry legion',
        plain: 'Fold the laundry',
        emoji: '🧦',
        xp: 30,
    },
    {
        title: 'Water the enchanted garden',
        plain: 'Water the plants',
        emoji: '🪴',
        xp: 15,
    },
    {
        title: 'Mow the endless meadow',
        plain: 'Mow the lawn',
        emoji: '🌱',
        xp: 80,
    },
    {
        title: 'Rake the fallen-leaf horde',
        plain: 'Rake the leaves',
        emoji: '🍂',
        xp: 60,
    },
    {
        title: 'Wash the family chariot',
        plain: 'Wash the car',
        emoji: '🚗',
        xp: 70,
    },
    {
        title: 'Polish the castle windows',
        plain: 'Clean the windows',
        emoji: '🪟',
        xp: 40,
    },
    {
        title: 'Scour the castle ledges',
        plain: 'Clean the window sills',
        emoji: '🪟',
        xp: 25,
    },
    {
        title: "Sweep the dragon's lair",
        plain: 'Sweep the garage floor',
        emoji: '🧹',
        xp: 40,
    },
    {
        title: 'Clear the frozen sky-deck',
        plain: 'Shovel the deck',
        emoji: '❄️',
        xp: 40,
    },
    {
        title: 'Dig out the castle gate',
        plain: 'Shovel the porch',
        emoji: '☃️',
        xp: 30,
    },
    {
        title: 'Plow the chariot path',
        plain: 'Shovel the driveway',
        emoji: '🌨️',
        xp: 80,
    },
    {
        title: 'Clear the snowbound trail',
        plain: 'Shovel the sidewalk',
        emoji: '🥾',
        xp: 50,
    },
    {
        title: 'Organize the toy armory',
        plain: 'Organize the toys',
        emoji: '🧸',
        xp: 30,
    },
    {
        title: 'Seal the cursed socks in the vault',
        plain: 'Put dirty clothes in the hamper',
        emoji: '🧺',
        xp: 10,
    },
    {
        title: "Tidy the hero's hideout",
        plain: 'Tidy your bedroom',
        emoji: '🏰',
        xp: 30,
    },
    {
        title: "Complete the scholar's trial",
        plain: 'Do your homework',
        emoji: '📚',
        xp: 30,
    },
    {
        title: 'Train your bardic powers',
        plain: 'Practice your instrument',
        emoji: '🎻',
        xp: 30,
    },
];

// Case-insensitive match on either name; a blank query returns every preset.
export function filterPresets(
    query: string,
    presets: readonly ChorePreset[] = CHORE_PRESETS,
): readonly ChorePreset[] {
    const q = query.trim().toLowerCase();
    if (!q) return presets;
    return presets.filter(
        (p) =>
            p.title.toLowerCase().includes(q) ||
            p.plain.toLowerCase().includes(q),
    );
}
