# BioMechAI — Athlete Mobile Application (Flutter)

> **Semester 8 — Final Evaluation (FYP-II Final Defense)**  
> **Platform**: Flutter (Android Native, Google ML Kit, Firebase, PyTorch Backend)  
> **Package**: `biomechai` (`com.example.biomechai`)  
> **Active Firebase Project**: `biomechai-fitness` (Cloud Firestore, Authentication, Cloud Storage)  
> **AI Backend Bridge**: FastAPI over Cloud / Local Tunnel (Configurable in-app)  
> **Current Production APK**: `BioMechAI_v2.7_PlankHoldTimer.apk` (~98.1 MB)

---

## 🚀 Quick Start & Environment Setup

Before running the application, set up your local configuration templates:

```bash
# 1. Setup Firebase Flutter configuration
cp lib/firebase_options.dart.example lib/firebase_options.dart

# 2. Setup Android Google Services configuration
cp android/app/google-services.json.example android/app/google-services.json

# 3. Setup Web Dashboard environment
cp web_dashboard/.env.example web_dashboard/.env
```

To run the Flutter app:
```bash
flutter pub get
flutter run
```
*(You can connect to your AI backend by tapping the server icon on the login screen and entering your local IP or cloud tunnel).*

---

## 🏋️ Overview

BioMechAI is an on-device AI-powered personal fitness trainer and clinical injury prevention system. It combines high-speed 30 FPS on-device computer vision with deep spatiotemporal 3D action recognition, deterministic biomechanical kinesiology, smart anthropometric body scanning, and real-time coach-athlete pairing.

---

## 📱 The 9 Official FYP Modules in BioMechAI

1. **Module 1: User Registration, Authentication & Email Gatekeeper**
   - Firebase Authentication with role-based routing (Athlete `user` vs Coach `trainer`).
   - **Mandatory Email Verification (v2.6)**: Dispatches native Google verification links on sign-up, enforces sign-out until verified, and blocks unverified logins with interactive resend action.
   - Auto-login reload protection prevents session bypassing.
2. **Module 2: Real-time 3D Pose Detection**
   - Google ML Kit Pose Detection on-device, processing live camera frames at 30 FPS with 33 normalized landmark coordinates.
3. **Module 3: Exercise Recognition & Classification**
   - Evaluates a 30-frame sliding window sent via REST (`POST /classify`) to the PoseC3D SlowOnly-R50 v5 Limb Heatmap model (Top-1: 53.38%, Top-5: 91.22%).
   - Offline fallback to kinematic heuristics ensures zero downtime.
   - Interactive exercise picker allows manual locking for focused training sessions.
4. **Module 4: Real-time Repetition Counting & Form Validation**
   - Closed 4-Stage State Machine (`UPRIGHT` → `DESCENDING` → `BOTTOM` → `ASCENDING` → `COMPLETED`) for dynamic movements.
   - **Isometric Hold Timer Engine (v2.7)**: Decoupled Plank from repetition counting. Continuously integrates hold seconds only while posture meets McGill clinical standards (150°–195° body line), auto-pausing on form breaks and resuming upon correction.
   - Rejects boundary clipping, occlusion glitches, and partial movements.
5. **Module 5: Posture Correctness & Form Feedback**
   - Real-time kinematic checks across all 7 supported exercises:
     * Squat & Lunge: Sagittal depth, knee valgus alignment.
     * Push-up: Chest-to-floor depth, elbow flare angle.
     * Plank: Core hold elevation and hip sag.
     * Bicep Curl: Upper arm drift and torso swing.
     * High Knees: Hip flexion knee height.
     * Jumping Jacks: Arm abduction and torso stability.
6. **Module 6: Body Measurement, Transformation Tracking & Smart Scanner**
   - 3-Tab Architecture:
     * **Log**: Weight/height entry, live color-coded BMI gauge, Devine ideal weight formula.
     * **Progress**: Weight history interactive bar charts and delta metrics.
     * **Smart Camera Scanner (v2.3)**: 5-phase live stream state machine with real-time distance guidance (span fraction $0.65 - 0.85$ ideal zone). Genuine monocular height-scaled anthropometry calculating Shoulder Width, Hip Width, Torso Length, and Arm Span in cm.
     * **Option C Assessment PDF Export (v2.4)**: On-device clinical PDF generator (`PdfReportService`) with native Android sharing via `share_plus`.
7. **Module 7: Clinical Injury Prevention (All 7 Exercises)**
   - Real-time clinical biomechanics:
     * Dynamic Knee Valgus (Munro et al. 2012 FPPA < 165°) for ACL tear prevention.
     * Lumbar compression risk (Hip Sag > 10% below spine line).
     * Rotator cuff & shoulder impingement (Elbow Flare > 65°).
     * Lumbar hyperextension (McGill 2010 Plank line < 162°).
8. **Module 8: AI Workout Companion with Voice Coaching**
   - Native on-device TTS (`flutter_tts`) voice coach with priority preemption, debouncing cooldowns (3.5s warnings, 5.0s recovery praise), and a 3.0s watchdog timer.
9. **Module 9: Trainer Dashboard Synchronization & Two-Way Pairing**
   - Syncs all completed workout telemetry, rep-by-rep breakdowns, form scores, and injury alerts directly to Firebase Firestore (`biomechai-fitness`).
   - **Two-Way Coach-Athlete Pairing (v2.5)**: Coach invites athlete by email on Web; athlete receives real-time invitation cards on Mobile (`home_screen.dart`, `profile_screen.dart`) with interactive **[Accept]** and **[Decline]** buttons.
   - Athlete Sovereignty: Athletes can disconnect from coaches anytime, returning to independent self-guided training mode.

---

## 🛠️ Complete Directory of Mobile Services (`lib/services/`)

1. **`server_config.dart`**: Dynamic backend routing engine. Supports cloud tunnels, hosted servers, and local Wi-Fi fallback.
2. **`firebase_service.dart`**: Cloud persistence, mandatory verification on registration, sign-in gatekeeper, workout session storage, and rep records.
3. **`exercise_recognition_service.dart`**: HTTP REST client for PoseC3D inference with `POST /classify` and `T = 0.50` thresholding.
4. **`websocket_stream_service.dart`**: High-speed real-time telemetry streaming 33 landmarks over WSS.
5. **`pose_detection_service.dart`**: Google ML Kit 30 FPS camera frame processing and distance guidance.
6. **`form_validation_service.dart`**: Deterministic biomechanical physics, 4-stage rep state machine, and Munro FPPA valgus rules.
7. **`voice_coaching_service.dart`**: Priority audio engine using `flutter_tts`.
8. **`pdf_report_service.dart`**: Pure Dart vector PDF report generation with native sharing via `share_plus`.
9. **`notification_service.dart`**: Listens for coach feedback in Firestore and triggers Android OS notifications.
10. **`video_recording_service.dart`**: Workout video capture and local cache management.

---

## 🌐 Network Architecture & Dynamic Connectivity

- **Default Endpoint**: Configurable via in-app dialog (defaults to `10.0.2.2:8000` for Android emulator or your LAN IP / cloud tunnel).
- **Telemetry WebSocket**: `ws://<server-ip>:8000/ws/stream` or `wss://<cloud-tunnel>/ws/stream`
- **Header**: `'ngrok-skip-browser-warning': 'true'` (automatically attached when using tunnel providers)
- **Local Fallback**: An in-app settings dialog enables seamless switching between any cloud tunnel and local Wi-Fi IP address (e.g. `192.168.1.100:8000`).

---

## 🚀 Building & Running

```bash
# Get dependencies
flutter pub get

# Static Analysis Certification (Must pass with 0 errors)
dart analyze lib/

# Compile production APK
flutter build apk --debug
```
