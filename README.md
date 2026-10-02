# BioMechAI — Athlete Mobile Application (Flutter)

> **Semester 8 — Final Evaluation (FYP-II)**  
> **Platform**: Flutter (Android Native, Google ML Kit, Firebase, PyTorch Backend)  
> **Package**: iomechai (com.example.biomechai)  
> **Active Firebase Project**: iomechai-fitness (Project Number 479596177740)  
> **AI Backend Bridge**: FastAPI over Permanent Cloud Tunnel (https://persevere-kindred-tasty.ngrok-free.dev)  
> **Current Semantic APK**: BioMechAI_v2.2_PermanentCloudTunnel.apk

---

## 🏋️ Overview

BioMechAI is an on-device AI-powered personal fitness trainer and clinical injury prevention system. It combines high-speed 30 FPS on-device computer vision with deep spatiotemporal 3D action recognition and deterministic biomechanical kinesiology.

---

## 📱 The 9 FYP Modules in BioMechAI

1. **Module 1: User Registration & Authentication**
   - Firebase Authentication with role-based routing (Athlete vs Trainer).
   - Password reset and secure credential management.
2. **Module 2: Real-time 3D Pose Detection**
   - Google ML Kit Pose Detection on-device, processing live camera feed at 30 FPS with 33 normalized landmark coordinates.
3. **Module 3: Exercise Recognition & Classification**
   - Evaluates a 30-frame sliding window sent via REST (POST /classify) to the PoseC3D SlowOnly-R50 v5 Limb Heatmap model.
   - Fallback to kinematic heuristics ensures zero downtime even in offline environments.
   - Interactive exercise picker allows manual locking for focused training sessions.
4. **Module 4: Real-time Repetition Counting & Form Validation**
   - Closed 4-Stage State Machine (UPRIGHT → DESCENDING → BOTTOM → ASCENDING → COMPLETED).
   - Rejects boundary clipping, occlusion glitches, and partial movements.
5. **Module 5: Posture Correctness & Form Feedback**
   - Real-time kinematic checks across all 7 supported exercises:
     * Squat & Lunge: Depth, sagittal spine alignment.
     * Push-up: Chest-to-floor depth, elbow flare angle.
     * Plank: Core hold elevation and hip sag.
     * Bicep Curl: Upper arm drift and torso swing.
     * High Knees: Hip flexion knee height.
     * Jumping Jacks: Arm abduction and torso stability.
6. **Module 6: Body Measurement & Transformation Tracking**
   - 3-Tab Architecture:
     * **Log**: Weight/height entry, live color-coded BMI gauge, Devine ideal weight formula.
     * **Progress**: Weight history interactive bar charts and delta metrics.
     * **Camera Scan**: MediaPipe pixel-ruler anthropometry measuring Shoulder Width, Hip Width, Torso Length, and Arm Span in cm.
7. **Module 7: Clinical Injury Prevention (All 7 Exercises)**
   - Real-time clinical biomechanics:
     * Dynamic Knee Valgus (Munro et al. 2012 FPPA < 165°) for ACL tear prevention.
     * Lumbar compression risk (Hip Sag > 10% below spine line).
     * Rotator cuff & shoulder impingement (Elbow Flare > 65°).
     * Lumbar hyperextension (McGill 2010 Plank line < 162°).
8. **Module 8: AI Workout Companion with Voice Coaching**
   - Native on-device TTS (lutter_tts) voice coach with priority preemption, debouncing cooldowns (3.5s warnings, 5.0s recovery praise), and a 3.0s watchdog timer.
9. **Module 9: Trainer Dashboard Synchronization**
   - Syncs all completed workout telemetry, rep-by-rep breakdowns, form scores, and injury alerts directly to Firebase Firestore (iomechai-fitness), where trainers inspect athlete performance via the React Web Dashboard.

---

## 🌐 Network Architecture & Zero-Config Connectivity

- **Default Cloud Endpoint**: https://persevere-kindred-tasty.ngrok-free.dev
- **Telemetry WebSocket**: wss://persevere-kindred-tasty.ngrok-free.dev/ws/stream
- **Header**: 'ngrok-skip-browser-warning': 'true'
- **Local Fallback**: An in-app settings dialog enables seamless switching between the cloud tunnel and a local Wi-Fi IP address (e.g. 192.168.1.192:8000).

---

## 🛠️ Building & Running

`ash
# Get dependencies
flutter pub get

# Run on connected Android device
flutter run

# Compile production debug APK
flutter build apk --debug --no-tree-shake-icons
`
