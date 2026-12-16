# VitArca Implementation Plan

Each task (`T1`–`T18`) is scoped to be implemented, verified with behavioral tests, and committed in a single agentic coding session.

## Progress Checklist

- [x] **T1**: Flutter Environment Setup & Project Scaffold
- [x] **T2**: Encrypted & Zstd-Compressed Storage Engine *(depends on T1)*
- [x] **T3**: HL7 FHIR R4 Domain Layer, Source Provenance & Metric Normalization *(depends on T2)*
- [x] **T4**: PDF Ingestion, Page Rendering & Retention Policy *(depends on T2)*
- [x] **T5**: Pluggable Parsing Pipeline & Deterministic Baseline Extractor *(depends on T3, T4)*
- [x] **T6**: On-Device Local AI Extraction (Model Manager + Local LLM & OCR) *(depends on T5)*
- [x] **T6.5**: Hardware-Adaptive Model Tiering, Capability Gating & Model Benchmark *(depends on T6)*
- [x] **T7**: Optional BYOK LLM Extractor *(depends on T5)*
- [x] **T8**: Learned Lab Layout Templates & Fast-Path Cache *(depends on T5, T6)*
- [x] **T9**: Multi-Profile Management & App Shell Navigation *(depends on T3)*
- [x] **T10**: PDF Import, Human-in-the-Loop Review/Edit UI & Template Learning *(depends on T6.5, T7, T8, T9)*
- [x] **T11**: Medical Records Timeline, Search & Report Detail View *(depends on T9, T10)*
- [x] **T12**: Lab Metric Trend Charts & Reference Range Visualization *(depends on T3, T11)*
- [x] **T13**: Biometric / PIN App Lock & Secure Key Management *(depends on T2, T9)*
- [x] **T14**: FHIR R4 Export/Import & Encrypted Local Backup/Restore *(depends on T3, T13)*
- [x] **T14.5**: Animated Dynamic QR Transfer (Compressed Multi-Frame Send & Receive) *(depends on T14)*
- [x] **Branding**: VitArca Rebrand, Vaulted Pulse SVG Logo & Theme-Aware Illustrations
- [x] **T15**: Zero-Knowledge Cloud Auto-Backup (Google Drive & iCloud Drive) *(depends on T14)*
- [x] **T16**: Extensible Health Sync Core, Data Type Registry & Dedup Engine *(depends on T3)*
- [x] **T17**: Android Health Connect & Apple HealthKit Adapters + Sync UI *(depends on T9, T16)*
- [x] **T18**: Unified Multi-Source PDF Report Generator (Snapshot & Trend Summary) *(depends on T12, T17)*
- [x] **Release Automation**: Version-validated tag builds, signed Android APK/AAB, unsigned iOS device ZIP, commit changelist, GitHub release notes and checksums; Apache-2.0 license and release setup README. Android signing/builds verified locally with a temporary test key; workflow lint, formatting, analysis and 188 Flutter tests pass.
- [x] **Initial Release Tag & iOS Verification**: `v1.0.0` is published for `version: 1.0.0+1`; the macOS CI job compiled, packaged and uploaded the unsigned iOS artifact successfully.
- [x] **Android Signing Setup**: Permanent RSA-4096 release key and owner-only recovery files created outside the repository; all four Actions signing secrets created and verified through the attached VS Code browser. A locally built production-key APK passed signature verification.
- [ ] **Initial Android Release & Publication**: SDK correction is published on `main`; run `49630906052` confirmed SDK setup succeeds but exposed missing host SQLCipher in the runner (102 storage-dependent test failures). Build pinned SQLCipher 4.6.1 plus provision Zstd before tests, then dispatch `v1.0.0` again and verify all artifacts and publication.
- [x] **Release SDK Setup Fix**: Override the Android setup action's obsolete `tools` package with `platform-tools`; add manual dispatch to retry an existing tag using the corrected workflow from `main`. The initial remote Android failure occurred before Flutter or signing steps; iOS completed successfully. The corrected workflow's YAML, selected-tag routing and shell syntax were validated using built-in tools; external lint-tool download was not permitted.
- [x] **Health Sync Permission & Native Integration Fix**: Replaced Android placeholder permissions/read/write handlers with AndroidX Health Connect, incremental data/deletion sync, and consent rationale; added iOS HealthKit entitlement and authorization-request readiness; surfaced native permission-launch failures. Debug Android APK builds, six native behavioral tests and 194 Flutter tests pass; formatting and analysis are clean. Physical-device permission dialogs/data access and macOS iOS compilation remain to be verified. Patch release version: `1.0.1+2`.
- [x] **iOS CocoaPods Compatibility**: Disabled Swift Package Manager at project scope while ML Kit and SQLCipher plugins lack support; documented CocoaPods/Xcode requirements and future migration. Locked dependency resolution, formatting, analysis and all 194 Flutter tests pass on Linux; macOS iOS compilation remains to be verified for this change.
- [x] **Conventional Commit Release Automation**: Configured Release Please for Dart, bootstrapped from `v1.0.1`, grouped all configured commit types, and preserved version tags and Android build-number increments. Bot-created releases directly call the existing mobile workflow with inherited signing secrets, avoiding suppressed `GITHUB_TOKEN` tag events and preserving grouped release notes. GitHub Actions PR creation is enabled and squash commits default to PR titles. Pinned actionlint, release contract checks, formatting, analysis and all 194 Flutter tests pass.
- [x] **Release Please Node.js 24 Runtime**: Upgraded the action from `v4` to pinned `v5.0.3`, whose metadata declares `node24`, eliminating the Node.js 20 deprecation warning without runtime override flags. Existing manifest inputs and mobile-workflow outputs are preserved. Workflow lint, formatting, analysis and all 194 Flutter tests pass.
- [x] **Android CI Dependency Caching**: Added Gradle dependency/wrapper caching, version-keyed Android SDK/NDK caches, build-tools/CMake caching and a compiled SQLCipher cache. Resolve SDK/NDK versions from the installed Flutter SDK instead of duplicating them; save provisioned SDK/NDK and SQLCipher before builds so later build failures do not discard those caches. Pin Android CI to Ubuntu 24.04 for native-library compatibility. Caches exclude signing material and app outputs. The first run is cold; Release Please calls and manual dispatches on `main` populate caches usable by later tags, while tag-only caches are isolated by GitHub. Workflow lint, shell/toolchain checks, release contracts, formatting, analysis and all 194 Flutter tests pass; remote cache-hit timings remain to be measured.
- [x] **Strict Main Branch Protection**: Added read-only Flutter PR verification and explicit Release Please bot-PR validation with revision-specific check reporting. The `Protect main` ruleset requires one approval, resolved conversations, up-to-date branches and `Flutter verification` from GitHub Actions, with force-push/deletion blocks and no administrator bypass. Local workflow lint, formatting, analysis and all 194 tests pass; the first remote release-PR formatting, analysis and behavioral verification step also passed. Future changes must use feature-branch PRs, including for administrators.
- [x] **Flutter Dependabot Configuration**: Added weekly Pub, GitHub Actions and Android Gradle updates, grouped minor/patch updates, separate major-version PRs, five-open-PR limits and Conventional Commit prefixes. Dependabot configuration validates against its published schema; updates use the same protected-branch PR checks. Flutter SDK migrations stay explicit and no unsupported CocoaPods ecosystem is configured.
- [ ] **F-Droid Publication**: Deferred; revisit public source, dependency compliance and submission requirements when distribution scope expands.

---

## Task Specifications

### Phase 1: Environment & Foundation

- **T1: Flutter Environment Setup & Project Scaffold**
  - **Scope**: Install Flutter SDK in `LinuxData`, configure `PUB_CACHE` and Android SDK linkage, initialize Git repo on `main`, write `docs/ARCHITECTURE.md`, `docs/PLAN.md`, `AGENTS.md`, configure strict `analysis_options.yaml`, and scaffold core types (`Result`, `AppFailure`) and minimal Material 3 app shell (`go_router` + `ProviderScope`).
  - **Behavioral Verification**: `flutter analyze` passes with 0 issues; `flutter test` passes app shell smoke test.

- **T2: Encrypted & Zstd-Compressed Storage Engine**
  - **Scope**: Set up `drift` with SQLCipher, schema migrations, Zstd compression codec (supporting dictionary compression), and SHA-256 content-addressed PDF blob storage.
  - **Behavioral Verification**: Real DB + Zstd tests verify round-trip fidelity, failure when opening DB with wrong key, SHA-256 deduplication of identical attachments, and meaningful compression ratio on FHIR-like JSON.

- **T3: HL7 FHIR R4 Domain Layer, Source Provenance & Metric Normalization**
  - **Scope**: Canonical FHIR R4 models (`Patient`, `DiagnosticReport`, `Observation`, `DocumentReference`, `Bundle`), repository persistence storing compressed FHIR blobs + relational index rows with mandatory `source_type`/`source_name`, LOINC/alias lab catalog, UCUM unit conversion (`mg/dL` ↔ `mmol/L`, etc.), and reference-range flagging.
  - **Behavioral Verification**: Tests verify FHIR R4 round-trip serialization, multi-lab alias/unit normalization to a single canonical metric, accurate unit conversion, and abnormal-flag computation.

### Phase 2: PDF Ingestion & Local-First Parsing

- **T4: PDF Ingestion, Page Rendering & Retention Policy**
  - **Scope**: `PdfIngestionService` to import PDFs, extract native text + layout blocks, detect scanned/image-only pages, render previews, and enforce global + per-import PDF retention settings.
  - **Behavioral Verification**: Fixture tests across digital and image-only PDFs verify text/layout extraction, scanned detection, and that "discard PDF" removes the attachment while keeping FHIR records.

- **T5: Pluggable Parsing Pipeline & Deterministic Baseline Extractor**
  - **Scope**: `ReportExtractor` pipeline contract (`ParsedReportDraft` with confidence and source page refs) and zero-dependency heuristic/table extractor.
  - **Behavioral Verification**: Multi-layout synthetic lab fixture tests verify accurate extraction of test names, numeric/qualitative values, units, and reference ranges, plus graceful handling of malformed rows.

- **T6: On-Device Local AI Extraction (Model Manager + Local LLM & OCR)**
  - **Scope**: On-device OCR fallback for scanned pages, GGUF Model Manager (download/progress/delete, SHA-256 verification, RAM tier guidance), and schema-constrained local LLM extractor with heuristic fallback.
  - **Behavioral Verification**: Tests verify checksum rejection on corrupted model files, prompt-to-draft mapping and malformed JSON recovery with stubbed inference, and fallback when no model is installed.

- **T6.5: Hardware-Adaptive Model Tiering, Capability Gating & Model Benchmark**
  - **Scope**: Native `DeviceCapabilityService` (Android `ActivityManager` + `StatFs` + `Build.SOC_MODEL` / iOS `ProcessInfo.physicalMemory` + `os_proc_available_memory()` + free disk space via `MethodChannel`), `ModelCompatibilityEvaluator` (`DeviceExtractionProfile`: `byokOnly` for `< 4 GB` / low-RAM devices with strict disabling of local processing, scaling through `lightweight` `SmolDocling-256M` / `Qwen2.5-1.5B` at 4 GB, `balanced` `Qwen2.5-3B` at 6 GB, and `flagship` `Gemma 3n E4B` multimodal at 8 GB+), plus spatial layout formatting, causal `rawReferenceText` schema + fallback range parsing, conditional sticky-header chunking fallback, deterministic hybrid merge & confidence auditing, and reproducible multi-country PDF benchmarks (`docs/MODEL_BENCHMARK.md`, finalizing `LocalModelCatalog`).
  - **Behavioral Verification**: Tests verify capability-based profile selection, strict BYOK-only gating and rejection of local models on sub-4 GB / low-RAM devices across 2 GB, 3 GB, 4 GB, 6 GB, and 8 GB profiles (including low-storage rejection), spatial layout reconstruction, conditional chunking fallback, causal range parsing, and hybrid audit `needsReview` flagging.

- **T7: Optional BYOK LLM Extractor**
  - **Scope**: User-configured OpenAI-compatible, Gemini, and local Ollama providers with secure key storage, explicit privacy opt-in toggle, and connection test.
  - **Behavioral Verification**: Local mock HTTP server tests verify auth/request formatting, response parsing, timeout handling, and zero network calls when BYOK is disabled.

- **T8: Learned Lab Layout Templates & Fast-Path Cache**
  - **Scope**: Layout fingerprinting, `layout_templates` persistence, management UI (view/reset learned templates), deterministic fast-path extraction on template hit, and fallback to LLM on structural drift.
  - **Behavioral Verification**: Tests verify that confirming a parsed layout allows a subsequent report from the same vendor to parse deterministically without invoking the LLM, and structural mutations trigger fallback.

### Phase 3: Core User Experience

- **T9: Multi-Profile Management & App Shell Navigation**
  - **Scope**: `go_router` bottom/rail navigation shell, family profile switcher backed by FHIR `Patient`, and strict profile isolation across all queries.
  - **Behavioral Verification**: Tests verify switching profiles isolates all reports, observations, and charts, and deleting a profile cleans up its associated data.

- **T10: PDF Import, Human-in-the-Loop Review/Edit UI & Template Learning**
  - **Scope**: End-to-end import flow: pick PDF → run extraction pipeline → mobile-first editable review screen (low-confidence highlights, add/edit/remove rows, PDF retention toggle, optional on-demand source inspection without a split-screen PDF viewer) → save FHIR records and learn/update layout template.
  - **Behavioral Verification**: Widget/integration tests verify user edits override parser output in persisted FHIR records, cancellation discards uncommitted state, and confirmation persists the layout template.

- **T11: Medical Records Timeline, Search & Report Detail View**
  - **Scope**: Chronological report timeline, full-text/metric/vendor/date-range search, grouped panel detail screen with abnormal badges, and retained PDF viewer.
  - **Behavioral Verification**: Tests verify search matches across aliases, vendors, and source types; abnormal flags render accurately; and discarded-PDF reports render cleanly.

- **T12: Lab Metric Trend Charts & Reference Range Visualization**
  - **Scope**: Interactive trend charts per canonical metric with shaded normal reference bands, out-of-range markers, unit toggle, and tap-to-inspect source report.
  - **Behavioral Verification**: Tests verify multi-lab observations in different units plot on one normalized series, reference bands render accurately, and sparse/qualitative metrics degrade cleanly.

### Phase 4: Security, Interoperability & Cloud Backup

- **T13: Biometric / PIN App Lock & Secure Key Management**
  - **Scope**: Platform keystore storage for SQLCipher key, PIN + Biometric lock screen, background auto-lock timeout, and PIN rotation flow.
  - **Behavioral Verification**: Tests verify locked state blocks record access, failed attempts throttle/reject cleanly, and changing PIN preserves DB readability.

- **T14: FHIR R4 Export/Import & Encrypted Local Backup/Restore**
  - **Scope**: Standard FHIR R4 `Bundle` export/import and passphrase-encrypted `.vabackup` archives (Argon2id/PBKDF2 + AES-256-GCM + Zstd FHIR Bundle + optional attachments) with conflict-safe restore.
  - **Behavioral Verification**: Wipe-and-restore round-trip tests verify full fidelity across profiles/attachments, wrong-passphrase rejection, and FHIR R4 Bundle structural validity.

- **T14.5: Animated Dynamic QR Transfer (Compressed Multi-Frame Send & Receive)**
  - **Scope**: Compressed multi-frame QR transmitter (high-contrast white QR card even in dark mode, scope picker, auto-playing/pause/slow/manual frame controls) and camera QR receiver/reassembler with checksum verification for offline device-to-device health record transfer.
  - **Behavioral Verification**: Tests verify compression, multi-frame chunking, out-of-order reassembly, checksum rejection on corrupted frames, and full round-trip fidelity of exported profile records.

- **T15: Zero-Knowledge Cloud Auto-Backup (Google Drive & iCloud Drive)**
  - **Scope**: Pluggable `CloudBackupProvider` with Google Drive (`appDataFolder`) and iCloud Drive adapters, debounced/scheduled auto-backup (Wi-Fi-only toggle, rolling retention), and cloud restore UI.
  - **Behavioral Verification**: Fake-cloud tests verify only encrypted `.vabackup` payloads are uploaded, wrong-key/corrupted restores fail safely, and retention pruning deletes stale snapshots.

### Phase 5: Health Platform Integrations & Unified PDF Export

- **T16: Extensible Health Sync Core, Data Type Registry & Dedup Engine**
  - **Scope**: Declarative `HealthDataTypeRegistry` for registering platform types, bidirectional sync orchestrator, incremental sync checkpoints, and cross-source deduplication.
  - **Behavioral Verification**: Fake-adapter tests verify bidirectional sync, idempotency (no duplicates on re-sync), incremental delta sync, and declarative registration of new types.

- **T17: Android Health Connect & Apple HealthKit Adapters + Sync UI**
  - **Scope**: `HealthConnectAdapter` (Android) and `HealthKitAdapter` (iOS) for core vitals/activity/glucose types + extensible clinical hooks, per-type permission/direction toggles, and sync status UI.
  - **Behavioral Verification**: Adapter contract tests verify permission gating, FHIR `Observation` mapping, and graceful degradation when platform services are unavailable.

- **T18: Unified Multi-Source PDF Report Generator (Snapshot & Trend Summary)**
  - **Scope**: Cross-source PDF generator combining lab PDFs, vendor diagnostics (e.g., BP, ECG), and health platform metrics into either a **Latest Snapshot** or **Trend Summary** (with embedded charts, summary stats, and source provenance), filterable by profile, date range, metrics, and sources, with native share/save.
  - **Behavioral Verification**: Tests verify multi-source aggregation, unit normalization across sources in generated PDF data, and clean rendering with sparse/missing metrics.
