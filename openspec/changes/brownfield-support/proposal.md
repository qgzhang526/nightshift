## Why

Nightshift currently assumes every project starts from scratch (Greenfield): init-project.sh creates templates, human fills in specs, agent reads specs and writes code. This fails for projects that already have a codebase — whether built manually or by other means — and want Nightshift to take over incremental development. The framework needs to detect this state and guide the agent through a "reverse understanding" phase before entering the normal spec-driven workflow.

## What Changes

- **New startup mode detection**: Agent determines project state at startup based on `NIGHTSHIFT.md` content + code presence, replacing the current single-path assumption
- **Brownfield bootstrap flow**: When agent encounters an existing codebase without specs for the first time, it enters reverse-understanding mode: read code → generate spec drafts → report to human for review → wait for confirmation
- **`NIGHTSHIFT.md` as single source of truth**: Use the `当前阶段` (current phase) field as the sole indicator of whether Nightshift has been actively managing the project, eliminating reliance on fragile git tags or reports
- **[ ]  NIGHTSHIFT.md** template update: Add guidance for Brownfield projects, explaining how to transition an existing codebase into Nightshift
- **`main-session.md`** startup restructure: Insert Brownfield detection as the first decision point after reading `NIGHTSHIFT.md`

## Capabilities

### New Capabilities
- `brownfield-bootstrap`: Agent detects an existing codebase without Nightshift management, reverse-engineers the architecture, and generates draft spec files (`models.md`, `rules.md`, `api-*.md`) for human review before entering normal workflow

### Modified Capabilities
- `main-session`: The startup sequence (steps 1-13) gains a branching decision point based on project state (Greenfield / Brownfield / Normal)

## Impact

Affected files:
- `prompts/main-session.md`: Add Brownfield detection logic and reverse-understanding instructions (steps ~13-20)
- `templates/NIGHTSHIFT.md`: Add Brownfield guidance in comments
- `init-project.sh`: No change (Brownfield projects skip init-project)
- `nightly.sh`: No change (pre-flight and session management unaffected)
