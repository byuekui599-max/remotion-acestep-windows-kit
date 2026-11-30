# 02 · Remotion 4.0.537 工程

## 为什么锁 4.0.537

技能包 `remotion-kit`（`Scene.tsx`、`SceneStack.tsx`、`audio.tsx`、`timeline.ts`）是按 **4.0.537** 的接口核读编写的。Remotion 的 API 在 4.x 内小步变化，混用版本最容易踩的是 `<Sequence>` 的 `layout` 与 `premountFor` 行为、以及 `interpolate` 的 extrapolate 默认值。**所有 `remotion` / `@remotion/*` 必须同版本**，`npx remotion versions` 会直接检查这一点。

## 依赖清单

```json
{
  "dependencies": {
    "@remotion/cli": "4.0.537",
    "@remotion/media-utils": "4.0.537",
    "react": "18.3.1",
    "react-dom": "18.3.1",
    "remotion": "4.0.537"
  },
  "devDependencies": {
    "@types/react": "^18.3.0",
    "@types/react-dom": "^18.3.0",
    "typescript": "5.9.3"
  }
}
```

不需要的包（本片场景）：

| 包 | 结论 |
|---|---|
| `three` / `@remotion/three` / `@react-three/fiber` | 本片是 2D/WebGL2 平面合成，不走 3D 场景 |
| `@remotion/transitions` | 技能包里的 `SceneStack.tsx` 是独立实现 |
| `@remotion/layout-utils` | 同上，未使用 |
| `@remotion/captions` | 包内 `captions.tsx` 是纯 React 组件，不用官方 SRT/ASR 工具 |
| `@remotion/paths` | 仅当直接复用 `craft/lineart/` 的线描路径组件时才装 |

## 最小工程结构

```
remotion-app\
  package.json
  tsconfig.json
  remotion.config.ts
  src\
    index.ts        registerRoot(RemotionRoot)
    Root.tsx        <Composition id="Hello" component={Hello} durationInFrames={90} fps={30} width={1920} height={1080}/>
    Hello.tsx       实际画面
```

`tsconfig.json` 关键项：

```json
{
  "compilerOptions": {
    "target": "ES2018",
    "module": "ESNext",
    "jsx": "react-jsx",
    "strict": true,
    "noEmit": true,
    "skipLibCheck": true
  },
  "include": ["src"]
}
```

`remotion.config.ts`：

```ts
import { Config } from "@remotion/cli/config";
Config.setVideoImageFormat("jpeg");
Config.setOverwriteOutput(true);
```

## 安装与首次渲染

```powershell
cd E:\animime_tool\remotion-app
npm install --no-fund --no-audit      # 实测 256 个包 / 23 秒（npmmirror）
npx tsc --noEmit                      # 类型检查
npx remotion versions                 # 必须全部 4.0.537
```

第一次执行 `still` 或 `render` 时，Remotion 会从 `storage.googleapis.com` 下载 **Chrome Headless Shell 157.0.8080.0**（120 MB，约 1.5 MB/s），解压到：

```
remotion-app\node_modules\.remotion\chrome-headless-shell\win64\chrome-headless-shell-win64\chrome-headless-shell.exe
```

要点：

- 下载**跟着工程目录走**，换新工程会重新下 120 MB。想省流量可以把整个 `node_modules\.remotion` 复制过去。
- 如果公司网络挡 `storage.googleapis.com`，可以预先把 `chrome-headless-shell` 放进该目录，Remotion 检测到就跳过下载。
- 渲染用的 FFmpeg 是 Remotion 自带的（`@remotion/compositor-win32-x64-msvc`），与系统 PATH 的 FFmpeg 互不影响。

## 常用命令

```powershell
npm run dev                                              # Studio 预览（http://localhost:3000）
npx remotion still  src/index.ts Hello out\a.png --frame 30
npx remotion render src/index.ts Hello out\hello.mp4
npx remotion render src/index.ts Hello out\part.mp4 --frames=0-59   # 只渲前 60 帧
npx remotion render src/index.ts Hello out\hi.mp4 --crf=16 --concurrency=4
```

## 验收脚本（PowerShell）

```powershell
$env:PATH = 'E:\animime_tool\node;' + $env:PATH
cd E:\animime_tool\remotion-app
npx remotion still src/index.ts Hello out\still-frame.png --frame 30
if (-not (Test-Path out\still-frame.png)) { throw 'still failed' }
npx remotion render src/index.ts Hello out\hello.mp4 --frames=0-59
ffprobe -v error -show_entries format=duration,size:stream=codec_name,width,height,r_frame_rate -of default=noprint_wrappers=1 out\hello.mp4
```

实测输出：`codec_name=h264`、`width=1920`、`height=1080`、`r_frame_rate=30/1`、`duration=2.000000`、`size=133624`。

## 常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| `npx` 报「禁止运行脚本」 | PowerShell 执行策略 | 见 01 文档的 `RemoteSigned` |
| `npx remotion versions` 版本不一致 | 某个 `@remotion/*` 没锁版本 | 全部改成 `4.0.537` 后重装 |
| 渲染卡在 `Downloading Chrome Headless Shell` | 网络到 `storage.googleapis.com` 慢 | 等待或用代理；也可手动放置浏览器 |
| `Cannot find module '@remotion/compositor-…'` | `npm install` 被镜像漏装可选依赖 | 删 `node_modules` 重装，注意 `--no-optional` 不要加 |
