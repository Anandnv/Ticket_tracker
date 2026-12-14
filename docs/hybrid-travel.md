# Hybrid travel planning

The deterministic planner remains the source of truth. AI is optional and advisory; it cannot mutate the shared campaign workspace.

## Workflow

1. The local parser extracts dates, doctors and known locations from pasted schedules. The import dialog offers optional AI interpretation when a signed-in session is available.
2. Existing doctor records and confirmed aliases are checked before suggestions. Ambiguous or new doctor identities, unverified dates and ambiguous station mappings require explicit confirmation. An explicit weekday mismatch is shown as a warning without silently changing the supplied date. Outside-Kerala and unknown names are preserved; Dubai alone is excluded by location.
3. The engine routes each doctor individually from `TIR`, links exactly consecutive verified Kerala campaigns, and groups identical shared journeys afterward. Standalone `TCR` keeps separate outbound/return entries; standalone `TVC` is combined as a round trip.
4. Independent validation checks campaign coverage, routes, dates/weekdays, duplicates, conflicts, station codes, chronology and grouping before displaying the dashboard.
5. AI receives one anonymized monthly review payload after deterministic calculation and validation. It returns structured issues only. The UI keeps AI suggestions separate from deterministic validation and WhatsApp copy.

## Dashboard and actions

- **Generate Travel Plan** calculates and displays the plan; it can request automatic AI review for a new or changed plan.
- **Verify with AI** requests a fresh review manually and bypasses the cache. Automatic reviews reuse successful cached results for unchanged plans; empty AI responses that ignore a known automatic error are not cached.
- **Review Issues** separates deterministic errors/warnings from advisory AI suggestions. It explains when AI has not run, is unavailable, or returned no additional suggestions. Scheduling conflicts include a reminder to confirm the doctor’s location and date before booking. Unresolved locations can be confirmed without inventing a station.
- **Apply Verified Corrections** regenerates only deterministic routing, grouping, order and duplicate corrections; it never applies AI suggestions or edits confirmed campaign dates, doctor assignments or identities.
- **Regenerate** reruns deterministic routing and validation.
- **Copy All Routes** copies grouped routes, dates and doctor names only. It never includes validation or AI messages.
- **Copy AI diagnostics** appears after an AI attempt on the Travel plan screen. It copies only the status, safe error code, HTTP status if available, request ID, retry count, provider HTTP status if available, elapsed time, stage and UTC time. It never copies keys, tokens, raw errors, doctor names or plan contents.
- **More actions → Manage confirmed mappings** adds, edits or removes persistent location and doctor aliases. Cloud writes require an authenticated staff session; local mappings remain available offline.

## Supabase setup

The migration is additive and does not change the existing `workspace_state` campaign, booking or date-override storage:

```bash
supabase db push
supabase functions deploy travel-ai
supabase secrets set GEMINI_API_KEY
```

Gemini is the default provider. Create a Gemini API key in Google AI Studio and enter it privately as the Supabase Edge secret `GEMINI_API_KEY`; never put it in Flutter, Git, chat, or a public configuration file. The function uses Gemini’s native API and `x-goog-api-key` header, including for newer authorization keys. `GEMINI_MODEL` is optional and defaults to `gemini-3.8-flash`. Keep the Google project on its free tier and choose a free-tier model if you require zero-cost usage; quotas apply and requests can be rate-limited. Do not send patient or medical details to a free-tier provider.

OpenAI is optional and is never used as a fallback: it requires explicitly setting `AI_PROVIDER=openai` and `OPENAI_API_KEY`; `OPENAI_MODEL` defaults to `gpt-4o-mini` and may incur charges. The Edge Function verifies the caller’s Supabase session, restricts request/response schemas, filters sensitive schedule lines, limits provider calls and returns a safe unavailable response on failure. Transient provider errors (408/500/502/503/504) and network failures retry once after one second; quota and authentication errors are not retried. The provider deadline is 30 seconds total and Flutter waits up to 45 seconds for the gateway, including retry and startup time.

`supabase/migrations/20261212090000_hybrid_travel_mappings_and_cache.sql` creates `kerala_stations`, `travel_doctors`, `travel_location_aliases`, `travel_doctor_aliases`, and `travel_ai_reviews`. RLS follows the existing authenticated workspace policy. The station dataset is bundled locally so routing and verification do not depend on an AI call or network access. See [Kerala station data](kerala-stations.md) for source and limitations.

## Fallback and caching

If AI is unavailable, times out, returns invalid JSON, or is over quota, deterministic planning and validation continue. The exact fallback message is shown only when automatic validation passed:

> Travel plan generated successfully. Automatic validation completed. AI review currently unavailable.

AI review requires a signed-in staff session. If it says **Sign in to enable AI review**, use **Sign in** on the dashboard or **Overview → Cloud sync**, then retry **Verify with AI**. The app retries automatically after sign-in when automatic review is enabled. For a timeout or temporary Gemini outage, wait about a minute before manually retrying; automatic validation still works. Other safe diagnostics distinguish quota, timeout, key access, model availability and service errors without exposing provider keys or response bodies. Successful automatic reviews are cached locally and, when authenticated, in the shared workspace cache. Navigation, filters, copying and unchanged plans do not trigger a new provider call; tapping **Verify with AI** explicitly requests a fresh review. A known scheduling conflict is included in the AI review instructions. An empty AI response for a plan with automatic errors is shown as a warning, not a pass; it is not cached and is never presented as an automatic validation result. Confirmed mappings are persisted locally and synchronized when the authenticated session is available; pending offline writes and deletions are retried.

If a failure persists, tap **Verify with AI** once, then **Copy AI diagnostics** and share the copied text. A Supabase project owner can also open **Edge Functions → travel-ai → Logs** and look for the copied request ID or the time of the attempt. The gateway logs only fixed fields (request ID, action, status, safe code, stage, attempts, provider status and elapsed time); it never logs keys, tokens, plan contents or raw provider messages. A failure before the function runs, such as a platform or network error, may not appear in function logs. The connected Supabase tools do not provide a log-reading endpoint.

## Tests

```bash
flutter test
node --experimental-strip-types --test supabase/functions/travel-ai/index.test.mjs
python tool/generate_stations.py
```

Flutter tests cover routing, import parsing, doctor/location suggestions, duplicate imports, deterministic corrections, alias persistence, cache behavior and dashboard fallback. Edge tests cover auth, invalid requests and JSON, incorrect station/doctor suggestions, provider failure and sensitive-data filtering.
