# click-by-ocr-text

First-party 示例技能：根据屏幕上的文字（OCR 识别结果）点击对应位置。

## 用途

给一句意图，例如 "click the Login button"，技能从 host 拿到当前帧的 OCR
结果（文本 + bbox），匹配目标文字，计算 bbox 中心，调用 `hid.write` 发送
鼠标点击事件。

## 所需 capability

- `screen.read` — 拉一帧 framebuffer 作为 OCR 输入回退
- `ocr.read` — 直接读 host OCR pipeline 的结果（首选）
- `hid.write` — 发送鼠标点击事件

## Trust tier

`first-party`：随 KVM Agent Hub 一起分发，默认无需人工 gate。

## 现状

当前仅 manifest + TypeScript stub（声明 intent，未编 WASM）。WASM 构建管线
和真实 OCR/HID 桥接预计 v0.2.0 接入。

## License

Apache-2.0
