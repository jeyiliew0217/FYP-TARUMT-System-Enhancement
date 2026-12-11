# TAR UMT Smart Campus Mobile Application

A cross-platform **Flutter** mobile application built for **Tunku Abdul Rahman University of Management and Technology (TAR UMT)** students and teaching staff. It unifies academic timetables, live 6-digit PIN attendance tracking, student leave & replacement class workflows, an AI-moderated campus forum, and an AI-powered Lost & Found system with real-time handoff chat.

---

## 1. How to Access the Mobile App

You can access the TAR UMT Smart Campus Mobile Application either by **installing the Android APK directly** on your phone/tablet or by **running it from source** using Flutter.

### Option A: Install on Android Phone / Tablet (Recommended for Users)

1. **Obtain the APK file**:
   - Build it locally (see Option B) or download the latest release `app-release.apk` from the project releases/builds folder (`build/app/outputs/flutter-apk/app-release.apk`).
2. **Transfer the APK** to your Android device (via USB, Google Drive, or WhatsApp/Telegram).
3. **Allow Unknown Apps** (first time only):
   - Tap the `.apk` file on your phone.
   - If prompted, tap **Settings** → enable **Allow from this source** for your file manager/browser.
4. **Install & Launch**:
   - Tap **Install**, then open **TARUMT** from your home screen.
5. **Grant Permissions when prompted**:
   - **Notifications**: Enables lock-screen alerts for replacement class reminders, forum replies, and Lost & Found chat messages.
   - **Camera / Photos / Files**: Required when uploading supporting documents (PDF/images) for leave, replacement requests, forum posts, or Lost & Found items.

> **Minimum Android Requirement:** Android 8.0 (API 26) or newer with active internet access (Wi-Fi or Mobile Data).

---

### Option B: Build & Run from Source (Developers / Evaluators)

#### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart SDK `^3.12.2`)
- Android Studio (with Android SDK & Emulator) **or** a physical Android device with **USB Debugging** enabled
- Git

#### Steps
1. **Clone the repository**:
   ```bash
   git clone https://github.com/jeyiliew0217/FYP-TARUMT-System-Enhancement.git
   cd FYP-TARUMT-System-Enhancement
   ```

2. **Install Flutter dependencies**:
   ```bash
   flutter pub get
   ```

3. **Connect a device or start an emulator**, then verify Flutter detects it:
   ```bash
   flutter devices
   ```

4. **Run the application**:
   ```bash
   # Run on connected Android device or emulator
   flutter run

   # Or run on Web (Chrome)
   flutter run -d chrome

   # Or run on Windows Desktop
   flutter run -d windows
   ```

5. **Build a shareable Android APK**:
   ```bash
   flutter build apk --release
   ```
   The installable APK will be generated at:
   `build/app/outputs/flutter-apk/app-release.apk`

---

## 2. How to Sign In

The app automatically adapts its interface and theme based on your institutional role:

| Portal Role | Theme | Login Identifier Format | Example ID |
| :--- | :--- | :--- | :--- |
| **Student Portal** | Navy Blue | 7-digit Student ID **or** `@student.tarc.edu.my` email | `2500001` |
| **Teaching Staff Portal** | Maroon | Staff ID (`Sxxxx`) **or** `@tarc.edu.my` email | `S0001` |

### Login Notes
- **Hybrid Authentication**: Credentials are verified against Firebase Authentication and synchronized with the institutional AWS RDS MySQL directory.
- **Persistent Session**: Logged-in sessions stay active for **7 days** (or until you manually tap **Log Out**).
- **Password Reset**: Tap **Forgot Password?** on the login screen to receive a password reset email via Firebase Authentication.

---

## 3. Key Features & User Guide

### Home Dashboard
- View today's scheduled classes, live attendance summary chart, and quick navigation shortcuts tailored to your role.

### Timetable, Replacement Classes & Student Leave
- **Daily & Weekly Timetable**: Browse classes across all 14 semester weeks and export your timetable as a **PDF** or calendar file (`.ics`).
- **Replacement Class Applications (Staff & Students)**:
  - Staff can apply for replacement classes with automated lecturer/venue/student **clash detection** and mandatory supporting proof (Image or PDF).
  - Students and staff can view live approval status (`Pending`, `Approved`, `Rejected`, `Cancelled`) and tap attached images or PDFs to preview, zoom, open, or download them.
  - Approved replacement classes trigger automated 1-day-before device reminder notifications.
- **Student Leave Applications (Students)**:
  - Apply for single-day or multi-day leave with mandatory supporting proof (MC image or PDF).
  - Track review status in real time; approved leave automatically credits affected class attendance as **Leave** (counted as present).
  - Tap attached supporting documents to zoom images or open/download PDFs directly.

### Live Attendance System
- **Teaching Staff**: Start a class attendance session to generate a dynamic **6-digit PIN** with countdown timer, monitor student check-ins in real time, and perform manual or batch status updates.
- **Students**: Enter the lecturer's 6-digit PIN during active class sessions to mark attendance (`Present`) and monitor per-course attendance percentages.
- **Automated Absent Marking**: Students who have not marked `Present` or approved `Leave` after a class session concludes are automatically recorded as `Absent` in `student_attendance_records`.

### Campus Forum (AI-Moderated & Personalized)
- Browse discussions by category or switch to the **For You** AI-recommended feed powered by category affinity and dwell-time interaction signals.
- Create posts with multiple images, toggle **Anonymous** posting, comment/reply, like/bookmark posts, and receive real-time interaction notifications.
- Multi-modal **AI Moderation (NLP + OCR)** automatically screens text and uploaded images for policy violations.

### Lost & Found (AI Visual Matching & Real-Time Chat)
- Report **Lost** or **Found** items with item photos, category, and campus location.
- **AI Visual Matcher (ResNet50 CNN)** automatically compares Lost and Found item images and surfaces **Potential Matches**.
- Open the built-in **Real-Time Handoff Chat** between owner and finder to coordinate return and upload proof-of-handoff verification.

---

## 4. Cloud Backend & Architecture Overview

The mobile app connects directly to the live cloud infrastructure—no local backend setup is required to use the app:

- **Mobile Client**: Flutter (Android / iOS / Web / Desktop)
- **REST API Server**: AWS EC2 (Ubuntu + Nginx + PHP-FPM) at `http://3.106.236.66/tarumt_api`
- **Primary Relational Database**: AWS RDS MySQL 8.0 (`tarumt_fyp_db`)
- **Real-Time & Auth Layer**: Firebase Authentication & Google Cloud Firestore
- **AI Microservices**: Multi-modal Forum Moderation (NLP + OCR), Hybrid Forum Recommender, and ResNet50 Lost & Found Visual Matcher

---

## 5. Project Directory Structure

```text
tarumt_portal_1/
├── android/                  # Android native config, Manifest, FileProvider & MethodChannels
├── assets/                   # University logos and static image assets
├── backend/tarumt_api/       # PHP REST API source code mirrored on AWS EC2
├── lib/
│   ├── main.dart             # App entry point, Firebase init & session persistence
│   ├── models/               # Data models (User, Timetable, Attendance, Leave, Forum, Lost & Found)
│   ├── screens/              # UI screens for all modules (Login, Home, Timetable, Attendance, Forum, Lost & Found)
│   ├── services/             # ApiService (AWS EC2), FirebaseRealtimeService, Notifications & Export services
│   ├── theme/                # Dual-role Student (Navy) & Staff (Maroon) themes
│   ├── utils/                # Academic calendar & cross-platform PDF/Document viewer utilities
│   └── widgets/              # Reusable UI components (header, nav bar, charts, badges)
└── pubspec.yaml              # Flutter dependencies and asset configuration
```

---

## 6. Troubleshooting

- **Cannot connect / timeout on login or loading data**:
  - Ensure your device has an active internet connection and can reach the cloud API server (`http://3.106.236.66/tarumt_api/test_connection.php`).
- **PDF document does not open on Android**:
  - Ensure a PDF viewer app (such as Google Drive PDF Viewer, Adobe Acrobat, or Chrome) is installed on the device, or tap **Download** to save the file to your device's **Downloads** folder.
- **Notifications not appearing on Android 13+**:
  - Go to **Android Settings → Apps → TARUMT → Notifications** and make sure notifications are enabled.
