///|
test "parse_timestamp 基本与兼容格式" {
  assert_eq(@srt-doctor.parse_timestamp("00:00:01,500"), Some(1500))
  assert_eq(@srt-doctor.parse_timestamp("01:02:03,004"), Some(3723004))
  assert_eq(@srt-doctor.parse_timestamp("00:00:02.5"), Some(2500))
  assert_eq(@srt-doctor.parse_timestamp("00:00:60,000"), None)
  assert_eq(@srt-doctor.parse_timestamp("not-a-time"), None)
}

///|
test "format_timestamp 与 parse 互逆" {
  assert_eq(@srt-doctor.format_timestamp(3723004), "01:02:03,004")
  assert_eq(@srt-doctor.format_timestamp(0), "00:00:00,000")
  assert_eq(
    @srt-doctor.parse_timestamp(@srt-doctor.format_timestamp(7543210)),
    Some(7543210),
  )
}

///|
test "parse_srt 解析多行文本与 CRLF" {
  let content = "1\r\n00:00:01,000 --> 00:00:03,000\r\n你好，世界\r\n第二行\r\n\r\n2\r\n00:00:04,000 --> 00:00:05,500\r\n再见\r\n"
  let cues = @srt-doctor.parse_srt(content)
  assert_eq(cues.length(), 2)
  assert_eq(cues[0].index, 1)
  assert_eq(cues[0].start_ms, 1000)
  assert_eq(cues[0].text, "你好，世界\n第二行")
  assert_eq(cues[1].end_ms, 5500)
}

///|
test "check_srt 检出重叠、空字幕与高 CPS" {
  let content = "1\n00:00:01,000 --> 00:00:03,000\n第一条字幕\n\n2\n00:00:02,500 --> 00:00:04,000\n与上一条重叠\n\n3\n00:00:05,000 --> 00:00:05,500\n这一条字幕非常非常长观众根本来不及读完就要消失了\n"
  let report = @srt-doctor.check_srt(content, @srt-doctor.default_options())
  assert_eq(report.cue_count, 3)
  let kinds : Array[String] = []
  for issue in report.issues {
    kinds.push(issue.kind.name())
  }
  assert_true(kinds.contains("overlap"))
  assert_true(kinds.contains("high-cps"))
}

///|
test "check_cues 检出倒序、时长非法与间隔过小" {
  let cues : Array[@srt-doctor.Cue] = [
    { index: 1, start_ms: 5000, end_ms: 6000, text: "甲", },
    { index: 2, start_ms: 4000, end_ms: 4500, text: "乙", },
    { index: 3, start_ms: 4520, end_ms: 4400, text: "", },
  ]
  let report = @srt-doctor.check_cues(cues, @srt-doctor.default_options())
  let kinds : Array[String] = []
  for issue in report.issues {
    kinds.push(issue.kind.name())
  }
  assert_true(kinds.contains("out-of-order"))
  assert_true(kinds.contains("invalid-duration"))
  assert_true(kinds.contains("empty-text"))
  assert_true(kinds.contains("gap-too-small"))
}

///|
test "坏块记为 parse-error 且不中断解析" {
  let content = "1\n这不是时间行\n文本\n\n2\n00:00:01,000 --> 00:00:02,000\n正常字幕\n"
  let report = @srt-doctor.check_srt(content, @srt-doctor.default_options())
  assert_eq(report.cue_count, 1)
  assert_eq(report.issues.length(), 1)
  assert_eq(report.issues[0].kind.name(), "parse-error")
}

///|
test "fix_cues 消除重叠、补时长、重排序号" {
  let cues : Array[@srt-doctor.Cue] = [
    { index: 7, start_ms: 1000, end_ms: 3000, text: " 甲 ", },
    { index: 9, start_ms: 2500, end_ms: 2400, text: "乙", },
  ]
  let fixed = @srt-doctor.fix_cues(cues)
  assert_eq(fixed[0].index, 1)
  assert_eq(fixed[0].text, "甲")
  assert_eq(fixed[1].index, 2)
  assert_eq(fixed[1].start_ms, 3080)
  assert_eq(fixed[1].end_ms, 3580)
  let report = @srt-doctor.check_cues(fixed, @srt-doctor.default_options())
  assert_true(report.issues.is_empty())
}

///|
test "render_srt 后可重新解析（往返一致）" {
  let content = "1\n00:00:01,000 --> 00:00:03,000\n你好\n\n2\n00:00:04,000 --> 00:00:05,000\n世界\n"
  let cues = @srt-doctor.parse_srt(content)
  let rendered = @srt-doctor.render_srt(cues)
  assert_eq(rendered, content + "\n")
  assert_eq(@srt-doctor.parse_srt(rendered), cues)
}

///|
test "健康字幕质检通过且报告可读" {
  let content = "1\n00:00:01,000 --> 00:00:03,000\n你好，世界\n\n2\n00:00:04,000 --> 00:00:06,000\n慢慢来\n"
  let report = @srt-doctor.check_srt(content, @srt-doctor.default_options())
  assert_true(report.issues.is_empty())
  assert_true(@srt-doctor.render_report(report).contains("质检通过"))
}

///|
test "options_preset 分语言与受众阈值" {
  assert_eq(@srt-doctor.options_preset("zh").max_cps, 20)
  assert_eq(@srt-doctor.options_preset("en").max_cps, 42)
  assert_eq(@srt-doctor.options_preset("kids").max_cps, 12)
  assert_eq(@srt-doctor.options_preset("kids").min_gap_ms, 120)
  assert_eq(
    @srt-doctor.options_preset("unknown"),
    @srt-doctor.default_options(),
  )
}

///|
test "parse_srt 兼容 BOM 头与空文件" {
  let with_bom = "\u{FEFF}1\n00:00:01,000 --> 00:00:02,000\n带 BOM 的字幕\n"
  let cues = @srt-doctor.parse_srt(with_bom)
  assert_eq(cues.length(), 1)
  assert_eq(cues[0].text, "带 BOM 的字幕")
  assert_eq(@srt-doctor.parse_srt("").length(), 0)
  let report = @srt-doctor.check_srt("", @srt-doctor.default_options())
  assert_eq(report.cue_count, 0)
  assert_eq(report.issues.length(), 0)
}
