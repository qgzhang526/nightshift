# 内网部署步骤

1. 将 `nightshift/` 目录打包拷贝到内网服务器
2. 运行 `chmod +x nightshift/*.sh`
3. 用 `init-project.sh` 创建新项目，编辑 `NIGHTSHIFT.md` 填入业务目标
4. 配置 cron，指向 `nightly.sh <项目路径> <分钟数>`
5. 每天看 `reports/` 下的日报审视进度

## 前置条件

- Ubuntu 24.04 LTS
- Go 1.22+（`apt install golang-go`）
- opencode（见 `opencode-cli-usage.md`）
- git
