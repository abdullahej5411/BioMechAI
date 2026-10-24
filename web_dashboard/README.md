# BioMechAI — Coach and Clinical Web Portal

[![React](https://img.shields.io/badge/React-18.x-61DAFB?logo=react&logoColor=black)](https://react.dev)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.x-3178C6?logo=typescript&logoColor=white)](https://www.typescriptlang.org)
[![Vite](https://img.shields.io/badge/Vite-8.x-646CFF?logo=vite&logoColor=white)](https://vitejs.dev)
[![Firebase](https://img.shields.io/badge/Firebase-Hosting%20%7C%20Firestore-FFCA28?logo=firebase&logoColor=black)](https://firebase.google.com)

The BioMechAI Web Dashboard is the dedicated portal for trainers, physical therapists, and sports clinicians to monitor assigned athletes, review workout telemetry, inspect rep-by-rep biomechanical execution, and dispatch clinical feedback in real time.

Live Production URL: https://biomechai-fitness.web.app

---

## Key Features

* Athlete Roster Management: Search athletes by email, dispatch coaching invitations, accept/decline client connections, and manage active training rosters.
* Rep-by-Rep Telemetry Inspection: Deep dive into completed workout sessions with granular kinematic breakdown (joint angles, rep durations, form scores, and injury flags).
* Biomechanical Risk Alerts: Real-time visual flags for dynamic knee valgus (Munro FPPA < 165°), spinal sag, and rotator cuff impingement.
* Clinical Feedback Dispatch: Send timestamped coach notes and recommendations directly to the athlete's mobile application.
* Anthropometric Transformation Charts: Track longitudinal changes in athlete weight, BMI, shoulder width, hip width, and arm span.

---

## Technology Stack

* UI Framework: React 18 with TypeScript 5
* Build Tooling: Vite 8 with Hot Module Replacement (HMR)
* Styling: Vanilla CSS with glassmorphic dark-mode design system
* Icons: Lucide React
* Cloud Backend: Cloud Firestore (Real-time listeners), Firebase Authentication, and Firebase Hosting

---

## Development and Deployment

### 1. Environment Setup
Create a local .env file from the provided template:

```bash
cp .env.example .env
```

Ensure your .env contains your Firebase project configuration:
```env
VITE_FIREBASE_API_KEY=your_api_key
VITE_FIREBASE_AUTH_DOMAIN=your_project.firebaseapp.com
VITE_FIREBASE_PROJECT_ID=your_project_id
VITE_FIREBASE_STORAGE_BUCKET=your_project.firebasestorage.app
VITE_FIREBASE_MESSAGING_SENDER_ID=your_sender_id
VITE_FIREBASE_APP_ID=your_app_id
```

### 2. Run Locally
```bash
npm install
npm run dev
```

### 3. Build for Production
```bash
npm run build
```

The production bundle will be generated in the dist/ directory, optimized for deployment to Firebase Hosting.
