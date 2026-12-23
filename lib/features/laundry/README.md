# Laundry feature guide

Owner: Ben Dziri Sabaa. Everything belonging to this feature is in:

| Folder | Contents |
|---|---|
| `lib/features/laundry/` | Screens, translations, Firebase access |
| `laundry_api/` | Small server for Stripe payments and Brevo messages |
| `test/laundry/` | Tests |

## 1. Where the data is stored

Cloud Firestore stores **collections** (like tables) of **documents** (like rows).
There is nothing to create by hand: a collection appears the first time the app
writes to it. Laundry uses the same Firebase project and the same top level as
the team's `missions`, `drivers` and `incidents`.

| Collection | Contents |
|---|---|
| `laundry_items` | Requests, with their articles and care labels |
| `laundry_events` | History of every status change |
| `laundry_services`, `laundry_tariffs` | Services and prices |
| `laundry_pricing` | Confirmed amount of each request (administrator and company only) |
| `laundry_complaints`, `laundry_complaint_photos` | Complaints and photos |
| `laundry_passes` | Secret code of each QR pass (its resident only) |
| `laundry_ratings` | Stars and comments left after delivery |
| `laundry_profiles` | Name, language and notification choices |
| `laundry_payments`, `laundry_notifications` | Written only by `laundry_api` |

Accounts are the team's own `users` collection. To view the data, open the
[Firebase console](https://console.firebase.google.com), project
`residry-f6dbc`, then **Firestore Database > Data**.

## 2. Publish the security rules (once, with the team)

Until this is done, Firebase refuses all laundry data.

1. Tell the team: the rules file is shared by everyone.
2. In **Firestore Database > Rules**, copy the current rules as a backup.
3. Paste all of `firebase/laundry.rules` just before the last two `}`.
   Do not remove anything.
4. Click **Publish**, and add the same block to `firestore.rules` in the
   repository, so that a later deployment does not erase it.

When `laundry.rules` changes, replace the old block (from `LAUNDRY` to
`END OF LAUNDRY`) with the new one and publish again.

## 3. Run the feature

```
flutter pub get
flutter run -t lib/features/laundry/laundry_dev_main.dart
```

This opens Laundry alone. Sign in, then stop and run again. Use an Android
device: the project's Firebase options are only configured for Android.

- An administrator cannot be created at sign-up. In the console, open
  `users`, choose a test account and set `role` to `Administrateur`.
- A resident appears in the administrator's list after opening Laundry once.
- First steps: the administrator adds a tariff, the resident creates a request,
  the administrator confirms its price.
- `lib/main.dart` turns on App Check. If a debug build is refused there,
  register its debug token in **App Check > Apps** in the console.

### QR pass, ratings and loyalty

- **QR pass:** the resident opens **Pass** and the driver taps **Scan a pass**.
  Firebase compares the scanned code with the secret one, so a scan cannot be
  faked. **Mark as delivered** still works without a scan, and is recorded as
  not verified. Scanning uses the `mobile_scanner` package.
- **Ratings:** one rating per delivered request, never edited afterwards.
- **Loyalty:** ten delivered washes give one free wash. The resident asks for it
  on a new request and the administrator grants it. The number is
  `washesPerReward` in `domain/services/loyalty_service.dart`.

## 4. Where to put the API keys

All secret keys go in **one file: `laundry_api/.env`**. Git ignores it. Never put
a key in Dart code, in `.env.example`, or in a message to the group. If a key is
ever published, revoke it immediately and create another.

1. Copy `laundry_api/.env.example` and name the copy `.env`.
2. Fill in the values:

| Setting | Where to find it |
|---|---|
| `GOOGLE_APPLICATION_CREDENTIALS` | Firebase console > Project settings > Service accounts > Generate new private key. Save the file **outside** the project and write its full path here. It gives full access to the team's database. |
| `STRIPE_SECRET_KEY` | Stripe, in test mode > Developers > API keys (`sk_test_...`). Live keys are refused. |
| `LAUNDRY_TND_TO_EUR_RATE` | Euros for one dinar, for example `0.30`. Stripe cannot charge dinars. Choose the current rate. |
| `LAUNDRY_PUBLIC_URL` | `http://10.0.2.2:8090` for the Android emulator |
| `STRIPE_WEBHOOK_SECRET` | Optional locally. Printed by `stripe listen --forward-to localhost:8090/api/laundry/stripe/webhook` |
| `BREVO_API_KEY` | Brevo > SMTP & API > API keys |
| `BREVO_SENDER_EMAIL` | An address verified in Brevo > Senders |
| `BREVO_SMS_SENDER` | Leave empty to disable SMS, which cost credits |

3. Start the server (Node.js 20.6 or later):

```
cd laundry_api
npm install
npm run build
npm start
```

`http://localhost:8090/api/laundry/capabilities` shows what is configured.

4. Give the app the server's address, which is not a secret:

```
flutter run -t lib/features/laundry/laundry_dev_main.dart --dart-define=LAUNDRY_API_URL=http://10.0.2.2:8090
```

In IntelliJ, put the `--dart-define=...` part in **Run > Edit Configurations >
Additional run args**. On a real phone, replace `10.0.2.2` with the computer's
Wi-Fi address, in both places.

Test card: `4242 4242 4242 4242`, any future date, any CVC. Without this server
the app works normally, without payments, emails or SMS.

## 5. Link Laundry from the other home screens

The administrator screen already opens Laundry. The owners of the resident,
driver and company screens can add a button with:

```dart
import 'package:ttttttteee/features/laundry/presentation/laundry_page.dart';

Navigator.of(context).push(
  MaterialPageRoute(builder: (_) => const LaundryPage()),
);
```

`LaundryPage` opens the correct space for the signed-in account. Use
`LaundryPage(showAppBar: false)` inside a screen that already has an app bar.

## 6. Tests

```
flutter test test/laundry
cd laundry_api && npm test
```

## 7. Known limits

- The language button changes Laundry only, not the rest of the app.
- The date and time pickers stay in English.
- Data from the old local SQLite version is not transferred.
- Payments are test payments only.
