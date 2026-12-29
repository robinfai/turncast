<p align="center"><img src="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_128.png" width="92" alt="Turncast"></p>

# Turncast

在编程 Agent 完成一轮回复后，猜猜你准备输入的下一句话。Turncast 是一款 Flutter macOS 桌面应用。你可以看到建议来自哪个 Agent、哪个会话、哪一轮，查看相似的历史场景，再用真实下一句核对预测。建议只供查看和复制，应用不会自动提交消息或执行命令。

[下载 macOS 版](https://github.com/robinfai/turncast/releases/download/v1.0.0/Turncast-1.0.0-3-arm64.zip) · [版本说明与 SHA-256 校验](https://github.com/robinfai/turncast/releases/tag/v1.0.0) · [交互演示与开发手记](https://robinfai.github.io/turncast/) · [数据流与复现方法](docs/architecture.md)

## 安装 macOS 版

Turncast 1.0.0（构建 3）适用于搭载 Apple 芯片、运行 macOS 14 或更高版本的 Mac。应用已使用 Developer ID 签名并通过 Apple 公证，包含独立的 Hook 接收器，无需安装 Flutter 或 Dart。

1. 解压 ZIP，将 `Turncast.app` 拖入「应用程序」后再打开。升级时先退出旧版，替换原路径的应用，保留记录库。
2. 首次启动时点击「选择记录库」。在打开的 Application Support 目录中新建并选择 `Turncast` 文件夹。已有记录时选择原来的 `Turncast` 或其中的 `History.turncast`。
3. 在「Hook 管理」注册要使用的 Agent。使用 Codex 时，在 `/hooks` 中核对并信任 Turncast 的 Stop 命令。新安装默认关闭自动联网。

## 能做什么

| 入口 | 本地处理 | 可选模型调用 |
| --- | --- | --- |
| Codex Stop | 事件去重，立即给出规则或历史建议 | 明确开启后，仅对新回合自动使用 DeepSeek |
| Codex 链接 | 粘贴裸链接或 Markdown 链接，选择一个已完成回合 | 预览拟发送的文本，手动确认调用 |
| Claude Code Stop | 从本机接收的 Claude Code 记录中提取上下文 | 手动选择服务商，不读取 Codex 历史索引 |
| 模型对比 | 复用已保存的预测输入，保留主预测 | 每次由用户确认，记录模型参数与输入摘要 |

在 **Hook 管理 → 预测模式** 选择 Codex 新回合的处理方式。按 ⌘L 粘贴会话链接时可单独切换。同一会话同一轮的两种链接预测分开保存。两种模式都只读取到选定回合完成时，目标下一句只用于事后核对。

| 模式 | 模型看到的内容 | 跨会话检索 |
| --- | --- | --- |
| Native | 按日志顺序逐条传递可见的用户输入、助手进度和最终回复，最后追加预测指令 | 关闭 |
| Enhanced（默认） | 把连续的最近最多 8 轮对话和历史样例填入统一模板，作为一条用户消息发送 | 最多 5 个更早的其他会话 |

Native 是对可见对话的近似重建。它不调用 Codex 内部服务，也无法复用其缓存、私有指令、上下文压缩、推理与工具状态。只处理文本，过滤敏感片段，单条文本最多约 12,000 字符，整个历史窗口最多 64,000 字符。命令行的 `bin/analyze_link.dart` 也支持 `--native`。

## 从源码运行

需要 macOS、Xcode、带 Dart 3.12.2 或更高兼容版本的 Flutter SDK，以及 Homebrew 的 `zstd`。部署目标为 macOS 12，实际开发环境还需满足所用 Flutter 和 Xcode 的要求。首次运行请确认 `flutter doctor` 中的 macOS 工具链正常。

```sh
git clone https://github.com/robinfai/turncast.git
cd turncast
brew install zstd jq
flutter pub get
flutter analyze
flutter test
mkdir -p build/helper
dart compile exe bin/hook.dart -o build/helper/turncast-hook
dart compile exe bin/analyze_link.dart -o build/helper/analyze_link
flutter build macos --release --no-pub
sh tool/seal.sh
```

构建不会注册 Hook。`tool/seal.sh` 用本地临时签名验证构建产物，未进行 Apple 公证。下列命令适用于首次本机安装，已有安装时先退出应用并保留原数据目录。

```sh
umask 077
support="$HOME/Library/Application Support/Turncast"
mkdir -p "$HOME/Applications" "$support/History.turncast"
ditto build/macos/Build/Products/Release/Turncast.app "$HOME/Applications/Turncast.app"
install -m 700 build/helper/turncast-hook "$support/turncast-hook"
open -a "$HOME/Applications/Turncast.app" "$support/History.turncast"
```

1. 在 **Hook 管理** 中选择需要的 Agent，按提示授权相应目录并注册。Codex 使用 `~/.codex`，Claude Code 使用 `~/.claude`。目前只支持默认目录与本机可读会话。
2. 在 Codex 的 `/hooks` 检查并信任已安装的 Stop 命令。完成一次普通对话，在 **预测记录** 查看对应会话。窗口关闭时独立接收器仍可运行。
3. 按 ⌘L 尝试链接预测。可选择本地预览，或确认一次模型请求。在 **会话与事件** 中查看回合、候选池大小与输入摘要。
4. 暂停可停止接收新记录。卸载前先在 **Hook 管理** 移除注册，之后再移走应用和接收器。注册操作会备份已有的 Agent 配置，请妥善保管备份。

## 模型与隐私

- **新安装默认关闭自动联网。** 可只使用本地建议。勾选 Codex 自动预测后，后台按所选模式发送数据到 `api.deepseek.com`。Native 可能发送更长的当前对话。Enhanced 的当前对话约 12,000 字符，历史示例含当时真实的下一句，可能跨项目。切换已启用的自动模式需再次确认，取消待处理的旧模式任务。调用可能产生费用。
- 自动路径固定使用 DeepSeek Responses、`deepseek-flash` 和 `high`。独立进程读取 `DEEPSEEK_API_KEY`，缺少密钥会等待客户端。请通过安全的环境变量管理方式提供凭据。手填密钥仅在当前进程中保留，不要写入项目文件。
- 手动路径支持 Responses、Chat Completions、Anthropic Messages、Gemini generateContent 和 Ollama Chat。不同服务商与模型可用性取决于服务端。见 [协议与预设](lib/model_config.dart)。
- 历史、当前对话、完整预测提示词、**符合时点条件的候选片段**、结果和评价均可在本机以明文保存。历史文件位于 `~/Library/Application Support/Turncast/History.turncast/`。只将选中的样例放入模型请求。清空记录会清除快照与索引，原始会话保留，日后可重建索引。
- 过滤器不能识别所有敏感信息。处理保密项目时请关闭自动调用，手动发送前先检查预览。不要将历史目录、会话日志、真实请求或密钥加入仓库。

## 不用 API Key 验证

以下命令使用临时目录与合成会话，要求已编译接收器。它们不注册到真实 Agent，不请求外部模型。

```sh
bash tool/smoke.sh
python3 tool/check_stop.py
flutter test test/snapshot_test.dart
```

如本机已有新版本生成的预测快照，可运行 `dart run tool/verify_replay.dart`。它只读本机历史，核对 Native 的消息序列或重新计算 Enhanced 的检索顺序和提示词，仅打印通过与失败的条数。没有快照或核对失败时返回非零退出码。

## 源码导航

- [Stop 接收器](bin/hook.dart) 与 [后台任务状态](lib/core/automatic.dart)
- [回合解析](lib/core/thread.dart)、[时点窗口](lib/core/forecast.dart)、[索引](lib/core/memory.dart) 与 [检索和提示词](lib/core/dynamic.dart)
- [回放快照](lib/core/snapshot.dart)、[模型适配](lib/remote.dart) 与 [Flutter 工作区](lib/main.dart)

`main` 保存应用源码和工程说明。`gh-pages` 是独立的静态网站分支，演示全部使用虚构数据。
