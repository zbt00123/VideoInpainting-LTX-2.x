# 视频局部重绘 · LTX-2.3

基于 [ComfyUI](https://github.com/Comfy-Org/ComfyUI) 与 [LTX-2.3](https://github.com/Lightricks/LTX-2) 的本地视频局部重绘工作流：上传一段视频，框选水印、Logo、字幕或不需要的物体，由模型分段重绘并补全背景，最后通过原片/结果分屏对比检查效果。

**下载：** 前往 [Releases](https://github.com/zbt00123/VideoInpainting-LTX-2.3/releases/latest) 下载 `VideoInpainting-LTX-2.3.zip`。压缩包包含一键安装脚本、工作流、两个自定义节点包和离线使用说明。

## 功能特性

- **导入即用**：支持常见视频格式，MOV 等格式首次会自动转为 MP4。
- **可视蒙版**：在视频画面上拖框绘制，支持区域重绘、字幕笔画模式和关键帧。
- **分段渲染**：长视频自动切段，并在后台日志中显示分段进度。
- **对比输出**：左右拖动分割线对比原片与结果，成片可保存到默认目录或自定义目录。
- **安装向导**：Windows 下自动部署节点、安装 Python 依赖并下载模型。

## 工作流结构

[![ComfyUI 工作流总览](assets/workflow-overview.png)](assets/workflow-overview.png)

> 为方便查看结构，截图显示了节点之间的连接线。安装包中的工作流为保持界面整洁，默认隐藏连接线，不影响执行。截图使用程序生成的原创抽象样片。

| 阶段 | 节点 | 作用 |
| --- | --- | --- |
| ① 导入视频 | `VRLoadVideo` | 选择或上传视频；MOV 等格式自动转成 MP4，并显示预览。 |
| ② 绘制蒙版 | `VRMaskPainter` | 在视频上框选需要重绘的区域，可添加关键帧、羽化和外扩。 |
| ③ 输出倍率 / ④ 提示词 | `VRScale` / `VRPrompt` | 按原分辨率倍率输出并给出补全提示词；一般保持默认即可。 |
| ④ 分段渲染 | `VRRender` | 加载 LTX-2.3、LoRA 与文本编码器，逐段重绘并合成带原音轨的 MP4。 |
| ⑤ 对比输出 | `VRCompare` | 显示原片/结果分屏对比，并将成片保留在默认目录或移动到指定保存目录。 |

数据流：`VRLoadVideo` 同时为 `VRMaskPainter`、`VRScale` 和 `VRCompare` 提供视频；`VRRender` 接收原视频、蒙版、宽高和提示词，输出的 `result_path` 再交给 `VRCompare` 显示结果。

成片保存规则：

- **保存目录留空**：成片保存在 `ComfyUI/output/video`。
- **填写保存目录**：渲染完成后成片先写入 `output/video`，再由 `VRCompare` 自动移动到指定目录；重名时追加 `_01`、`_02` 等序号，不覆盖现有文件。
- 相对路径会相对于 `ComfyUI/output` 解析；建议填写绝对路径或使用“选择保存目录”。

## 界面预览

> 以下截图使用程序生成的原创抽象动态样片，并叠加自创的演示唱词水印。样片和唱词均不属于任何第三方作品，仅用于展示界面和操作方式，不代表模型的实际处理效果。

### 导入视频

![导入视频节点与视频预览](assets/import-video.png)

在 ① 中点击文件框选择 `input` 目录里的视频，或点击右侧上传按钮。节点会显示视频预览与分辨率；MOV 等浏览器不易播放的格式会自动转为 MP4，转码完成后画布会自动刷新。

### 编辑 Mask

![在原创样片上框选唱词水印的蒙版](assets/mask-editor.png)

在 ② 的画面中按住鼠标左键拖动即可创建矩形蒙版。选中的蒙版为黄色并带有 8 个缩放手柄，未选中的蒙版为蓝色。

**蒙版编辑技巧：**

- **创建与调整**：空白处拖动画出新蒙版；拖动内部移动位置；拖动四角或四边手柄缩放。
- **区域重绘 vs 字幕模式**：水印、Logo 和不想要的物体选“区域重绘（水印/Logo）”；字幕选“仅擦除字幕文字”，该模式只取文字笔画，需要 `opencv-python`。
- **外扩与羽化**：`expand` 向外扩展蒙版，`feather` 柔化边缘。边缘残留可适当增大 `expand`，但不要覆盖到无需改动的区域。
- **静态与动态蒙版**：只有一个关键帧时蒙版是静态的；点击“加关键帧”后，在非关键帧时间调整蒙版会自动记录新关键帧，适合移动水印或遮挡物。
- **删除规则**：选中整个 Mask 按 `Delete` / `Backspace` 会删除整个蒙版；只有先单击关键帧菱形，再按删除键才会删除该关键帧，且至少保留最后一个关键帧。
- **撤销**：焦点在蒙版编辑区时按 `Ctrl+Z`（macOS 为 `Command+Z`），最多可撤销最近 50 步。

### 分屏对比

![VRCompare 原片与结果分屏对比](assets/compare.png)

运行完成后，在 ⑤ 中点击播放，左右拖动白色分割线即可对比“原片”和“结果”。截图将分割线拖到画面左侧约 1/4 处：左侧原片可见横贯画面中央的长句演示唱词水印“跟着节拍，点亮此刻，让蓝橙光影在旋律里轻轻地流动，把这一瞬写成歌”的左段，右侧为同一原创样片去掉唱词后的干净画面，可直观看到擦除前后的分屏效果；这是文档用合成对照素材，不代表模型实际输出。预览视频是临时文件，ComfyUI 重启或清理 temp 后可能被删除，重新运行一次工作流即可。

## 模型清单

模型不包含在节点压缩包中，需要单独下载。文件位置相对 ComfyUI 的 `models` 目录；四个模型合计约 79.4 GB。

| 模型名称 | 官方下载 | 镜像下载 | 存放位置 |
| --- | --- | --- | --- |
| LTX-2.3 BF16 主模型<br>`ltx-2.3-22b-dev.safetensors`<br>约 43.0 GiB | [官方](https://huggingface.co/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-dev.safetensors) | [镜像](https://hf-mirror.com/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-dev.safetensors) | `models/checkpoints/ltx-2.3-22b-dev.safetensors` |
| LTX-2.3 蒸馏加速 LoRA<br>`ltx-2.3-22b-distilled-lora-384-1.1.safetensors`<br>约 7.1 GiB | [官方](https://huggingface.co/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-distilled-lora-384-1.1.safetensors) | [镜像](https://hf-mirror.com/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-distilled-lora-384-1.1.safetensors) | `models/loras/ltx-2.3-22b-distilled-lora-384-1.1.safetensors` |
| LTX-2.3 局部重绘 IC-LoRA<br>`ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors`<br>约 1.2 GiB | [官方](https://huggingface.co/Lightricks/LTX-2.3-ICLoRA-In-Outpainting/resolve/main/ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors) | [镜像](https://hf-mirror.com/Lightricks/LTX-2.3-ICLoRA-In-Outpainting/resolve/main/ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors) | `models/loras/ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors` |
| Gemma 3 12B BF16 文本编码器<br>`gemma_3_12B_it.safetensors`<br>约 22.7 GiB | [官方](https://huggingface.co/Comfy-Org/ltx-2/resolve/main/split_files/text_encoders/gemma_3_12B_it.safetensors) | [镜像](https://hf-mirror.com/Comfy-Org/ltx-2/resolve/main/split_files/text_encoders/gemma_3_12B_it.safetensors) | `models/text_encoders/gemma_3_12B_it.safetensors` |

> 局部重绘 IC-LoRA 是受限（Gated）模型：使用官方线路前需先登录 Hugging Face 同意模型许可并配置 `HF_TOKEN`，也可以使用镜像或在安装向导中选择手动下载。

## 部署方法

### 环境要求

- 已安装 [ComfyUI](https://github.com/Comfy-Org/ComfyUI)，本工作流已在 ComfyUI 0.50.0 验证。
- NVIDIA GPU；按上游建议预留 32 GB 及以上显存和约 100 GB 磁盘空间。
- 初次安装需要联网获取 Python 依赖和模型。
- Windows 10/11 可使用一键安装脚本；macOS、Linux 或想自行管理环境时按“手动安装”操作。

### 方式一：Windows 一键安装（推荐）

1. 关闭正在运行的 ComfyUI。
2. 打开 [Releases](https://github.com/zbt00123/VideoInpainting-LTX-2.3/releases/latest)，下载 `VideoInpainting-LTX-2.3.zip` 并解压。
3. 双击解压目录中的 `首次运行.cmd`，选择 ComfyUI 安装目录（例如 `D:\AI\ComfyUI_windows_portable`）。
4. 点击 **检查依赖**，然后按提示依次完成：
   - **安装依赖**：把两个自定义节点包部署到 `ComfyUI/custom_nodes`，并安装 Python 依赖和视频转码组件。
   - **下载模型**：选择“自动下载”会测速并断点续传；也可以选“手动下载”，按提示放置到上面的模型位置。
5. 显示安装完成后重新启动 ComfyUI，并在浏览器中刷新页面。
6. 把 `视频局部重绘\视频局部重绘_LTX-2.3.json` 拖入 ComfyUI，或通过“工作流 → 打开”加载。

### 方式二：手动安装（通用）

1. 保持 ComfyUI 已关闭。将压缩包内 `视频局部重绘\ComfyUI-VideoRemoval.zip` 和 `ComfyUI-LTXVideo.zip` 分别解压到 `ComfyUI/custom_nodes`，解压后应有 `custom_nodes/ComfyUI-VideoRemoval/__init__.py` 和 `custom_nodes/ComfyUI-LTXVideo/__init__.py`。
2. 使用 ComfyUI 的 Python 安装依赖：

   ```bash
   <ComfyUI 使用的 Python> -m pip install -r <ComfyUI>/custom_nodes/ComfyUI-LTXVideo/requirements.txt
   <ComfyUI 使用的 Python> -m pip install opencv-python imageio-ffmpeg av
   ```

3. 按上方“模型清单”下载并放置四个模型文件。
4. 重新启动 ComfyUI，刷新浏览器，加载 `视频局部重绘\视频局部重绘_LTX-2.3.json`。
5. 首次使用如提示缺少节点，请先查看启动日志中 `ComfyUI-LTXVideo` 是否出现 `IMPORT FAILED`；没有出现且依赖齐全时，重启 ComfyUI 即可。

### 开始使用

1. 在 ① 导入视频，等待 ② 出现画面。
2. 在 ② 框选要重绘的区域，按需调整 `expand` 和 `feather`。
3. ③、④ 一般保持默认。显存不足时优先把 ③ 的输出倍率调到 `0.8` 或 `0.6`。
4. 点击右上角“运行”。完成后在 ⑤ 分屏对比，按需设置保存目录。

## 免责声明

- 请仅处理你拥有版权或已获得明确授权的视频素材，尊重版权、肖像权、隐私权及平台规则。
- 本项目仅用于合法的视频修复与创作，请勿用于去除他人作品的版权水印、搬运、盗用或其他侵权用途。
- 使用者应自行确认素材来源与授权，并自行承担因使用本项目产生的相应责任。

## 疑难解答

### 启动后找不到 VR 节点，或工作流提示缺少节点

确认两个节点包都解压到了 `custom_nodes` 下，而不是让压缩包多套了一层目录。然后检查 ComfyUI 启动日志中是否出现 `IMPORT FAILED`，重新运行“首次运行.cmd”的“安装依赖”，完全重启 ComfyUI 并刷新浏览器。

### `ComfyUI-LTXVideo` 导入失败或提示缺少 Python 包

通常是依赖未安装完整。Windows 请再次运行 `首次运行.cmd` 并点击“安装依赖”；手动部署请确认 `requirements.txt` 和 `opencv-python`、`imageio-ffmpeg`、`av` 都已使用 ComfyUI 的同一个 Python 安装。缺少 `kornia`、`colour-science`、`transformers` 等包时，工作流内部调用的 LTX 节点无法注册。

### 模型下载失败、返回 403 或速度很慢

先检查网络或代理，再点击“下载模型 → 自动下载”即可续传，已生成的 `.part` 文件不会浪费。局部重绘 IC-LoRA 为受限模型，需要先在 Hugging Face 同意许可并配置 `HF_TOKEN`，或**使用镜像/手动下载**。四个模型的磁盘占用约 79.4 GB，请确认空间充足。

### 模型下拉框为空，或工作流里的模型显示缺失

确认文件名和存放目录与“模型清单”完全一致，注意 `checkpoints`、`loras`、`text_encoders` 三个子目录不要放错。放好后完全重启 ComfyUI，再刷新浏览器；仅刷新页面不会重新扫描模型目录。

### 显存不足（CUDA out of memory）

先把 ③“输出倍率”从 `1.0` 降到 `0.8` 或 `0.6`，关闭其他占用显存的程序后重试。`chunk_frames` 保持默认 `0`（自动分段），不建议通过把每段降到 49 帧来解决显存问题，这通常会变慢。

### 蒙版没有效果，或者把整个蒙版删掉了

确认蒙版位于视频画面范围内，并且模式与目标匹配：水印、Logo 用“区域重绘”，字幕用“仅擦除字幕文字”。如果按 `Delete` 删除的是整个蒙版，可按 `Ctrl+Z` 撤销；要只删关键帧，请先单击时间线上的菱形关键帧，再按删除键。

### 指定保存目录后，在 `output/video` 找不到成片

这是正常现象：指定目录后，最终视频会在对比预览生成完成后自动移动过去。保存目录留空时才会留在 `ComfyUI/output/video`。目录选择器仅 Windows 桌面环境可用；macOS/Linux 请在 `output_dir` 文本框中直接填写绝对路径。若目录无写权限、磁盘已满或路径实际是文件，会直接报错。

### 分屏对比为空白，或提示临时文件已被清理

先确认已经点击“运行”并完整执行到 ⑤，不要只单独运行 `VRRender`。对比预览保存在 ComfyUI 的 `temp` 目录，重启服务或清理缓存后可能失效，重新运行一次完整工作流即可恢复。

### MOV 视频没有画面或一直未刷新

MOV 首次导入会先转码为 MP4，稍等几秒；完成后画布会自动刷新，也可点击“刷新背景”。如果仍失败，请确认 `av`、`imageio-ffmpeg` 和 `opencv-python` 已安装，或先把视频转换为 H.264/AAC 的 MP4 再导入。

### macOS 解压后中文文件名乱码

请使用 [Releases](https://github.com/zbt00123/VideoInpainting-LTX-2.3/releases/latest) 中的 `VideoInpainting-LTX-2.3.zip`：压缩包内的中文文件名使用 UTF-8 编码并带有 UTF-8 标志位，macOS 自带归档实用工具可以正确还原中文。不要使用来源不明的旧版解压工具重新打包。
