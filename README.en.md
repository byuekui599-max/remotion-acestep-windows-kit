# Remotion + ACE-Step 1.5 on Windows

[中文](README.md) | [English](README.en.md)

> A field-tested account of installing the Remotion video toolchain and the ACE-Step 1.5 music model on a Windows laptop, from an empty directory to rendered video and generated audio. The repository includes reusable setup scripts, a resumable model downloader, and 13 real pitfalls with their root causes.

[![Platform](https://img.shields.io/badge/platform-Windows%2011-0078D4)](https://www.microsoft.com/windows)
[![Node](https://img.shields.io/badge/node-22.23.5-339933)](https://nodejs.org)
[![Remotion](https://img.shields.io/badge/remotion-4.0.537-0B84F3)](https://www.remotion.dev)
[![ACE-Step](https://img.shields.io/badge/ACE--Step-1.5.0-8A2BE2)](https://github.com/ace-step/ACE-Step-1.5)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

**TL;DR** — This guide documents a working Windows setup for Node.js, FFmpeg, Remotion 4.0.537, and ACE-Step 1.5 with roughly 12 GB of model files. It assumes GitHub and Hugging Face may be unreliable and uses accessible mirrors. The reference acceptance run produced a 1920×1080 MP4 and a 10-second 48 kHz WAV music bed.

The detailed step-by-step documents are currently written in Chinese. This English README summarizes the setup, verification data, scripts, limitations, and all 13 pitfalls so the project can be evaluated and reused without reading Chinese first.

---

## Contents

- [What this repository solves](#what-this-repository-solves)
- [Verified result](#verified-result)
- [Quick start](#quick-start)
- [Directory layout](#directory-layout)
- [13-pitfall quick reference](#13-pitfall-quick-reference)
- [Detailed guides](#detailed-guides)
- [Scripts](#scripts)
- [Measured performance and disk use](#measured-performance-and-disk-use)
- [Known limitations](#known-limitations)
- [License](#license)

## What this repository solves

The target environment is a Windows machine used in mainland China:

| Item | Value |
|---|---|
| OS | Windows 11 |
| GPU | NVIDIA GPU with **8 GB VRAM** |
| System Python | 3.13; too new for ACE-Step, which supports Python 3.11–3.12 |
| Network | GitHub and Hugging Face were unreliable; ModelScope, npmmirror, Aliyun, and Nanjing University mirrors were reachable |
| Constraint | Avoid system-wide installs; keep everything portable under `E:\animime_tool` |

The repository covers three layers:

1. **Video:** Node.js 20+ and a Remotion 4.0.537 project using React and TypeScript.
2. **Media tooling:** A standalone FFmpeg build for rendering support and post-processing tasks such as trimming, peak-offset checks, `loudnorm` to −14 LUFS, and true-peak checks with `ebur128`.
3. **Music generation:** ACE-Step 1.5, approximately 12 GB of model files, Python 3.11, PyTorch with CUDA 12.8, and an 8 GB VRAM profile that uses CPU offload.

The hardest part was not the nominal installation command. It was getting all three layers to work when GitHub, Hugging Face, and some package sources were unavailable.

## Verified result

These values come from one machine and one run. They are a reproducible reference, not guaranteed performance on another network or GPU.

| Check | Command | Result |
|---|---|---|
| Node | `node -v` | `v22.23.5` |
| npm | `npm -v` | `10.9.9` |
| FFmpeg | `ffmpeg -version` | `8.1.3`, with `loudnorm` and `ebur128` |
| Remotion | `npx remotion versions` | `4.0.537`, including `@remotion/compositor-win32-x64-msvc` |
| Still render | `npx remotion still … --frame 30` | 1920×1080 PNG |
| Video render | `npx remotion render … --frames=0-59` | 1920×1080, 30 fps, 2.0 s, H.264 |
| CUDA | `python -c "import torch; print(torch.cuda.is_available())"` | `True` with `torch 2.7.1+cu128` |
| Audio generation | `python scripts/acestep_gen.py SPEC.json OUT_DIR` | 10.000 s, 48 kHz stereo f32 WAV, −17.2 LUFS, −1.0 dB peak, 34.6 s wall time |

The generated samples were `out/smoke2/seed11.wav` and `remotion-app/out/hello.mp4`. Binary samples are intentionally excluded from Git. `examples/plan.example.json` documents the model download plan, `examples/smoke2.json` drives audio generation, and [docs/02-remotion.md](docs/02-remotion.md) defines the minimal Remotion project used for the video test.

## Quick start

Prerequisites: Windows 10/11, PowerShell 5.1, and network access to `registry.npmmirror.com`, `mirrors.nju.edu.cn`, and `www.modelscope.cn`.

### 1. Install the portable Node.js and FFmpeg toolchain

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\setup-animime-tool.ps1 -Root 'E:\animime_tool'

# Load the portable tools into the current PowerShell session.
. .\scripts\setup-env.ps1 -Root 'E:\animime_tool'
```

The installer handles Node.js and FFmpeg only. It does not create a Remotion project and does not install ACE-Step.

### 2. Create and validate the Remotion project

Follow [docs/02-remotion.md](docs/02-remotion.md). The project uses the same exact version for `remotion` and every `@remotion/*` package. Run `npx remotion versions` before rendering.

### 3. Install ACE-Step and download the model files

Follow [docs/03-acestep.md](docs/03-acestep.md) for Python, PyTorch with cu128, and the 8 GB VRAM profile. Read [docs/04-models-and-downloads.md](docs/04-models-and-downloads.md) before starting the approximately 12 GB download.

The most important rule is: **one file must have exactly one writer.** If you need faster downloads, split byte ranges into independent `.part` files. Do not run several downloaders against the same destination path.

### 4. Run the automated checks

After the full stack is installed:

```powershell
.\scripts\verify.ps1 -Root 'E:\animime_tool'
```

`verify.ps1` checks the toolchain, Remotion dependency, CUDA availability, and the exact sizes of five primary model files. It does not inspect tensors for NaN and does not perform a render or audio generation, so a passing result is necessary but not sufficient. Run a real render and at least one audio generation for full acceptance.

## Directory layout

After installation, the working directory is expected to look like this:

```text
<Root>\
  node\                 Portable Node.js
  ffmpeg\bin\           ffmpeg.exe, ffprobe.exe, ffplay.exe
  remotion-app\         Remotion project
  python311\            Python 3.11 isolated from the system Python
  ace-step\
    .venv\              Python environment with PyTorch and ACE-Step dependencies
    checkpoints\        model files, approximately 12 GB on disk
    scripts\acestep_gen.py
  scripts\              Setup, download, merge, planning, and verification scripts
  env.cmd
  setup-env.ps1
```

Design choices:

- **No system-wide application installs.** Node.js, Python, and FFmpeg are unpacked into the chosen root. Only user-level PATH entries are added.
- **No dependency on the GitHub website.** Source archives use `codeload.github.com`; models use a working mirror or ModelScope; PyTorch uses a mirror.
- **Verify by exact data.** Each downloaded model file is checked against its expected byte count. Large safetensors files are also checked tensor by tensor for NaN values.

## 13-pitfall quick reference

Read this table before starting. It is often faster than waiting for the same failure to happen again.

| # | Symptom | Root cause | Fix |
|---|---|---|---|
| 1 | All PowerShell downloads fail with `SCHANNEL / SEC_E_NO_CREDENTIALS` | The restricted process cannot obtain TLS credentials | Run download commands in a normal terminal with full permissions |
| 2 | `github.com` times out | The domain is unreachable | Download source archives from `codeload.github.com`; measured at 2.9 MB/s |
| 3 | PowerShell 7 syntax such as `-Parallel` or `??` does not exist | Windows only provides PowerShell 5.1 | Keep scripts compatible with 5.1 and use separate processes for parallel work |
| 4 | `Start-Job -ArgumentList` binds arguments incorrectly | PowerShell 5.1 coerces arrays and collections during parameter binding | Use one script file per task and pass scalar parameters |
| 5 | `curl: --continue-at is mutually exclusive with --range` | Both `-C -` and `-r` were supplied | Use only `-r start-end` for chunk downloads; use `-C -` only for whole-file resume |
| 6 | Several downloader processes disappear at the same moment | Background children were reclaimed when the parent task ended | Use a managed background task and run a control experiment before assigning blame |
| 7 | Recursive download-size checks report far too little data | `Get-ChildItem` enumeration can lag while many small files are still being written | Use .NET enumeration and compare each file with its planned byte count |
| 8 | `$LASTEXITCODE` becomes non-zero after reading `ffmpeg -version` through a pipeline | `Select-Object -First` closes the pipeline early and terminates the upstream process | Capture the full output and exit code first, then filter the output |
| 9 | `json.loads` reports `Unexpected UTF-8 BOM` | PowerShell 5.1 `Set-Content -Encoding UTF8` writes a BOM | Read JSON in Python with `encoding="utf-8-sig"` |
| 10 | `TensorCompare.cu ... Assertion input[0] != 0` or `device-side assert` | Invalid logits or sampling input; in this case, damaged weights | Fix the upstream input or weights before changing sampling parameters |
| 11 | `NaN or Inf latents`, or an OOM on an 8 GB GPU | Interleaved writes damaged weights, or the DiT, 1.7B LM, and text encoder were resident at the same time | Use one writer per file; on 8 GB use `offload=true` and the 0.6B LM |
| 12 | File sizes match exactly after parallel downloads, but inference still returns NaN | Multiple downloaders wrote the same file and interleaved its bytes | One writer per file; independent byte ranges, merge, exact-size check, then tensor-level NaN validation |
| 13 | Initialization says `Model code mismatch detected` and auto-syncs | Model code in the source tree is newer than the copy inside the checkpoint directory | Usually normal; investigate only if it happens every run, the directory is read-only, or two installations share checkpoints |

The full chronology, original errors, and verification steps are in [docs/05-troubleshooting.md](docs/05-troubleshooting.md).

## Detailed guides

| Document | Contents |
|---|---|
| [docs/01-environment.md](docs/01-environment.md) | Node.js, FFmpeg, and Python mirrors, installation parameters, and PATH strategy |
| [docs/02-remotion.md](docs/02-remotion.md) | Remotion project layout, version locking, headless-browser download, and render commands |
| [docs/03-acestep.md](docs/03-acestep.md) | Python 3.11 isolation, PyTorch cu128, dependency trimming, and an 8 GB VRAM profile |
| [docs/04-models-and-downloads.md](docs/04-models-and-downloads.md) | Mirror benchmarks, chunked downloader design, corruption detection, and repair |
| [docs/05-troubleshooting.md](docs/05-troubleshooting.md) | Full timeline, original errors, root causes, and fixes for all 13 pitfalls |
| [docs/06-verification.md](docs/06-verification.md) | A complete measured acceptance run and how to interpret each result |

The linked guides are in Chinese. The code examples, commands, version numbers, and `SPEC` contract are directly usable.

## Scripts

All path-oriented scripts accept explicit parameters so another drive letter or model repository can be used.

| Script | Purpose |
|---|---|
| `scripts/setup-animime-tool.ps1` | Idempotently install portable Node.js and FFmpeg, verify checksums when available, extract them, and update the user PATH |
| `scripts/setup-env.ps1` and `scripts/env.cmd` | Add the portable tools to PATH for the current PowerShell or `cmd.exe` session only |
| `scripts/verify.ps1` | Check the toolchain, Remotion version, CUDA, and exact sizes of five primary model files |
| `scripts/dl_chunk.ps1` | Download one explicit byte range with retries and an exact-size check |
| `scripts/dl_bucket.ps1` | Process one download bucket from `plan.json`, skipping files whose sizes already match |
| `scripts/make_plan.py` | Query the ModelScope API and generate `plan.json` with exact byte counts and greedy bucket assignment |
| `scripts/merge_parts.ps1` | Merge independent `.part` files and enforce the expected total byte count |
| `scripts/acestep_gen.py` | Generate ACE-Step audio from a `SPEC.json` contract and write WAV files plus `generation.json` |

Typical parameterized usage:

```powershell
.\scripts\dl_bucket.ps1 -Checkpoints 'D:\models' -Plan '.\plan.json' -Bucket 0
.\scripts\merge_parts.ps1 -Parts c1.part,c2.part,c3.part -Out model.safetensors -ExpectedSize 4787825604
```

```powershell
python .\scripts\make_plan.py --repo ACE-Step/Ace-Step1.5 --buckets 3 --out plan.json
```

## Measured performance and disk use

| Item | Measurement |
|---|---|
| 120 MB headless browser download | About 1.5 MB/s from `storage.googleapis.com` |
| Remotion 60-frame 1080p render | About 30 seconds |
| Total model download | About 25–40 minutes, varying with the mirror from 0.7–6 MB/s |
| 10-second audio generation, 8 inference steps plus thinking | 34.6 seconds |
| Disk use | 20.07 GB: 12.07 GB model files, 6.6 GB virtual environment, and the rest |
| Peak VRAM during generation | About 4.8 GB with tiled VAE decoding and offload |

These figures are reference measurements. Mirror speed, package availability, and model revisions can change.

## Known limitations

- The 1.7B language model did not fit the tested 8 GB VRAM profile. The 0.6B model is the recommended compromise; output quality is lower but the pipeline completes.
- `flash-attn` and `vllm` were not installed because the relevant wheels were unavailable. The tested path uses SDPA attention and the PyTorch LM backend, so it is not the fastest possible configuration.
- ACE-Step's `duration` field is a request. Actual output length is determined by decoded samples. The `seconds` field in `generation.json` measures generation time, not audio duration.
- Remotion caches its headless browser inside each project directory. Moving to a new project may trigger another 120 MB download.
- A model file can have the expected size and still contain corrupted values. Exact size checks must be followed by checksum or tensor-level validation.
- This project is a tested setup record and script collection, not a supported redistribution of Remotion, ACE-Step, or their model weights. Follow the upstream licenses and usage terms.

## License

MIT for this repository; see [LICENSE](LICENSE). Remotion, ACE-Step, and the downloaded model files retain their own upstream licenses and usage terms.
