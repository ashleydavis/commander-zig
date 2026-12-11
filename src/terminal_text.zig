//
// Measures text for a terminal: removes colour escape sequences, counts the columns a string
// takes, finds whitespace as JavaScript finds it, and finds text laid out by its author. Help
// formatting uses these to line descriptions up and fit them to the terminal.
//

const std = @import("std");

const Allocator = std.mem.Allocator;
const assert = std.debug.assert;

//
// Removes ANSI escape sequences (colours, cursor moves) from `text`, so text written to a
// terminal without colour support has no stray codes, and so widths count only what is seen.
// Returns a string owned by the caller.
//
pub fn strip_vt_control_characters(gpa: Allocator, text: []const u8) Allocator.Error![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    try result.ensureTotalCapacity(gpa, text.len);
    var index: usize = 0;
    while (index < text.len) {
        const sequence_length = escape_sequence_length(text[index..]);
        if (sequence_length > 0) {
            index += sequence_length;
            continue;
        }
        result.appendAssumeCapacity(text[index]);
        index += 1;
    }
    assert(result.items.len <= text.len);
    return result.toOwnedSlice(gpa);
}

//
// Returns how many bytes of escape sequence start at the beginning of `text`, or zero when `text`
// does not start with one. Recognises CSI sequences (`ESC [ ... final`), OSC sequences
// (`ESC ] ... BEL` or `ESC ] ... ESC \`) and two-byte escapes, which covers the codes colour
// libraries write.
//
pub fn escape_sequence_length(text: []const u8) usize {
    if (text.len < 2) {
        return 0;
    }
    if (text[0] != 0x1b) {
        return 0;
    }
    if (text[1] == '[') {
        var index: usize = 2;
        while (index < text.len) {
            const character = text[index];
            if (character >= 0x40) {
                if (character <= 0x7e) {
                    return index + 1;
                }
            }
            index += 1;
        }
        return text.len;
    }
    if (text[1] == ']') {
        var index: usize = 2;
        while (index < text.len) {
            if (text[index] == 0x07) {
                return index + 1;
            }
            if (text[index] == 0x1b) {
                if (index + 1 < text.len) {
                    if (text[index + 1] == '\\') {
                        return index + 2;
                    }
                }
            }
            index += 1;
        }
        return text.len;
    }
    return 2;
}

//
// Counts the columns `text` takes on screen as commander.js counts them: the length of the text
// without escape sequences, in the UTF-16 code units JavaScript strings are made of. A character
// beyond U+FFFF, such as most emoji, counts as two. Help uses it to pad terms so descriptions
// line up even when terms are coloured. Text that is not valid UTF-8 is counted a byte per
// column.
//
pub fn display_width(text: []const u8) usize {
    var width: usize = 0;
    var index: usize = 0;
    while (index < text.len) {
        const sequence_length = escape_sequence_length(text[index..]);
        if (sequence_length > 0) {
            index += sequence_length;
            continue;
        }
        const code_point_length = code_point_byte_length(text[index..]);
        if (code_point_length == 4) {
            width += 2;
        } else {
            width += 1;
        }
        index += code_point_length;
    }
    assert(width <= text.len);
    return width;
}

//
// Returns how many bytes the UTF-8 character at the start of `text` takes, or one when the bytes
// there are not a valid character, so a caller stepping through text always moves on.
//
pub fn code_point_byte_length(text: []const u8) usize {
    assert(text.len > 0);
    const length = std.unicode.utf8ByteSequenceLength(text[0]) catch {
        return 1;
    };
    if (length > text.len) {
        return 1;
    }
    _ = std.unicode.utf8Decode(text[0..length]) catch {
        return 1;
    };
    return length;
}

//
// Returns how many bytes the whitespace character at the start of `text` takes, or zero when it
// does not start with one. Whitespace is every character JavaScript's `\s` matches: the ASCII
// spaces, tabs and line breaks, the no-break space, the Unicode space separators, the line and
// paragraph separators and the byte order mark. Help wrapping and `parseInt` use it to treat the
// same characters as whitespace as commander.js does.
//
pub fn whitespace_length(text: []const u8) usize {
    if (text.len == 0) {
        return 0;
    }
    const length = code_point_byte_length(text);
    const code_point = std.unicode.utf8Decode(text[0..length]) catch {
        return 0;
    };
    if (is_js_whitespace(code_point)) {
        return length;
    }
    return 0;
}

//
// Returns whether `code_point` is one JavaScript's `\s` matches. `whitespace_length` uses it.
//
pub fn is_js_whitespace(code_point: u21) bool {
    switch (code_point) {
        0x09...0x0d, 0x20, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029 => {
            return true;
        },
        0x202f, 0x205f, 0x3000, 0xfeff => {
            return true;
        },
        else => {
            return false;
        },
    }
}

//
// Returns whether `text` is laid out by its author: a line break followed by whitespace other
// than a line break, as commander.js tests with `/\n[^\S\r\n]/`. Help leaves such
// descriptions alone instead of wrapping them.
//
pub fn is_preformatted(text: []const u8) bool {
    var index: usize = 0;
    while (index + 1 < text.len) {
        if (text[index] == '\n') {
            const next = text[index + 1 ..];
            if (next[0] != '\n') {
                if (next[0] != '\r') {
                    if (whitespace_length(next) > 0) {
                        return true;
                    }
                }
            }
        }
        index += 1;
    }
    return false;
}

test {
    _ = @import("terminal_text.test.zig");
}
