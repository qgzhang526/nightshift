# API：扩展数据上报接口

<!--
  检测器向管理平台上报扩展数据
-->
## POST /V2/externded/data

扩展数据上报

### 请求体 (JSON)

| 字段 | 类型 | 必填 | 约束 | 说明 |
|------|------|------|------|------|
| username | string | 是 | 3-64 字符，字母数字下划线 | 登录名 |
| password | string | 是 | 6-128 字符 | 明文密码 |
| email | string | 否 | 合法邮箱格式 | 邮箱 |

### 成功响应

- 状态码: **201 Created**

```json
{
  "userId": "uuid-string",
  "username": "testuser",
  "email": "test@example.com",
  "role": "viewer",
  "createdAt": "2026-01-01T00:00:00Z"
}
```

### 错误响应

| 状态码 | 错误码 | 说明 |
|--------|--------|------|
| 400 | USERNAME_TAKEN | 用户名已被占用 |
| 400 | INVALID_USERNAME | 用户名格式不合法 |
| 400 | WEAK_PASSWORD | 密码不符合强度要求 |
| 400 | INVALID_EMAIL | 邮箱格式不合法 |

```json
{
  "error": {
    "code": "USERNAME_TAKEN",
    "message": "用户名已被占用"
  }
}
```
