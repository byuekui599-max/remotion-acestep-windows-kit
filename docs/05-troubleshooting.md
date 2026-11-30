# 05 · 踩坑全记录（按发生顺序）

每一条都是真实发生的，包含原始报错。按「现象 → 根因 → 修复 → 教训」组织。

## 阶段一：为什么会「一条命令都跑不了」

### P1 沙箱内 TLS 全部失败

```
Invoke-WebRequest : 基础连接已经关闭: 接收时发生错误。
curl: (35) schannel: AcquireCredentialsHandle failed: SEC_E_NO_CREDENTIALS (0x8009030e)
```

- **根因**：受限执行环境无法为当前进程取到 TLS 凭据（SChannel），任何 HTTPS 都握不上手。
- **修复**：下载类命令在完整权限下执行；本仓库脚本假定你已在普通 PowerShell 窗口，不受该限制。
- **教训**：先分清楚是「网络不通」还是「进程没权限」——两者的报错完全不一样。

### P2 GitHub 主站不可达

`github.com` 直连超时，`raw.githubusercontent.com` 极慢。但：

```
codeload.github.com  → 200，2.9 MB/s
```

- **修复**：源码一律走 `https://codeload.github.com/<org>/<repo>/tar.gz/refs/heads/<branch>`。
- **教训**：`github.com` 不通 ≠ GitHub 内容不通，`codeload` / `objects.githubusercontent.com` 经常可用。

### P3 PowerShell 7 的语法在 5.1 上不存在

```
无法将"a={0:N2}"项识别为 cmdlet、函数、脚本文件或可运行程序的名称
ForEach-Object : 找不到与参数名称"Parallel"匹配的参数
```

- **根因**：系统只有 **PowerShell 5.1.26100**，`-Parallel`、`??`、`-f` 的某些用法、三元 `?:` 都不能用。另外 `"..." -f` 少了 `$` 就变成命令调用。
- **修复**：多线程改成 `Start-Process` + 独立脚本；格式化统一 `$x = "…{0:N1}…" -f $v`。
- **教训**：给别人的脚本，先 `$PSVersionTable` 确认版本；能用 5.1 语法就别用 7。

### P4 `Start-Job -ArgumentList` 参数被"类型转换"

```
无法将"System.Object[]"类型的值转换为参数"ChildPath"所需的类型"System.String"。
无法将"System.Collections.ArrayList"类型的值转换为"System.Int64"类型。
```

- **根因**：PS 5.1 的 job 参数绑定会把数组/集合做隐式转换，传 `@('a','b')` 进去，接收端可能拿到 `"System.Object[]"` 字符串。
- **修复**：不传数组。一个任务一个脚本文件，参数全部用标量（`-Url`、`-Start`、`-End`、`-Out`）。
- **教训**：后台并行用「脚本 + 标量参数」最稳，别用 `Start-Job` 做数据搬运。

### P5 分块 + 续传参数冲突

```
curl: --continue-at is mutually exclusive with --range
```

- **根因**：同时给了 `-C -` 和 `-r 0-100`。
- **修复**：分块只用 `-r`；整文件续传才用 `-C -`。
- **教训**：分块下载和断点续传是两种策略，选一个。

## 阶段二：进程与测量

### P6 被"杀掉"的子进程

现象：分桶脚本写了约 2.5 GB 后，所有 `curl.exe` 在某一秒**同时消失**，日志没有 `DONE` 行。

- **根因**：`Start-Process` 起的子进程如果父进程（工具调用）结束，会被一并回收；背景任务被取消时同样。
- **修复**：下载改成受管理的后台任务（或独立 `Start-Process` + `-WindowStyle Hidden` 且不在父调用里等待）。
- **对比实验**：同时跑一个每秒追加一行的心跳脚本，前台工具调用期间它照常 `tick 10…14`，证明「前台调用会冻结后台进程」这个假设是错的。
- **教训**：先做对照实验再下结论，否则会归因到错误的地方。

### P7 进度统计用错 API

```
Get-ChildItem -Recurse | Measure-Object Length   → 3.35 GB（假）
[System.IO.Directory]::EnumerateFiles(...)       → 6.30 GB（真，22 个文件）
```

- **根因**：大量小文件 + 正在写入，`Get-ChildItem` 的递归枚举结果会滞后/不完整。
- **修复**：统计用 .NET 枚举，或 `robocopy /L`；判断"是否下完"只看**每个文件**的字节数。
- **教训**：进度数字必须与清单逐项比对，聚合数字会骗人。

### P8 `$LASTEXITCODE` 被管道污染

```powershell
& ffmpeg -version | Select-Object -First 1   # $LASTEXITCODE = 非 0！
```

- **根因**：下游提前关闭管道，上游进程被中止，退出码变成失败。
- **修复**：

```powershell
$out = & ffmpeg -version 2>&1
$code = $LASTEXITCODE
if ($code -ne 0) { throw "ffmpeg failed: $out" }
$out | Select-Object -First 3
```

- **教训**：先捕获、再筛选；`| Select -First` 紧跟在外部程序后面是危险写法。

## 阶段三：ACE-Step 专属

### P9 `json.loads` 拒绝 BOM

```
JSONDecodeError: Unexpected UTF-8 BOM (decode using utf-8-sig): line 1 column 1 (char 0)
```

- **根因**：`Set-Content -Encoding UTF8` 在 PS 5.1 上写 BOM。
- **修复**：Python 侧 `read_text(encoding="utf-8-sig")`；或 PowerShell 侧用 `-Encoding ASCII` / `[IO.File]::WriteAllText(path, text, New-Object Text.UTF8Encoding($false))`。
- **教训**：跨 PowerShell ↔ Python 的 JSON 文件，一律按 UTF-8 BOM 容错。

### P10 LM 采样触发 CUDA device-side assert

```
TensorCompare.cu:112: block: [0,0,0], thread: [0,0,0] Assertion `input[0] != 0` failed.
RuntimeError: CUDA error: device-side assert triggered
  at acestep/llm_inference.py:448  torch.multinomial(probs, num_samples=1)
```

- **根因**：`multinomial` 的分母里出现 0/NaN，通常是上游 logits 或词表索引越界——本例的根因是 P12 的权重损坏。
- **修复**：先修权重，再谈采样参数；不要急着调 temperature。
- **教训**：`device-side assert` 基本等于「上游产生了非法值」，往上查比在原地试参数快。

### P11 8 GB 显存 OOM / 静默退出

- **根因**：DiT（4.79 GB）+ 1.7B LM（3.71 GB）+ 文本编码器（2.4 GB）同时驻留显存。
- **修复**：`offload=true`（DiT 卸到 CPU）+ 0.6B LM + `tiled VAE decode`。
- **效果**：生成时显存峰值约 4.8 GB，稳定跑完。
- **教训**：8 GB 卡要按「同一时刻只驻留一个 4 GB 级模型」来设计流水线。

### P12 权重内容损坏（最贵的一课）

- **现象**：`NaN or Inf latents`、文本编码器全 NaN、换 dtype 无效。
- **根因**：多个下载器并发写同一文件（见 `docs/04-models-and-downloads.md`）。
- **修复**：删除 → 分块单写 → 合并校验 → 逐张量 NaN 检查。
- **教训**：**下载完成的判据是「大小精确 + 内容可读」，不是「进度条到 100%」。**
- **附带发现**：`check_main_model_exists()` 把 1.7B LM 也算必备组件，删了它下次会重拉整个主仓库。

### P13 源码与权重的"代码不同步"自愈

```
WARNING [initialize_service] Model code mismatch detected for 'acestep-v15-turbo':
['configuration_acestep_v15.py','modeling_acestep_v15_turbo.py']. Auto-syncing from acestep/models/...
```

- 这是**正常**的：仓库代码里的 model 文件比权重目录里的新，初始化时自动覆盖。不用管。
- 但如果它每次都触发，说明权重目录被设成只读，或你有两个安装共用 checkpoints。

