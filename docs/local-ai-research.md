# Local On-Device AI Vision Research (`docs/local-ai-research.md`)

**Goal:** Scan Indian receipts, bills, and UPI screenshots (`₹`, `DD/MM/YYYY`, mixed English/Hindi/Tamil) entirely on-device into a transaction draft with zero image leaving the phone.

## Candidate Comparison
| Approach | Model Download Size | Min RAM | APK Cost | Indian UPI / Receipt Fit | Maintenance / License |
| --- | --- | --- | --- | --- | --- |
| **ML Kit Text Recognition (Latin + Devanagari/Tamil) + deterministic rules** | ~0–20 MB (Play dynamic) | 2 GB | Low (~4 MB) | Strong on printed receipts & UPI screenshots (`₹`, UTR, `DD/MM/YYYY`, merchant line) | Google official, active |
| **ML Kit GenAI / Gemini Nano (AICore)** | System-managed | 8 GB+ | Very low | Strong reasoning, **very limited Android device support** (Pixel/flagships only) | Google official, hardware-gated |
| **MediaPipe / LiteRT + small multimodal LLM** | ~1.5–2.5 GB | 6–8 GB | Low (model downloaded on demand) | Good layout understanding, slow on mid-range CPUs (3–15s/image) | Apache 2.0, active |
| **llama.cpp / ONNX Runtime + quantized VLM** | ~1.2–3.0 GB | 6 GB+ | Medium (native libs + downloaded model) | Flexible, high thermal/memory cost on low-end devices | MIT, high integration effort |

## Recommended Pipeline (Hybrid, APK-Light, User-Reviewed)
1. **Stage A (default, works on every device):** On-device OCR (`ML Kit Text Recognition`) + deterministic parser for `₹` amounts (integer paise), `DD/MM/YYYY` dates, UPI reference IDs, direction keywords (`debited`/`paid`/`sent` vs `credited`/`received`), and merchant extraction.
2. **Stage B (optional fallback, on-demand download only):** Small quantized VLM downloaded over Wi-Fi with SHA-256 verification and delete option in Settings — only invoked when Stage A confidence is low and device passes RAM/storage check (`>= 6 GB` RAM, `>= 3 GB` free).
3. **Stage C (mandatory):** Always present the extracted result as an editable **Draft** for user confirmation; never write to the ledger silently.

## Privacy & Isolation
- Images are processed in memory and discarded unless the user explicitly attaches them to a transaction.
- No extracted text or receipts are written to logs or crash reports.
- Any downloaded model is managed locally without uploading user data.
