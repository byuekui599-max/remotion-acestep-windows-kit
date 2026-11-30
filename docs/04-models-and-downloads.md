# 04 · 模型下载：镜像、分块、校验（本项目最贵的一课）

> 这一章是整个仓库最重要的部分。**「下载慢」不是最大的问题，「并发下载把文件写坏」才是。**
> 我们为此浪费了两轮 12 GB 下载，最终靠「逐张量 NaN 检查」定位。

## 1. 权重清单（ACE-Step/Ace-Step1.5）

| 路径 | 字节数 |
|---|---|
| `acestep-v15-turbo/model.safetensors` | 4,787,825,604 |
| `acestep-5Hz-lm-1.7B/model.safetensors` | 3,708,521,528 |
| `Qwen3-Embedding-0.6B/model.safetensors` | 1,191,586,416 |
| `vae/diffusion_pytorch_model.safetensors` | 337,431,388 |
| `acestep-v15-turbo/silence_latent.pt` | 3,841,215 |
| 其余 24 个为 tokenizer / config / README（合计约 40 MB） | — |
| **合计** | **约 9.4 GiB（12.07 GB 落盘）** |

可用 CLI 直接获取清单：

```bash
curl "https://www.modelscope.cn/api/v1/models/ACE-Step/Ace-Step1.5/repo/files?Revision=master&Recursive=true"
```

或者让脚本生成带精确字节数的下载计划（推荐，避免手抄出错）：

```bash
python scripts/make_plan.py --repo ACE-Step/Ace-Step1.5 --buckets 3 --out plan.json
# 29 files, 10092103888 bytes (9.40 GiB)
#   bucket 0:   1 files, 4.46 GiB
#   bucket 1:   1 files, 3.45 GiB
#   bucket 2:  27 files, 1.49 GiB
```

## 2. 镜像参考

| 源 | 可达 | 速度 | 用途 |
|---|---|---|---|
| `huggingface.co` | ❌ | — | 直连完全不通 |
| `hf-mirror.com`（`ACE-Music/Ace-Step1.5`） | ✅ | 4.55 MB/s（单流） | 大文件首选；注意组织已从 `ACE-Step` 改名为 `ACE-Music` |
| `www.modelscope.cn/.../resolve/master/...` | ✅ | 0.7–6 MB/s 波动 | 备选；SDK 走它会慢（实测 54 kB/s） |
| `codeload.github.com` | ✅ | 2.9 MB/s | 源码 |
| `github.com` / `raw.githubusercontent.com` | ❌/极慢 | — | 不可用 |
| `mirrors.nju.edu.cn/pytorch/whl/cu128` | ✅ | 4.37 MB/s | torch |

`hf-mirror.com` 的 `resolve` 会 302 到 `cas-bridge.xethub.hf.co`（Xet 存储），支持 Range，适合分块。

## 3. 分块下载器

三个脚本配合，职责单一：

```powershell
# 单个区间（可并发启动多个，但每个区间必须唯一）
.\scripts\dl_chunk.ps1 -Url $url -Start 0 -End 1593111347 -Out D:\ckpt\c1.part
# 整个清单（串行，已存在且大小正确则跳过）
.\scripts\dl_bucket.ps1 -Bucket 0 -Base "https://hf-mirror.com/ACE-Music/Ace-Step1.5/resolve/main/"
# 合并并校验总字节数
.\scripts\merge_parts.ps1 -Parts c1.part,c2.part,c3.part -Out model.safetensors -ExpectedSize 4787825604
```

`dl_chunk.ps1` 的核心是这一行，**注意不要加 `-C -`**：

```powershell
curl.exe -sS -L --connect-timeout 20 --speed-limit 20480 --speed-time 60 `
  --max-time 10800 --retry 5 --retry-delay 2 --retry-all-errors `
  -r "$Start-$End" -o $Out $Url
```

- `--speed-limit 20480 --speed-time 60`：60 秒低于 20 KB/s 就判死重试，避免"假活着"的僵尸连接
- `-r` 与 `-C -` **互斥**，同时出现直接报 `--continue-at is mutually exclusive with --range`

## 4. 事故复盘：并发写坏权重

### 现象

1. 下载完成后推理报 `RuntimeError: Generation produced NaN or Inf latents (nan=16000)`
2. 换 DiT-only 仍 NaN；再查文本编码器，`AutoModel` 输出 **全 NaN**，且换成 fp16 / fp32 / CPU 都 NaN
3. 用 `safetensors` 直接读权重，发现 **Qwen3 310 个张量里 125 个含 NaN**（如 `layers.17.self_attn.v_proj.weight` 593 个 NaN）

### 根因

当时同时跑了三个下载器（ModelScope SDK、curl 分桶、Python 线程池），都往**同一批路径**写。最终文件**大小**与清单一致，但字节是交错的——safetensors 头部能解析、张量能加载，只是内容错位成 NaN。

### 判据：先验大小，再验内容

```powershell
# 1) 大小必须与清单完全相等（不是"接近"）
$expect = @{
  'acestep-v15-turbo/model.safetensors'        = 4787825604
  'acestep-5Hz-lm-1.7B/model.safetensors'      = 3708521528
  'Qwen3-Embedding-0.6B/model.safetensors'     = 1191586416
  'vae/diffusion_pytorch_model.safetensors'    = 337431388
}
foreach ($k in $expect.Keys) {
  $p = Join-Path $ckpt $k
  if (-not (Test-Path $p)) { "MISSING $k"; continue }
  $len = (Get-Item $p).Length
  if ($len -ne $expect[$k]) { "BAD SIZE $k $len != $($expect[$k])" }
}
```

```python
# 2) 逐张量 NaN 检查（30 秒，能救回 12 GB 的返工）
from safetensors.torch import load_file
import torch, sys
p = sys.argv[1]
sd = load_file(p, device="cpu")
bad = [(k, int(torch.isnan(v).sum())) for k, v in sd.items()
       if v.is_floating_point() and torch.isnan(v).any()]
print(f"{p}: tensors={len(sd)} nan_tensors={len(bad)}", bad[:3])
```

本次结果：turbo `0/677` ✅、vae `0/365` ✅、Qwen3 `125/310` ❌、LM-1.7B `5/310` ❌ → 只重下两个坏文件即可。

### 修复流程

1. 停掉**所有**写这些路径的进程
2. 删除尺寸不符或 NaN 的文件
3. 每个文件 2–3 个区间分块，**每块一个独立进程、写到独立 `.part`**
4. 合并 → 校验总字节 → 逐张量 NaN 检查
5. 再跑推理

## 5. 五条铁律

1. **一个文件只能有一个写者。** 想加速就切区间，不要多进程写同一个文件。
2. **只信字节数，不信"进度条 100%"。** 损坏文件的 size 往往是"对的"或"偏大的"。
3. **大小完全相等才算下载完成**，`-le`/`-ge` 判断是事故源头。
4. **下完立刻做内容校验**（safetensors NaN / 哈希），别等推理报错才回头查。
5. **记录源与修订。** 同一模型在 HF 与 ModelScope 可能是不同 revision，混源会得到"能加载但算不对"的文件。

## 6. 关于"每次都重新下载 12 GB"

`acestep/model_downloader.py` 里：

```python
MAIN_MODEL_COMPONENTS = [
    "acestep-v15-turbo",      # DiT
    "vae",
    "Qwen3-Embedding-0.6B",
    "acestep-5Hz-lm-1.7B",    # ← 默认语言模型也算"必备组件"
]
```

`check_main_model_exists()` 要求四个目录**都有权重文件**才返回 True；只要缺一个（例如你为了省 3.5 GB 删掉了 1.7B），`initialize_service()` 就会重新拉整个主仓库 29 个文件。

- 想彻底避免：保留 1.7B（3.5 GB）占位；或把 `ACESTEP_CHECKPOINTS_DIR` 指到共享目录。
- 想省空间：删 1.7B 就要接受"下次运行补一次"的下载成本。
