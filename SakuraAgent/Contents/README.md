# Contents

Application source code, organized by feature per `AGENTS.md`.

- `Features/` — one directory per assistant feature (ServiceStartup, ModelRouting, Language, WebsiteHelper, GeneralHelper, FloatingChecklist, WebSearch, HomeworkHelper). Each phase in `Docs/Architecture/SakuraAgent-Application-Plan.md` adds to one of these.
- `Models/` — shared data types (modes, routing decisions, plan items) used across features.
- `Utilities/` — cross-cutting helpers (process running, logging) with no feature-specific UI.
- `Views/` — shared SwiftUI views used by more than one feature (mode dropdown, language picker, bilingual title).

Empty until Phase 1 adds the first feature.
