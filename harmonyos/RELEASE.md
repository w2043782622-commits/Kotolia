# HarmonyOS 上架准备

## 1. 构建原生库

`harmonyos/entry/libs` 不随仓库分发，发布前先重新编译共享核心：

```sh
native/scripts/build-ohos.sh
```

产出 `arm64-v8a` 和 `x86_64` 的 `libkotolia_core.so`、`libonnxruntime.so`、`libsherpa-onnx-c-api.so`。

## 2. 配置签名

1. 在 [AppGallery Connect](https://developer.huawei.com/consumer/cn/service/josp/agc/index.html) 创建应用，包名为 `com.siulyn.kotolia`。
2. 申请发布证书（`.cer`）、Profile（`.p7b`），并导出 `.p12`。
3. 在 `build-profile.json5` 中填入签名配置（**不要提交证书和密钥**）：

```json5
"signingConfigs": [
  {
    "name": "release",
    "type": "HarmonyOS",
    "material": {
      "certpath": "release.cer",
      "storePassword": "<encrypted>",
      "keyAlias": "<alias>",
      "keyPassword": "<encrypted>",
      "profile": "release.p7b",
      "signAlg": "SHA256withECDSA",
      "storeFile": "release.p12"
    }
  }
]
```

4. 在 `products[0]` 上把 `"signingConfig"` 指向 `"release"`。

签名材料应放在本地（例如 `harmonyos/signing/`），仓库的 `.gitignore` 已排除证书、密钥和该目录。

## 3. 出包

```sh
devecocli build --build-mode release
```

产物位于 `harmonyos/entry/build/default/outputs/default/`。未配置签名时只会得到 `entry-default-unsigned.hap`，不能上传。

## 4. 上传前检查

- `AppScope/app.json5`：`versionCode` 每次上架递增，`versionName` 与发布说明一致。
- `entry/src/main/module.json5`：权限仅声明实际使用的项（当前为 `ohos.permission.INTERNET`）。
- 资源：`AppScope` 与 `entry` 的 `base`、`zh_CN`、`ja_JP` 字符串齐备；应用图标为 216×216 及以上。
- 合规：准备隐私政策链接、权限用途说明、内容分级；说明云端翻译只发送字幕文本，不上传视频、音频或声纹。
- 设备验证：手机、平板、2in1 至少各验证一次安装、启动、导入、播放和字幕生成。
- 本地化：界面语言三语切换后再走一遍主要流程。

## 5. 已知未完成项

- 云端翻译编辑器已实现，但尚未用真实服务完成端到端往返验证。
- 长按倍速仅脚本注入无法验证，需真机手指验证。
- 尚未接线：`preview*`、`streamRange/streamCipher`、`resumePlan/rangePlan/captionPlan`、`watch/listen`、`seriesOrder/moveMedia`、`voiceprintUsage`。
