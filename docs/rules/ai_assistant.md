# AI 助手

> 专题约束，与 AGENTS.md 同等效力；改动本主题前先读本文件，新规则写在这里。界面规格见 DESIGN.md §5.29；接口、数据与提示词见 `docs/ai_assistant.md`。

## 总则
- 必须：功能管理里默认关闭，只用用户自己配置的服务；请求都由用户点按触发，例外仅限三项默认关闭的自动行为（“进入发布页时自动建议”“发表后自动回应”与“后台自动整理记忆”）；其中后台自动行为只发往已确认主机且“每次确认”时跳过，未解封时间胶囊不触发自动建议。
- 必须：发请求前一律经 `confirmAiSend` 按隐私设置确认，禁止绕过；智能体每轮最多确认一次。
- 必须：入口只在配好服务且所属模块开启时出现，总入口为 `openAiAssistant`；新增入口补“关闭 / 未配置时不出现”的测试。例外：AI 功能总开关开启且隐私允许时，日记已有保存的读后回应在本机未配服务商或关闭回应模块时仍允许只读展示（隐藏“让 AI 回应…”与“重新生成”，无回应时不占位）。
- 必须：协议只经 `AiChatClient`，请求只经 `AiService`（生成中一律可停止）；HTTP 只用 `dart:io`，禁止引入第三方 AI SDK。
- 禁止：硬编码模型列表或按模型名猜能力：预设不带模型；图片与思考默认开，被拒后降级重试并记住；带工具被拒时不得悄悄去掉工具重发。
- 必须：提示词只在 ARB（`aiPrompt*`）；例外：工具名、说明与参数 schema 是英文接口定义，不进 ARB。

## 数据与隐私
- 必须：服务商配置（含密钥）与用量只存 `AiProviderStore`，不随备份、不同步；偏好只存 JSON 键 `app.settings.ai_prefs`（随备份，不含密钥）。
- 必须：AI 内容只存 `ai_conversations` / `ai_messages` / `ai_results`：随完整备份，合并按业务 id，日记包不带；其中 `ai_results` 的回顾（`kind = 'recap'`，格式版本 8）与读后回应（`kind = 'reply'`，格式版本 13）纳入局域网同步，对话与消息不同步；彻底删除日记时同事务删其回应。
- 必须：多篇日记只经 `getAiContextDiaries`（排除私密、回收站、未解封胶囊与 AI 隐私排除项），禁止自拼查询；智能体读全文时私密一律不给。
- 必须：单篇功能经 `aiDiaryAllowed`，私密日记只在打开“允许对私密日记使用 AI”后可用。
- 必须：引用写作 `[Dn]`，复制、分享、另存时去掉；正文写回只经 `diary_ai_editing.dart`（一步撤销），写作面板禁止放进工具栏卡片。
- 必须：另存为日记只经 `saveAiTextAsDiary`（原样未动不算草稿）；例外：智能体 `create_diary` 经 `publishNewDiaryDirectly`，可撤销。
- 必须：附图存进 `ai_messages.images`，存储管理删除只写墓碑；超出请求上限时永久换成占位，禁止悄悄丢图；写进日记只认 P 编号（经 `AiChatPhotoRefs` 写前全部校验），禁止让模型给本机路径。

## 智能体
- 必须：工具只登记在 `ai_tool_registry.dart`，读写只经现有 ops / 控制器，禁止另写 SQL；打开页面只经 `AiDestination`；功能关闭或本平台没有的不出现。
- 必须：新增功能须评估接入工具与前往页面；接收日记 id 的参数登记 `AiTool.diaryIdArgs`（`ai_tools_test.dart` 兜底）。
- 必须：协议正常收尾才执行调用，失败回传模型、不自动重试；被中断的步骤禁止重放。
- 必须：历史只经 `aiAgentHistory` 原样回放，禁止拼本地摘要；会变的内容只放本轮问题、不进系统提示词，以免缓存失效。
- 必须：改动类工具记下涉及对象（`ai_write_tools_test.dart` 兜底）；禁止向用户显示 JSON 或 UUID。
- 必须：AI 能改的设置只登记在 `aiSettingSpecs`，经该设置自己的保存函数只改这一项；新增用户可见设置须评估登记。
- 必须：改动类工具一律可撤销（`ai_write_tools_test.dart` 往返兜底）；撤销前日记又被改过时先问再强制。
- 必须：删除类执行前在对话里确认；“允许 AI 改动数据”关掉时改动类工具不出现；有编辑页登记时改动类工具不执行。
- 必须：写日记只经 `aiWritableDiary`，批量有一条不合规整批不做；只动手动、非私密的日记本；待办写法同待办页（见 `todos.md`）；待办工具的 `tags` / `tag` 只指待办标签，工具说明里写明与日记标签无关，禁止经日记标签工具读写待办标签；打卡只经打卡工具读写，禁止让普通待办工具操作打卡行。
- 必须：模板工具正文只经模板 Markdown 进出，禁止让模型写块文档 JSON；模板白名单扩充时在 `ai_template_markdown_test.dart` 覆盖往返。
- 必须：智能体读写日记正文只经正文 Markdown（`ai_diary_markdown.dart` 写出、`aiEditDiaryMarkdown` 改写；`read_diaries`、对话固定的那篇、`create_diary`、`edit_diary` 同一写法）：改正文只重读改到的行、其余块原样保留，写前全部校验、有一处不对整次不写，媒体只按标记保留 / 删除 / 挪动；新增块类型须在写法里有表达或标记，并在 `ai_diary_markdown_edit_test.dart` 覆盖。撤下的工具在 `ai_tool_registry.dart` 的 `_retiredTools` 交给接手的工具，旧对话的卡片与撤销照常。
- 禁止：给智能体彻底删除、清空回收站、备份 / 恢复（含本地备份）/ 导入 / 导出 / 分享、网盘、同步配对、应用锁、私密设置、AI 自身设置、存储清理与重复合并的工具，只给 `open_page`。
- 必须：使用指南只在 `assets/ai_guide/zh|en/<id>.md`，禁止写不存在的功能；用户可见功能改动须同步文章（`ai_guide_test.dart` 兜底）。

## 记忆
- 必须：记忆模块 `AiModule.memory` 默认关闭；关闭时不注入快照、不暴露记忆工具、不在对话欢迎页展示推广卡片。
- 必须：记忆选项收进 `AiPreferences.memory`（单个 JSON 设置键 `app.settings.ai_prefs` 内部字段），禁止新增零散设置键；旧版 `aboutMe` 经 `migrateLegacyAboutMeToMemories` 幂等迁入 `ai_memories`（`user_written` / `profile` / `pinned`）后清空原字段。
- 必须：私密日记本、回收站、未解封胶囊与 AI 隐私排除项一律不参与记忆抽取与召回；单篇功能作用于私密日记时禁止读取或写入记忆；日记删除 / 转私密 / 排除时同事务清理来源并将无可用来源的记忆置为 `suspended` 或 `deleted`。
- 必须：AI 写入与外部导入必须经过本地敏感信息硬拦截（证件号、银行卡、密钥、联系电话、精确门牌）与指令注入校验；例外：用户在记忆页手动写入不受该硬拦截限制。
- 必须：AI 写入的 `origin` 必须由运行时按证据判定，禁止信任模型自报；`preference` 仅限用户手写或当前对话用户亲口说且通过重合度校验；对话推断直接生效并附可撤销卡片，日记推断默认进 `pending`（开 `autoConfirmInferred` 时直接生效），统计规律与外部导入一律进 `pending`。
- 必须：动态记忆快照只放对话首轮问题（及滑动窗口滑出后重放），禁止放进系统提示词；引用写作 `[Mn]`，整段对话连续编号（`AiMemoryRefBook`），复制 / 分享 / 另存为日记时去掉。
- 必须：记忆工具 `remember` / `update_memory` / `forget_memory` 受 `AiMemoryOptions.allowAiWrites` 独立门控（不受 `agent.allowChanges` 控制），全部实现带 `version` 乐观并发校验的 `undo`；对 `user_written` 记忆禁止直接改写或删除，只生成待确认提议。
- 必须：删除对话始终保留记忆（只删 `message` 来源行）；单段对话支持 `AiConversationOptions.memoryOff` 关闭记忆（不注入快照、不暴露工具、不参与整理与跨对话检索）。
- 必须：记忆 5 张表随完整备份导出恢复与合并，日记包不带；`ai_memories` 与 `ai_memory_entities`（内嵌排序后的 `sources`）纳入局域网同步（格式版本 7），编辑记忆 / 实体期间登记 `EditingSessionRegistry` 阻塞者。
