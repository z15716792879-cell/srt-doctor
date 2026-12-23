///|
/// srt-doctor: SRT 字幕质检与修复库。
///
/// 解析 SRT 字幕，检测时间重叠、倒序、空字幕、时长非法、
/// 阅读速度（CPS）过高、间隔过小等问题，并可输出修复后的 SRT。
/// 全部逻辑为纯函数，不依赖文件系统，方便在 CLI、Web 与测试中复用。

///|
/// 一条字幕。时间统一用毫秒整数，避免浮点误差。
#derive(Debug, Eq)
pub(all) struct Cue {
  index : Int32
  start_ms : Int32
  end_ms : Int32
  text : String
}

///|
/// 质检问题类型。
#derive(Debug, Eq)
pub(all) enum IssueKind {
  ParseError
  InvalidDuration
  EmptyText
  OutOfOrder
  Overlap
  GapTooSmall
  HighCps
}

///|
/// 问题类型的稳定英文标识，方便脚本与 CI 匹配。
pub fn IssueKind::name(self : IssueKind) -> String {
  match self {
    ParseError => "parse-error"
    InvalidDuration => "invalid-duration"
    EmptyText => "empty-text"
    OutOfOrder => "out-of-order"
    Overlap => "overlap"
    GapTooSmall => "gap-too-small"
    HighCps => "high-cps"
  }
}

///|
/// 一条质检问题。cue_index 为字幕序号（解析错误时为块序号）。
#derive(Debug, Eq)
pub(all) struct Issue {
  cue_index : Int32
  kind : IssueKind
  message : String
}

///|
/// 质检报告。
#derive(Debug, Eq)
pub(all) struct Report {
  cue_count : Int32
  issues : Array[Issue]
}

///|
/// 质检阈值。max_cps 为每秒最多可读字符数（中文常用 20 左右），
/// min_gap_ms 为相邻字幕最小间隔毫秒数。
#derive(Debug, Eq)
pub(all) struct Options {
  max_cps : Int32
  min_gap_ms : Int32
}

///|
/// 默认阈值：CPS 不超过 20，相邻间隔至少 80ms。
pub fn default_options() -> Options {
  { max_cps: 20, min_gap_ms: 80, }
}

///|
/// CPS 阈值预设：不同语言与受众的阅读速度差异很大，
/// 中文信息密度高、常用上限较低；英文按字符计、上限较高；
/// 儿童内容需要更慢的节奏。
pub fn options_preset(name : String) -> Options {
  match name {
    "zh" => { max_cps: 20, min_gap_ms: 80, }
    "en" => { max_cps: 42, min_gap_ms: 80, }
    "kids" => { max_cps: 12, min_gap_ms: 120, }
    _ => default_options()
  }
}

///|
/// 解析无符号整数，空串或含非数字字符时返回 None。
fn parse_uint(s : String) -> Int32? {
  if s.is_empty() {
    return None
  }
  let mut value = 0
  for c in s {
    if !c.is_ascii_digit() {
      return None
    }
    value = value * 10 + (c.to_int() - '0'.to_int())
  }
  Some(value)
}

///|
/// 是否为纯数字行（字幕序号行）。
fn is_index_line(s : String) -> Bool {
  match parse_uint(s.trim().to_owned()) {
    Some(_) => true
    None => false
  }
}

///|
/// 解析 SRT 时间戳 "HH:MM:SS,mmm"（也兼容 "." 分隔毫秒），返回毫秒。
pub fn parse_timestamp(s : String) -> Int32? {
  let parts : Array[String] = []
  for part in s.trim().to_owned().split(":") {
    parts.push(part.to_owned())
  }
  if parts.length() != 3 {
    return None
  }
  guard parse_uint(parts[0].trim().to_owned()) is Some(hours) else {
    return None
  }
  guard parse_uint(parts[1].trim().to_owned()) is Some(minutes) else {
    return None
  }
  let sec_parts : Array[String] = []
  for part in parts[2].replace_all(old=".", new=",").split(",") {
    sec_parts.push(part.to_owned())
  }
  if sec_parts.length() != 2 {
    return None
  }
  guard parse_uint(sec_parts[0].trim().to_owned()) is Some(seconds) else {
    return None
  }
  let mut millis_text = sec_parts[1].trim().to_owned()
  while millis_text.length() < 3 {
    millis_text = millis_text + "0"
  }
  if millis_text.length() > 3 {
    millis_text = millis_text[:3].to_owned()
  }
  guard parse_uint(millis_text) is Some(millis) else { return None }
  if minutes >= 60 || seconds >= 60 {
    return None
  }
  Some(((hours * 60 + minutes) * 60 + seconds) * 1000 + millis)
}

///|
/// 把毫秒格式化为 SRT 时间戳 "HH:MM:SS,mmm"。
pub fn format_timestamp(ms : Int32) -> String {
  let total = if ms < 0 { 0 } else { ms }
  let millis = total % 1000
  let seconds = total / 1000 % 60
  let minutes = total / 60000 % 60
  let hours = total / 3600000
  pad2(hours) + ":" + pad2(minutes) + ":" + pad2(seconds) + "," + pad3(millis)
}

///|
fn pad2(n : Int32) -> String {
  if n < 10 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn pad3(n : Int32) -> String {
  if n < 10 {
    "00" + n.to_string()
  } else if n < 100 {
    "0" + n.to_string()
  } else {
    n.to_string()
  }
}

///|
fn join_lines(lines : Array[String]) -> String {
  let sb = StringBuilder()
  for idx, line in lines {
    if idx > 0 {
      sb.write_string("\n")
    }
    sb.write_string(line)
  }
  sb.to_string()
}

///|
/// 解析 SRT 全文，返回字幕数组与解析问题数组。
/// 容错策略：坏块记为 ParseError 并跳过，不中断整份文件。
fn parse_blocks(content : String) -> (Array[Cue], Array[Issue]) {
  // 去掉文件头 BOM（\uFEFF），否则首行序号会被误判为坏块。
  let body = if content.has_prefix("\u{FEFF}") {
    content[1:].to_owned()
  } else {
    content
  }
  let normalized = body.replace_all(old="\r\n", new="\n")
  let lines : Array[String] = []
  for line in normalized.split("\n") {
    lines.push(line.to_owned())
  }
  let cues : Array[Cue] = []
  let issues : Array[Issue] = []
  let mut i = 0
  let mut block_no = 0
  while i < lines.length() {
    while i < lines.length() && lines[i].trim().is_empty() {
      i = i + 1
    }
    if i >= lines.length() {
      break
    }
    block_no = block_no + 1
    let mut index = block_no
    if is_index_line(lines[i]) {
      match parse_uint(lines[i].trim().to_owned()) {
        Some(n) => index = n
        None => ()
      }
      i = i + 1
    }
    if i >= lines.length() || !lines[i].contains("-->") {
      issues.push({
        cue_index: index,
        kind: ParseError,
        message: "第 \{block_no} 块缺少时间行（-->）",
      })
      while i < lines.length() && !lines[i].trim().is_empty() {
        i = i + 1
      }
      continue
    }
    let timing = lines[i]
    i = i + 1
    let bounds : Array[String] = []
    for part in timing.split("-->") {
      bounds.push(part.to_owned())
    }
    let start = if bounds.length() >= 1 {
      parse_timestamp(bounds[0])
    } else {
      None
    }
    let end = if bounds.length() >= 2 {
      let words : Array[String] = []
      for w in bounds[1].trim().to_owned().split(" ") {
        words.push(w.to_owned())
      }
      if words.length() >= 1 {
        parse_timestamp(words[0])
      } else {
        None
      }
    } else {
      None
    }
    let text_lines : Array[String] = []
    while i < lines.length() && !lines[i].trim().is_empty() {
      text_lines.push(lines[i])
      i = i + 1
    }
    match (start, end) {
      (Some(start_ms), Some(end_ms)) =>
        cues.push({ index, start_ms, end_ms, text: join_lines(text_lines), })
      _ =>
        issues.push({
          cue_index: index,
          kind: ParseError,
          message: "第 \{block_no} 块时间戳无法解析：\{timing.trim()}",
        })
    }
  }
  (cues, issues)
}

///|
/// 解析 SRT 全文，只返回成功解析的字幕（坏块跳过）。
pub fn parse_srt(content : String) -> Array[Cue] {
  let (cues, _) = parse_blocks(content)
  cues
}

///|
/// 统计可见字符数（不含空白），用于 CPS 计算；中文按字计。
pub fn visible_char_count(text : String) -> Int32 {
  let mut count = 0
  for c in text {
    if !c.is_whitespace() {
      count = count + 1
    }
  }
  count
}

///|
/// 阅读速度 CPS 的十倍值（整数运算，避免浮点）。
/// 时长非法时返回 -1。
pub fn cps_x10(cue : Cue) -> Int32 {
  let duration = cue.end_ms - cue.start_ms
  if duration <= 0 {
    -1
  } else {
    visible_char_count(cue.text) * 10000 / duration
  }
}

///|
/// 对已解析字幕做质检。
pub fn check_cues(cues : Array[Cue], options : Options) -> Report {
  let issues : Array[Issue] = []
  for idx, cue in cues {
    if cue.end_ms <= cue.start_ms {
      issues.push({
        cue_index: cue.index,
        kind: InvalidDuration,
        message: "结束时间不晚于开始时间（\{format_timestamp(cue.start_ms)} --> \{format_timestamp(cue.end_ms)}）",
      })
    }
    if cue.text.trim().is_empty() {
      issues.push({
        cue_index: cue.index,
        kind: EmptyText,
        message: "字幕文本为空",
      })
    } else if cue.end_ms > cue.start_ms {
      let cps10 = cps_x10(cue)
      if cps10 > options.max_cps * 10 {
        issues.push({
          cue_index: cue.index,
          kind: HighCps,
          message: "阅读速度过高：约 \{cps10 / 10}.\{cps10 % 10} 字/秒（上限 \{options.max_cps}）",
        })
      }
    }
    if idx > 0 {
      let prev = cues[idx - 1]
      if cue.start_ms < prev.start_ms {
        issues.push({
          cue_index: cue.index,
          kind: OutOfOrder,
          message: "开始时间早于上一条（\{format_timestamp(cue.start_ms)} < \{format_timestamp(prev.start_ms)}）",
        })
      } else if cue.start_ms < prev.end_ms {
        issues.push({
          cue_index: cue.index,
          kind: Overlap,
          message: "与上一条时间重叠 \{prev.end_ms - cue.start_ms}ms",
        })
      } else if cue.start_ms - prev.end_ms < options.min_gap_ms {
        issues.push({
          cue_index: cue.index,
          kind: GapTooSmall,
          message: "与上一条间隔仅 \{cue.start_ms - prev.end_ms}ms（下限 \{options.min_gap_ms}ms）",
        })
      }
    }
  }
  { cue_count: cues.length(), issues, }
}

///|
/// 解析并质检 SRT 全文，报告含解析错误。
pub fn check_srt(content : String, options : Options) -> Report {
  let (cues, parse_issues) = parse_blocks(content)
  let report = check_cues(cues, options)
  let all : Array[Issue] = []
  for issue in parse_issues {
    all.push(issue)
  }
  for issue in report.issues {
    all.push(issue)
  }
  { cue_count: cues.length(), issues: all, }
}

///|
/// 修复字幕：按出现顺序消除重叠（后条开始时间顺延到前条结束 +80ms 间隔）、
/// 时长非法时补 500ms、文本去首尾空白、序号重排为 1..n。
/// 不改动文本内容本身，也不做倒序排序（倒序需人工确认语序）。
pub fn fix_cues(cues : Array[Cue]) -> Array[Cue] {
  let fixed : Array[Cue] = []
  let mut prev_end = 0
  for idx, cue in cues {
    let mut start = cue.start_ms
    if idx > 0 && start < prev_end + 80 {
      start = prev_end + 80
    }
    let mut end = cue.end_ms
    if end <= start {
      end = start + 500
    }
    prev_end = end
    fixed.push({
      index: idx + 1,
      start_ms: start,
      end_ms: end,
      text: cue.text.trim().to_owned(),
    })
  }
  fixed
}

///|
/// 把字幕数组渲染回 SRT 文本。
pub fn render_srt(cues : Array[Cue]) -> String {
  let sb = StringBuilder()
  for cue in cues {
    sb.write_string(cue.index.to_string())
    sb.write_string("\n")
    sb.write_string(format_timestamp(cue.start_ms))
    sb.write_string(" --> ")
    sb.write_string(format_timestamp(cue.end_ms))
    sb.write_string("\n")
    sb.write_string(cue.text)
    sb.write_string("\n\n")
  }
  sb.to_string()
}

///|
/// 把质检报告渲染为人类可读的中文文本。
pub fn render_report(report : Report) -> String {
  let sb = StringBuilder()
  sb.write_string(
    "共解析 \{report.cue_count} 条字幕，发现 \{report.issues.length()} 个问题。\n",
  )
  if report.issues.is_empty() {
    sb.write_string("质检通过：未发现问题。\n")
  }
  for issue in report.issues {
    sb.write_string(
      "[字幕 \{issue.cue_index}] [\{issue.kind.name()}] \{issue.message}\n",
    )
  }
  sb.to_string()
}
