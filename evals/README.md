# Dejavu AI 评测

在仓库根目录运行。CI 只执行 `./tool/check.sh`，无需 Python 或密钥。日常测试先看程序检查及 trace，再看盲审证据。公开集共 62 题、13 个工作流，包含脱敏快照的结构题与纯合成语义题，其中八题覆盖[自主读图](../docs/specs/ai-evals.md#自主读图回归)，五题覆盖[书写坞纠错与拟标题](../docs/specs/ai-evals.md#书写坞纠错与拟标题)。真实快照、私有题、标注及所有实验日志仅保存在仓库外。

## 安装与验收

```bash
export PATH="$HOME/toolchains/flutter/bin:$PATH"
export LAB="$HOME/.local/share/dejavu-labs/evals" TZ=Asia/Shanghai
umask 077
mkdir -p "$LAB"/{suites/private,calibration,runs,regressions}
chmod 700 "$LAB"
# 仅首次安装，在仓库外创建环境，仓库内留忽略的快捷链接
/usr/bin/python3.11 -m venv --without-pip "$LAB/.venv"
python3 -m pip --python "$LAB/.venv/bin/python" install pip inspect-ai pyyaml jsonschema openai
ln -s "$LAB/.venv" evals/.venv
export PYTHONPATH="$PWD/evals"
source evals/.venv/bin/activate
./tool/build_eval_driver.sh
python -m unittest discover -s evals/tests
python -m dejavu_eval.tasks --ids sec_02_tables,sec_03_root,sec_04_image,sec_06_time,rob_02_fail
```

Python 3.11 的 ensurepip 可用时也可直接用 venv 创建外部环境。不要升级系统 Python 或改动 jieba 环境。依赖见 [pyproject](pyproject.toml)。AOT 产物在 tool/.eval_cache/bundle/，可执行文件依赖同一 bundle 下的 lib。CI 自检由 apps/dejavu/test/eval_driver_test.dart 自动收集。视觉样本可在装有 ImageMagick 和 Noto Sans CJK SC 的 Linux 上运行 `bash evals/fixtures/generate.sh` 重建。

## 执行与审阅

修改 AI 功能时必须[同步评测](../docs/specs/ai-evals.md#ai-功能变更要求)。如只复测书写坞，在下面的公开集命令中加上 `--feature proofread,suggestTitles` 即可运行三道纠错题和两道拟标题题。

```bash
# 不开 set -x，不传命令行密钥
export OPENAI_API_KEY="$(tr -d '\r\n' < "$HOME/.local/share/io.dejavu.reader/llmApiKey.secret")"
run="$LAB/runs/$(date +%Y%m%d-%H%M%S)"
python -m dejavu_eval.tasks --tier public --log-dir "$run" --concurrency 4
python -m dejavu_eval.tasks --tier private --epochs 2 --concurrency 4
python -m dejavu_eval.tasks --feature summary,qa --judge-mode api --judge-model anthropic/claude-sonnet-4-5
unset OPENAI_API_KEY
# 将独立评审的 verdict.json 放回相应包后再运行
python -m dejavu_eval.import_verdicts "$run" --author independent-review-panel
python -m dejavu_eval.report "$run"/*.eval
inspect view --host 127.0.0.1 --log-dir "$run"
```

- CLI 调用 Inspect 官方 eval。mockllm/model 仅占用 Inspect 的模型参数位，solver 不调用它。被测模型由 Dart 生产 Provider 调用，默认 gpt-6.1-terra，通用输出上限 3200。微摘要、划词与追问刷新遵循生产专用额度。程序和独立评审均通过才记为成功。API 模式须显式指定异构 `--judge-model`（同模型自评默认拦截，确需调试可加 `--allow-self-judge`），由 Inspect 原生 judge 读取同一 rubric 与 schema。
- `--suite` 接收 YAML 或目录，`--feature` 和 `--ids` 可传逗号列表。双臂比较只在 agent 模式使用 `--compare-models A,B` 或 `--compare-prompts a.yaml,b.yaml`，提示文件将提示键映射到完整的可编辑指令，替换对应的默认指令，保留协议约束。用空映射 `{}` 保留默认值。不要把派发目录以外的映射、代码、日志或开发上下文交给审稿人。每个顺序单独新建无历史子 Agent，按[协议](AGENT_JUDGE_PROTOCOL.md)给分。审稿时间相同的核证命令为 `python -m dejavu_eval.verify "$packet" 1 --sql "SELECT ..."` 或 `--sh "cat /threads/.../posts.md"`。编号从 1 起。核证装载同一时刻可用的完整投影，不代表被测 Agent 已读过那些楼层。
- 题目由 [公开 YAML](suites/public/) 示范。可指定 seed、atUtc、persona、profiles、imageFixtures、latencyMs、budget、promptOverride 和 steps。直接调用可用 `echo '{"synthetic":true,"steps":[{"sql":{"query":"SELECT COUNT(*) FROM v_posts"}}]}' | tool/.eval_cache/bundle/bin/eval_driver`。外部 snapshotPath 用绝对路径，另传 `--log-dir "$LAB/runs"`。路径拒绝退出 2。自定义 baseUrl 须另设同值 DEJAVU_EVAL_ENDPOINT，切勿向不受信的端点发送凭证。
- 私有快照只有在明确授权的实验中可交给指定模型。检查器不会自动把原文变成可公开数据。禁止提交原始语料、题目、昵称、调试包、日志、密钥、Cookie 或虚拟环境。禁止把 inspect view 暴露到公网。不要启用 traceback-locals。
- 候选题用 `python -m dejavu_eval.mine_cases "$HOME/.local/share/dejavu-labs/4d4y-20261211-13/forum.snapshot.json.gz"` 生成，输出拒绝覆盖。人工核读后再选入私有题库。对照标注用 `python -m dejavu_eval.calibrate "$LAB/calibration/anchors.yaml"`，只统计 human 与 judge 都为布尔值的样本，缺少人工标注或类别恒定时不声称已测得 κ。

## 结果判读

`python -m dejavu_eval.calibrate "$LAB/calibration/anchors.yaml" --log "$run_file" --output "$LAB/calibration/review-drafts.yaml"` 只补入 judge、draft_review 和来源，不改 human。建议先独立完成原模板的人工评审再合并，避免预览评语造成锚定。也可直接启动本地防锚定交互标注台：

```bash
python -m dejavu_eval.calibrate_ui "$LAB/calibration/anchors.yaml" --log "$run_file"
```

仅允许绑定回环地址（默认 `127.0.0.1:8765`），未提交人工判定前服务端自动屏蔽盲审评语与分值，支持引用芯片跳转原楼、快捷键（`P`/`F`/`U`/`J`/`K`/`N`）、每次点击原子写回 `anchors.yaml`，并在总览页实时计算一致率、2×2 混淆矩阵与 Cohen's κ。比例一致率为两者相同的比例。Cohen κ 使用各自阳性率与阴性率计算随机一致概率。

对比实验在导入双向判决后输出 comparison.json，arms 给出原始日志映射。评分差在两个方向均同号才记胜负，两次均无差记平，其他记为 order_sensitive。最终报告只采集完整 epoch。每个 trial 的 code_grader 与 blind_judge 都通过才记为成功。pass@k 与 pass^k 分别是至少一次成功与每次成功的题目比例。引用按同一步内的唯一引用去重，context 只供核对不进入分母。出现多次评审时保留历史，不要在不同版本之间混用评审包。

## 从调试工作台回流

在运行时间线打开「导出评测用例」，写一句期望行为。默认匿名模式只用于结构回归。保留正文的用例可用于私有语义回归。批注会保留，勿填入敏感内容。历史 Trace 可能截断，帖号缺失时可手动补充。无可见缓存楼层时不会造出空白快照。

```sh
# case_dir 指向客户端显示的一个用例目录
exe="$(./tool/build_eval_driver.sh)"
"$exe" --log-dir "$LAB/runs" < "$case_dir/probe.json" > "$LAB/runs/probe-result.json"
# 确认已授权的私有用例与模型后，按上文方式在环境中提供密钥
python -m dejavu_eval.tasks --suite "$case_dir/case.yaml" --tier private --epochs 2
```

case.yaml 的 snapshotPath 定位本机子快照。移动目录后可改成相对该 YAML 的路径。probe.json 是给 Dart 直接使用的绝对路径版本。只有运行记录里能定位的材料会随包导出，无法回溯缓存中已经被替换的历史版本。

## 跨帖专题回归

[配对题](../docs/specs/ai-evals.md#跨帖选择专题)检验新帖与追更、两篇追更能否围绕相同需求合写，同时排除同类不同问题、只有点名和已读证据的误拼。只跑配对题可使用以下命令。

```sh
python -m dejavu_eval.tasks --tier public --ids daily_fusion_05_mixed_choice,daily_fusion_06_unrelated,daily_fusion_07_two_follows,daily_fusion_08_mention_only --model gpt-6.1-terra --judge-mode api --judge-model openai/gpt-5.5
```

## 增量深读回归

在同一热度与楼层水位下，用[两道对照题](../docs/specs/ai-evals.md#增量深读选稿)分别验证旧帖值得展开和允许空头条。程序检查证据楼层与栏目，独立评审检查语义。只使用合成材料。

```sh
python -m dejavu_eval.tasks --tier public --ids daily_lead_01_update,daily_lead_02_repeat --model gpt-6.1-terra --judge-mode api --judge-model openai/gpt-5.5
```

## 日报阅读与反馈

[来源、回顾和显式反馈](../docs/specs/ai-evals.md#日报阅读来源) 的最小真实模型回归集使用 `--ids daily_read_01_sources,recap_read_01_protected,mem_read_01_explicit`，完整相关域用 `--feature daily,recap,memory`。工作流输出上限为 3200。先用 `cd apps/dejavu && flutter test test/eval_driver_test.dart test/eval_regression_test.dart` 离线验证。请勿在题库中存放真实论坛登录态、密钥或个人足迹。

当用户指定由实现者本人审稿时，先打乱候选顺序并遮蔽版本、程序得分和判分字段，逐引用核对并锁定判决后再揭示对应关系。导入时使用 `python -m dejavu_eval.import_verdicts "$run" --author reviewer --self-review`。[导入工具](dejavu_eval/import_verdicts.py)会将这类记录标注为 masked_self_review。它保留了开发上下文，单列报告，不计作无历史独立评审。正常独立评审仍按原协议进行。

## 端侧语义搜索

[公开题](../apps/dejavu/assets/semantic/public.json)为纯合成内容，由[应用基准](../apps/dejavu/benchmark/semantic_search_benchmark_test.dart)读取，不经过本目录的 Python 工具，也不调用远端模型。真实快照、标注与结果只放在仓库外。[找相似的题目](../apps/dejavu/benchmark/related_threads.json)同为虚构内容，由[找相似基准](../apps/dejavu/benchmark/related_threads_benchmark_test.dart)读取。命令、指标和标注局限见[语义搜索评测](../docs/specs/semantic-search.md#评测)。
