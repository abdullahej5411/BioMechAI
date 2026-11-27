# BioMechAI: Clinical Biomechanics and AI-Powered Fitness Platform

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![React](https://img.shields.io/badge/React-18.x-61DAFB?logo=react&logoColor=black)](https://react.dev)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.x-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![PyTorch](https://img.shields.io/badge/PyTorch-PoseC3D-EE4C2C?logo=pytorch&logoColor=white)](https://pytorch.org)
[![FastAPI](https://img.shields.io/badge/FastAPI-Backend-009688?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![Firebase](https://img.shields.io/badge/Firebase-Auth%20%7C%20Firestore%20%7C%20Storage-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

BioMechAI is an end-to-end, multi-platform personal fitness trainer and clinical injury prevention system. It integrates high-speed on-device computer vision at 30 frames per second, deep 3D spatiotemporal action recognition, deterministic biomechanical kinematics, smart anthropometric body scanning, and real-time bi-directional coach-athlete pairing.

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

* Edge Computing and High-Speed Vision: Processes camera frames on-device at 30 frames per second using Google ML Kit, generating 33 full-body 3D skeletal landmark coordinates in real time.
* Deep Spatiotemporal Action Recognition: Deploys a PoseC3D (SlowOnly-R50) 3D convolutional neural network utilizing skeletal heatmap volumes for robust exercise identification.
* Deterministic Biomechanical Kinematics: Calculates clinical metrics in real time, including the Frontal Plane Projection Angle (FPPA) for dynamic knee valgus prevention and the McGill lumbar spine stability standard.
* Isometric Hold Timer Engine: Decoupled hold-duration tracking that accumulates valid duration strictly while posture conforms to clinical tolerance angles (150° to 195° core line).
* Smart Anthropometric Body Scanner: Monocular camera state machine with dynamic distance guidance, computing Shoulder Width, Hip Width, Torso Length, and Arm Span in centimeters.
* Bi-directional Coach-Athlete Pairing: Two-way invitation and authorization workflow allowing remote trainers to inspect rep-by-rep kinematic execution, form scores, and dispatch targeted feedback.

---

## The Nine Core Modules

| Module | Core Functionality | Technologies Used |
| :--- | :--- | :--- |
| 1. Authentication and Security | Role-based routing (athlete vs trainer), email verification enforcement, and session reload protection. | Firebase Authentication |
| 2. Real-Time 3D Pose Detection | 30 FPS camera frame extraction, 33 3D skeletal landmark tracking, and user distance guidance. | Google ML Kit Pose Detection |
| 3. Exercise Recognition | 30+ frame sliding window inference sending 4D landmarks (`[x, y, z, likelihood]`) and source frame dimensions (`width`, `height`) to REST (`POST /classify`) with confidence-margin gating (`0.35` min / `0.28` with `>= 0.08` lead) and anti-phase kinematic fallback heuristics. | PoseC3D v11, PyTorch, FastAPI |
| 4. Repetition State Machine | Closed 4-stage state machine (UPRIGHT to DESCENDING to BOTTOM to ASCENDING to COMPLETED) and McGill hold timer. | Pure Dart State Engine |
| 5. Biomechanical Form Feedback | Sagittal depth, knee valgus alignment, chest-to-floor depth, elbow flare, and core sag checks across 7 exercises. | Kinesiological Vector Math |
| 6. Body Scanner and Transformation | Monocular anthropometric measurement scanner, BMI gauges, Devine ideal weight, and historical charts. | ML Kit, Flutter CustomPainters |
| 7. Clinical Injury Prevention | Real-time alerts for dynamic knee valgus (FPPA < 165°), lumbar compression, and shoulder impingement (> 65°). | Clinical Biomechanics |
| 8. Real-Time Voice Coach | Audio coaching engine with priority scheduling, debouncing cooldowns, and watchdog timers. | flutter_tts |
| 9. Coach Dashboard Sync | Real-time workout telemetry synchronization, two-way coach pairing, and clinical PDF report generation. | Cloud Firestore, pdf, share_plus |

---

## Clinical Biomechanics and Kinesiology Standards

BioMechAI implements published peer-reviewed kinesiological formulas:

### 1. Frontal Plane Projection Angle (FPPA)
Reference: *Munro, Herrington, and Comfort (2012)*

$$\text{FPPA} = \arccos\left(\frac{\mathbf{v}_{\text{hip-knee}} \cdot \mathbf{v}_{\text{ankle-knee}}}{\|\mathbf{v}_{\text{hip-knee}}\| \|\mathbf{v}_{\text{ankle-knee}}\|}\right)$$

* Clinical Significance: Evaluates dynamic knee valgus during loaded lower-limb movements (squats, lunges).
* Threshold: An angle below 165° indicates excessive knee valgus, triggering immediate visual alerts and voice feedback to prevent anterior cruciate ligament (ACL) strain.

### 2. Lumbar Spine Stability Line
Reference: *McGill (2010)*

* Clinical Significance: Assesses sagittal trunk alignment during isometric plank holds and dynamic movements.
* Threshold: The collinearity vector between shoulder, hip, and ankle joints must remain within 150° and 195°. Deviations exceeding 10% identify pelvic sag or hyperextension, pausing rep accumulation and triggering posture correction prompts.

### 3. Elbow Flare Impingement Angle

* Clinical Significance: Measures the angle formed between the humerus and the torso in the transverse plane during upper-body pressing movements.
* Threshold: An angle exceeding 65° during push-up execution indicates subacromial impingement risk, prompting form correction.

---

## Technology Stack

### Mobile Application (lib/)
* Framework: Flutter 3.x (Dart 3.x)
* Computer Vision: Google ML Kit Pose Detection (Android native camera bridge)
* Audio Engine: flutter_tts Priority Queue
* Document Generation: Pure Dart vector PDF engine and share_plus
* Local Persistence: shared_preferences

### Web Dashboard (web_dashboard/)
* Framework: React 18 with TypeScript 5
* Build Tooling: Vite 8 with Hot Module Replacement
* Design System: Custom glassmorphic dark interface
* Icons: Lucide React
* Hosting: Firebase Hosting (biomechai-fitness.web.app)

### AI Backend ([`biomechai_model`](https://github.com/abdullahej5411/biomechai_model))
* Framework: FastAPI (Python 3.10+)
* Model Architecture: PoseC3D v11 SlowOnly-R50 3D-CNN with Aspect-Aware Kinematic Posture Gate
* Communication Protocols: WebSocket (`/ws/stream`) and HTTP REST (`POST /classify` with 4D landmarks + source frame dimensions)

### Cloud Infrastructure
* Database: Cloud Firestore (Production security rules covering all hierarchical subcollections)
* Authentication: Firebase Authentication (Email/Password with verification guard)
* Storage: Firebase Cloud Storage (Encrypted profile media and scan records)

---

## Quick Start and Environment Setup

### 1. Prerequisites
* Flutter SDK: >= 3.2.0 < 4.0.0
* Node.js: >= 20.x
* Android SDK: API Level 24+ (Android 7.0+)

### 2. Configure Environment Templates
Initialize the local configuration files from the provided templates:

```bash
# Mobile: Firebase configurations
cp lib/firebase_options.dart.example lib/firebase_options.dart
cp android/app/google-services.json.example android/app/google-services.json

# Web: Dashboard environment variables
cp web_dashboard/.env.example web_dashboard/.env
```

### 3. Running the Mobile Application
```bash
# Install dependencies
flutter pub get

# Static analysis validation (0 errors required)
dart analyze lib/

# Run application on target device
flutter run
```
*(Note: Tap the server configuration button on the login screen to specify your local server IP address or cloud tunnel).*

### 4. Running the Web Dashboard
```bash
cd web_dashboard

# Install packages
npm install

# Start development server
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
├── LICENSE                    # Apache License 2.0
└── pubspec.yaml               # Flutter package dependencies
```

---

## License

Copyright 2026 Muhammad Abdullah

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
