# Agent VFS、只读 SQL 语义层与虚拟 Shell（`agent-vfs`）

> 状态：Phase 2 已全面切流至全站生产路径（移除旧 17 工具 `DejavuAgentToolset` 与 15 项遗留工具 Schema，全站 AI 工作流统一运行在 5 工具正交架构 `sql` + `sh` + `forum_sync` + 可选 `web_search`/`fetch_url` 上）
> 核对日期：2026-12-10
> 上游设计：[`docs/specs/ai.md`](ai.md)、[`docs/specs/storage.md`](storage.md)、[`docs/specs/ai-studio.md`](ai-studio.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 纯 Dart 虚拟文件系统抽象与会话内存 `/tmp` 叠加层（`VfsBackend`、`VfsOverlay`、`VfsEntry`、`VfsSearchHit`） | [`packages/ai_core/lib/src/vfs/vfs_backend.dart`](../../packages/ai_core/lib/src/vfs/vfs_backend.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 纯 Dart 虚拟 Shell 解释器（Lexer → AST → 管道/逻辑链/重定向/变量 + 16 个高频只读与文本命令 + 配额/超长溢写 `/tmp/`） | [`packages/ai_core/lib/src/vfs/virtual_shell.dart`](../../packages/ai_core/lib/src/vfs/virtual_shell.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 论坛虚拟文件系统投影（`/VFS.md`、`/current/`、`/boards/`、`/threads/<tid>/`、`/me/`、`/members/<uid>/`、`/memory/`、`/tmp/` 与自动引用挂钩） | [`packages/ai_core/lib/src/vfs/forum_vfs.dart`](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart` |
| 5 工具正交工具集（`sql`、`sh`、`forum_sync`、`web_search`、`fetch_url`）全站生产接线与 `StepLedger` 语义翻译 | [`packages/ai_core/lib/src/vfs/vfs_toolset.dart`](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)、[`packages/ai_core/lib/src/genkit_agent.dart`](../../packages/ai_core/lib/src/genkit_agent.dart)、[`packages/ai_core/lib/src/step_ledger.dart`](../../packages/ai_core/lib/src/step_ledger.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`packages/ai_core/test/genkit_agent_and_tools_test.dart` |
| 只读 SQL 语义层（10 张 `v_*` 语义视图 + `PRAGMA query_only` + 白名单语法校验 + 500 行/单格裁剪上限） | [`packages/forum_store/lib/src/agent_sql_executor.dart`](../../packages/forum_store/lib/src/agent_sql_executor.dart) | `packages/forum_store/test/agent_sql_executor_test.dart` |
| `AgentForumContext` 只读 SQL 与 `/me/` 个人资产查询契约及 App 层接线 | [`packages/ai_core/lib/src/agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)、[`apps/dejavu/lib/features/ai_studio/forum_agent_context.dart`](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) | `packages/forum_store/test/agent_sql_executor_test.dart`、`apps/dejavu/test/debug_workbench_test.dart`、`apps/dejavu/test/forum_agent_context_test.dart` |
| 全站 AI 服务切流（`ForumResearchAgent`、`ThreadQaService`、`ThreadSummaryService`、`DailyRecapService`、`TopicBroadsheetService`、`WatchlistRadarService`） | [`packages/ai_core/lib/src/forum_research_agent.dart`](../../packages/ai_core/lib/src/forum_research_agent.dart)、[`packages/ai_core/lib/src/thread_qa_service.dart`](../../packages/ai_core/lib/src/thread_qa_service.dart)、[`packages/ai_core/lib/src/thread_summary_service.dart`](../../packages/ai_core/lib/src/thread_summary_service.dart) | `packages/ai_core/test/forum_research_agent_test.dart`、`packages/ai_core/test/thread_qa_service_test.dart` |
| 提示词工坊统一 5 工具 Schema / VFS 协作规范与全量系统提示词拼装预览 | [`packages/ai_core/lib/src/prompt_registry.dart`](../../packages/ai_core/lib/src/prompt_registry.dart)、[`packages/ai_core/lib/src/web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart)、[`apps/dejavu/lib/features/settings/prompt_workshop.dart`](../../apps/dejavu/lib/features/settings/prompt_workshop.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`apps/dejavu/test/settings_test.dart` |
| 开发者调试工作台「VFS / SQL / Shell 交互沙盒」与 `AiRunTrace`（SQL 行数 / sh exitCode+溢写 / forum_sync 同步数徽标） | [`apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart`](../../apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart)、[`apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart`](../../apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart) | `apps/dejavu/test/debug_workbench_test.dart` |
| 离线与真实 LLM 回归评测框架（脱敏合成 4D4Y 语料库、16 题 4 类难度集、VFS+SQL+sh 准确率/引用率/Token/轮次回归） | [`packages/ai_core/lib/src/vfs/vfs_benchmark.dart`](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart)、[`tool/bench_vfs_agent.dart`](../../tool/bench_vfs_agent.dart) | `packages/ai_core/test/vfs_benchmark_test.dart` |

---

## 1. 设计原则与五工具正交边界

基于业界 2025–2026 实证（Vercel × Braintrust `bash-agent-evals`、Arize `PostgresFS vs SQL Skill`、AgentVFS `VFS-Bench 1.0`、Knock `just-bash`、Cursor Dynamic Context Discovery）与 Dejavu 自身 16 题真实 LLM 对照评测（`gpt-6.1-terra`：VFS+SQL+sh `16/16 = 100%` 全通 vs 旧 17 工具 `13/16 = 81.3%`，工具调用 `-48.8%`，Token `-14.9%`），Dejavu 全站生产 AI 工作流采用 **Hybrid SQL + 纯 Dart VFS/Shell + 显式远端工具** 五工具正交架构（不再保留旧 `DejavuAgentToolset`）：

| 工具 | 领域与网络边界 | 核心职责 |
|---|---|---|
| `sql(query, save_to?)` | **纯本地 · 零网络** | 面向 10 个只读语义视图（`v_*`）+ `post_cache_fts` 执行结构化筛选、时间窗、分组统计、跨表关联与全文召回；支持将完整 TSV 物化至 `/tmp/*.tsv` 供 `sh` 二次分析 |
| `sh(command)` | **纯本地 · 零网络** | 纯 Dart 虚拟 Shell，操作只读投影目录与会话可写 `/tmp/`，支持管道组合、正文精读、正则检索、对比去重与中间笔记暂存 |
| `forum_sync(action, ...)` | **4D4Y 站内远端 I/O** | 唯一触碰 4D4Y 站点的远端通道，支持 `fetch_thread`（支持批量 `thread_ids`、`mode: peek|page|tail|delta`）、`search_remote`（3 次/会话冷却）、`fetch_author`、`board_delta`；遵循礼貌并发限流与 `canSkip: true`，离线时可从工具集直接摘除 |
| `web_search(query)` | **站外实时联网** | 复用既有 Tier 1 原生 / Tier 2 端侧免 Key 瀑布流 |
| `fetch_url(url)` | **站外链接直读** | 复用既有 SSRF 防护与本地正文提取 |

---

## 2. 虚拟文件系统目录契约（`ForumVfs`）

```text
/
├── VFS.md                           # 动态生成的目录地图、10 个 SQL 视图、命令清单与引用协议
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
│       ├── posts.md                 # PostCompressor 无损渲染的已缓存全部楼层（[#n pid=...]）
│       ├── pages/p01.md ...         # 按页切分正文（每页默认 50 楼切片或按缓存页分组）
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
- 读取 `/threads/<tid>/{meta,op,posts}.md` 或 `/threads/<tid>/pages/p*.md` 时，VFS 拦截层自动调用 `AiCitationCollector.registerThread`，并在文本头注入 `<!-- cite: [T#] tid=<tid> -->`；单帖模式下同步维护 `seq -> postId`。
- 读取 `/members/<uid>/posts.tsv` 时自动调用 `AiCitationCollector.registerMemberPost` 分配稳定 `[P#]`。
- `sql` 查询结果包含 `tid`（或 `thread_id`）列时，自动复用/分配 `[T#]` 映射表并在响应附注中显式列出，杜绝芯片悬空或幻觉编号。

---

## 3. 只读 SQL 语义层与四重安全锁（`AgentSqlExecutor`）

### 暴露的 10 张只读语义视图（动态绑定当前 `site_id`）
1. `v_threads`：`tid, board_id, board_name, title, type_label, author_id, author_name, created_at, created_ms, reply_count, view_count, last_post_at, last_post_ms, is_sticky, is_digest, has_image, has_attachment, cached_posts, is_favorite, is_read, last_read_replies, unread_reply_delta`
2. `v_posts`：`post_id, tid, floor, sort_key, author_id, author_name, posted_at, posted_ms, is_op, plain_text, edit_note, client_tag`（自动过滤 `is_deleted = 0`，不暴露 `raw_html` 与 `content_json`）
3. `v_posts_fts`：与 `post_cache_fts` 对齐的 FTS5 `trigram` 检索支持（通过安全改写或绑定当前 `site_id` 的 JOIN 视图 `v_posts`）
4. `v_thread_snapshots`：`tid, ts, ts_ms, reply_count, view_count`
5. `v_favorites`：`tid, board_id, board_name, title, reply_count, last_post_at, last_poster, synced_at`
6. `v_notes`：`post_id, tid, floor, board_id, board_name, thread_title, author_id, author_name, is_op, explicit_bookmark, note_text, plain_text, saved_at, saved_ms`
7. `v_highlights`：`id, tid, post_id, color, exact_text, prefix, suffix, note_text, created_at, created_ms`
8. `v_reading_log`：`date_key, tid, title, board_id, first_opened_at, last_opened_at, last_seen_replies, current_replies, reply_delta`
9. `v_summaries`：`tid, title, mode, covered_posts, summary_md, created_at, created_ms`
10. `v_artifacts`：`id, kind, title, brief, pinned, board_scope, updated_at, updated_ms, body_excerpt`

### 四重安全与性能护栏
1. **引擎级只读与并发互斥**：通过单库异步互斥锁串行化 TEMP 视图建立与 `PRAGMA query_only = ON` 执行（`finally` 复位），避免多任务并发（编排器上限 3 槽位）时 `PRAGMA query_only` 与 `TEMP VIEW` 竞态，物理禁止任何写操作。
2. **严格语法与标识白名单**：
   - 仅允许单条 `SELECT` 或 `WITH ... SELECT`；拒绝多语句分号、`PRAGMA`、`ATTACH`、`DETACH`、`VACUUM`、`INSERT`/`UPDATE`/`DELETE`/`DROP`/`ALTER`/`CREATE`/`REPLACE`、`sqlite_master`/`sqlite_schema`/`sqlite_temp_master`；
   - 仅放行 10 个 `v_*` 视图名、`post_cache_fts` 及当前查询内定义的 CTE 别名；默认彻底隔离 `compose_draft`、`llm_usage_log`、`ai_prompt_override` 及其他站点的行。
3. **行数与单元格体积硬上限**：单次查询上限 `500` 行；单个文本列上限 `600` 字符（避免 `plain_text`/`summary_md` 单次撑爆内存）；LLM 上下文默认内联展示前 `40` 行（≤ 8 KiB），超出自动溢写 `/tmp/sql_<n>.tsv`。
4. **取消与超时守卫**：执行前后检查 `LlmCancelToken`；所有结果字段经 `DiagnosticText.redact` 脱敏。

---

## 4. 纯 Dart 虚拟 Shell（`VirtualShell`）

- **语法子集**：单/双引号、反斜杠转义、管道 `|`、条件链 `&&` / `||` / `;`、输出重定向 `>` / `>>`（仅限 `/tmp/`）、变量赋值与 `$VAR` / `${VAR}`、简单通配符 `*` / `?`。
- **内置命令（17 个）**：`ls`、`find`、`tree`、`cat`、`head`、`tail`、`sed`（`-n 'a,bp'` 与 `s/pat/rep/g`）、`grep` / `rg`（`-i`/`-n`/`-c`/`-l`/`-r`/`-v`/`-E`/`-A`/`-B`/`-C`/`-m`）、`cut`（`-d`/`-f`）、`sort`（`-r`/`-n`/`-k`/`-u`/`-t`）、`uniq`（`-c`/`-d`/`-u`）、`wc`（`-l`/`-w`/`-c`）、`tr`、`comm`、`diff`、`echo`、`printf`、`tee`、`pwd`、`cd`、`rm`（仅 `/tmp/`）、`mkdir`（仅 `/tmp/`）。
- **硬策略与防溢写**：
  - 禁止 `grep -r /` 或 `find /` 全根扫库，返回可操作引导提示（指向 `sql` 或具体子目录）；
  - 写入操作仅允许 `/tmp/...`，写其他路径一律返回 `EROFS`；
  - 单次命令最大管道段数 `12`、单次总命令数 `32`、单次直接返回上限 `12,000` 字符；超长输出自动溢写 `/tmp/cmd_out_<n>.txt` 并返回头尾预览与检索提示（Cursor Dynamic Context Discovery 模式）。

---

## 5. 全站生产切流、提示词工坊与开发者调试工具集成

- **全站生产服务统一接线**：
  - `ForumResearchAgent`（今日追平 Hybrid VFS Editor Agent、过去日终回顾 Hybrid VFS Recap Agent、日报追问、AI 搜索 `askForumGlobal` 纯本地/含全站双模式、人物画像与人物画像追问）：全部通过 `DejavuVfsToolset` 挂载焦点 `/current/`（今日追平与昨日回顾挂载 `/current/candidates.tsv`、今日已报台账与全量 `[T#]`/`[R#]`/`[M#]` 别名并由确定性外壳完成窗口/降噪/严格校验，追平 `maxTurns: 5`、回顾 `maxTurns: 4`；成员画像挂载 `/current/member/`；全局搜索 `maxTurns: 8`），并将动态生成的紧凑 `/VFS.md` 地图注入系统提示词；AI 搜索默认 `remoteForumEnabled: false` 物理屏蔽 `forum_sync`，勾选「含 4D4Y 全站搜索」时开放 `forum_sync`；
  - `ThreadQaService`（追问本帖）：挂载 `/current/thread/` 映射当前帖，同步维护 `onFloorSequencesUpdated`（`[n] -> postId`），默认 `maxTurns: 6`；
  - `ThreadSummaryService`（单帖总结启用工具路径）：挂载 `/current/thread/` 并默认关闭 `remoteForumEnabled`（仅用本地 `sql`/`sh` + 可选联网 `web_search`/`fetch_url`）；
  - `DailyRecapService`：经 `DejavuVfsToolset` 提供 `sql`/`sh`/`forum_sync`（+ 可选联网）。
- **提示词工坊（`PromptRegistry`）**：移除旧 15 项遗留工具 Schema、`agentEditionToolGuide` 与废弃专题/雷达模板，收敛为 29 项（关闭交易扩展 28 项）：
  - 工具 Schema：`toolSql`、`toolSh`、`toolForumSync`、`toolWebSearch`、`toolFetchUrl`（5 个正交工具）；
  - 「全量系统提示词总览」直接展示生产态 5 工具拼装与 Schema Token 估算。
- **开发者调试工作台（`DebugAiLabTab` & `DebugAiRunInspector`）**：
  - `DebugVfsSandboxCard` 支持零 Token 实时预览 `/VFS.md`、在本机 Drift 库上执行只读 `sql` 语义视图与虚拟 `sh` 命令，检验目录投影、安全护栏与自动引用芯片登记；
  - `AiRunTrace` 与 `StepLedger` 仅保留 5 工具语义标题与审计回执（`N 次 SQL 检索` / `N 次 VFS 查阅` / `N 次远端同步` / `N 处外链` / `实时联网检索`），工具结果徽标直接解析 `row_count`、`exit_code`（含溢写标记）、`fetched/total`、`returned` 与 `total_scanned`。

---

## 6. 离线与真实 LLM 回归评测框架

- [`packages/ai_core/lib/src/vfs/vfs_benchmark.dart`](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) 内置脱敏合成 4D4Y 评测语料与 **16 道分 4 类难度回归题**（单帖复杂追问 4 题、跨帖行情/专题对比 5 题、成员跨帖画像与溯源 4 题、多跳开放调研与个人知识库 3 题）。
- [`tool/bench_vfs_agent.dart`](../../tool/bench_vfs_agent.dart) 支持：
  - `--dry-run`：零网络离线校验语料库、16 题基准探针与 5 工具 Schema + `/VFS.md` 固定开销；
  - `--base-url` / `--model` / `--api-key`（或环境变量 `DEJAVU_BENCH_*`）：连接任意 OpenAI 兼容模型跑真实 LLM 回归评测，输出 Markdown 与 JSON 详细报告。

## 7. 版块可见性与范围感知投影（方案 C）

- [AgentForumContext](../../packages/ai_core/lib/src/agent_tools.dart) 新增可选 `visibleBoardIds`，[ForumVfsFocus](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) 新增可选 `scopedBoardIds`，App 层 [ForumAgentContext](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) 与 `ForumResearchAgent.askForumGlobal` 透传当前可见订阅版块或统一搜索选定版块。
- `ForumVfs.visibleBoards` 按 `scopedBoardIds ?? visibleBoardIds`（含其子版）统一过滤 `/VFS.md` 顶部 `Boards` 清单、`/boards/index.tsv`、`/boards/` 目录列表与 [DejavuVfsToolset](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart) 工具说明变量 `board_list`，并在 `/current/context.md` 与系统提示词中注入 `Scoped boards: ...` 范围指引，避免已隐藏或非当前版块帖子渗入 AI 检索回答。
