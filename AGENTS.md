# Agent Instructions for OpenHealth

Before writing or modifying code:
1. Read `docs/ARCHITECTURE.md` and `docs/PLAN.md`.
2. Follow the feature-first Clean Architecture boundaries (`domain/` pure Dart; `presentation/` never imports `data/`; cross-feature imports only via `domain/` or `core/`).
3. Keep comments minimal: never write comments explaining *what* code does. Only document non-obvious *why* when code cannot express it.
4. Write behavioral tests covering real contracts and failure modes across real collaborators; stub only external I/O boundaries.
5. Before concluding any task, run `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and `flutter test`, update the task checklist in `docs/PLAN.md`, and commit the verified changes on `main` using Conventional Commit prefixes (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`).
