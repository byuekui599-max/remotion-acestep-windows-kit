# 01 · 系统级工具：Node.js、FFmpeg、Python

目标：**不写入 `Program Files`、不装安装包服务，全部解压到 `E:\animime_tool`**，只往用户级 `Path` 追加两项。

## 1. Node.js 22 LTS

### 镜像与文件

| 源 | 结果 |
|---|---|
| `nodejs.org/dist/v22.23.5/node-v22.23.5-win-x64.zip` | 可下载（未使用，境外源） |
| `registry.npmmirror.com/-/binary/node/v22.23.5/node-v22.23.5-win-x64.zip` | ✅ 使用，34 MB，0.44 MB/s |

```powershell
$zip = "$env:TEMP\node-v22.23.5-win-x64.zip"
curl.exe -L --retry 5 -o $zip 'https://registry.npmmirror.com/-/binary/node/v22.23.5/node-v22.23.5-win-x64.zip'

# 校验（npmmirror 同目录提供 SHASUMS256.txt）
$expect = '4A191082E9706866830379D577D2CC8A50C776FCD9436A8D061B063ED0D9A0E3'
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $expect) { throw 'node zip sha256 mismatch' }

Expand-Archive $zip -DestinationPath "$env:TEMP\node-extract" -Force
Move-Item "$env:TEMP\node-extract\node-v22.23.5-win-x64" 'E:\animime_tool\node'
```

### PATH 的正确写法

不要用 `setx`（会截断超过 1024 字符的 PATH）。用 .NET API 读写注册表值并保留原有内容：

```powershell
$old = [Environment]::GetEnvironmentVariable('Path','User')
$sep = if ($old.EndsWith(';')) { '' } else { ';' }
$add = 'E:\animime_tool\node;E:\animime_tool\ffmpeg\bin'
if (($old -split ';') -notcontains 'E:\animime_tool\node') {
  [Environment]::SetEnvironmentVariable('Path', $old + $sep + $add, 'User')
}
```

> 已存在的窗口不会自动刷新 PATH，用 `scripts/setup-env.ps1` 手动注入，或重开终端。

### npm 镜像

```powershell
npm config set registry https://registry.npmmirror.com/ --location=user
```

也写进 `node\etc\npmrc`（便携版跟着目录走），新工程里再放一份 `.npmrc`，避免 `npx` 拉到境外。

### PowerShell 执行策略

`npm.ps1` / `npx.ps1` 会被 Restricted 策略拦截，表现为「无法加载文件，因为在此系统上禁止运行脚本」。只改当前用户，不动机器级：

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
```

## 2. FFmpeg 8.1.3

### 为什么需要独立一份

Remotion 渲染自带 FFmpeg，但本项目的后期还要：音频裁剪、测 `peakOffset`、`loudnorm`（−14 LUFS）、`ebur128`（真峰值 ≤ −1 dBTP）。这些用系统 PATH 里的 `ffmpeg/ffprobe` 最方便。

### 镜像选择

| 源 | 实测 |
|---|---|
| `www.gyan.dev/ffmpeg/builds/`（BtbN/gyan 官方推荐） | 可达但只有 **8 KB/s**，1 分钟 1 MB，放弃 |
| `registry.npmmirror.com/-/binary/ffmpeg-builds/v8.1.3/ffmpeg-8.1.3-win32-x64-gpl.tar.xz` | ✅ 134 MB，可用，使用 |

```powershell
$tar = "$env:TEMP\ffmpeg.tar.xz"
curl.exe -L --retry 5 -o $tar 'https://registry.npmmirror.com/-/binary/ffmpeg-builds/v8.1.3/ffmpeg-8.1.3-win32-x64-gpl.tar.xz'
New-Item -ItemType Directory -Force 'E:\animime_tool\ffmpeg' | Out-Null
& C:\Windows\System32\tar.exe -xJf $tar -C 'E:\animime_tool\ffmpeg'
# 镜像里的静态包没有 sha256.txt（404），无法校验，只能靠解压与 -version 自检
```

注意两个陷阱：

1. **`tar.exe` 必须用系统自带的 `C:\Windows\System32\tar.exe`**，PATH 里如果有 GNU tar，`.tar.xz` 的处理行为不同。
2. 验证时不要写 `& ffmpeg -version | Select-Object -First 1`——管道提前关闭会让 `$LASTEXITCODE` 变成非 0，脚本会误判「ffmpeg 不能运行」。正确写法是先整体捕获：

```powershell
$out = & 'E:\animime_tool\ffmpeg\bin\ffmpeg.exe' -version 2>&1
if ($LASTEXITCODE -ne 0) { throw "ffmpeg broken: $out" }
$out | Select-Object -First 3
```

### 结果

```
ffmpeg version 8.1.3  Copyright (c) 2000-2026 the FFmpeg developers
built with gcc 15.2.0 (GCC)
configuration: --enable-gpl --enable-libx264 ... --enable-libmp3lame ...
```

`ffmpeg -hide_banner -filters | findstr /i "loudnorm ebur128 astats"` 三个滤镜都在，说明这份构建足够做响度验收。

## 3. Python：系统 3.13 不能用

ACE-Step 1.5 的 `pyproject.toml` 写死 `requires-python = ">=3.11,<3.13"`，而本机系统 Python 是 3.13。**不要改系统 Python**，单独装一个 3.11 到 `E:\animime_tool\python311`：

```powershell
$exe = "$env:TEMP\python-3.11.9-amd64.exe"
curl.exe -L --retry 5 -o $exe 'https://registry.npmmirror.com/-/binary/python/3.11.9/python-3.11.9-amd64.exe'
Start-Process -Wait -FilePath $exe -ArgumentList @(
  '/quiet','InstallAllUsers=0','TargetDir=E:\animime_tool\python311',
  'Include_launcher=0','Include_pip=1','Include_test=0','PrependPath=0',
  'Shortcuts=0','AssociateFiles=0'
)
& 'E:\animime_tool\python311\python.exe' -V   # Python 3.11.9
```

`Include_launcher=0` + `PrependPath=0` 是有意的：不动系统 `py` 启动器和 PATH，这个 Python 只给 ACE-Step 用。

## 4. 验收

```powershell
node -v            # v22.23.5
npm -v             # 10.9.9
ffmpeg -version    # 8.1.3
ffprobe -version   # 8.1.3
```

三项都通，系统级部分就完成了。
