"""Aggregate only completed trials. Never include forum text in reports."""

import argparse
from collections import defaultdict
from copy import copy
from inspect_ai.log import read_eval_log
from . import guard, dump
from .import_verdicts import report


def tables(log):
    groups = defaultdict(list)
    for s in log.samples:
        groups[s.metadata["case"]["workflow"]].append(s)
    data = {"all": report(log)}
    for k, samples in sorted(groups.items()):
        sub = copy(log)
        sub.samples = samples
        data[k] = report(sub)
    return data


def percentage(x, n):
    return f"{x}/{n} ({x/n:.1%})" if n else "—"


def markdown(data):
    rows = [
        "# 工作流基线",
        "",
        "| 域 | 程序 | 盲审 | pass@k | pass^k | 引用支持 |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for key, r in data.items():
        counts = [(r[c], r["trials"]) for c in ("code", "judge")]
        counts += [(r[c], r["samples"]) for c in ("pass_at_k", "pass_all_k")]
        counts.append((r["supported"], r["citations"]))
        rows.append(
            "| " + key + " | " + " | ".join(percentage(*x) for x in counts) + " |"
        )
    rows += [
        "",
        f"k = {data['all']['epochs']}。只有程序和评审均通过才计作一次成功。引用按同一步内的不同引用计，未引证的回答不进入引用分母。",
        "",
        "## 失败分类",
        "",
    ]
    for k, n in data["all"]["failures"].items():
        rows.append(f"- {k} × {n}")
    rows += [
        "",
        "## 诊断方向",
        "",
        "类别是评审提出的待核验假设。程序单独否决的样本需要复查断言和原始轨迹。",
    ]
    for category, advice in {
        "code_bug": "先用快照复现失败步骤，区分程序校验器与服务输出错误，再检查截断、引用登记及缓存窗口。",
        "prompt_gap": "对缺失的证据边界、少数派和隐私约束做提示词双向换位实验。",
        "tool_ux": "检查工具回执中实际可引用的标签与页码，区分未同步、不可读、已缓存三种状态。",
        "model_limit": "逐条复核不受支持的结论，保持题目与时钟不变，对比模型和多次运行的稳定性。",
    }.items():
        if category in data["all"]["failures"]:
            rows.append(f"- {category}  {advice}")
    return "\n".join(rows) + "\n"


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("log")
    a = p.parse_args()
    f = guard(a.log)
    data = tables(read_eval_log(f))
    dump(f.with_suffix(".metrics.json"), data)
    f.with_suffix(".md").write_text(markdown(data))
    print(markdown(data))
