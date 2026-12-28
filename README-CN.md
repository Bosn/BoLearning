# BoLearn

Mac App Store 沙盒版内置 8 节英文讲解的日语与 Go 阅读课，使用独立资料库，不执行代码或调用 Codex CLI。下文介绍源码版。[支持](docs/SUPPORT.md) · [隐私政策](docs/PRIVACY.md) · [模型服务](docs/specs/0.5.0.md)

[English](README.md) · **简体中文**

BoLearn 是一款以本地存储为主的 macOS 学习应用。告诉它你想做到什么，比如「用 Go 写一个命令行工具」或「用日语点午餐」。它会从这个目标倒推课程大纲，交给你修改，再根据你每天能抽出的时间安排新课和复习。

[![BoLearn「今天」页面，包含到期复习、接下来的课程和当天的学习时间](docs/screenshots/today.png)](docs/screenshots/today.png)

## 怎样用 BoLearn 学习

- **围绕想做成的事设计课程。** 写下自己的起点、目标和可用时间。你可以查看建议的章节和结课标准，用一句话提出修改，也可以亲自编辑大纲。
- **坐下来就知道该学什么。** 「今天」先排到期复习，再安排接下来的一课。你可以设定每周的学习日和课程目标日期。如果近期要专攻另一门课，也可以把这门课切换成只复习。
- **学什么，就练什么。** 读一段带例子的讲解，先试着回答，再揭晓答案。练编程时可以运行 Go 代码、提交测试。练日语时可以听读音、选词义。遇到卡点，可以让课程导师针对眼前这道题给一个提示。
- **看清哪些知识还能独立回忆起来。** 独立答对后，知识点的复习间隔会从 1 天逐步增长到 120 天。答错、猜对或借助提示的内容会保留在待复习队列里。技能图谱会标出需要巩固的知识点，也能查看通过技能挑战的答题记录。
- **让课程跟上自己的进度。** 熟悉的课可以标为已掌握。如果你连续反馈内容太难或太易，BoLearn 会建议调整后续材料，由你逐项决定是否采用。

## 应用截图

五张截图均使用仓库自带的虚构示例课程库。点击图片可查看原图。

| 阅读 Go 讲解，试答随堂问题 | 练习日常日语 |
| --- | --- |
| [![Go 课程的错误处理讲解，包含学习路线、示例和代码](docs/screenshots/go-lesson.png)](docs/screenshots/go-lesson.png) | [![日语每日练习中的词义选择题及四个备选答案](docs/screenshots/japanese-practice.png)](docs/screenshots/japanese-practice.png) |
| **安排间隔复习** | **查看课程技能图谱** |
| [![复习页面展示到期知识点、所属课程与未来的复习安排](docs/screenshots/review.png)](docs/screenshots/review.png) | [![技能图谱展示课程的技能分支及各知识点的记忆状态](docs/screenshots/skill-map.png)](docs/screenshots/skill-map.png) |

## 在 macOS 上安装

需要 macOS 14 或更新版本、Git、Python 3 和完整的 Xcode 应用。先打开一次 Xcode，完成首次设置，在 **Xcode → Settings → Locations → Command Line Tools** 里选中该版本的 Xcode。下面的第一条命令会检查字符串目录编译器是否可用。

```sh
xcrun --find xcstringstool
git clone https://github.com/Bosn/BoLearning.git BoLearn
cd BoLearn
./scripts/build-app.sh
open dist/BoLearn.app
```

从 `dist/` 直接打开时，应用会找到刚克隆的仓库。日常使用时，先退出 BoLearn，再用访达将 `dist/BoLearn.app` 拖入「应用程序」并从那里启动。首次启动若提示选择目录，点「选择仓库目录…」，选中刚克隆的 **BoLearn** 文件夹。之后可以在「设置 → 资料库」更换目录。

## 开始试用

**先试试示例课程。** 下面的命令会创建一个独立的临时工作区，内含 Go、日语和数据库课程。启动后即可离线阅读已保存的讲义、练习和复习。

```sh
demo_workspace="$(mktemp -d)"
python3 scripts/ci/demo_library.py "$demo_workspace"
BOLEARN_WORKSPACE="$demo_workspace" dist/BoLearn.app/Contents/MacOS/BoLearn
```

**创建自己的课程。** 打开「设置」选择模型服务。如果使用 ChatGPT 订阅，先在本机的 Codex CLI 中用 ChatGPT 登录，然后选择「连接并获取模型」。使用模型 API 时，先核对服务商地址并授权，再输入自己的密钥获取模型列表，也可以直接填写模型 ID 测试。密钥由 macOS 钥匙串分开保存。服务商可能收费。本机 Ollama 无需密钥。选择「新建学习目标」，确认大纲后就可以开始第一课。运行编程练习需要安装 Go，日语听力练习需要安装日语系统语音。

**添加桌面小组件。** 将打包好的应用放入「应用程序」并打开一次。在桌面选择「编辑小组件」，搜索 BoLearn，添加「每日自测」小组件。小组件离线可用，每天更换一道回忆提示。小尺寸可打开「今天」，中尺寸还可以直接进入「复习」。

## 数据保存在哪里

使用 BoLearn 无需单独注册账号。课程、讲义、作答、导师对话、进度和导出文件都保存在所选工作区的 `learning-data/` 目录中，Git 默认忽略该目录。已保存的材料、本地练习和到期复习都可离线使用。生成课程或向导师提问时，BoLearn 会将本次所需的目标、课程或题目上下文发给你选择的模型服务。界面支持简体中文、英语、日语和韩语。

## 开发与验证

```sh
swift test
python3 scripts/check_localizations.py
python3 scripts/changelog.py --check
```

macOS 可运行完整测试，Linux 可运行 `BoLearnCore` 的学习方法测试。Swift 包可以用 Xcode 打开，打包脚本生成采用 ad-hoc 签名的本机应用。

<details>
<summary>截图、小组件和桌面流程验证</summary>

- 运行 `swift test` 前，将 `BOLEARN_SHOTS` 设为输出目录即可从虚构测试数据渲染界面。[macOS 截图流程](Sources/BoLearn/App/SnapshotTour.swift)会在调试版应用中逐页打开主要功能并拍摄截图。
- 运行 `./scripts/tests/widget-smoke.sh dist/BoLearn.app` 检查已打包的小组件。附加 `--simulate` 可使用苹果的 WidgetKit Simulator。运行 `./scripts/tests/widget-preview.sh` 可查看两种尺寸、四种语言和浅深两种外观。
- 桌面冒烟测试会用离线模拟服务创建、修改并学习一门课，然后用示例课程库验证复习、导航、语言切换和隐私。给终端授予辅助功能权限后，运行 `swiftc scripts/tests/desktop-smoke.swift -o /tmp/desktop-smoke && /tmp/desktop-smoke dist/BoLearn.app`。可在末尾指定 `en`、`ko` 等语言，用 `BOLEARN_SMOKE_SHOTS` 指定输出目录。

</details>

[产品规格](docs/PRODUCT_SPEC.md) · [界面设计规范](docs/DESIGN.md) · [历史规格](docs/specs/README.md) · [更新记录](CHANGELOG.md) · [贡献指南](AGENTS.md)

## 许可证

[Apache License 2.0](LICENSE)
