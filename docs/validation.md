# Dejavu — 全链路验证与双端构建报告（M5.3）

> 验证日期：2026-11-27  
> 环境：Ubuntu 22.04.4 LTS (linux-x64) · Flutter 3.50.1 · Dart 3.14.0 · Android SDK 36.0.0 · Clang 18.1.8

## 1. 全仓质量门禁（`./tool/check.sh`）
- **代码格式**：`dart format --output=none --set-exit-if-changed .` — **0 差异**
- **静态分析**：`flutter analyze` — **0 issues**
- **Fixtures 隐私安全门禁**：`dart run tool/scrub_fixture.dart --verify` — **20 个真实脱敏 GBK Fixture 全部通过**
- **纯 Dart 核心包行覆盖率（要求 ≥ 80%）**：
  - `forum_core`：**89.97%**（673 / 748 lines）
  - `discuz7_adapter`：**90.98%**（948 / 1042 lines）
  - `ai_core`：**86.53%**（681 / 787 lines）
  - `forum_store`：**86.21%**（950 / 1102 lines）
- **Flutter UI 与端到端测试**：
  - `packages/dejavu_ui`：5/5 通过（含 Paper/Obsidian WCAG AAA/AA 对比度、`adaptForumColor`、Forui 桥接）
  - `apps/dejavu`：17/17 通过（字体资产、登录与会话抢跑、列表 320px/1.5x 与买卖徽标、阅读画布 8+5 IR 渲染与暗房画廊、单帖 AI 摘要流式/取消/`[n]` 跳楼、每日简报与两阶段热帖雷达、焦点安全快捷键与 `Ctrl+K` 命令面板、偏好设置与 Linux `libsecret` 降级与 RFC 4180 CSV 导出、前插页锚点 `≤ 0.5px` 收敛与 150 楼长帖流畅滚动、320px/1.5x 全页零溢出与离线/会话过期回归）

## 2. 双端 Release 构建产物体检

| 目标平台 | 构建命令 | 产物路径 | 结果 |
|---|---|---|---|
| **Linux Desktop (x64)** | `flutter build linux --release` | `apps/dejavu/build/linux/x64/release/bundle/dejavu` | **通过**（纯 Dart `flutter_secure_storage_linux` 免 `libsecret-1-dev` 编译依赖） |
| **Android (Release APK)** | `flutter build apk --release` | `apps/dejavu/build/app/outputs/flutter-apk/app-release.apk` (73.1 MB) | **通过**（`lucide.ttf` 瘦身 97.7%，`MaterialIcons` 瘦身 99.9%，原生 Android Keystore） |

## 3. 真实在线只读冒烟测试（4D4Y + OpenAI `gpt-6.1-terra`）

> 说明：凭据与 `/tmp/key` 仅通过运行时环境变量与临时文件传入，绝未写入仓库或日志。

1. **4D4Y 真实只读登录与解析**：
   - 登录验证：`4D4Y_LOGIN_OK`（`site=4d4y`）
   - 列表拉取：Discovery (`fid=2`) 返回 **75 条主题 + 2 个动态子版块**；Buy & Sell (`fid=6`) 返回 **75 条主题**
   - 实帖解析：`tid=3478223` 返回 9 楼，Canonical `Content.validate()` **0 错误**
2. **OpenAI `gpt-6.1-terra` AI Trio 全链路实测**：
   - 连通性测试：`AI_CONN_OK`（延迟 `3300ms`）
   - 单帖流式总结（`ThreadSummaryService`）：`154` 流式 Delta，`654` tokens，完整持久化 `9` 条 `[n] -> postId` 映射
   - 热帖雷达两阶段聚类（`HotRadarService`）：Stage 1 本地排序 `30` 篇 → Stage 2 LLM 语义聚类与编辑推荐语 `15` 篇
   - 每日社区简报（`DailyDigestService`）：覆盖 `120` 篇当日活跃帖，提取 `13` 条可点击 `DigestHighlight` 看点，输出 `1280` 字结构化早报
