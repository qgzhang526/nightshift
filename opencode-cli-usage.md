# OpenCode 终端版使用手册

## 1. 安装

### 1.1 前置依赖

- **Node.js 18+**：必需，离线机需预先安装（安装方法见下方）
- **glibc 2.31+**：Ubuntu 24.04 自带
- **Git**：版本管理相关功能需要（`apt install git`）

#### Node.js 在线安装

```bash
# 方式一：NodeSource 仓库
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo bash -
sudo apt install -y nodejs

# 方式二：nvm（可管理多版本）
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
source ~/.bashrc
nvm install 22

# 方式三：官方二进制（无需 root）
wget https://nodejs.org/dist/latest-v22.x/node-v22.22.3-linux-x64.tar.xz
tar -xJf node-v22.22.3-linux-x64.tar.xz
sudo cp -r node-v22.22.3-linux-x64/bin/* /usr/local/bin/
sudo cp -r node-v22.22.3-linux-x64/lib/* /usr/local/lib/
sudo cp -r node-v22.22.3-linux-x64/include/* /usr/local/include/
sudo cp -r node-v22.22.3-linux-x64/share/* /usr/local/share/
```

#### Node.js 离线安装

```bash
# 1. 从有网机器下载（已在安装包中附带：node-v22.22.3-linux-x64.tar.xz）
# 2. 拷贝到离线机，解压安装
tar -xJf node-v22.22.3-linux-x64.tar.xz
sudo cp -r node-v22.22.3-linux-x64/bin/* /usr/local/bin/
sudo cp -r node-v22.22.3-linux-x64/lib/* /usr/local/lib/
sudo cp -r node-v22.22.3-linux-x64/include/* /usr/local/include/
sudo cp -r node-v22.22.3-linux-x64/share/* /usr/local/share/

# 3. 验证
node --version   # 应输出 v22.22.3
npm --version    # 应输出 10.x.x
```

### 1.2 版本选择

| CPU | 架构 | 应选包 |
|-----|------|--------|
| 志强 E5/E3 v1/v2 (Sandy/Ivy Bridge，无 AVX2) | x64 | `opencode-linux-x64-baseline.tar.gz` |
| 志强 E5 v3+ (Haswell+，有 AVX2) | x64 | `opencode-linux-x64.tar.gz` |
| Alpine Linux | x64 | `opencode-linux-x64-musl.tar.gz` |

> `baseline` 不依赖 AVX2 指令集，兼容所有 x86_64 CPU，是最保守安全的选择。

### 1.3 在线安装

```bash
# 方式一：curl 一键安装（推荐）
curl -fsSL https://opencode.ai/install.sh | bash

# 方式二：手动下载安装
wget https://github.com/sst/opencode/releases/latest/download/opencode-linux-x64-baseline.tar.gz
tar -xzf opencode-linux-x64-baseline.tar.gz
sudo cp opencode /usr/local/bin/
sudo chmod +x /usr/local/bin/opencode
```

### 1.4 离线安装

```bash
# 1. 从有网机器下载以下文件，一并拷贝到离线机：
#    - opencode-linux-x64-baseline.tar.gz    （OpenCode 二进制）
#    - node-v22.22.3-linux-x64.tar.xz        （Node.js 22 LTS，29.6 MB）
#    - config.tar.gz                          （~/.config/opencode 配置包）
#    - cache.tar.gz                           （~/.cache/opencode 运行时包）

# 2. 安装 Node.js
tar -xJf node-v22.22.3-linux-x64.tar.xz
sudo cp -r node-v22.22.3-linux-x64/bin/*   /usr/local/bin/
sudo cp -r node-v22.22.3-linux-x64/lib/*   /usr/local/lib/
sudo cp -r node-v22.22.3-linux-x64/include/* /usr/local/include/
sudo cp -r node-v22.22.3-linux-x64/share/* /usr/local/share/
node --version   # 验证：v22.22.3

# 3. 安装 OpenCode
tar -xzf opencode-linux-x64-baseline.tar.gz
sudo cp opencode /usr/local/bin/
sudo chmod +x /usr/local/bin/opencode

# 4. 恢复配置和缓存
mkdir -p ~/.config/opencode ~/.cache/opencode
tar -xzf config.tar.gz -C ~/.config/opencode/
tar -xzf cache.tar.gz  -C ~/.cache/opencode/

# 5. 配置 API Key（如果有）
export XT_API_KEY="your-key"

# 6. 启动
opencode
```

### 1.5 配置 API Key

```bash
# 方式一：环境变量
export XT_API_KEY="your-key"           # 对应 provider 名（大写）+ _API_KEY
export HUOSHAN_API_KEY="your-key"

# 方式二：交互式登录
opencode providers login

# 写入 shell 配置永久生效
echo 'export XT_API_KEY="your-key"' >> ~/.bashrc
```

## 2. 启动

```bash
# 交互式 TUI（默认）
opencode                        # 在当前目录启动
opencode /path/to/project       # 在指定项目目录启动

# 单次问答（非交互）
opencode run "帮我写一个 hello world"

# 选项
opencode -m provider/model      # 指定模型
opencode -c                     # 继续上次会话
opencode -s <session-id>        # 继续指定会话
opencode --fork -c              # 从上次会话分叉新会话
opencode --agent <agent-name>   # 使用指定 agent
opencode --pure                 # 不加载插件，纯净模式
```

## 3. 单次问答 `run`

```bash
# 基本用法
opencode run "解释这个项目的结构"

# 指定模型
opencode run -m xt/qwen3.6-27b "分析这段代码"

# 附带文件
opencode run -f src/main.ts "给这个文件加注释"

# 继续上次会话
opencode run -c "继续刚才的话题"

# JSON 格式输出（脚本/管道用）
opencode run --format json "列出所有函数"
```

## 4. 会话管理 `session`

```bash
opencode session list                         # 列出所有会话
opencode session delete <session-id>          # 删除指定会话
```

## 5. 模型与提供商 `providers` / `models`

```bash
opencode providers list                       # 列出已配置的提供商
opencode providers login <url>                # 登录提供商
opencode providers logout                     # 登出

opencode models                               # 列出所有可用模型
opencode models xt                            # 列出指定提供商的模型
```

## 6. 无头服务 `serve`

```bash
opencode serve --port 4096                    # 启动 HTTP 服务
opencode serve --hostname 0.0.0.0 --port 4096 # 允许远程访问

# 客户端连接
opencode attach http://localhost:4096         # 连接到服务端
opencode run --attach http://localhost:4096 "问题"
```

## 7. Agent 管理

```bash
opencode agent list                           # 列出所有 agent
opencode agent create                         # 创建自定义 agent
```

## 8. 插件管理 `plugin`

```bash
opencode plugin superpowers@latest            # 安装插件（全局）
opencode plugin -g <module>                   # 全局安装
```

## 9. 数据操作

```bash
opencode stats                                # 查看 Token 用量统计
opencode export                               # 导出最近会话
opencode export <session-id>                  # 导出指定会话
opencode import <file.json>                   # 导入会话
```

## 10. 其他

```bash
opencode completion bash > opencode-completion.bash  # 生成 Bash 补全
opencode upgrade                              # 升级到最新版
opencode debug                                 # 调试工具
opencode github                                # GitHub 集成
opencode pr 42                                # 拉取并检出一个 PR，启动 opencode
opencode --version                            # 查看版本
```

## 11. 配置文件

配置文件位置：`~/.config/opencode/opencode.jsonc`

```jsonc
{
  // 插件（离线环境用本地路径）
  "plugin": ["./plugins/superpowers.js"],

  // Skills 路径
  "skills": {
    "paths": ["~/.config/opencode/node_modules/superpowers/skills"]
  },

  // 自定义 AI 提供商
  "provider": {
    "xt": {
      "name": "本地模型",
      "npm": "@ai-sdk/openai-compatible",
      "models": {
        "qwen3.6-27b": { "name": "qwen3.6-27b" }
      },
      "options": {
        "baseURL": "http://192.168.137.2:8000/v1"
      }
    }
  }
}
```

### 环境变量

| 变量 | 说明 |
|------|------|
| `OPENCODE_CONFIG_DIR` | 覆盖配置目录 |
| `<PROVIDER>_API_KEY` | 对应的 API Key |

## 12. TUI 内常用操作

进入交互式 TUI 后：

| 操作 | 说明 |
|------|------|
| 输入问题 + `Enter` | 发送消息 |
| `Esc` | 取消当前操作 |
| `/help` | 查看帮助 |
| `/model` | 切换模型 |
| `/agent` | 切换 agent |
| `/session` | 管理会话 |
| `/export` | 导出会话 |
| `Ctrl+C` | 退出 |
