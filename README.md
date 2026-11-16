# Life Lense

A fully offline, voice-first Android assistant for blind and low-vision people, in
**English and Urdu**. Every feature runs on the phone: the release build has no
`INTERNET` permission at all.

| | |
|---|---|
| ![Home, English](test/goldens/home_en.png) | ![Home, Urdu](test/goldens/home_ur.png) |

## What it does

Eleven modes, all with the same gestures:

| Mode | Tap | Double tap |
|---|---|---|
| **Explore** | describe the whole scene | pause/resume live object announcements |
| **Obstacle alerts** | is the path clear? | pause/resume |
| **Read text** (English and Urdu) | photo + read the page in reading order | quick live reading of short English signs |
| **Currency** (PKR notes) | count all notes in view + total | add the note to a running total |
| **Color & clothing** | color at the center | describe a garment, outfit matching |
| **People** | who is here | save a new person |
| **My objects** | find a saved object (beeps speed up when closer) | save a new object |
| **Places** | where am I | save this spot as a landmark |
| **Calls** | call a contact by name | call back the last person |
| **Emergency** | SOS: 5 s countdown, SMS with GPS location, then a call | read medical info aloud |
| **Activity log** | latest entries | today's summary |

**Gestures, anywhere on the screen:** swipe left/right to change mode; tap and double
tap for the mode's two actions; press and hold for a voice command; swipe up to repeat,
swipe down to stop speech; shake hard three times for SOS. The same actions are on
large buttons at the bottom of the screen. With TalkBack on, extra buttons appear for
changing mode and repeating.

**Voice commands** work in English, Urdu script and Roman Urdu, mixed freely:
"what's in front of me", "read this", "how much money is this", "find my keys",
"call Ahmed", "take me to the kitchen", "help me" /
"سامنے کیا ہے"، "یہ پڑھو"، "کتنے پیسے ہیں"، "میری چابی ڈھونڈو"، "احمد کو کال کرو"، "مجھے کچن لے چلو"، "بچاؤ" /
"ahmed ko call karo", "kitne paise hain". Say "Urdu" / "English" (or "اردو" / "انگریزی")
to switch language at any time, or use the language button at the top of the screen.

## What's new in 1.1

- **Redesigned interface**: dark, high-contrast design with one teal accent, large touch
  targets, a mode strip, a camera view that draws what the models see (for sighted
  helpers), a status block in large type, and a bottom control bar. There is a
  settings screen and a first-run setup flow. Urdu uses Noto Nastaliq and right-to-left
  layout.
- **Full Urdu support**: every prompt, hint, result and screen text in Urdu; Urdu and
  Roman Urdu voice commands; Urdu speech recognition (`ur-PK`); Urdu voice output with an
  automatic English voice for English text (and the other way round); contacts saved in
  English found from names spoken in Urdu (transliteration plus consonant matching);
  **offline Urdu OCR** with Tesseract; Urdu SOS text messages; Urdu time and date.
- **All permissions at first launch, required**: after choosing a language, one screen
  lists and explains every permission and asks for all of them together (tap anywhere).
  The app does not start until all are granted, and stops again if one is revoked
  later.
- **Obstacle detection fixed and improved** (see below).
- **End-to-end fixes**: activity events store the place they happened, so "where did I
  leave my keys" works in both languages; welcome speech and language choice no longer
  race; one shared accelerometer stream; many smaller fixes.

### Obstacle detection: what was wrong and what changed

The old distance estimate used only the height of the detected box. With the phone held
at chest height, a close, low obstacle (a chair one meter away) is cut off by the bottom
of the frame, so its box is short and the app thought it was **far away** and filtered it
out. Close obstacles, the ones that matter, were missed.

The new estimator (`lib/core/vision/geometry.dart`) combines:
1. **ground contact**: the bottom of the box, the phone's tilt from the accelerometer and
   the phone height give the distance along the floor;
2. **apparent height** when the whole object is visible;
3. for objects **cut off by the frame**, the top edge and upper bounds from the frame
   bottom.

Alerts also now use a **walking corridor in meters** (0.9 m wide) instead of a fixed
band of the image, **track hazards across frames** (no alert from a single-frame false
detection unless the object is very close), add an **approach speed** ("coming closer"),
say **"Path clear"** after a warning, and warn when the **camera is covered or too dark**
or the phone points at the floor or the sky. The phone height can be set in Settings.

In a simulation with realistic errors (`dart run tools/sim_distance.dart`), objects
truly closer than 1.5 m were reported as close **95.4%** of the time, against **49.1%**
before, with no far objects reported as close by either estimator. Median error at
0.75 m fell from 0.74 m to 0.19 m.

## Build and run

### Requirements

- Flutter 3.47 or newer (Dart 3.13+): <https://docs.flutter.dev/get-started/install>
- Android SDK with platform 36/37 and build-tools 36 (Android Studio installs them)
- JDK 17 (`flutter config --jdk-dir=<path>` if Flutter picks another one)
- Internet access **for the build only** (Gradle downloads dependencies, including
  Tesseract from JitPack). The app itself never uses the network.

Check the setup with `flutter doctor`, and accept the Android licenses once with
`flutter doctor --android-licenses`.

### Steps

```bash
git clone <this repo> life-lense && cd life-lense
flutter pub get
flutter test                                  # 140 unit and screen tests
flutter build apk --release --split-per-abi   # one APK per CPU type
```

The APKs are in `build/app/outputs/flutter-apk/`:

| File | For |
|---|---|
| `app-arm64-v8a-release.apk` | almost every phone from the last 6+ years (**use this one**) |
| `app-armeabi-v7a-release.apk` | older 32-bit phones |
| `app-x86_64-release.apk` | emulators |

`flutter build apk --release` (without `--split-per-abi`) makes one larger APK that runs
everywhere. To run straight on a connected phone: `flutter run --release`.

### Installing the APK on a phone

1. Copy the APK to the phone (USB, Bluetooth or any file transfer) or run
   `adb install -r app-arm64-v8a-release.apk`.
2. Open it and allow "Install unknown apps" for the file manager when asked.
3. Android 8.0 or newer is required.

### First launch

1. **Choose a language**: tap the top half of the screen for English, the bottom half for
   Urdu (this is also spoken).
2. **Allow all permissions**: tap anywhere and choose *Allow* in each dialog: camera,
   microphone, contacts, phone, SMS, location, notifications, and "display over other
   apps" (a settings screen: turn on the switch for Life Lense and go back). A sighted
   helper can do this step. The app starts only when all are granted.
3. A short spoken tutorial plays.
4. Optional: for incoming-call announcements, make Life Lense the default phone app
   (Settings > Default phone app, or say "set up calls").

**For Urdu**, the phone needs an Urdu text-to-speech voice: *Settings > Text-to-speech >
Google > Install voice data > Urdu (Pakistan)*. The app tells you if it is missing.
Urdu speech recognition uses Google's recognizer. **For offline English voice commands**,
install the offline English speech pack (*Settings > Google > Voice > Offline speech
recognition*, varies by phone).

### Signing for distribution

Release builds are signed with the debug key so they install directly. Before publishing
on a store, create a keystore and set `signingConfig` in `android/app/build.gradle.kts`.

## How each feature works offline

| Feature | On-device technology |
|---|---|
| Objects, obstacles | YOLO11n (COCO, 80 classes), TFLite, 320 px; pose-aware distance (`geometry.dart`), hazard tracker |
| Currency | your fine-tuned YOLO11n PKR model, TFLite at 416 px (validation mAP@50 0.978, mAP@50-95 0.900) |
| Scene description | YOLO11n objects + ML Kit image labeling + light level + dominant color + text presence |
| Text, English | ML Kit text recognition (bundled Latin model), full-resolution still photo, reading order, framing hints |
| Text, Urdu | Tesseract 4 (Tesseract4Android) with the `urd` LSTM model (1.4 MB), run next to ML Kit; the script found wins |
| Color / clothing | CIELAB nearest-color naming (47 names, English and Urdu), k-means, outfit rules, saved garments via embeddings |
| People | ML Kit face detection + MobileFaceNet 192-d embeddings, cosine matching with margin |
| My objects / places | MediaPipe MobileNetV3 image embedder (1024-d), several reference shots per item |
| Navigation | accelerometer step detector + tilt-compensated compass; routes recorded by walking once |
| Speech | Android TTS (English and Urdu voices, chosen per utterance from its script); `speech_to_text` with `en_US` / `ur_PK` |
| SOS | GPS (no data needed) + SMS via `SmsManager` + phone call; message in the app language |
| Storage | one local SQLite DB: settings, activity log, embeddings, routes |

## Project layout

```
lib/
  main.dart
  shell/        app_controller.dart   startup (language > permissions > app), modes, gestures, voice routing
                permissions.dart      the permission gate
                home_screen.dart      main UI, camera overlay, call screen
                setup_screen.dart     language choice and permission screens
                settings_screen.dart  settings
                theme.dart            design tokens, fonts, buttons
  core/         i18n.dart             tr('English', 'اردو'), Urdu normalization, transliteration
                commands.dart         English / Urdu / Roman Urdu command parser
                settings.dart, cues.dart
    camera/ speech/ storage/ nav/ (pose.dart: phone tilt)
    vision/     geometry.dart (distance), detection.dart, labels.dart, labels_ur.dart, ...
  modules/      one file per mode; calls/ holds the call assistant
android/app/src/main/kotlin/com/blindassist/app/
                UrduOcr.kt (Tesseract), DeviceChannel.kt, CallInService.kt, OverlayChipService.kt, ...
assets/         models/ (TFLite), tessdata/urd.traineddata, fonts/ (Figtree, Noto Nastaliq Urdu)
test/           unit tests; ui_screens_test.dart renders screenshots to test/goldens/
tools/          export_models.py, sim_distance.dart (distance simulation), make_icon.py
paper/          ACM HEALTH manuscript draft (LaTeX)
```

## Limitations and what to test on a device

- Not yet tested on a phone in this version: it was compiled, unit tested and rendered
  in screen tests. Check camera orientation, performance on low-end phones, and tune
  `PeopleModule.matchThreshold` (0.62), `ObjectsModule.threshold` (0.68) and
  `PlacesModule.landmarkThreshold` (0.70) with real users.
- Obstacle alerts only see common COCO object classes, not walls, steps, holes, glass or
  overhanging branches. They are an aid next to a cane, not a replacement. A monocular
  depth model would be the next step.
- Urdu OCR (Tesseract) handles clear printed Naskh well and Nastaliq less well; it is
  slower than English reading (a few seconds per page).
- Urdu speech recognition and the Urdu voice depend on Google's speech services on the
  phone; few phones have an offline Urdu recognizer.
- Step counting and compass headings drift; routes are guidance, not precise positioning.
- **Licensing**: YOLO11 weights and anything fine-tuned from them (including the PKR
  model) are AGPL-3.0 under Ultralytics' terms unless you hold an Ultralytics Enterprise
  licence. Tesseract and the embedders are Apache-2.0; ML Kit falls under Google's ML Kit
  terms; the fonts are under the SIL Open Font License.
