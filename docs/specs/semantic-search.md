# 端侧语义搜索

> 状态：生效（2026-12-24）。桌面与安卓模拟器已用真实模型走查。真机上的整理速度、耗电与内存还没有实测，见[尚未验证](#尚未验证)。

用自己的话搜索本机缓存的帖子、笔记和批注，说法不同也能找到。模型、向量和查询都留在本机。

## 实现锚点

| 行为 | 源码 | 验证 |
|---|---|---|
| 收录文本、切段、分句与指纹 | [semantic_text.dart](../../packages/forum_store/lib/src/semantic/semantic_text.dart) | [文本](../../packages/forum_store/test/semantic_text_test.dart) |
| AI 归档的可读正文（精确与相似共用） | [artifact_text.dart](../../packages/forum_store/lib/src/artifact_text.dart) | 语料测试 |
| 五类内容的枚举、读取与还原 | [semantic_corpus.dart](../../packages/forum_store/lib/src/semantic/semantic_corpus.dart)、[共用行映射](../../packages/forum_store/lib/src/local_search_rows.dart) | [语料](../../packages/forum_store/test/semantic_corpus_test.dart) |
| 独立向量库与检索 | [semantic_index_store.dart](../../packages/forum_store/lib/src/semantic/semantic_index_store.dart) | [向量库](../../packages/forum_store/test/semantic_index_store_test.dart) |
| 结果折叠与去重 | [semantic_ranking.dart](../../packages/forum_store/lib/src/semantic/semantic_ranking.dart) | 语料测试 |
| 模型清单、分词、推理 isolate | [model.dart](../../apps/dejavu/lib/core/semantic/model.dart)、[tokenizer.dart](../../apps/dejavu/lib/core/semantic/tokenizer.dart)、[engine.dart](../../apps/dejavu/lib/core/semantic/engine.dart) | [worker](../../apps/dejavu/test/semantic_engine_test.dart)、[分词](../../apps/dejavu/test/semantic_tokenizer_test.dart)、[基准](../../apps/dejavu/benchmark/semantic_search_benchmark_test.dart) |
| 下载、后台整理、暂停、充电限制 | [semantic_service.dart](../../apps/dejavu/lib/core/semantic_service.dart)、[model_store.dart](../../apps/dejavu/lib/core/model_store.dart)、[power_state.dart](../../apps/dejavu/lib/core/power_state.dart) | [服务](../../apps/dejavu/test/semantic_service_test.dart) |
| 「精确 / 相似」与零命中预览 | [similar_search.dart](../../apps/dejavu/lib/features/search/similar_search.dart)、[unified_search_sheet.dart](../../apps/dejavu/lib/features/search/unified_search_sheet.dart) | [界面](../../apps/dejavu/test/semantic_search_ui_test.dart) |
| 设置页 | [semantic_settings.dart](../../apps/dejavu/lib/features/settings/semantic_settings.dart)、[启用弹层](../../apps/dejavu/lib/features/settings/semantic_enable_sheet.dart)、[端侧智能面板](../../apps/dejavu/lib/features/settings/device_intelligence_panel.dart) | [界面](../../apps/dejavu/test/semantic_search_ui_test.dart)、[设置](../../apps/dejavu/test/on_device_settings_test.dart) |

## 模型

- 使用 [BAAI/bge-small-zh-v1.5](https://huggingface.co/BAAI/bge-small-zh-v1.5)（MIT）的 [ONNX int8 导出](https://huggingface.co/Xenova/bge-small-zh-v1.5)，修订固定为 `75c43b069aac4d136ba6bc1122f995fedcfd2781`。权重 24,010,842 字节，词表 109,540 字节，合计 23.0 MiB。
- 模型不入库，也不随安装包分发。用户确认后从 Hugging Face 下载，失败时换魔搭社区，两边使用同一校验值。下载客户端不带论坛 Cookie。
- 输入先转小写，最长 256 个 token（选择依据见[切段与长度](#切段与长度)），取 [CLS] 向量并做 L2 归一化，得到 512 维。查询不加检索指令。逐条推理，不做批处理。
- 改动权重、分词或池化时必须更新 `semanticModelId`。改动收录文本的取法时必须更新 `semanticTextVersion`。两者都会清空旧向量并重新整理。

## 收录内容

| 类型 | 文字来源 | 标题 |
|---|---|---|
| 帖子 | 缓存楼层的 `content_json` | 主题标题 |
| 笔记、划线与批注 | 用户自己的批注在前，保存的楼层在后 | 主题标题 |
| 收藏 | 主题标题 | |
| AI | 单帖摘要、日报等归档，含日报各期简报与回顾的全部可见文字 | 归档标题 |
| 图片识字 | 当前生效的识别文字，校对稿优先 | 主题标题 |

- 帖子从结构化正文取作者自己写的话。引用、回复标记、提及、屏蔽提示、链接地址和附件都不收录。曾尝试用正则清洗拼好的纯文本，会漏掉“32# 某某”一类标记，已弃用。
- 少于 8 个字的回帖不收录。首楼例外，它的标题本身就有意义。
- 长文按句末切成约 220 字一段，最多 128 段（约 2.8 万字），只有整本粘贴的书会超出。
- 每段前拼上标题再计算向量，因为很多回帖脱离标题就读不懂。超过一段的内容再为每段存一条不带标题的向量，取两者中更接近的一条。标题会把长文深处的细节拉向主题，只留带标题的向量就很难找到它们。
- 日报先收一句话简介，再从最新一期往前收头条、追更、新帖、速览和破茧，最后是昨日回顾。`[T2#5楼]` 一类引用标记去掉。早期没有简报的日报收卡片。
- 单独的收藏和首楼、笔记和原楼指向同一处内容，结果里只留更接近的一条。

## 向量库

独立文件为应用支持目录下的 `semantic-v1/index.sqlite`，模型在同一目录。使用单独的 SQLite 由开发者在立项时确认。

- 只保存向量、内容标识和指纹，不保存原文。结果文字每次从主库读取，已删除或屏蔽版块的内容因此不会出现。
- 每段是 512 个 int8，按各自最大值缩放。检索时把向量读成一块连续内存，逐条求点积。没有引入 sqlite-vec，当前规模下全量扫描已经够快，也少一个原生依赖。
- 只有文件损坏、模型或版本不符时才清空重建，打开之后才发现的损坏也一样。重建索引会换一个新文件。文件被占用、磁盘已满等错误只报告，不删除索引。用户移除模型时，整个索引一并删除。
- 前一个 worker 退出后才启动下一个，两者不会同时打开索引。
- 索引不知道内容属于哪个版块。每次先取最接近的 1,200 条，再从主库按版块过滤；凑不满一页时逐次放大到 8 倍，直到查完。
- 关闭功能会保留模型和索引，并停止对账。关闭期间清理的帖子，其向量要到重新启用或移除时才会删掉。

## 后台整理

- 首帧后经 `runWhenIdle` 启动，监听相关表的变化。每次都完整对账：枚举全部内容的指纹，补上缺少或过期的，删掉主库里已经没有的。没有增量水位，因此编辑、改名和淘汰都不会漏。
- 看帖会不断改写缓存表，所以一次完整对账之后至少隔 3 分钟才做下一次。用户发起相似搜索时，若有变化则立即对账。
- 枚举每次取 500 行，沿 rowid 走。SQL 里的 `+site_id` 不能去掉，否则 SQLite 会改用站点索引，每页都重排整张表。应用只有一条数据库连接，慢查询会挡住正在打开的帖子。[查询计划测试](../../packages/forum_store/test/semantic_corpus_test.dart)守护这一点。
- 顺序为笔记、收藏、AI、帖子、图片，数量少而私人的内容先可搜索。
- 推理和向量库都在常驻 worker isolate 中运行，90 秒没有调用就退出并释放模型内存。
- 每批 8 条，写入同一事务。整理途中每 250 毫秒更新一次进度和收录数量。安卓每批之后等待同样长的时间，进入后台即停止。
- 用户可以暂停，重启后仍保持暂停。也可以限定只在充电时整理：清点后发现有内容要计算才等待电源，等待期间每 3 分钟只查一次电源，不再清点。
- 一次整理失败后，设置页和相似列表都显示原因和「重试」。下次内容变化时也会再试。
- 启动后第一次清点完成之前显示“正在清点”，不显示已就绪。

## 搜索与界面

- 本地结果的筛选条右侧固定显示「精确 | 相似」，默认精确。选择只在当前搜索页内有效。键盘用 `Alt+S` 切换，读屏会报出当前选中的一项。
- 精确模式有命中时不启动模型。没有命中时自动列出 3 条意思相近的内容，并提供「按相似查看」。尚未整理完时，预览标题会说明。
- 相似模式先放最多 5 条字面命中，再按接近程度排列其余内容。同一主题的楼层最多 2 条，笔记和 AI 归档不计入。
- **不设分数线，也不显示百分比。** 各查询的分数分布不同，实测没有一条线能分开有用与无关的结果。列表上方写明“按意思接近排列，未必都相关”。
- 相似模式没有命中总数，因此分类和页签都不显示数字。分类只有全部、正文、笔记、收藏、AI。
- 卡片先出现，再标出其中最接近的一句。这一步要逐句推理，所以只处理前 8 张卡片。帖子用原声色下划线，AI 内容用 AI 色。
- 未启用、下载中、整理中、暂停和失败都在结果位置直接说明，启用后结果自动补上。首次整理期间，不满 20 条的列表每 2 秒重查一次，满了就保持不动，由读者点「更新结果」换新，整理结束时再自动更新一次。
- 列表更新时，未变的卡片保留已标出的句子，键盘选中的卡片按内容跟随，不按位置。
- 换了查询词、分类或版块、新结果还没出来时，相似列表中的旧卡片变淡且不可点，零命中预览则先隐藏。

本期不与 AI 搜索、日报或相关推荐结合。

## 评测

两套数据都只比较排序，不调用任何远端模型。

- **公开集**：[public.json](../../evals/suites/semantic/public.json)，36 道纯合成题，查询与对应段落没有共同关键词，可以入库。
- **私有集**：13 小时真实论坛快照（9,223 条楼层）和 40 个手写查询。1,096 条相关性由 Claude 标注，272 条直接有用，222 条同题但帮助有限。原文、标注和结果仅保存在仓库外。

```bash
# 在 apps/dejavu 下运行。模型目录需要 vocab.txt 和 model.onnx。
LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib \
DEJAVU_SEMANTIC_MODEL=模型目录 \
DEJAVU_SEMANTIC_SNAPSHOT=快照.json.gz DEJAVU_SEMANTIC_LABELS=qrels.json \
flutter test benchmark/semantic_search_benchmark_test.dart
```

省略后两个变量时只跑公开集。另设 `DEJAVU_SEMANTIC_LONG=long.json` 时加跑长文查询。输出只有汇总数字，不含原文。

### 2026-12-24 结果

下面两张表是切段调整之前的记录，调整后的变化见[切段与长度](#切段与长度)。

桌面 Linux x64，2 个推理线程：

| 项目 | 结果 |
|---|---|
| 公开集 | 首位命中 .83，前三命中 .97，MRR .907 |
| 私有集，折叠前 | 首条相关 .95，P@5 .92，nDCG@10 .783 |
| 私有集，用户看到的列表 | 首条相关 .95，前三条含直接有用 .82，P@5 .61，nDCG@10 .732 |
| 同一批查询的精确搜索 | 全部没有命中 |
| 首次整理 | 枚举 0.1 秒，收录 7,704 条约 33 秒，索引 5.1 MiB |
| 搜索 | p50 13 ms，p95 18 ms |
| 标出最接近的句子 | p50 28 ms，p95 44 ms |

列表的 P@5 低于折叠前，是因为每个主题最多 2 条，而多数查询在快照里只有一两个相关主题。这批数据的 P@5 上限是 .70。列表的 nDCG 以同样受限的理想排序为分母。

早期对照（同一快照，标注较少）：只用正文 P@5 .73，拼上标题后 .94，BM25 在同一口径下 .38。因此只用向量排序，没有融合 BM25。

### 切段与长度

2026-12-24 在同一快照上比较。长文查询是另外手写的 39 条，每条对应一篇 800 字以上帖子深处的一处细节，与下表的列表同样按主题折叠。

| 项目 | 旧：最多 8 段，只带标题 | 现：最多 128 段，长文存两份 |
|---|---|---|
| 长文查询，首位 / 前三 / 前十命中 | .49 / .67 / .79 | .64 / .74 / .87 |
| 长文查询 MRR | .593 | .709 |
| 私有集 nDCG@10，折叠前 / 列表 | .783 / .732 | .778 / .726 |
| 首次整理 | 30 秒，5.1 MiB | 37 秒，5.7 MiB |
| 搜索 p50 | 14 ms | 13 ms |

- 8,229 段中只有 1 段超过 256 个 token，而且只多 1 个。标题最长 40 个 token，加上 220 字正好放下。
- 改成 450 字一段、512 个 token，长文和私有集都没有变好。110 字一段对长文有帮助，但私有集略差，向量也更多。段落重叠没有收益。
- 查询加上模型自带的检索指令，nDCG 从 .760 降到 .675，其中一部分来自未标注的新结果。
- int8 与浮点的前十名重合 98%，nDCG 没有下降。int4 和截短维度排序变差。只用 1 bit 时 nDCG 降到 .68，再用 int8 复核则与 int8 相同。
- 桌面 AOT 下整次检索 5 万条约 36 ms，20 万条约 141 ms。远小于这个规模时不需要 1 bit 粗筛。点积循环展开只省约两成，没有采用。

候选模型的初步对照用 2,079 段子集，只计已标注的帖子：现用模型 nDCG .767，bge-base-zh-v1.5 为 .820（103 MB，单条计算约慢 6 倍），EmbeddingGemma-300M q4 为 .856（197 MB，约慢 16 倍）。候选池主要由现用模型选出，对其他模型略不利。是否更换取决于真机数据。

### 标注的局限

- 标注者就是实现者 Claude，判断时主要看正文前 64 个字。2026-12-24 经用户查看，认为标注合理。
- 查询刻意避开字面词，所以精确搜索的 0 分不代表它平时没用。两种模式回答的是不同问题。
- 长文查询由 Claude 看过原文后手写，只有 39 条，适合比较方向，不宜当作精确指标。
- 快照只覆盖 13 小时，只有帖子。笔记、批注、收藏、AI 归档和图片识字的排序质量没有评测，只有行为测试。

## 端到端走查

[走查](../../apps/dejavu/integration_test/semantic_search_walkthrough_test.dart)用合成内容和真实模型，依次覆盖未启用、下载、整理、零命中预览、相似列表、三个主题、设置与移除。

```bash
flutter test -d linux integration_test/semantic_search_walkthrough_test.dart
```

默认从上游下载模型。可用 `--dart-define=SEMANTIC_WALK_PORT=端口` 改用本机回环服务，用 `--dart-define=SEMANTIC_WALK_OUT=目录` 保存截图。

安卓把设备改为模拟器或真机编号，回环服务先用 `adb reverse` 映射。2026-12-24 在 Linux x64 与 API 36 模拟器（x86_64，Debug 构建）上全程通过。走查同时打印充电状态，模拟器断电和接电后分别得到 false 和 true。

[完整应用走查](../../apps/dejavu/integration_test/semantic_app_walkthrough_test.dart)启动整个应用，用正式的服务装配和磁盘数据库，灌入私有快照的 9,223 条楼层。它覆盖启用、整理进度、暂停与继续、整理时滑动列表和搜索、安卓进出后台、从结果打开正文、重启后沿用索引，Linux 另走一遍纯键盘。只输出数量和耗时，不输出原文。

```bash
# 端口上需要 snapshot.json.gz；加 SEMANTIC_APP_LOCAL_MODEL=true 时还要 vocab.txt 和 model.onnx。
flutter test -d linux --dart-define=SEMANTIC_APP_PORT=端口 \
  integration_test/semantic_app_walkthrough_test.dart
```

2026-12-24 的结果，均为 Debug 构建，索引 5.1 MiB：

| 项目 | Linux x64 | API 36 模拟器（x86_64，4 核） |
|---|---|---|
| 模型来源 | 本机回环 | 上游下载 |
| 首次整理 7,704 条（含途中其他操作） | 100 秒 | 365 秒 |
| 列表滑动帧构建 p95，空闲 / 整理中 | 0.9 / 0.9 ms | 22.5 / 19.9 ms |
| 四次搜索 | 15–22 ms | 17–85 ms，首次最慢 |
| 重启后待整理 | 0 | 0 |

## 尚未验证

- 日报正文进入索引由行为测试守护，还没有用真实日报评测排序。
- 没有安卓真机。手机上的整理速度、搜索延迟、内存、发热和耗电都未测量，桌面与模拟器的数字不能外推。
