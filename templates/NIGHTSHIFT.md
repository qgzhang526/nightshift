# 项目：[项目名称]

## 总体目标
[用一句话描述这个项目要做什么，尽量具体。例如："构建一个内部数据查询平台，支持多数据源 SQL 查询、结果可视化、定时报表导出"]

## 技术栈确认
<!-- opencode 会自动检测项目类型（package.json / go.mod / requirements.txt 等）。
     此处填写你的偏好，opencode 会优先遵循。留空则由 opencode 自行选择。 -->
- 前端：无（本项目无前端页面）
- 后端：Golang
- 数据库：
- 缓存：
- 测试框架：Go 内置 testing + testify
- 构建工具：go build

## 运行环境
- 操作系统：Linux（Ubuntu 24.04）
- 部署方式：内网服务器
- Go 版本：1.22+（Ubuntu 24.04 apt 默认版本或手动安装）

## 项目结构
<!-- 单应用项目无需填写本节，删除即可。Monorepo / 产品线项目必填。

     类型支持：
       - 单应用（默认，本节为空）
       - Monorepo（基座 + 衍生）
       - Monorepo（多应用平等）

     填写示例（基座+衍生）：
     - 类型：Monorepo（基座 + 衍生）
     - 基座应用：base-app
       构建产物：bin/base-app
       说明：原有系统，包含核心引擎 + 模块 X/Y/Z
     - 衍生应用：derived-app
       构建产物：bin/derived-app
       说明：基于基座，替换模块 Z 为模块 W

     填写示例（多应用平等）：
     - 类型：Monorepo（多应用平等）
     - 应用 A：app-a
       构建产物：bin/app-a
       说明：xxx
     - 应用 B：app-b
       构建产物：bin/app-b
       说明：xxx
-->

## 模块归属
<!-- 单应用项目无需填写本节。agent 据此判断改了某个文件需要跑哪些 app 的测试。
     不写本节时，agent 按目录结构猜测（cmd/<name>/ = 应用 <name>）。

     填写示例：
     | 路径 | 归属 | 影响范围 |
     |------|------|----------|
     | internal/common/ | 共享 | base-app + derived-app |
     | internal/base-app/ | base-app | base-app |
     | internal/derived-app/ | derived-app | derived-app |
     | cmd/base-app/ | base-app | base-app |
     | cmd/derived-app/ | derived-app | derived-app |
-->

## 当前阶段
<!-- 当前聚焦的工作项。可以写版本号、可以写多条任务，自由格式。
     opencode 会优先完成此处列出的模块。

     写法建议：每项后面标注关联的 spec 文件，帮助 agent 准确定位。
     示例:
       - 用户注册与登录             → api-user.md / flow-login.md / models.md
       - 策略 CRUD                  → api-policy.md / models.md / permissions.md
       - 日志接收 API               → api-log.md / models.md
       - 机器状态采集与定时上报      → rules.md §5 / constraints.md

     如果某个项没有对应的 spec 文件，agent 会先写 spec 草案（写到对应文件）
      再实现代码。你可以在下一轮查看并修改这些草案。

      Brownfield 模式（已有代码的项目）:
       如果你已经有了一版代码但从未使用 Nightshift 管理过，保留下方默认值
       "v0.1 - 项目初始化" 不要改。agent 首次运行时会进入分析模式:
         1. 读取全部源代码，逆向理解项目架构
         2. 生成 specs/ 目录下的 spec 草案（models.md、api-*.md、rules.md 等）
         3. 草案标记为 [DRAFT]，不修改任何代码
         4. 在日报中列出生成的文件和不确定的内容
       你       审查并修改草案后，把「当前阶段」改为真实内容（如 "v0.3 - 策略增强"），
       下次运行 agent 就会进入正常的 spec 驱动开发流程。

      可选配置（大项目建议使用）:
       如果项目文件很多（> 100 个源文件），可以限定 agent 的扫描范围:
       <!-- brownfield-scan: cmd/,internal/,pkg/ -->   ← 只扫描这些目录
       <!-- brownfield-skip: legacy/,generated/ -->     ← 跳过这些目录
        两行都写的话 scan 优先，可选只写其中一个。不写则扫描全部。

       维护模式:
        如果项目进入维护期（仅修 bug，不加新功能），将「当前阶段」写为:
        维护模式
        agent 识别到此模式后只执行待办清单中的 bugfix 任务，不会从总体目标自动拆解新功能。

       示例一（版本号）: v0.1 - 项目初始化
      示例二（多条任务+spec 引用）:
       - 用户注册与登录             → api-user.md / flow-login.md
       - 策略 CRUD                  → api-policy.md / models.md
       - 日志接收 API               → api-log.md               -->
v0.1 - 项目初始化

## 初始化步骤
<!-- 
  当「当前阶段」包含"项目初始化"时，openode 会读取本节来决定初始化的具体内容。
  写清楚需要搭建哪些基础设施，openode 按顺序执行。初始化完成后可删除本节。

  常见初始化项（按需选填）：
  - 项目骨架：创建 main.go、目录结构（cmd/、internal/、pkg/）
  - 依赖管理：go mod init、添加基础依赖（gin/echo、gorm、jwt 等）
  - 数据库：创建数据库连接模块、读取 DATABASE_URL、连接池配置
  - 中间件：日志中间件、CORS、错误恢复、请求 ID 追踪
  - 配置：读取 .env / opencode.jsonc 的配置加载模块
  - 迁移：根据 models.md 创建初始 migration 文件
  - API 骨架：创建路由注册框架、统一响应格式 { code, data, message }
  - 日志：结构化日志（zerolog/zap），输出到 stdout + 文件
  - 测试骨架：测试工具函数、mock 工具、测试数据库配置
  - Docker：Dockerfile 和 docker-compose.yml（如有需要）
  
  如果本节为空，openode 自行判断。
-->

<!-- 填写示例（删掉 <!-- 和 --> 解除注释，按需增删）：
- [ ] Go 项目骨架：cmd/server/main.go、internal/、pkg/ 目录
- [ ] 配置模块：读取 config.yaml，提供配置加载函数
- [ ] HTTP 客户端：Cookie 管理、gzip 压缩、HTTPS 通信
- [ ] 日志：结构化日志，输出到 stdout
- [ ] 数据库：SQLite 初始化（内网环境，见 constraints.md）
- [ ] models.md 初始迁移：创建各实体表
- [ ] Mock 管理平台：cmd/mock-server，见 mock-platform.md
- [ ] 测试骨架：testify 引入
-->

## 待办清单
<!-- opencode 会自动拆解总体目标并填充此区域 -->
- [ ] 分析需求并拆解子任务

## 质量基线（每轮强制执行）
- [ ] 所有现有测试通过
- [ ] 项目构建通过（编译/打包无错误）
- [ ] lint / typecheck 零错误
- [ ] 关键路径有测试覆盖

## 特殊约束
<!-- 如有特殊约束在此说明，如：必须兼容 IE11、不能使用外部 CDN、内存限制 < 512MB 等 -->
<!-- 示例：内网离线开发的依赖约束 -->
- **离线依赖**：使用 `go mod vendor` 管理，vendor/ 已提交 git。禁止 `go get`/`go mod download`。如需新依赖，写入 `.nightshift/deps-needed.txt`，等人工下载后继续。

## 上次中断点
<!-- opencode 在每个任务开始前更新此字段，任务完成后清空。如果会话被中断，下次启动时据此恢复。 -->
无

## 最后一轮报告摘要
[opencode 自动更新，人类可在此补充批注]
