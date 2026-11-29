# Duplicate UUID Audit (Phase 30a)

> **Scope**: Investigation of duplicate UUID `058837b2-b145-4e34-9fda-dc874cbe6796` (user `user_default`) appearing **twice** in `alerts_data.json` on `server360`. Audit-only — **zero production code changes**.
> **Date**: 2026-11-29

---

## Question 1: Which sync path (`/api/alerts/sync`, `/api/alerts`, `/api/alerts/claim`) can create two records with the same `id`?

### 1.1 `POST /api/alerts/sync` (`sync_user_alerts`, `app/routes/alerts.py:282-530`) — **YES (Primary Root Cause)**

#### Primary cause (exact mechanism behind the `user_default` duplicate in `alerts_data.json`)
Look at `app/routes/alerts.py:447-465`:

```python
# SYNC-1b: mirror = replace (current behavior); merge = upsert (no delete)
if sync_mode == 'mirror':
    if user_id == 'user_default':
        storage.ALERTS_DB[:] = [a for a in storage.ALERTS_DB if a.fcm_token != fcm_token]
    elif len(fcm_token) > 10:
        storage.ALERTS_DB[:] = [a for a in storage.ALERTS_DB if (a.user_id != user_id and a.fcm_token != fcm_token)]
    else:
        storage.ALERTS_DB[:] = [a for a in storage.ALERTS_DB if a.user_id != user_id]

# For merge: replace only alerts with matching id (same user), keep others, add new
if sync_mode == 'merge':
    existing_ids = {a.id for a in new_alerts}
    storage.ALERTS_DB[:] = [
        a for a in storage.ALERTS_DB
        if not (
            (a.user_id or "").lower() == user_id.lower()
            and a.id in existing_ids
        )
    ]
storage.ALERTS_DB.extend(new_alerts)
```

**Exact failure sequence for `user_default` (mirror mode, the app's default)**:
1. Phone syncs alert `id = X` under `user_id = "user_default"` with `fcm_token = TOKEN_A`. `ALERTS_DB` has 1 row: `(id=X, user_id=user_default, fcm_token=TOKEN_A)`.
2. Later, FCM rotates the device token to `TOKEN_B` (e.g. app reinstall, debug/release switch, Play Services token refresh, or a second device restoring the same rule).
3. Phone calls `POST /api/alerts/sync` with `user_id = "user_default"`, `fcm_token = TOKEN_B`, `sync_mode = "mirror"`, containing the same alert `id = X`.
4. **Line 449** filters out only rows where `a.fcm_token == TOKEN_B`. Because the old row has `TOKEN_A != TOKEN_B`, **the old row is NOT deleted**.
5. **Line 465** executes `storage.ALERTS_DB.extend(new_alerts)`, appending `(id=X, user_id=user_default, fcm_token=TOKEN_B)`.
6. Result: **`ALERTS_DB` and `alerts_data.json` now contain two records with identical `id = X` and `user_id = "user_default"`, differing only by `fcm_token` (`TOKEN_A` vs `TOKEN_B`).**
   - Notably, earlier in the same function (`line 322`), `existing_map` looked up existing alerts by `(a.user_id == user_id)` and *did* find the `TOKEN_A` row to preserve `last_checked_at`, yet line 449 failed to evict it by `id`!

#### Secondary duplicate paths inside `POST /api/alerts/sync`
1. **Within-batch duplicates (`lines 326-439`)**: `new_alerts` is built by looping over `alerts_data` without deduplicating `rule_id`. If the client payload contains the same `id` twice, both copies are appended to `ALERTS_DB`.
2. **Case-sensitive `user_id` mismatch in `mirror` mode (`lines 450-453`)**: Uses `a.user_id != user_id` (case-sensitive) instead of `.lower()`, unlike `merge` mode (`line 461`) and `get_user_alerts` (`line 557`). If the same named user syncs with different casing and a rotated token, both rows survive.
3. **Cross-user `id` collision in `mirror` and `merge` modes (`lines 450-465`)**: If alert `id = X` already exists under `user_default` (old token) and later syncs under a signed-in email `user@example.com` (new token), neither `mirror` (`line 451`) nor `merge` (`line 461`) removes the old `user_default` row before `extend(new_alerts)`.

### 1.2 `POST /api/alerts` (`create_alert`, `app/routes/alerts.py:100-246`) — **NO (Cannot Create a New Duplicate)**
- `line 150`: `existing = next((a for a in storage.ALERTS_DB if a.id == rule_id), None)`.
- Searches globally across `ALERTS_DB` by `a.id == rule_id` regardless of `user_id` or `fcm_token`, and mutates `existing` in place (`lines 151-196`).
- Only appends (`line 246`) when no record with `rule_id` exists.
- **Caveat**: If duplicates *already* exist from `/api/alerts/sync`, `create_alert` only updates the **first** matching row and leaves the second copy untouched.

### 1.3 `POST /api/alerts/claim` (`claim_guest_alerts`, `app/routes/alerts.py:595-620`) — **NO (Never Appends)**
- `lines 609-614`: Only mutates `a.user_id = target_uid` in place for matching `user_default` + `fcm_token` records. Never appends/extends `ALERTS_DB`.
- **Caveat**: If `target_uid` already owned a separate record with the same `id` under a different `fcm_token`, claiming moves the guest copy onto `target_uid` without deduplicating, leaving two records with the same `(user_id, id)`.

---

## Question 2: Does evaluation and notification process BOTH duplicate records?

### **YES — BOTH evaluation and ALL notification channels execute TWICE.**

| Stage | Code Location | Behavior on Duplicate `id` |
|---|---|---|
| **Bourse / Stock / FX / Gold Evaluation** | `app/engine/checker.py:499-524` (`check_alerts_job`) & `473` (`evaluate_ready_alerts`) | Iterates `list(ALERTS_DB)` with **zero `alert.id` deduplication**. Every duplicate copy is passed to `_process(alert)`. |
| **Crypto Evaluation** | `app/engine/checker.py:541-558` (`check_crypto_alerts_job`) | Same: iterates `list(ALERTS_DB)` with no `id` deduplication; evaluates both copies. |
| **Macro Evaluation** | `app/engine/checker.py:579-583` (`check_macro_alerts_job`) | Same: iterates `list(ALERTS_DB)` with no `id` deduplication; evaluates both copies. |
| **FCM Push / Outbox** | `app/notifier/outbox.py:155-220` (`enqueue_alert_push`) | Generates a fresh random `eid = uuid.uuid4().hex` per call with **no deduplication by `alert.id`**. Enqueues **2 separate outbox deliveries**: one to stale `TOKEN_A` and one to active `TOKEN_B`. When `TOKEN_A` fails to ACK (dead/rotated token), the outbox retries and can fire **Telegram fallback** even though the phone already received and ACKed the `TOKEN_B` push! |
| **Outbox Token Lookup Bug** | `app/notifier/outbox.py:121-128` (`_outbox_current_token`) | Returns `a.fcm_token` of the **first** matching `a.id == alert_id` in `ALERTS_DB`. Because the stale `TOKEN_A` record sits earlier in the list, resends for the *newer* push can even resolve back to the stale `TOKEN_A`! |
| **Telegram Direct Alert** | `app/engine/checker.py:448-457` | `_spawn(send_telegram_alert(...))` is invoked inside `_process(alert)` for each record → **2 identical Telegram messages** when both records carry `telegram_chat_id`. |
| **Webhook Delivery** | `app/engine/checker.py:460-471` | `_spawn(send_webhook_alert(...))` is invoked for each record → **2 identical webhook POSTs**. |
| **Why the App Never Saw the Duplicate** | `app/routes/alerts.py:555-572` (`get_user_alerts`) | `GET /api/alerts/{user_id}` explicitly deduplicates its response with `seen_ids = set()` (and filters `user_default` by exact `fcm_token`), completely hiding the stale duplicate from the phone UI while the server keeps evaluating and notifying both copies in the background. |

---

## Question 3: Reproduction & Regression Test

Added in `tests/test_duplicate_uuid_sync.py`:
- `test_sync_user_default_two_tokens_same_id_keeps_single_record` — marked `@pytest.mark.xfail(strict=True, ...)` so the existing test suite stays green in Phase 30a (zero production code changes) while **proving** the bug exists today (currently `len(matching) == 2`, expected `1`). The moment Phase 30b fixes `sync_user_alerts`, `strict=True` fails as `XPASS` until the `xfail` marker is removed, turning it into a permanent regression guard.
- `test_sync_duplicate_id_within_same_payload_keeps_single_record` — `@pytest.mark.xfail(strict=True, ...)` covering the within-batch duplicate path.
- `test_sync_named_user_two_tokens_same_id_keeps_single_record`, `test_sync_user_default_merge_mode_two_tokens_same_id_keeps_single_record`, and `test_create_alert_two_tokens_same_id_keeps_single_record` — passing control tests confirming which paths already keep a single record.

---

## Bonus Findings & Minimal Fix Proposal for Phase 30b (Not Implemented Yet)

1. **In `sync_user_alerts` (`app/routes/alerts.py:447-465`)**:
   - Deduplicate `new_alerts` by `id` (last-write-wins) before writing.
   - Before `storage.ALERTS_DB.extend(new_alerts)`, also evict any existing record whose `a.id in incoming_ids` (in both `mirror` and `merge` modes), and normalize `user_id.lower()` consistently.
2. **Startup/load self-healing (`app/storage.py`)**:
   - Deduplicate `ALERTS_DB` by `id` on load (keeping the record with the newest `last_checked_at` / latest entry) so the existing duplicate `058837b2-...` in `server360`'s `alerts_data.json` is cleaned automatically on restart.
3. **Bonus Phase 29 synergy (`app/routes/alerts.py:363-437`)**:
   - `sync_user_alerts` preserves `last_checked_at` and `last_eval_*` when `sig_matches`, but currently drops `needs_attention`, `needs_attention_reason`, and `attention_notified_at`. Preserving those three fields on `sig_matches` will prevent a phone sync from briefly clearing the red status dot added in Phase 29d.
