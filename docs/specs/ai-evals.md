# AI 工作流评测 v1

## 入口与边界

- [确定性验收](../../tool/check.sh) 自动收集 [跨层隔离](../../apps/dejavu/test/eval_regression_test.dart)、[驱动自检](../../apps/dejavu/test/eval_driver_test.dart)、[执行器](../../packages/forum_store/test/agent_sql_executor_test.dart) 和 [工具回执](../../packages/ai_core/test/forum_vfs_and_toolset_test.dart)。不编译评测程序，不需要 Python、密钥、论坛登录或模型服务。沿用四包 80% 覆盖率门禁。
- [模拟组合根](../../apps/dejavu/tool/simulated_forum/simulated_forum.dart) 以 UTC 投影后再事务注入 [PersonaSeed](../../apps/dejavu/tool/simulated_forum/fixtures.dart)。reads 按时间升序给 tid、date、floor、activeSeconds 和可选 atMs，favorites 为 tid 列表，notes 用 tid 与 floor 指向原楼，可带 highlights 字面子串。snapshots 传 atMs 和 replies，dailies 传 date 与 LivingArtifactPayload，memory 传 ReaderMemoryProfile。profiles 按 UID 索引，既写本地资料又供模拟远端读取。推进时钟不会自动刷新缓存。
- [编译](../../tool/build_eval_driver.sh) 用 dart build cli 打包 AOT 程序和 SQLite，按 SDK、依赖、源码失效。[驱动](../../tool/eval_driver.dart) 从仓库根目录运行，一次 stdin JSON 一个隔离库。默认 SHA-256 审核快照，synthetic 或 imageFixtures 使用纯合成语料。任意外部快照、回归路径和 private 均需显式传仓库外 --log-dir。协议或路径错误退出 2。API Key 只读环境变量。自定义端点需与环境 DEJAVU_EVAL_ENDPOINT 相同。只记录允许的请求参数，输出逐字符串经 DiagnosticText.redact。
- [工作流](../../tool/eval_workflows.dart) 用真实服务与 Drift store。steps 每步一个操作，run 接收工作流名或覆盖参数。支持 sql、sh、forum_sync、view_image、advanceMinutes、offline、failNext。模型评测禁站外搜索，论坛只用模拟适配器，视觉只读四张白名单合成图。verify 只接受 SQL/只读 Shell。[检查器](../../tool/eval_checks.dart) 按步骤保存结果、生产追踪、LLM 事件、参数、去掉装载阶段的远端请求、引用与原楼。单帖用生产序号映射，画像和图片用登记来源，线程级引用保留同一时刻整帖以查验归因。结构检查不能证明语义忠实。
- [Inspect 入口](../../evals/dejavu_eval/tasks.py) 按 tier、suite、feature、ids 选题。每次独立 Trial，同题同 epoch 为配对单位。程序判分与 [盲审](../../evals/AGENT_JUDGE_PROTOCOL.md) 分开，待审不能计入通过。两分都通过才算一次成功。pass@k 统计 k 次至少一次成功的题，pass^k 统计全部成功的题。引用忠实率按步骤内去重后的引用计，分母不含 context。分母为零时不报告百分比。
- [使用说明](../../evals/README.md) 与 [判决导入](../../evals/dejavu_eval/import_verdicts.py)。私有数据仅在明确授权的本机实验中用于指定模型，CI 与普通回放无此授权。公开题的脱敏片段不能证明原文语义，真实数据不进仓库。

## 首次回归记录

基线 383ace7，先增加三项公开用例和测试，执行各包单测。修复前 visible 与 scoped 都在 9 张关联视图及两个索引各读到 1 条隐藏记录（LIMIT 1），无限制对照通过。main.post_cache_fts 错误通过静态策略。全部失败时仍称可直接阅读。缺资料成员的 63 条缓存发言未用于昵称，得到空 username。修复后以下三组共 17 项通过。

```sh
(cd packages/forum_store && dart test test/agent_sql_executor_test.dart)
(cd packages/ai_core && dart test test/forum_vfs_and_toolset_test.dart)
(cd apps/dejavu && flutter test --no-pub test/eval_regression_test.dart)
```

## 分数与私有实验

- [程序评分与 API 评分](../../evals/dejavu_eval/scorers.py) 共享 [题目加载器](../../evals/dejavu_eval/tasks.py) 与 [评审材料](../../evals/dejavu_eval/packets.py)。API 模式须显式指定与被测模型不同的 `--judge-model`（自动剥离供应商前缀比对并拦截同模型自评，仅在显式 `--allow-self-judge` 下放行）。成对比较在同题同 epoch 生成两个独立匿名顺序。两票都通过才计为通过，双向均严格胜出才计为一胜。分歧和同分单独报告。
- [同刻核查](../../evals/dejavu_eval/verify.py) 先核对原始评审包摘要，再读取步骤 UTC。超出采集末端的时钟先装载最后投影，再前进到记录时点。核查不复用被测会话的 /tmp，不发起论坛请求或模型请求。单帖缓存、盲审材料中的调用记录与完整可见快照是不同的证据。
- [挖掘](../../evals/dejavu_eval/mine_cases.py) 利用楼主追补词、反对词比例、调侃词、同类交易报价、残缺页、多图、跨版成员与相邻三小时窗口生成候选，报价差为未核实提示，不能当作成交价。候选默认未选中。公开、私有题目不得混用 tid 或 uid。
- [校准](../../evals/dejavu_eval/calibrate.py) 只合并相同 ID 和 epoch 的评审。human 字段留给人工，draft_review 是盲审标注草案。[本地交互校准台](../../evals/dejavu_eval/calibrate_ui.py) 仅绑定回环地址（`127.0.0.1`），在人工提交 `human` 前服务端强制隐藏盲审结果防锚定，提交后原子回写 `anchors.yaml` 并实时展示一致率、混淆矩阵与 Cohen's κ（首轮 15 题私有锚点实测一致率 93.3%、κ = 0.865；据此将 [recap.yaml](../../evals/rubrics/recap.yaml) 升至 v2 补齐手账标题与行文自然度准则）。[统计](../../evals/dejavu_eval/report.py) 按领域输出分母和通过数，未完成盲审的日志不生成基线表。回归运行始终新建日志目录。
- 新增 [FTS 隔离回归](../../packages/forum_store/test/agent_sql_executor_test.dart) 检查裸 MATCH、作用域交错、异常后物理索引恢复以及 `v_artifacts` 对单版与多版 JSON 数组 `board_scope` 的精确作用域过滤（仅当全部版块均在允许集合内时放行，`'all'`、混含隐藏版与非法/空数组一律拦截）。语义行视图 v_posts_fts 返回当前范围的 rowid、tid、post_id、plain_text 与 author_name，全文 MATCH 使用临时 post_cache_fts。

## 调试台回流

[Run 时间线](../../apps/dejavu/lib/features/debug/debug_ai_run_inspector.dart) 和[导出弹窗](../../apps/dejavu/lib/features/debug/debug_regression_sheet.dart) 调用 [RegressionExporter](../../apps/dejavu/lib/core/debug/regression_export.dart)。只接受已结束的运行。根据运行标题、tid、pid、路径、批量参数、引用表和 TSV 识别相关主题，允许手动补一个帖号。整帖读取保留该帖缓存的楼层序列，独立 pid 只保留该楼。截止点为 startedAt 加 durationMs。缺时间、删除、未来楼层和晚于截止点的编辑均不入包。使用实际缓存页，缺少页表时按 50 楼推算并在 inferredPageCount 记录推算的楼层数。缺少全部证据时提示补充帖号，不落空包。调试记录限长、过期缓存与编辑可能让原始现场无法完整复原。

[共用编码](../../apps/dejavu/lib/core/debug/forum_snapshot/capture.dart) 与 [解码](../../apps/dejavu/lib/core/debug/forum_snapshot/snapshot.dart) 保持原工具导入路径。导出使用当前 4d4y 站点的只读事务。收集相关帖子的游标、停留、足迹、收藏、笔记、划线及近一天统计。生成 forum.snapshot.json.gz、persona.json、trace.json、case.yaml（JSON 兼容 YAML，内含批注与工作流骨架）和 probe.json（无模型校验）。不明工作流回退为 SQL 结构用例，不伪造输出。匿名模式隐去原文、昵称、媒体、自由文本和提示详情，重编用户、主题及楼层 ID；保留结构、时间与开发者批注。两种模式都清理凭证，只可私有保存。

Linux 默认使用 ~/.local/share/dejavu-labs/evals/regressions/，移动端在应用支持目录下创建 evals/regressions/。用独立临时目录写完后重命名。应用不执行实验、不外传。[双模式与小屏回归](../../apps/dejavu/test/regression_export_test.dart) 验证快照解码、驱动回放、读者状态、无关主题排除、单楼提取与匿名开关。
