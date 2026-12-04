# Ask Lazarus V6 iOS 联调

在 iOS 12 的 UIKit 主页把相机、相册、听写和文本放进同一个输入栏。所有内容经用户点 Send 才提交。设置继续管理 Function URL 和设备或评委凭据。

## 请求

调用 `POST /v1/turn`，沿用现有 `Authorization: Bearer …` 和 `Content-Type: application/json`。首轮示例使用一张讲义，替换下面的图片占位符即可。

~~~json
{
  "text": "What do I need to submit?",
  "imageBase64": "<JPEG base64>",
  "locale": "en-US",
  "clientNow": "2026-12-04T12:30:00-05:00",
  "timeZone": "America/Detroit",
  "context": null
}
~~~

- `text` 最多 4,000 个 UTF-16 单元。单独发图时可留空。复用 iOS 项目中的图片缩放器，JPEG 最多 1,500,000 字节，Base64 字符串不带 data URI 前缀。
- 后续请求回传上一条成功响应的 `context`。只有用户本轮附图才发送 `imageBase64`。新会话传 `null`。
- 胶囊仅提供可选 `hint`，取值为 `scam`、`reminder`、`rewrite`、`tone`、`summarize`、`translate`。普通提问及拍照提问省略即可。翻译可带自由填写的 `target`（例如 `French`），也可直接在问题中写目标语言。
- 纯文字、听写结果、图加问题、图加写作请求均走同一入口。现有 `/v1/ask`、`/v1/explain-image` 和 `/v1/write` 继续服务旧客户端。

## 解码与本地状态

成功响应具有 `requestId`、`source`、`kind`、`reply`、`context`。在 Swift 中先解码外层 `kind`，再选择 `reply` 的类型。

| kind | reply 字段 | 界面 |
| --- | --- | --- |
| `photo` | `kind, title, keyPoints, sentences, action, needsClarification, risk` | 图片结果、风险提示、可朗读的回答 |
| `writing` | `result` | 完整可复制文稿，保留换行 |
| `answer` | `sentences, action, needsClarification` | 普通回答或可编辑的日程草稿 |

`source` 为 `fixture` 时标记为 Test data。`live` 表示服务端配置的 OpenAI 或 Bedrock。单独图片结果读取 `reply.risk`，同轮附图写作或安排日程读取 `context.photo.risk`。图片属于 `message` 或等级为 `high`、`medium`、`unknown` 时展示风险横幅。只有本轮使用了图片才展示这张图的风险。文稿直接显示完整的 `reply.result` 并保留换行。

`context` 包含最近六条 `history` 消息、`photo` 要点（含 `kind, title, keyPoints, sentences, risk`）、`draft`、`action` 和 `actionDate`。后三项及图片都可以为 `null`。日期为用户时区里的 `YYYY-MM-DD`，在待补时间时也可以存在。把这一对象保存在当前对话内存里，每次成功后整体替换。客户端只在选择提醒时间、编辑、保存或丢弃提醒时更新其中的提醒字段。失败保留上一次成功的状态。

## iPhone 交互验收

1. 在 375 × 667 点的主页，照片预览、文本、听写共用一个草稿。点击任何场景按钮都保留已有文字和图片。选择其他图片或删除附件由用户明确操作。听写追加到光标附近，Send 之前可以修改。
2. 发送中只允许一个请求。失败保留文字、图片、语言和会话，以同一草稿重试。New 取消发送、听写和朗读，清除预览及上下文。网络回调按会话标识检查，防止已取消的回复写入新会话。
3. `action.type` 为 `event` 时显示 Calendar Event Draft，为 `reminder` 时显示 Reminder Draft。`action.start` 为空时继续澄清。每个 AM/PM 选项自带完整的 `start`。选择后更新会话的 `action` 和同一时区的 `actionDate`，后续可以用语音改时间。用户确认、授权且 EventKit 写入成功后再显示 Saved，并清除当前 `context.action` 与 `context.actionDate`。
4. 用讲义提问，再要求写邮件确认第二项，最后要求缩短。用账单要求提前一天提醒，再将时间改到早上九点。自由输入翻译指令，以及省略语言后补充语言。这三条都可以不点胶囊完成。

真机录屏就绪后可放入评委页的 `deviceClipSlot` 区块并移除 `hidden` 属性。

本包提供后端、网页与接口交接材料。原生主页和 EventKit 真机验收由 iOS 端完成。
