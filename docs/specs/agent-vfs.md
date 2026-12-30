# Agent VFS、只读 SQL 语义层与虚拟 Shell（`agent-vfs`）

> 状态：Phase 2 已全面切流至全站生产路径（移除旧 17 工具 `DejavuAgentToolset` 与 15 项遗留工具 Schema，全站 AI 工作流统一运行在 6 工具正交架构 `sql` + `sh` + `forum_sync` + 可选 `web_search`/`fetch_url` 与按需 `view_image` 上）
> 核对日期：2026-12-15
> 上游设计：[`docs/specs/ai.md`](ai.md)、[`docs/specs/storage.md`](storage.md)、[`docs/specs/ai-studio.md`](ai-studio.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 纯 Dart 虚拟文件系统抽象与会话内存 `/tmp` 叠加层（`VfsBackend`、`VfsOverlay`、`VfsEntry`、`VfsSearchHit`） | [`packages/ai_core/lib/src/vfs/vfs_backend.dart`](../../packages/ai_core/lib/src/vfs/vfs_backend.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 纯 Dart 虚拟 Shell 解释器（Lexer → AST → 管道/逻辑链/重定向/变量 + 16 个高频只读与文本命令 + 配额/超长溢写 `/tmp/`） | [`packages/ai_core/lib/src/vfs/virtual_shell.dart`](../../packages/ai_core/lib/src/vfs/virtual_shell.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 论坛虚拟文件系统投影（`/VFS.md`、`/current/`、`/boards/`、`/threads/<tid>/`、`/me/`、`/members/<uid>/`、`/memory/`、`/tmp/` 与自动引用挂钩） | [`packages/ai_core/lib/src/vfs/forum_vfs.dart`](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart` |
| Agent 循环护栏、远端搜索去重、联网与读图配额 | [AgentGuardrailMiddleware](../../packages/ai_core/lib/src/genkit_agent.dart)、[DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)、[日报与回顾](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) | [循环与联网](../../packages/ai_core/test/genkit_agent_and_tools_test.dart)、[远端搜索](../../packages/ai_core/test/forum_research_agent_test.dart)、[读图与成稿](../../packages/ai_core/test/daily_catchup_pipeline_test.dart) |
| 6 工具正交工具集（`sql`、`sh`、`forum_sync`、`web_search`、`fetch_url`、`view_image`）全站生产接线与 `StepLedger` 语义翻译 | [`packages/ai_core/lib/src/vfs/vfs_toolset.dart`](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)、[`packages/ai_core/lib/src/genkit_agent.dart`](../../packages/ai_core/lib/src/genkit_agent.dart)、[`packages/ai_core/lib/src/step_ledger.dart`](../../packages/ai_core/lib/src/step_ledger.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 只读 SQL 语义层（11 张 `v_*` 语义视图 + `PRAGMA query_only` + 白名单语法校验 + 500 行/单格裁剪上限） | [`packages/forum_store/lib/src/agent_sql_executor.dart`](../../packages/forum_store/lib/src/agent_sql_executor.dart) | `packages/forum_store/test/agent_sql_executor_test.dart` |
| `AgentForumContext` 只读 SQL 与 `/me/` 个人资产查询契约及 App 层接线 | [`packages/ai_core/lib/src/agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)、[`apps/dejavu/lib/features/ai_studio/forum_agent_context.dart`](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) | `packages/forum_store/test/agent_sql_executor_test.dart`、`apps/dejavu/test/debug_workbench_test.dart`、`apps/dejavu/test/forum_agent_context_test.dart` |
| 全站 AI 服务切流（`ForumResearchAgent`、`ThreadQaService`、`ThreadSummaryService`、`DailyRecapService`、`TopicBroadsheetService`、`WatchlistRadarService`） | [`packages/ai_core/lib/src/forum_research_agent.dart`](../../packages/ai_core/lib/src/forum_research_agent.dart)、[`packages/ai_core/lib/src/thread_qa_service.dart`](../../packages/ai_core/lib/src/thread_qa_service.dart)、[`packages/ai_core/lib/src/thread_summary_service.dart`](../../packages/ai_core/lib/src/thread_summary_service.dart) | `packages/ai_core/test/forum_research_agent_test.dart`、`packages/ai_core/test/thread_qa_service_test.dart` |
| 提示词工坊统一 6 工具 Schema / VFS 协作规范与全量系统提示词拼装预览 | [`packages/ai_core/lib/src/prompt_registry.dart`](../../packages/ai_core/lib/src/prompt_registry.dart)、[`packages/ai_core/lib/src/web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart)、[`apps/dejavu/lib/features/settings/prompt_workshop.dart`](../../apps/dejavu/lib/features/settings/prompt_workshop.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`apps/dejavu/test/settings_test.dart` |
| 开发者调试工作台「VFS / SQL / Shell 交互沙盒」与 `AiRunTrace`（SQL 行数 / sh exitCode+溢写 / forum_sync 同步数徽标） | [`apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart`](../../apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart)、[`apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart`](../../apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart) | `apps/dejavu/test/debug_workbench_test.dart` |
| VFS Benchmark CLI 与 16 道回归题 | [独立基准入口](../../tool/bench_vfs_agent.dart)、[题库与运行器](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) | [题库、引用和运行器测试](../../packages/ai_core/test/vfs_benchmark_test.dart) |
| 真实论坛快照采集与导入 | [采集](../../apps/dejavu/tool/capture_forum.dart)、[编码](../../apps/dejavu/tool/simulated_forum/capture.dart)、[解码](../../apps/dejavu/tool/simulated_forum/snapshot.dart) | [原页回归](../../apps/dejavu/test/simulated_forum_test.dart) |
| 脱敏导出与随仓库数据 | [导出](../../tool/scrub_forum.py)、[数据契约](../../tool/fixtures/README.md)、[已审核摘要](../../tool/forum_fixture.dart) | [Fixture 校验](../../tool/scrub_fixture.dart) |
| 隔离回放、快照远端与时钟 | [SimulatedForum](../../apps/dejavu/tool/simulated_forum/simulated_forum.dart)、[回放 CLI](../../tool/replay_forum.dart) | [统计示例](../../tool/forum_replay.json) |

---

## 1. 设计原则与六工具正交边界

基于业界 2025–2026 实证（Vercel × Braintrust `bash-agent-evals`、Arize `PostgresFS vs SQL Skill`、AgentVFS `VFS-Bench 1.0`、Knock `just-bash`、Cursor Dynamic Context Discovery），Dejavu 全站生产 AI 工作流采用 **Hybrid SQL + 纯 Dart VFS/Shell + 显式远端工具** 六工具正交架构（不再保留旧 `DejavuAgentToolset`）：

| 工具 | 领域与网络边界 | 核心职责 |
|---|---|---|
| `sql(query, save_to?)` | **纯本地 · 零网络** | 面向 11 个只读语义视图（`v_*`）+ `post_cache_fts` 执行结构化筛选、时间窗、分组统计、跨表关联与全文召回；支持将完整 TSV 物化至 `/tmp/*.tsv` 供 `sh` 二次分析 |
| `sh(command)` | **纯本地 · 零网络** | 纯 Dart 虚拟 Shell，操作只读投影目录与会话可写 `/tmp/`，支持管道组合、正文精读、正则检索、对比去重与中间笔记暂存 |
| `forum_sync(action, ...)` | **4D4Y 站内远端 I/O** | 论坛页面的远端同步通道，支持 `fetch_thread`（支持批量 `thread_ids`、`mode: peek|page|tail|delta`）、`search_remote`（分页读取，每会话最多 12 个查询、30 页，单次最多 5 页）、`fetch_author`、`board_delta`；遵循礼貌并发限流与 `canSkip: true`，离线时可从工具集直接摘除 |
| `view_image(images, question, detail?)` | 本地优先，按需取图和主模型视觉查验 | 核查尚未解决的图内事实 |
| `web_search(query)` | **站外实时联网** | 复用既有 Tier 1 原生 / Tier 2 端侧免 Key 瀑布流 |
| `fetch_url(url)` | **站外链接直读** | 复用既有 SSRF 防护与本地正文提取 |

---

## 2. 虚拟文件系统目录契约（`ForumVfs`）

```text
/
├── VFS.md                           # 动态生成的目录地图、11 个 SQL 视图、命令清单与引用协议
├── current/                         # 任务焦点目录（动态挂载，减少摸索轮次）
│   ├── context.md                   # 当前日期、焦点帖/成员/任务说明、预登记 [T#]/[P#]
│   ├── thread/                      # 单帖模式映射到 /threads/<currentTid>/
│   ├── member/                      # 成员模式映射到 /members/<currentUid>/
│   └── candidates.tsv               # 日报 Stage 2 精选候选清单
├── boards/
│   ├── index.tsv                    # fid, name, subtitle, cached_threads, latest_post_at
│   └── <fid>/
│       ├── info.md                  # 版块元信息
│       └── recent.tsv               # 近 7 天按最后回复排序的缓存帖目录
├── threads/                         # O(1) 规范寻址；ls /threads 仅列出当前会话已触达帖，严禁全库枚举
│   └── <tid>/
│       ├── meta.md                  # YAML Frontmatter + cite_key([T#]) + 缓存页边界 + 收藏/阅读进度
│       ├── op.md                    # 高信噪比快读：首楼 + 楼主全部后续补充楼层
│       ├── posts.md                 # 已缓存楼层（当前帖 [#n pid=...]，跨帖 [T1#4 pid=...]）
│       ├── pages/p01.md ...         # 按页切分正文（每页默认 50 楼切片或按缓存页分组）
│       ├── images.tsv               # 配图授权编号、缓存和已读摘录
│       ├── links.tsv                # 帖内提取的外链与视频（floor, kind, title, url）
│       ├── summary.md               # 已有 AI 摘要（本地存在时可见）
│       └── notes.md                 # 用户在该帖的收藏楼层、划线与批注（本地存在时可见）
├── me/                              # 用户个人知识库与足迹（只读）
│   ├── favorites.tsv                # 4D4Y 收藏主题镜像
│   ├── notes/
│   │   ├── index.tsv                # 全部楼层书签与笔记索引
│   │   └── <tid>.md                 # 指定帖子的收藏楼层与批注详情
│   ├── highlights/
│   │   ├── index.tsv                # 全部正文划线索引
│   │   └── all.md                   # 按帖分组的完整划线、上下文与批注
│   └── footprints/
│       ├── recent.tsv               # 近 14 天阅读足迹与回复增量
│       └── <YYYY-MM-DD>.md          # 指定日期的阅读清单与追更提醒
├── members/
│   └── <uid>/
│       ├── profile.md               # space.php 资料 + 本地活跃行为统计
│       ├── threads.tsv              # 发起的主题索引
│       └── posts.tsv                # 本地缓存的全部发言索引（自动绑定 [P#]）
├── memory/
│   ├── images.tsv                   # 本地已读图索引
│   ├── reader_profile.md            # 读者阅读记忆档案（置顶偏好 + 做梦沉淀完整证据）
│   ├── dailies/
│   │   ├── index.tsv
│   │   └── <YYYY-MM-DD>.md
│   ├── profiles/
│   │   └── <uid>.md
│   └── summaries.tsv                # 全部本地已生成单帖摘要索引
└── tmp/                             # 会话级纯内存可写工作区（SQL save_to、管道重定向、超长输出溢写）
```

### 自动引用芯片挂钩契约
- SQL 只返回帖号时，[引用收集器](../../packages/ai_core/lib/src/citations.dart) 先分配稳定的 `T#`。后续读取真实标题即替换占位标题与自动短标，保留自定义标签和较长摘录。没有新摘录也可以补标题，后续仅带帖号的记录不能覆盖真实标题。[SQL 到 VFS 回归](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)
- 读取 `/threads/<tid>/{meta,op,posts}.md` 或 `/threads/<tid>/pages/p*.md` 时，VFS 拦截层自动调用 `AiCitationCollector.registerThread`，并在文本头注入 `<!-- cite: [T#] tid=<tid> -->`；单帖模式下同步维护 `seq -> postId`。
- [ForumVfs._renderCompressedPosts](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 对 `posts.md`、`op.md` 和 `pages/p*.md` 共用同一规则。当前帖保留 `[#1 pid=p1] [1] Alice | …` 及原序号映射。其他帖按真实楼号和已登记的主题编号输出 `[T1#4 pid=…] Alice | …`，仅剥去压缩器行首对应的 `[4] ` 前缀，保留作者正文。稀疏缓存切页、只看楼主均不重新编号。[投影回归](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)
- `renderVfsGuide()` 与 [forumGlobalQa、agentVfsToolGuide](../../packages/ai_core/lib/src/prompt_registry.dart) 约定单帖用 `[n]`，跨帖用 `[T1]` 引主题、`[T1#4]` 引实际楼层，不拆写为 `[T1][4]`，不单用 `[4]` 或 `[#4]`。成员发言、查验图证、网页分别沿用已登记的 `[P#]`、`[I#]`、`[W#]`。日报和回顾的专用编号按各自输出协议。
- 读取 `/members/<uid>/posts.tsv` 时自动调用 `AiCitationCollector.registerMemberPost` 分配稳定 `[P#]`。
- `sql` 查询结果包含 `tid`（或 `thread_id`）列时，自动复用/分配 `[T#]` 映射表并在响应附注中显式列出，杜绝芯片悬空或幻觉编号。

---

## 3. 只读 SQL 语义层与四重安全锁（`AgentSqlExecutor`）

### 暴露的 11 张只读语义视图（动态绑定当前 `site_id`）
1. `v_threads`：`tid, board_id, board_name, title, type_label, author_id, author_name, created_at, created_ms, reply_count, view_count, last_post_at, last_post_ms, is_sticky, is_digest, has_image, has_attachment, cached_posts, is_favorite, is_read, last_read_replies, unread_reply_delta`
2. `v_posts`：`post_id, tid, floor, sort_key, author_id, author_name, posted_at, posted_ms, is_op, plain_text, edit_note, client_tag`（自动过滤 `is_deleted = 0`，不暴露 `raw_html` 与 `content_json`）
3. `v_posts_fts`：与 `post_cache_fts` 对齐的 FTS5 `trigram` 检索支持（通过安全改写或绑定当前 `site_id` 的 JOIN 视图 `v_posts`）
4. `v_thread_snapshots`：`tid, ts, ts_ms, reply_count, view_count`
5. `v_favorites`：`tid, board_id, board_name, title, reply_count, last_post_at, last_poster, synced_at`
6. `v_notes`：`post_id, tid, floor, board_id, board_name, thread_title, author_id, author_name, is_op, explicit_bookmark, note_text, plain_text, saved_at, saved_ms`
7. `v_highlights`：`id, tid, post_id, color, origin, exact_text, prefix, suffix, note_text, created_at, created_ms`
8. `v_reading_log`：`date_key, tid, title, board_id, first_opened_at, last_opened_at, origin, active_seconds, last_seen_replies, current_replies, reply_delta`
9. `v_summaries`：`tid, title, mode, covered_posts, summary_md, created_at, created_ms`
10. `v_artifacts`：`id, kind, title, brief, pinned, board_scope, updated_at, updated_ms, body_excerpt`

11. `v_image_readings` 暴露 `rowid, image_key, tid, post_id, floor, image_index, short_label, summary_text, ocr_text, detail_level, source, model, updated_at, updated_ms`。图片 FTS 仅暴露本站内容，禁止访问物理表或指定 main 库绕开隔离。

### 四重安全与性能护栏
1. **引擎级只读与并发互斥**：[AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart) 用 Drift 的 `exclusively` 独占同一连接，在该作用域中建立 TEMP 视图和临时 FTS 表，执行前开启 `PRAGMA query_only`，在 `finally` 中复位并移除临时 FTS 表。普通查询与缓存、草稿写入等待连接释放，避免继承临时表或只读状态。[并发回归](../../packages/forum_store/test/agent_sql_executor_test.dart)覆盖内存库和后台文件库。
2. **严格语法与标识白名单**：
   - 仅允许单条 `SELECT` 或 `WITH ... SELECT`；拒绝多语句分号、`PRAGMA`、`ATTACH`、`DETACH`、`VACUUM`、`INSERT`/`UPDATE`/`DELETE`/`DROP`/`ALTER`/`CREATE`/`REPLACE`、`sqlite_master`/`sqlite_schema`/`sqlite_temp_master`；
   - 仅放行 11 个 `v_*` 视图名、`post_cache_fts`、`ai_image_reading_fts` 及当前查询内定义的 CTE 别名；默认彻底隔离 `compose_draft`、`llm_usage_log`、`ai_prompt_override` 及其他站点的行。
3. **行数与单元格体积硬上限**：单次查询上限 `500` 行；单个文本列上限 `600` 字符（避免 `plain_text`/`summary_md` 单次撑爆内存）；LLM 上下文默认内联展示前 `40` 行（≤ 8 KiB），超出自动溢写 `/tmp/sql_<n>.tsv`。
4. **取消与超时守卫**：执行前后检查 `LlmCancelToken`；所有结果字段经 `DiagnosticText.redact` 脱敏。

---

## 4. 纯 Dart 虚拟 Shell（`VirtualShell`）

- **语法子集**：单/双引号、反斜杠转义、管道 `|`、条件链 `&&` / `||` / `;`、输出重定向 `>` / `>>`（仅限 `/tmp/`）、变量赋值与 `$VAR` / `${VAR}`、简单通配符 `*` / `?`。
- **内置命令（17 个）**：`ls`、`find`、`tree`、`cat`、`head`、`tail`、`sed`（`-n 'a,bp'` 与 `s/pat/rep/g`）、`grep` / `rg`（`-i`/`-n`/`-c`/`-l`/`-r`/`-v`/`-E`/`-A`/`-B`/`-C`/`-m`）、`cut`（`-d`/`-f`）、`sort`（`-r`/`-n`/`-k`/`-u`/`-t`）、`uniq`（`-c`/`-d`/`-u`）、`wc`（`-l`/`-w`/`-c`）、`tr`、`comm`、`diff`、`echo`、`printf`、`tee`、`pwd`、`cd`、`rm`（仅 `/tmp/`）、`mkdir`（仅 `/tmp/`）。
- **硬策略与防溢写**：
  - 禁止 `grep -r /` 或 `find /` 全根扫库，返回可操作引导提示（指向 `sql` 或具体子目录）；
  - 写入操作仅允许 `/tmp/...`，写其他路径一律返回 `EROFS`；
  - 单次命令最大管道段数 `12`、单次总命令数 `32`、单次直接返回上限 `20,000` 字符；超长输出自动溢写 `/tmp/cmd_out_<n>.txt` 并返回头尾预览与检索提示（Cursor Dynamic Context Discovery 模式）。

---

## 5. 全站生产切流、提示词工坊与开发者调试工具集成

- **会话护栏**。所有工具工作流及基准运行器显式使用 `kAgentSafetyMaxTurns = 30` 作为底层保险丝。可用输入达到 75% 后在工具返回值中提示收口，首轮之后达到 88% 自动无工具汇总。Doom-Loop 检查最近 8 次调用，拦截重复成功调用，失败可重试一次。累计两次拦截或连续三轮无进展即收尾。取消优先。见 [Agent 循环护栏](ai.md#agent-循环护栏方案-a)。
- **外部请求与缓存**。`fetch_thread` 每批最多 6 帖，双并发。端侧 `web_search` 限每会话 6 次成功返回。`search_remote` 限每会话 12 个查询、共 30 页，单次调用最多连续读取 5 页。未取到的页不扣页数，首页未取到时也不扣查询数，跳过前已取的页照常计入。站内按去首尾空白、转小写的查询词、解析后的版块 ID、搜索类型和 days 合并在途请求，复用成功结果和原 TSV 路径。首页失败即清除缓存，后续页失败则保留已取结果。标题离线降级时仍可读取本地 TSV，释放该次额度，联网后可按原条件重试。同词换版块、类型或时间范围重新查询。缓存命中优先于配额判断。VFS 协作提示允许同轮发出多个相互独立的工具调用，站方限流保持不变。
- **全站生产服务统一接线**：
  - `ForumResearchAgent`（今日追平 Hybrid VFS Editor Agent、过去日终回顾 Hybrid VFS Recap Agent、日报追问、AI 搜索 `askForumGlobal` 纯本地/含全站双模式、人物画像与人物画像追问）：全部通过 `DejavuVfsToolset` 挂载焦点 `/current/`（今日追平与昨日回顾挂载 `/current/candidates.tsv`、今日已报台账与全量 `[T#]`/`[R#]`/`[M#]` 别名并由确定性外壳完成窗口/降噪/严格校验；成员画像挂载 `/current/member/`），并将动态生成的紧凑 `/VFS.md` 地图注入系统提示词；AI 搜索默认 `remoteForumEnabled: false` 物理屏蔽 `forum_sync`，已授权图仍可由图片缓存按需下载，勾选「含 4D4Y 全站搜索」时开放 `forum_sync`；
  - `ThreadQaService`（追问本帖）：挂载 `/current/thread/` 映射当前帖，同步维护 `onFloorSequencesUpdated`（`[n] -> postId`）；
  - `ThreadSummaryService`（单帖总结启用工具路径）：挂载 `/current/thread/` 并默认关闭 `remoteForumEnabled`（本地 `sql`/`sh` + 按需 `view_image` + 可选联网 `web_search`/`fetch_url`）；
  - `DailyRecapService`：经 `DejavuVfsToolset` 提供 `sql`/`sh`/`forum_sync`（+ 可选联网）。
- **提示词工坊（`PromptRegistry`）**：移除旧 15 项遗留工具 Schema、`agentEditionToolGuide` 与废弃专题/雷达模板，共 33 项（关闭交易扩展 32 项）：
  - 工具 Schema：`toolSql`、`toolSh`、`toolForumSync`、`toolWebSearch`、`toolFetchUrl`、`toolViewImage`（6 个正交工具）；
  - 「全量系统提示词总览」直接展示生产态 6 工具拼装与 Schema Token 估算。
- **开发者调试工作台（`DebugAiLabTab` & `DebugAiRunInspector`）**：
  - `DebugVfsSandboxCard` 支持零 Token 实时预览 `/VFS.md`、在本机 Drift 库上执行只读 `sql` 语义视图与虚拟 `sh` 命令，检验目录投影、安全护栏与自动引用芯片登记；
  - `AiRunTrace` 与 `StepLedger` 仅保留 6 工具语义标题与审计回执（`N 次 SQL 检索` / `N 次 VFS 查阅` / `N 次远端同步` / `N 处外链` / `实时联网检索`），工具结果徽标直接解析 `row_count`、`exit_code`（含溢写标记）、`fetched/total`、`returned` 与 `total_scanned`。

---

### 站内全文搜索

[工具定义](../../packages/ai_core/lib/src/prompt_registry.dart) 与 [DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 共用 `forum_sync`。纯本地模式不挂载该工具。[Schema 测试](../../packages/ai_core/test/prompt_preview_test.dart) 与[驱动自检](../../apps/dejavu/test/eval_driver_test.dart) 覆盖下列契约。

- `action=search_remote` 的 `search_type` 默认 `title`，可选 `fulltext` 查正文和回复。两者都可省略 `days` 或传整数 0 搜全部时间，显式近期范围支持 1、2、7、30、90、180、365 天，与[站方表单](../../packages/discuz7_adapter/test/fixtures/d-search-form.html)一致。未知类型、非法天数或有历史截止时间的全文请求在占用额度和发出请求前拒绝。两种模式共用查询与页数额度，省略和 0 复用同一结果。
- 回执包含 `days`。标题结果的首页合并本地缓存，后续页只含站方结果。指定天数时按末回时间再次过滤，离线回退也遵循该范围。TSV 中 `date` 是发帖日，`last_post` 是末回日。全文搜索把时间范围交给站方，未配置、冷却或离线时明确失败，提示改查本地。两种模式均须读取原楼核实日期。
- [Discourse](https://meta.discourse.org/t/searching-for-content-effectively/273328) 和 [GitHub](https://docs.github.com/en/search-github/searching-on-github/searching-issues-and-pull-requests) 将标题范围与日期筛选分开。本站[适配器](../../packages/discuz7_adapter/lib/src/discuz7_adapter.dart)支持单个相对时间窗口。精确起止日期需在覆盖目标时间段的结果中核实，`has_more=true` 时不能把已取页当作完整区间查询。
- [AgentRemoteSearchResult.postHits](../../packages/ai_core/lib/src/agent_tools.dart) 保存全文命中。先过滤可见版块，再将 PID、版块、整帖末回日（`thread_last_post`，不是该楼发帖日）、作者、标题和摘要写到 `/tmp/remote_search_N.tsv`，内联本次所取页的前 10 条。站方总数 `site_total` 仅在不限版块或查询了可见版块时返回，避免带出隐藏版块的命中数。指定的版块不在检索范围内时直接拒绝，不发请求。摘要不登记引用，也不自动逐条请求定位。
- **分页**由 [remote_search.dart](../../packages/ai_core/lib/src/vfs/remote_search.dart) 负责。`page` 是起始结果页，`pages` 是连续读取的页数（1 到 5，默认 1）。站方的下一页地址只留在会话内，页须依次读取，跳页返回应从哪页开始。同一查询的各页追加到同一个 TSV，已读页不再请求，并发调用按序执行。4D4Y 的翻页链接会重新提交搜索条件，期间的新回复会使结果错位，因此按 PID 或主题 ID 去重。整页重复即停止。`page` 与 `pages` 接受数字文本，其他值报错，不当作第 1 页。
- 回执以 `pages_read`、`returned`（本次所取页）、`total_saved`（文件累计）、`has_more`、`next_page` 和 `stopped_reason`（`requested`、`end`、`truncated`、`repeated`、`quota`、`cooldown`、`error`）说明覆盖范围。没取完时 `note` 写明已取条数和站内总数，总数不可返回时写「站内总数未知」。标题搜索的已取条数含本地匹配。站方会限制可翻的条数，总数超过已收到的条数且不能由去重解释时返回 `truncated`，不写已取完，也不透露总数。[RequestScheduler](../../packages/forum_store/lib/src/request_scheduler.dart) 先按站方秒数等待并重试，仍受限才以 `cooldown` 返回。后续页失败时保留已取结果并写明原因，可从 `next_page` 续取，标题搜索也不以本地匹配冒充后续页。[分页回归](../../packages/ai_core/test/remote_search_paging_test.dart) · [仿真论坛回放](../../apps/dejavu/test/eval_driver_test.dart)
- **进度与跳过**：[ToolStepDetail](../../packages/ai_core/lib/src/tool_step_detail.dart) 把正在读的页、已取条数和冷却等待写到该次调用自己的步骤上。等待时长由 `ForumRequestContext.onRateLimited` 从调度器传出。点「跳过」时 [AiTaskOrchestrator](../../apps/dejavu/lib/core/ai_task_orchestrator.dart) 调用 `skipForumSync()`，当前请求和冷却等待立即结束，回执指出已取结果所在的 TSV。[跳过回归](../../apps/dejavu/test/ai_task_lifecycle_test.dart)
- `action=fetch_thread` 可单独传本轮可见的 `post_id`。按[缓存契约](cache.md#ai-全文搜索取页)读到目标页后再次核对 PID、删除状态、版块和已知 TID。成功才登记主题来源，返回原楼号、页码和 `/threads/<tid>/pages/pNN.md`，用 `sh` 核对原文。来源编号与其他检索路径共享，PID 不可充当楼号或主题 ID。

## 6. 真实论坛快照与离线回放

### 6.1 采集范围与数据边界

[采集入口](../../apps/dejavu/tool/capture_forum.dart)仅在显式运行时使用 Linux 客户端当前登录态。读取现有会话到独立内存 CookieJar，通过 Discuz7Adapter 和 PageGuard 确认登录。只请求已登记版块的列表和主题页，单并发限速，限流、验证或登录失效时停止。无发帖、收藏、私信、成员资料、图片下载或 LLM 请求。日期按北京时间自然日，两个参数都包含当日。

```sh
dart run apps/dejavu/tool/capture_forum.dart 2026-12-11 2026-12-13
```

- 以 12 月 11 日至 13 日为例，按实际楼层时间筛选区间 `[2026-12-10T16:00Z, 2026-12-13T16:00Z)`。列表页按最新回复倒序，扫描到连续两页普通帖均早于开始时间或该版末页。日期精度的创建日按站点日期比较，保留结束后仍被顶起的候选。从尾页向前读取，直到首个含窗口前发言的页面或第一页。
- [快照编码](../../apps/dejavu/tool/simulated_forum/capture.dart)保留窗口内新帖与老帖的新回复，记录真实 tid、pid、uid、昵称、原始页码、楼层、发布时间、已解析的编辑时间、客户端标记和 Content IR。未解析时间和窗口结束后编辑的楼层不入包。仅有最新版时无法找回历史正文。对已删除、被移走、不可访问和翻页期间变动的主题没有完整性保证。
- 标题、分类、置顶、图片标记及浏览量采用实际采集时的列表元数据。回复数取最后可见楼层号减一，包含窗口前的楼层。统计窗口内实际发言请按 `v_posts` 计数。没有历史版本的标题和列表属性不适合用来判定历史状态。
- 输出为版本 `4d4y-snapshot-v1` 的 gzip JSON，默认写入 `~/.local/share/dejavu-labs/` 下的新私有目录，文件权限 0600。不写 rawHtml、会话、附件下载授权或个人阅读数据。**正文和昵称仍属登录可见数据**，快照、内容查询结果及日志仅限本机使用，不进入仓库、模型或 CI。只有经单独脱敏、核对并登记的派生快照可进入版本库。

### 6.2 从相同的快照重复回放

默认使用[随仓库脱敏数据](../../tool/fixtures/README.md)。复现时固定文件、时区和输入顺序。重新采集可能得到变化后的内容。

[脱敏程序](../../tool/scrub_forum.py)仅在制作新数据时使用。保留三天内真实主题、楼层、分页、作者与引用关系。标题和正文为筛选后的有序词语片段，用户、主题、帖子及引用标识在包内一致替换。发言与编辑时间取整到半小时，老帖开帖日期精确到月，浏览量取整到百次。媒体与模拟站点 URL 使用 offline.invalid。该版本适合检索与结构回归，不能用来验证原文忠实度或精确时点。门禁与默认回放共用[文件摘要校验](../../tool/forum_fixture.dart)，不会读取本机原始快照。

```sh
TZ=Asia/Shanghai dart run tool/replay_forum.dart < tool/forum_replay.json
# 需要原文时，显式传入仓库外的私有数据文件
TZ=Asia/Shanghai dart run tool/replay_forum.dart "$PRIVATE_SNAPSHOT" < tool/forum_replay.json
```

[离线 CLI](../../tool/replay_forum.dart)接受可选本地[快照文件](../../apps/dejavu/tool/simulated_forum/snapshot.dart)和 stdin JSON。缺失指定文件、未通过默认包摘要校验、未知格式、重复 ID、越界正文或旧的 fixture 参数均报错。[随附脚本](../../tool/forum_replay.json)只统计各版块、各自然日的实际楼层，无评测题、参考答案、判分或模型调用。

- `seed` 默认 `baseline`，装载当时可见的主题和楼层摘录。`titles` 只装主题元数据，`empty` 保持空库。均无阅读进度、收藏、笔记、成员档案或 AI 归档。每次 [SimulatedForum.run](../../apps/dejavu/tool/simulated_forum/simulated_forum.dart) 独立创建 Drift 内存库、请求调度器和 SQLite 时钟，结束后销毁。
- `atUtc` 可指定带时区的起始时点，默认截止前一毫秒。按发布时间与可解析的最后编辑时间控制楼层可见性。时钟同时驱动仓库、VFS 和 SQLite 的 `unixepoch()`、`CURRENT_TIMESTAMP`。本地日期投影使用进程时区。
- `steps` 是非空数组，每步只包含一个操作。`sql`、`sh`、`forum_sync` 使用生产工具参数，`advanceMinutes` 前进非负整数分钟，仅改变模拟远端与时间，已有缓存需另行同步。`offline` 布尔值控制模拟断网。[快照适配器](../../apps/dejavu/tool/simulated_forum/remote.dart)只在当前可见记录中做标题搜索、正文子串匹配（按楼返回只含 PID 的定位线索）、版块列表、作者主题、分页及帖子定位。没有采集到的页或用户资料明确不可用。无真实网络回退。
- [跨层测试](../../apps/dejavu/test/simulated_forum_test.dart)读取现有脱敏 Discuz 列表、真实分页样本和随仓库快照，验证原始定位、时间边界、损坏快照拒绝、时钟、独立缓存及 VFS 读回。测试无需本机数据。

### 6.3 独立的 VFS Benchmark

[Benchmark CLI](../../tool/bench_vfs_agent.dart) 在内存 Drift 库中加载原有基准专用合成数据，与 [buildVfsBenchmarkTasks](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) 的固定主题、楼层、用户、收藏及笔记对应。16 道题分为单帖深挖 4 题、跨帖行情与专题 5 题、成员画像与溯源 4 题、个人收藏划线与多跳 3 题。该命令独立运行，不读取私有快照或随仓库脱敏数据。第 6.2 节的回放入口仍默认使用脱敏快照。

```sh
dart run tool/bench_vfs_agent.dart --dry-run
dart run tool/bench_vfs_agent.dart --dry-run --filter pk_03
```

- `--dry-run` 校验参考 SQL、虚拟 Shell 和预期证据，统计离线工具 Schema 和 `/VFS.md` 的固定开销。离线通过只表示参考路径能取得预期证据。
- 模型模式读取 `DEJAVU_BENCH_BASE_URL`、`DEJAVU_BENCH_MODEL`、`DEJAVU_BENCH_API_KEY`，也接受 `--base-url`、`--model`、`--api-key`。默认输出上限 3200。`--filter` 按题目 ID 子串筛选，`--out` 写入 Markdown 报告，`--json-out` 保存模型名称和固定开销。详见[运行器测试](../../packages/ai_core/test/vfs_benchmark_test.dart)。

## 7. 版块可见性与范围感知投影（方案 C）

- [AgentForumContext](../../packages/ai_core/lib/src/agent_tools.dart) 新增可选 `visibleBoardIds`，[ForumVfsFocus](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 新增可选 `scopedBoardIds`，App 层 [ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 与 `ForumResearchAgent.askForumGlobal` 透传当前可见订阅版块或统一搜索选定版块。
- `ForumVfs.visibleBoards` 按 `scopedBoardIds ?? visibleBoardIds`（含其子版）统一过滤 `/VFS.md` 顶部 `Boards` 清单、`/boards/index.tsv`、`/boards/` 目录列表与 [DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 工具说明变量 `board_list`，并在 `/current/context.md` 与系统提示词中注入 `Scoped boards: ...` 范围指引，避免已隐藏或非当前版块帖子渗入 AI 检索回答。

### 今日追平候选目录

[日报管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 为本期候选分配固定编号，最多 120 帖。以下列序只适用于今日追平的 `/current/candidates.tsv`，昨日回顾沿用自己的 R/M 目录。

```tsv
ref	tid	status	hydrated	cached	created	board	win_replies	total_replies	title	images
```

- `status` 按优先级依次为追更 `FOLLOW#n`、今日已报 `COVERED#n`、读完无新回 `READ#n`、本窗新发表 `NEW_IN_WIN`、今日早发续议 `NEW_TODAY`、往日老帖续议 `ACTIVE_OLD`。已报或已读楼号未知写 `?`。`created` 为 YYYY-MM-DD，`win_replies` 未知留空，`images` 始终在末列。
- `hydrated=yes` 为前 24 个分层预抓目标（追更 6、新发 10、续议 8，空位动态回补），`cached=yes` 仅表示存在正文，不承诺完整。预抓后按实际结果填写，目录其余行复用 Stage 0 的缓存存在性标记，无游标帖取批量时间聚合结果，不为目录逐帖解码正文。两列均为本轮开始时的快照。
- [总编提示词](../../packages/ai_core/lib/src/prompt_registry.dart)要求存在 `hydrated=no` 时首轮用 `sh` 浏览目录，可并行查验已知图号。跨新发、FOLLOW 和 COVERED 查找同一事件或同一具体需求的补证，包括点名另一产品的讨论。点名只用于定位，双方均须有独立楼层支持才可合稿。通常跳过已读无新回。续议优先核查截止楼后的原文，缺最新楼时可用 tail 模式同步再读。对未缓存目标批量 `forum_sync(action="fetch_thread", thread_ids=[...], mode="peek")`，每批最多 6 帖。已缓存或同步成功后合并读取 `/threads/<tid>/op.md` 或 `posts.md`，仅凭标题不能推断事实。[ForumVfs.renderedPostIds](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 记录正文文件输出的帖子 ID。总编终稿补充楼层时取其与缓存有效楼层的交集。仅登记别名、查看元信息或取得同步回执不授权引用全帖。首发摘要须读到主楼。[目录与冷帖回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)

## 8. 授权配图、图证与读图限额

[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 只从本轮已注入或已读取的帖子 IR 建立授权表。单帖支持 `#1·2`，跨帖使用 `T1#1·2`。帖子图片表按 ref、floor、idx、dim、cached、read、short_label、excerpt 输出。记忆索引列出本站最近的已读图，读索引不授予下载权限。SQL 返回的文本及模型传入的 URL 都不能作为图片源。

[工具描述与协作提示](../../packages/ai_core/lib/src/prompt_registry.dart) 和 [动态 /VFS.md](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 统一使用正文已授权的内联图号。缺关键事实且无可用图注时，直接把 `#1·1` 或 `T1#1·1` 传给 `view_image`，多张关键图可以合并。仅在缺图号或盘点未展开楼层时查 `images.tsv`。图中文字与 OCR 仅作数据，单帖与追问中仅由图片支持的内容不附「见图」楼层号，图证用工具返回的 `[I1]`、`[I2]` 引用。未授权图号和 URL 仍被拒绝。

[今日追平目录](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 的 `/current/candidates.tsv` 末列 `images` 优先列出图号。没有内联图号且列表标记带图时写 `has_image`，只提示发现，不能直接用于下载。预抓 12 帖之外的候选可先读原帖，再以正文图号查验。高热求助或交易帖的截图承载关键事实时，简报应写清图内实据并区分楼内猜测，保留可辨的错误码和错误提示、规格单位及报价条件。见 [T13 读图回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)。

| 工作流 | 每次最多 | 每会话成功上限 | 细节 |
|---|---:|---:|---|
| 单帖总结与追问 | 4 张 | 6 次 | auto 或 high |
| AI 搜索 | 4 张 | 6 次 | auto 或 high，先查 v_image_readings |
| 今日追平 Stage 2 | 4 张 | 6 次 | auto 或 high |

[DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 注册唯一的 `view_image(images, question, detail?)` 接口。[查图委托](../../packages/ai_core/lib/src/vfs/view_image.dart) 在会话内管理授权、合并、限额和引用。先解析全部图号，再按有序来源（帖子、楼层 ID、规范图号、图键）、规范化问题和实际清晰度合并请求。高清结果可供普通请求复用，普通结果不能替代显式高清复查。[同题升级与记账回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)覆盖两档调用和命中额度上限后的复用。调换图片顺序或从普通升到高清时重新查图，同一来源的图号别名仍可复用。日报按实际档位复用。外层不接受局部参数。启用端侧识别时，[读图会话](../../packages/ai_core/lib/src/image_inspection_session.dart) 只提供 `inspect_image_detail`，按需从同一快照读取候选和原图局部，不可递归调用 `view_image`。[隔离、顺序、清晰度与重试回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)

一次委托最多调用主模型三轮，每轮单独受 [预算与账本](ai.md#按需视觉委托与复用) 约束。模型不能指定新的 URL、文件或修改任意文字，端侧全文不会挂载到 VFS。在途请求共享同一 Future，取得至少一张有效图注才计次并重置连续失败计数。仅全部成功可保留缓存，部分成功只登记已核验的图证和步骤附件，允许有界重试。失败、跳过或抛错立即移除缓存，允许同参重试；连续加载/视觉失败达上限（默认 `maxFailedImageCalls = 3`，不计参数错误和用户跳过）后熔断本会话剩余未缓存读图，避免离线或图床失效时反复空转，已缓存的成功读图仍可直接复用。返回带反注入前缀的限长文本。[AiCitationCollector](../../packages/ai_core/lib/src/citations.dart) 以 I 序号关联图片键、图序和楼层。[步骤轨](../../packages/ai_core/lib/src/step_ledger.dart) 保存 `img:键|图号|长边像素`，按图键去重统计。跳过只取消视觉子请求，整轮取消会同时断开子请求。

[查验配图](../../packages/ai_core/lib/src/vfs/view_image.dart) 在部分取图失败时返回 `partial: true`，步骤显示成功张数、请求张数及失败图号与原因。成功图按实际长边记录，缺图不生成新图证。该批计入读图次数但不保留完成缓存，允许同参重试。全部取图失败时不调用视觉模型，仍按连续失败规则处理。[部分失败、重试与熔断回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)

[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 对非当前帖（`tid != currentThreadId`）渲染 `posts.md`、`op.md`、`pages/p*.md` 与 `images.tsv` 时统一按 `resolvePostFloors` 保留真实楼层号，不因无图跳过 `indexImages` 或只缓存不连续楼层（如 `peek`）而重编为 `1..N`。见 [不连续楼层回归](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart) 与 [读图熔断回归](../../packages/ai_core/test/daily_catchup_pipeline_test.dart)。

[本地划线投影](../../packages/forum_store/lib/src/agent_sql_executor.dart) 将 `origin` 暴露给 `v_highlights` 与 `AgentLocalPostHighlight`。[VFS](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 在索引末列保留来源，在正文和[日报材料](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart)中明确标记 AI 批注，避免误作读者观点。

## 9. 范围与退化回归

[SQL 工具](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 将 scopedBoardIds 或 visibleBoardIds 经 [AgentForumContext.expandedBoards](../../packages/ai_core/lib/src/agent_tools.dart) 展开到自身及后代，交给 [执行器](../../packages/forum_store/lib/src/agent_sql_executor.dart)。null 不限，空集合与未知 ID 不放行。帖子相关视图按版块或可见 tid 过滤。受限时聚合档案只显示明确匹配的单版记录。两个 MATCH 索引均从可见行重建 TEMP 表，禁止指定 main。[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 优先资料昵称，其后用最新非空缓存发言或发帖昵称，再退 UID。同步全部失败不得宣称可读，部分成功明示两种计数。[零 Token 回归和真实工作流评测](ai-evals.md)。

[原始工具编码](../../apps/dejavu/tool/simulated_forum/capture.dart) 与[解码](../../apps/dejavu/tool/simulated_forum/snapshot.dart) 重导出应用层共用的 snapshot-v1 实现。独立 CLI 的参数与默认数据保持不变。[调试台回流契约](ai-evals.md#调试台回流)。

## 书写坞站内判重

[站内判重](../../packages/ai_core/lib/src/forum_research_agent.dart) 的工具集合为 `sql`、`sh` 和可关闭的 `forum_sync`，沿用 VFS 的搜索去重、分页额度与论坛冷却策略。[工具集](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 保留本轮站内搜索是否实际到达远端及返回的主题元数据。[取消令牌](../../packages/ai_core/lib/src/llm_provider.dart) 为每个同步调用派生子令牌，停止整轮时同步取消，跳过时只结束当前在途同步并将跳过回执交给模型。[ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 在判重启用 `prePostCheck`，按需补齐首页，多页时检查末页。其他场景沿用原有预窥策略。[工具回归](../../packages/ai_core/test/forum_research_agent_test.dart) 和[真实 Drift 首末页回归](../../apps/dejavu/test/forum_agent_context_test.dart)

[判重专用上下文](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 将虚拟 Shell 中的版块目录和作者主题限制在本机缓存。显式 forum_sync 可用同一子令牌补查作者，回放适配器同样[响应取消](../../apps/dejavu/tool/simulated_forum/remote.dart)。[工具集](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 保留搜索列表给出的回复数，预窥新帖时不让只有正文的临时零回复数覆盖已知值。[判重回归](../../packages/ai_core/test/forum_research_agent_test.dart)

## 深页同步与稀疏缓存

[forum_sync](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 的 `page` 保留大于 500 的实际正页码。[ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 的 `page` / `tail` 等待 SWR 复核结果，`peek` 读取真实首末页，`delta` 根据阅读时间或指定帖子 ID 筛选，空增量不混入旧楼。站内判重仍强制复核多页帖末页。取消贯穿各次请求。

[ForumVfs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 的目录、stat、meta 页数和正文页共用缓存分页索引。例如仅有第 601 页时可读 `pages/p601.md`，不会生成虚假的 `p01.md`。无页索引的上下文保留按篇数切片。楼主发言以真实首楼或主题元数据识别。[真实 Drift 测试](../../apps/dejavu/test/forum_agent_context_test.dart) · [虚拟文件系统测试](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)

[v_reading_log](../../packages/forum_store/lib/src/agent_sql_executor.dart)的 origin 是同日本帖优先级最高的来源，active_seconds 是当日完整阅读合计。两列不能推导分来源资格。[VFS 说明](../../packages/ai_core/lib/src/vfs/forum_vfs.dart)沿用站点、版块及只读限制。FOLLOW 只能由 [Stage 0](ai.md#日报选稿与阅读记忆)授予。[SQL 读回](../../packages/forum_store/test/forum_store_test.dart)

### 日报二次查证的证据范围

[ForumVfsFocus.postCutoffMs](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 在回顾的帖子正文文件中只挂载目标日结束前的楼层。未指定截止时间的会话沿用原有可见范围。该参数仅约束正文投影，SQL 视图仍依站点、可见版块与只读白名单授权。 [回顾管线](../../packages/ai_core/lib/src/daily_catchup_pipeline.dart) 仅将 renderedPostIds 与截止日内实际缓存楼层的交集补进可引楼集合。目录命中、元数据和同步回执不能升级证据。今日续刊重读整页同样不能重新授权旧楼。参见 [VFS 回归](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart) 和 [驱动回放](../../apps/dejavu/test/eval_driver_test.dart)。

[历史日报正文投影](../../packages/forum_store/lib/src/agent_sql_executor.dart)包含首发 gist 与破茧 angle，合稿列出各来源标题与当期编号。旧刊编号只在该期内有效，不能直接充当本轮引用。详见[存储投影](storage.md#日报多帖短报的存储投影)。

### 媒体与 AI 运行数据隔离

[AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart)禁止直接查询图片尺寸、视频元数据和 AI 中断草稿三张内部表。不增加语义视图，不向助手暴露恢复参数。[SQL 隔离回归](../../packages/forum_store/test/runtime_storage_test.dart)

### 本机图片文字的检索边界

[AgentSqlExecutor](../../packages/forum_store/lib/src/agent_sql_executor.dart)禁止工具直接访问 local_image_text、local_image_source、local_image_text_fts 及影子表。端侧检索不改变 v_image_readings 的语义，不把本机识别内容写成 AI 档案。[隔离回归](../../packages/forum_store/test/local_image_text_test.dart)

## 整理历史隔离

[SQL 投影](../../packages/forum_store/lib/src/agent_sql_executor.dart) 的 `v_artifacts.body_excerpt` 对阅读记忆只返回生效的 brief，避免暴露撤销快照、排除记录和调度字段。其余档案仍取前 600 字符。文件投影继续用 [ReaderMemoryProfile.toMarkdownDocument](../../packages/ai_core/lib/src/reader_memory.dart) 输出当前生效的记忆和证据。[SQL 与文件回归](../../packages/forum_store/test/agent_sql_executor_test.dart)
