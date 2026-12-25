# Discuz 7 parser fixtures

这些文件保存 **GBK 原始字节**，不要用编辑器按 UTF-8 重写。除特别注明外，文件均于 2026-11-24 从本地研究样本脱敏复制，测试不会访问真实论坛。

| 文件 | 本地来源 | 覆盖内容 |
|---|---|---|
| `d-video-shares.html` | 2026-12-12/13 登录态帖子节选，合并成 20 楼的 GBK 最小页。仅保留消息节点结构，替换文案、ID、短码、邮箱混淆值和身份，移除跟踪参数 | 1–4 为 B 站 BV、b23 锚点及裸链；5–8 为抖音标准口令与图集；9–11 为小红书 `/o/`（video/normal）与 `/m/` 商品反例；12–14 为抖音极速版前置口令、口令混排点评+小尾巴及新版「打开Dou音搜索」单楼 3 连发；15 为抖音 PC 带标题锚点；16–17 为 B 站 `http://bilibili.com` 裸链与残缺 BBCode 锚点；18–19 为小红书多样化随机口令文案；20 为抖音直播分享口令（`tid=3480521` 脱敏变体）。所有替代链接仅用于离线回放 |
| `d-fid2.html` | `research/site-v2/d-fid2.html` | Discovery 列表、置顶、图片标记、分页 |
| `d-fid6.html` | `research/site-v2/d-fid6.html` | Buy & Sell 列表、分类、子版块 |
| `d-fid2-rated.html` | 2026-12-25 真实登录态 `forumdisplay.php?fid=2`（浏览器存档转回 GBK，已脱敏；删去脚本、扩展注入节点和访问记录） | Discovery 75 行：10 个 `agree.gif`「帖子被加分」、5 个精华、6 个带行内样式的高亮标题（4 绿、2 红，其中 1 个不加粗），以及三者各种组合 |
| `d-fid2-hot.html` | 临时目录 `site-v6/d-fid2-hot.html`（2026-11-25，已脱敏） | Discovery 真实热门排序响应，75 行 |
| `d-fid2-digest.html` | 临时目录 `site-v6/d-fid2-digest.html`（2026-11-25，已脱敏） | Discovery 真实精华筛选响应，75 行及精华图标 |
| `d-fid64.html` | 临时目录 `site-v6/d-fid64.html`（2026-11-25，已脱敏） | Discovery 子版块“只讨论2.0”，75 行 |
| `d-fid70.html` | 临时目录 `site-v6/d-fid70.html`（2026-11-25，已脱敏） | Discovery 子版块“俄乌战争”，75 行 |
| `d-fid63.html` | 临时目录 `site-v6/d-fid63.html`（2026-11-25，已脱敏） | Buy & Sell 子版块“已完成交易”，75 行 |
| `d-fid2-guest.html` | `research/site-v2/d-fid2-guest.html` | 未登录响应 |
| `d-thread-3477894.html` | 同目录同名文件 | 34 楼、引用、回复引用、附件图、编辑、小尾巴 |
| `d-thread-3477742-p1.html` | 同目录同名文件 | 三页帖子的第一页、50 楼 |
| `d-lastpost-2602293.html` | 同目录同名文件 | 最后一页、被屏蔽楼 |
| `d-thread-3075777.html` | 同目录同名文件 | 表格 fallback、列表、字号、颜色 |
| `d-thread-3259384.html` | 同目录同名文件 | cfemail、`file` 原图、占位缩略图 |
| `d-thread-3477930.html` | `research/site-v3/d-thread-3477930.html`（2026-11-25） | 当天省略日期的引用元数据 `发表于 20:56`、21 楼 |
| `d-thread-3477811.html` | `research/site-v4/d-thread-3477811.html`（2026-11-25） | 只有元数据、没有正文的引用转化为 `PostRefInline`，50 楼 |
| `d-thread-3477540.html` | `research/site-v5/d-thread-3477540.html`（2026-11-25） | 非法 `http://data:` 图片 URL 不中止整页，24 楼 |
| `d-thread-3477299.html` | `research/site-v5/d-thread-3477299.html`（2026-11-25） | 带 `#/job/…` fragment 的绝对链接，23 楼 |
| `d-thread-3477968.html` | `research/site-v5/d-thread-3477968.html`（2026-11-25） | 真实 `blockcode`、复制按钮排除、代码换行和空行，6 楼 |
| `d-thread-3479930.html` | 2026-12-09 真实登录态 `viewthread.php?tid=3479930`（已脱敏） | 验证贴正文与底部快速回复 `fastpostform` 表单、`reppost`/`repquote` 链接 |
| `d-thread-3479930-after-reply.html` | 2026-12-09 真实发布带图回帖后的 `viewthread.php?tid=3479930`（已脱敏） | 实测客户端回帖（`#23`「美丽小废物」+ `[attachimg]` 预处理 JPG 内联附图）回读与 IR 校验 |
| `d-thread-3481045-unnamed-attachment.html` | 2026-12-25 真实登录态 `viewthread.php?tid=3481045` 的 #32 单楼节选（已脱敏） | 帖尾附件的链接文字为空，仅有稳定 ID、体积和悬浮元信息；实测下载响应同样返回 `filename=""`。保留正文与附件区 DOM，替换身份与导航标题，删除作者资料面板和楼层操作 |
| `d-swfupload-image-ok.txt` | 2026-12-09 真实 `misc.php?action=swfupload&operation=upload&simple=1&type=image` 响应 | 实证 4D4Y 返回 4 段格式 `DISCUZUPLOAD|0|<aid>|1`（gzip 压缩 GBK） |
| `d-post-newthread-fid2.html` | 2026-12-09 真实登录态 `post.php?action=newthread&fid=2`（已脱敏） | Discovery 发新帖表单、可选分类 `typeid`、BBCode 工具栏、图片/文件 `swfupload` 上传表单与字数限制 |
| `d-post-newthread-fid6.html` | 2026-12-09 真实登录态 `post.php?action=newthread&fid=6`（已脱敏） | Buy & Sell 发新帖表单、必填分类 `typerequired=1` 与 9 项交易分类 |
| `d-post-reply-3479930.html` | 2026-12-09 真实登录态 `post.php?action=reply&fid=2&tid=3479930`（已脱敏） | 高级回帖表单、附件上传表单与 `noticeauthor` 空字段 |
| `d-post-reppost-3479930.html` | 2026-12-09 真实登录态 `post.php?action=reply&...&reppost=75008004`（已脱敏） | 回复指定楼层预填：`noticeauthor=r\|...`、`noticetrimstr` 回复头与提醒摘要 |
| `d-post-repquote-3479930.html` | 2026-12-09 真实登录态 `post.php?action=reply&...&repquote=75008004`（已脱敏） | 引用指定楼层预填：`noticeauthor=q\|...`、`[quote]...[/quote]` 预填与提醒摘要 |
| `d-post-edit-reply-3479930.html` | 2026-12-11 真实登录态 `post.php?action=edit&fid=2&tid=3479930&pid=75011019&page=1`（已脱敏） | 回帖编辑表单：`editsubmit=yes`、隐藏 `fid`/`tid`/`pid`/`page`、`delete=1` 删楼复选框、预填 `[attachimg]6185227[/attachimg]` 与既有图片列表 `image_td_6185227` / `delImgAttach` |
| `d-space-self.html` | 2026-11-27 真实登录态 `space.php`（已脱敏为 `testuser`/`uid=1`） | 本人空间资料、在线时长（总计/本月/升级剩余）、积分、信用评价、IP 已脱敏 |
| `d-space-141634.html` | 2026-11-27 真实登录态 `space.php?uid=141634`（已脱敏） | 他人空间资料、发帖数级别/星标、每日均帖、页面访问量、信用评价、搜索帖子入口 |
| `d-user-threads-141634.html` | 2026-11-27 真实登录态 `search.php?srchuid=141634`（已脱敏） | 用户主题搜索结果表、精华/图片标记、版块名与 `searchid` 分页 |
| `d-favorites-thread.html` | 2026-12-08 真实登录态 `my.php?item=favorites&type=thread`（已脱敏） | 主题收藏列表（75 条）、`delete[]` / `favsubmit` 删除表单、版块链接、末回与 5 页分页 |
| `d-my-threads.html` | 2026-12-11 真实登录态 `my.php?item=threads`（已脱敏） | 我的主题列表、状态列与末回信息（含 `filter` 选择框） |
| `d-my-posts.html` | 2026-12-11 真实登录态 `my.php?item=posts`（已脱敏） | 我的回复列表（58 条双行 `<tr>`、`redirect.php?goto=findpost&pid=...&ptid=...`、版块/状态/回复时间与 `th.lighttxt` 正文摘录） |
| `d-search-form.html` | 2026-12-10 真实登录态 `GET search.php`（已脱敏） | 4D4Y 搜索表单、`formhash`、`srchtype`、作者/主题范围/时间/排序与多选版块 `srchfid[]` 目录 |
| `d-search-results-p1.html` / `d-search-results-p2.html` | 登录态提交 GBK「键盘」并跟随真实 HTTP 302、下一页 GET；保留每页前两行 DOM，改写标题、作者、ID、计数与日期 | 离线验证两页身份不同、主题跳转与下一页解析；样本中的数字不代表线上统计 |
| `d-search-title-results.html` | 2026-12-10 真实登录态 `search.php` 标题检索 `"Apple"`（已脱敏） | 48 条标题结果表、8585 命中计数与 1000 上限提示、`srchfid%5B0%5D=all` GET 分页（20 页） |
| `d-search-fid6-cn.html` | 2026-12-10 真实登录态 `search.php` GBK 中文 `"出"` + `srchfid[]=6` + 30 天（已脱敏） | Buy & Sell 单版过滤 50 条、`<em style="color:red;">` 关键词高亮与交易信号标题 |
| `d-search-fulltext-cn.html` | 2026-12-10 真实登录态 `search.php` 全文检索 `"咖啡机"`（`srchtype=fulltext`，已脱敏） | 50 条 `div.sp_list` 卡片、`gotopost.php?pid=...` 精确楼层链接、高亮正文摘要 `div.sp_content` 与 `div.sp_theard` 元信息 |
| `d-search-empty.html` | 2026-12-10 真实登录态 `search.php` 无命中检索（已脱敏） | 空表格 `<th>对不起，没有找到匹配结果。</th>` 与无数字计数 `<h1>` |
| `logging.html` | 2026-12-23 未登录 `GET logging.php?action=login`（已脱敏） | 登录表单、`formhash`、8 项 `select#questionid`（含 `7` 驾驶执照的最后四位数字）；`sid` 与会话参数已清除 |
| `login-result.html` | `research/site/login-result.html` | 登录成功结果 |
| `login-failed.xml` | 2026-12-23 未登录 `POST loginsubmit=yes&inajax=1`（不存在用户名，已脱敏） | 失败提示「登录失败，您还可以尝试 4 次」；不泄露账号或密码 |
| `login-seccode.xml` | 2026-12-23 `GET logging.php?action=seccode`（已脱敏） | 登录图形验证码片段：`seccodeverify_logging`、刷新脚本与校验文案 |
| `cloudflare-challenge.html` | 2026-12-23 `GET https://www.4d4y.com/forum/`，桌面 Chrome UA + 浏览器 Accept 头，HTTP 403、`Cf-Mitigated: challenge`（UTF-8，已脱敏） | 真实 Cloudflare 托管质询页：`Just a moment...`、`cf_chl_opt`、`challenges.cloudflare.com`；挑战令牌与 nonce 已替换为 `SCRUBBED` |

### 登录失败与人机校验触发条件（2026-12-23 实测）

Discuz! 7.2 按来源 IP 在 `failedlogins` 表累计登录失败，15 分钟窗口内有效：`logincheck()` 首次记录并返回剩余尝试次数，`loginfailed()` 在每次失败后递增。4D4Y 实测同一 IP 连续失败后依次返回「还可以尝试 4 / 3 / 2 / 1 次」；登录页在 4 次失败后仍未渲染图形验证码，说明站点的「用户登录验证码」开关未启用，但失败计数与最终冷静期仍生效（源码阈值为累计 5 次后 `login_strike`，15 分钟后自动清除）。

若站点启用登录验证码（`seccodestatus & 2` 且 `seccodedata.loginfailedcount` 命中），登录页会在 `div#seccodelayer` 输出 `seccodeverify` 或 `logging.php?action=seccode` 脚本；客户端检测到该标记或响应出现验证码文案时抛出 `ChallengeRequiredException`，绝不尝试绕过。Cloudflare 质询同样按 `cf_chl_opt` / `challenges.cloudflare.com` 识别；2026-12-23 已复现真实托管质询并固化为 `cloudflare-challenge.html`（403、`Cf-Mitigated: challenge`）。`login-seccode.xml` 为真实片段，不伪造完整验证码页面；`login-strike.xml` 未抓取，冷静期响应由单元测试覆盖。

由仓库根目录运行：

```sh
dart run tool/scrub_fixture.dart --root "$PWD"
dart run tool/scrub_fixture.dart --verify --root "$PWD"
```

脚本从 `div#umenu` 动态识别当前登录身份，替换用户名、uid、formhash 和附件下载 token；验证结构计数及敏感值残留。基准值见 `docs/plan.md` §1.3，脱敏不得改变这些解析结果。附件 token 使用 `SCRUBBED`，formhash 使用 `00000000`，当前登录用户使用 `testuser` / uid `1`；其他作者的公开论坛名称和 ID 保留，以免破坏样本基准。

`login-result.html` 只包含成功样本。登录失败、Cloudflare 质询、投票等尚未抓取的边界由手写单元测试覆盖，不能伪造为真实抓取样本。

## 2026-12-16 提醒与私信

真实 GBK 响应的最小 DOM 节选，按原请求顺序回放。账号、正文、标识及时间为替代值，删去头像资源、删除操作、好友候选和无关页面结构。请勿执行脚本或在线提交表单。列表只截取前三行以内。

| 样本 | 请求与证据 |
|---|---|
| `d-prompt-home-new.html` | `index.php` 与普通版块页的菜单一致。私人消息 2，帖子消息 0 |
| `d-pm-new.html` | `pm.php?filter=newpm` 首次响应仍带 2，两名联系人均有 NEW |
| `d-prompt-home-cleared.html` | 紧随其后的首页菜单为 0，此时尚未查看任一会话 |
| `d-notice-threads-empty.html` | `notice.php?filter=threads` 返回“暂无数据”，旧空态，非本次打开后的响应 |
| `d-pm-private.html` | `pm.php?filter=privatepm` 仍有两行 NEW，其余历史行只保留一行 |
| `d-pm-view-unread.html` | 跟随第一行 `.to`，会话内出现 `a[name=new]`、日期范围与快速回复表单 |
| `d-pm-send.xml` | 回复表单 action 追加 `&inajax=1`，GBK 表单 POST 一次。XML 的 CDATA 包含 `li.self` 与脚本 |
| `d-pm-view-sent.html` | `pm.php?uid=2&daterange=5` 回读双方发言。自己发送的行仍可带 NEW |
| `d-pm-private-after.html` | 再取私人消息，第二行仍带 NEW，第一行预览仍为对方来信 |
| `d-pm-compose.html` | `pm.php?action=new&uid=2` 指定成员新建表单，仅采集 GET，未提交 |

[离线证据测试](../message_fixtures_test.dart)校验上述关键状态。[校验工具](../../../../tool/scrub_fixture.dart)按 SHA-256 限定已审核的 17 份文件，新增样本须逐项复核正文和标识后再登记。

### 排版与图片补采

2026-12-16 补全 `d-pm-compose.html` 的新建工具栏，新增 `d-pm-rich.html`，复用历史页脱敏外壳并保留真实快速回复工具栏和排版回读片段。给获准的测试联系人发出一条消息，使用论坛自有的小图标网址，未上传本地文件。发送回执与再次读取会话的正文结构一致，已替换正文开头、链接、图片地址及身份等，删除外部脚本。图标按钮只插入 BBCode。保留字面量删除线作为反例。严禁执行页面脚本或联网抓图。

### 关注主题回帖 · 2026-12-16

登录后按下表顺序 GET。只读取列表，不访问目标楼层，不取消关注。替换身份、标题、日期、时间及 tid/pid，去除图片地址和操作脚本，保留动作文字。清零后的菜单和已有样本一致。以下是一次观测，远端保留期限未知。

| 顺序 | GBK 样本 | 请求和状态 |
|---|---|---|
| 1 | `d-prompt-home-reply.html` | `index.php`，私人消息 0，帖子消息 1 |
| 2 | `d-notice-threads-new.html` | `notice.php?filter=threads`，页头和分类仍为 1，单行 NEW，标题与查看指向同一个回复 |
| 3 | `d-prompt-home-cleared.html` | `index.php`，帖子消息已为 0，复用已有样本 |
| 4 | `d-notice-threads-read.html` | `notice.php?filter=threads&page=1`，同一行仍在，NEW 消失 |

[DOM 证据](../message_fixtures_test.dart)和[适配器测试](../inbox_test.dart)分别检查原菜单、标志、解析字段、去重与跳转目标。模拟远端移除时可额外返回 `d-notice-threads-empty.html`，这一步属于合成情境。

### 系统消息与本人帖子的答复 · 2026-12-25

登录后在浏览器打开并保存，前两份是页面 DOM，第三份是响应源码。改写为最小 GBK 节选，替换账号、标题、正文和 uid/tid/pid，保留原有的标签层级、未转义的 `&` 和空的 `<ins>`，去除扩展脚本与 formhash。

| 样本 | 请求和状态 |
|---|---|
| `d-prompt-fid2-system.html` | 版块页菜单，系统消息 1，其余为 0 |
| `d-notice-system-new.html` | `notice.php?filter=systempm`，分类仍为 1，单行 `.f_manage`“设置高亮”，没有 NEW 图标 |
| `d-notice-all.html` | 随后的 `notice.php`，系统消息已为 0。同页含 `.f_reply`、`.f_quote`、`.f_manage` 各一行 |

只见过“设置高亮”一种系统消息。[适配器测试](../inbox_test.dart)中带理由和没有主题链接的行属于合成情境。`.f_reply` 与 `.f_quote` 取自“全部”页，尚未单独保存含这两类行的 `filter=threads` 页面。
