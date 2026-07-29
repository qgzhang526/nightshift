# 场景：[场景名称]

<!--
  流程文件说明：
  - 放在 specs/ 目录下，agent 会自动读取
  - 一个文件可以包含多个场景
  - 用「前置条件」「步骤」「后置条件」三段式结构
  - 每个步骤标注调用的 API（引用 specs/ 中的接口定义）
  - agent 会按步骤顺序实现，并用后置条件来写集成测试

  支持两种扩展语法：

  1. 分叉（条件跳转）：
     步骤中根据响应字段分流到不同路径：
     ```
     #### 路径 A：field = "value"
     → 跳转到 步骤X
     #### 路径 B：field = "value2"
     → 跳转到 [流程失败]
     ```

  2. 轮询（循环重试）：
     带 [轮询] 标记的步骤会被循环执行：
     ```
     ### 步骤N-R [轮询]
     - 重试目标：重新执行 步骤N
     - 重试间隔：N 秒
     - 最大次数：N 次
     - 超时行为：跳转到 [流程失败]
     ```
-->

## 前置条件
- [数据库/缓存/第三方服务的初始状态]
- [例如：系统中无该用户记录]

## 步骤

### 步骤1：[操作描述]
调用 `[HTTP方法] [API路径]`（参考 [spec文件]）
- 请求字段：
  - `field1`: [类型/说明]
  - `field2`: [类型/说明]
- 预期响应：
  - 状态码: [200/201/...]
  - 响应体字段：
    - `resultField1`: [说明]

    **根据响应中 `[字段]` 分流（可选）：**

    #### 路径 A：字段 = "值A"
    → 跳转到 **步骤X**

    #### 路径 B：字段 = "值B"
    → 跳转到 **[流程失败]**

### 步骤2：[操作描述]
调用 `[HTTP方法] [API路径]`（参考 [spec文件]）
- 从步骤1取得 `[字段名]` 作为本步骤的输入
- ...

### 步骤N-R [轮询]（可选：需要循环重试时使用）
- **重试目标：** 重新执行步骤N
- **重试间隔：** 2 秒
- **最大次数：** 60 次
- **超时行为：** 跳转到 **[流程失败]**，原因 "xxx超时"

### [流程失败]
任何路径到达此处表示流程未成功完成，对应的失败后置条件生效。

## 后置条件

### 成功路径
- [各步骤全部执行成功后的状态]

### 失败路径（可选）
- [描述对应失败分支后的状态]

---

# 示例 1：线性场景（用户注册并下单）

## 前置条件
- 系统中无该用户记录 (username: "testuser")
- 商品 SKU-001 库存充足（>0）

## 步骤

### 步骤1：注册新用户
调用 `POST /api/register`（参考 specs/api-user.md）
- 请求字段：
  - `username`: string, 必填, 3-20字符
  - `password`: string, 必填, 6-100字符
  - `email`: string, 必填, 合法邮箱格式
- 预期响应：
  - 状态码: 201
  - 响应体字段：
    - `userId`: string, 新用户ID
    - `token`: string, JWT 访问令牌

### 步骤2：使用 token 创建订单
调用 `POST /api/orders`（参考 specs/api-order.md）
- 从步骤1取得 `token` 放入请求头 `Authorization: Bearer {token}`
- 从步骤1取得 `userId` 作为请求体字段
- 请求字段：
  - `userId`: string, 必填
  - `items`: array, 必填
    - `sku`: string
    - `quantity`: integer
- 预期响应：
  - 状态码: 201
  - 响应体字段：
    - `orderId`: string
    - `total`: number
    - `status`: "pending"

### 步骤3：查询订单验证状态
调用 `GET /api/orders/{orderId}`（参考 specs/api-order.md）
- 从步骤2取得 `orderId` 填入路径
- 请求头: `Authorization: Bearer {token}` (同步骤1的token)
- 预期响应：
  - 状态码: 200
  - 响应体字段：
    - `orderId`: 与步骤2一致
    - `status`: "pending"
    - `items`: 包含 SKU-001, quantity: 1

## 后置条件
- 数据库 user 表新增 1 条记录 (username: "testuser")
- 数据库 order 表新增 1 条记录 (status: "pending")
- 商品 SKU-001 库存减 1
- 步骤3中再次查询订单能复现步骤2的结果

---

# 示例 2：分叉+轮询场景（用户注册 → 审核 → 认证）

## 前置条件
- 系统中无该用户记录 (username: "newuser")
- 管理员已启用自动审核策略

## 步骤

### 步骤1：发起注册
调用 `POST /api/auth/register`（参考 specs/api-user.md）
- 请求字段：
  - `username`: "newuser"
  - `password`: "Pass@123456"
  - `email`: "newuser@example.com"
- 预期响应：
  - 状态码: 201
  - 响应体字段：
    - `registerId`: string, 注册申请 ID
    - `status`: "pending"

从响应中取出 `registerId`，后续步骤使用。

### 步骤2：查询注册状态
调用 `GET /api/register/{registerId}/status`（参考 specs/api-user.md）
- 从步骤1取得 `registerId` 填入路径
- 预期响应：
  - 状态码: 200
  - 响应体字段：
    - `status`: "pending" | "approved" | "rejected"
    - `reason`: string, 拒绝原因（仅 status=rejected 时）

**根据 `status` 分流：**

#### 路径 A：status = "审核通过"
→ 跳转到 **步骤3**（不再轮询，直接认证）

#### 路径 B：status = "审核不通过"
→ 跳转到 **[流程失败]**

#### 路径 C：status = "审核中"
→ 跳转到 **步骤2-R**（进入轮询等待）

### 步骤2-R [轮询]
- **重试目标：** 重新执行步骤2
- **重试间隔：** 2 秒
- **最大次数：** 150 次（总计 5 分钟）
- **超时行为：** 跳转到 **[流程失败]**，原因 "注册审核超时"
- **说明：** 每次重试执行步骤2，重新判断 status。若 status 变为"审核通过"则跳转步骤3；变为"审核不通过"则跳转失败；仍为"审核中"则继续等待

### 步骤3：执行认证（登录）
调用 `POST /api/auth/login`（参考 specs/api-user.md）
- 请求字段：
  - `username`: "newuser"（同步骤1）
  - `password`: "Pass@123456"（同步骤1）
- 预期响应：
  - 状态码: 200
  - 响应体字段：
    - `token`: JWT 访问令牌
    - `userId`: 用户 ID

### [流程失败]
任何路径到达此处表示流程未成功完成，对应失败后置条件生效。

## 后置条件

### 成功路径（步骤1 → 2 → 2-R → 3）
- 数据库 user 表新增 1 条记录（username: "newuser", status: "active"）
- 步骤3 返回有效 JWT token
- `GET /api/users/{userId}` 可查询到该用户

### 拒绝路径（步骤1 → 2 → rejected）
- 数据库 register 表记录状态为 "rejected"
- 数据库 user 表无新增记录

### 超时路径（步骤1 → 2 → 2-R 耗尽 → 超时）
- 数据库 register 表记录状态仍为 "pending"
- 数据库 user 表无新增记录
