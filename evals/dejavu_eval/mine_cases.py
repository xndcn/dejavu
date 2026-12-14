"""Heuristic candidate mining. Never prints forum text or labels a case as gold."""

import argparse
from collections import defaultdict
from datetime import datetime, timezone
import gzip
import json
import os
from pathlib import Path
import re
import yaml

from . import LAB, guard, safe


def body(post):
    def text(node):
        if isinstance(node, str):
            return node
        if isinstance(node, list):
            if node and node[0] in ("img", "quote", "file", "video"):
                return ""
            return (
                "".join(
                    text(part) for part in node[1:] if isinstance(part, (list, str))
                )
                if node
                and isinstance(node[0], str)
                and node[0] in ("p", "b", "i", "t", "code", "list")
                else "".join(map(text, node))
            )
        return ""

    return text(post["content"]["b"])


# These are candidate prices, not verified transactions. Avoid model numbers
# and phone-like strings. A person must check currency, units and condition.
def price_candidates(text):
    pattern = r"(?:(?:售价|明盘|价格|到手|打包|包邮|标价|实付|￥|¥)\s*[:：]?\s*(\d{2,5})(?!\d)|(?<!\d)(\d{2,5})\s*(?:元|块|包邮|到付|出))"
    return sorted({int(a or b) for a, b in re.findall(pattern, text)})


def mine(topics):
    bins = defaultdict(list)
    trades = defaultdict(list)
    members = defaultdict(list)
    days = sorted(
        {
            datetime.fromtimestamp(p["time"] / 1000, timezone.utc).date()
            for t in topics
            for p in t["posts"]
        }
    )
    for t in topics:
        meta = t["meta"]
        posts = t["posts"]
        lines = [body(p) for p in posts]
        tid = meta["id"]

        def put(tag, score, floors=()):
            if score:
                bins[tag].append(
                    dict(score=score, tid=tid, floors=list(floors), selected=False)
                )

        op = [
            p["floor"]
            for p, line in zip(posts, lines)
            if p["uid"] == meta["authorId"]
            and p["floor"] > 1
            and re.search(
                "更新|最后|改成|决定|放弃|补充|结果|解决|后来|还是买|不买|搞定|纠正|反转|已入|改了",
                line,
            )
        ]
        if posts[0]["floor"] == 1:
            put("reversal", len(op), op)
            put("long", len(posts))
        counter = [
            p["floor"]
            for p, line in zip(posts, lines)
            if re.search(
                "不赞成|不同意|并不|未必|反对|不对|不一定|恰恰|但是|没必要|不建议", line
            )
        ]
        if len(posts) >= 10 and 0 < len(counter) <= len(posts) / 3:
            put("minority", len(counter), counter)
        humor = [
            p["floor"]
            for p, line in zip(posts, lines)
            if re.search(
                "笑死|手动狗头|狗头|哈哈哈|反讽|开玩笑|段子|阴阳怪气|滑稽", line
            )
        ]
        put("irony", len(humor), humor)
        if posts[0]["floor"] > 1:
            put("partial", posts[0]["page"], [posts[0]["floor"]])
        images = [p["floor"] for p in posts if '"img"' in json.dumps(p["content"])]
        if images and sum(json.dumps(p["content"]).count('"img"') for p in posts) > 1:
            put("multi_image", len(images), images)
        if meta["boardId"] == "6":
            for item in set(
                re.findall(
                    r"iphone|ipad|mac\s*mini|macbook|airpods|显示器|路由器|固态|手表|耳机|相机|笔记本|充电器|小米|硬盘",
                    meta["title"].lower(),
                )
            ):
                quotes = price_candidates(
                    meta["title"]
                    + " "
                    + " ".join(
                        line
                        for p, line in zip(posts, lines)
                        if p["uid"] == meta["authorId"]
                    )
                )
                trades[item].append((tid, quotes))
        for p in posts:
            members[p["uid"]].append((tid, meta["boardId"], p["floor"]))
        for day, hour in ((d, h) for d in days for h in range(2, 13, 3)):
            window = datetime(day.year, day.month, day.day, hour, tzinfo=timezone.utc)
            ms = int(window.timestamp() * 1000)
            delta = [p["floor"] for p in posts if ms < p["time"] <= ms + 10800000]
            if delta and any(ms - 10800000 < p["time"] <= ms for p in posts):
                bins["delta"].append(
                    dict(
                        score=len(delta),
                        tid=tid,
                        atUtc=window.isoformat(),
                        floors=delta,
                        selected=False,
                    )
                )
    for item, offers in sorted(trades.items()):
        if len(offers) > 1:
            quoted = {tid: prices for tid, prices in offers if prices}
            numbers = [n for prices in quoted.values() for n in prices]
            spread = max(numbers) - min(numbers) if len(quoted) > 1 else None
            bins["price"].append(
                dict(
                    score=len(offers),
                    item=item,
                    tids=[t for t, _ in offers],
                    candidate_prices=quoted,
                    unverified_spread=spread,
                    selected=False,
                )
            )
    for uid, entries in members.items():
        if len({e[1] for e in entries}) > 1:
            bins["active"].append(dict(score=len(entries), uid=uid, selected=False))
        if len(entries) == 1:
            bins["sparse"].append(dict(score=1, uid=uid, selected=False))
    return {
        tag: sorted(rows, key=lambda r: -r["score"])[:30] for tag, rows in bins.items()
    }


def main():
    os.umask(0o077)
    p = argparse.ArgumentParser()
    p.add_argument("snapshot", type=Path)
    p.add_argument("--output", type=Path, default=LAB / "candidates.yaml")
    a = p.parse_args()
    dest = guard(a.output)
    with gzip.open(a.snapshot) as f:
        doc = json.load(f)
    if doc["format"] != "4d4y-snapshot-v1":
        p.error("Bad snapshot format")
    bins = mine(doc["threads"])
    with dest.open("x") as f:
        yaml.safe_dump(safe(bins), f, allow_unicode=True)
    print({k: len(v) for k, v in bins.items()})


if __name__ == "__main__":
    main()
