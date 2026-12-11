//
// Tests for terminal_text.zig.
//

const std = @import("std");
const terminal_text = @import("terminal_text.zig");

const Allocator = std.mem.Allocator;

//
// Strips `text` and checks the result is `expected`, freeing it afterwards.
//
fn expect_stripped(gpa: Allocator, text: []const u8, expected: []const u8) !void {
    const result = try terminal_text.strip_vt_control_characters(gpa, text);
    defer gpa.free(result);

    try std.testing.expectEqualStrings(expected, result);
}

//
// Goal: text without escape sequences is returned unchanged.
// Method: strip plain ASCII, UTF-8 and empty text.
//
test "strip_vt_control_characters keeps plain text" {
    const gpa = std.testing.allocator;
    try expect_stripped(gpa, "", "");
    try expect_stripped(gpa, "plain text", "plain text");
    try expect_stripped(gpa, "caf\xc3\xa9", "caf\xc3\xa9");
}

//
// Goal: colour codes (CSI sequences) are removed, including ones with several parameters.
// Method: strip underlined and coloured text and compare with the visible text.
//
test "strip_vt_control_characters removes CSI sequences" {
    const gpa = std.testing.allocator;
    try expect_stripped(gpa, "\x1b[4mXYZ\x1b[24m", "XYZ");
    try expect_stripped(gpa, "a\x1b[1;31mred\x1b[0mb", "aredb");
}

//
// Goal: hyperlinks and titles (OSC sequences) are removed whether they end with BEL or with
// `ESC \`, and an ESC inside one that is not followed by `\` does not end it.
// Method: strip a hyperlink written each way and one holding a stray ESC.
//
test "strip_vt_control_characters removes OSC sequences" {
    const gpa = std.testing.allocator;
    try expect_stripped(gpa, "\x1b]8;;http://x\x07link\x1b]8;;\x07", "link");
    try expect_stripped(gpa, "\x1b]8;;http://x\x1b\\link\x1b]8;;\x1b\\", "link");
    try expect_stripped(gpa, "\x1b]0;a\x1bb\x07after", "after");
}

//
// Goal: a two-byte escape is removed, and a lone ESC at the very end is kept because it starts no
// sequence.
// Method: strip text holding `ESC M` and text ending in ESC.
//
test "strip_vt_control_characters removes two-byte escapes and keeps a trailing ESC" {
    const gpa = std.testing.allocator;
    try expect_stripped(gpa, "a\x1bMb", "ab");
    try expect_stripped(gpa, "end\x1b", "end\x1b");
}

//
// Goal: a sequence cut off by the end of the text removes everything from its start.
// Method: strip text ending in an unfinished CSI sequence and in an unfinished OSC sequence,
// including one whose last byte is ESC.
//
test "strip_vt_control_characters removes unfinished sequences to the end" {
    const gpa = std.testing.allocator;
    try expect_stripped(gpa, "ab\x1b[12", "ab");
    try expect_stripped(gpa, "ab\x1b]8;;http", "ab");
    try expect_stripped(gpa, "ab\x1b]8;;\x1b", "ab");
}

//
// Strips coloured text, for the allocation failure test.
//
fn strip_coloured_text(gpa: Allocator) !void {
    try expect_stripped(gpa, "\x1b[4mXYZ\x1b[24m", "XYZ");
}

//
// Goal: a failed allocation leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "strip_vt_control_characters frees its result when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, strip_coloured_text, .{});
}

//
// Goal: the length of an escape sequence is measured for each kind, and text that does not
// start with one measures zero.
// Method: measure each kind of sequence followed by visible text, and text that is too short
// or does not start with ESC. A CSI byte above `~` does not end the sequence.
//
test "escape_sequence_length measures each kind of sequence" {
    try std.testing.expectEqual(@as(usize, 0), terminal_text.escape_sequence_length(""));
    try std.testing.expectEqual(@as(usize, 0), terminal_text.escape_sequence_length("\x1b"));
    try std.testing.expectEqual(@as(usize, 0), terminal_text.escape_sequence_length("ab"));
    try std.testing.expectEqual(@as(usize, 5), terminal_text.escape_sequence_length("\x1b[31mX"));
    try std.testing.expectEqual(@as(usize, 4), terminal_text.escape_sequence_length("\x1b[\xffmX"));
    try std.testing.expectEqual(
        @as(usize, 5),
        terminal_text.escape_sequence_length("\x1b]0;\x07X"),
    );
    try std.testing.expectEqual(
        @as(usize, 6),
        terminal_text.escape_sequence_length("\x1b]0;\x1b\\X"),
    );
    try std.testing.expectEqual(@as(usize, 2), terminal_text.escape_sequence_length("\x1bMX"));
}

//
// Goal: width counts code points, not bytes, and leaves out escape sequences, so coloured help
// terms line up.
// Method: measure ASCII, UTF-8 and coloured text.
//
test "display_width counts visible code points" {
    try std.testing.expectEqual(@as(usize, 0), terminal_text.display_width(""));
    try std.testing.expectEqual(@as(usize, 5), terminal_text.display_width("hello"));
    try std.testing.expectEqual(@as(usize, 4), terminal_text.display_width("caf\xc3\xa9"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.display_width("\xe2\x82\xac"));
    try std.testing.expectEqual(@as(usize, 3), terminal_text.display_width("\x1b[4mXYZ\x1b[24m"));
}

//
// Goal: bytes that are not valid UTF-8 count one column each, including a code point cut off by
// the end of the text.
// Method: measure an invalid lead byte, a lone continuation byte and a truncated euro sign.
//
test "display_width counts invalid UTF-8 a byte per column" {
    try std.testing.expectEqual(@as(usize, 2), terminal_text.display_width("\xffa"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.display_width("\x82"));
    try std.testing.expectEqual(@as(usize, 3), terminal_text.display_width("a\xe2\x82"));
}

//
// Goal: text counts as laid out by its author only when a line break is followed by a space or
// tab, as in the commander.js test help.preformatted.test.js.
// Method: check the cases from that test, plus a tab indent and a break at the very end.
//
test "is_preformatted detects indented lines after a line break" {
    try std.testing.expect(!terminal_text.is_preformatted("a b c"));
    try std.testing.expect(!terminal_text.is_preformatted(" a b c"));
    try std.testing.expect(!terminal_text.is_preformatted("a\nb\nc"));
    try std.testing.expect(!terminal_text.is_preformatted("a\r\nb\r\nc"));
    try std.testing.expect(terminal_text.is_preformatted("a\n  b"));
    try std.testing.expect(terminal_text.is_preformatted("a\r\n  b"));
    try std.testing.expect(!terminal_text.is_preformatted("a\n\n"));
    try std.testing.expect(!terminal_text.is_preformatted("a\r\n\r\n"));
    try std.testing.expect(terminal_text.is_preformatted("a\n\tb"));
    try std.testing.expect(!terminal_text.is_preformatted("a\n"));
    try std.testing.expect(!terminal_text.is_preformatted(""));
}

//
// Goal: display width counts UTF-16 code units, as JavaScript's `length` does, so a character
// beyond U+FFFF counts two and a byte that is not valid UTF-8 counts one.
// Method: measure an emoji, an accented letter and a stray continuation byte.
//
test "display_width counts UTF-16 code units" {
    try std.testing.expectEqual(@as(usize, 2), terminal_text.display_width("😀"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.display_width("é"));
    try std.testing.expectEqual(@as(usize, 2), terminal_text.display_width("a\x80"));
}

//
// Goal: the byte length of a character is its UTF-8 length, or one for bytes that do not form
// a valid character.
// Method: measure ASCII, a two-byte and a four-byte character, a truncated sequence, an invalid
// lead byte and an overlong encoding.
//
test "code_point_byte_length steps over one character" {
    try std.testing.expectEqual(@as(usize, 1), terminal_text.code_point_byte_length("a"));
    try std.testing.expectEqual(@as(usize, 2), terminal_text.code_point_byte_length("é!"));
    try std.testing.expectEqual(@as(usize, 4), terminal_text.code_point_byte_length("😀"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.code_point_byte_length("\xf0\x9f"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.code_point_byte_length("\xff"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.code_point_byte_length("\xc0\x80"));
}

//
// Goal: whitespace is what JavaScript's `\s` matches, ASCII and Unicode.
// Method: measure each kind of whitespace and some text that is not whitespace.
//
test "whitespace_length finds JavaScript whitespace" {
    try std.testing.expectEqual(@as(usize, 0), terminal_text.whitespace_length(""));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.whitespace_length(" x"));
    try std.testing.expectEqual(@as(usize, 1), terminal_text.whitespace_length("\t"));
    try std.testing.expectEqual(@as(usize, 2), terminal_text.whitespace_length("\u{a0}"));
    try std.testing.expectEqual(@as(usize, 3), terminal_text.whitespace_length("\u{3000}"));
    try std.testing.expectEqual(@as(usize, 3), terminal_text.whitespace_length("\u{feff}"));
    try std.testing.expectEqual(@as(usize, 0), terminal_text.whitespace_length("x "));
    try std.testing.expectEqual(@as(usize, 0), terminal_text.whitespace_length("é"));
    try std.testing.expectEqual(@as(usize, 0), terminal_text.whitespace_length("\xc0\x80"));
    try std.testing.expect(terminal_text.is_js_whitespace(0x2028));
    try std.testing.expect(terminal_text.is_js_whitespace(0x1680));
    try std.testing.expect(terminal_text.is_js_whitespace(0x202f));
    try std.testing.expect(!terminal_text.is_js_whitespace(0x200b));
    try std.testing.expect(!terminal_text.is_js_whitespace('a'));
}

//
// Goal: a line break followed by Unicode whitespace marks preformatted text, as
// `/\n[^\S\r\n]/` does in commander.js.
// Method: check a line break followed by a no-break space, by a carriage return and by a letter.
//
test "is_preformatted accepts Unicode whitespace after a line break" {
    try std.testing.expect(terminal_text.is_preformatted("a\n\u{a0}b"));
    try std.testing.expect(!terminal_text.is_preformatted("a\n\rb"));
    try std.testing.expect(!terminal_text.is_preformatted("a\nb"));
}
