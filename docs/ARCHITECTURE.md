# VitArca Architecture

This document defines the upfront architecture and coding standards for **VitArca**. All features and sessions must follow these boundaries to prevent architectural drift.

## 1. Tech Stack

- **Framework**: Flutter (targets: Android, iOS; direct testing on Android).
- **State Management**: `flutter_riverpod` with explicit providers (avoid `@riverpod` codegen; reserve codegen for `drift_dev`).
- **Routing**: `go_router`.
- **Canonical Health Format**: HL7 FHIR R4 (`Patient`, `DiagnosticReport`, `Observation`, `DocumentReference`, `Bundle`).
- **Local Storage**: `drift` backed by SQLCipher (AES-256) + Zstd-compressed FHIR JSON blobs + content-addressed (SHA-256) compressed PDF attachments.
- **Parsing**: Local-first pipeline (`Learned Layout Templates` → `On-Device Local AI (OCR + GGUF LLM)` → `Deterministic Heuristic Fallback` → `Optional BYOK LLM` → `Human-in-the-Loop Review UI`).

## 2. Project Structure (Feature-First Clean Architecture)

```text
lib/
  app/
    app.dart
    router.dart
    theme.dart
  core/
    errors/
    utils/
    storage/
    fhir/
    health_sync/
    security/
  features/
    <feature>/
      domain/         # Pure Dart entities, value objects, repo interfaces, use cases
      data/           # Repo implementations, Drift DAOs, mappers, HTTP/LLM/platform adapters
      presentation/   # Flutter widgets and Riverpod Notifier/AsyncNotifier controllers
```

### Strict Layer Dependency Rules

1. **`domain/`** must remain pure Dart: no `package:flutter`, `drift`, HTTP clients, or platform plugins.
2. **`data/`** implements `domain/` contracts and handles serialization, compression, SQLite, network, and platform channels.
3. **`presentation/`** depends only on `domain/` (and `core/` error/result types) via Riverpod providers. Never import `data/` directly in UI or controllers.
4. **Cross-feature imports** may only target another feature's `domain/` or `core/`. Never import another feature's `data/` or `presentation/`.

## 3. Canonical Data, Compression & Provenance

- **Hybrid Storage**:
  - Relational index tables (`profiles`, `reports`, `observations_index`, `attachments`, `layout_templates`, `sync_state`) power instant filtering, search, and trend charts without decompressing blobs.
  - Full FHIR R4 JSON payloads are compressed with Zstd (using a shared FHIR dictionary where beneficial) and stored alongside the index rows in SQLCipher.
- **Mandatory Source Provenance**:
  - Every `Observation` and `DiagnosticReport` records `source_type` (e.g., `lab_pdf`, `vendor_device`, `health_connect`, `healthkit`, `manual`) and `source_name` (e.g., lab vendor, device/app name).
  - Unified multi-source exports (PDF snapshots/trends, FHIR Bundles) read directly from this provenance-tagged canonical store.
- **PDF Retention**:
  - Original PDFs are stored compressed and deduplicated by SHA-256 only when retained by global policy or per-import override. Discarding a PDF removes the binary blob while leaving all FHIR and index records intact.

## 4. Parsing Pipeline & Learned Layout Templates

1. **Template Fast-Path**: Hash structural layout cues (vendor markers, header/column signatures). On a matching confirmed template, map rows deterministically in milliseconds without invoking an LLM.
2. **Local AI Extraction**: If no template matches or structural drift causes low confidence, run on-device OCR (when scanned) and quantized local LLM with schema-constrained JSON output; fall back to deterministic heuristics if no model is installed.
3. **Optional BYOK LLM**: Disabled by default. Makes network calls only when explicitly enabled by the user with a configured endpoint/key.
4. **Human-in-the-Loop Review**: All extracted records pass through an editable review UI before persistence. Confirming a report saves or updates the vendor's learned layout template.

## 5. Error Handling

- Service and repository methods return `Result<T>` (`Success<T>` / `Failure<T>`) with a sealed `AppFailure` (`StorageFailure`, `ParsingFailure`, `NetworkFailure`, `AuthFailure`, `ValidationFailure`, `PlatformFailure`).
- Expected failures must be represented via `Result<T>` rather than leaking raw exceptions into UI layers.

## 6. Coding Standards

- **Minimal comments**: Do **not** write comments that explain *what* the code is doing — those drift out of sync with code over time. Write self-documenting names and small focused functions instead. Only add a comment when a non-obvious *why* cannot be expressed in code (e.g., cryptographic invariant, external API quirk, FHIR spec edge case).
- **Formatting & Linting**: Run `dart format` and keep `flutter analyze` at zero warnings/infos.
- **Commits**: Use Conventional Commit prefixes (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`) in pull request titles and commits to support automated versioning and changelog generation. Submit changes to protected `main` through pull requests, with one approval, resolved conversations, an up-to-date branch, and a passing `Flutter verification` check. Administrators have no bypass.
- **Null safety & types**: Prefer explicit return types (`always_declare_return_types`), `final` locals, `const` constructors, and avoid `dynamic` calls.

## 7. Behavioral Testing Policy

- Write tests that verify **end-to-end observable behavior**, not implementation details or trivial getters/setters.
- A unit/integration test is valuable only if it fails when a meaningful behavioral mutation is introduced (e.g., broken UCUM unit conversion, cross-profile data leak, corrupted Zstd round-trip, wrong reference-range flag, duplicate health-sync record).
- Use real in-memory SQLite/SQLCipher, real Zstd codecs, and real FHIR serializers in tests; fake/stub only external I/O boundaries (LLM inference, HTTP, OS biometrics, Health Connect/HealthKit).
