# 腾讯云智能体开发平台安装配置指南

本文档介绍腾讯云智能体开发平台（下文简称为ADP）在IaaS产品的部署方案，详细说明各配置项的用途、相关腾讯云产品推荐以及部署配置示例。

---

## 目录

### 第一部分：values配置指南
- [全局配置 (global)](#全局配置-global)
  - [基础配置](#基础配置)
  - [RSA 密钥配置](#rsa-密钥配置)
  - [密钥管理配置 (secrets)](#密钥管理配置-secrets)
  - [第三方 CA 注入 (thirdPartyCA)](#第三方-ca-注入-thirdpartyca)
  - [通用加密根密钥 (credential)](#通用加密根密钥-credential)
- [基础组件配置 (components)](#基础组件配置-components)
  - [数据库配置](#数据库配置)
  - [Redis 配置](#redis-配置)
  - [Elasticsearch 配置](#elasticsearch-配置)
  - [对象存储配置](#对象存储配置)
  - [Kafka 消息队列配置](#kafka-消息队列配置)
  - [ClickHouse 配置](#clickhouse-配置)
- [Agent Runtime 配置 (agentRuntime)](#agent-runtime-配置-agentruntime)
  - [共享存储 FileVolume](#共享存储-filevolume)
  - [敏感凭证代理密钥 (agentSecretVault)](#敏感凭证代理密钥-agentsecretvault)
- [可观测性配置 (observability)](#可观测性配置-observability)
  - [CLS 日志收集配置](#cls-日志收集配置)
  - [Prometheus 监控配置](#prometheus-监控配置)
  - [APM 链路追踪配置](#apm-链路追踪配置)
  - [天机阁 TPS 可观测栈](#天机阁-tps-可观测栈)
- [内容安全配置 (contentSecurity)](#内容安全配置-contentsecurity)
- [微信第三方平台配置 (wechat)](#微信第三方平台配置-wechat)
- [智能体门户配置 (portal)](#智能体门户配置-portal)
- [OneID 接入 (oneid)](#oneid-接入-oneid)
- [业务配置](#业务配置)
- [自定义注解与标签](#自定义注解与标签)
- [快速配置清单](#快速配置清单)

### 第二部分：服务器选型及部署建议
- [服务器推荐配置](#服务器推荐配置)
- [总费用预估](#总费用预估)
- [部署建议](#部署建议)

---

## 全局配置 (global)

### 基础配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `clusterSize` | ✅ 必填 | 集群规模，默认minimal | 可选值：minimal/standard/recommended<br/>minimal 模式单副本部署，需3台16核32G服务器；<br/>standard模式双副本部署，需6台16核32G服务器；<br/>recommend模式三副本部署，需10台16核32G服务器。<br/>除副本数差异外，随集群规模扩大，各服务的CPU、内存request值也会相应调高。<br/>服务器配置参见：[服务器推荐配置](#服务器推荐配置) |
| `clb` | ✅ 必填 | 负载均衡 CLB 域名 | 需要给clb绑定一个自定义域名，例如：`xx-adp.xyz.com` |
| `clbId` | ✅ 必填 | CLB 实例 ID | `lb-h7m35y2x` |
| `scheme` | ✅ 必填 | 协议类型 | `http` 或 `https` |
| `clbScheme` | ✅ 必填 | 协议类型 | `http` 或 `https`，默认与 scheme 保持一致。适用场景：当 CLB 与后端应用集群之间存在协议卸载（SSL Offload）时配置此项 |
| `clbCertId` | 条件必填 | CLB HTTPS 证书 ID（scheme 为 https 时必填） | `abcdef123456` |
| `checkK8sResources` | ✅ 必填 | 是否关闭 k8s 资源检查，使用超级节点时需要设置 false | `true` 或 `false` |
| `internalClb.enabled` | ✅ 可选 | 是否开启内网clb配置 | `true` 或 `false`，默认保持false即可。适用于 内网用户和公网用户使用同一域名访问 ADP 平台的情况 |
| `internalClb.clbId` | 条件必填 | 内网CLB 实例 ID | lb-h7m35y1y |
| `secapi_enable` | ⚪ 选填 | 是否开启 secapi，建议保持默认 `false` | `false` |
| `imageRegistry` | ⚪ 选填 | 镜像仓库地址（勿动） | `"ccr.ccs.tencentyun.com"` |
| `channelUin` | ⚪ 选填 | 公有云计费账号 UIN，通过环境变量 `ADP_UIN` 注入需要查询资源消耗明细的服务 | `"100000000000"` |

**购买链接：** https://console.cloud.tencent.com/clb/instance

**规格配置：**

| 配置类型 | 带宽上限 | 适用场景 |
|----------|----------|----------|
| 最小配置 | 128 Mbps | 开发测试、PoC 验证 |
| 标准配置 | 512 Mbps | 生产环境、中小规模 |
| 推荐配置 | 1024 Mbps | 生产环境、大规模 |

**配置说明：**
- 实例类型：应用型负载均衡（推荐）
- 网络类型：公网或内网（根据实际需求选择）
- IP 版本：IPv4 或 IPv6
- 计费模式：按带宽计费或按使用流量计费
- 部署区域：建议与 TKE 集群相同地域
- 支持跨可用区部署，提高可用性

> **注意**：CLB 价格与实例费用、带宽费用相关，具体价格请参考腾讯云官网计费说明。

---

### RSA 密钥配置

用于前后端敏感数据加解密传输。

| 配置项 | 必填 | 说明 |
|--------|------|------|
| `rsa.privateKey` | ✅ 必填 | RSA 私钥（Base64 编码）|
| `rsa.publicKey` | ✅ 必填 | RSA 公钥（Base64 编码）|

> **注意**：私钥必须是 PKCS#1 格式（PEM 头 `-----BEGIN RSA PRIVATE KEY-----`），可用 `head -1 private.pem` 确认。

**生成方式（macos）：**

```bash
# 1. 生成私钥
openssl genrsa -out private.pem 2048

# 2. 生成公钥
openssl rsa -in private.pem -pubout -out public.pem

# 3. Base64 编码
cat private.pem | base64 -w 0 > privateKey.txt
cat public.pem | base64 -w 0 > publicKey.txt
```
**生成方式（linux）：**

```bash
# 1. 生成私钥（按本机 openssl 版本二选一）
#    OpenSSL 3.x 及以上:   openssl genrsa -traditional -out private.pem 2048
#    OpenSSL 1.1.1 及更早: openssl genrsa -out private.pem 2048

# 2. 从私钥生成对应的公钥
openssl rsa -in private.pem -pubout -out public.pem

# 3. 将私钥进行Base64编码（不换行）
base64 -w 0 private.pem > privateKey.txt

# 4. 将公钥进行Base64编码（不换行）
base64 -w 0 public.pem > publicKey.txt
```
---

### 密钥管理配置 (secrets)

统一密钥入口，通过 `provider` 切换凭证来源。两种模式产出的 Secret 名称（`infra-credentials`）与 key 完全一致，上层业务无感知。

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `secrets.provider` | `native` | ✅ 必填 | `native`：由 values 中的明文密码生成 Secret；`vault`：由 ESO 从 Vault 同步为同名 Secret |
| `secrets.vault.address` | `""` | 条件必填（vault） | Vault 服务地址，含协议与端口，如 `https://vault.example.com:8200` |
| `secrets.vault.mount` | `secret` | 条件必填（vault） | KV v2 存储入口，如 `secret` |
| `secrets.vault.path` | `""` | 条件必填（vault） | 密钥路径，须与 Vault 中实际写入路径一致，如 `adp/customer-prod/infra` |
| `secrets.vault.role` | `adp-role` | 条件必填（vault） | Vault Kubernetes Auth 角色名，须与 Vault 侧 role 一致 |
| `secrets.vault.authMount` | `adp-auth` | ⚪ 选填 | Vault Kubernetes Auth 挂载点，须与 Vault 侧 `auth enable -path` 一致 |
| `secrets.vault.serviceAccount` | `adp-vault-sa` | 条件必填（vault） | 用于 Vault 登录的 SA 名，由 Chart 自动创建，须与 role 绑定一致 |
| `secrets.vault.audience` | `adp-audience` | 条件必填（vault） | SA Token 的 aud 声明，须与 Vault role 的 audience 一致 |
| `secrets.vault.waitTimeout` | `300` | ⚪ 选填 | 初始化等待 Secret 的上限（秒），须小于部署预检查的 600 秒超时 |
| `secrets.vault.caSecret` | `""` | 条件必填（自签/私有 CA） | 集群内保存 Vault CA 证书的 Secret 名，key 固定为 `ca.crt` |
| `secrets.vault.refreshInterval` | `300s` | ⚪ 选填 | ESO 同步周期 |

**使用 `provider: vault` 的前置条件：**

1. TKE 集群已安装 `external-secrets` 组件（支持 `external-secrets.io/v1`）；
2. Vault 侧已完成 KV v2 存储、Kubernetes Auth 挂载、role 与只读 policy 配置，并写入 ADP 所需密钥字段（21 个基础字段，启用 COS STS 时最多 23 个）；
3. TKE 与 Vault 双向网络放通，HTTPS 场景提供 CA 证书。

> `provider: vault` 时，`components.db/redis/es.password`、`components.s3.cos.secretId/secretKey`、`contentSecurity.secretId/secretKey` 不再参与渲染，可留空或保留占位符。

```yaml
global:
  secrets:
    provider: "vault"
    vault:
      address: "https://vault.example.com:8200"
      mount: "secret"
      path: "adp/customer-prod/infra"
      role: "adp-role"
      authMount: "adp-auth"
      serviceAccount: "adp-vault-sa"
      audience: "adp-audience"
      waitTimeout: 300
      caSecret: "adp-vault-ca"
      refreshInterval: "300s"
```

---

### 第三方 CA 注入 (thirdPartyCA)

客户内网系统（CRM / ERP 等）由客户自有 CA 签发证书时，可把 CA 注入业务 Pod 的信任链，否则访问报 `x509: certificate signed by unknown authority`。

| 配置项 | 必填 | 说明 |
|--------|------|------|
| `thirdPartyCA.enabled` | ⚪ 选填 | 是否启用，默认 `false`；关闭时不创建 Secret，Pod 也不注入挂载 |
| `thirdPartyCA.certs` | 条件必填 | 必须是**列表**，每项含 `name`（只允许小写字母、数字、中划线）与 `crt`（PEM 原文，不要 base64） |

只注入公钥：Secret `adp-third-party-ca` 由平台创建，消费方通过只读目录 + `SSL_CERT_DIR` 使用，不修改默认信任链。

```yaml
global:
  thirdPartyCA:
    enabled: true
    certs:
      - name: crm
        crt: |
          -----BEGIN CERTIFICATE-----
          MIIFazCCA1OgAwIBAgIUQZ...
          -----END CERTIFICATE-----
```

---

### 通用加密根密钥 (credential)

两段分量合并出 16 字节（AES-128）根密钥，供需要对称加密落库的服务引用（当前消费方：credential-config 加密存库的凭证）；`aes32` 用于 WorkBuddy Skill 同步的加密（AES-256，单段）。

| 配置项 | 必填 | 说明 |
|--------|------|------|
| `credential.aes16_part1` | ✅ 必填 | 16 字节的 base64 编码，两段须等长且互不相同 |
| `credential.aes16_part2` | ✅ 必填 | 同上 |
| `credential.aes32` | ✅ 必填 | 32 字节的 base64 编码，单段 |

```bash
# aes16_part1 / aes16_part2 各执行一次
openssl rand -base64 16
# aes32
openssl rand -base64 32
```

> ⚠️ 每套环境必须独立生成，且**首次填定后不可更改**——修改后已加密入库的数据将无法解密。

```yaml
global:
  credential:
    aes16_part1: "<YOUR_CREDENTIAL_AES16_PART1>"
    aes16_part2: "<YOUR_CREDENTIAL_AES16_PART2>"
    aes32: "<YOUR_CREDENTIAL_AES32>"
```

---

## 基础组件配置 (components)

所有组件配置统一放在 `global.components` 下，每个组件包含：
- `vendor`: 云厂商标识 (tencent/aws/alibaba/azure/gcp/huawei/self)
- `providerType`: 具体产品类型，结合 vendor 唯一标识组件实现

> **重要提示**：所有组件（数据库、Redis、ES、COS、VDB 等）应与 TKE 集群部署在**同一地域**，以获得最佳网络性能和最低延迟。

### 数据库配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `components.db.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.db.providerType` | ✅ 必填 | 产品类型 | `tdsql` 或 `mysql` |
| `components.db.host` | ✅ 必填 | 数据库主机地址 | `192.168.8.81` |
| `components.db.port` | ✅ 必填 | 数据库端口 | `3306` |
| `components.db.user` | ✅ 必填 | 数据库用户名 | `adp-test` |
| `components.db.password` | ✅ 必填 | 数据库密码 | `your-password` |

**providerType 可选值：**
- tencent: `tdsql` 或 `mysql`

**购买链接：** 

tdsql -> https://console.cloud.tencent.com/tdsqld/instance-tdmysql

mysql -> https://console.cloud.tencent.com/cdb/instance

**要求：**
- TDSQL-MySQL 8.0 或 MySQL 8.4
- 字符集必须设置为 `UTF8MB4`
- 表名大小写敏感必须设置为**不敏感**（`lower_case_table_names = 1`）
- 需要提前创建用户，并授予相应权限
- **关闭表字段必须有主键的设置**
- 不支持的密码特殊字符：单引号`SQUOTE`

**规格配置：**

| 配置类型 | CPU | 内存 | 存储 | 适用场景 | 月费用（元/月） |
|----------|-----|------|------|----------|----------------|
| 最小配置 | 2核 | 4GB | 50GB | 开发测试、PoC 验证 | 330 |
| 标准配置 | 4核 | 8GB | 200GB | 生产环境、中小规模 | 700 |
| 推荐配置 | 8核 | 32GB | 1000GB | 生产环境、大规模 | 3000 |

**配置说明：**

- 数据库版本：TDSQL-MySQL 8.0 或 MySQL 8.4
- 物理备份方式：物理复制（强同步）
- 字符集：UTF8MB4
- 表名大小写敏感：不敏感（可迁移）
- InnoDB 页面大小：16KB
- 备份空间：免费赠送实例存储容量的 100%
- 部署区域：与 TKE 集群相同地域

TDSQL:
- 分片数：2 个分片
- 逻辑分区数：64 个

MySQL:
- 节点数：至少双节点（主备）


> **价格说明**：以上价格基于 1 个月购买周期预估，实际价格可能因地域、优惠活动等因素有所差异。长期使用建议购买更长周期以获取折扣。

---

### Redis 配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `components.redis.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.redis.providerType` | ✅ 必填 | 产品类型 | `crs` |
| `components.redis.cluster` | ✅ 必填 | 集群模式 | `master` |
| `components.redis.hosts` | ✅ 必填 | Redis 主机地址列表 | `["192.168.6.10"]` |
| `components.redis.port` | ✅ 必填 | Redis 端口 | `6379` |
| `components.redis.password` | ✅ 必填 | Redis 密码 | `your-password` |

**providerType 可选值：**
- tencent: `crs`

**购买链接：** https://cloud.tencent.com/product/crs

**要求：**
- Redis 7.0+ 版本
- 支持单机版或集群版
- 密码特殊字符仅支持：`! $ & ( ) * , - . : ; = @ _ ~`

**规格配置：**

| 配置类型 | 内存 | 连接数 | 适用场景 | 月费用（元/月） |
|----------|------|--------|----------|----------------|
| 最小配置 | 2GB | 10000 | 开发测试、PoC 验证 | 35 |
| 标准配置 | 4GB | 10000 | 生产环境、中小规模 | 70 |
| 推荐配置 | 8GB | 10000 | 生产环境、大规模 | 140 |

**配置说明：**
- 产品版本：Redis 版（推荐）
- 兼容版本：Redis 7.0+
- 架构版本：标准架构（1 主 1 副本）
- 性能规格：标准性能版
- 部署区域：建议与 TKE 集群相同地域（如：北京五区）
- 可用区部署：支持多可用区部署

> **价格说明**：以上价格基于 1 个月购买周期预估，实际价格可能因地域、优惠活动等因素有所差异。长期使用建议购买更长周期以获取折扣。

---

### Elasticsearch 配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `components.es.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.es.providerType` | ✅ 必填 | 产品类型 | `es` |
| `components.es.hosts` | ✅ 必填 | ES 主机地址列表 | `["192.168.6.16"]` |
| `components.es.port` | ✅ 必填 | ES 端口 | `9200` |
| `components.es.user` | ✅ 必填 | ES 用户名 | `elastic` |
| `components.es.password` | ✅ 必填 | ES 密码 | `your-password` |

**providerType 可选值：**
- tencent: `es`

**购买链接：** https://cloud.tencent.com/product/es

**要求：**
- Elasticsearch 8.16.1及以上版本
- 建议至少 3 节点集群
- 不支持的密码特殊字符：`+`、单引号`SQUOTE`，以及不支持`%xx` 形式，例如 `%12`、`%2F`

**规格配置：**

| 配置类型 | 节点数 | CPU/节点 | 内存/节点 | 存储/节点 | 适用场景 | 月费用（元/月） |
|----------|--------|----------|-----------|-----------|----------|----------------|
| 最小配置 | 3 | 2核 | 4GB | 100GB | 开发测试、PoC 验证 | 650 |
| 标准配置 | 3 | 4核 | 8GB | 200GB | 生产环境、中小规模 | 1,950 |
| 推荐配置 | 3 | 8核 | 16GB | 200GB | 生产环境、大规模 | 3,300 |

**配置说明：**
- 产品版本：Elasticsearch 标准版（推荐）
- 兼容版本：8.16.1（支持多个版本可选）
- 节点类型：标准型
- 存储类型：增强型 SSD 云硬盘
- 部署方式：单可用区部署（3 节点）
- 部署区域：建议与 TKE 集群相同地域（如：北京八区）
- 支持磁盘自动扩容

> **价格说明**：以上价格基于 1 个月购买周期预估，实际价格可能因地域、优惠活动等因素有所差异。长期使用建议购买更长周期以获取折扣。

---

### 对象存储配置

统一使用 `s3` 配置项，通过 `providerType` 区分不同存储类型。

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|-------|
| `components.s3.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.s3.providerType` | ✅ 必填 | 产品类型 | `cos` |
| `components.s3.enableProxy` | ⚪ 选填 | 是否开启S3代理，默认 `false`。`true`：开启代理，S3资源默认设置私有读，资源访问由adp服务代理。`false`：关闭代理，直接访问S3资源，针对部分路径自动设置公有读。 | `false` |

**providerType 可选值：**

- tencent: `cos`

#### COS 专用配置 (providerType=cos 时生效)

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|-----------------------|
| `components.s3.cos.secretId` | ✅ 必填 | 腾讯云 SecretId | `AKIDxxxx` |
| `components.s3.cos.secretKey` | ✅ 必填 | 腾讯云 SecretKey | `xxxxx` |
| `components.s3.cos.appId` | ✅ 必填 | 腾讯云 AppId | 使用引号，防止数值溢出 |
| `components.s3.cos.bucket` | ✅ 必填 | 存储桶名称 | `adp-test-1234567890` |
| `components.s3.cos.region` | ✅ 必填 | 地域 | `ap-guangzhou` |
| `components.s3.cos.domain` | ✅ 必填 | COS 域名后缀 | `myqcloud.com` |
| `components.s3.cos.subPath` | ✅ 必填| 子路径 | `adp-test(必须设置公有读权限)` |
| `components.s3.cos.expireTime` | ⚪ 选填 | 签名过期时间 | `3600s` |
| `components.s3.cos.credentialTime` | ⚪ 选填 | 临时凭证有效期 | `3600s` |
| `components.s3.cos.enableSts` | ⚪ 选填 | 是否启用 STS 临时凭证模式。为 `true` 时，仅通过 STS 模式访问 COS 资源，禁止使用永久 `secretId` / `secretKey`；此时 `stsRoleArn` 必填 | `true` |
| `components.s3.cos.stsRoleArn` | ⚪ 选填 | STS 模式的角色标识，需要在腾讯云控制台创建 CAM 角色，并关联 QcloudTsearchFullAccess、QcloudHunYuanFullAccess、QcloudOCRFullAccess、QcloudLKEAPFullAccess、QcloudCOSFullAccess 权限策略。`enableSts=true` 时必填；如需使用联网搜索能力，还需额外关联 **QcloudWSAFullAccess** 权限策略 | `qcs::cam::uin/1234567890:roleName/CosFull` |

**注意**

- 1、components.s3.cos.secretId及components.s3.cos.secretKey对应的uin账号，
需要授予cos权限、知识引擎原子能力权限（**QcloudLKEAPFullAccess**），另外，同时需要在 https://console.cloud.tencent.com/lkeap/settings 中设置文档解析、文档拆分能力为后付费  
<img src="https://adp-iaas-aio-1406902593.cos.ap-beijing.myqcloud.com/agent-runtime/doc-parse-postpaid.png" width="400">

- 2、如果components.s3.enableProxy设置为false，cos桶中要针对使用的域名进行跨域设置，放开GET、PUT、OPTIONS、HEAD等Method。如果components.s3.enableProxy设置为true则不需要配置。

- 3、如需使用联网搜索能力（智能工作台的 WebSearch / WebFetch 工具），需开通腾讯云联网搜索服务（WSA），购买链接：https://buy.cloud.tencent.com/buywsa 。若启用了 STS 模式（`enableSts=true`），还需在 `stsRoleArn` 对应的 CAM 角色上额外关联 **QcloudWSAFullAccess** 权限策略。

**购买链接：** https://cloud.tencent.com/product/cos 在页面中创建桶，并且创建一个目录给adp使用。

**规格配置：**

| 配置类型 | 存储容量 | 适用场景 |
|----------|----------|----------|
| 最小配置 | 50GB | 开发测试、PoC 验证 |
| 标准配置 | 500GB | 生产环境、中小规模 |
| 推荐配置 | 2TB+ | 生产环境、大规模 |

**配置示例：**

```yaml
components:
  s3:
    vendor: tencent
    providerType: cos
    cos:
      secretId: AKIDxxxx
      secretKey: xxxxx
      appId: 1234567890  #注意此处不加引号
      bucket: adp-test-1234567890
      region: ap-guangzhou
      domain: myqcloud.com
      subPath: "adp-test"
      expireTime: 3600s
      credentialTime: 3600s
```

---

### Kafka 消息队列配置

kafka是可选中间件，如果需要运维管理中的操作日志查询功能，请购买kafka。

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `components.kafka.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.kafka.providerType` | ✅ 必填 | 产品类型 | `kafka` |
| `components.kafka.hosts` | ✅ 必填 | Kafka 主机地址列表 | `["10.0.0.5"]` |
| `components.kafka.port` | ✅ 必填 | Kafka 端口 | `9092` |

**providerType 可选值：**

- tencent: `kafka`

**购买链接：** https://console.cloud.tencent.com/ckafka/instance

**要求：**

- Kafka 2.x 或 3.x 版本
- 支持标准版或专业版

**规格配置：**

| 配置类型 | 实例类型 | 峰值带宽 | 磁盘容量 | Topic数 | 适用场景 | 月费用（元/月） |
|----------|----------|----------|----------|--------|----------|----------------|
| 最小配置 | 标准版 | 40 Mbps | 300GB | 50 | 开发测试、PoC 验证 | 600 |
| 标准配置 | 标准版 | 100 Mbps | 500GB | 150 | 生产环境、中小规模 | 1,200 |
| 推荐配置 | 专业版 | 200 Mbps | 1000GB | 500 | 生产环境、大规模 | 2,400 |

**配置说明：**
- 产品版本：CKafka 标准版（推荐）或专业版
- 兼容版本：Kafka 2.4 / 2.8 / 3.x
- 实例类型：标准版（按量付费）或专业版（包年包月）
- 消息保留时间：1~30 天可配置
- 分区数：自动分配，标准版最多 500 个分区/实例
- 副本数：标准版支持 2~3 副本
- 部署区域：建议与 TKE 集群相同地域
- 支持公网访问和内网访问

**使用说明：**
- 主要用于 审计及统计
- Topic: `adp_platform_metrology_event_report`、`adp_topic_doc_convert_test`、`adp_pack_pay`、`adp_audit_log_prod`、`adp_msg_record_binlog`、`adp_t_check_task-formal`、`adp_platform_metrology_report`、`adp_event_report_prod`、`topic_doc_convert_test`
- Topic创建参数：3分区2副本

> **价格说明**：以上价格基于 1 个月购买周期预估，实际价格可能因地域、优惠活动等因素有所差异。长期使用建议购买更长周期以获取折扣。

**配置示例：**

```yaml
components:
  kafka:
    vendor: tencent
    providerType: kafka
    hosts:
      - 10.0.0.5
    port: 9092
```

---

### ClickHouse 配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `components.clickhouse.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `components.clickhouse.providerType` | ✅ 必填 | 产品类型 | `clickhouse` |
| `components.clickhouse.hosts` | ✅ 必填 | ClickHouse 主机地址列表 | `["192.168.0.1"]` |
| `components.clickhouse.port` | ✅ 必填 | ClickHouse 端口 | `9000` |
| `components.clickhouse.user` | ✅ 必填 | ClickHouse 用户名 | `default` |
| `components.clickhouse.password` | ✅ 必填 | ClickHouse 密码 | `your-password` |
| `components.clickhouse.disabled` | ✅ 必填 | 是否禁用ClickHouse，默认启用，禁用后部分功能不可用 | `false` |

**providerType 可选值：**

- tencent: `clickhouse`

**购买链接：** https://console.cloud.tencent.com/tchousec/instance

**要求：**
- ClickHouse 25.x 版本
- 建议至少 2 节点集群
- 不支持的密码特殊字符：单引号`SQUOTE`、`#`、`%`、`&`、`+`、`;`、`TAB`、`LF`、`CR`、`%xx` 形式，例如 `%12`、`%2F`


**规格配置：**

**clickhouse**

| 配置类型 | 节点数 | CPU/节点 | 内存/节点 | 存储/节点 | 适用场景 | 月费用（元/月） |
|----------|--------|----------|-----------|-----------|----------|----------------|
| 通用 | 2 | 4核 | 16GB | 200GB（SSD） | 统计分析 | 4500 |

**zookeeper** `购买Clickhouse页面同时选购`

| 配置类型 | 节点数 | CPU/节点 | 内存/节点 | 存储/节点 | 适用场景 | 月费用（元/月） |
|----------|--------|----------|-----------|-----------|----------|----------------|
| 通用 | 3(默认) | 4核 | 16GB | 100GB（SSD） |  |  |

**配置说明：**
- 产品版本：ClickHouse 标准版（推荐）
- 兼容版本：25.x（支持多个版本可选）
- 节点类型：标准型
- 存储类型：云硬盘(推荐SSD)
- 部署方式：单可用区部署（2 节点）
- 部署区域：与 TKE 集群相同地域
- 支持磁盘自动扩容

> **价格说明**：以上价格基于 1 个月购买周期预估，实际价格可能因地域、优惠活动等因素有所差异。长期使用建议购买更长周期以获取折扣。

**配置示例：**

```yaml
components:
  clickhouse:
    vendor: tencent
    providerType: clickhouse
    hosts:
      - 192.168.0.1
    port: 9000
    user: default
    password: your-password
```

## Agent Runtime 配置 (agentRuntime)

Agent Runtime 是 ADP **智能工作台** 和 **Claw 模式** 的沙箱运行环境，**必须完成配置**。

> 📘 **详细配置流程（含控制台截图）**：请参见 [AGENT-RUNTIME.md](https://github.com/tkestack/charts/blob/main/incubator/adp/AGENT-RUNTIME.md)

### 前置依赖（均为必填）

| 依赖 | 用途 | 控制台链接 |
|------|------|-----------|
| CFS 文件系统 | 沙箱之间共享用户工作目录 `/users` | <https://console.cloud.tencent.com/cfs/fs> |
| COS 对象存储 | 存放系统与用户的 Skills 资源（复用 `components.s3.cos` 配置的 COS 桶） | 需初始化 `/skills/system`、`/skills/users` 目录 |
| Agent Runtime 沙箱工具 | 需在腾讯云 Agent Runtime 控制台创建 3 个沙箱工具 | <https://console.cloud.tencent.com/ags/sandbox/sandbox> |
| 内网 CLB | 沙箱回连 agent-gateway（沙箱只能访问 VPC 内网） | <https://console.cloud.tencent.com/clb/instance> |
| agent-sandbox 镜像 | 沙箱运行镜像，由 ADP 官方提供 | `adp-iaas.tencentcloudcr.com/adp-public/agent-sandbox` |

### 沙箱工具概览

Agent Runtime 需要创建 **3 个** 沙箱工具，具体创建流程见 [详细文档](AGENT-RUNTIME.md#4-agent-runtime-沙箱配置)：

| 沙箱工具 | 资源建议 | 用途 | 生命周期 |
|----------|----------|------|----------|
| 公共沙箱 (commonAgs) | 2C 4Gi | 用于初始化智能工作台使用的工作目录 | **常驻沙箱** |
| 智能工作台 (smartDeskAgs) | 4C 8Gi | 智能工作台功能下沙箱运行的环境 | 按需 |
| Claw 模式 (clawAgs) | 2C 4Gi | Claw 模式下沙箱运行的环境 | 按需 |

### 配置项说明

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `agentRuntime.disabled` | ✅ 必填 | 是否禁用 Agent Runtime，默认 `false` 保持启用；禁用后智能工作台与 Claw 模式不可用 | `false` |
| `agentRuntime.vendor` | ✅ 必填 | 云厂商 | `tencent` |
| `agentRuntime.stsRoleArn` | ✅ 必填 | 申请沙箱时配置的角色 RoleArn，用于沙箱访问 COS、镜像仓库等云资源 | `qcs::cam::uin/100000000000:roleName/xxx` |
| `agentRuntime.imageRegistryType` | ✅ 必填 | 沙箱镜像仓库类型：`personal`（个人版 TCR `ccr.ccs.tencentyun.com`）/ `enterprise`（企业版 TCR）/ `custom` | `enterprise` |
| `agentRuntime.instances.clawAgs.toolID` | ✅ 必填 | Claw 模式沙箱工具 ID | `sdt-xxxxxxxx` |
| `agentRuntime.instances.smartDeskAgs.toolID` | ✅ 必填 | 智能工作台沙箱工具 ID | `sdt-xxxxxxxx` |
| `agentRuntime.instances.commonAgs.toolID` | ✅ 必填 | 公共沙箱工具 ID | `sdt-xxxxxxxx` |
| `agentRuntime.instances.commonAgs.instanceID` | ✅ 必填 | 公共沙箱实例 ID | `cfaixxxxxxxxxxxxxxxxx` |
| `agentRuntime.instances.commonAgs.token` | ✅ 必填 | 公共沙箱实例 Token | `sit_xxxxxxxxxxxxxxxxx` |
| `agentRuntime.cfs.ip` | ✅ 必填 | 沙箱挂载的 CFS 文件系统 IP | `192.168.4.35` |
| `agentRuntime.cfs.path` | ✅ 必填 | 沙箱挂载的 CFS 路径 | `/users` |
| `agentRuntime.agentGateway.clb.id` | ✅ 必填 | 沙箱回连 agent-gateway 的内网 CLB 实例 ID，须与集群同 VPC；CCM 会在该 CLB 上自动创建 8080/8443/8444 监听器，请勿预占 | `lb-xxxxxxxx` |
| `agentRuntime.agentGateway.clb.vip` | ✅ 必填 | 内网 CLB 的 VIP，下发给沙箱直连（明文 HTTP，无需私有域解析） | `192.168.8.60` |

### 共享存储 FileVolume

Claw 模式下用户文件卷的共享存储。启用后注入 `FILE_SYSTEM_FILE_VOLUME_CONFIG`，走 AFS / RG 链路；AGS 侧挂载、RG 的 `FILE_VOLUME_*`、agent-exec-env 的 `file_volume_pools` 三处必须同源。

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `agentRuntime.fileVolume.enabled` | `false` | ⚪ 选填 | 是否启用共享存储 |
| `agentRuntime.fileVolume.environment` | `product` | ⚪ 选填 | 环境标识 |
| `agentRuntime.fileVolume.poolId` | `cloud-agentcfs-01` | ⚪ 选填 | 存储池 ID |
| `agentRuntime.fileVolume.agentCfsId` | `""` | 条件必填 | 专用 CFS 实例 ID；未配置独立 CFS 时可复用主 CFS |
| `agentRuntime.fileVolume.prefix` | `""` | ⚪ 选填 | 云盘在该 AgentCFS 实例内的目录前缀，多套环境共用同一个实例时用于隔离，留空为历史布局（卷直接放在实例根下）。**已有云盘数据的环境不要改这项**；取值仅字母、数字、下划线、连字符，长度 1~32 字节，不能叫 `volumes`，建议 8~16 字节；值请加引号 |
| `agentRuntime.fileVolume.volumeName` | `file-volumes` | ⚪ 选填 | 卷名 |
| `agentRuntime.fileVolume.endpoint` | `https://turbos3.internal.tencentcfs.com` | ⚪ 选填 | TurboS3 数据面接入点 |
| `agentRuntime.fileVolume.region` | `""` | 条件必填 | CFS 地域 |
| `agentRuntime.fileVolume.cfsEndpoint` | `""` | ⚪ 选填 | CFS 云 API 端点。留空取公网 `cfs.tencentcloudapi.com`；无公网出口的环境必须填 `cfs.internal.tencentcloudapi.com`，否则创建云盘报 4509708「云盘存储暂时不可用」 |
| `agentRuntime.fileVolume.capacityHardLimitGib` | `100` | ⚪ 选填 | 单卷容量上限（GiB） |
| `agentRuntime.fileVolume.fileHardLimit` | `100000` | ⚪ 选填 | 单卷文件数上限 |
| `agentRuntime.fileVolume.ticketKey` | `""` | 条件必填 | base64 编码的 32 字节密钥，用于票据签名 |
| `agentRuntime.fileVolume.serviceKey` | `""` | 条件必填 | base64 编码的 32 字节密钥，须与 ticketKey 不同 |

```yaml
global:
  agentRuntime:
    fileVolume:
      enabled: true
      environment: "product"
      poolId: "cloud-agentcfs-01"
      agentCfsId: "cfs-xxxxxxxx"
      prefix: ""
      volumeName: "file-volumes"
      endpoint: "https://turbos3.internal.tencentcfs.com"
      region: "ap-beijing"
      cfsEndpoint: ""
      capacityHardLimitGib: 100
      fileHardLimit: 100000
      ticketKey: "<32字节base64>"
      serviceKey: "<32字节base64>"
```

### 敏感凭证代理密钥 (agentSecretVault)

| 配置项 | 必填 | 说明 |
|--------|------|------|
| `agentRuntime.agentSecretVault.aesKey` | ✅ 保持默认 | hex 编码的 32 字节；adp-agent-secret-vault 写入、adp-agent-gateway 解密读取（AES-256-GCM） |
| `agentRuntime.agentSecretVault.authSignKey` | ✅ 保持默认 | hex 编码的 32 字节；adp-agent-exec-env 签名、adp-agent-secret-vault 校验（HMAC-SHA256） |

> 两把密钥的 Chart 默认值即历史固定值，升级不会改变现有行为，一般无需修改。轮换时注意：更换 `aesKey` 会让 Redis 内存量占位符（TTL 内）解不开、gateway 返回 502；更换 `authSignKey` 必须让 agent-exec-env 与 secret-vault 同批滚动，否则加密请求全量 401。

### 配置示例

```yaml
global:
  agentRuntime:
    disabled: false
    vendor: tencent
    # 申请沙箱时配置的角色 RoleArn
    stsRoleArn: "qcs::cam::uin/100000000000:roleName/xxx"
    imageRegistryType: "enterprise"
    instances:
      # Claw 模式沙箱
      clawAgs:
        toolID: "sdt-xxxxxxxx"
      # 智能工作台沙箱
      smartDeskAgs:
        toolID: "sdt-xxxxxxxx"
      # 公共沙箱（常驻实例）
      commonAgs:
        toolID: "sdt-xxxxxxxx"
        instanceID: "cfaixxxxxxxxxxxxxxxxx"
        token: "sit_xxxxxxxxxxxxxxxxx"
    # 沙箱挂载的 CFS 配置
    cfs:
      ip: "192.168.4.35"
      path: "/users"
    # 沙箱回连 agent-gateway 的内网 CLB
    agentGateway:
      clb:
        id: "lb-xxxxxxxx"
        vip: "192.168.8.60"
```

> ⚠️ 上述沙箱 `toolID`、`instanceID`、`token` 需要在腾讯云 Agent Runtime 控制台创建对应沙箱后获取，详细创建流程与控制台截图请见 [AGENT-RUNTIME.md](AGENT-RUNTIME.md)。

---

## 可观测性配置 (observability)

所有可观测性相关配置统一放在 `global.observability` 下。

### CLS 日志收集配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `observability.cls.enabled` | ⚪ 选填 | 是否启用 CLS 日志收集 | `true` / `false` |
| `observability.cls.logsetId` | 条件必填 | CLS 日志集 ID（启用时必填） | `18e6acd6-xxxx` |
| `observability.cls.topicId` | 条件必填 | CLS 日志主题 ID（启用时必填） | `95fba336-xxxx` |

> 其他选填参数（logType、timeKey、timeFormat 等）已在模板中设置默认值，无需配置。

**购买链接：** https://console.cloud.tencent.com/cls/topic

---

### Prometheus 监控配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `observability.prometheus.enabled` | ⚪ 选填 | 是否启用 Prometheus 监控 | `true` / `false` |

> 其他选填参数（port、interval、path、scheme、matchLabels 等）已在模板中设置默认值，无需配置。

**购买链接：** https://console.cloud.tencent.com/tke2/prometheus2

---

### APM 链路追踪配置

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `observability.apm.vendor` | ⚪ 选填 | 云厂商 | `tencent` |
| `observability.apm.providerType` | ⚪ 选填 | 产品类型 | `tps` / `xray` / `jaeger` |
| `observability.apm.otlp` | ⚪ 选填 | OTLP 端点 | `pl.ap-beijing.apm.tencentcs.com:4319` |
| `observability.apm.registry` | ⚪ 选填 | 注册中心 | `""` |
| `observability.apm.attributes.token` | ⚪ 选填 | APM Token | `xxxxx` |

**providerType 可选值：**
- tencent: `tps`
- aws: `xray`
- self: `jaeger`

**购买链接：** https://console.cloud.tencent.com/monitor/apm/system/list

---

### 天机阁 TPS 可观测栈

在集群内自部署整套可观测栈（otel-collector、ClickHouse apiserver、Prometheus/Grafana、告警历史等），迁移自天机阁。默认关闭。

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `tps.enabled` | `false` | ⚪ 选填 | 总开关。`true` 时部署全部 `tps-*` 子 chart（组件间有依赖，不支持单独开关） |
| `tps.allocation` | `regular` | ⚪ 选填 | 规格档位：`regular` / `medium` / `large` / `great`，驱动各组件副本数与资源 |
| `tps.retention.traceDays` | `2` | ⚪ 选填 | 链路数据保留天数 |
| `tps.retention.logDays` | `2` | ⚪ 选填 | 日志数据保留天数 |
| `tps.retention.metricsDays` | `2` | ⚪ 选填 | 指标数据保留天数 |
| `tps.retention.alertDays` | `2` | ⚪ 选填 | 告警数据保留天数 |

**前置依赖：**外置 ClickHouse 需同时开放 native 9000 与 HTTP 8123 端口，且账号具备 `CREATE DATABASE` / `CREATE TABLE` / `DROP PARTITION` 权限；Redis 复用 `components.redis`。组件固定部署在 `opentelemetry` / `services` 命名空间。

**启用后需把 APM 指向集群内 TPS：**

```yaml
global:
  observability:
    apm:
      otlp: "opentelemetry-collector.opentelemetry.svc.cluster.local:12520"
      registry: "opentelemetry-otel-etcd-client.opentelemetry.svc.cluster.local:2379"
  tps:
    enabled: true
    allocation: regular
    retention:
      traceDays: 2
      logDays: 2
      metricsDays: 2
      alertDays: 2
```

---

## 内容安全配置 (contentSecurity)

用于文本内容安全审核，可选配置。

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `contentSecurity.type` | ⚪ 选填 | 审核方式：`sdk`（默认）/ `http` | `sdk` |
| `contentSecurity.auditSwitch` | ⚪ 选填 | 审核总开关，默认 `true`；不需要审核时设为 `false` | `true` |
| `contentSecurity.disableContentCheck` | ⚪ 选填 | 是否禁用文本检查 | `false` |
| `contentSecurity.disableImageCheck` | ⚪ 选填 | 是否禁用图片检查 | `false` |
| `contentSecurity.bizType` | 条件必填 | 业务类型，启用审核时必填 | `ADP_AI_TEXT` |
| `contentSecurity.region` | ⚪ 选填 | 地域 | `ap-guangzhou` |
| `contentSecurity.appId` | ⚪ 选填 | 应用 ID | `1234567890` |
| `contentSecurity.uin` | ⚪ 选填 | 主账号 UIN | `123456789` |
| `contentSecurity.subUin` | ⚪ 选填 | 子账号 UIN | `123456789` |
| `contentSecurity.secretId` | ⚪ 选填 | 腾讯云 SecretId | `AKIDxxxx` |
| `contentSecurity.secretKey` | ⚪ 选填 | 腾讯云 SecretKey | `xxxxx` |
| `contentSecurity.callbackUrl` | ⚪ 选填 | 审核结果回调地址，需为对外可达的业务域名 | `adp.example.com` |

**购买链接：** https://cloud.tencent.com/document/product/1124/51860

**配置示例：**

```yaml
global:
  contentSecurity:
    type: sdk
    auditSwitch: true
    region: ap-guangzhou
    appId: "1234567890"
    uin: "123456789"
    subUin: "123456789"
    secretId: AKIDxxxx
    secretKey: xxxxx
```

---

## 微信第三方平台配置 (wechat)

申请微信开放平台账号后，第三方平台信息详情中可获取以下配置。

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `wechat.componentAppId` | ⚪ 选填 | 第三方平台 AppID | `<YOUR_WECHAT_THIRD_PLATFORM_APPID>` |
| `wechat.componentAppSecret` | ⚪ 选填 | 第三方平台 Secret | `<YOUR_WECHAT_THIRD_PLATFORM_SECRET>` |
| `wechat.componentToken` | ⚪ 选填 | 第三方平台 Token | `<YOUR_WECHAT_THIRD_PLATFORM_TOKEN>` |
| `wechat.componentAesKey` | ⚪ 选填 | 第三方平台 AesKey | `<YOUR_WECHAT_THIRD_PLATFORM_AES_KEY>` |

```yaml
global:
  wechat:
    componentAppId: "<YOUR_WECHAT_THIRD_PLATFORM_APPID>"
    componentAppSecret: "<YOUR_WECHAT_THIRD_PLATFORM_SECRET>"
    componentToken: "<YOUR_WECHAT_THIRD_PLATFORM_TOKEN>"
    componentAesKey: "<YOUR_WECHAT_THIRD_PLATFORM_AES_KEY>"
```

---

## 智能体门户配置 (portal)

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `portal.deploy` | `false` | ⚪ 选填 | 智能体门户（Agent Portal）总开关。`true` 时部署 `adp-agent-portal`（portal 后端）/ `adp-agent-portal-web`（portal 前端）/ `adp-portal-gateway`（portal 网关），并在 CLB Ingress 上下发 `/agentportal` 系列路由；`false` 时上述服务与 Ingress 规则均不创建 |

```yaml
global:
  portal:
    deploy: false
```

---

## OneID 接入 (oneid)

登录 / SSO 使用的 OneID 网关与应用注册信息。网关端点两个应用共用；portal（智能体门户）与 account（平台账号）是两个独立应用，凭据不通用。留空则该环境无法用 OneID 登录。

| 配置项 | 必填 | 说明 | 示例值 |
|--------|------|------|--------|
| `oneid.issuer` | ⚪ 选填 | 网关地址 | `https://adp.example.com/eid/gw/oauth2/v1` |
| `oneid.authorize_endpoint` | ⚪ 选填 | 授权端点 | `https://adp.example.com/eid/gw/oauth2/v1/authorize` |
| `oneid.portal.client_id` | ⚪ 选填 | 智能体门户应用注册下发的客户端 ID | `<PORTAL_CLIENT_ID>` |
| `oneid.portal.private_key_jwk` | ⚪ 选填 | 客户端私钥 JWK，填 JSON 原文 | `{"kty":"EC","crv":"P-256",...}` |
| `oneid.portal.webhook_secret_key` | ⚪ 选填 | webhook 验签密钥 | `<PORTAL_WEBHOOK_SECRET>` |
| `oneid.account.client_id` | ⚪ 选填 | 平台账号应用注册下发的客户端 ID | `<ACCOUNT_CLIENT_ID>` |
| `oneid.account.login_tenant_id` | ⚪ 选填 | 租户 ID（长整数，按字符串填，勿去引号） | `"1515012642266152969"` |
| `oneid.account.corp_admin_union_id` | ⚪ 选填 | 企业管理员 union_id（同上，按字符串填） | `"1515012642266152973"` |
| `oneid.account.private_key_jwk` | ⚪ 选填 | 客户端私钥 JWK，填 JSON 原文 | `{"kty":"EC","crv":"P-256",...}` |
| `oneid.account.webhook_secret_key` | ⚪ 选填 | webhook 验签密钥 | `<ACCOUNT_WEBHOOK_SECRET>` |

```yaml
global:
  oneid:
    issuer: "https://adp.example.com/eid/gw/oauth2/v1"
    authorize_endpoint: "https://adp.example.com/eid/gw/oauth2/v1/authorize"
    portal:
      client_id: "<PORTAL_CLIENT_ID>"
      private_key_jwk: '{"kty":"EC","crv":"P-256",...}'
      webhook_secret_key: "<PORTAL_WEBHOOK_SECRET>"
    account:
      client_id: "<ACCOUNT_CLIENT_ID>"
      login_tenant_id: "1515012642266152969"
      corp_admin_union_id: "1515012642266152973"
      private_key_jwk: '{"kty":"EC","crv":"P-256",...}'
      webhook_secret_key: "<ACCOUNT_WEBHOOK_SECRET>"
```

---

## 业务配置

以下配置皆为可选配置，如需使用，请联系技术支持人员。

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `finance.disabled` | `true` | ⚪ 选填 | 是否禁用 finance |
| `finance.search_disabled` | `true` | ⚪ 选填 | 是否禁用 finance 搜索 |
| `finance.report_disabled` | `false` | ⚪ 选填 | 是否禁用 finance 报表 |
| `deploy_mode` | `"standard"` | ⚪ 选填 | 部署模式 |
| `free_preview` | `false` | ⚪ 选填 | 免费预览开关 |
| `productType` | `"adp"` | ⚪ 选填 | 产品类型 |
| `weakPasswordList` | `[]` | ⚪ 选填 | 弱密码列表 |
| `admin.qpm` | `100` | ⚪ 选填 | admin QPM |
| `admin.tpm` | `100000` | ⚪ 选填 | admin TPM |
| `delete_data.chat_server_retention_days` | `30` | ⚪ 选填 | chat_server 数据保留天数 |
| `delete_data.retrieval_server_retention_days` | `30` | ⚪ 选填 | retrieval_server 数据保留天数 |
| `delete_data.plugin_config_server_retention_minutes` | `1440` | ⚪ 选填 | plugin_config_server 数据保留分钟数 |
| `retrieval_config.vector_recall_enable` | `true` | ⚪ 选填 | 是否启用向量召回 |
| `ChatServer.max_concurrence` | `10` | ⚪ 选填 | 最大并发数 |
| `ChatServer.role_intent_model_name` | `""` | ⚪ 选填 | 角色意图模型名 |
| `ChatServer.tipwords_opt_hunyuan_version` | `""` | ⚪ 选填 | 提示词优化混元版本 |
| `ChatServer.widget_optimize_model_name` | `""` | ⚪ 选填 | 组件优化模型名 |
| `ChatServer.workflow_config_model_name` | `""` | ⚪ 选填 | workflow 配置模型名 |
| `ChatServer.workflow_intent_model_name` | `""` | ⚪ 选填 | workflow 意图模型名 |
| `ChatServer.workflow_role_model_name` | `""` | ⚪ 选填 | workflow 角色模型名 |
| `ChatServer.multi_modal.disabled` | `false` | ⚪ 选填 | 禁用多模态 |

```yaml
global:
  finance:
    disabled: true
    search_disabled: true
    report_disabled: false
  deploy_mode: "standard"
  free_preview: false
  productType: "adp"
  weakPasswordList: []
  admin:
    qpm: 100
    tpm: 100000
  delete_data:
    chat_server_retention_days: 30
    retrieval_server_retention_days: 30
    plugin_config_server_retention_minutes: 1440
  retrieval_config:
    vector_recall_enable: true
  ChatServer:
    max_concurrence: 10
    role_intent_model_name: ""
    tipwords_opt_hunyuan_version: ""
    widget_optimize_model_name: ""
    workflow_config_model_name: ""
    workflow_intent_model_name: ""
    workflow_role_model_name: ""
    multi_modal:
      disabled: false
```

---

## 自定义注解与标签

| 配置项 | 默认值 | 必填 | 说明 |
|--------|--------|------|------|
| `customAnnotations` | `{}` | ⚪ 选填 | 自定义 annotations，部署时会注入到所有服务的 Deployment/StatefulSet/Job 中 |
| `customLabels` | `{control-by: "helm"}` | ⚪ 选填 | 自定义 labels，部署时会注入到所有服务的 Deployment/StatefulSet/Job 中 |

```yaml
global:
  # 示例:
  #   Icp-notify.cloud.infra/sync-to-cmdb: "true"
  #   Icp-notify.cloud.infra/app-name-key: nonstandardAppName
  customAnnotations: {}
  # 示例:
  #   nonstandardAppName: "txadp"
  #   envType: "PROD"
  customLabels:
    control-by: "helm"
```

---

## 快速配置清单

### 必填项清单

部署前请确保以下配置项已正确填写：

- [ ] `global.clb` - CLB 域名
- [ ] `global.clbId` - CLB 实例 ID
- [ ] `global.scheme` - 协议类型
- [ ] `global.clbCertId` - CLB HTTPS 证书 ID（scheme 为 https 时必填）
- [ ] `global.rsa.privateKey` - RSA 私钥
- [ ] `global.rsa.publicKey` - RSA 公钥
- [ ] `global.credential.aes16_part1` / `aes16_part2` / `aes32` - 加密根密钥
- [ ] `global.components.db.*` - 数据库配置
- [ ] `global.components.redis.*` - Redis 配置
- [ ] `global.components.es.*` - Elasticsearch 配置
- [ ] `global.components.s3.*` - 对象存储配置
- [ ] `global.components.kafka.*` - Kafka 消息队列配置
- [ ] `global.components.clickhouse.*` - ClickHouse 配置
- [ ] `global.agentRuntime.*` - Agent Runtime 沙箱配置（智能工作台 / Claw 模式的沙箱运行环境）
- [ ] `global.agentRuntime.imageRegistryType` - 沙箱镜像仓库类型
- [ ] `global.agentRuntime.agentGateway.clb.id` / `vip` - 沙箱回连用的内网 CLB

### 云产品购买清单

| 产品 | 用途 | 购买链接 |
|------|------|----------|
| CLB 负载均衡 | 流量入口 | https://console.cloud.tencent.com/clb/instance |
| 内网 CLB | 沙箱回连 agent-gateway | https://console.cloud.tencent.com/clb/instance |
| TDSQL 数据库 | 业务数据存储 | https://console.cloud.tencent.com/tdsqld/instance-tdmysql |
| Elasticsearch | 日志检索 | https://cloud.tencent.com/product/es |
| Redis | 缓存服务 | https://cloud.tencent.com/product/crs |
| COS 对象存储 | 文件存储 | https://cloud.tencent.com/product/cos |
| CKafka 消息队列 | 审计日志消息队列 | https://console.cloud.tencent.com/ckafka/instance |
| ClickHouse | 数据分析 | https://console.cloud.tencent.com/tchousec/instance |
| CFS 文件存储 | Agent Runtime 沙箱共享目录 | https://console.cloud.tencent.com/cfs/fs |
| Agent Runtime 沙箱 | 智能工作台 / Claw 模式沙箱运行环境 | https://console.cloud.tencent.com/ags/sandbox/sandbox |
| CLS 日志服务 | 日志收集（可选） | https://console.cloud.tencent.com/cls/topic |
| Prometheus | 监控（可选） | https://console.cloud.tencent.com/tke2/prometheus2 |
| APM 应用性能监控 | 链路追踪（可选） | https://console.cloud.tencent.com/monitor/apm/system/list |
| ADP 平台 | 知识引擎 | https://console.cloud.tencent.com/lkeap |

## 服务器推荐配置

为满足高可用需求，部署腾讯云 ADP 需要准备 Kubernetes 集群，以下提供了三种场景的服务器推荐配置供参考：

### 最小配置总费用

| 组件 | 月费用（元） |
|------|-------------|
| 服务器（3台 16c32G） | 3000 |
| CLB 负载均衡 | 按实际使用 |
| TDSQL 数据库（最小配置） | 330 |
| Redis（最小配置） | 35 |
| Elasticsearch（最小配置） | 650 |
| COS 对象存储 | 按实际使用 |
| Kafka 消息队列（最小配置） | 600 |
| ClickHouse （通用配置） | 4500 |
| Agent Runtime（通用配置） | 按实际使用，参考https://cloud.tencent.com/document/product/1814/133249 |
| CFS文件系统（通用配置） | 按实际使用 |

### 标准配置总费用

| 组件 | 月费用（元） |
|------|-----------------|
| 服务器（6台 16c32G） | 6000 |
| CLB 负载均衡 | 按实际使用 |
| TDSQL 数据库（标准配置） | 700 |
| Redis（标准配置） | 70 |
| Elasticsearch（标准配置） | 1950 |
| COS 对象存储 | 按实际使用 |
| Kafka 消息队列（标准配置） | 1200 |
| ClickHouse （通用配置） | 4500 |
| Agent Runtime（通用配置） | 按实际使用，参考https://cloud.tencent.com/document/product/1814/133249 |
| CFS文件系统（通用配置） | 按实际使用 |

### 推荐配置总费用

| 组件 | 月费用（元） |
|------|-------------|
| 服务器（10台 16c32G） | 10,000 |
| CLB 负载均衡 | 按实际使用 |
| TDSQL 数据库（推荐配置） | 3000 |
| Redis（推荐配置） | 140 |
| Elasticsearch（推荐配置） | 3300 |
| COS 对象存储 | 按实际使用 |
| Kafka 消息队列（推荐配置） | 2400 |
| ClickHouse （通用配置） | 4500 |
| Agent Runtime（通用配置） | 按实际使用，参考https://cloud.tencent.com/document/product/1814/133249 |
| CFS文件系统（通用配置） | 按实际使用 |

> **重要说明：**
>
> 1. 以上所有价格均为预估价格，实际费用以腾讯云账单价格为准
> 2. CLB 和 COS 按实际使用量计费，费用因使用情况而异
> 3. 长期使用建议购买包年套餐，可享受更多折扣
> 4. 价格可能因地域、购买时长、优惠活动等因素有所差异

---

## 部署建议

1. **地域选择：** 所有组件建议部署在同一地域，减少跨地域访问延迟和费用
2. **高可用：** 生产环境建议配置多可用区部署，提高系统可用性
3. **监控告警：** 建议配置完善的监控和告警机制
4. **备份策略：** 定期备份数据库和重要数据
5. **安全加固：** 配置安全组、访问控制、数据加密等安全措施
6. **弹性伸缩：** 根据业务增长适时调整资源配置
