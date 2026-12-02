<script setup lang="ts">
// Searchable, multi-select chore picker. Common chores come pre-gamified (a
// quest-flavored name kids see) with the plain name kept for search + a
// subtitle hint. Typing filters the presets below. Tapping a preset toggles it
// (emits `toggle`) and the menu stays open so a parent can pick several in one
// go; `selected` (preset titles) drives the checkmarks. A "Create a custom
// chore" option is pinned at the TOP (it reflects whatever you've typed) so
// making your own is an explicit choice — it emits `custom` and closes, since a
// custom chore is named and added one at a time.
export interface ChorePreset {
    title: string; // gamified, quest-flavored name (what kids see)
    plain: string; // plain name — for search + a subtitle hint
    emoji: string;
    xp: number;
    risky?: boolean; // pre-ticks the §3b risky warning (e.g. oven cleaner)
}

const props = defineProps<{ selected: string[] }>();
const emit = defineEmits<{ toggle: [ChorePreset]; custom: [string] }>();

// Suggested XP ≈ effort; 1 XP = 1¢, so it doubles as a starting reward.
const COMMON: ChorePreset[] = [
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
];

const query = ref('');
const open = ref(false);
const root = ref<HTMLElement | null>(null);

const filtered = computed(() => {
    const q = query.value.trim().toLowerCase();
    if (!q) return COMMON;
    return COMMON.filter(
        (c) =>
            c.title.toLowerCase().includes(q) ||
            c.plain.toLowerCase().includes(q),
    );
});

function isSelected(preset: ChorePreset): boolean {
    return props.selected.includes(preset.title);
}

// Keep the query so a parent can tick several matches of one search.
function toggle(preset: ChorePreset) {
    emit('toggle', preset);
}

function createCustom() {
    // Allow an empty name — the form shows an editable name field for customs.
    emit('custom', query.value.trim());
    query.value = '';
    open.value = false;
}

function done() {
    query.value = '';
    open.value = false;
}

function onDocPointer(e: MouseEvent) {
    if (root.value && !root.value.contains(e.target as Node)) {
        open.value = false;
    }
}
onMounted(() => document.addEventListener('mousedown', onDocPointer));
onBeforeUnmount(() => document.removeEventListener('mousedown', onDocPointer));
</script>

<template>
    <div ref="root" class="combo">
        <label class="lbl">Pick chores</label>
        <input
            class="search"
            type="text"
            :value="query"
            placeholder="Search chores…"
            autocomplete="off"
            @focus="open = true"
            @input="
                query = ($event.target as HTMLInputElement).value;
                open = true;
            "
        />

        <div v-if="open" class="menu">
            <!-- Create custom, pinned at the top; reflects what you've typed. -->
            <button type="button" class="opt custom" @click="createCustom">
                <span class="e">➕</span>
                <span class="t">
                    <span class="quest">{{
                        query.trim()
                            ? `Create “${query.trim()}”`
                            : 'Create a custom chore'
                    }}</span>
                    <span class="plain"
                        >Your own chore — name it and set the XP</span
                    >
                </span>
            </button>

            <ul v-if="filtered.length" class="opts">
                <li v-for="c in filtered" :key="c.title">
                    <button
                        type="button"
                        class="opt"
                        :class="{ sel: isSelected(c) }"
                        :aria-pressed="isSelected(c)"
                        @click="toggle(c)"
                    >
                        <span class="check" aria-hidden="true">{{
                            isSelected(c) ? '✓' : ''
                        }}</span>
                        <span class="e">{{ c.emoji }}</span>
                        <span class="t">
                            <span class="quest">{{ c.title }}</span>
                            <span class="plain"
                                >{{ c.plain
                                }}{{ c.risky ? ' · ⚠️ risky' : '' }}</span
                            >
                        </span>
                        <span class="x">{{ c.xp }} XP</span>
                    </button>
                </li>
            </ul>
            <p v-else class="hint">
                No preset matches — use <strong>Create a custom chore</strong>
                above.
            </p>

            <!-- Explicit close for phones (tapping outside also closes). -->
            <div class="menu-foot">
                <span class="count">{{ props.selected.length }} picked</span>
                <button type="button" class="done" @click="done">Done</button>
            </div>
        </div>
    </div>
</template>

<style scoped>
.combo {
    position: relative;
}
.lbl {
    display: block;
    font-weight: 700;
    font-size: 0.9rem;
    margin-bottom: 0.3rem;
}
.search {
    width: 100%;
    box-sizing: border-box;
    padding: 0.6rem 0.75rem;
    font: inherit;
    border: 2px solid var(--color-surface-muted, #e6e2ef);
    border-radius: var(--radius-md, 0.75rem);
    background: var(--color-surface, #fff);
    color: var(--color-text-default);
}
.search:focus {
    outline: none;
    border-color: var(--color-brand-primary, #6c4ce0);
}
.menu {
    position: absolute;
    z-index: 20;
    top: calc(100% + 0.25rem);
    left: 0;
    right: 0;
    max-height: 18rem;
    overflow-y: auto;
    background: var(--color-surface, #fff);
    border: 1px solid var(--color-surface-muted, #e6e2ef);
    border-radius: var(--radius-md, 0.75rem);
    box-shadow: 0 8px 24px rgba(0, 0, 0, 0.12);
}
.opts {
    list-style: none;
    margin: 0;
    padding: 0.25rem;
}
.opt {
    width: 100%;
    display: flex;
    align-items: center;
    gap: 0.6rem;
    padding: 0.5rem;
    border: none;
    background: none;
    font: inherit;
    text-align: left;
    border-radius: var(--radius-sm, 0.5rem);
    cursor: pointer;
}
.opt:hover,
.opt.sel {
    background: var(--color-brand-subtle, #efe7ff);
}
.opt .check {
    flex: none;
    width: 1.25rem;
    height: 1.25rem;
    display: flex;
    align-items: center;
    justify-content: center;
    font-size: 0.85rem;
    font-weight: 800;
    border: 2px solid var(--color-surface-muted, #e6e2ef);
    border-radius: var(--radius-sm, 0.35rem);
    color: var(--color-surface, #fff);
}
.opt.sel .check {
    border-color: var(--color-brand-primary, #6c4ce0);
    background: var(--color-brand-primary, #6c4ce0);
}
.menu-foot {
    position: sticky;
    bottom: 0;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 0.5rem;
    padding: 0.4rem 0.5rem;
    border-top: 1px solid var(--color-surface-muted, #e6e2ef);
    background: var(--color-surface, #fff);
}
.menu-foot .count {
    font-size: 0.82rem;
    color: var(--color-text-muted, #6b6672);
}
.menu-foot .done {
    min-width: 44px;
    min-height: 44px;
    padding: 0 1rem;
    border: none;
    border-radius: var(--radius-sm, 0.5rem);
    background: var(--color-brand-primary, #6c4ce0);
    color: var(--color-text-on-brand, #fff);
    font: inherit;
    font-weight: 700;
    cursor: pointer;
}
.opt .e {
    font-size: 1.35rem;
}
.opt .t {
    flex: 1;
    display: flex;
    flex-direction: column;
    line-height: 1.2;
}
.opt .quest {
    font-weight: 700;
}
.opt .plain {
    font-size: 0.78rem;
    color: var(--color-text-muted, #6b6672);
}
.opt .x {
    font-size: 0.8rem;
    font-weight: 700;
    color: var(--color-brand-primary, #6c4ce0);
    white-space: nowrap;
}
.hint {
    margin: 0;
    padding: 0.6rem 0.75rem 0.3rem;
    font-size: 0.82rem;
    color: var(--color-text-muted, #6b6672);
}
.opt.custom {
    margin: 0.25rem 0.25rem 0.15rem;
    width: calc(100% - 0.5rem);
    border-bottom: 1px solid var(--color-surface-muted, #e6e2ef);
    border-radius: var(--radius-sm, 0.5rem) var(--radius-sm, 0.5rem) 0 0;
    color: var(--color-brand-primary, #6c4ce0);
}
.opt.custom .quest {
    color: var(--color-brand-primary, #6c4ce0);
}
.opt.custom .e {
    color: var(--color-brand-primary, #6c4ce0);
}
</style>
