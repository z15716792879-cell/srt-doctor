// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html
//
// To add a dependency, run this command in your terminal:
//   moon add moonbitlang/x
//
// Or manually declare it in `import`, for example:
// import {
//   "moonbitlang/x@0.4.6",
// }

name = "z15716792879-cell/srt-doctor"

version = "0.1.0"

readme = "README.mbt.md"

repository = "https://github.com/z15716792879-cell/srt-doctor"

license = "MIT"

keywords = [ "srt", "subtitle", "cli", "linter" ]

preferred_target = "wasm"

description = "SRT subtitle checker and fixer written in MoonBit: overlap, out-of-order, empty text and CPS detection with auto-fix."
