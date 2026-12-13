# EduEdge

EduEdge is an **offline-first AI-powered educational application for CBSE Class 9 and 10 students**, designed especially for environments where internet access may be limited, unreliable, or unavailable.

The project is being developed with one central objective:

> A student should be able to open EduEdge on an Android phone, access educational content, use AI learning assistance, take quizzes, and retain progress without requiring an internet connection, cloud AI service, laptop, or external backend server.

The project originally used a Flutter frontend with a FastAPI/backend-based AI architecture. It has now been significantly reworked toward a **standalone Android architecture with on-device AI inference**.

---

## Install (v0.0.1)

Download `EduEdge-v0.0.1-arm64.apk` from the [Releases page](https://github.com/Datharva333/EduEdge/releases).

**Requirements:** Android 8.0 or newer, a 64-bit phone (`arm64-v8a`), about 1 GB of free storage, 3 GB+ RAM recommended. 32-bit phones cannot install this build.

1. Install the APK (allow "install unknown apps" for your file manager or browser when asked).
2. Open EduEdge, pick your class (name is optional).
3. Get the AI model file `Qwen3.5-0.8B-Q4_K_M.gguf` (~500 MB) onto the phone: from a teacher or friend over Quick Share / Nearby Share, a USB cable, or an SD card.
4. Tap **Set up AI** on the Home screen and choose the file. EduEdge keeps its own copy, so you can delete the original afterwards.

Lessons, quizzes and progress work without the model; only the AI features need it.

---

## Current Project Status

The hardest part of the standalone MVP — **running an actual LLM directly on Android** — is already working.

### Functional

- Local lesson access
- On-device GGUF model loading (free-memory check before load, thread count from CPU cores up to 4, 64-bit ARM only)
- Model unloaded after 2 minutes in the background to give RAM back to the phone
- In-app AI model setup screen (`/ai-setup`) with a step-by-step guide, import progress, GGUF header validation and an out-of-storage message
- Offline AI lesson summarization
- Offline lesson-scoped Ask AI, **streamed word by word**, grounded in the most relevant lesson passages
- Follow-up questions ("explain more", "say that in Hindi") use the previous question and answer
- Multilingual answers: the AI answers in the language the student asks in (English, Hindi, Marathi tested)
- One-question-at-a-time AI quiz generation, each question from a different part of the lesson, with validation, duplicate rejection and curated fallback questions
- Offline local onboarding (class required, name optional), no backend
- Persistent progress: completion, last and best quiz score, last opened lesson; best score shown on lesson cards and the lesson page
- Progress screen
- Six themes (Light, Dark, Solarized Light/Dark, Catppuccin Latte/Mocha) plus Follow phone
- Serialized AI requests (single model, one generation at a time) with per-screen cancellation
- Runtime network dependencies removed (`dio`, `sqflite`, `google_fonts` dropped; old backend API client deleted)

### Known Limitations (v0.0.1)

- AI answers take roughly 20–40 seconds on budget phones.
- The 0.8B model can still produce a well-formatted quiz question with a wrong or ambiguous answer key.
- To get an answer in Hindi or Marathi, ask the question in that language. Forcing an answer language for an English question was not reliable with this model, so that option was removed.
- The APK is signed with the Flutter debug key; a future release signed with a real key will require uninstalling this one.
- Lesson content is English only.

### Still To Be Completed

- Final airplane-mode end-to-end testing on a physical device
- UI/UX cleanup and polish
- Additional lesson content
- Optional future tools such as flashcards and mind maps (screens exist, not part of the MVP flow)

---

# Architecture

The target standalone student runtime is:

```text
Flutter Android Application
        |
        +---- Local Lesson Content
        |
        +---- LocalStorageService (SharedPreferences: profile, progress)
        |
        +---- LocalAiService
                    |
                    +---- llama_flutter_android
                                |
                                +---- Qwen3.5 GGUF
```

The repository still contains backend and AI-engine components from the earlier architecture.

These components may remain useful for development, future connected features, administration, or experimentation, but:

> The core student experience must not depend on the backend being available.

---

# Technology Stack

## Mobile Application

- Flutter
- Dart
- Provider
- GoRouter
- SharedPreferences (profile + progress)
- file_picker, path_provider
- Android (arm64-v8a only)

## On-Device AI

- `llama_flutter_android`
- GGUF model format
- Qwen3.5
- CPU inference
- Local prompt grounding: keyword-scored retrieval of relevant lesson passages

## Existing Backend / Reference Architecture

- Python
- FastAPI
- SQLite
- Existing AI-engine components

The backend should not be reintroduced as a requirement for core offline student features.

---

# On-Device Language Model

The current model selected for the standalone MVP is:

```text
Qwen3.5-0.8B-Q4_K_M.gguf
```

Approximate size:

```text
508 MB
```

Current inference configuration:

```text
Threads: 4 on phones with 6+ cores, otherwise cores - 1
Context size: 1024
GPU layers: 0
```

Before loading, the service reads `MemAvailable` and refuses to load if the phone lacks room for the model plus ~250 MB, surfacing a friendly low-memory error instead of crashing.

The APK is filtered to `arm64-v8a` because `llama_flutter_android` ships only 64-bit ARM native libraries; `proguard-rules.pro` keeps the Kotlin lambdas and plugin classes its JNI code calls by name, which release (R8) builds would otherwise rename and crash on model load.

Android minimum SDK:

```text
API 26
```

Android package:

```text
com.eduedge.eduedge
```

GPU/Vulkan acceleration is currently not required.

The model choice has already been benchmarked against other Qwen variants and should be considered **frozen for the MVP** unless a serious blocker is discovered.

---

# Model Installation

The GGUF model is intentionally **not stored in Git**.

EduEdge includes an in-app **AI Setup screen** (`ai_setup_screen.dart`, route `/ai-setup`). Screens listen to `LocalAiService.status` (`unknown`, `missing`, `installed`, `loading`, `ready`, `error`) and send the student there when no model is installed. The student picks a `.gguf` file with the Android file picker; the file header is checked for the `GGUF` magic bytes before it is accepted.

The selected model is copied into the application's private storage, typically under a path similar to:

```text
/data/user/0/com.eduedge.eduedge/files/models/Qwen3.5-0.8B-Q4_K_M.gguf
```

The actual application path is resolved through `path_provider`.

Typical development flow:

```text
Copy GGUF to phone
        ↓
Open EduEdge model import
        ↓
Select GGUF
        ↓
EduEdge copies it to private storage
        ↓
LocalAiService loads the model
```

Do not depend on `adb run-as`, `/Android/data/...`, or other developer-only filesystem tricks for the final product workflow.

---

# Local AI Service

The main AI integration is located in:

```text
frontend/lib/services/local_ai_service.dart
```

The service currently handles:

- locating the local model
- importing GGUF files
- checking model availability
- loading the model
- local inference, serialized through a single queue (the plugin throws "Already generating" otherwise)
- cancellation tokens so a screen can stop its own generations on dispose
- streaming output
- context clearing
- output cleanup
- lesson summarization
- lesson-grounded Q&A with relevant-passage selection
- single-question quiz generation
- quiz parsing
- model shutdown and disposal

A particularly important implementation detail is that the model context is cleared before independent requests.

This prevents previous conversations or generations from contaminating later requests.

Do not remove this behavior without a verified replacement.

---

# Offline Lesson System

Student-facing lesson content is now available locally.

The standalone lesson flow does not require a backend lesson endpoint for the primary demo path.

Current demo content includes subjects such as:

```text
Mathematics
- Quadratic Equations

Science
- Is Matter Around Us Pure?

English
- Tenses

Additional local demo lessons are also included.
```

The current objective is not to build a massive content library.

The priority is to prove that the entire learning flow works reliably offline.

---

# Offline Summarization

Lesson summarization is performed directly on the Android device.

Flow:

```text
Lesson content
      ↓
LocalAiService
      ↓
Qwen3.5
      ↓
Short lesson summary
```

The summarization prompt is intentionally compact because the current model context is limited to 1024 tokens.

Lesson text is trimmed before generation where necessary.

The summary feature currently requests short, simple output suitable for Class 9 and 10 students.

This feature is considered functional for the MVP.

---

# Offline Ask AI

Ask AI has been migrated from the earlier backend AI endpoint to the on-device model.

Current flow:

```text
Selected lesson
      +
Student question
      ↓
LocalAiService
      ↓
Qwen3.5
      ↓
Local answer
```

The model is grounded using the current lesson text. For long lessons, the lesson is split into small sentence groups and scored by how many (rare) question words each contains; only the best passages are sent, so the model reads the right section instead of just the chapter start. If nothing matches (e.g. a Hindi question against English text), it falls back to the start of the lesson.

Answers stream into the chat screen as they are generated. The previous question and a shortened copy of its answer are included in the prompt, so follow-up questions work; the prompt also tells the model never to repeat its own rules.

The model answers in the language of the question. A menu to force the answer language was tried and removed: the 0.8B model did not follow it reliably when the question and lesson were in English, so the chat now tells students to ask in the language they want.

A useful capability discovered during testing is **multilingual interaction**.

Questions have been successfully tested in languages including English, Hindi and Marathi, and the model is capable of responding in several additional languages.

This behavior should be preserved.

Do not introduce an English-only restriction unless required by a future product decision.

Because the current model is only 0.8B parameters, prompts should remain concise and output sizes should remain controlled.

---

# Quiz System

The quiz interface is functional.

It supports:

- multiple-choice questions
- four options
- answer selection
- correct/incorrect indication
- next-question navigation
- final score
- retry/new quiz
- offline fallback questions

The AI quiz pipeline generates **one question at a time**:

```text
Generate Question N
        ↓
Parse + Validate
        ↓
Valid?  yes → keep
        no  → replace with curated local fallback
        ↓
Repeat until the quiz is full
```

Each slot is given a different third of the lesson, because the model returns the same question for the same prompt and ignores "do not repeat" instructions. A question that shares most of its words with an earlier one is also replaced with a curated fallback.

Generating three MCQs in a single call proved unreliable on the 0.8B model (one question instead of three, copied placeholders, weak or wrong answer keys), so that approach was replaced.

A generated question must never be trusted merely because its text format parses correctly.

For an educational application:

> Correctness is more important than dynamically generating every question.

---

# Progress Persistence

Implemented in `frontend/lib/services/local_storage_service.dart` on top of `SharedPreferences`. It stores:

```text
student profile (name, class)
theme choice
last opened lesson
per-lesson: completed, last quiz score, best quiz score, quiz total
```

Data survives application restarts. The Progress screen reads it in one call via `getAllProgress()`.

---

# Themes

Themes live in `frontend/lib/core/theme/app_theme.dart`. Each theme is one `AppColors` set (background, surface, borders, three text colors, accent); `AppTheme.build()` turns it into a full Flutter theme. Screens read colors with `AppColors.of(context)` instead of fixed colors, so every screen works in light and dark themes. The choice is saved by `ThemeController` and picked from the palette icon on Home.

Solarized (Ethan Schoonover) and Catppuccin colors are used under their MIT licences.

---

# Authentication / Offline Entry

Login is fully local: the student picks a class and may enter a name (it defaults to "Student"), stored on-device by `auth_provider.dart`. No backend, network or account is involved, so a fresh install with no internet can still enter EduEdge.

---

# Runtime Internet Dependency Audit

The runtime network dependencies have been removed:

- `google_fonts` (runtime font fetching) — removed from `pubspec.yaml`
- `dio` and the backend API client/constants — removed
- `sqflite` — removed (progress uses `SharedPreferences`)

Keep it that way: core screens must not depend on remote fonts, remote images, analytics services, backend APIs, or other network resources. Re-verify with the airplane-mode test below after adding any dependency.

---

# Running The Project

From the repository root:

```powershell
cd frontend
flutter pub get
flutter analyze
flutter devices
flutter run -d YOUR_DEVICE_ID
```

If dependencies are already cached and the development PC is offline:

```powershell
flutter pub get --offline
```

Test AI changes with a release build: release builds shrink and rename code (R8), which once broke the AI plugin while debug builds worked.

```powershell
flutter run --release
```

## Building a release APK

```powershell
cd frontend
flutter build apk --release
```

The output is `frontend/build/app/outputs/flutter-apk/app-release.apk` (about 23 MB, `arm64-v8a` only). Bump `version:` in `pubspec.yaml` before each release. Releases are currently signed with the debug key; set up a real signing key before distributing updates widely.

---

# Standalone MVP Definition Of Done

The final test should be performed with:

```text
Phone Wi-Fi OFF
Phone mobile data OFF
Laptop backend OFF
Laptop AI engine OFF
No external inference server
```

The following workflow should succeed:

```text
Launch EduEdge
      ↓
Enter application locally
      ↓
Open local lesson
      ↓
Read lesson
      ↓
Generate local summary
      ↓
Ask local AI a question
      ↓
Open quiz
      ↓
Answer 3 questions
      ↓
View score
      ↓
Save progress
      ↓
Close application
      ↓
Reopen application
      ↓
Progress still exists
```

When this flow works reliably, the standalone MVP can be considered complete.

---

# Development Priorities

## P0 — Complete Before MVP Handoff

1. Full airplane-mode regression test on a physical device
2. Re-confirm no hidden network use after dependency changes

## P1 — Product Quality

1. Better loading states
2. Better error handling
3. Navigation cleanup
4. UI consistency
5. Typography/spacing cleanup

## P2 — Future Development

- flashcards
- mind maps
- recommendations
- advanced RAG
- larger lesson library
- cloud synchronization
- analytics
- teacher/admin tools
- GPU acceleration
- larger-model experimentation

P2 work should not delay completion of P0.

---

# Important Development Rules

Do not replace the working on-device AI architecture with a cloud API.

Do not make core learning features dependent on the backend again.

Do not commit GGUF models.

Do not remove context clearing between independent AI generations.

Preserve multilingual Ask AI.

Keep prompts compact because the model context is currently 1024 tokens.

Validate structured AI output before using it.

Never blindly trust generated academic answer keys.

Prefer curated local fallback content over incorrect generated content.

Avoid unnecessary project-wide rewrites.

Make small, testable changes.

Test important student functionality on a physical Android device.

---

# Git Workflow

The standalone work has been merged into:

```text
main
```

`main` should now be treated as the canonical integrated branch.

For new work:

```bash
git checkout main
git pull origin main
git checkout -b feature/<task-name>
```

After implementation and testing:

```bash
git add <relevant-files>
git commit -m "Describe the completed feature"
git push origin feature/<task-name>
```

Merge the feature into `main` after verification.

Avoid maintaining multiple long-lived branches containing already-merged work.

---

# Do Not Commit

Do not commit:

```text
*.gguf
build/
.dart_tool/
.gradle/
.venv/
venv/
__pycache__/
.env
temporary backups
generated build reports
local development databases
```

Always inspect:

```bash
git status
```

before committing.

---

# Project Direction

Every future EduEdge feature should be evaluated against this principle:

> Can this help a student learn effectively when their Android phone is the only computing device available and internet access cannot be assumed?

The immediate objective is not to maximize the number of features.

The objective is to make the existing offline learning experience reliable, coherent, and genuinely usable.