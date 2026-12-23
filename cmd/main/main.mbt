///|
/// srt-doctor CLI 示例：对内嵌的示例 SRT 做质检、修复并复检。
/// 运行：moon run cmd/main
/// 核心逻辑在库包中（parse_srt / check_srt / fix_cues / render_srt），
/// 宿主程序读入文件文本后调用同一组 API 即可处理真实文件。
fn main {
  let sample = "1\n00:00:01,000 --> 00:00:03,000\n云边有个小卖部\n\n2\n00:00:02,500 --> 00:00:04,000\n这一条和上一条重叠了\n\n3\n00:00:05,000 --> 00:00:05,400\n这一条字幕太长了观众根本来不及读完\n\n4\n00:00:07,000 --> 00:00:09,000\n慢慢来，比较快\n"
  println("=== 输入字幕 ===")
  println(sample)
  let options = @lib.default_options()
  let report = @lib.check_srt(sample, options)
  println("=== 质检报告 ===")
  println(@lib.render_report(report))
  let fixed = @lib.fix_cues(@lib.parse_srt(sample))
  println("\n=== 修复后字幕 ===")
  println(@lib.render_srt(fixed))
  let recheck = @lib.check_cues(fixed, options)
  println("=== 修复后复检 ===")
  println(@lib.render_report(recheck))
}
