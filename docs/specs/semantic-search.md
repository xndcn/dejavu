# 端侧语义搜索

> 状态：生效（2026-12-24）。桌面与安卓模拟器已用真实模型走查，安卓真机跑过一次本机基准。真机上长时间整理的速度、耗电与内存还没有实测，见[尚未验证](#尚未验证)。

用自己的话搜索本机缓存的帖子、笔记和批注，说法不同也能找到。也可以从一个主题、一层楼或一段划词出发，找意思相近的内容。模型、向量和查询都留在本机。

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
| 闪退后自动关闭 | [inference_crash_guard.dart](../../apps/dejavu/lib/core/inference_crash_guard.dart)、[semantic_service.dart](../../apps/dejavu/lib/core/semantic_service.dart) 的 `_model` | [标记](../../apps/dejavu/test/inference_crash_guard_test.dart)、[服务](../../apps/dejavu/test/semantic_service_test.dart) |
| 检索与整理的计量、检索解剖 | [diagnostics.dart](../../apps/dejavu/lib/core/semantic/diagnostics.dart)、[explain.dart](../../apps/dejavu/lib/core/semantic/explain.dart) | 服务测试 |
| 应用内与命令行共用的基准 | [benchmark.dart](../../apps/dejavu/lib/core/semantic/benchmark.dart) | [基准逻辑](../../apps/dejavu/test/semantic_benchmark_test.dart)、[引擎基准](../../apps/dejavu/benchmark/semantic_engine_benchmark_test.dart) |
| 开发者工作台「Embedding 诊断」 | [debug_semantic_tab.dart](../../apps/dejavu/lib/features/debug/debug_semantic_tab.dart)、[解剖](../../apps/dejavu/lib/features/debug/debug_semantic_explain.dart)、[记录](../../apps/dejavu/lib/features/debug/debug_semantic_log.dart)、[基准](../../apps/dejavu/lib/features/debug/debug_semantic_benchmark.dart) | [页签](../../apps/dejavu/test/debug_semantic_test.dart) |
| 「精确 / 相似」与零命中预览 | [similar_search.dart](../../apps/dejavu/lib/features/search/similar_search.dart)、[unified_search_sheet.dart](../../apps/dejavu/lib/features/search/unified_search_sheet.dart) | [界面](../../apps/dejavu/test/semantic_search_ui_test.dart) |
| 找相似：主题比较与枢纽校正 | [semantic_index_store.dart](../../packages/forum_store/lib/src/semantic/semantic_index_store.dart) 的 `related`、[seed.dart](../../apps/dejavu/lib/core/semantic/seed.dart)、[semantic_service.dart](../../apps/dejavu/lib/core/semantic_service.dart) 的 `related` | 向量库、语料、worker 与服务测试、[找相似基准](../../apps/dejavu/benchmark/related_threads_benchmark_test.dart) |
| 文末「相似主题」 | [similar_threads_footer.dart](../../apps/dejavu/lib/features/reader/similar_threads_footer.dart)、[similar_threads.dart](../../apps/dejavu/lib/features/search/similar_threads.dart) | [界面](../../apps/dejavu/test/similar_threads_test.dart) |
| 以帖搜帖 | [similar_search.dart](../../apps/dejavu/lib/features/search/similar_search.dart) 的 `SimilarSeedChip`、[unified_search_sheet.dart](../../apps/dejavu/lib/features/search/unified_search_sheet.dart) | [搜索界面](../../apps/dejavu/test/semantic_search_ui_test.dart) |
| 设置页 | [semantic_settings.dart](../../apps/dejavu/lib/features/settings/semantic_settings.dart)、[手动启用](../../apps/dejavu/lib/features/settings/semantic_enable_sheet.dart)、[端侧智能面板](../../apps/dejavu/lib/features/settings/device_intelligence_panel.dart) | [界面](../../apps/dejavu/test/semantic_search_ui_test.dart)、[设置](../../apps/dejavu/test/on_device_settings_test.dart) |
| 初次引导 | [device_guide.dart](../../apps/dejavu/lib/core/device_guide.dart)、[引导卡](../../apps/dejavu/lib/features/settings/on_device_guide_sheet.dart)、[卡内部件](../../apps/dejavu/lib/features/settings/on_device_guide_parts.dart) | [引导](../../apps/dejavu/test/on_device_guide_test.dart)、服务测试 |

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
- 只有文件损坏、模型或版本不符时才清空重建，打开之后才发现的损坏也一样。检索时发现损坏，本次检索报错，状态随即改回整理中并立即重新整理。重建索引会换一个新文件。文件被占用、磁盘已满等错误只报告，不删除索引。用户移除模型时，整个索引一并删除。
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
- 整理途中暂停、关闭或进后台，手上一批做完才停。期间又继续或重新启用的，这一批一结束就接着整理，不等 3 分钟间隔。
- 一次整理失败后，设置页和相似列表都显示原因和「重试」。下次内容变化时也会再试。
- 启动后第一次清点完成之前显示“正在清点”，不显示已就绪。

### 闪退后自动关闭

原生代码崩溃会直接结束进程。整理在启动后自动进行，没有保护就会每次启动都闪退。做法与图片识字相同，见[端侧推理原生崩溃防护](architecture.md#端侧推理原生崩溃防护)。

- 整理、搜索、找相似、标句子和诊断里的检索解剖第一次用到模型之前，先做一次自检：载入模型，各推理一段短文字和一段占满窗口的文字。标记只包住自检，不包住整批整理。图片识字的首次推理还没结束时，自检排在它后面。
- 自检通过后，同一应用与系统版本内不再自检。没有正文的内容不启动模型，也不触发自检。
- 自检时划掉应用不算闪退，下次启动照常重试。判断方法见上面的链接。
- 判为闪退后，启动即为关闭状态，设置页、端侧智能总览和相似结果的启用卡片都显示「上次运行模型时应用意外退出，已自动关闭，可重新开启重试」。模型与索引保留，重新开启不需要下载。
- 自检抛出普通错误不算闪退，按整理或搜索失败处理。
- 自检通过之后才出现的原生崩溃不在保护范围内。开发者工作台的本机基准自行打开模型，也不经过自检，但它只由手动触发。

## 搜索与界面

- 本地结果的筛选条右侧固定显示「精确 | 相似」，默认精确。选择只在当前搜索页内有效。键盘用 `Alt+S` 切换，读屏会报出当前选中的一项。
- 精确模式有命中时不启动模型。没有命中时自动列出 3 条意思相近的内容，并提供「按相似查看」。尚未整理完时，预览标题会说明。
- 相似模式先放最多 5 条字面命中，再按接近程度排列其余内容。同一主题的楼层最多 2 条，笔记和 AI 归档不计入。
- **不设分数线，也不显示百分比。** 各查询的分数分布不同，实测没有一条线能分开有用与无关的结果。列表上方写明“按意思接近排列，未必都相关”。
- 相似模式没有命中总数，因此分类和页签都不显示数字。分类只有全部、正文、笔记、收藏、AI。
- 卡片先出现，再标出其中最接近的一句。这一步要逐句推理，所以只处理前 8 张卡片。帖子用原声色下划线，AI 内容用 AI 色。线由 [EditorialTextRules](../../packages/dejavu_ui/lib/src/text_rules.dart) 绘制，与正文划线共用，中英混排时保持一条直线。
- 未启用、下载中、整理中、暂停和失败都在结果位置直接说明，启用后结果自动补上。首次整理期间，不满 20 条的列表每 2 秒重查一次，满了就保持不动，由读者点「更新结果」换新，整理结束时再自动更新一次。
- 列表更新时，未变的卡片保留已标出的句子，键盘选中的卡片按内容跟随，不按位置。
- 换了查询词、分类或版块、新结果还没出来时，相似列表中的旧卡片变淡且不可点，零命中预览则先隐藏。

本期不与 AI 搜索或日报结合。

## 初次引导

2026-12-25 由用户在三个可交互方案中选定：与图片识字合并成一张卡，只打扰一次，没见过哪项就介绍哪项。触发时机、导航圆点和卡片外形见[端侧智能](ai-studio.md#端侧智能与内置测试图)，这里只列与语义搜索有关的规则。

| 用户 | 看到的卡 |
|---|---|
| 两项都没见过：全新安装，或从没有引导的旧版升级 | 两项合并，默认都勾选，合计 58.7 MiB |
| 已用上图片识字，或点过「稍后」，或关掉过 | 只介绍语义搜索，不再提图片识字 |
| 已在搜索或设置里开过语义搜索 | 只介绍图片识字 |

- 看过与否记在 `semantic.guidePromptSeen`。存过开关、装过模型或手动点过启用，也算已经知道。
- 本机缓存满 1,000 层楼时写出数量，向下取整到百位，例如“会在空闲时整理本机缓存的约 8,200 层楼”。不足时只说以后看过的帖子会自动收录。数量只查索引，含少量过短而不收录的楼层，所以写“约”。查不到时按没有数量处理。
- 只介绍语义搜索时，示例先显示「精确」搜不到，1.5 秒后自动切到「相似」。读者点过开关后就不再自动切换。系统关闭动画时直接显示「相似」。
- 示例的查询和帖子是虚构的，但用真实模型核对过：在 9 条互不相关的虚构楼层里排第一，领先第二名很少。换成“失眠”只排第三，所以更换示例或模型时要重新核对。
- 设置页、Hub 和搜索结果里手动启用且需要下载时，弹出同一张卡，不带设置入口。看过之后不会再自动弹出。数据库繁忙时最多等 0.3 秒就先开卡，不写数量；等待期间连点只开一张。

## 找相似

2026-12-24 由用户在四个可交互方案中选定。只比较本机已收录的内容，不为此请求论坛。

### 文末「相似主题」

- 最后一页的末行居中：「全帖完 · 共 N 页」和「相似主题」合成一组，两侧各一小段短线。一行放不下时（如 320dp 加大字号）分成上下两行，不画短线。**默认收起，点开之前不做任何计算。** 展开后这一行就是结果的标题行，再点收起。
- 最多 3 个主题，不设分数线，不显示百分比。每行有读态、标题、回复数、最接近的一层楼的摘录，以及版块、日期和楼层。最接近的一句加下划线。
- 展开时视口跟着上移，让结果完整露出，但标题行不滚出顶部，手机上也不被拇指胶囊挡住。用户自己滚动后就不再跟随，离开主题再回来也不跟随，晚到的结果不会挪动正在读的位置。系统关闭动画时直接到位。
- 比较期间先放三行占位，结果不会把页面撑得更长。整理未完成时显示进度，整理结束后自动补全；期间离开过也会在回来时补全。失败时可以重试。
- 点结果先打开速览抽屉并定位到那层楼，再决定是否进入全帖。返回后列表仍然展开。展开状态按主题记住，只在本次运行内有效，最多 20 个主题。同一主题在返回栈里打开两次时，两处状态一致。
- 展开期间隐藏了某个版块，它的主题立即移走并重新比较。
- 这块内容不参与划词，避免把结果标题当成帖子正文划线或引用。
- 未启用语义搜索时不显示入口。主题没有实际内容时也不显示：标题不足 8 个字，且首楼不足 25 个字。
- 列表下方的说明和「全部相似」用同样的居中排法。「全部相似」以本主题打开搜索页。
- 这两行里的文字按基线对齐，箭头、圆点和短线对准汉字的中线。两段文字的字体和字号不同，按文字框居中会让底边差 1dp 以上。两段文字还共用一个固定行框（`forceStrutHeight`）：引擎按各自的行框取整到像素，行框不同时仍会随滚动位置差 1 像素。
- 两个按钮都不放在正文右缘：手机上缩略图把手的触控区从屏幕右缘向内占 44dp，淡出后仍然有效，压住的部分会打开缩略图（[回归](../../apps/dejavu/test/similar_threads_test.dart)）。

### 以帖搜帖

- 入口有四处：文末「全部相似」，楼层菜单「找与本楼相似的帖子」（首楼为「找相似的主题」），列表、收藏和足迹中主题行菜单的「找相似的主题」，以及划词工具条「找相似」。
- 搜索框里显示可移除的「相似于 …」，模式固定为相似，分类只有全部、正文、笔记、收藏、AI。移除后回到普通搜索，键盘用 `Backspace`。结果不包含原主题。
- 楼层不足 8 个字时改用整个主题，并写明“#4 楼太短，已改按整帖查找”。
- 划词只选中一个字时用它所在的整句，因为在手机上长按中文默认只选一个字。
- 未启用时在结果位置提供启用卡片，启用后自动给出结果。
- 桌面从结果打开主题前先记下原帖，可用「返回原帖」退回。打开时按当时的窗口宽度决定用阅读栏还是整页，期间缩窄窗口也能打开。

### 怎么比较

- 主题与主题比较，不是拿一句话去搜。每个主题的向量是两部分的平均：首楼第一段，以及全部已收录段落的平均。用来查找的主题没有缓存首楼时，用标题代替；被比较的主题没有缓存首楼时，只用已收录的段落。
- 少数笼统的主题与什么都接近，会占满每张列表。因此取前 `limit + 40` 个候选，用“两倍接近程度减去它与最近 10 个邻居的平均接近程度”重新排序。
- 楼层和划词按普通搜索的方式比较。楼层拼上主题标题，因为多数回帖离开标题就读不懂。
- 主题归组每次从主库读取，不存进索引，所以索引格式没有变，也不需要重新整理。图片识字不参与主题比较。有缓存楼层的收藏只作为主题出现一次。
- 刚打开的主题可能还没收录，比较前先补算它的楼层，最多 40 层。
- 主题比较使用已存的向量，多数情况下不启动模型。标出最接近的一句仍要推理，在结果出现之后进行。

## 诊断

「我的 → 开发者调试 → Embedding 诊断」按开发时最常问的五个问题组织：

| 问题 | 看哪里 |
|---|---|
| 索引是否完整、有多大 | 各类内容的收录数、向量数、跳过的短内容、单条最多向量数、文件体积与可复用空间、常驻内存的向量 |
| 某条为什么搜不到，或为什么靠前 | 检索解剖 |
| 一次搜索慢在哪 | 最近检索：载入模型、读入向量、推理、扫描、等待 worker、读主库并取卡 |
| 为什么又在整理 | 最近整理：各类待更新数（新增、有变化）、清除数、结束原因，以及清点、读正文、推理、写入和让出各占多久 |
| 这台设备有多快 | 本机基准 |

- **检索解剖**列出查询的 token（含首尾标记）和未登录词、全库最高分、第 10 名与中位分，再按名次往下看，直到凑满相似列表的 20 条，逐条说明命中第几个向量、哪一段，以及是展示、与前面重复、同帖已满，还是已删除或版块隐藏。页面最多列 60 名。填入楼层 ID 可查它排第几；名次在列表之外时明说没有排进，没有参与排序时说明是太短不收录、尚未收录，还是主库里没有。它只复现按意思的排序，不含相似模式置顶的字面命中。
- **不留原文**：检索与整理各留最近 30 次，只在内存里，只记数量、耗时和错误信息。查询只记字数。复制的 JSON 与导出的诊断包都不含查询和正文。解剖结果只显示在当前页。
- 「释放模型」让 worker 退出，下一次检索就是冷启动；正在整理时先做完手上一批，稍后再接着整理。「立即整理」跳过 3 分钟间隔，也能从失败中恢复，暂停或整理中不可点。功能未启用时打开页签不会创建索引。
- 「新增」是索引里还没有的内容，通常来自看帖和预取。「有变化」是索引里有但指纹对不上的，例如编辑、改标题或解析方式升级。没有这些操作却反复出现「有变化」，说明有内容在被无谓地重算。
- 「等待 worker」是主 isolate 等到结果的时间减去 worker 实际做事的时间，通常是排在一次整理推理之后。

## 评测

两套数据都只比较排序，不调用任何远端模型。

- **公开集**：[public.json](../../apps/dejavu/assets/semantic/public.json)，36 道纯合成题，查询与对应段落没有共同关键词，可以入库。它随应用打包，手机上也能跑。
- **私有集**：13 小时真实论坛快照（9,223 条楼层）和 40 个手写查询。1,096 条相关性由 Claude 标注，272 条直接有用，222 条同题但帮助有限。原文、标注和结果仅保存在仓库外。

```bash
# 在 apps/dejavu 下运行。模型目录需要 vocab.txt 和 model.onnx。
LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib \
DEJAVU_SEMANTIC_MODEL=模型目录 \
DEJAVU_SEMANTIC_SNAPSHOT=快照.json.gz DEJAVU_SEMANTIC_LABELS=qrels.json \
flutter test benchmark/semantic_search_benchmark_test.dart
```

省略后两个变量时只跑公开集。另设 `DEJAVU_SEMANTIC_LONG=long.json` 时加跑长文查询。输出只有汇总数字，不含原文。

### 找相似的评测

[找相似基准](../../apps/dejavu/benchmark/related_threads_benchmark_test.dart)把主题比较与“拿标题和首楼去搜索”对照：

- **公开集**：[related_threads.json](../../apps/dejavu/benchmark/related_threads.json)，65 个虚构主题和 12 层跑题的回帖。
- **私有集**：同一份真实快照中的 36 个主题，由 Claude 标注，其中 26 个确有相关主题。原文、标注和结果只放在仓库外。

```bash
# 在 apps/dejavu 下运行。后三个变量省略时只跑公开集。
LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib \
DEJAVU_SEMANTIC_MODEL=模型目录 \
DEJAVU_SEMANTIC_SNAPSHOT=快照.json.gz DEJAVU_SEMANTIC_RELATED=related.json \
DEJAVU_SEMANTIC_INDEX=索引目录 \
flutter test benchmark/related_threads_benchmark_test.dart
```

2026-12-24，桌面 Linux x64。P@3 的上限取决于每个主题有几个相关主题：

| 项目 | 首位命中 | 前三命中 | P@3（上限） | 同一主题最多出现 |
|---|---|---|---|---|
| 公开 56 题，标题加首楼去搜索 | .75 | .98 | .49（.63） | 11 次 |
| 公开 56 题，主题比较（现用） | .93 | 1.00 | .54（.63） | 8 次 |
| 私有 26 题，标题加首楼去搜索 | .58 | .88 | .51（.86） | 300 个主题中 13 次 |
| 私有 26 题，主题比较（现用） | .62 | .92 | .49（.86） | 300 个主题中 10 次 |

- 在真实数据上，两种做法的命中率没有可靠差别，主题比较的好处是重复推荐较少。约四成主题的首位结果并不相关，所以默认收起，并写明“未必都相关”。
- 楼层带标题：8 到 24 字的短回帖前三命中 .95，不带为 .52；更长的回帖 .96 对 .80。只有明显跑题的楼层，不带标题略好（P@3 .72 对 .64）。
- 真实快照（740 个主题）比较一次 p50 约 50 ms。5 万楼、2,000 个主题的合成库约 0.2 秒，其中归组 69 ms，比较 149 ms。
- 公开集是照着这个功能写的，分数偏高，只适合防止退化。私有集只有 26 题，差两三个百分点不能说明问题。

### 速度基准

同一套代码有两个入口，都只用合成内容：

- **应用内**：Embedding 诊断 → 本机基准。未安装模型时只测向量库。语义搜索启用时，再用 36 道公开题的查询计时本机资料库，不留检索记录。结果可复制为 JSON，带系统、构建模式和处理器数。停止时等当前阶段做完。
- **命令行**：另加 20 万条向量，以及 5 万楼合成主库的枚举、读正文与取卡。

```bash
# 在 apps/dejavu 下运行，不设模型时跳过推理和公开题。
LD_LIBRARY_PATH=build/linux/x64/debug/bundle/lib DEJAVU_SEMANTIC_MODEL=模型目录 \
flutter test benchmark/semantic_engine_benchmark_test.dart
```

2026-12-24，桌面 Linux x64，命令行（JIT）。全程约 40 秒：

| 推理，p50 | 16 token | 64 | 128 | 256 |
|---|---|---|---|---|
| 1 线程 | 1.6 ms | 5.6 ms | 11.7 ms | 24.5 ms |
| 2 线程（现用） | 1.2 ms | 3.5 ms | 6.9 ms | 14.5 ms |
| 4 线程 | 1.0 ms | 2.5 ms | 4.7 ms | 8.8 ms |

| 向量库 | 1 万条 | 5 万条 | 20 万条 |
|---|---|---|---|
| 检索 p50 | 9.5 ms | 47 ms | 185 ms |
| 首次读入内存 | 52 ms | 222 ms | 839 ms |
| 文件体积 | 6 MiB | 30 MiB | 120 MiB |

5 万楼主库：枚举全部指纹 163 ms，最慢一页 17 ms；读 8 条正文 0.5 ms；取 20 张卡片 2.2 ms。

- 最先跑的一档线程还要加载原生库、读冷文件，它的载入耗时不能与后面几档比较。
- 随机向量只反映速度，不反映排序质量。JIT 的扫描比 AOT 慢，两种构建的数字不要混比。

#### 安卓真机

2026-12-24，用户的 8 核手机（Android 16 系统，机型未记录），发布版 1.3.1，没有同时整理：

| 推理，p50 | 16 token | 64 | 128 | 256 |
|---|---|---|---|---|
| 1 线程 | 1.0 ms | 3.9 ms | 8.3 ms | 20.4 ms |
| 2 线程（现用） | 0.7 ms | 2.6 ms | 5.7 ms | 12.0 ms |
| 4 线程 | 1.0 ms | 3.3 ms | 6.6 ms | 15.5 ms |

| 项目 | 结果 |
|---|---|
| 公开题 | 首位命中 .83，前三命中 .97，MRR .907，与桌面相同 |
| 1 万条检索 p50 / 首次读入 | 8.3 ms / 80 ms |
| 5 万条检索 p50 / 首次读入 | 55 ms / 454 ms |
| 本机资料库完整检索 | p50 9.2 ms，p95 12.9 ms；推理 1.6 ms，扫描 4.1 ms，取卡 3.6 ms |

- **线程数保持 2。** 4 线程在每个长度上都更慢，2 线程比 1 线程快 1.5 到 1.7 倍。
- 按这组数字推算，私有快照的 8,251 段约需 21 秒推理，加上每批之后的等待约 45 秒。这是短时间满速的推算，没有计入发热降频。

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

#### 候选模型

同一批子集上的对照，每组都与现用模型逐题配对，方括号是差值的 95% 自助法区间。私有集只计已标注的帖子。合成题是另一组更难的题，把目标混进约 2,000 段真实内容，与公开集不同。

| 模型 | 权重 | 私有集 nDCG（40 题） | 合成题 MRR（36 题） | 长文 MRR（39 题） | 单段耗时 |
|---|---|---|---|---|---|
| 现用 bge-small int8 | 24 MB | .767 | .421 | .787 | 1 |
| Dmeta-zh-small int8 | 74 MB | .823 [+.015, +.099] | .502 [−.025, +.191] | .823 [−.040, +.119] | 约 3 到 4 倍 |
| Dmeta-zh-small int4 | 53 MB | .825 [+.018, +.099] | .588 [+.056, +.282] | .858 [−.002, +.155] | 约 6 到 9 倍 |

- [Dmeta-embedding-zh-small](https://huggingface.co/DMetaSoul/Dmeta-embedding-zh-small) 为 Apache-2.0，768 维，向量体积与扫描量是现在的 1.5 倍。两种量化由我们自己导出，上游没有现成文件，采用时要另找地方托管。
- 倍数在桌面 Python 上测得，当时机器有其他负载，只取各轮最小值。安卓对 int4 的加速不同，须在真机上重测。
- bge-base-zh-v1.5 int4 与 Dmeta int4 接近，但更慢；EmbeddingGemma-300M q4 为 .856，197 MB，约慢 16 倍。
- 候选池主要由现用模型选出，对其他模型略不利。
- 真机数据表明速度不是障碍。换模型的代价是下载增至两到三倍、全部内容重新整理一次，以及文件托管。目前没有更换。

### 标注的局限

- 标注者就是实现者 Claude，判断时主要看正文前 64 个字。2026-12-24 经用户查看，认为标注合理。
- 查询刻意避开字面词，所以精确搜索的 0 分不代表它平时没用。两种模式回答的是不同问题。
- 长文查询由 Claude 看过原文后手写，只有 39 条，适合比较方向，不宜当作精确指标。
- 快照只覆盖 13 小时，只有帖子。笔记、批注、收藏、AI 归档和图片识字的排序质量没有评测，只有行为测试。

## 端到端走查

[走查](../../apps/dejavu/integration_test/semantic_search_walkthrough_test.dart)用合成内容和真实模型，依次覆盖未启用、下载、整理、零命中预览、相似列表、三个主题、Embedding 诊断（解剖一次检索并跑完本机基准）、设置、闪退后自动关闭与重新开启、移除。

```bash
flutter test -d linux integration_test/semantic_search_walkthrough_test.dart
```

默认从上游下载模型。可用 `--dart-define=SEMANTIC_WALK_PORT=端口` 改用本机回环服务，用 `--dart-define=SEMANTIC_WALK_OUT=目录` 保存截图。

安卓把设备改为模拟器或真机编号，回环服务先用 `adb reverse` 映射。2026-12-24 在 Linux x64 与 API 36 模拟器（x86_64，Debug 构建）上全程通过。走查同时打印充电状态，模拟器断电和接电后分别得到 false 和 true。

[完整应用走查](../../apps/dejavu/integration_test/semantic_app_walkthrough_test.dart)启动整个应用，用正式的服务装配和磁盘数据库，灌入私有快照的 9,223 条楼层。它覆盖启用、整理进度、暂停与继续、整理时滑动列表和搜索、安卓进出后台、从结果打开正文、重启后沿用索引，Linux 另走一遍纯键盘。最后从设置进入 Embedding 诊断，解剖一次检索、释放模型后冷启动、跑完本机基准并导出诊断包。只输出数量和耗时，不输出原文。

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

同日加入 Embedding 诊断后两端又各走一遍，整理途中释放模型也能接着做完。同一台模拟器上，本机基准的 256 token 推理 p50 两次分别为 1 线程 129 / 137 ms、2 线程 69 / 72 ms、4 线程 50 / 66 ms，5 万条向量检索 95 / 100 ms。这些仍是 Debug 构建在桌面处理器上的数字，不代表手机。

[初次引导走查](../../apps/dejavu/integration_test/device_guide_walkthrough_test.dart)同样启动整个应用并灌入私有快照，用真实下载依次走过：已用过图片识字的升级用户、点「稍后」后不再弹出、两项都没见过的升级用户、在帖子里点「查看进度」、取消下载、两项一起开启。端口上只需 `snapshot.json.gz`，不要加 `SEMANTIC_APP_LOCAL_MODEL`。

[相似主题走查](../../apps/dejavu/integration_test/similar_threads_walkthrough_test.dart)同样启动整个应用并灌入私有快照，依次走过文末展开与收起、速览、进入全帖、返回、全部相似、移除条件和楼层菜单。两个走查共用[启动代码](../../apps/dejavu/integration_test/support/snapshot_app.dart)。端口上另需 `index.sqlite`，由找相似基准生成；`SIMILAR_THREADS` 指定主题，`SIMILAR_THEME` 指定配色。

[少见情形走查](../../apps/dejavu/integration_test/similar_threads_edges_walkthrough_test.dart)覆盖多页长帖、整理途中展开并自动补全、划词、分类、纯键盘、列表行菜单、缩窄窗口和关闭功能。端口上另需 `index-part.sqlite`，即删掉几千条楼层的索引副本。

2026-12-25 两个走查都在 Linux x64 与 API 36 模拟器（Debug 构建）上全程通过，三套主题在 Linux 上各走过一遍。模拟器另以 320×640、1.5 倍字号走过相似主题走查。常规屏幕与字号下，每次展开都是标题行和 3 条结果同时可见。矮屏大字号时列表高过一屏，标题行停在顶部，页数与楼层号换行显示，不截断。从点按到出结果，Linux 约 0.5–0.9 秒，模拟器约 0.5–1.0 秒，首次最慢，因为要把向量读进内存。这些时间含走查自身的等待和 Debug 开销，不代表发布版。

2026-12-25 加入闪退保护后，合成内容走查在 Linux x64 与 API 36 模拟器上再次通过：真实模型通过自检；把标记改回未返回的状态后重启服务，功能自动关闭并显示说明，重新开启后恢复搜索。走查里的进程死亡由改写标记模拟。另用临时程序在同一模拟器上走过真实的保护类：推理途中两次从最近任务清除应用，都照常重试；worker isolate 里触发一次 SIGSEGV 后，下次启动判为崩溃。

## 尚未验证

- 闪退保护没有在真正会崩溃的机型上走过，各厂商系统划掉应用时记录的原因也只在官方模拟器上核对过。记录异常时按“连续两次”处理。
- 找相似的界面只在桌面和模拟器上走过，没有真机耗时。相关标注只有 Claude 一人的判断。
- 日报正文进入索引由行为测试守护，还没有用真实日报评测排序。
- 安卓真机只跑过一分钟左右的基准。首次整理的实际耗时、内存、发热和耗电都还没有测量。
