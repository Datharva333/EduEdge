# Project Context: Offline AI App
- **Goal:** [1–2 sentences on what the app does offline]
- **Target Hardware:** [e.g., Laptop, 16 GB RAM, CPU-only / NVIDIA GTX/RTX X GB VRAM]
- **Local Inference Runtime:** [e.g., Ollama / llama.cpp / Hugging Face Transformers / ONNX]
- **Models Used:** [e.g., Qwen/Llama 3B–8B quantized GGUF, local embedding model]
- **Backend & Storage:** [e.g., Python FastAPI + SQLite / local vector store]
- **Frontend:** [e.g., React / Next.js / Electron / Tauri / plain HTML+JS]

# Core Rule: Keep It Real & Minimal
- Build for a working, demo-ready local app—not a distributed SaaS startup.
- Write the simplest code that solves the exact problem. Flat functions and straightforward modules beat classes, factories, wrappers, and abstract base layers.
- Do not create new files, folders, or helper abstractions unless the current file would exceed ~250 lines or there are 3+ real call sites.
- Never add Docker, Redis, Celery, microservices, auth systems, or complex state managers unless I explicitly ask for them.

# Offline-First Constraints
- **Zero network dependency:** Every feature, model call, embedding, database query, and UI asset (fonts, icons, scripts) must run completely offline. Never suggest cloud APIs, hosted vector DBs, external CDNs, or telemetry.
- **Respect hardware limits:** Account for RAM/VRAM ceilings and cold-start latency. Keep inference single-process/queued rather than loading multiple heavy models concurrently.
- **Keep dependencies lean:** Use standard library tools or packages already in my manifest before proposing new installs.

# Code Editing & Communication Style
- **Surgical diffs only:** Modify only the specific lines/functions needed. Do not refactor, rename, reformat, or "clean up" working code I didn't ask you to touch.
- **Plan before big changes:** If a fix or feature requires touching more than 2 files or adding a new dependency, stop and show a 3–5 bullet plan before writing code.
- **Straight talk:** Skip preambles, apologies, and recap essays. Give the root cause in 1–2 lines, show the exact code, and include one quick local command or test to verify it works.
