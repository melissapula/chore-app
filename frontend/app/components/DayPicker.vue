<script setup lang="ts">
// A row of weekday toggle buttons, Monday first. v-model is the picked days
// (0 = Sunday … 6 = Saturday); every change emits a new array. Used by
// RepeatField (recurring chores) and /reminders.
import { DAY_LONG, DAY_ORDER, DAY_SHORT } from '~/utils/recurrence';

const days = defineModel<number[]>({ required: true });

function toggleDay(day: number) {
    days.value = days.value.includes(day)
        ? days.value.filter((d) => d !== day)
        : [...days.value, day];
}
</script>

<template>
    <div class="days">
        <button
            v-for="d in DAY_ORDER"
            :key="d"
            type="button"
            class="day"
            :class="{ on: days.includes(d) }"
            :aria-pressed="days.includes(d)"
            :aria-label="DAY_LONG[d]"
            @click="toggleDay(d)"
        >
            {{ DAY_SHORT[d] }}
        </button>
    </div>
</template>

<style scoped>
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
</style>
