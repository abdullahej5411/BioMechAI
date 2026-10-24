# BioMechAI — Clinical Biomechanics and AI-Powered Fitness Platform

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![React](https://img.shields.io/badge/React-18.x-61DAFB?logo=react&logoColor=black)](https://react.dev)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.x-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PyTorch](https://img.shields.io/badge/PyTorch-PoseC3D-EE4C2C?logo=pytorch&logoColor=white)](https://pytorch.org)
[![FastAPI](https://img.shields.io/badge/FastAPI-Backend-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![Firebase](https://img.shields.io/badge/Firebase-Auth%20%7C%20Firestore%20%7C%20Storage-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

> **Final Year Project (FYP-II Final Evaluation)**  
> **BioMechAI** is a comprehensive, multi-platform personal fitness trainer and clinical injury prevention system. It integrates high-speed on-device computer vision (30 FPS), deep 3D spatiotemporal action recognition (PoseC3D), deterministic kinesiology validation, smart anthropometric body scanning, and real-time bi-directional coach-athlete pairing.

---

## System Architecture

```
                                  +---------------------------------------+
                                  |         ATHLETE MOBILE APP            |
                                  |    (Flutter / Android Native)         |
                                  |  - Camera Stream @ 30 FPS             |
                                  |  - Google ML Kit 33 3D Landmarks      |
                                  |  - 4-Stage Repetition State Machine   |
                                  |  - Munro FPPA Valgus Biomechanics     |
                                  |  - Real-time TTS Voice Coach          |
                                  +-------------------+-------------------+
                                                      |
                                                      | 30-Frame Landmark Window
                                                      v
                                  +---------------------------------------+
                                  |           AI INFERENCE ENGINE         |
                                  |           (FastAPI / PyTorch)         |
                                  |  - PoseC3D SlowOnly-R50 3D-CNN        |
                                  |  - Limb Heatmap Action Recognition    |
                                  |  - Real-time Telemetry Streaming      |
                                  +-------------------+-------------------+
                                                      |
                                                      | Session Telemetry & Sync
                                                      v
                                  +---------------------------------------+
                                  |          CLOUD INFRASTRUCTURE         |
                                  |           (Firebase Backend)          |
                                  |  - Firebase Auth (Role Gatekeeper)    |
                                  |  - Cloud Firestore (Live Data Sync)   |
                                  |  - Cloud Storage (Scan & Media)       |
                                  +-------------------+-------------------+
                                                      |
                                                      | Real-time Telemetry Stream
                                                      v
                                  +---------------------------------------+
                                  |          COACH CLINICAL PORTAL        |
                                  |        (React / Vite / TypeScript)    |
                                  |  - Real-time Athlete Roster           |
                                  |  - Rep-by-Rep Telemetry Inspection    |
                                  |  - Biomechanical Form Scoring         |
                                  |  - Clinical Feedback Dispatch         |
                                  +---------------------------------------+
```

---

## Core Engineering Features

* **Edge Computing and High-Speed Vision**: Runs on-device pose estimation at 30 FPS with Google ML Kit, extracting 33 full-body 3D landmark coordinates in real time.
* **Deep Spatiotemporal Action Recognition**: Employs a PoseC3D (SlowOnly-R50) 3D convolutional neural network using limb heatmap representations for robust exercise identification.
* **Deterministic Biomechanical Kinematics**: Computes clinical metrics including Munro et al. (2012) FPPA for ACL knee valgus risk and McGill (2010) lumbar stability rules.
* **Isometric Hold Engine**: Decoupled continuous hold-timer that integrates valid hold duration only while posture remains clinically aligned (150°–195° core line).
* **Smart Anthropometric Body Scanner**: Monocular height-scaled camera scanning state machine calculating Shoulder Width, Hip Width, Torso Length, and Arm Span in centimeters.
* **Bi-directional Coach Pairing**: Two-way invitation and authorization workflow allowing remote trainers to review workout sessions, inspect form scores, and dispatch targeted feedback.

---

## The Nine Core Modules

| Module | Core Functionality | Technologies Used |
| :--- | :--- | :--- |
| **1. Authentication and Security** | Role-based routing (athlete vs trainer), email verification enforcement, and session reload protection. | Firebase Authentication |
| **2. Real-Time 3D Pose Detection** | 30 FPS camera frame extraction, 33 3D skeletal landmark tracking, and user distance guidance. | Google ML Kit Pose Detection |
| **3. Exercise Recognition** | 30-frame sliding window inference via REST (POST /classify) with kinematic fallback heuristics. | PoseC3D, PyTorch, FastAPI |
| **4. Repetition State Machine** | Closed 4-stage state machine (UPRIGHT to DESCENDING to BOTTOM to ASCENDING to COMPLETED) and McGill hold timer. | Pure Dart State Engine |
| **5. Biomechanical Form Feedback** | Sagittal depth, knee valgus alignment, chest-to-floor depth, elbow flare, and core sag checks across 7 exercises. | Kinesiological Vector Math |
| **6. Body Scanner and Transformation** | Monocular anthropometric measurement scanner, BMI gauges, Devine ideal weight, and historical charts. | ML Kit, Flutter CustomPainters |
| **7. Clinical Injury Prevention** | Real-time alerts for dynamic knee valgus (FPPA < 165°), lumbar compression, and shoulder impingement (> 65°). | Clinical Biomechanics |
| **8. Real-Time Voice Coach** | Audio coaching engine with priority scheduling, debouncing cooldowns, and watchdog timers. | flutter_tts |
| **9. Coach Dashboard Sync** | Real-time workout telemetry synchronization, two-way coach pairing, and clinical PDF report generation. | Cloud Firestore, pdf, share_plus |

---

## Clinical Biomechanics and Kinesiology Standards

BioMechAI implements published peer-reviewed kinesiological formulas:

1. **Frontal Plane Projection Angle (FPPA)** (*Munro et al., 2012*):
   $$\text{FPPA} = \arccos\left(\frac{\mathbf{v}_{\text{hip-knee}} \cdot \mathbf{v}_{\text{ankle-knee}}}{\|\mathbf{v}_{\text{hip-knee}}\| \|\mathbf{v}_{\text{ankle-knee}}\|}\right)$$
   * Threshold: Values below 165° trigger dynamic knee valgus warnings to prevent ACL strain.
2. **Lumbar Spine Stability Line** (*McGill, 2010*):
   * Monitors shoulder-hip-ankle collinearity during plank holds (150° - 195°). Deviations exceeding 10% indicate hip sag or lumbar hyperextension.
3. **Elbow Flare Impingement Angle**:
   * Measures humerus-to-trunk angle during push-ups. Angles exceeding 65° trigger rotator cuff impingement warnings.

---

## Technology Stack and Architecture

### Mobile Application (lib/)
* Framework: Flutter 3.x (Dart 3.x)
* Computer Vision: Google ML Kit Pose Detection (Android native camera bridge)
* Audio: flutter_tts Priority Queue
* Reporting: pdf (pure Dart vector generation) and share_plus
* Local Storage: shared_preferences

### Web Dashboard (web_dashboard/)
* Framework: React 18 with TypeScript 5
* Build System: Vite 8 (Hot Module Replacement)
* Visualization: Lucide Icons, Canvas API, Recharts
* Hosting: Firebase Hosting (biomechai-fitness.web.app)

### AI Backend (server/)
* Framework: FastAPI (Python 3.10+)
* Model: PoseC3D SlowOnly-R50 (3D-CNN on skeletal heatmaps)
* Communications: WebSocket (/ws/stream) and HTTP REST (/classify)

### Cloud Infrastructure
* Database: Cloud Firestore (Permanent security rules with recursive subcollection support)
* Authentication: Firebase Authentication (Email/Password with verification guard)
* Storage: Firebase Cloud Storage (Profile photos and scan telemetry)

---

## Quick Start and Environment Setup

### 1. Prerequisites
* Flutter SDK: >= 3.2.0 < 4.0.0
* Node.js: >= 20.x
* Android SDK: API Level 24+ (Android 7.0+)

### 2. Configure Environment Templates
Before launching, copy the provided environment templates:

```bash
# Mobile: Firebase configurations
cp lib/firebase_options.dart.example lib/firebase_options.dart
cp android/app/google-services.json.example android/app/google-services.json

# Web: Dashboard environment variables
cp web_dashboard/.env.example web_dashboard/.env
```

### 3. Running the Mobile Application
```bash
# Fetch dependencies
flutter pub get

# Static analysis validation (0 errors required)
dart analyze lib/

# Run on connected Android device or emulator
flutter run
```
*(Note: Use the server settings button on the login screen to configure your local IP address or cloud tunnel).*

### 4. Running the Web Dashboard
```bash
cd web_dashboard

# Install packages
npm install

# Start local development server
npm run dev

# Build production bundle
npm run build
```

---

## Project Directory Structure

```
biomechai_flutter_latest/
├── android/                   # Native Android layer (CameraX, Gradle, Manifest)
├── lib/
│   ├── models/                # Typed data models (User, WorkoutSession, RepTelemetry)
│   ├── providers/             # State management controllers
│   ├── screens/               # 12 application screens (Workout, Scan, Profile, Roster)
│   ├── services/              # 10 core services (Pose, Recognition, TTS, PDF, Firebase)
│   ├── utils/                 # Biomechanical math, AppTheme, and constants
│   └── widgets/               # Reusable UI components and Skeleton overlays
├── web_dashboard/             # Coach Clinical Web Portal (React + Vite + TypeScript)
│   ├── src/pages/             # Dashboard, ClientDetails, SessionDetails, Notifications
│   └── src/context/           # Auth and profile state providers
├── firestore.rules            # Production Firestore security rules
├── storage.rules              # Cloud Storage access rules
└── pubspec.yaml               # Flutter package dependencies
```

---

## License and Attribution

Developed as a Final Year Project (FYP) for academic evaluation.  
Licensed under the [MIT License](LICENSE).
