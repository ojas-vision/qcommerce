# Push notifications with Firebase

Ojas sends push notifications ("Your order is on the way", "New order", …) through **Firebase Cloud Messaging (FCM)**. It is free, and it is what most Android and iOS apps use.

Without Firebase, everything still works: the bell, the inbox and the live banners. Pushes to a closed app are then only written to the API log as `[MOCK PUSH]`.

You need two files from Firebase:

| File | Goes to | Used by | Secret? |
|---|---|---|---|
| `google-services.json` | `mobile/android/app/google-services.json` | The Android app: so it can get a push token | No, it ends up inside the APK. It is still kept out of git so each developer uses their own project. |
| Service-account key (`.json`) | `backend/secrets/firebase-service-account.json` | The API: so it is allowed to send pushes | **Yes.** Anyone with it can send pushes as your app. Never commit, email or paste it. |

Both paths are in `.gitignore`.

## 1. Create the project

1. Go to https://console.firebase.google.com and sign in with a Google account.
2. **Create a project**, name it `Ojas`. Google Analytics is not needed; you can turn it off.

## 2. Add the Android app → `google-services.json`

1. On the project home, click the **Android** icon (*Add app*).
2. **Android package name:** `app.ojas.ojas`. It must match exactly (it is the `applicationId` in `mobile/android/app/build.gradle`).
3. Nickname `Ojas`. Leave SHA-1 empty. **Register app**.
4. **Download `google-services.json`** and save it as `mobile/android/app/google-services.json`.
5. Skip the "Add Firebase SDK" steps; the project already has them. The Google services Gradle plugin is applied automatically when that file exists.

## 3. Server key → `firebase-service-account.json`

1. ⚙️ **Project settings → Service accounts → Generate new private key → Generate key**.
2. Save the downloaded file as `backend/secrets/firebase-service-account.json`.
3. In **Project settings → Cloud Messaging**, check that **Firebase Cloud Messaging API (V1)** is *Enabled*.

## 4. Run and test

1. Restart the API. Its log should say `Firebase push notifications are on`.
2. Build and install the APK:
   ```powershell
   cd mobile
   flutter build apk --release --dart-define=API_BASE_URL=http://<your-PC-IP>:5116
   ```
3. Open the app and sign in. On Android 13 and newer, tap **Allow** when it asks about notifications.
4. Tap the 🔔 bell → ⋮ → **Send me a test notification**, then close the app. The notification should arrive within a few seconds.
5. Real flow: sign in as the customer on the phone, close the app, and accept that customer's order in the web console. "✅ Order accepted" appears on the phone.

## How it works

- After sign-in, the app asks Firebase for this phone's **token** and registers it with `PUT /api/notifications/devices`. On sign-out it unregisters it, so a shared phone stops getting the last user's notifications.
- When an order changes, `OrderAlerts` decides who to tell. `NotificationService` saves each notification, sends it live over SignalR, and queues a push.
- `PushWorker` sends the queue in the background through the Firebase Admin SDK. Tokens Firebase reports as dead (app uninstalled) are deleted.
- Tapping a push opens the app on that order (`openNotification` in `mobile/lib/main.dart`).

## Hosting on Render

Render has no file for the key. Instead, in the Render dashboard → **ojas-api → Environment**, add `Firebase__CredentialsJson` and paste the **whole contents** of the service-account JSON as its value. The API reads that when it has no key file.

## iOS

iOS push also needs an Apple Developer account ($99/year), an APNs key uploaded to Firebase, and a Mac to build. The code is ready for it, but `_setUpPush` in `mobile/lib/core/notifications.dart` only turns push on for Android today.
