<script setup lang="ts">
// SPEC §3 recurring chores: pick the days a chore repeats on, how many weeks
// apart, and (for every 2+ weeks) the date the schedule counts from.
// No days ticked = a one-time chore. v-model is a RepeatState; every change
// emits a new object.
import {
    DAY_LONG,
    DAY_ORDER,
    DAY_SHORT,
    MAX_EVERY_WEEKS,
    describeRepeat,
    type RepeatState,
} from '~/utils/recurrence';

const model = defineModel<RepeatState>({ required: true });

const id = useId();
const everyOptions = Array.from({ length: MAX_EVERY_WEEKS }, (_, i) => i + 1);

const summary = computed(() => {
    const { days, everyWeeks, start } = model.value;
    const label = describeRepeat({ days, every: everyWeeks, start });
    return label ? `🔁 Repeats ${label}` : 'One-time chore';
});

function everyLabel(n: number): string {
    if (n === 1) return 'Every week';
    if (n === 2) return 'Every other week';
    return `Every ${n} weeks`;
}

function toggleDay(day: number) {
    const { days } = model.value;
    model.value = {
        ...model.value,
        days: days.includes(day)
            ? days.filter((d) => d !== day)
            : [...days, day],
    };
}

function setEvery(e: Event) {
    model.value = {
        ...model.value,
        everyWeeks: Number((e.target as HTMLSelectElement).value),
    };
}

function setStart(e: Event) {
    model.value = {
        ...model.value,
        start: (e.target as HTMLInputElement).value,
    };
}
</script>

<template>
    <fieldset class="repeat">
        <legend class="field-label">Repeats on</legend>
        <p class="muted small">
            Leave every day off for a one-time chore. It shows up on its days
            automatically.
        </p>
        <div class="days">
            <button
                v-for="d in DAY_ORDER"
                :key="d"
                type="button"
                class="day"
                :class="{ on: model.days.includes(d) }"
                :aria-pressed="model.days.includes(d)"
                :aria-label="DAY_LONG[d]"
                @click="toggleDay(d)"
            >
                {{ DAY_SHORT[d] }}
            </button>
        </div>

        <template v-if="model.days.length">
            <label class="field" :for="`${id}-every`">
                <span class="field-label">How often</span>
                <select
                    :id="`${id}-every`"
                    class="select"
                    :value="model.everyWeeks"
                    @change="setEvery"
                >
                    <option v-for="n in everyOptions" :key="n" :value="n">
                        {{ everyLabel(n) }}
                    </option>
                </select>
            </label>
            <label
                v-if="model.everyWeeks > 1"
                class="field"
                :for="`${id}-start`"
            >
                <span class="field-label">Starting</span>
                <input
                    :id="`${id}-start`"
                    class="select"
                    type="date"
                    required
                    :value="model.start"
                    @change="setStart"
                />
                <span class="muted small"
                    >The week of this date is an "on" week.</span
                >
            </label>
        </template>

        <p class="summary" aria-live="polite">{{ summary }}</p>
    </fieldset>
</template>

<style scoped>
.repeat {
    border: 0;
    margin: 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 0.5rem;
    min-width: 0;
}
.repeat legend {
    padding: 0;
}
.field {
    display: flex;
    flex-direction: column;
    gap: 0.3rem;
}
.field-label {
    font-weight: 700;
    font-size: 0.9rem;
}
.select {
    padding: 0.6rem 0.5rem;
    border: 2px solid var(--color-surface-muted, #e6e0f5);
    border-radius: var(--radius-md, 0.75rem);
    background: var(--color-surface, #fff);
    font: inherit;
    color: var(--color-text-default);
}
.muted {
    color: var(--color-text-muted);
    margin: 0;
}
.small {
    font-size: 0.85rem;
}
/* Wraps to two rows on a 360px phone rather than shrink below 44px. */
.days {
    display: flex;
    flex-wrap: wrap;
    gap: 0.35rem;
}
.day {
    min-width: 44px;
    min-height: 44px;
    padding: 0 0.4rem;
    border: 2px solid var(--color-surface-muted, #e6e0f5);
    border-radius: var(--radius-md, 0.75rem);
    background: var(--color-surface, #fff);
    color: var(--color-text-default);
    font: inherit;
    font-size: 0.85rem;
    font-weight: 700;
    cursor: pointer;
}
/* Same look as the page's active .tab. */
.day.on {
    border-color: var(--color-brand-primary, #6c4ce0);
    background: var(--color-brand-subtle, #efe7ff);
    color: var(--color-brand-primary, #6c4ce0);
}
.day:focus-visible {
    outline: 3px solid var(--color-brand-primary, #6c4ce0);
    outline-offset: 2px;
}
.summary {
    margin: 0;
    font-size: 0.85rem;
    font-weight: 700;
    color: var(--color-brand-primary, #6c4ce0);
}
</style>
