#!/usr/bin/env python
"""make_plan.py — 从 ModelScope 拉取仓库文件清单，生成分桶下载计划 plan.json。

用法：
    python make_plan.py --repo ACE-Step/Ace-Step1.5 --buckets 3 --out plan.json

输出 plan.json：
    [{"path": "acestep-v15-turbo/model.safetensors", "size": 4787825604, "bucket": 0}, ...]

为什么需要它：
    模型仓库有几十个文件（权重 + tokenizer + config），手工抄写大小极易出错；
    而"每个文件的精确字节数"是判断下载是否完整的唯一可靠依据（见 docs/04）。
"""

import argparse
import json
import sys
import urllib.request

API = "https://www.modelscope.cn/api/v1/models/{repo}/repo/files?Revision=master&Recursive=true"


def fetch(repo: str) -> list:
    url = API.format(repo=repo)
    req = urllib.request.Request(url, headers={"User-Agent": "make-plan/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    if payload.get("Code") != 200:
        raise SystemExit(f"API error: {payload.get('Message')}")
    files = payload["Data"]["Files"]
    return [f for f in files if f.get("Type") == "blob"]


def split_buckets(blobs: list, n: int) -> list:
    """贪心装箱：大文件先放，每次塞进当前总量最小的桶。"""
    order = sorted(blobs, key=lambda f: -int(f.get("Size") or 0))
    buckets = [[] for _ in range(n)]
    totals = [0] * n
    for f in order:
        i = totals.index(min(totals))
        buckets[i].append(f)
        totals[i] += int(f.get("Size") or 0)
    return buckets


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--repo", default="ACE-Step/Ace-Step1.5")
    ap.add_argument("--buckets", type=int, default=3)
    ap.add_argument("--out", default="plan.json")
    args = ap.parse_args()

    blobs = fetch(args.repo)
    if not blobs:
        raise SystemExit("no blob files returned")

    buckets = split_buckets(blobs, args.buckets)
    plan, total = [], 0
    for idx, items in enumerate(buckets):
        for f in items:
            size = int(f.get("Size") or 0)
            plan.append({"path": f["Path"], "size": size, "bucket": idx})
            total += size

    plan.sort(key=lambda x: (x["bucket"], x["path"]))
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(plan, fh, ensure_ascii=False, indent=2)

    print(f"{len(plan)} files, {total} bytes ({total / 1024 ** 3:.2f} GiB)")
    for idx in range(args.buckets):
        sub = [p for p in plan if p["bucket"] == idx]
        sub_total = sum(p["size"] for p in sub)
        print(f"  bucket {idx}: {len(sub):3d} files, {sub_total / 1024 ** 3:.2f} GiB")
    print(f"written: {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
