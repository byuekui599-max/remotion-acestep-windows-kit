# 03 · ACE-Step 1.5：环境、依赖与生成

ACE-Step 1.5 在 8 GB 显存的笔记本上是可以跑的（官方论文：DiT-only < 4 GB），关键是 **Python 版本、torch 的 CUDA 版本、以及 offload**。

## 1. 源码

不用 `git clone`（`github.com` 不通），直接拉 tarball：

```powershell
curl.exe -L --retry 5 -o E:\animime_tool\_dl\ACE-Step-1.5.tar.gz `
  https://codeload.github.com/ACE-Step/ACE-Step-1.5/tar.gz/refs/heads/main
# 8.4 MB，实测 2.9 MB/s
tar -xzf E:\animime_tool\_dl\ACE-Step-1.5.tar.gz -C E:\animime_tool\_dl
Move-Item E:\animime_tool\_dl\ACE-Step-1.5-main E:\animime_tool\ace-step
```

## 2. 虚拟环境

```powershell
& 'E:\animime_tool\python311\python.exe' -m venv E:\animime_tool\ace-step\.venv
& 'E:\animime_tool\ace-step\.venv\Scripts\python.exe' -m pip install -U pip `
  -i https://mirrors.aliyun.com/pypi/simple/
```

## 3. PyTorch cu128（关键）

RTX 50 系（Blackwell，`sm_120`）需要 **cu128** 构建，而 ACE-Step 的 `pyproject.toml` 正好锁 `torch==2.7.1+cu128`。官方源 `download.pytorch.org` 只有 ~0.2 MB/s，换南大镜像（实测 4.4 MB/s）：

```powershell
& '...\.venv\Scripts\python.exe' -m pip install `
  torch==2.7.1+cu128 torchvision==0.22.1+cu128 torchaudio==2.7.1+cu128 `
  --index-url https://mirrors.nju.edu.cn/pytorch/whl/cu128/
```

镜像可用性参考：

| 镜像 | 速度 |
|---|---|
| `mirrors.nju.edu.cn/pytorch/whl/cu128` | **4.37 MB/s** ✅ |
| `mirror.sjtu.edu.cn/pytorch-wheels/cu128` | 2.7 MB/s |
| `mirrors.aliyun.com/pytorch-wheels/cu128` | 0.87 MB/s |
| `mirrors.tuna.tsinghua.edu.cn/pytorch-wheels/cu128` | 404 |
| `download.pytorch.org/whl/cu128` | 0.2 MB/s |

验证：

```powershell
& '...\.venv\Scripts\python.exe' -c @"
import torch
print(torch.__version__, torch.version.cuda, torch.cuda.is_available())
print(torch.cuda.get_device_name(0))
print(torch.cuda.get_arch_list()[-6:])
"@
# 2.7.1+cu128 12.8 True / NVIDIA GPU name / [... 'sm_100', 'sm_120']
```

## 4. 依赖裁剪

`requirements.txt` 里有两类在国内装不上的东西：

1. `--extra-index-url https://download.pytorch.org/whl/cu128`（慢，torch 已经单独装好）
2. `flash-attn` 的 wheel 直链指向 GitHub Release（**完全下不到**）

做法是复制一份 `requirements-cn.txt`，删掉这两类，其余原样：

```powershell
Get-Content requirements.txt | Where-Object {
  $_ -notmatch '^--extra-index-url' -and $_ -notmatch 'flash[-_]attn'
} | Set-Content requirements-cn.txt -Encoding ASCII   # 注意：别用 UTF8（会写 BOM）
```

然后：

```powershell
& '...\python.exe' -m pip install -r requirements-cn.txt `
  -i https://mirrors.aliyun.com/pypi/simple/ `
  --extra-index-url https://mirrors.nju.edu.cn/pytorch/whl/cu128/
& '...\python.exe' -m pip install --no-deps -e E:\animime_tool\ace-step
```

`--no-deps` 很重要：避免 pip 重新解析依赖时把 torch 换成 PyPI 上的默认 CUDA 版本。

装完的关键版本：`torch 2.7.1+cu128`、`transformers 4.57.6`、`gradio 6.2.0`、`modelscope 1.40.3`、`accelerate 1.16.0`、`torchao 0.16.0`、`triton-windows 3.3.1`。

## 5. 8 GB 显存怎么配

`acestep/gpu_config.py` 的分级（tier4 = 8–12 GB）推荐：DiT `acestep-v15-turbo` + LM `acestep-5Hz-lm-0.6B` + `offload_to_cpu`。实测可用配置：

| 参数 | 值 | 说明 |
|---|---|---|
| `dit` | `acestep-v15-turbo` | 2B DiT，权重 4.79 GB |
| `lm` | `acestep-5Hz-lm-0.6B` | 1.7B 在 8 GB 上不够 |
| `offload` | `true` | DiT 卸载到 CPU，生成时再搬 GPU |
| `quantization` | 不填 | int8 需要 bitsandbytes，未装；bf16 实测够用 |
| attention | SDPA | flash-attn 装不上（wheel 在 GitHub） |
| LM backend | `pt` | vllm 在 Windows 上没有 wheel |

运行时日志应出现：

```
Dtype: torch.bfloat16
Attention: sdpa
Quantization: Disabled
Offload to CPU: True
Offload DiT to CPU: True
[generate_music] Using tiled VAE decode to reduce VRAM usage...
```

## 6. 生成入口

本仓库的 `scripts/acestep_gen.py` 实现了技能包约定的调用形状：

```
python acestep_gen.py SPEC.json OUT_DIR
```

`SPEC.json`（示例见 `examples/smoke2.json`）：

```json
{
  "caption": "A quiet instrumental piano piece with felt piano, sparse pulses, no vocals",
  "duration": 10,
  "bpm": 92,
  "keyscale": "D minor",
  "timesignature": "4",
  "seeds": [11],
  "thinking": true,
  "steps": 8,
  "shift": 3.0,
  "offload": true,
  "dit": "acestep-v15-turbo",
  "lm": "acestep-5Hz-lm-0.6B"
}
```

行为约定（与技能包的契约一致）：

- `lyrics` 固定 `[Instrumental]`、`instrumental=True`、`guidance_scale=1.0`
- 每个 seed 输出 `OUT_DIR/seed<N>.wav`，已存在且大于 44 字节则跳过
- 同目录写 `generation.json`：`spec`、`spec_sha256`、各组件初始化耗时、`outputs[].{file,sha256,bytes,seconds,ok}`、`thinking_used`
- LM 初始化失败自动降级为 DiT-only，并在 `generation.json` 里如实记录
- **改 caption 必须换新目录**：脚本按 seed 复用旧文件，否则会把旧结果当新方案

## 7. 实测

```
[acestep_gen] DiT init ok=True in 222.7s   # 含首次 12 GB 权重下载
[generate_music] LM chunk 1/1 (infer_type=llm_dit)
[generate_music] tiled VAE decode
[generate_music] Done! Generated 1 audio tensors.
```

```
ffprobe: pcm_f32le / 48000 Hz / 2 ch / 32 bit / duration 10.000000 / size 3840088
ffmpeg volumedetect: mean −20.6 dB, max −1.0 dB
ffmpeg ebur128:      I = −17.2 LUFS, LRA = 5.3 LU
generation.json:     seconds = 34.58, ok = true
```

即：**8 步 + thinking，10 秒音频约 35 秒生成完毕**，8 GB 显存峰值约 4.8 GB。
