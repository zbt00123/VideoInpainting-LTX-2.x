### 使用方法

1. 下载并解压下方的 `VideoInpainting-LTX-2.3.zip`。
2. 关闭 ComfyUI，双击 `首次运行.cmd`，选择 ComfyUI 安装目录。
3. 依次点击 **检查依赖 → 安装依赖 → 下载模型**。
4. 完成后重启 ComfyUI，并刷新浏览器。
5. 把 `视频局部重绘\视频局部重绘_LTX-2.3.json` 拖入 ComfyUI。
6. ① 导入视频，② 用鼠标框选要擦除的区域，点击“运行”，在 ⑤ 查看分屏对比。

**成片位置：** 默认保存在 `ComfyUI/output/video`；在 ⑤ 填写保存目录后，成片会自动移动到指定位置。

**提示：** 首次安装需要约 79 GB 模型和约 100 GB 可用磁盘；显存不足时把 ③ 的输出倍率改为 `0.8` 或 `0.6`。

完整说明与截图见 [README](https://github.com/zbt00123/VideoInpainting-LTX-2.3#readme)。
