"""Prepare a private forum capture for review. Offline, requires jieba==0.42.1.

Run on a trusted machine. The output still needs review before its SHA-256
can be registered. No names, source IDs or mapping files are logged.
"""

import argparse
import collections
from datetime import datetime, timezone
import functools
import gzip
import hashlib
import hmac
import io
import json
from pathlib import Path
import re
import unicodedata

import jieba
import jieba.posseg

# Only common, non-proper Chinese words from independent discussions and
# explicitly recognized product/transaction vocabulary can leave the input.
# Never use the tokenizer's unknown-word inference for names.
CATEGORIES = set(
    "其他好玩的 手机 各类配件 笔记本电脑 无线产品 掌上电脑 数码相机、摄像机 MP3随身听 站务".split()
)
PRODUCTS = set("""
agent ai air airplay airpods amd android anthropic api apk app apple applecare asus audi
bug camera carplay chatgpt chrome claude cli cloudflare cm code codex coding cpu ddr4
ddr5 deepseek diy eink epub esim flash gb gemini github google gpt gpu gta6 hdmi hdr
hifi imac intel ios ipad ipados iphone iptv kg kindle lcd led link linux lite mac
macbook macmini macos magic mate matepad max mb mbps mcp mesh mini moto mp3 mp4 music
nas nfc note oled openai openwrt oppo pad pc pdf pico pixel plus pro promax ps ps5 qwen
qwen4 ram reader rmb ryzen screen se sim skill sony ssd studio surface switch tailscale
tb thinkpad tplink tv typec ui ultra usb usb4 vivo vps watch wifi win win10 win11
windows wireguard workbuddy xbox youtube 三星 下载 不包 个人 主机 主板 二手 二手机 交易 京东 代码 代购 价格 价钱 任天堂
会员 保修 保护壳 充值 充电 充电器 充电宝 全新 内存 内屏 出售 出掉 到付 到手 功能 包邮 升级 华为 华硕 单出 卡片 即出 原装 双卡 发票 台式机 同城 回复
固态 国行 地区 型号 处理器 备份 备用 备用机 外屏 多余 套装 套餐 存储 存储卡 安卓 安装 实测 宽带 小米 屏保 屏幕 已出 已售 带宽 平板 微信 微软 快递
成交 成交价 成色 手机 手表 打包 投影 拆封 拆机 拍照 换机 推荐 摄像头 摄影 故障 数据 整套 无修 无拆 日版 明盘 显卡 显示 显示器 本地 机械 机身 正品
求购 淘宝 港版 游戏 照片 照相 物流 电信 电池 电源 电脑 电视 电量 盒子 直邮 相机 硬件 硬盘 磨损 移动 笔记本 系统 索尼 续航 维修 网络 美版 翻新 耳塞
耳机 联想 联通 自提 自用 苹果 荣耀 蓝牙 视频 订阅 议价 论坛 试用 谷歌 账号 贴膜 路由器 软件 运费 配件 键盘 镜头 闲置 闲鱼 降噪 面交 音乐 音响 音箱
顺丰 预算 预订 香港版 鼠标
""".split())
SINGLE = set("""
的了是我你他她它们不没也都和在有很就这那啊吧呢呀吗嘛哦哈嗯啦哎谁哪啥多大太更最少比还
要想会能可得看把做说让买卖收出求换改加减用好坏差贵便宜挺强弱高低小快慢新旧真假对错先
后再才已又上下来去到前左右从里外着跟为给被但而将如及与等或只并过开关完无点个确需请问
听见帮懂顶试搞搜写找装送跑刷退发图贴玩充拍挂拿吃花带卡机屏车电钱元块单套版包邮值刚放
时全打像走算成内事地同天家网靠信按闲难鱼叫纯之话长音分手自线起倒书以回弄爱进码配双黑
价早未盘怕白转仅动变管约力口查正重省代占原活久些台学拼提量由端飞头接极楼满超保修推破
路受子忘留远字敢次群翻却句向壳封扔条槽登讲货越锁停入坐心抓指生则拆涨至谱顺插整流硬读
跳乱刀初化吐忙感戴标歌洗稳系通造降乐付传区因圈性报据控搭猫蛮赞软门住冲剧名定平排板测
经亏位体均坑坛库店文烂盖解边近交亮作冷品存热盒离笑级缺
""".replace("\n", ""))
URL = re.compile(
    r"(?i)(?:[a-z][a-z0-9+.-]*://|www\.|[a-z0-9._%+-]+@|[a-z0-9.-]+\.(?:com|cn|net|org|io|cc)\b)\S*"
)
CONTACT = re.compile(
    r"(?i)(?:@|联系(?:我|方式)|电话[:号码]|手机(?:号|号码)|加我|微信[:号同]|"
    r"微[信星][同搜]|[v微][x信][:号]|扣扣|qq[:号]|收货地址|邮编|邮箱|身份证|"
    r"密码|口令|验证码|邀请码|群号|小区|街道|路\d+号|门牌|\d{5,})"
)
WORD = re.compile(r"[\u4e00-\u9fff]{2,5}")
PUNCT = set("。！？!?，,、：:；;（）()《》“”")
# Only retain short numbers coupled to a recognized unit or product line.
# A bare number, an address and a phone number are never model identifiers.
SPEC = re.compile(
    r"(?<![a-z0-9])((?:¥[ ]?[0-9]{2,4}|[0-9]{2,4}(?:元|块|包邮|顺丰|rmb)|"
    r"[0-9]{1,4}(?:gb|tb|mb|hz|寸|瓦|英寸|g|t|w)|"
    r"(?:iphone|ipad|ios|ps|ddr|macos|pixel|mate|magic|小米|苹果|锐龙|酷睿|荣耀)"
    r"[ ]?[0-9]{1,3}(?:pro|plus|max|ultra|mini)?|[im][1-9]))(?![a-z0-9])"
)
HIDE = "…"
HALF_HOUR = 1_800_000
DAY = 86_400_000


def normalized(s):
    return unicodedata.normalize("NFKC", s).casefold()


def blocks(items):
    for block in items:
        yield block
        if block[0] == "quote":
            yield from blocks(block[1])


def text_runs(content):
    # A quote is not another independent use of the same words.
    for block in content["b"]:
        if block[0] == "p":
            for span in block[1]:
                if isinstance(span, str):
                    yield span
                elif span[0] == "t":
                    yield span[1]


def vocabulary(threads):
    users = collections.defaultdict(set)
    topics = collections.defaultdict(set)
    for t in threads:
        m = t["meta"]
        texts = [(m["authorId"], m["title"])]
        for post in t["posts"]:
            texts.extend((post["uid"], s) for s in text_runs(post["content"]))
        for uid, text in texts:
            for word, tag in jieba.posseg.cut(URL.sub(" ", normalized(text)), HMM=False):
                if WORD.fullmatch(word) and not tag.startswith(
                    ("nr", "ns", "nt", "nz", "x", "m")
                ):
                    users[word].add(uid)
                    topics[word].add(m["id"])
    return PRODUCTS | {
        w
        for w in users
        if len(topics[w]) >= 2 and (len(users[w]) >= 3 or jieba.dt.FREQ.get(w, 0) >= 100)
    }


def at_slot(ms):
    return ms // HALF_HOUR * HALF_HOUR


class Scrubber:
    def __init__(self, doc, key):
        # Rank opaque pseudonyms separately for each private capture. Only
        # pseudonyms are serialized. Never include the source hash or a map.
        self.key = key
        threads = doc["threads"]
        self.allowed = vocabulary(threads)
        self.names = {}
        self.authors = {}
        self.tids = set()
        self.pids = set()
        extra_names = set()
        for t in threads:
            m = t["meta"]
            self.tids.add(m["id"])
            self.names[normalized(m["authorName"])] = m["authorId"]
            for p in t["posts"]:
                self.names[normalized(p["name"])] = p["uid"]
                self.authors[p["id"]] = p["uid"]
                for b in blocks(p["content"]["b"]):
                    if b[0] == "quote" and len(b) == 3:
                        self.pids.add(b[2].get("p"))
                        self.tids.add(b[2].get("tid"))
                        extra_names.add(b[2].get("n"))
                    if b[0] == "p":
                        for i in b[1]:
                            if isinstance(i, list) and i[0] == "ref":
                                self.pids.add(i[1])
                                if len(i) > 3:
                                    extra_names.add(i[3])
                                if len(i) > 4:
                                    self.tids.add(i[4])
        for name in extra_names:
            if name:
                self.names.setdefault(normalized(name), "outside:" + normalized(name))
        self.allowed.update(SINGLE)
        self.allowed -= self.names.keys()
        self.aliases = self.rank(
            set(self.names.values()) | set(self.authors.values()), 810000000
        )
        self.tids = self.rank(self.tids - {None}, 820000000)
        # The store uses numeric PIDs as sort keys. Preserve the real floor
        # order within a thread, not a sortable global copy of the site IDs.
        ids = [
            p["id"]
            for t in sorted(threads, key=lambda t: self.tids[t["meta"]["id"]])
            for p in t["posts"]
        ]
        ids += sorted(self.pids - set(ids) - {None}, key=self.digest)
        self.pids = {pid: str(830000001 + n) for n, pid in enumerate(ids)}
        patterns = sorted((w for w in self.names if len(w) >= 2), key=lambda w: (-len(w), w))
        self.handles = re.compile("|".join(map(re.escape, patterns)))

    def digest(self, value):
        return hmac.digest(self.key, value.encode(), "sha256")

    def rank(self, ids, base):
        return {v: str(base + n + 1) for n, v in enumerate(sorted(ids, key=self.digest))}

    def alias(self, uid):
        return "成员" + self.aliases[uid][-5:]

    def reference_name(self, pid, name):
        uid = self.authors.get(pid) or self.names.get(normalized(name or ""))
        return self.alias(uid) if uid else None

    @functools.lru_cache(maxsize=32768)
    def text(self, value):
        # Extract ordered vocabulary fragments, without inventing replacement
        # sentences. Ellipses denote omissions and dots separate long runs.
        value = URL.sub(HIDE, normalized(value))
        value = self.handles.sub(HIDE, value)
        if CONTACT.search(re.sub(r"\s", "", value)):
            return HIDE
        out = []
        run = 0
        tokens = []
        for n, part in enumerate(SPEC.split(value)):
            if n % 2:
                tokens.append(part)
            else:
                tokens.extend(jieba.cut(part, HMM=False))
        for item in tokens:
            if item.isspace():
                item = " "
            elif item not in self.allowed and item not in PUNCT and not SPEC.fullmatch(item):
                item = HIDE
            if item == HIDE:
                run = 0
            elif run + len(item) > 10:
                out.append(" · ")
                run = 0
            run += len(item) if item != HIDE else 0
            out.append(item)
        text = re.sub(r"…(?:[ …]*…)?", HIDE, "".join(out))
        text = re.sub(" +", " ", text).strip()
        return text if re.search(r"[\u4e00-\u9fffa-z0-9]", text) else HIDE

    def inline(self, span, path):
        if isinstance(span, str):
            return self.text(span)
        kind = span[0]
        if kind == "t":
            attrs = span[3] if len(span) > 3 else {}
            style = {k: attrs[k] for k in ("s", "c") if k in attrs}
            if "h" in attrs:
                style["h"] = "https://offline.invalid/link/" + path
            return ["t", self.text(span[1]), span[2], style]
        if kind == "ref":
            pid, _, name, tid = (span[1:] + [None] * 4)[:4]
            alias = self.reference_name(pid, name)
            return ["ref", self.pids[pid], alias or "引用", alias, self.tids.get(tid)]
        if kind == "e":
            return ["e", "表情"]
        raise ValueError("Unreviewed inline type")

    def content(self, items, prefix):
        for n, b in enumerate(items):
            path = prefix + "-" + str(n)
            kind = b[0]
            if kind == "p":
                spans = [self.inline(i, path + "-" + str(j)) for j, i in enumerate(b[1])]
                yield ["p", spans]
            elif kind == "quote":
                src = b[2] if len(b) > 2 else {}
                attrs = {}
                if "p" in src:
                    attrs["p"] = self.pids[src["p"]]
                if "tid" in src:
                    attrs["tid"] = self.tids[src["tid"]]
                name = self.reference_name(src.get("p"), src.get("n"))
                if name:
                    attrs["n"] = name
                yield ["quote", list(self.content(b[1], path)), attrs]
            elif kind == "img":
                yield ["img", "https://offline.invalid/image/" + path]
            elif kind == "embed":
                yield ["embed", b[1], "https://offline.invalid/embed/" + path]
            elif kind == "file":
                yield ["file", path, "附件"]
            elif kind == "note":
                yield ["note", b[1], HIDE]
            elif kind == "x":
                yield ["x", "redacted", HIDE]
            elif kind == "code":
                yield ["code", HIDE]
            else:
                raise ValueError("Unreviewed block type")

    def thread(self, t, first_day):
        m = t["meta"]
        tid = self.tids[m["id"]]
        posts = []
        for p in t["posts"]:
            pid = self.pids[p["id"]]
            row = {
                "id": pid,
                "page": p["page"],
                "floor": p["floor"],
                "name": self.alias(p["uid"]),
                "uid": self.aliases[p["uid"]],
                "time": at_slot(p["time"]),
                "content": {"v": 1, "b": list(self.content(p["content"]["b"], pid))},
            }
            if "edited" in p:
                row["edited"] = at_slot(p["edited"])
            posts.append(row)
        title = self.text(m["title"])
        created = m["createdDateMs"]
        if created < first_day:
            month = datetime.fromtimestamp(created / 1000, timezone.utc).replace(day=1)
            created = int(month.timestamp()) * 1000
        meta = {
            "id": tid,
            "boardId": m["boardId"],
            "title": "〔" + tid[-4:] + "〕" + title,
            "authorId": self.aliases[m["authorId"]],
            "authorName": self.alias(m["authorId"]),
            "createdDateMs": created,
            "replyCount": posts[-1]["floor"] - 1,
            "viewCount": m["viewCount"] // 100 * 100,
            "lastPostAtMs": posts[-1]["time"],
            "lastPosterName": posts[-1]["name"],
        }
        if m.get("typeLabel") in CATEGORIES:
            meta["typeLabel"] = m["typeLabel"]
            if title == HIDE:
                meta["title"] = "〔" + tid[-4:] + "〕" + m["typeLabel"] + HIDE
        for flag in ("isSticky", "hasImage", "hasAttachment", "isDigest"):
            if m.get(flag):
                meta[flag] = True
        if "tradeSignal" in m:
            signal = m["tradeSignal"]
            meta["tradeSignal"] = {
                k: signal[k] for k in ("kind", "isFreeShipping") if k in signal
            }
            price = signal.get("priceText", "")
            if re.fullmatch(r"¥[0-9]{2,4}", price):
                meta["tradeSignal"]["priceText"] = price
        return {"meta": meta, "posts": posts}


def render(data):
    doc = json.loads(gzip.decompress(data))
    if doc["format"] != "4d4y-snapshot-v1" or "privacy" in doc:
        raise ValueError("Expected a private v1 forum snapshot")
    scrub = Scrubber(doc, hashlib.sha256(data).digest())
    start = datetime.fromisoformat(doc["fromUtc"].replace("Z", "+00:00"))
    first_day = (int(start.timestamp()) + 8 * 3600) // 86400 * DAY
    result = {k: doc[k] for k in ("format", "fromUtc", "untilUtc")}
    result["privacy"] = "terms-v1"
    result["threads"] = sorted(
        (scrub.thread(t, first_day) for t in doc["threads"]), key=lambda t: t["meta"]["id"]
    )
    output = io.BytesIO()
    with gzip.GzipFile(fileobj=output, mode="wb", mtime=0, filename="") as stream:
        stream.write(json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode())
    return output.getvalue()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if jieba.__version__ != "0.42.1":
        parser.error("Expected jieba 0.42.1 for the reviewed segmentation")
    data = render(args.source.read_bytes())
    with args.output.open("xb") as target:
        target.write(data)
    print("SHA-256", hashlib.sha256(data).hexdigest())
