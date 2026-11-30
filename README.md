# Remotion + ACE-Step 1.5 on Windows

[中文](README.md) | [English](README.en.md)

> 一份「在国内网络环境里，从零把 Remotion 视频工具链和 ACE-Step 1.5 配乐模型装到本机、并且真的跑出画面和音频」的完整记录。
> 包含可复用的安装脚本、模型分块下载器、以及 13 个真实踩过的坑和它们的根因。

[![Platform](https://img.shields.io/badge/platform-Windows%2011-0078D4)](https://www.microsoft.com/windows)
[![Node](https://img.shields.io/badge/node-22.23.5-339933)](https://nodejs.org)
[![Remotion](https://img.shields.io/badge/remotion-4.0.537-0B84F3)](https://www.remotion.dev)
[![ACE-Step](https://img.shields.io/badge/ACE--Step-1.5.0-8A2BE2)](https://github.com/ace-step/ACE-Step-1.5)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**TL;DR（English）** — A field-tested guide and script kit for installing Node.js, FFmpeg, Remotion 4.0.537 and ACE-Step 1.5 (with about 12 GB of model files) on Windows, using accessible mirrors. The repository records common failure modes with their symptoms, root causes, and fixes. The reference acceptance run produced a 1920×1080 MP4 and a 10-second 48 kHz WAV music bed.

---

## 目录

- [这个仓库解决什么问题](#这个仓库解决什么问题)
- [最终结果（可复现的验收数据）](#最终结果可复现的验收数据)
- [快速开始](#快速开始)
- [架构与目录](#架构与目录)
- [踩坑总表（先看这张表能省几小时）](#踩坑总表先看这张表能省几小时)
- [分步文档](#分步文档)
- [脚本说明](#脚本说明)
- [实测性能与磁盘](#实测性能与磁盘)
- [已知限制](#已知限制)
- [License](#license)

---

## 这个仓库解决什么问题

目标机器是典型的「国内家用 Windows 笔记本」：

| 项 | 值 |
|---|---|
| 系统 | Windows 11 |
| GPU | NVIDIA GPU，**8 GB 显存** |
| 系统 Python | 3.13（版本太新，ACE-Step 只支持 3.11–3.12） |
| 网络 | HuggingFace / GitHub 主站不通；ModelScope、npmmirror、阿里云、南大镜像可用 |
| 约束 | 不装系统级软件，全部解压即用，放在 `E:\animime_tool` |

要装的东西：

1. **视频**：Node.js 20+ → Remotion 4.0.537 工程（React + TypeScript）
2. **音视频工具**：独立 FFmpeg（渲染之外还要做裁剪、测 peakOffset、`loudnorm` −14 LUFS、`ebur128` 真峰值）
3. **配乐**：ACE-Step 1.5（约 12 GB 权重，Python 3.11 + PyTorch cu128，8 GB 显存需要 CPU 卸载）

三件事都必须在**不通 GitHub / HuggingFace** 的前提下完成，这正是这个仓库的全部价值。

## 最终结果（可复现的验收数据）

| 检查项 | 命令 | 结果 |
|---|---|---|
| Node | `node -v` | `v22.23.5` |
| npm | `npm -v` | `10.9.9` |
| FFmpeg | `ffmpeg -version` | `8.1.3`（含 `loudnorm`、`ebur128`） |
| Remotion | `npx remotion versions` | `4.0.537`（含 `@remotion/compositor-win32-x64-msvc`） |
| 静帧渲染 | `npx remotion still … --frame 30` | 1920×1080 PNG |
| 视频渲染 | `npx remotion render … --frames=0-59` | 1920×1080 / 30 fps / 2.0 s / h264 |
| CUDA | `python -c "import torch;print(torch.cuda.is_available())"` | `True`（torch 2.7.1+cu128） |
| 配乐生成 | `python scripts/acestep_gen.py SPEC.json OUT_DIR` | `10.000 s` WAV，48 kHz 立体声 f32，−17.2 LUFS，峰值 −1.0 dB，**耗时 34.6 s** |

产物样本：`out/smoke2/seed11.wav`（配乐）、`remotion-app/out/hello.mp4`（视频）。这两个二进制不随仓库分发，用 `examples/smoke2.json` + `examples/plan.example.json` 可在本机复现。

## 快速开始

> 前置：Windows 10/11 + PowerShell 5.1（系统自带）+ 能访问 `registry.npmmirror.com`、`mirrors.nju.edu.cn`、`www.modelscope.cn`。

```powershell
# 1) 安装便携版 Node.js + FFmpeg（安装器不负责创建 Remotion 工程）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\setup-animime-tool.ps1 -Root 'E:\animime_tool'

# 2) 让当前窗口拿到 PATH（新开窗口会自动生效）
. .\scripts\setup-env.ps1 -Root 'E:\animime_tool'
```

然后按 [docs/02-remotion.md](docs/02-remotion.md) 建立 Remotion 工程。ACE-Step 部分见 [docs/03-acestep.md](docs/03-acestep.md)：它需要 Python **3.11 或 3.12**、约 20 GB 磁盘，并会从 ModelScope 拉取约 12 GB 模型文件；下载前请先看 [docs/04-models-and-downloads.md](docs/04-models-and-downloads.md) 的单写者警告。

完整安装后再运行 `.\scripts\verify.ps1 -Root 'E:\animime_tool'`。这个脚本会检查 Remotion、PyTorch/CUDA 以及权重文件大小，因此只装了 Node + FFmpeg 时不会全部通过；它也不能替代逐张量 NaN 检查和一次实际渲染/生成。

## 架构与目录

```
<Root>\
  node\                 Node.js 22.23.5（zip 绿色版，不入系统目录）
  ffmpeg\bin\           ffmpeg.exe / ffprobe.exe / ffplay.exe（8.1.3 静态构建）
  remotion-app\         Remotion 起始工程（src/Root.tsx、Hello.tsx）
    node_modules\.remotion\chrome-headless-shell\   渲染用无头浏览器（首次渲染自动下载）
  python311\            Python 3.11.9（ACE-Step 专用，与系统 3.13 隔离）
  ace-step\
    .venv\              虚拟环境（torch 2.7.1+cu128 等）
    checkpoints\        权重 12 GB：acestep-v15-turbo / vae / Qwen3-Embedding-0.6B / acestep-5Hz-lm-0.6B
    scripts\acestep_gen.py   SPEC 契约生成入口
  scripts\              本仓库的安装/下载/校验脚本
  env.cmd / setup-env.ps1
```

设计原则：

- **不做系统级安装**。Node、Python、FFmpeg 全是解压版；只往用户级 `Path` 加两项，随时可撤销。
- **不依赖 GitHub**。源码走 `codeload.github.com`，模型走 ModelScope / hf-mirror，PyTorch 走南大镜像。
- **一切可校验**。每个权重文件都有预期字节数，下载后按大小 + 张量级 NaN 检查双验收。

## 踩坑总表（先看这张表能省几小时）

| # | 现象 | 根因 | 修复 |
|---|---|---|---|
| 1 | PowerShell 下载全部 `SCHANNEL / SEC_E_NO_CREDENTIALS` | 沙箱/受限模式下 TLS 握不了手 | 下载类命令用完整权限运行（本仓库脚本不依赖沙箱） |
| 2 | `github.com` 直接超时 | 域名不可达 | 源码改走 `codeload.github.com`（实测 2.9 MB/s） |
| 3 | PowerShell 7 的 `-Parallel`、`??` 等语法在系统 PowerShell 中不存在 | 系统只有 PowerShell 5.1 | 脚本统一使用 5.1 兼容语法，多任务改用独立进程 |
| 4 | `-C -` 续传报 `--continue-at is mutually exclusive with --range` | 两个参数互斥 | 分块下载只用 `-r start-end`，不要 `-C -` |
| 5 | 模型下载很慢，于是多开进程 → **推理输出 NaN / CUDA assert** | 多个下载器写同一文件，大小对但内容交错损坏 | **一个文件只允许一个写者**；按字节区间分块 → 合并；下载后校验 NaN |
| 6 | `json.loads` 报 `Unexpected UTF-8 BOM` | PowerShell `Set-Content -Encoding UTF8` 会写 BOM | Python 侧 `encoding="utf-8-sig"` |
| 7 | 每次运行都重新下载 12 GB | `check_main_model_exists()` 要求主模型四个组件齐全，删了 1.7B 语言模型就判定"主模型缺失" | 要么保留 1.7B，要么接受一次完整补齐 |
| 8 | `ForEach-Object -Parallel` 不存在 | 系统只有 PowerShell 5.1 | 用 `Start-Process` + 脚本文件，或 `-r` 分块串行 |
| 9 | `Start-Job -ArgumentList` 参数错乱 | PS 5.1 对数组/集合做参数绑定会做类型转换 | 不传数组，改为每个任务一个脚本 + 标量参数 |
| 10 | 生成 `NaN or Inf latents` | 文本编码器权重本身含 NaN（见 #5 的损坏） | 重新下载并用 `safetensors` 逐张量检查 |
| 11 | 8 GB 显存 OOM | DiT + 1.7B LM + 文本编码器 > 显存 | `offload=true` + 0.6B LM（tier4 推荐组合） |
| 12 | `flash_attn not installed` | 官方 flash-attn wheel 在 GitHub Release，下不到 | 用 SDPA attention + `lm_backend=pt`，不装 vllm/flash-attn |
| 13 | 初始化时提示 `Model code mismatch detected` 并自动同步 | 上游仓库中的模型代码比权重目录里的副本更新 | 通常属于正常自愈；若每次都触发，再检查目录只读或多个安装共用 checkpoints |

完整过程、日志与复现步骤见 [docs/05-troubleshooting.md](docs/05-troubleshooting.md)。

## 分步文档

| 文档 | 内容 |
|---|---|
| [docs/01-environment.md](docs/01-environment.md) | Node / FFmpeg / Python 的镜像选择、安装参数、PATH 策略 |
| [docs/02-remotion.md](docs/02-remotion.md) | Remotion 工程结构、版本锁定、首次渲染下载浏览器、渲染命令 |
| [docs/03-acestep.md](docs/03-acestep.md) | Python 3.11 隔离、torch cu128、依赖裁剪、8 GB 显存参数 |
| [docs/04-models-and-downloads.md](docs/04-models-and-downloads.md) | 镜像测速表、分块下载器设计、损坏检测与修复 |
| [docs/05-troubleshooting.md](docs/05-troubleshooting.md) | 13 个坑的完整时间线、原始报错、验证方法 |
| [docs/06-verification.md](docs/06-verification.md) | 一次完整的验收脚本输出与判读标准 |

## 脚本说明

| 脚本 | 作用 |
|---|---|
| `scripts/setup-animime-tool.ps1` | 幂等安装便携版 Node + FFmpeg（尽量校验 sha256、解压、写用户 Path） |
| `scripts/setup-env.ps1` / `scripts/env.cmd` | 只给当前窗口注入 PATH，不改系统 |
| `scripts/verify.ps1` | 检查工具链、Remotion、CUDA 和五个主要权重文件的精确大小；不检查张量 NaN，也不执行实际生成 |
| `scripts/dl_chunk.ps1` | 单文件按字节区间下载（`-r`），带重试与大小校验 |
| `scripts/dl_bucket.ps1` | 按清单顺序下载一批文件，已存在且大小正确则跳过 |
| `scripts/make_plan.py` | 查询 ModelScope API，生成带精确字节数的 `plan.json`（贪心分桶） |
| `scripts/merge_parts.ps1` | 把分块合并成原文件，校验总字节数 |
| `scripts/acestep_gen.py` | ACE-Step 的 SPEC.json 生成入口（输出 wav + generation.json） |

## 实测性能与磁盘

| 项目 | 实测值 |
|---|---|
| 120 MB 无头浏览器下载 | ~1.5 MB/s（storage.googleapis.com） |
| Remotion 60 帧 1080p 渲染 | 约 30 s |
| 权重 12 GB 总分块下载 | 约 25–40 min（视镜像 0.7–6 MB/s 波动） |
| 10 s 配乐生成（8 步 + thinking） | 34.6 s |
| 磁盘占用 | 20.07 GB（权重 12.07 + venv 6.6 + 其他） |
| 生成时显存峰值 | ~4.8 GB（tiled VAE + offload） |

## 已知限制

- 8 GB 显存上 1.7B 语言模型不可用；0.6B 是推荐值，质量略低但可跑。
- 无法安装 flash-attn / vllm（wheel 在 GitHub），注意力走 SDPA，速度不是最优。
- ACE-Step 的 `duration` 是「请求时长」，实际以解码采样数为准；`generation.json` 里的 `seconds` 是生成耗时，不是音频长度。
- Remotion 的无头浏览器按工程目录缓存，换目录会重新下载一次。
- 速度数据仅作参考，镜像速度会随网络环境变化。

## License

MIT，见 [LICENSE](LICENSE)。ACE-Step 与 Remotion 各自的许可证请遵循上游项目。
