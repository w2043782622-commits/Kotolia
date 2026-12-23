# 原生依赖

## 双人语音分离模型

Kotolia 按需下载 [welcomyou 转换的 Conv-TasNet SepClean 16 kHz ONNX 文件](https://huggingface.co/welcomyou/convtasnet-libri2mix-16k-onnx/tree/da50e0fa7789356790994bc898290134fef5d42d)，保留原文件及其 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 许可。文件名、版本、SHA-256 与应用内署名见[模型清单](../resources/MODELS_MANIFEST.json)。

[原始模型](https://huggingface.co/JorisCos/ConvTasNet_Libri2Mix_sepclean_16k)由 Joris Cosentino 以 Libri2Mix 的 sep_clean 任务训练。原模型许可正文标注 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)，页面标签标注 CC BY-SA 4.0。其引用的 [LibriSpeech ASR corpus](https://www.openslr.org/12/) 由 Vassil Panayotov 等人提供，遵循 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。发布时保留 [NOTICE](../../NOTICE) 中的署名及许可链接。

## 网络协议库

[网络适配器](../remote/)使用 Go 编译，iOS 链接静态归档，Android 打包独立动态库。应用内附带 [Go 运行时和协议依赖声明](remote/KotoliaRemoteNotices.txt)。升级依赖后，请一并更新 go.mod、go.sum 和声明文件。

## 原生库

FFmpeg 版本和摘要见 [ffmpeg.lock](../scripts/ffmpeg.lock)，配置由 [build.sh](../scripts/build.sh) 生成。构建使用静态链接，禁用了 GPL、nonfree、联网和外部协议。对应许可文本在本目录。发布前需准备相应源码与可重新链接的对象及说明。

[deps.py](../scripts/deps.py) 记录了 llama.cpp、bzip2、SQLite、nlohmann/json、SHA-256、sherpa-onnx 及其内含 ONNX Runtime 的来源和校验值。sherpa-onnx 取自上游平台包的原生二进制目录。构建不启动 Dart 或 Flutter。发布前应按最终产物核查每个第三方组件的许可证和通知。模型由用户按需下载，模型授权单独核对。
