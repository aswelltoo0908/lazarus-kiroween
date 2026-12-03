# Lazarus Backend & `/demo` 上手与部署指南（v1.1，已对齐正式契约）

这套 `backend/` 严格对齐仓库里的 `docs/api-contract.md`（v1 locked），统一使用 `.js`（ESM）作为构建输出，支持本地零依赖 Mock 试玩、标准 `npm run build` TypeScript 编译和 AWS Lambda + Bedrock 线上部署。

---

## 一、放进仓库 & 本地验收（2 分钟）

1. 解压压缩包，把 `backend/` 放入仓库根目录 `lazarus-kiroween/backend/`。
2. 在终端运行：
   ```bash
   cd backend
   npm test       # 跑全部自动化测试（含 /demo 脚本语法、503 degraded、5 台/IP 注册上限、评委码撤销）
   npm run eval   # 用真实可解码合成 JPEG（question: null）跑视觉与写作评测
   npm run dev    # 启动本地服务（Mock 模式）
   ```
   如果你改了 `src/*.ts`，运行 `npm install && npm run build` 编译到 `dist/*.js`，`npm test` 和 `npm run dev` 会直接运行最新编译产物。
3. 浏览器打开 `http://localhost:3000/demo`，点 **Fake USPS Scam SMS**，留空 Optional Question，点 **Send for Analysis** 即可验收完整高风险提示（含 7726 与 ReportFraud.ftc.gov）。
   离线模式仅为随包提供的样例 JPEG 返回固定结果。通过网页选择自己的照片时，页面会重新编码并显示 Unknown；需要识别真实照片时使用 Bedrock。
   构建会把样例复制到 `dist/fixtures/`。部署时请按下文打包整个 `dist/`。

---

## 二、部署到 AWS（`us-east-1`）

1. **Amazon Bedrock（`us-east-1`）**：
   * 开通 **Amazon Nova 2 Lite**（`us.amazon.nova-2-lite-v1:0`）。
   * 确认 **Settings → Model invocation logging** 保持 **OFF（关闭）**。
   * 在 **AWS Budgets** 设置 20 美元月度告警。
2. **DynamoDB 表**：
   * 建表 `lazarus-quotas`，Partition key：`pk`（`String`），On-demand 模式；开启 TTL 字段 `expiresAt`。
3. **Lambda Function（Node.js 20.x，512 MB，60s 超时）+ Function URL（Auth: NONE）**：
   * 给执行角色附加 `bedrock:InvokeModel` 与 `dynamodb:GetItem` / `PutItem` / `UpdateItem` 权限。
   * 环境变量（**注意评委码必须匹配正则 `^LAZARUS-JUDGE-[A-Z0-9-]{8,40}$`**）：
     * `PROVIDER_MODE` = `bedrock`
     * `STORAGE_MODE` = `dynamodb`
     * `DYNAMODB_TABLE` = `lazarus-quotas`
     * `BEDROCK_MODEL_ID` = `us.amazon.nova-2-lite-v1:0`
     * `JUDGE_INVITE_CODES` = `LAZARUS-JUDGE-2026-DEMO,LAZARUS-JUDGE-KIROWEEN01`
     * `IP_HASH_SALT` = `<随机长字符串>`
   * 打包上传（Handler 设为 `dist/index.handler`）：
     ```bash
     npm install && npm run build
     zip -r lambda-deploy.zip dist package.json
     ```
4. **DynamoDB 撤销或新增评委码**（`pk = JUDGE#<SHA-256(code)>`）：
   ```bash
   HASH=$(printf "%s" "LAZARUS-JUDGE-2026-DEMO" | shasum -a 256 | awk '{print $1}')
   # 撤销评委码（生效后该码立刻返回 401）：
   aws dynamodb put-item --region us-east-1 --table-name lazarus-quotas \
     --item "{\"pk\":{\"S\":\"JUDGE#$HASH\"},\"tier\":{\"S\":\"judge\"},\"revoked\":{\"BOOL\":true}}"
   ```

5. **上线前必须在 DynamoDB 预置评委码**（`STORAGE_MODE=dynamodb` 严格只认库里的评委码，不认环境变量或内置默认码）：
   ```bash
   HASH=$(printf "%s" "LAZARUS-JUDGE-2026-DEMO" | shasum -a 256 | awk '{print $1}')
   aws dynamodb put-item --region us-east-1 --table-name lazarus-quotas \
     --item "{\"pk\":{\"S\":\"JUDGE#$HASH\"},\"tier\":{\"S\":\"judge\"},\"revoked\":{\"BOOL\":false}}"
   ```
