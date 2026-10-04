# BioMechAI — Complete Project Overview

> **Final Year Project (FYP)**  
> AI-powered personal fitness trainer: Flutter mobile + React web dashboard + FastAPI PyTorch PoseC3D server + Firebase (biomechai-fitness).

---

## Table of Contents

1. Project Identity
2. High-Level Architecture
3. Released APK Analysis
4. Root-Level Files
5. Flutter Mobile App (lib/)
   - 5.1 Entry Point main.dart
   - 5.2 App Theme & Routes
   - 5.3 Screens (12 total)
   - 5.4 Services (6 files)
   - 5.5 Providers — State Management
   - 5.6 Data Models (10 files)
   - 5.7 Widgets (8 files)
   - 5.8 Firebase Options
6. Android Native Layer (android/)
7. Python ML Server (server/)
8. Model Training Pipeline (model_training/)
9. React Web Dashboard (web_dashboard/)
10. Firebase Configuration
11. Supported Platforms
12. All Dependencies (pubspec.yaml)
13. State Management Flow
14. Firestore Database Schema
15. AI and ML Pipeline End to End
16. Exercise Recognition Logic
17. Form Validation Logic
18. Rep Counting Logic
19. Notification System
20. Skeleton Overlay Rendering
21. User Roles System
22. Known Issues and Notes

---

## 1. Project Identity

| Field            | Value                                                    |
|------------------|----------------------------------------------------------|
| App Name         | BioMechAI                                                |
| Package Name     | biomechai (Dart) / com.example.biomechai (Android)       |
| Version          | 1.0.0+1                                                  |
| Flutter SDK      | >=3.2.0 <4.0.0                                           |
| Project Type     | Final Year Project (FYP)                                 |
| Firebase Project | biomechai-fitness (Project Number: 479596177740)         |
| ML Server URL    | https://persevere-kindred-tasty.ngrok-free.dev (FastAPI) |
| Active Model     | PoseC3D v5 Limb Heatmaps (best_acc_top1_epoch_10.pth)    |
| Baseline APK     | BioMechAI_v2.2_PermanentCloudTunnel.apk                  |
| Dart SDK         | >=3.2.0 <4.0.0                                           |

---

## 2. High-Level Architecture

```
+------------------------------------------------------+
|           USER MOBILE APP (Flutter/Android)          |
|  Camera -> ML Kit Pose Detection (on-device)         |
|  Pose Landmarks -> Exercise Recognition Service      |
|    +-- Local Heuristics (primary, fast path)         |
|    +-- FastAPI PoseC3D v5 Limb Heatmap ML API     |
|  Form Validation Service -> Rep Counter -> Firebase  |
+------------------------------------------------------+
              | Firestore Writes (sessions, reps, blocks)
              v
+------------------------------------------------------+
|             FIREBASE (BaaS)                          |
|  Authentication | Firestore | Storage | Messaging    |
+------------------------------------------------------+
              | Firestore Reads
              v
+------------------------------------------------------+
|    TRAINER WEB DASHBOARD (React + Vite + TS)        |
|  Client list | Session/rep analysis | Direct feedback|
+------------------------------------------------------+

+------------------------------------------------------+
|   FASTAPI PYTORCH SERVER (PoseC3D v5 Limb Heatmaps)          |
|  POST /classify -> RandomForest classification       |
|  GET  /health   -> Health check                      |
+------------------------------------------------------+
```

---

## 3. Released APK Analysis

| Property     | Value                                                    |
|--------------|----------------------------------------------------------|
| File         | build/app/outputs/flutter-apk/app-release.apk            |
| File Size    | ~99.5 MB (99,458,297 bytes exactly)                      |
| Build Date   | August 26, 2026 at 10:43 PM                             |
| Build Type   | Release (SIGNED WITH DEBUG KEYS — not production ready!) |
| Min SDK      | 21 (Android 5.0 Lollipop)                               |
| App ID       | com.example.biomechai                                    |
| Architecture | Multi-ABI: ARM64 + ARM32 via Flutter                    |

**Why 99.5 MB?**  
- Flutter engine: ~15 MB  
- Google ML Kit Pose Detection base model: ~8-12 MB  
- MediaPipe native libraries  
- All Dart AOT-compiled code  
- Firebase SDK native components  
- assets/icon.png: 574 KB  

---

## 4. Root-Level Files

| File / Directory               | Purpose                                                   |
|--------------------------------|-----------------------------------------------------------|
| pubspec.yaml (1,037 bytes)     | Flutter manifest — dependencies, assets, version         |
| pubspec.lock (34,003 bytes)    | Locked dependency tree (many transitive deps)            |
| firebase.json (561 bytes)      | FlutterFire CLI Firebase integration config              |
| storage.rules (169 bytes)      | Firebase Storage security rules                          |
| analysis_options.yaml          | Dart/Flutter lint rules (flutter_lints)                  |
| .metadata (1,751 bytes)        | Flutter project metadata, SDK channel, migration history |
| .flutter-plugins-dependencies  | Flutter plugin dependency graph (18,926 bytes)           |
| README.md (3,309 bytes)        | Project summary, features, architecture overview         |
| CLAUDE.md                      | This file — complete deep-dive documentation             |
| .gitignore (748 bytes)         | Standard Flutter .gitignore                              |
| lib/                           | All Flutter Dart source code                             |
| android/                       | Android native project                                   |
| ios/                           | iOS native project (configured, not primary)             |
| linux/ macos/ windows/ web/    | Other Flutter platform targets (configured, not primary) |
| assets/icon.png (574,948 bytes)| App icon used for launcher and splash screen             |
| build/                         | Build outputs directory (includes released APK)          |
| model_training/                | Python offline ML model training pipeline                |
| server/                        | FastAPI backend bridge (PoseC3D v5 in biomechai_model/backend)       |
| web_dashboard/                 | React TypeScript trainer dashboard (Firebase Hosting)    |

---

## 5. Flutter Mobile App — lib/

### 5.1 Entry Point — lib/main.dart (58 lines)

- main() is async; calls WidgetsFlutterBinding.ensureInitialized() then Firebase.initializeApp()
- MultiProvider injects: AuthProvider + WorkoutProvider globally
- MaterialApp: title='BioMechAI', theme=AppTheme.darkTheme, debugBanner=false
- initialRoute = AppRoutes.splash ('/')

Named Routes:

| AppRoutes constant  | Route String    | Widget                  |
|---------------------|-----------------|-------------------------|
| splash              | /               | SplashScreen            |
| login               | /login          | LoginScreen             |
| register            | /register       | RegisterScreen          |
| home                | /home           | HomeScreen              |
| workout             | /workout        | WorkoutScreen           |
| history             | /history        | HistoryScreen           |
| profile             | /profile        | ProfileScreen           |
| trainer             | /trainer        | TrainerDashboardScreen  |
| notifications       | /notifications  | NotificationsScreen     |
| forgotPassword      | /forgot-password| ForgotPasswordScreen    |


---

### 5.2 App Theme & Routes — lib/utils/app_theme.dart (93 lines)

#### Color Palette (GitHub Dark-inspired)

| Name     | Hex       | Usage                       |
|----------|-----------|-----------------------------|
| bg       | #060D1A   | Scaffold background         |
| card     | #0D1117   | Card background             |
| card2    | #161B22   | Input fill / secondary card |
| border   | #21262D   | Border color                |
| text     | #E6EDF3   | Primary text                |
| muted    | #8B949E   | Secondary/subtitle text     |
| blue     | #58A6FF   | Primary accent / buttons    |
| blueDark | #1E40AF   | Gradient end for buttons    |
| green    | #3FB950   | Valid/success states        |
| yellow   | #D29922   | Warning states              |
| red      | #F85149   | Error/invalid/end session   |
| purple   | #BC8CFF   | Weight stat chip            |
| orange   | #F0883E   | Today's stat box            |

#### ThemeData Configuration
- Brightness: dark; scaffoldBackgroundColor: bg; primaryColor: blue
- ColorScheme.dark: primary=blue, secondary=green, surface=card, error=red
- TextTheme: bodyLarge/bodyMedium/titleLarge all in text color
- AppBarTheme: bg color, 0 elevation, text-colored icons/title
- CardThemeData: card color, 16px radius, 1px border in border color
- InputDecorationTheme: filled with card2, 12px radius; focused border in blue
- ElevatedButtonTheme: blue bg, 12px radius, 16px vertical padding, bold text

#### AppRoutes (static const String constants)
All 10 route strings declared here. Also has: AppRoutes.schedule = '/schedule' (defined but no widget registered).

---

### 5.3 Screens — lib/screens/ (13 files)

#### SplashScreen — splash_screen.dart (96 lines)
- FadeTransition (2s, Curves.easeIn) showing circular logo with blue glow
- _checkAuth(): waits 2 seconds then routes:
  - Authenticated + role=='trainer' -> /trainer
  - Authenticated (user) -> /home
  - Not authenticated -> /login

#### LoginScreen — login_screen.dart (~5.8 KB)
- Email + password with show/hide toggle
- AuthProvider.login() -> navigates to /home or /trainer by role
- Links: /forgot-password and /register

#### RegisterScreen — register_screen.dart (~8.4 KB)
- Fields: name, email, password, confirm password, height (cm), weight (kg), age
- Dropdowns: fitnessGoal [Weight Loss, Muscle Gain, Endurance, Flexibility], role [user, trainer]
- BMI auto-calculated: weight / (height/100)^2
- Password confirm validation + show/hide toggle

#### ForgotPasswordScreen — forgot_password_screen.dart (~6.6 KB)
- Email -> AuthProvider.resetPassword() -> Firebase sends reset email

#### HomeScreen — home_screen.dart (214 lines)
- Loads up to 365 sessions from Firestore on initState()
- NotificationService.initialize() called via addPostFrameCallback
- Three stat boxes: Today's Sessions (orange), Total Workouts (blue), Avg Score (green)
- MiniCalendar: dots on workout dates; tap -> HistoryScreen(filterDate)
- "Start Workout" full-width blue gradient button -> /workout
- Recommended exercises by fitness goal:
  - Weight Loss -> Jumping Jack, High Knees, Squat
  - Muscle Gain -> Squat, Push-Up, Bicep Curl
  - Endurance -> High Knees, Jumping Jack, Plank
  - Flexibility -> Lunge, Plank, Squat
  - Default -> Squat, Push-Up, Plank
- Recent Sessions: last 5 SessionCards; pull-to-refresh

#### WorkoutScreen — workout_screen.dart (462 lines) [CORE FEATURE]
Full-camera real-time AI workout tracking.

Key state:
- CameraController? _cameraController
- PoseDetectionService _poseService (ML Kit)
- ExerciseRecognitionService _recognitionService (identifies exercise)
- FormValidationService _validationService (form quality)
- RepCounterService _repCounter (angle state machine)
- SkeletonMode _skeletonMode: detecting / valid / invalid
- bool _isDetectingNewExercise
- double _currentWeight (from WeightInputSheet)
- String _feedback (real-time form message)
- ExerciseBlock? _currentExerciseBlock
- bool _isFrontCamera, _isSwitchingCamera

Flow:
1. initState() -> services -> _initCamera() -> WeightInputSheet
2. Camera streams -> _handleCameraImage() -> processFrame()
3. If poses: _processPoses()
4. Detection phase: detectFirstRep() until confirmed
5. Tracking phase: validate form, count reps, detect 5s idle = exercise change
6. _endSession() -> WorkoutProvider.endSession() -> Firestore save

Camera setup: ResolutionPreset.max, no audio, Android: NV21, iOS: BGRA8888, front camera default

UI Stack (5 layers):
1. Full-screen camera preview (aspect-ratio corrected)
2. SkeletonPainter overlay
3. Top: close | exercise name chip | camera switch + FormScoreRing
4. Top-right: MM:SS timer (red pill)
5. Bottom panel: Valid Reps / Total Reps / Weight chips + feedback box + End Session button

Primary angle mapping (for rep counting):
- Squat/Lunge/High Knees: hip->knee->ankle
- Push-Up/Bicep Curl: shoulder->elbow->wrist
- Jumping Jack: hip->shoulder->wrist
- Plank: shoulder->hip->ankle

#### HistoryScreen — history_screen.dart (80 lines)
- Optional filterDate -> filters by exact year/month/day
- Loads up to 50 sessions; SessionCard list -> SessionDetailScreen

#### SessionDetailScreen — session_detail_screen.dart (99 lines)
- FormScoreRing(150) centered; date/time; Duration/ValidReps/TotalReps/Exercises
- If trainerFeedback not null: shows in blue-tinted card

#### ProfileScreen — profile_screen.dart (156 lines)
- Profile photo (CircleAvatar, tap -> ImagePicker -> Storage at profiles/{uid} -> Firestore update)
- Info: Height, Weight, Age, BMI, Goal (non-trainers), Contact (optional), Role
- Sign Out (red outline) -> logout() -> /login

#### NotificationsScreen — notifications_screen.dart (118 lines)
- Title: "Trainer Feedback"; shows sessions with non-null trainerFeedback
- Feedback cards with date, "New Feedback" label, text, session summary

#### TrainerDashboardScreen — trainer_dashboard_screen.dart (52 lines)
- Placeholder for trainer on mobile: message directs to React web dashboard
- Logout in AppBar

#### VideoPlayerScreen — video_player_screen.dart (~6 KB)
- Plays session recordings via video_player package

---

### 5.4 Services — lib/services/ (10 files)

#### PoseDetectionService — pose_detection_service.dart (115 lines)
Google ML Kit wrapper for real-time pose detection.

Config: PoseDetectionModel.base, PoseDetectionMode.stream
landmarkBuffer: Queue<List<Pose>>, max 90 frames (3s at 30FPS)
_isBusy: bool — skips frame if previous still processing
FPS tracker: updated every 1000ms

processFrame(CameraImage, CameraDescription):
- Assembles bytes via WriteBuffer across all image planes
- Creates InputImage with rotation/format/size metadata
- _poseDetector.processImage() -> List<Pose>
- Adds to landmarkBuffer; drops oldest if > 90

jointAngle(a?, b?, c?) -> double?:
- atan2(c-b, a-b) -> degrees (0-180); null if any landmark null

kSkeletonPairs (global const, 16 pairs):
Shoulder-shoulder | L/R shoulder-elbow-wrist | L/R shoulder-hip | Hip-hip |
L/R hip-knee-ankle-heel-footindex

---

#### ExerciseRecognitionService — exercise_recognition_service.dart (326 lines)
Two-path identification: local heuristics first, API fallback.

API: POST https://persevere-kindred-tasty.ngrok-free.dev/classify (45s timeout)

Key state: confirmedExercise, confidence, isApiOffline, exerciseChangeDetected,
           _firstRepDetected, _lastMovementTime

Detection flow:
1. detectFirstRep() called each frame in detection mode
2. When buffer >= 90 frames: run _runLocalHeuristics()
3. If known exercise: use immediately (confidence=0.99)
4. If "Unknown": _triggerClassification() -> sendToAPI()
5. API >= 0.85 confidence: set confirmedExercise
6. API < 0.85 or error: clear buffer, reset _firstRepDetected

_runLocalHeuristics() — iterates 90 frames computing ROM:

| Condition                                                  | Detection    |
|------------------------------------------------------------|--------------|
| Body horizontal + elbow ROM > 50deg                       | Push-Up      |
| Body horizontal + small elbow ROM                         | Plank        |
| Knees straight + arm raise ROM > 30 + max angle > 75     | Jumping Jack |
| Elbow ROM > 40 + knee ROM < 25                            | Bicep Curl   |
| Both hips AND knees flexed                                | Squat        |
| One hip flexed one extended + both knees flexed           | Lunge        |
| High ankle spread ratio (> 0.4)                           | Lunge        |
| One knee/hip flexed asymmetrically OR hip < 110deg        | High Knees   |

collectLandmarks(): normalizes x/width, y/height, z/width; pads to 90 frames
detectExerciseChange(): 5s no movement (via nose presence) -> exerciseChangeDetected=true
pingAPI(): GET /health with 5s timeout — called on reset to warm cold Render server

---

#### FormValidationService — form_validation_service.dart (lines 1-209, 255 total)
Real-time form quality scoring. Same file also contains RepCounterService.

Constructor: takes PoseDetectionService + heightCm
heightAdj = (heightCm - 175) / 175 * 10.0

validate(pose, exercise) -> FormResult {score, isValid, errors, feedback}:
- Start 100.0; deduct per rule; deduct std*1.2 from 8-frame history
- Clamp to 0-100
- isValid = score >= 45 AND !hasHighSeverity

Per-exercise rules:

| Exercise    | Rule                                           | Pts  | High Sev |
|-------------|------------------------------------------------|------|----------|
| Squat       | Knee < 45 or > 180 deg (unsafe)               | -20  | YES      |
| Squat       | Shoulders uneven (>20% image height)           | -10  | No       |
| Lunge       | Min knee < 50deg (overextension)               | -15  | No       |
| Lunge       | Back angle < 130deg (torso lean)               | -15  | No       |
| High Knees  | Hip angle > 130deg (not high enough)           | -10  | No       |
| Push-Up     | Body alignment < 140 or > 220deg               | -25  | YES      |
| Bicep Curl  | Body sway < 155deg (back swing)                | -15  | No       |
| Jumping Jack| Wrist Y-diff > 30% of 1000 (arms uneven)       | -10  | No       |
| Plank       | Alignment < 150deg (hip sag)                   | -25  | YES      |
| Plank       | Alignment > 190deg (hips too high)             | -15  | No       |

Feedback: score>=80 -> "Great [exercise] form!"; score>=45 -> first error; <45 -> "Fix: [error]"

---

#### RepCounterService — form_validation_service.dart (lines 211-254)

State: _state ('up'/'down'), totalReps, validReps, avgScore, repHistory

update(angle, isValid, score, exercise) -> bool (true = rep completed)

Thresholds:

| Exercise               | Down   | Up     | Primary angle          |
|------------------------|--------|--------|------------------------|
| Squat/Lunge/High Knees | 120deg | 150deg | knee (hip-knee-ankle)  |
| Push-Up/Bicep Curl     | 110deg | 140deg | elbow                  |
| Jumping Jack           | 45deg  | 75deg  | arm raise              |
| Plank                  | N/A    | N/A    | returns false (timed)  |

State machine: up ->(angle<down)-> down ->(angle>up)-> up = 1 REP
avgScore = ((prevAvg*(totalReps-1)) + newScore) / totalReps

---

#### NotificationService — notification_service.dart (153 lines)
Singleton. FCM + local notifications + Firestore real-time listener.

Components: FirebaseMessaging, FlutterLocalNotificationsPlugin,
            Firestore listener on last 10 workout_sessions

Init (from HomeScreen.initState() via addPostFrameCallback):
1. FCM permission request
2. Local notifications init (Android: @mipmap/ic_launcher)
3. FirebaseMessaging.onMessage -> local notification
4. authStateChanges -> start/stop Firestore listener

Feedback detection:
- First snapshot: ALL existing feedbacks silently marked as notified
- On modified/added: new trainerFeedback -> both:
  a. System notification (OS tray, channel: biomechai_feedback_channel)
  b. In-app AlertDialog (cyan #00F3FF border)

Duplicate prevention: _notifiedFeedbackIds Set<String> = "${sessionId}-${hashCode}"

---

#### VideoRecordingService — video_recording_service.dart (~1.8 KB)
uploadToFirebase(videoPath, sessionId, userId) -> String? downloadUrl
Optional — used in WorkoutProvider.endSession(videoPath?)

---

#### FirebaseService — firebase_service.dart (164 lines)
Central Firebase layer wrapping FirebaseAuth + FirebaseFirestore.

| Method                              | Action                                         |
|-------------------------------------|------------------------------------------------|
| getCurrentUser()                    | Auth check + Firestore user fetch              |
| login(email, password)              | signInWithEmailAndPassword -> UserModel        |
| register(email, pass, name, ...)    | createUserWithEmailAndPassword + Firestore     |
| logout()                            | signOut()                                      |
| resetPassword(email)                | sendPasswordResetEmail()                       |
| getUserData(uid)                    | Read users/{uid}                               |
| updateLastActive(uid)               | Update lastActiveDate with serverTimestamp     |
| saveWorkoutSession(session)         | Write users/{uid}/workout_sessions/{id}        |
| saveExerciseBlock(uid, sid, block)  | Write .../exercises/ sub-collection           |
| saveRepRecord(uid, sid, rep)        | Write .../reps/ sub-collection                |
| getRecentSessions(uid, {limit})     | Query by sessionDate desc with limit           |


---

### 5.5 Providers — lib/providers/

#### AuthProvider — auth_provider.dart (135 lines)
Extends ChangeNotifier. Global via MultiProvider.

State: _currentUser: UserModel?, _isLoading: bool (init true), _error: String?
Getters: currentUser, isLoading, error, isAuthenticated

Constructor: calls tryAutoLogin() immediately

Methods:
- tryAutoLogin(): checks Firebase session, updates lastActive
- login(email, pass): returns bool; updates lastActive on success
- register(...): creates Firebase account + Firestore doc; returns bool
- logout(): signOut(), _currentUser = null, notifyListeners()
- resetPassword(email): throws on error
- clearError(): _error = null, notifyListeners()
- reloadUser(): re-fetches Firestore user

Error -> friendly message mapping:
- invalid-credential / wrong-password -> "Incorrect email or password."
- user-not-found -> "This email is not registered."
- email-already-in-use -> "This email is already registered."
- weak-password -> "The password provided is too weak."
- invalid-email -> "The email address is badly formatted."

#### WorkoutProvider — workout_provider.dart (140 lines)
Extends ChangeNotifier. Manages active workout session.

State: isSessionActive, elapsedSeconds (Timer.periodic 1s), currentSessionId (UUID v4),
       sessionStartTime, exerciseTimeline: List<ExerciseBlock>,
       currentExerciseReps: List<RepRecord>, isUploading

startSession(): UUID generated, timer started, lists cleared
addExerciseBlock(block): append to exerciseTimeline
addRep(rep): append to currentExerciseReps
clearCurrentReps(): clear currentExerciseReps

endSession(userId, {videoPath?}):
1. Cancel timer
2. Optional video upload to Firebase Storage
3. Compute aggregate: total reps, valid reps, weighted avg form score
4. Create SessionModel -> FirebaseService.saveWorkoutSession()
5. Each ExerciseBlock -> FirebaseService.saveExerciseBlock()
6. Each RepRecord -> FirebaseService.saveRepRecord()
7. Reset all state, isUploading=false

---

### 5.6 Data Models — lib/models/ (10 files)

All use Firestore Timestamp for dates; fromMap() + toMap() methods.

#### UserModel — user_model.dart (90 lines)

| Field           | Type      | Notes                                    |
|----------------|-----------|------------------------------------------|
| uid            | String    | Firebase Auth UID = Firestore doc ID     |
| email          | String    |                                          |
| name           | String    | Full name                                |
| heightCm       | double    |                                          |
| weightKg       | double    |                                          |
| age            | int       |                                          |
| bmi            | double    | weight / (height/100)^2, set at register |
| fitnessGoal    | String    | "Weight Loss", "Muscle Gain", etc.       |
| role           | String    | "user" or "trainer"                      |
| profilePhotoUrl| String?   | Firebase Storage URL                     |
| contactNumber  | String?   | Optional phone                           |
| createdAt      | DateTime  | Timestamp                                |
| streakCount    | int       | Workout streak days (not auto-updated)   |
| lastActiveDate | DateTime? | Updated on every login                   |

Has _parseDouble() and _parseInt() static helpers for safe type coercion.

#### SessionModel — workout_session_model.dart (74 lines)

| Field           | Type         | Notes                             |
|----------------|--------------|-----------------------------------|
| sessionId      | String       | UUID = Firestore document ID      |
| userId         | String       | Owner UID                         |
| startTime      | DateTime     |                                   |
| endTime        | DateTime     |                                   |
| totalDuration  | int          | Seconds                           |
| avgFormScore   | double       | Weighted avg across all reps      |
| totalValidReps | int          | Reps with score >= 45             |
| totalReps      | int          | All reps                          |
| videoUrl       | String?      | Firebase Storage URL              |
| sessionDate    | DateTime     |                                   |
| dayOfWeek      | String       | "Monday", "Tuesday", etc.         |
| exerciseCount  | int          | Distinct exercises                |
| exerciseNames  | List<String> | Exercise names                    |
| trainerFeedback| String?      | Trainer written feedback          |

#### ExerciseBlock — exercise_block.dart (57 lines)
One exercise within a session. Mutable fields updated during session.

| Field          | Type     | Notes                                |
|---------------|----------|--------------------------------------|
| id            | String?  | Firestore doc ID                     |
| exerciseName  | String   | "Squat", "Push-Up", etc.             |
| muscleGroup   | String   | Legs/Chest/Arms/Core/Cardio          |
| category      | String   | Always "Strength" currently          |
| totalReps     | int      | Mutable                              |
| validReps     | int      | Mutable                              |
| avgFormScore  | double   | Mutable rolling average              |
| weightUsed    | double   | kg entered by user                   |
| startTimestamp| DateTime |                                      |
| endTimestamp  | DateTime | Mutable — updated per rep            |

Muscle group mappings: Squat/Lunge->Legs | Push-Up->Chest | Bicep Curl->Arms |
                       Plank->Core | Jumping Jack/High Knees->Cardio

#### RepRecord — rep_record.dart (53 lines)
One rep data point.

| Field          | Type         | Notes                       |
|---------------|--------------|------------------------------|
| id            | String?      | Firestore doc ID            |
| repNumber     | int          | Sequential within exercise  |
| exerciseName  | String       |                             |
| formScore     | double       | Score for this rep          |
| isValid       | bool         | score >= 45                 |
| errorsDetected| List<String> | Form error messages         |
| primaryAngle  | double       | Key joint angle             |
| timestamp     | DateTime     |                             |
| weightUsed    | double       |                             |

#### Recommendation — recommendation.dart (37 lines)

| Field             | Type         | Notes                       |
|------------------|--------------|------------------------------|
| userId            | String       |                             |
| exercises         | List<String> | Recommended exercises       |
| basedOn           | String       | "goal", "history", etc.     |
| generatedAt       | DateTime     |                             |
| approvedByTrainer | bool         |                             |

#### Other models (smaller, supporting roles):
- NotificationModel (~1.2 KB): title, body, timestamp, type — local only
- FormResultModel (~0.5 KB): wraps FormResult data from validation service
- RecognitionResultModel (~0.5 KB): exercise name + confidence
- TrainerClient (~0.8 KB): trainer-client relationship model
- TrainerFeedback (~1.3 KB): feedback entry model (separate from SessionModel.trainerFeedback field)

---

### 5.7 Widgets — lib/widgets/ (8 files)

#### SkeletonPainter — skeleton_painter.dart (88 lines)
CustomPainter for live skeleton overlay on CameraPreview.

SkeletonMode enum: detecting=blue(#58A6FF), valid=green(#3FB950), invalid=red(#F85149)

Rendering:
- Scale: x*(screen_w/img_w), y*(screen_h/img_h)
- Front camera: mirror X -> x = screen_w - x
- 16 bone lines: strokeWidth 2.8 in bone color
- All landmark dots: white fill, radius 4.5
- shouldRepaint(): true when poses or mode changes

#### FormScoreRing — form_score_ring.dart (~1.4 KB)
Circular progress ring (0-100). Colors: green(>=80), yellow(>=45), red(<45).
Sizes: 50 in WorkoutScreen + SessionCard, 150 in SessionDetailScreen.

#### StatChip — stat_chip.dart (~1.5 KB)
Icon + value + label vertical chip. WorkoutScreen: Valid Reps(green), Total Reps(blue), Weight(purple).

#### WeightInputSheet — weight_input_sheet.dart (~3 KB)
Modal bottom sheet. Number input. onSubmit(double weight) callback.
Shown at session start AND on each new exercise detection.

#### SessionCard — session_card.dart (108 lines)
InkWell card. Shows: FormScoreRing(50), date/time, exercise names + reps ratio.
If trainerFeedback present: blue-tinted preview box with feedback icon.

#### MiniCalendar — mini_calendar.dart (~3 KB)
table_calendar package. Dots on workout dates.
onDaySelected(DateTime) -> navigate to HistoryScreen(filterDate).

#### ExerciseTimelineCard — exercise_timeline_card.dart (~2 KB)
Timeline-style card for ExerciseBlock display.

#### RepDetailCard — rep_detail_card.dart (~2.5 KB)
Detailed rep info: form score, errors, primary angle.

---

### 5.8 Firebase Options — lib/firebase_options.dart (~2.7 KB)
Auto-generated by FlutterFire CLI.

| Platform  | App ID                                                |
|-----------|-------------------------------------------------------|
| Android   | 1:479596177740:android:0a310684258003b9fc6836         |
| iOS/macOS | 1:479596177740:ios:f485fe28143b1802fc6836             |
| Web       | 1:479596177740:web:c06be789c2f57541fc6836             |
| Windows   | 1:479596177740:web:22cf33287f82415bfc6836             |

Firebase Project ID: biomechai | Project Number: 479596177740

---

## 6. Android Native Layer — android/

| File                           | Description                            |
|--------------------------------|----------------------------------------|
| app/build.gradle.kts (1,695 B) | Android app build config               |
| app/google-services.json (697B)| Firebase Android config                |
| build.gradle.kts (561 B)       | Root build file                        |
| settings.gradle.kts (950 B)    | Gradle settings                        |
| gradle.properties (320 B)      | Gradle properties                      |
| local.properties (161 B)       | Local SDK paths (not in git)           |

### app/build.gradle.kts Details
- namespace: "com.example.biomechai"
- compileSdk, ndkVersion: flutter values
- isCoreLibraryDesugaringEnabled = true (modern Java APIs on Android < 26)
- sourceCompatibility / targetCompatibility / jvmTarget: VERSION_17
- applicationId: "com.example.biomechai"
- minSdk: flutter.minSdkVersion (effectively 21)
- Release build: SIGNED WITH DEBUG KEYS (signingConfig = debug) — NOT production ready
- Dependency: coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")

Plugins: com.android.application | com.google.gms.google-services | kotlin-android | dev.flutter.flutter-gradle-plugin

---

## 7. Python ML Server — server/

Deployed: https://persevere-kindred-tasty.ngrok-free.dev (Render free tier)

| File                    | Size    | Description                              |
|-------------------------|---------|------------------------------------------|
| server.py               | 6,079 B | Main Flask application (175 lines)       |
| requirements.txt        | 58 B    | flask, flask-cors, numpy, scikit-learn, joblib, gunicorn |
| Procfile                | 26 B    | web: gunicorn server:app                 |
| runtime.txt             | 15 B    | Python version                           |
| train_custom_model.py   | 2,433 B | Custom model training script             |
| test_rf.py              | 1,536 B | Model testing script                     |
| models/fitness_model.pkl| present | Trained RandomForest (21-feature)        |

### server.py Architecture (175 lines)

load_model():
- Loads models/fitness_model.pkl via joblib
- FALLBACK: trains on-the-fly with synthetic data (150 samples x 7 classes)
  Server ALWAYS has a usable model — never fails to start

extract_features(landmarks) — 21 features:
- Input: numpy (90, 33, 3) scaled by 5.0
- std of wrists [15,16] -> 6 features
- std of ankles [27,28] -> 6 features
- std of left hip [23] -> 3 features
- std of left elbow [13] -> 3 features
- std of left knee [25] -> 3 features
- Total: 21 features

Exercise class map: 0=Squat | 1=Push-Up | 2=Jumping Jack | 3=Lunge | 4=Bicep Curl | 5=High Knees | 6=Plank

POST /classify:
- Validates: landmarks field required
- Pad/trim to exactly 90 frames
- Extract 21 features
- Rule-based heuristics FIRST (before ML model):
  - wrist_y_var > max(knee,hip) && >1.0 -> Jumping Jack
  - knee_y_var > hip*1.5 && >0.8 -> High Knees
  - hip>0.5 && knee>0.5: ankle>0.4 -> Lunge else -> Squat
  - elbow>0.5 && wrist<0.5 -> Push-Up
  - else: RandomForest.predict_proba() -> top class
- Returns: {exercise, confidence, top3}

GET /health: {status:"ok", model:"BioMechAI Custom Classifier", loaded:bool, exercises:[...]}

---

## 8. Model Training Pipeline — model_training/

| File                    | Size      | Description                              |
|-------------------------|-----------|------------------------------------------|
| download_videos.py      | 5,732 B   | Downloads exercise videos                |
| extract_landmarks.py    | 3,823 B   | MediaPipe landmark extraction            |
| train_model.py          | 5,763 B   | Trains Random Forest model               |
| pose_landmarker_lite.task| 5,777,746 B| MediaPipe task file                    |
| models/                 | directory | Output: pkl files + confusion_matrix.png |

### extract_landmarks.py (120 lines)
MediaPipe PoseLandmarker offline (.task file). Mode: VIDEO.
FRAMES_PER_CLIP=90 (3s at 30FPS), CLIPS_PER_VIDEO=5 (evenly distributed)

Per video: OpenCV read -> 33 landmarks (x,y,z normalized) per frame
No-person frames: repeat previous frame landmark set
Output: data/landmarks/{exercise}/{video}_clipXX.json
Format: {exercise, landmarks:(90,33,3), frames:90}

### train_model.py (196 lines)
7 classes: squat, pushup, jumping_jack, bicep_curl, lunge, plank, high_knees

50 features per sample:
- 8 joint angle sequences: knee_l/r, elbow_l/r, hip_l/r, shoulder_l/r
- Per sequence x 5 stats (mean,std,min,max,range) = 40 features
- 8 velocity features: mean(abs(diff(sequence))) per angle
- 2 symmetry features: mean(|knee_l - knee_r|), mean(|shoulder_l - shoulder_r|)

Model: RandomForestClassifier(n_estimators=200, max_depth=15, min_samples_leaf=2)
Split: 80/20 stratified | StandardScaler | LabelEncoder | 5-fold CV reported

Output: models/exercise_classifier.pkl + scaler.pkl + label_encoder.pkl + confusion_matrix.png

NOTE: Server uses fitness_model.pkl (21-feature) not exercise_classifier.pkl (50-feature).
Mismatch exists — server primarily uses its own rule-based heuristics.

---

## 9. React Web Dashboard — web_dashboard/

Framework: React 19 + Vite 8 + TypeScript 6 | Styling: TailwindCSS 4 | Deploy: Firebase Hosting

Key dependencies:
- firebase ^12.13.0 (Auth + Firestore)
- framer-motion ^12.40.0 (route animations)
- recharts ^3.8.1 (charts)
- jspdf ^4.2.1 (PDF reports)
- react-calendar ^6.0.1
- lucide-react ^1.16.0 (icons)
- react-router-dom ^7.17.0

Routes (src/App.tsx — 136 lines):

| Path              | Component          | Access    |
|-------------------|--------------------|-----------|
| /auth             | AuthPage           | Public    |
| /forgot-password  | ForgotPasswordPage | Public    |
| /                 | DashboardHome      | Protected |
| /clients          | ClientListPage     | Protected |
| /client/:uid      | ClientDetailPage   | Protected |
| /session/:sessionId| SessionDetailPage | Protected |
| /profile          | ProfilePage        | Protected |
| *                 | Redirect to /      |           |

Auth guard: ProtectedRoute wraps onAuthStateChanged; spinner on loading; /auth if not logged in.
Layout: responsive sidebar (desktop full, mobile slide-in drawer); route transitions via AnimatePresence (x:20->0, 0.3s).

Pages (src/pages/ — 7 files):

| Page               | Size    | Purpose                                               |
|--------------------|---------|-------------------------------------------------------|
| AuthPage.tsx       | ~7.2 KB | Trainer login; Firebase email/password                |
| ForgotPasswordPage | ~5 KB   | Password reset via Firebase                           |
| DashboardHome.tsx  | ~8.1 KB | Overview stats, Recharts analytics, activity calendar |
| ClientListPage.tsx | ~4 KB   | All clients (role=user) from Firestore               |
| ClientDetailPage.tsx| ~7.3 KB| Session history, day-wise, muscle filters, feedback  |
| SessionDetailPage  | ~6.7 KB | Rep-level analysis, form score visualization         |
| ProfilePage.tsx    | ~7.3 KB | Trainer profile view/edit                            |

ClientDetailPage feedback flow:
Trainer types -> saves to workout_sessions/{id}.trainerFeedback in Firestore
-> NotificationService in mobile app detects change in real-time
-> Both OS notification AND in-app dialog fired on client device

Components: Sidebar.tsx (~2.7 KB) — nav links, logo, logout
Firebase: src/firebase.ts (683 B) — exports auth + db (Firestore)

---

## 10. Firebase Configuration

Project: biomechai | Number: 479596177740

Services:
- Firebase Auth: login/register/logout/password reset
- Cloud Firestore: all user data, sessions, exercises, reps
- Firebase Storage: profile photos (profiles/{uid}), session videos
- Firebase Messaging: FCM push infrastructure
- Firebase Hosting: web dashboard deployment

firebase.json contains FlutterFire CLI config for Android + iOS + macOS + Web + Windows.

---

## 11. Supported Platforms

| Platform | Status                | Notes                        |
|----------|-----------------------|------------------------------|
| Android  | PRIMARY (APK Released)| Fully implemented and tested |
| iOS      | Configured            | Firebase config present      |
| Web      | Configured            | Flutter web target           |
| Windows  | Configured            | Flutter Windows target       |
| Linux    | Configured            | Flutter Linux target         |
| macOS    | Configured            | Firebase macOS config present|

---

## 12. All Dependencies — pubspec.yaml

Runtime:

| Package                     | Version   | Purpose                             |
|-----------------------------|-----------|-------------------------------------|
| google_mlkit_pose_detection | ^0.12.0   | On-device pose detection (33 lmks)  |
| camera                      | ^0.11.0+2 | Camera access + image streaming     |
| firebase_core               | ^2.32.0   | Firebase initialization             |
| firebase_auth               | ^4.20.0   | Authentication                      |
| cloud_firestore             | ^4.17.5   | NoSQL database                      |
| firebase_messaging          | ^14.9.4   | FCM push notifications              |
| firebase_storage            | ^11.7.7   | File/image/video storage            |
| provider                    | ^6.1.2    | State management (ChangeNotifier)   |
| fl_chart                    | ^0.68.0   | Charts (partial use in Flutter)     |
| http                        | ^1.2.2    | HTTP to Flask API                   |
| uuid                        | ^4.4.2    | UUID v4 for session IDs             |
| intl                        | ^0.19.0   | Date/time formatting                |
| shared_preferences          | ^2.3.2    | Local key-value storage             |
| permission_handler          | ^11.3.1   | Camera/notification permissions     |
| cupertino_icons             | ^1.0.8    | iOS-style icons                     |
| table_calendar              | ^3.1.2    | Calendar widget (MiniCalendar)      |
| path_provider               | ^2.1.4    | File system paths                   |
| video_player                | ^2.11.1   | Video playback                      |
| flutter_local_notifications | ^18.0.1   | Local OS notifications              |
| image_picker                | ^1.1.2    | Gallery/camera image selection      |

Dev: flutter_lints ^4.0.0, flutter_launcher_icons ^0.14.2

Assets: assets/icon.png (574 KB) — launcher icon + splash

---

## 13. State Management Flow

```
App Start -> AuthProvider.tryAutoLogin()
  |
  +-- Success (_currentUser = UserModel)
  |     SplashScreen._checkAuth() -> route by role
  |       role==trainer -> /trainer (TrainerDashboardScreen)
  |       else -> /home (HomeScreen)
  |
  +-- Failure (_currentUser = null) -> /login

HomeScreen:
  NotificationService.initialize() [first frame]
  Load 365 sessions from Firestore
  Display: stats + calendar + recs + recent sessions

WorkoutScreen:
  WeightInputSheet -> _currentWeight set
  _initCamera() -> CameraController.startImageStream()
    |
    v
  PoseDetectionService.processFrame() [per frame]
    |
    v (poses detected)
  _processPoses()
    |
    +-- [Detecting phase]
    |   ExerciseRecognitionService.detectFirstRep()
    |     -> local heuristics (90 frames)
    |     -> if Unknown: API call (45s timeout)
    |     -> confirmed -> _startExercise()
    |
    +-- [Tracking phase]
        FormValidationService.validate(pose, exercise)
        RepCounterService.update(angle, isValid, score)
          |
          +-- rep completed
          |     WorkoutProvider.addRep(RepRecord)
          |     _updateCurrentExerciseBlock()
          |
          +-- exercise change (5s idle)
                _endCurrentExercise()
                  WorkoutProvider.addExerciseBlock()
                  reset -> detecting -> WeightInputSheet
          |
          +-- End Session button
                WorkoutProvider.endSession(uid)
                  FirebaseService: save session + blocks + reps
                  Navigate back to HomeScreen
```

---

## 14. Firestore Database Schema

```
users/ (collection)
  {uid}/ (document)
    uid, email, name, heightCm, weightKg, age, bmi
    fitnessGoal, role, profilePhotoUrl, contactNumber
    createdAt (Timestamp), streakCount, lastActiveDate (Timestamp)
    |
    workout_sessions/ (subcollection)
      {sessionId}/ (document — UUID)
        sessionId, userId
        startTime, endTime, sessionDate (Timestamps)
        totalDuration (int seconds), dayOfWeek
        avgFormScore, totalValidReps, totalReps
        videoUrl (nullable), exerciseCount
        exerciseNames: List<String>
        trainerFeedback: String? (written by trainer via web dashboard)
        |
        exercises/ (subcollection)
          {exerciseId}/ (document)
            exerciseName, muscleGroup, category
            totalReps, validReps, avgFormScore, weightUsed
            startTimestamp, endTimestamp (Timestamps)
        |
        reps/ (subcollection)
          {repId}/ (document)
            repNumber, exerciseName
            formScore, isValid
            errorsDetected: List<String>
            primaryAngle, timestamp (Timestamp)
            weightUsed
```

Key queries:
- getRecentSessions: workout_sessions orderBy sessionDate DESC LIMIT N
- NotificationService listener: workout_sessions orderBy sessionDate DESC LIMIT 10 (snapshots())
- Trainer feedback: update workout_sessions/{id}.trainerFeedback (web dashboard)

---

## 15. AI and ML Pipeline — End to End

Training (offline):
```
Videos -> extract_landmarks.py (MediaPipe) -> JSON (90,33,3) landmarks
-> train_model.py -> 50 biomechanical features per clip
-> RandomForestClassifier(200 trees, depth 15) -> exercise_classifier.pkl
```

Server Inference (Render):
```
Flutter POST /classify {landmarks:(90,33,3), fps:30}
-> extract_features() -> 21 std-dev features
-> Rule heuristics (primary) -> RF predict_proba() (fallback)
-> {exercise, confidence, top3}
```

On-Device (Flutter, real-time):
```
Camera frame -> ML Kit base model -> 33 landmarks
-> landmarkBuffer (90-frame rolling queue)
-> _runLocalHeuristics() [fast path] -> exercise or "Unknown"
-> "Unknown" -> sendToAPI() [45s timeout, async]
```

Priority: Local heuristics >> API ML model. API only called when heuristics return "Unknown".

---

## 16. Exercise Recognition Logic

Supported exercises (7):

| Exercise    | Muscle Group | Primary Tracking Joint    |
|-------------|-------------|---------------------------|
| Squat       | Legs        | Knee angle (hip-knee-ankle)|
| Lunge       | Legs        | Knee angle               |
| Push-Up     | Chest       | Elbow angle              |
| Bicep Curl  | Arms        | Elbow angle              |
| Plank       | Core        | Shoulder-hip-ankle alignment|
| Jumping Jack| Cardio      | Arm raise angle          |
| High Knees  | Cardio      | Hip flexion angle        |

Detection timeline:
1. Camera runs -> buffering 90 frames (3 seconds)
2. On 90 frames: local heuristics -> if identified -> start immediately
3. If "Unknown" -> API call (async, 45s timeout)
4. API >= 85% confidence -> start tracking
5. API < 85% or error -> clear buffer, restart from step 1
6. During tracking: 5s idle -> exercise change detected
7. On change: save ExerciseBlock, show WeightInputSheet, start new detection

---

## 17. Form Validation Logic

Scoring: start 100, deduct per rule, deduct std*1.2 from 8-frame history, clamp 0-100.
Valid rep: score >= 45 AND no high-severity error.

High-severity (override validity regardless of score):
- Squat: knee < 45 or > 180deg
- Push-Up: body < 140 or > 220deg
- Plank: hip sag < 150deg

Angle consistency: last 8 primary angles tracked -> std dev * 1.2 deducted.
Encourages smooth, controlled movement.

---

## 18. Rep Counting Logic

State machine:
  'up' -> angle < downThresh -> 'down' -> angle > upThresh -> 'up' = 1 REP

Plank exception (time-based, not angle-based):
  secondsHeld = now - startTimestamp
  if secondsHeld > totalReps: totalReps = secondsHeld (reps = seconds)

Running score average:
  avgScore = ((prevAvg * (totalReps-1)) + newScore) / totalReps

---

## 19. Notification System

Trainer -> User flow:
  1. Trainer writes trainerFeedback to Firestore workout_sessions/{id}
  2. NotificationService Firestore listener detects change
  3. Duplicate check via _notifiedFeedbackIds Set<String>
  4. New feedback -> OS notification + in-app AlertDialog (cyan border)

First-snapshot protection: all existing feedbacks silently marked on app open.
Only genuinely NEW feedback (post-app-open) triggers alerts.

FCM: permission requested; onMessage shows local notification.
FCM token NOT saved to Firestore — real-time listener is primary channel.

Android channel: biomechai_feedback_channel | importance=max | priority=high

---

## 20. Skeleton Overlay Rendering

Stack: CameraPreview (Layer 1) + CustomPaint(SkeletonPainter) (Layer 2)

Coordinate pipeline:
1. ML Kit returns landmarks in image pixel space
2. Sensor orientation (90/270) -> swap width/height for imageSize
3. SkeletonPainter: scale x*(screen_w/img_w), y*(screen_h/img_h)
4. Front camera: x = screen_w - x (mirror)

SkeletonMode colors:
- detecting: blue #58A6FF
- valid: green #3FB950
- invalid: red #F85149

Renders: 16 bone lines (strokeWidth 2.8) + all landmark dots (white, radius 4.5)
shouldRepaint(): returns true on pose list or mode change only.

---

## 21. User Roles System

| Role    | Mobile App                           | Web Dashboard               |
|---------|--------------------------------------|-----------------------------|
| user    | Full workout + history + profile     | No access                   |
| trainer | Placeholder screen -> web redirect   | Full trainer dashboard      |

Role set at registration, stored in users/{uid}.role.
Splash screen checks role on every app launch.
TrainerDashboardScreen is minimal — just directs to web dashboard.

---

## 22. Known Issues and Notes

### CRITICAL: APK Not Production-Signed
android/app/build.gradle.kts uses debug signing for release builds.
Must create proper keystore before Play Store / public distribution.

### Placeholder Application ID
com.example.biomechai should be renamed to production reverse-domain format.

### Render Free Tier Cold Starts
Server spins down after inactivity. App has 45s timeout + pingAPI() on exercise reset.
First classify call after inactivity may fail and require retry.

### Feature Model Mismatch
- Training pipeline: 50-feature model (exercise_classifier.pkl)
- Deployed server: 21-feature model (fitness_model.pkl)
- Server primarily uses rule-based heuristics regardless

### _updateMovementTime Uses Nose Presence (Not Magnitude)
Any frame where nose landmark is visible resets the 5s idle timer.
Paused-but-visible user may not trigger exercise change correctly.

### fl_chart Dependency
Listed in pubspec.yaml but charts/analytics in Flutter are minimal.
Richer charts are in the React web dashboard (Recharts).

### RepRecord is Session-Scoped, Not Exercise-Scoped
currentExerciseReps accumulates ALL reps across ALL exercises in a session.
Filter by exerciseName field to get per-exercise reps from the reps/ subcollection.

### streakCount Not Auto-Updated
UserModel.streakCount field exists but no code currently increments it.
Always 0 unless manually set in Firestore.

### Trainer Dashboard Mobile is a Placeholder
TrainerDashboardScreen contains no actual trainer functionality.
Only shows a text message and logout button.

---

*Generated: August 29, 2026 | BioMechAI FYP — Complete Technical Reference*
