<script setup lang="ts">
// Parent-only: chore reminders (migration 0026). A parent picks kids, weekdays,
// a local time and an optional message. At that time each chosen kid who still
// has open chores gets one push listing them; the database and backend do the
// sending, so this page only edits the rows. CRUD goes straight to PostgREST
// under RLS (parents of the household only). Kids with no push subscription on
// any device are flagged, because a reminder can't reach them.
import { describeRepeat } from '~/utils/recurrence';
import {
    EARLIEST_REMIND_AT,
    LATEST_REMIND_AT,
    MAX_REMINDER_MESSAGE,
    formatRemindAt,
    kidsWithoutPush,
    reminderBody,
    reminderFormError,
    reminderFormFrom,
    type KidPushStatus,
    type ReminderForm,
} from '~/utils/reminders';

const supabase = useSupabaseClient();

interface Kid {
    id: string;
    display_name: string;
    avatar_emoji: string | null;
}

interface Reminder {
    id: string;
    days: number[];
    remind_at: string;
    message: string | null;
    active: boolean;
    reminder_kids: { kid_id: string }[];
}

const uid = ref<string | null>(null);
const householdId = ref<string | null>(null);
const kids = ref<Kid[]>([]);
const reminders = ref<Reminder[]>([]);
const pushStatus = ref<KidPushStatus[]>([]);
const loading = ref(true);
const error = ref<string | null>(null);
const busyId = ref<string | null>(null);
const deletingId = ref<string | null>(null); // reminder awaiting delete confirm

// The form: closed, creating (editingId null) or editing a reminder.
const formOpen = ref(false);
const editingId = ref<string | null>(null);
const form = ref<ReminderForm>(blankForm());
const formError = ref<string | null>(null);
const saving = ref(false);

function blankForm(): ReminderForm {
    return { kidIds: [], days: [], time: '07:30', message: '' };
}

function kidName(id: string): string {
    return kids.value.find((k) => k.id === id)?.display_name ?? 'A kid';
}

function kidIdsOf(r: Reminder): string[] {
    return r.reminder_kids.map((rk) => rk.kid_id);
}

function noPushNames(kidIds: readonly string[]): string[] {
    return kidsWithoutPush(kidIds, pushStatus.value).map(kidName);
}

const formNoPush = computed(() => noPushNames(form.value.kidIds));

// A "pick a kid" error is stale as soon as the parent changes the form.
watch(form, () => (formError.value = null), { deep: true });

async function load() {
    error.value = null;
    const [kidRes, remRes, pushRes] = await Promise.all([
        supabase
            .from('users')
            .select('id, display_name, avatar_emoji')
            .eq('role', 'kid')
            .order('display_name'),
        supabase
            .from('reminders')
            .select(
                'id, days, remind_at, message, active, reminder_kids(kid_id)',
            )
            .order('remind_at'),
        supabase.schema('chore').rpc('kid_push_status'),
    ]);
    const firstError = kidRes.error ?? remRes.error ?? pushRes.error;
    if (firstError) error.value = firstError.message;
    kids.value = (kidRes.data ?? []) as Kid[];
    reminders.value = (remRes.data ?? []) as Reminder[];
    pushStatus.value = pushRes.data ?? [];
    loading.value = false;
}

function openCreate() {
    editingId.value = null;
    form.value = blankForm();
    formError.value = null;
    formOpen.value = true;
}

function openEdit(r: Reminder) {
    editingId.value = r.id;
    form.value = reminderFormFrom(r, kidIdsOf(r));
    formError.value = null;
    formOpen.value = true;
}

function closeForm() {
    formOpen.value = false;
    editingId.value = null;
}

function toggleKid(id: string) {
    const { kidIds } = form.value;
    form.value = {
        ...form.value,
        kidIds: kidIds.includes(id)
            ? kidIds.filter((k) => k !== id)
            : [...kidIds, id],
    };
}

// Insert or update the reminder row, then make its kid list match the form.
async function save() {
    formError.value = reminderFormError(form.value);
    if (formError.value) return;
    if (!householdId.value || !uid.value) return;
    saving.value = true;

    const body = reminderBody(form.value);
    let reminderId = editingId.value;
    if (reminderId) {
        const { error: err } = await supabase
            .from('reminders')
            .update(body)
            .eq('id', reminderId);
        if (err) return failSave(err.message);
        const { error: delErr } = await supabase
            .from('reminder_kids')
            .delete()
            .eq('reminder_id', reminderId);
        if (delErr) return failSave(delErr.message);
    } else {
        const { data, error: err } = await supabase
            .from('reminders')
            .insert({
                ...body,
                household_id: householdId.value,
                created_by: uid.value,
            })
            .select('id')
            .single();
        if (err) return failSave(err.message);
        reminderId = data.id;
    }

    const { error: kidErr } = await supabase.from('reminder_kids').insert(
        form.value.kidIds.map((kid_id) => ({
            reminder_id: reminderId,
            kid_id,
        })),
    );
    if (kidErr) return failSave(kidErr.message);

    saving.value = false;
    closeForm();
    await load();
}

function failSave(message: string) {
    formError.value = message;
    saving.value = false;
}

async function setActive(r: Reminder, active: boolean) {
    error.value = null;
    busyId.value = r.id;
    const { error: err } = await supabase
        .from('reminders')
        .update({ active })
        .eq('id', r.id);
    if (err) error.value = err.message;
    busyId.value = null;
    await load();
}

// Deleting the reminder cascades to its reminder_kids rows.
async function remove(r: Reminder) {
    error.value = null;
    busyId.value = r.id;
    const { error: err } = await supabase
        .from('reminders')
        .delete()
        .eq('id', r.id);
    if (err) error.value = err.message;
    busyId.value = null;
    deletingId.value = null;
    await load();
}

onMounted(async () => {
    const { data, error: err } = await supabase.auth.getUser();
    if (err || !data.user) {
        navigateTo('/login');
        return;
    }
    const { data: me, error: meErr } = await supabase
        .from('users')
        .select('role, household_id')
        .eq('id', data.user.id)
        .maybeSingle();
    if (meErr) {
        // Don't bounce a real parent to /dashboard on a transient error.
        error.value = meErr.message;
        loading.value = false;
        return;
    }
    if (me?.role !== 'parent') {
        navigateTo('/dashboard');
        return;
    }
    uid.value = data.user.id;
    householdId.value = me.household_id;
    await load();
});
</script>

<template>
    <main class="wrap">
        <p class="back"><NuxtLink to="/dashboard">← Dashboard</NuxtLink></p>
        <h1>🔔 Reminders</h1>
        <p class="muted">
            At the time you set, each kid who still has chores to do gets a
            notification listing them. Kids who are all done get nothing.
        </p>

        <mfp-alert v-if="error" variant="error">{{ error }}</mfp-alert>
        <p v-if="loading" class="muted">Loading…</p>

        <template v-else>
            <p v-if="!kids.length" class="muted">
                No kids yet. Add one on the Family page first.
            </p>

            <template v-else>
                <mfp-button
                    v-if="!formOpen"
                    class="new-btn"
                    variant="primary"
                    @click="openCreate"
                    >➕ New reminder</mfp-button
                >

                <!-- Create / edit form -->
                <form v-if="formOpen" class="card form" @submit.prevent="save">
                    <h2>{{ editingId ? 'Edit reminder' : 'New reminder' }}</h2>

                    <fieldset class="group">
                        <legend class="field-label">Remind</legend>
                        <label v-for="k in kids" :key="k.id" class="check">
                            <input
                                type="checkbox"
                                :checked="form.kidIds.includes(k.id)"
                                @change="toggleKid(k.id)"
                            />
                            <span
                                >{{ k.avatar_emoji || '🙂' }}
                                {{ k.display_name }}</span
                            >
                        </label>
                    </fieldset>

                    <fieldset class="group">
                        <legend class="field-label">On</legend>
                        <DayPicker v-model="form.days" />
                    </fieldset>

                    <label class="field" for="reminder-time">
                        <span class="field-label">At</span>
                        <input
                            id="reminder-time"
                            v-model="form.time"
                            class="input"
                            type="time"
                            :min="EARLIEST_REMIND_AT"
                            :max="LATEST_REMIND_AT"
                            required
                        />
                        <span class="muted small"
                            >Between
                            {{ formatRemindAt(EARLIEST_REMIND_AT) }} and
                            {{ formatRemindAt(LATEST_REMIND_AT) }}, in your
                            household's time zone.</span
                        >
                    </label>

                    <label class="field" for="reminder-message">
                        <span class="field-label">Message (optional)</span>
                        <input
                            id="reminder-message"
                            v-model="form.message"
                            class="input"
                            type="text"
                            :maxlength="MAX_REMINDER_MESSAGE"
                            placeholder="Chores before screens!"
                        />
                    </label>

                    <p v-if="formNoPush.length" class="nopush" role="status">
                        ⚠️ {{ formNoPush.join(', ') }}
                        {{ formNoPush.length === 1 ? "hasn't" : "haven't" }}
                        turned on notifications, so this won't reach
                        {{ formNoPush.length === 1 ? 'them' : 'those kids' }}.
                        They can tap "Enable notifications" on their dashboard.
                    </p>

                    <mfp-alert v-if="formError" variant="error">{{
                        formError
                    }}</mfp-alert>

                    <div class="actions">
                        <mfp-button
                            type="submit"
                            variant="primary"
                            :disabled="saving"
                        >
                            {{ saving ? 'Saving…' : 'Save' }}
                        </mfp-button>
                        <mfp-button
                            type="button"
                            variant="ghost"
                            @click="closeForm"
                            >Cancel</mfp-button
                        >
                    </div>
                </form>

                <p v-if="!reminders.length && !formOpen" class="muted">
                    No reminders yet.
                </p>

                <ul v-if="reminders.length" class="list">
                    <li
                        v-for="r in reminders"
                        :key="r.id"
                        class="card"
                        :class="{ paused: !r.active }"
                    >
                        <div class="head">
                            <strong class="when"
                                >{{ formatRemindAt(r.remind_at) }} ·
                                {{ describeRepeat({ days: r.days }) }}</strong
                            >
                            <span v-if="!r.active" class="badge">Paused</span>
                        </div>
                        <p class="kids">
                            {{ kidIdsOf(r).map(kidName).join(', ') }}
                        </p>
                        <p v-if="r.message" class="message">
                            "{{ r.message }}"
                        </p>
                        <p
                            v-if="noPushNames(kidIdsOf(r)).length"
                            class="nopush"
                        >
                            ⚠️ No notifications on for
                            {{ noPushNames(kidIdsOf(r)).join(', ') }}.
                        </p>

                        <div v-if="deletingId === r.id" class="actions">
                            <span class="remove-q">Delete this reminder?</span>
                            <mfp-button
                                variant="danger"
                                :disabled="busyId === r.id"
                                @click="remove(r)"
                            >
                                {{ busyId === r.id ? 'Deleting…' : 'Delete' }}
                            </mfp-button>
                            <mfp-button
                                variant="ghost"
                                @click="deletingId = null"
                                >Cancel</mfp-button
                            >
                        </div>
                        <div v-else class="actions">
                            <mfp-button
                                variant="secondary"
                                :disabled="busyId === r.id"
                                @click="setActive(r, !r.active)"
                            >
                                {{ r.active ? '⏸️ Pause' : '▶️ Resume' }}
                            </mfp-button>
                            <mfp-button variant="secondary" @click="openEdit(r)"
                                >✏️ Edit</mfp-button
                            >
                            <mfp-button
                                variant="ghost"
                                @click="deletingId = r.id"
                                >🗑️ Delete</mfp-button
                            >
                        </div>
                    </li>
                </ul>
            </template>
        </template>
    </main>
</template>

<style scoped>
.wrap {
    max-width: 32rem;
    margin: 2rem auto;
    padding: 0 1rem;
    font-family: var(--font-family-sans);
    color: var(--color-text-default);
}
.back {
    margin: 0 0 0.5rem;
}
h1,
h2 {
    font-family: 'Baloo 2', var(--font-family-sans);
    color: var(--color-brand-primary);
}
h1 {
    margin-bottom: 0.5rem;
}
h2 {
    margin: 0;
    font-size: 1.2rem;
}
.muted {
    color: var(--color-text-muted);
}
.small {
    font-size: 0.85rem;
}
.new-btn {
    display: block;
    margin: 1rem 0;
}
.card {
    background: var(--color-surface, #fff);
    border: 1px solid var(--color-surface-muted, #eee);
    border-radius: var(--radius-lg, 1rem);
    padding: 1rem;
}
.form {
    display: flex;
    flex-direction: column;
    gap: 1rem;
    margin: 1rem 0;
}
.group {
    border: 0;
    margin: 0;
    padding: 0;
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 0.25rem;
}
.group legend {
    padding: 0;
    margin-bottom: 0.25rem;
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
/* The whole row is the tap target, at least 44px tall. */
.check {
    display: flex;
    align-items: center;
    gap: 0.6rem;
    min-height: 44px;
    cursor: pointer;
}
.check input {
    width: 1.25rem;
    height: 1.25rem;
    margin: 0;
}
.input {
    min-height: 44px;
    box-sizing: border-box;
    width: 100%;
    padding: 0.6rem 0.5rem;
    border: 2px solid var(--color-surface-muted, #e6e0f5);
    border-radius: var(--radius-md, 0.75rem);
    background: var(--color-surface, #fff);
    font: inherit;
    color: var(--color-text-default);
}
.nopush {
    margin: 0;
    padding: 0.5rem 0.75rem;
    border-radius: var(--radius-md, 0.75rem);
    background: #ffe2cc;
    color: #7a3c08;
    font-size: 0.85rem;
}
.list {
    list-style: none;
    margin: 1rem 0 0;
    padding: 0;
    display: flex;
    flex-direction: column;
    gap: 1rem;
}
.card.paused .when,
.card.paused .kids {
    color: var(--color-text-muted);
}
.head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 0.5rem;
}
.when {
    font-family: 'Baloo 2', var(--font-family-sans);
    font-size: 1.1rem;
}
.badge {
    font-size: 0.8rem;
    font-weight: 800;
    padding: 0.2rem 0.6rem;
    border-radius: 999px;
    background: var(--color-surface-muted, #eee);
    white-space: nowrap;
}
.kids {
    margin: 0.25rem 0;
    font-weight: 700;
}
.message {
    margin: 0.25rem 0;
    font-style: italic;
    overflow-wrap: anywhere;
}
.card > .nopush {
    margin: 0.5rem 0;
}
.actions {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 0.5rem;
    margin-top: 0.75rem;
}
.remove-q {
    font-weight: 700;
    flex-basis: 100%;
}
</style>
