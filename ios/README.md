# Orrery for iPhone and iPad

A small app around the live site, <https://hello-orrery.web.app>, built like the Orbit and Comet apps. Changes to the site show up in it by themselves. It adds:

- **Reminders** for expiry dates and home upkeep, at most one a day. They are off until you turn them on in **Settings**, under **Orrery on this iPhone** (or iPad). Tapping one opens Urgent.
- **Google sign-in** through Safari's own sheet, because Google refuses it inside an app.
- **Backups and cutouts** open the share sheet, so you can save them to Files or Photos.

Your things stay in your Firebase account, or on the device if you aren't signed in.

## Put it on a device

You need a Mac with Xcode 15 or newer, signed in with an Apple Account. A free one is enough.

1. Plug in the iPhone or iPad, unlock it, and tap **Trust** if it asks.
2. In Terminal on the Mac, run `bash install.sh` in this folder.
3. If iOS asks for Developer Mode, turn it on in Settings, Privacy & Security.

With a free account the app opens for 7 days. Running the same file again renews it, and nothing is lost. If notifications are allowed, a reminder comes the day before. Apple allows 3 such apps on a device at a time, so Orbit, Comet and Orrery fill it.

## The files

| File | What it does |
| --- | --- |
| `Orrery/OrreryPage.swift` | Shows the site and answers what the page asks for |
| `Orrery/Reminders.swift` | Hands reminders to iOS |
| `Orrery/bridge.js` | Runs in the page: works out the reminders and adds the part in Settings |
| `../public/app-signin.html` | The page that opens for Google sign-in |
| `tests/bridge.test.js` | Checks `bridge.js` with the web app in Chromium |

`bridge.js` uses `getAllExpiringEntries`, `upkeepList`, `openUrgent` and `#module-settings` from `public/index.html`. Renaming one there turns off that part here.
