///|
test "visible_char_count 不计空白、中文按字计" {
  assert_eq(visible_char_count("你好 世界\n"), 4)
  assert_eq(visible_char_count("   "), 0)
  assert_eq(visible_char_count("hello"), 5)
}

///|
test "cps_x10 整数计算与非法时长" {
  let cue : Cue = {
    index: 1,
    start_ms: 0,
    end_ms: 2000,
    text: "二十个字刚好两秒读完没有问题啊",
  }
  assert_eq(cps_x10(cue), 75)
  let bad : Cue = { index: 2, start_ms: 1000, end_ms: 1000, text: "甲", }
  assert_eq(cps_x10(bad), -1)
}

///|
test "parse_uint 拒绝空串与非数字" {
  assert_eq(parse_uint("042"), Some(42))
  assert_eq(parse_uint(""), None)
  assert_eq(parse_uint("4a"), None)
}
