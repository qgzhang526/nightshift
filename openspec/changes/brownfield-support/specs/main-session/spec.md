## MODIFIED Requirements

### Requirement: Startup sequence includes project state detection

The agent SHALL determine the project state after reading `NIGHTSHIFT.md` and before creating a session branch. The state determination logic SHALL be:

1. Read `NIGHTSHIFT.md` `当前阶段` field
2. Check if source code files exist (`ls *.go`, `ls *.ts`, etc.)
3. Apply decision matrix:
   - 当前阶段 = "v0.1 - 项目初始化" AND no source code → **Greenfield**: continue to step 4 (existing flow)
   - 当前阶段 = "v0.1 - 项目初始化" AND source code exists → **Brownfield**: skip to Brownfield bootstrap
   - 当前阶段 ≠ "v0.1 - 项目初始化" → **Normal**: continue to step 4 (existing flow)

This replaces the previous implicit assumption that all projects follow the Greenfield path.

#### Scenario: Greenfield project follows existing startup
- **WHEN** 当前阶段 is "v0.1 - 项目初始化" AND no source files exist
- **THEN** agent continues to step 4 (create session branch) and follows all existing startup steps 4-13

#### Scenario: Brownfield project skips to bootstrap
- **WHEN** 当前阶段 is "v0.1 - 项目初始化" AND source files exist
- **THEN** agent skips steps 4-13 and enters Brownfield bootstrap mode (see brownfield-bootstrap spec)

#### Scenario: Normal project follows existing startup
- **WHEN** 当前阶段 is not "v0.1 - 项目初始化"
- **THEN** agent continues to step 4 (create session branch) and follows all existing startup steps 4-13

### Requirement: NIGHTSHIFT.md template includes Brownfield guidance

The NIGHTSHIFT.md template SHALL include comments explaining how to use Nightshift with an existing codebase. The guidance SHALL explain that the human should:

1. Leave `当前阶段` as the template default if the project has existing code
2. Let Nightshift run its first session — it will generate draft specs
3. Review and edit the drafts, then update `当前阶段` to signal readiness
4. Subsequent sessions will follow the Normal workflow

#### Scenario: Template contains Brownfield instructions
- **WHEN** a new project is created with init-project.sh
- **THEN** NIGHTSHIFT.md contains a comment block explaining the Brownfield workflow

#### Scenario: Brownfield workflow described in comments
- **WHEN** human reads NIGHTSHIFT.md
- **THEN** the comments explain: "已有代码的项目，保留此默认值，运行 Nightshift 后 agent 会分析现有代码并生成 spec 草案"
