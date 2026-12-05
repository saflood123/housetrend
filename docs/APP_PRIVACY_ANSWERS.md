# App Privacy answers — HouseTrend

> For App Store Connect → App Privacy. "Collect" means transmitted off the
> device. Two key facts:
> - **Apple Health vitals** (steps, heart rate, HRV, VO₂ max, body composition,
>   blood pressure) are read and displayed **on-device only** and are never
>   transmitted, so they are NOT "collected" and are not declared below.
> - **Home/finance data** (properties, insurance, cashflow, tasks) syncs only
>   to the user's own **private CloudKit database** (Apple's iCloud), which the
>   developer cannot access — treated the same as on-device data, like Apple's
>   own Notes/Reminders apps, and not declared below.
>
> What *is* transmitted goes only to our own AWS backend (sign-in, the friends
> feed, and push notifications) — never to data brokers, never for ads.

## Tracking
- **Do you use data to track users?** → **No.**
  (No ads, no analytics SDKs, no cross-app/website tracking. Matches
  `NSPrivacyTracking = false` in the privacy manifest.)

## Data types — what to declare

All of the below are **Linked to the user's identity** (tied to their account),
used only for **App Functionality**, and **not** used for tracking.

| Category | Specific type | Why we collect it |
|---|---|---|
| Contact Info | **Email Address** | Account identity from Sign in with Apple; lets friends find you. |
| Identifiers | **User ID** | The stable Apple user ID — your account key on our backend. |
| Identifiers | **Device ID** | APNs push token, so friends' interactions and reminders can notify you. |
| Health & Fitness | **Fitness** | Workouts and gym sessions you log are backed up and shared in the friends feed (if you enable sharing). |
| User Content | **Other User Content** | Display name and other items you explicitly choose to share with friends. |

### Not declared (and why)
- **Health** (heart rate, HRV, VO₂ max, body mass, blood pressure, etc. from
  HealthKit) — read for on-device display only; never transmitted, so not
  "collected."
- **Financial Info** (properties, insurance, cashflow, tasks) — syncs only to
  the user's own private CloudKit container; not accessible to us.
- **Purchases / Financial Info (payment)** — no in-app purchases or
  subscriptions exist in this app.
- **Location, Browsing History, Search History, Contacts, Diagnostics** — not collected.

## Per-type questionnaire answers (repeat for each declared type)
1. **Is this data collected?** → Yes
2. **Is it linked to the user's identity?** → Yes
3. **Is it used for tracking?** → No
4. **Purposes** → **App Functionality** only (do NOT tick Analytics, Advertising,
   Product Personalisation, or Third-Party Advertising).
