//
// Splits the flags string of an option, such as `-p, --port <number>`, into its short flag and
// long flag, refusing a flags string commander.js would refuse.
//

const std = @import("std");
const terminal_text_module = @import("terminal_text.zig");

const assert = std.debug.assert;

//
// The flags found in an option's flags string. `short` may hold a long flag when the option has
// two long flags, such as `--ws, --workspace`, which is how commander.js gives an option a
// shorter alternative name.
//
pub const OptionFlags = struct {
    //
    // The short flag, such as `-p`, or the first of two long flags.
    //
    short: ?[]const u8,

    //
    // The long flag, such as `--port`.
    //
    long: ?[]const u8,
};

//
// The reasons a flags string is refused. Each is a mistake in the program, found when the option
// is declared.
//
pub const OptionFlagsError = error{
    //
    // A single dash followed by more than one character, such as `-ws`.
    //
    OptionShortFlagTooLong,

    //
    // More than one short flag, such as `-a, -b`.
    //
    OptionTooManyShortFlags,

    //
    // More than two long flags, or two long flags after a short flag.
    //
    OptionTooManyLongFlags,

    //
    // A word starting with a dash that is neither a short nor a long flag, such as `---x`.
    //
    OptionFlagUnrecognised,

    //
    // No flag at all, such as `<value>` alone.
    //
    OptionNoFlags,
};

//
// The most words a flags string is split into. A valid string has at most two flags and a value
// placeholder; the bound only stops a malformed string from being scanned without limit.
//
pub const max_flag_words: usize = 16;

//
// What `scan_option_flags` finds in a flags string: the flags it takes, and the first word left
// over that starts with a dash, which makes the string unsupported.
//
pub const FlagScan = struct {
    //
    // The short flag, such as `-p`, or the first of two long flags.
    //
    short: ?[]const u8,

    //
    // The long flag, such as `--port`.
    //
    long: ?[]const u8,

    //
    // The first word after the flags taken that starts with a dash, such as `-b` in `-a, -b`.
    //
    unsupported: ?[]const u8,
};

//
// Splits `flags` into its short and long flag, accepting the forms commander.js accepts: short
// and/or long (`-p, --port`), long then short (`--port, -p`) and two long flags (`--ws,
// --workspace`). Words are separated by spaces, commas or `|`. The returned slices borrow from
// `flags`. A separator at the start makes an empty first word, as splitting does in commander.js,
// so the string is refused. `write_option_flags_error` writes the commander.js message for a
// refused string.
//
pub fn split_option_flags(flags: []const u8) OptionFlagsError!OptionFlags {
    const scan = scan_option_flags(flags);
    if (scan.unsupported) |unsupported| {
        return unsupported_flag_error(unsupported);
    }
    if (scan.short == null) {
        if (scan.long == null) {
            return error.OptionNoFlags;
        }
    }
    return .{
        .short = scan.short,
        .long = scan.long,
    };
}

//
// Finds the short flag, the long flag and the first unsupported word of `flags`, in the order
// commander.js `splitOptionFlags` takes them, for `split_option_flags` and
// `write_option_flags_error`.
//
pub fn scan_option_flags(flags: []const u8) FlagScan {
    var words: [max_flag_words][]const u8 = undefined;
    var word_count: usize = 0;
    if (flags.len > 0) {
        if (std.mem.indexOfScalar(u8, " ,|", flags[0]) != null) {
            words[0] = "";
            word_count = 1;
        }
    }
    var iterator = std.mem.tokenizeAny(u8, flags, " ,|");
    while (iterator.next()) |word| {
        if (word_count == max_flag_words) {
            break;
        }
        words[word_count] = word;
        word_count += 1;
    }
    assert(word_count <= max_flag_words);

    var short_flag: ?[]const u8 = null;
    var long_flag: ?[]const u8 = null;
    var next_index: usize = 0;

    if (next_index < word_count) {
        if (is_short_flag(words[next_index])) {
            short_flag = words[next_index];
            next_index += 1;
        }
    }
    if (next_index < word_count) {
        if (is_long_flag(words[next_index])) {
            long_flag = words[next_index];
            next_index += 1;
        }
    }
    if (short_flag == null) {
        if (next_index < word_count) {
            if (is_short_flag(words[next_index])) {
                short_flag = words[next_index];
                next_index += 1;
            }
        }
    }
    if (short_flag == null) {
        if (next_index < word_count) {
            if (is_long_flag(words[next_index])) {
                short_flag = long_flag;
                long_flag = words[next_index];
                next_index += 1;
            }
        }
    }

    var unsupported: ?[]const u8 = null;
    if (next_index < word_count) {
        if (std.mem.startsWith(u8, words[next_index], "-")) {
            unsupported = words[next_index];
        }
    }
    return .{
        .short = short_flag,
        .long = long_flag,
        .unsupported = unsupported,
    };
}

//
// Writes the message commander.js throws for `flags`, which `split_option_flags` refuses, word
// for word, such as "option creation failed due to '-b' in option flags '-a, -b'" followed by
// "- too many short flags" on its own line. A command writes it into `definition_error` when an
// option it makes has unsupported flags.
//
pub fn write_option_flags_error(
    writer: *std.Io.Writer,
    flags: []const u8,
) std.Io.Writer.Error!void {
    const scan = scan_option_flags(flags);
    const unsupported = scan.unsupported orelse {
        assert(scan.short == null);
        assert(scan.long == null);
        return writer.print("option creation failed due to no flags found in '{s}'.", .{flags});
    };
    try writer.print(
        "option creation failed due to '{s}' in option flags '{s}'\n",
        .{ unsupported, flags },
    );
    switch (unsupported_flag_error(unsupported)) {
        error.OptionShortFlagTooLong => {
            try writer.writeAll("- a short flag is a single dash and a single character\n");
            try writer.writeAll(
                "  - either use a single dash and a single character (for a short flag)\n",
            );
            try writer.writeAll("  - or use a double dash for a long option ");
            try writer.writeAll("(and can have two, like '--ws, --workspace')");
        },
        error.OptionTooManyShortFlags => {
            try writer.writeAll("- too many short flags");
        },
        error.OptionTooManyLongFlags => {
            try writer.writeAll("- too many long flags");
        },
        else => {
            try writer.writeAll("- unrecognised flag format");
        },
    }
}

//
// Chooses the error for a word that starts with a dash but was not taken as a flag, testing it
// as commander.js does, a JavaScript character (UTF-16 code unit) at a time.
//
pub fn unsupported_flag_error(word: []const u8) OptionFlagsError {
    assert(word.len > 0);
    assert(word[0] == '-');
    if (word.len > 1) {
        if (word[1] != '-') {
            //
            // `/^-[^-][^-]/`: a character beyond U+FFFF is two code units, neither a dash.
            //
            const first_length = terminal_text_module.code_point_byte_length(word[1..]);
            if (first_length == 4) {
                return error.OptionShortFlagTooLong;
            }
            const rest = word[1 + first_length ..];
            if (rest.len > 0) {
                if (rest[0] != '-') {
                    return error.OptionShortFlagTooLong;
                }
            }
        }
    }
    if (is_short_flag(word)) {
        return error.OptionTooManyShortFlags;
    }
    if (is_long_flag(word)) {
        return error.OptionTooManyLongFlags;
    }
    return error.OptionFlagUnrecognised;
}

//
// Returns whether `word` is a short flag: one dash and one character that is not a dash, as
// commander.js `/^-[^-]$/` tests it. The character is one JavaScript character, a UTF-16 code
// unit, so `-é` is a short flag and `-😀`, two code units, is not.
//
pub fn is_short_flag(word: []const u8) bool {
    if (word.len < 2) {
        return false;
    }
    if (word[0] != '-') {
        return false;
    }
    if (word[1] == '-') {
        return false;
    }
    const character_length = terminal_text_module.code_point_byte_length(word[1..]);
    if (character_length == 4) {
        return false;
    }
    return 1 + character_length == word.len;
}

//
// Returns whether `word` is a long flag: two dashes and a character that is not a dash.
//
pub fn is_long_flag(word: []const u8) bool {
    if (word.len < 3) {
        return false;
    }
    if (!std.mem.startsWith(u8, word, "--")) {
        return false;
    }
    return word[2] != '-';
}

test {
    _ = @import("option_flags.test.zig");
}
