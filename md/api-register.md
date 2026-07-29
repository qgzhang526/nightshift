# API：检测器向管理平台注册与重新注册

<!--
  检测器向管理平台注册
-->

## POST /V2/register/reg_request

检测器向管理平台注册，确认接入的合法性

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |

### 请求体 (JSON)

```go
type iface struct {
	Ip      string `json:"ip"`//必填，单一IP地址类型（如192.168.1.10）
	Netmask string `json:"netmask"`//必填，子网类型（例如192.168.1.0/24）
	Gateway string `json:"gateway"`//必填，单一IP地址类型（如192.168.1.254）
	Mac     string `json:"mac"`//必填，mac地址类型
	Manage  bool   `json:"manage"`//必填，是否为管理口
}
type cpu struct {
	PhysicalId int     `json:"physical_id"`//必填，CPU ID
	Core       int32   `json:"core"`//必填，CPU核心数
	Clock      float64 `json:"clock"`//必填，数值精确到小数点后1位，CPU主频（单位GHz）
}
type disk struct {
	Size   int    `json:"size"`//必填，磁盘大小，单位为GB
	Serial string `json:"serial"`//必填，最长64字节，磁盘序列号
}
type contactInfo struct {
	Name     string `json:"name"`//必填，最长64字节，联系人姓名
	Email    string `json:"email"`//必填，最长64字节，合法邮箱格式
	Phone    string `json:"phone"`//必填，最长32字节，合法电话格式
	Position string `json:"position"`//必填，最长64字节，联系人职务
}
type RegisterInfo struct {
	SoftVersion       string              `json:"soft_version"` //必填，最长32字节，前八位为年月日，下划线后由生产厂商自定义（例如20170205_9527），设备版本信息
	Iface             []iface             `json:"interface"`//必填，检测器网络配置信息
	MemTotal          uint64              `json:"mem_total"`//必填，检测器内存大小，单位为MB
	CpuInfo           []cpu               `json:"cpu_info"`//必填，CPU信息
	DiskInfo          []disk              `json:"disk_info"`//必填，磁盘信息
	Organs            string              `json:"organs"`//必填，最长64字节，检测器部署单位名称信息
	Address           string              `json:"address"`//必填，最长128字节，检测器部署地理位置
	AddressCode       string              `json:"address_code"`//必填，6字节，检测器部署区域行政区域编码
	ContactInfoList   []contactInfo       `json:"contact"`//必填，单位联系人信息
	Memo              string              `json:"memo"`//必填，最长128字节，注册原因说明
	PublicIPAddress   []string            `json:"public_ip_address"`//必填，部署单位公网IP地址，数组元素为单个IP，IP子网，IP范围类型，如无固定公网地址，则为空数组
}

```

### 成功响应 

- 状态码: **200**

```json
{
  "type": 0,//整型
  "message": "成功",//最长64字节
}
```

### 错误响应

```json
{
  "type": 1,//整型
  "message": "无效的检测器ID",//最长64字节，message还可是其他描述信息，由管理平台返回
}
```

---
## POST /V2/register/re_reg_request

检测器向管理平台注册，确认接入的合法性

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |
| Content-Encoding | String | 压缩编码格式 | gzip |

### 请求体 (JSON)

```go
type iface struct {
	Ip      string `json:"ip"`//必填，单一IP地址类型（如192.168.1.10）
	Netmask string `json:"netmask"`//必填，子网类型（例如192.168.1.0/24）
	Gateway string `json:"gateway"`//必填，单一IP地址类型（如192.168.1.254）
	Mac     string `json:"mac"`//必填，mac地址类型
	Manage  bool   `json:"manage"`//必填，是否为管理口
}
type cpu struct {
	PhysicalId int     `json:"physical_id"`//必填，CPU ID
	Core       int32   `json:"core"`//必填，CPU核心数
	Clock      float64 `json:"clock"`//必填，数值精确到小数点后1位，CPU主频（单位GHz）
}
type disk struct {
	Size   int    `json:"size"`//必填，磁盘大小，单位为GB
	Serial string `json:"serial"`//必填，最长64字节，磁盘序列号
}
type contactInfo struct {
	Name     string `json:"name"`//必填，最长64字节，联系人姓名
	Email    string `json:"email"`//必填，最长64字节，合法邮箱格式
	Phone    string `json:"phone"`//必填，最长32字节，合法电话格式
	Position string `json:"position"`//必填，最长64字节，联系人职务
}
type RegisterInfo struct {
	SoftVersion       string              `json:"soft_version"` //必填，最长32字节，前八位为年月日，下划线后由生产厂商自定义（例如20170205_9527），设备版本信息
	Iface             []iface             `json:"interface"`//必填，检测器网络配置信息
	MemTotal          uint64              `json:"mem_total"`//必填，检测器内存大小，单位为MB
	CpuInfo           []cpu               `json:"cpu_info"`//必填，CPU信息
	DiskInfo          []disk              `json:"disk_info"`//必填，磁盘信息
	Organs            string              `json:"organs"`//必填，最长64字节，检测器部署单位名称信息
	Address           string              `json:"address"`//必填，最长128字节，检测器部署地理位置
	AddressCode       string              `json:"address_code"`//必填，6字节，检测器部署区域行政区域编码
	ContactInfoList   []contactInfo       `json:"contact"`//必填，单位联系人信息
	Memo              string              `json:"memo"`//必填，最长128字节，注册原因说明
	PublicIPAddress   []string            `json:"public_ip_address"`//必填，部署单位公网IP地址，数组元素为单个IP，IP子网，IP范围类型，如无固定公网地址，则为空数组
}

```

### 成功响应 

- 状态码: **200**

```json
{
  "type": 0,//整型
  "message": "成功",//最长64字节
}
```

### 错误响应

```json
{
  "type": 1,//整型
  "message": "无效的检测器ID",//最长64字节，message还可是其他描述信息，由管理平台返回
}
```
---

## POST /V2/register/regstatus

查询注册是否通过审核

### 请求头

| 请求头参数 | 参数类型 | 说明 | 示例 |
|------|------|------|------|
| User-Agent | String | 用户代理 | 220299010001/20170205_MMMM(NNNN) |
| Content-Type | String | 数据类型 | application/json;charset=UTF-8 |


### 成功响应 

- 状态码: **200**

```json
{
  "type": 0,//整型
  "message": "成功",//最长64字节
}
```

### 错误响应1

```json
{
  "type": 1,//整型
  "message": "无效的检测器ID",//最长64字节，message还可是其他描述信息，由管理平台返回
}
```

### 错误响应2

```json
{
  "type": 2,//整型
  "message": "审核中",//最长64字节，message还可是其他描述信息，由管理平台返回
}
```
