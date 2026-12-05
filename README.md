# Bouba - iOS app

SwiftUI, iOS 26 (Liquid Glass), backed by the Supabase project `bouba`.

## Run
1. Install Xcode 26 from the App Store.
2. Open `Bouba.xcodeproj`, pick an iPhone simulator, press ⌘R.
   (To run on a real device, set your Team under Signing & Capabilities.)
3. Sign in with a test number: +1 555-555-0101 through 0110, code `111111`.
   Real numbers need Twilio set up under the project's Phone provider.

## What's in it
- **Sign-in**: a phone number and a texted code, then your name.
  After that, "I have a pet" (a profile setup that's mostly taps: species, name and photo, age and size, starter routine, vet, and an optional invite) or "I'm caring for a pet" (your invites, then swipe through "Meet <pet>").
- **Activity**: the pet's photo (opens the pets drawer), a date pill that opens a month calendar, ⚠️ emergency info, then the day's routine sorted by time.
  Swipe sideways to change days; swipe in from the left edge for your pets.
  One tap completes a task; a toast then offers a note.
  A task's sheet lets you say "I'll do it" so nobody doubles up, and shows its recent history.
  Owners add, edit and delete tasks, including from the orange + beside the tab bar. A task repeats daily, weekly or once, and can be marked time sensitive.
  Everyone's changes show up live.
- **Pet profile**: about, must-not-eat, vet and medical, and the care team.
  Owners edit all of it, invite people by phone number (then text them), change roles and remove people; anyone can leave.
- **Me**: your name and photo, your pets, invites, light or dark appearance, sign out, delete account.
- **Debug panel**: swipe in from the right edge to switch between the new and old Activity header and turn the tab bar's + on or off.

Not built yet, and hidden until the backend models them: history posts and check-ins, notifications, photos and quick answers on completions, sitter dates and permissions, home access, emergency contacts, scanning care notes, and task amounts.

## Structure
```
Bouba/App         App entry, root (launch, sign-in or app), tabs, Allo font + colors
Bouba/Backend     The only code that talks to Supabase: sign-in, reads, one call per write, photos, live changes
Bouba/Models      AppStore (loaded data, instant changes that roll back if refused) and labels for PetCareCore's types
Bouba/Activity    Activity screen, header calendar, task cards, task detail/editor/note sheets
Bouba/Pet         Pet profile, edit, invite, care team member, pets drawer, leave or delete
Bouba/Me          Profile, pets, invites, sign out, delete account
Bouba/Onboarding  Welcome, phone sign-in, name, create pet, invites + meet the pet
Bouba/Shared      Reusable components, emergency sheet, edge swipes, date range calendar
Bouba/Debug       The debug panel
Bouba/Fonts       AlloVariable.ttf (registered at launch)
```

## Data model
The planned backend schema is `supabase/migrations/0001_data_model.sql`: people, pets, their relations (owner or sitter, invited or joined), daily care tasks and each task's occurrence on a day. It is the source of truth.
`Packages/PetCareCore` is a standalone Swift package with structs that mirror those tables column for column, and the values derived from them. Run its tests with `swift test --package-path Packages/PetCareCore`.
The app uses PetCareCore's types directly, so what it decodes is exactly what the tables hold.

## Backend
The backend is the Supabase project `bouba` (the dev project).
`supabase/migrations/0002_backend.sql` adds everything on top of the tables:
- **Sign-in**: phone sign-in through Supabase Auth. The first confirmed sign-in links to the person with that number (someone already invited) or creates one.
- **Reads**: the app selects the tables directly. Row Level Security limits each person to their own pets, and an invited person sees only `my_invites()` until they accept.
- **Writes**: the app cannot write tables. Every change is one function, called with `rpc()`: `create_pet`, `update_pet`, `delete_pet`, `invite`, `accept_invite`, `set_role`, `remove_member`, `create_task`, `update_task`, `delete_task`, `claim`, `release`, `complete`, `set_completion_note`, `undo_completion`, `update_profile` and `delete_account`. Each checks who is calling, keeps the rules the tables cannot (a pet always has a joined owner, completions are never for a future day), and fails with a short code such as `last_owner`.
- **Photos**: a private `photos` bucket, with files at `pets/<pet id>/…` (owners write, the team reads) and `people/<person id>/…` (you write, people who can see you read).
- **Live updates**: Realtime is on for `pets`, `pet_relations`, `care_tasks` and `task_occurrences`.

`supabase/migrations/0003_task_schedule.sql` lets a task repeat daily, weekly (on one weekday) or once (on one day), and marks it time sensitive. Claims and completions are refused with `not_scheduled` on a day the task doesn't happen. Its new function parameters have defaults, so builds from before it keep working.

To change it, add a migration and push it: `supabase link --project-ref qlubjvzgxsgffqrkqrns` once, then `supabase db push`.
