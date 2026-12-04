# Ask Lazarus V6 融合版后端

## 本地启动

使用 Node.js 22 或 24。在 `backend/` 下执行以下命令。源码包中也附有编译好的 `dist/`，可直接用 `npm run dev` 体验离线样例。

~~~sh
npm ci
npm run build
npm test
npm run eval
npm run dev
~~~

打开 `http://localhost:3000/demo`，健康检查位于 `/v1/health`。默认的 `mock` 和 `memory` 可离线工作。进入 Menu Q&A 并点 Use sample 后，可以修改问题，再点 Send。Try a lecture sheet 和 Try a utility bill 用于多轮验收。相机和麦克风需要浏览器支持及用户授权。

## OpenAI 和 Bedrock

本地使用 `cp .env.example .env` 创建配置。在文件中将 `PROVIDER_MODE` 改为 `openai`，填写自己的 `OPENAI_API_KEY`，并将 `OPENAI_MODEL` 设为账号可用且支持图片、Chat Completions 和 JSON 输出的模型。默认模型为 `gpt-4o-mini`。在干净的终端中运行以下命令加载这份配置。

~~~sh
node --env-file=.env dist/local-server.js
~~~

`PROVIDER_MODE=bedrock` 使用 `AWS_REGION`、`BEDROCK_MODEL_ID` 和运行角色。两种模型都使用同一套鉴权、配额、响应校验与全程 28 秒期限。成功响应为 `source: "live"`。离线样例为 `source: "fixture"`，页面显示 Test data。OpenAI 缺少密钥时健康状态为 degraded，鉴权后的统一接口返回 503 并说明配置原因。上游超时返回 504。健康检查不发起付费模型调用。真实调用的额度和支出可在对应供应商的账户中查看。

`.env` 由 Git 忽略。网页和 iOS 客户端仅使用设备令牌或评委邀请码。应用日志记录请求元数据，当前会话上下文由客户端回传。OpenAI 请求设置 `store: false`，供应商的内容保留设置由团队账户管理。DynamoDB 在生产中保存配额计数及令牌散列。

## 更新已有 Lambda

`lazarus-lambda-v6-compact.zip` 是可直接上传的函数包，包含生产依赖。团队的既有 Function URL 在 `us-east-2`。打开 Lambda → Functions → 现有函数 → Code → Upload from → .zip file，选择该包。Handler 为 `dist/index.handler`。函数超时应至少为 30 秒。

在 Configuration → Environment variables 中编辑并保留原有条目，然后设置 `PROVIDER_MODE=openai`、`OPENAI_MODEL`、`OPENAI_API_KEY` 以及能标识本次发布的 `BUILD_SHA`。沿用已有的 `STORAGE_MODE=dynamodb`、表名、盐和配额参数。使用 Bedrock 的部署可继续用原有模型配置。更新已有函数会沿用它的 Function URL。如 URL 绑定了别名，先发布新版本，再把别名指向该版本。

CloudShell 上传同名的函数包后，也可执行以下命令更新函数代码。以下示例使用 `lazarus-backend`。由 CloudFormation 管理的发布可把包上传到新 S3 key 并更新原堆栈的 `CodeKey` 和 `BackendRevision`。

~~~sh
aws lambda update-function-code --region us-east-2 --function-name lazarus-backend \
  --zip-file fileb://lazarus-lambda-v6-compact.zip --query LastUpdateStatus --output text
aws lambda wait function-updated-v2 --region us-east-2 --function-name lazarus-backend
aws lambda get-function-url-config --region us-east-2 --function-name lazarus-backend \
  --query FunctionUrl --output text
~~~

## 联调验收

1. 打开 Function URL 的 `/v1/health` 核对 build 和状态。进入 `/demo` 并发送一张自己准备的讲义，问 “What should I submit?”。再要求 “Draft an email asking my professor about the second requirement.” 和 “Make it shorter.”。核对原图中的第二项要求和实际回包的 `source`。第二、三轮只传文字与上一轮的 `context`。
2. 发送有未来到期日的账单，要求提前一天提醒，再说 “Make it nine in the morning.”。核对本地日期。试 “Put team study session on my calendar tomorrow at 3 PM”，检查 `action.type` 为 `event`。试 “Remind me every day at 8”，检查两个 AM/PM 选项。网页展示草稿，iPhone 用户确认后由 EventKit 写入。
3. 请求翻译 “The library closes at five.”，先省略语言再补充法语。浏览器自动化还覆盖带图重试、New 后迟到的响应、小屏、相机、听写和减少动态效果。已安装 Python Playwright 和 Chromium 时运行 `python3 tests/omnibar_browser.py`。iOS 接口字段见同目录的 `IOS-OMNIBAR-PROMPT.md`。

## 从源码重建函数包

在 `backend/` 中运行。解压函数包后，顶层可直接找到 `dist/`、`package.json` 和 `node_modules/`。

~~~sh
npm ci
npm run build
npm test
release_dir=$(mktemp -d)
cp -R dist package.json package-lock.json "$release_dir/"
npm ci --omit=dev --ignore-scripts --prefix "$release_dir"
(cd "$release_dir" && zip -qr lazarus-lambda-v6-compact.zip dist package.json node_modules)
cp "$release_dir/lazarus-lambda-v6-compact.zip" ../lazarus-lambda-v6-compact.zip
~~~
