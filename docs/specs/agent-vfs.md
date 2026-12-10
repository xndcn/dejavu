# Agent VFS、只读 SQL 语义层与虚拟 Shell（`agent-vfs`）

> 状态：Phase 1 已实现并附离线对照评测框架（不动现有 17 工具默认生产路径，通过开发者工作台与离线 Benchmark 验证后决策切流）
> 核对日期：2026-12-10
> 上游设计：[`docs/specs/ai.md`](ai.md)、[`docs/specs/storage.md`](storage.md)、[`docs/specs/ai-studio.md`](ai-studio.md)

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 纯 Dart 虚拟文件系统抽象与会话内存 `/tmp` 叠加层（`VfsBackend`、`VfsOverlay`、`VfsEntry`、`VfsSearchHit`） | [`packages/ai_core/lib/src/vfs/vfs_backend.dart`](../../packages/ai_core/lib/src/vfs/vfs_backend.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 纯 Dart 虚拟 Shell 解释器（Lexer → AST → 管道/逻辑链/重定向/变量 + 16 个高频只读与文本命令 + 配额/超长溢写 `/tmp/`） | [`packages/ai_core/lib/src/vfs/virtual_shell.dart`](../../packages/ai_core/lib/src/vfs/virtual_shell.dart) | `packages/ai_core/test/virtual_shell_test.dart` |
| 论坛虚拟文件系统投影（`/VFS.md`、`/current/`、`/boards/`、`/threads/<tid>/`、`/me/`、`/members/<uid>/`、`/memory/`、`/tmp/` 与自动引用挂钩） | [`packages/ai_core/lib/src/vfs/forum_vfs.dart`](../../packages/ai_core/lib/src/vfs/forum_vfs.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart` |
| 5 工具正交工具集（`sql`、`sh`、`forum_sync`、`web_search`、`fetch_url`）与 `StepLedger` 语义翻译 | [`packages/ai_core/lib/src/vfs/vfs_toolset.dart`](../../packages/ai_core/lib/src/vfs/vfs_toolset.dart)、[`packages/ai_core/lib/src/genkit_agent.dart`](../../packages/ai_core/lib/src/genkit_agent.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart` |
| 只读 SQL 语义层（10 张 `v_*` 语义视图 + `PRAGMA query_only` + 白名单语法校验 + 500 行/单格裁剪上限） | [`packages/forum_store/lib/src/agent_sql_executor.dart`](../../packages/forum_store/lib/src/agent_sql_executor.dart) | `packages/forum_store/test/agent_sql_executor_test.dart` |
| `AgentForumContext` 只读 SQL 与 `/me/` 个人资产查询契约及 App 层接线 | [`packages/ai_core/lib/src/agent_tools.dart`](../../packages/ai_core/lib/src/agent_tools.dart)、[`apps/dejavu/lib/features/ai_studio/forum_agent_context.dart`](../../apps/dejavu/lib/features/ai_studio/forum_agent_context.dart) | `packages/forum_store/test/agent_sql_executor_test.dart`、`apps/dejavu/test/debug_workbench_test.dart` |
| 提示词工坊 VFS/SQL/Shell 指南与工具 Schema 覆盖（含全量拼装预览支持） | [`packages/ai_core/lib/src/prompt_registry.dart`](../../packages/ai_core/lib/src/prompt_registry.dart)、[`packages/ai_core/lib/src/web_search_policy.dart`](../../packages/ai_core/lib/src/web_search_policy.dart)、[`apps/dejavu/lib/features/settings/prompt_workshop.dart`](../../apps/dejavu/lib/features/settings/prompt_workshop.dart) | `packages/ai_core/test/forum_vfs_and_toolset_test.dart`、`apps/dejavu/test/settings_test.dart` |
| 开发者调试工作台「VFS / SQL / Shell 交互沙盒」与 `AiRunTrace` 展示 | [`apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart`](../../apps/dejavu/lib/features/debug/debug_vfs_sandbox_card.dart)、[`apps/dejavu/lib/features/debug/debug_ai_lab_tab.dart`](../../apps/dejavu/lib/features/debug/debug_ai_lab_tab.dart) | `apps/dejavu/test/debug_workbench_test.dart` |
| 离线 A/B 对照评测框架（脱敏合成 4D4Y 语料库、16 题 4 类难度集、Arm 0 现行 17 工具 vs Arm 1 VFS+SQL+sh） | [`packages/ai_core/lib/src/vfs/vfs_benchmark.dart`](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart)、[`tool/bench_vfs_agent.dart`](../../tool/bench_vfs_agent.dart) | `packages/ai_core/test/vfs_benchmark_test.dart` |

---

## 1. 设计原则与五工具正交边界

基于业界 2025–2026 实证（Vercel × Braintrust `bash-agent-evals`、Arize `PostgresFS vs SQL Skill`、AgentVFS `VFS-Bench 1.0`、Knock `just-bash`、Cursor Dynamic Context Discovery），Dejavu Phase 1 采用 **Hybrid SQL + 纯 Dart VFS/Shell + 显式远端工具** 五工具正交架构：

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
│   ├── dailies/
│   │   ├── index.tsv
│   │   └── <YYYY-MM-DD>.md
│   ├── dossiers/
│   │   ├── index.tsv
│   │   └── <id>.md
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
1. **引擎级只读**：通过 SQLite `PRAGMA query_only = ON`（执行后在 `finally` 恢复）与只读查询执行，物理禁止任何写操作。
2. **严格语法与标识白名单**：
   - 仅允许单条 `SELECT` 或 `WITH ... SELECT`；拒绝多语句分号、`PRAGMA`、`ATTACH`、`DETACH`、`VACUUM`、`INSERT`/`UPDATE`/`DELETE`/`DROP`/`ALTER`/`CREATE`/`REPLACE`、`sqlite_master`/`sqlite_schema`/`sqlite_temp_master`；
   - 仅放行 10 个 `v_*` 视图名、`post_cache_fts` 及当前查询内定义的 CTE 别名；默认彻底隔离 `compose_draft`、`llm_usage_log`、`ai_prompt_override` 及其他站点的行。
3. **行数与单元格体积硬上限**：单次查询上限 `500` 行；单个文本列上限 `600` 字符（避免 `plain_text`/`summary_md` 单次撑爆内存）；LLM 上下文默认内联展示前 `40` 行（≤ 8 KiB），超出自动溢写 `/tmp/sql_<n>.tsv`。
4. **取消与超时守卫**：执行前后检查 `LlmCancelToken`；所有结果字段经 `DiagnosticText.redact` 脱敏。

---

## 4. 纯 Dart 虚拟 Shell（`VirtualShell`）

- **语法子集**：单/双引号、反斜杠转义、管道 `|`、条件链 `&&` / `||` / `;`、输出重定向 `>` / `>>`（仅限 `/tmp/`）、变量赋值与 `$VAR` / `${VAR}`、简单通配符 `*` / `?`。
- **内置命令（17 个）**：`ls`、`find`、`tree`、`cat`、`head`、`tail`、`sed`（`-n 'a,bp'` 与 `s/pat/rep/g`）、`grep` / `rg`（`-i`/`-n`/`-c`/`-l`/`-r`/`-v`/`-E`/`-C`/`-m`）、`cut`（`-d`/`-f`）、`sort`（`-r`/`-n`/`-k`/`-u`/`-t`）、`uniq`（`-c`/`-d`/`-u`）、`wc`（`-l`/`-w`/`-c`）、`tr`、`comm`、`diff`、`echo`、`printf`、`tee`、`pwd`、`cd`、`rm`（仅 `/tmp/`）、`mkdir`（仅 `/tmp/`）。
- **硬策略与防溢写**：
  - 禁止 `grep -r /` 或 `find /` 全根扫库，返回可操作引导提示（指向 `sql` 或具体子目录）；
  - 写入操作仅允许 `/tmp/...`，写其他路径一律返回 `EROFS`；
  - 单次命令最大管道段数 `12`、单次总命令数 `32`、单次直接返回上限 `12,000` 字符；超长输出自动溢写 `/tmp/cmd_out_<n>.txt` 并返回头尾预览与检索提示（Cursor Dynamic Context Discovery 模式）。

---

## 5. 提示词工坊与开发者调试工具集成

- **提示词工坊（`PromptRegistry`）**：新增 4 项注册项：
  - 内部控制语：`agentVfsToolGuide`（VFS / SQL / Shell 工作流规范与策略指南，支持按场景全量拼装预览）；
  - 工具 Schema：`toolSql`、`toolSh`、`toolForumSync`（与 `toolWebSearch` / `toolFetchUrl` 共同构成完整 5 工具 Schema 编辑与校验面）。
- **开发者调试工作台（`DebugAiLabTab`）**：新增「VFS / SQL / Shell 交互沙盒」卡片，支持零 Token 直接预览 `/VFS.md`、在当前本机 Drift 库上实时执行只读 `sql` 查询与虚拟 `sh` 命令，检验目录投影、自动引用挂钩与输出截断/溢写行为；`AiRunTrace` 与 `StepLedger` 为 `sql`、`sh`、`forum_sync` 提供出版级中文步骤标题与详情注释。

---

## 6. 离线 A/B 对照评测框架

- [`packages/ai_core/lib/src/vfs/vfs_benchmark.dart`](../../packages/ai_core/lib/src/vfs/vfs_benchmark.dart) 内置脱敏合成 4D4Y 评测语料生成器（多版块、交易行情、长帖争议、成员跨版发言、收藏/划线/批注、历史日报/摘要、模拟远端拉取）与 **16 道分 4 类难度评测题**（单帖复杂追问 4 题、跨帖行情/专题对比 5 题、成员跨帖画像与溯源 4 题、多跳开放调研与个人知识库 3 题）。
- [`tool/bench_vfs_agent.dart`](../../tool/bench_vfs_agent.dart) 支持：
  - `--dry-run`：零网络离线校验语料库、16 题基准探针、Arm 0（17 工具）vs Arm 1（5 工具 VFS+SQL+sh）Schema Token 税对比与脚本化确定性基准评测；
  - `--base-url` / `--model` / `--api-key`（或环境变量 `DEJAVU_BENCH_*`）：连接任意 OpenAI 兼容模型跑真实 LLM A/B 对比，输出 Markdown 对比表与 JSON 详细轨迹报告（准确率、引用合规率、总 Token、工具轮次、报错率、墙钟耗时）。
