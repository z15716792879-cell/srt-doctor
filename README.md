# srt-doctor — SRT 字幕质检与修复工具（MoonBit）

用 MoonBit 编写的 SRT 字幕质检与修复库 + CLI 示例。解析 SRT 字幕，
自动检测时间重叠、倒序、空字幕、时长非法、阅读速度（CPS）过高、
相邻间隔过小、格式坏块等问题，输出中文质检报告，并可一键修复
重叠/时长/序号后重新导出 SRT。

## 背景与真实需求

短视频、AI 短剧、课程录播的创作者每天都在产出字幕。字幕常见事故：
两条时间重叠导致播放器闪烁、一条字幕 0.4 秒塞了 17 个字观众读不完、
导出时序号错乱、某一块格式损坏导致整份文件导入失败。人工逐条检查
几百条字幕既慢又容易漏。srt-doctor 把这件事变成一条命令：
先质检出报告，再自动修复能安全修复的问题（重叠、时长、序号），
需要人工判断的问题（CPS 过高、倒序）明确报出位置和数值。

## 功能

- **解析** `parse_srt`：容错解析 SRT 全文，兼容 CRLF、多行文本、
  毫秒用 `.` 分隔、结束时间后带附加信息；坏块跳过并记为
  `parse-error`，不中断整份文件。
- **质检** `check_srt` / `check_cues`：检测 7 类问题——
  `parse-error`、`invalid-duration`、`empty-text`、`out-of-order`、
  `overlap`、`gap-too-small`、`high-cps`。阈值可配（`Options`），
  默认 CPS ≤ 20 字/秒、相邻间隔 ≥ 80ms。
- **修复** `fix_cues`：消除重叠（后条顺延并留 80ms 间隔）、
  时长非法补 500ms、文本去首尾空白、序号重排 1..n。
  不改动文本内容，不擅自排序（倒序需人工确认语序）。
- **导出** `render_srt` / `render_report`：渲染回标准 SRT 与
  人类可读的中文质检报告；渲染结果可被重新解析（往返一致，有测试覆盖）。

## 安装与运行

需要 MoonBit 工具链（https://www.moonbitlang.com/download ）：

```bash
# 类型检查
moon check

# 运行单元测试（12 个测试）
moon test

# 运行 CLI 示例（对内嵌示例字幕做质检 → 修复 → 复检）
moon run cmd/main
```

库本身是纯函数、不依赖文件系统：宿主程序把 SRT 文件读成字符串后
调用 `check_srt(content, default_options())` 即可，方便嵌入 CLI、
Web（Wasm）或编辑器插件。示例字幕见 `examples/sample.srt`。

## 示例

输入（`examples/sample.srt`，节选）：

```srt
1
00:00:01,000 --> 00:00:03,000
云边有个小卖部

2
00:00:02,500 --> 00:00:04,000
这一条和上一条重叠了

3
00:00:05,000 --> 00:00:05,400
这一条字幕太长了观众根本来不及读完
```

`moon run cmd/main` 输出（节选）：

```text
=== 质检报告 ===
共解析 4 条字幕，发现 2 个问题。
[字幕 2] [overlap] 与上一条时间重叠 500ms
[字幕 3] [high-cps] 阅读速度过高：约 42.5 字/秒（上限 20）

=== 修复后字幕 ===
1
00:00:01,000 --> 00:00:03,000
云边有个小卖部

2
00:00:03,080 --> 00:00:04,000
这一条和上一条重叠了
...

=== 修复后复检 ===
共解析 4 条字幕，发现 1 个问题。
[字幕 3] [high-cps] 阅读速度过高：约 42.5 字/秒（上限 20）
```

修复后只剩 CPS 问题——它需要人工改文案或延长时长，工具如实报出，
不假装修好。

## API 一览

| 函数 | 说明 |
| --- | --- |
| `parse_srt(content) -> Array[Cue]` | 解析 SRT，坏块跳过 |
| `check_srt(content, options) -> Report` | 解析 + 质检（含解析错误） |
| `check_cues(cues, options) -> Report` | 对已解析字幕质检 |
| `fix_cues(cues) -> Array[Cue]` | 修复重叠/时长/序号 |
| `render_srt(cues) -> String` | 导出 SRT 文本 |
| `render_report(report) -> String` | 中文质检报告 |
| `parse_timestamp` / `format_timestamp` | 时间戳 ↔ 毫秒互转 |
| `default_options()` | 默认阈值（CPS 20、间隔 80ms） |

## 测试

```bash
moon test
# Total tests: 12, passed: 12, failed: 0.
```

覆盖：时间戳解析/格式化互逆、CRLF 与多行文本、重叠/倒序/空字幕/
时长非法/间隔过小/高 CPS 检出、坏块容错、修复正确性、
渲染往返一致、健康字幕通过。

## 技术选择解释

- **时间用毫秒整数**：避免浮点误差，CPS 用十倍整数运算
  （`chars * 10000 / duration_ms`），结果可复现、好测试。
- **纯函数核心 + 薄 CLI**：库不碰文件系统，同一份逻辑可跑在
  native、Wasm 与测试里；CLI 只负责演示调用链。
- **容错而非报错退出**：真实字幕文件经常有一两块损坏，
  跳过坏块并报告位置，比整份失败更有用。
- **只自动修复安全的**：重叠顺延、补最小时长、重排序号是
  无歧义修复；CPS 与倒序涉及语义，只报告不擅改。
- **零第三方依赖**：只用 MoonBit core，`moon check/test/run`
  开箱可跑，降低验收与复现成本。

## AI 辅助说明

本项目由参赛者使用 AI 编程助手（Muse）辅助开发：AI 参与了
选题细化、代码生成、测试编写与文档撰写；参赛者负责需求确认、
规则核对与最终验收，并能解释上述技术选择。代码经 `moon check`
（零警告）与 `moon test`（12/12 通过）验证。

## 许可证

MIT，见 [LICENSE](LICENSE)。


## 支持与人工服务

字幕医生已入驻爱发电：https://afdian.com/a/srt-doctor
免费在线字幕工具与人工字幕质检服务（¥29起，拍下后私信发送SRT文件，24小时交付）。
在线免费工具：https://srt-doctor-dq6tqfd1.edgeone.dev/ （字幕医生：SRT质检修复、SRT/VTT互转、时间轴平移、双语合并、提取纯文本）
