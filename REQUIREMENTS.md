# MVP requirements captured

## People and purpose

Internal travel-planning tool for authorized staff managing train tickets for doctors attending monthly camps operated by Karunya Hrudayalaya and Swizton Medcare.

## Stations

- Tirur: `TIR` (default trip origin and return point)
- Thrissur / Atreya Hospital: `TCR`
- Trivandrum / SP Medifort: `TVC`

## Itinerary calculation

For every doctor's visits, sorted chronologically:

1. Begin a trip at TIR.
2. Add a rail ticket leg when the next camp is at a different station.
3. Consecutive-day camps are linked in date order, in either direction.
4. After the last camp in a trip, add a return leg to TIR.
5. If a doctor's next camp is more than one day later, close the previous trip with its return to TIR and start the later trip from TIR.
6. Generated routes and suggested travel dates can be reviewed/edited by staff.

Examples:

- Thrissur Dec 3 → Trivandrum Dec 4: `TIR → TCR`, `TCR → TVC`, `TVC → TIR`.
- Trivandrum Dec 21 → Thrissur Dec 22: `TIR → TVC`, `TVC → TCR`, `TCR → TIR`.
- Thrissur Dec 3 → Trivandrum Dec 6: `TIR → TCR`, `TCR → TIR`, `TIR → TVC`, `TVC → TIR`.

## Tour-plan input

- Paste monthly text plan.
- Parse doctor names, camp dates, and city.
- Show parsed visits for human review before use.
- Allow visit edits/additions/removal in the app.

## Ticket workflow

- Every generated rail leg starts as pending.
- Staff can mark it booked or revert it to pending.
- Travel date is editable; camp date is not assumed to equal the actual train departure date.
- Daily notifications should list any still-pending tickets until they are marked booked.
- Manager and staff devices must share the same plan and booking status (cloud sync).

## Out of scope for first version

- Booking rail tickets automatically.
- Storing passenger ID documents or medical/patient information.
- Reading PNRs or connecting to IRCTC.
