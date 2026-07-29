# 通信协议

<!--
  互联网自监管检测器与管理平台建立连接时所使用的应用协议和IP地址信息。
-->

## 请求头格式

协议：//IP地址:端口号/接口路径

### URL参数含义对照表

| 参数 | 含义 |
|------|------|
| 协议 | 使用HTTPS协议进行通信，且仅支持HTTPS协议 |
| IP地址 | 管理平台IP地址或域名 |
| 端口号 | 开放的TCP服务端口 |
| 接口路径 | 接口的访问路径 |

### 请求行

检测器与管理平台建立连接后，向管理平台发送需要请求的接口所在的访问路径、请求方法和使用协议版本。
请求行格式： 请求方法 接口路径 HTTP/协议版本 CRLF

### 请求消息报头

示例：
User-Agent: 220299010001/20170205_MMMM(NNNN)
Cookie: SESSION=V2ASD32REDSF324234QW3E
Content-Type: application/json
Content-Encoding: gzip
Accept-Encoding: gzip,deflate

| 参数 | 说明 |
|------|------|
| User-Agent | 标识请求发起的检测器身份，格式为device_id/soft_version(vendor_name) ,其中device_id为设备id，soft_version为软件版本号, vendor_name为厂商英文名|
| Cookie | 检测器通过管理平台认证后，管理平台为检测器分配的唯一会话标识（Set-Cookie）,检测器后续所有请求都需要携带该标识 |
| Content-Type | POST请求提交数据时的数据类型 |
| Accept-Encoding | 可以事先声明一系列的可以支持的压缩模式，gzip是必须支持的 |
| Content-Encoding | 请求或响应体的压缩编码格式 |
| 附加参数 | 允许自定义附加参数 |

### 请求消息正文

使用POST提交数据和文件时使用请求消息正文传输数据。如果不需要传递参数也可不包含请求消息正文。数据编码格式采用UTF-8。

## 协议响应

### 响应状态行

HTTPS响应包含响应状态行、响应消息报头、响应消息正文三部分。
响应状态行参数和状态号如下：

| 参数 | 含义 |
|------|------|
| HTTP协议版本 | 仅支持使用HTTPS |
| 状态号 | 参见响应状态描述表 |
| 状态描述 | 参见响应状态描述表 |
| CRLF | 回车和换行 |

响应状态描述表
| 状态号 | 状态描述 | 说明 |
|------|------|------|
|  200 | OK | 请求成功 |
| 302 | Redirect | 重定向 |
| 400 | Bad Request | 请求参数或语法错误，管理平台无法处理 |
| 401 | Unauthorized | 请求接口未授权时无法访问 |
| 403 | Forbidden | 拒绝提供服务 |
| 404 | Not Found | 接口路径不存在 |
| 500 | Internal Server Error | 服务端系统错误 |
| 900 | DataFormatCheckingError | 数据格式校验错误，检测器收到该错误码之后不再重传数据，检测器需要在本地对该错误进行日志记录 |

### 响应消息报头

| 参数 | 含义 |
|------|------|
| Server | Server名称 |
| Location | 状态码为302时，需通过本参数声明重定向的URL地址 |
| X-MD5 | 状态码为200时，且响应正文内容是文件时，通过本参数来生命该返回结果的MD5值 |
| Set-Cookie | 由服务端发送用于客户端创建Cookie |
| Content-Encoding | 请求或响应体的压缩编码格式 |
| 附加参数 | 允许自定义附加参数 |
