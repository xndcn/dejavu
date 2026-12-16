# DéjàVu

[![CI](https://github.com/xndcn/dejavu/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/xndcn/dejavu/actions/workflows/ci.yml)

DéjàVu 是面向 4D4Y 的 Flutter 阅读客户端，支持 Android 和 Linux。登录后可以浏览论坛、离线阅读已缓存的帖子，并使用 AI 摘要和追问。

## 下载 Android 版

在 [Releases](https://github.com/xndcn/dejavu/releases) 选择最新的 `main` 预发布版，下载以 `arm64-v8a.apk` 结尾的文件。需要 Android 8.0 或更高版本的 ARM64 设备。可对照同一版本的 `SHA256SUMS` 校验下载。加密符号包仅供维护者排查崩溃，安装时无需下载。

使用调试签名的本地构建与预发布版签名不同，无法直接互相覆盖。卸载前请备份本地数据。

## 本地开发

使用 Flutter 3.50.1，从仓库根目录运行以下命令。

```sh
flutter pub get --enforce-lockfile
./tool/check.sh
cd apps/dejavu
flutter run -d linux
```

[架构与发布流程](docs/specs/architecture.md) · [功能规格](docs/specs/index.md) · [协作指南](AGENTS.md) · [MIT 许可](LICENSE)
