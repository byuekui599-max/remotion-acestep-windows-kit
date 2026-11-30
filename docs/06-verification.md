# 06 · 验收：一次完整跑通

本文记录一次参考环境下的全链路验收。实际版本、设备名称和耗时可能不同。

## 0. 环境变量

```powershell
$env:PATH = 'E:\animime_tool\node;E:\animime_tool\ffmpeg\bin;' + $env:PATH
```

## 1. 系统工具

```powershell
node -v      # v22.23.5
npm -v       # 10.9.9
npx -v       # 10.9.9
ffmpeg -version   # ffmpeg version 8.1.3
ffprobe -version  # ffprobe version 8.1.3
```

判读：版本号能打印即可；`ffmpeg -version` 退出码必须为 0（见 05 文档 P8）。

## 2. 响度工具链

```powershell
ffmpeg -hide_banner -filters | Select-String -Pattern 'loudnorm|ebur128|astats'
```

期望三行都在：

```
 .S astats     A->A       Show time domain statistics about audio frames.
 .. ebur128    A->N       EBU R128 scanner.
 .. loudnorm   A->A       EBU R128 loudness normalization
```

## 3. Remotion

```powershell
cd E:\animime_tool\remotion-app
npx tsc --noEmit
npx remotion versions
```

期望输出（节选）：

```
4.0.537  @remotion/cli
4.0.537  @remotion/compositor-win32-x64-msvc
4.0.537  remotion
```

```powershell
npx remotion still  src/index.ts Hello out\still-frame.png --frame 30
npx remotion render src/index.ts Hello out\hello.mp4 --frames=0-59
ffprobe -v error -show_entries format=duration,size:stream=codec_name,width,height,r_frame_rate -of default=noprint_wrappers=1 out\hello.mp4
```

期望：

```
codec_name=h264
width=1920
height=1080
r_frame_rate=30/1
duration=2.000000
size=133624
```

## 4. PyTorch / CUDA

```powershell
& 'E:\animime_tool\ace-step\.venv\Scripts\python.exe' -c @"
import torch
print(torch.__version__, torch.version.cuda, torch.cuda.is_available())
print(torch.cuda.get_device_name(0))
"@
```

期望：

```
2.7.1+cu128 12.8 True
NVIDIA GPU（具体名称随设备而定）
```

## 5. 权重完整性（必做）

```powershell
$ckpt = 'E:\animime_tool\ace-step\checkpoints'
$expect = @{
  'acestep-v15-turbo\model.safetensors'      = 4787825604
  'acestep-5Hz-lm-1.7B\model.safetensors'    = 3708521528
  'acestep-5Hz-lm-0.6B\model.safetensors'    = 1325804024
  'Qwen3-Embedding-0.6B\model.safetensors'   = 1191586416
  'vae\diffusion_pytorch_model.safetensors'  = 337431388
}
$bad = @()
foreach ($k in $expect.Keys) {
  $p = Join-Path $ckpt $k
  $len = if (Test-Path $p) { (Get-Item $p).Length } else { 0 }
  if ($len -ne $expect[$k]) { $bad += "$k $len != $($expect[$k])" }
}
if ($bad) { $bad } else { 'all sizes OK' }
```

```powershell
& '...\python.exe' -c @"
from safetensors.torch import load_file
import torch
for rel in ['acestep-v15-turbo/model.safetensors','vae/diffusion_pytorch_model.safetensors',
            'Qwen3-Embedding-0.6B/model.safetensors','acestep-5Hz-lm-0.6B/model.safetensors']:
    sd = load_file(r'E:\animime_tool\ace-step\checkpoints\\' + rel.replace('/', '\\'), device='cpu')
    bad = sum(1 for v in sd.values() if v.is_floating_point() and torch.isnan(v).any())
    print(rel, len(sd), 'nan_tensors', bad)
"@
```

期望全部 `nan_tensors 0`。

## 6. 生成一段配乐

```powershell
cd E:\animime_tool\ace-step
& '.\.venv\Scripts\python.exe' scripts\acestep_gen.py examples\smoke2.json 'E:\animime_tool\ace-step\out\smoke2'
```

期望日志（节选）：

```
[acestep_gen] DiT init ok=True in 222.7s
TensorCompare ... (不应出现)
[generate_music] LM chunk 1/1 (infer_type=llm_dit)
[generate_music] Dtype: torch.bfloat16 / Attention: sdpa / Offload to CPU: True
[generate_music] Using tiled VAE decode to reduce VRAM usage...
[generate_music] Done! Generated 1 audio tensors.
```

产物检查：

```powershell
ffprobe -v error -show_entries format=duration,size:stream=codec_name,sample_rate,channels -of default=noprint_wrappers=1 out\smoke2\seed11.wav
ffmpeg -hide_banner -nostats -i out\smoke2\seed11.wav -af "volumedetect,ebur128=framelog=quiet" -f null NUL 2>&1 |
  Select-String 'mean_volume|max_volume|I:|LRA:'
```

本次实测：

```
codec_name=pcm_f32le
sample_rate=48000
channels=2
duration=10.000000
size=3840088
mean_volume: -20.6 dB
max_volume:  -1.0 dB
I: -17.2 LUFS
LRA: 5.3 LU
```

`generation.json` 关键字段：

```json
{
  "outputs": [{ "seed": 11, "file": "seed11.wav", "seconds": 34.58, "ok": true }],
  "thinking_used": true,
  "spec": { "dit": "acestep-v15-turbo", "lm": "acestep-5Hz-lm-0.6B", "offload": true }
}
```

注意：`seconds` 是**生成耗时**，不是音频长度；音频长度要看 `ffprobe` 或采样数。

## 7. 一键脚本

`scripts/verify.ps1` 覆盖上面第 1–5 步：工具链、Remotion、CUDA，以及五个主要权重文件的精确大小。它不会逐张量检查 NaN，也不会执行实际渲染或音频生成：

```powershell
.\scripts\verify.ps1 -Root 'E:\animime_tool'
```

## 8. 通过了/没通过怎么判断

| 检查点 | 通过 | 未通过的含义 |
|---|---|---|
| `node -v` | 有 `v22.x` | PATH 没生效，或 zip 没解压对 |
| `ffmpeg -version` | 版本 + 编解码器列表 | tar 解压层级不对（bin 里应有 exe） |
| `torch.cuda.is_available()` | `True` | 装成了 CPU 版 torch，或驱动 < 所需版本 |
| 权重大小 | 与清单**完全**相等 | 下载未完成或源 revision 不同 |
| `nan_tensors 0` | 0 | 文件损坏 → 重下（见 04 文档） |
| 生成 `ok: true` | 有 wav + json | 看 `generation.json` 的 `errors` 与 LM init 状态 |
