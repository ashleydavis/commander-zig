//
// Tests for option_flags.zig.
//

const std = @import("std");
const option_flags = @import("option_flags.zig");

const OptionFlagsError = option_flags.OptionFlagsError;

//
// A flags string and the error `split_option_flags` refuses it with.
//
const RefusedCase = struct {
    //
    // The flags string.
    //
    flags: []const u8,

    //
    // The error expected for it.
    //
    expected: OptionFlagsError,
};

//
// A flags string and the short and long flags `split_option_flags` finds in it.
//
const AcceptedCase = struct {
    //
    // The flags string.
    //
    flags: []const u8,

    //
    // The short flag expected, or null.
    //
    short: ?[]const u8,

    //
    // The long flag expected, or null.
    //
    long: ?[]const u8,
};

//
// Checks that an optional flag is null when `expected` is null, and equal to it otherwise.
//
fn expect_flag(expected: ?[]const u8, actual: ?[]const u8) !void {
    if (expected) |expected_flag| {
        try std.testing.expectEqualStrings(expected_flag, actual.?);
    } else {
        try std.testing.expectEqual(@as(?[]const u8, null), actual);
    }
}

//
// Goal: every flags string the commander.js test option.bad-flags.test.js refuses is refused,
// each with the error matching the commander.js message.
// Method: split each string from that test, plus a long flag after short and long, a lone dash
// and an empty string, and compare the error.
//
test "split_option_flags refuses unsupported flags" {
    const cases = [_]RefusedCase{
        .{
            .flags = "-a, -b",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-a, -b <value>",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-a, -b, --long",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "--one, --two, --three",
            .expected = error.OptionTooManyLongFlags,
        },
        .{
            .flags = "-ws",
            .expected = error.OptionShortFlagTooLong,
        },
        .{
            .flags = "---triple",
            .expected = error.OptionFlagUnrecognised,
        },
        .{
            .flags = "sdkjhskjh",
            .expected = error.OptionNoFlags,
        },
        .{
            .flags = "-a,-b",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-a|-b",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-a -b",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-a, --long, --extra",
            .expected = error.OptionTooManyLongFlags,
        },
        .{
            .flags = "--long, -s, -t",
            .expected = error.OptionTooManyShortFlags,
        },
        .{
            .flags = "-",
            .expected = error.OptionFlagUnrecognised,
        },
        .{
            .flags = "",
            .expected = error.OptionNoFlags,
        },
    };
    for (cases) |case| {
        try std.testing.expectError(case.expected, option_flags.split_option_flags(case.flags));
    }
}

//
// Goal: every flags string the commander.js tests accept is split into the right short and long
// flag, including long-then-short and two long flags.
// Method: split each string from option.bad-flags.test.js and options.flags.test.js and compare
// both flags.
//
test "split_option_flags accepts supported flags" {
    const cases = [_]AcceptedCase{
        .{
            .flags = "-s",
            .short = "-s",
            .long = null,
        },
        .{
            .flags = "--long",
            .short = null,
            .long = "--long",
        },
        .{
            .flags = "-b, --both",
            .short = "-b",
            .long = "--both",
        },
        .{
            .flags = "--both, -b",
            .short = "-b",
            .long = "--both",
        },
        .{
            .flags = "--ws, --workspace",
            .short = "--ws",
            .long = "--workspace",
        },
        .{
            .flags = "-b,--both <comma>",
            .short = "-b",
            .long = "--both",
        },
        .{
            .flags = "-b|--both <bar>",
            .short = "-b",
            .long = "--both",
        },
        .{
            .flags = "-b --both [space]",
            .short = "-b",
            .long = "--both",
        },
        .{
            .flags = "-v, --variadic <files...>",
            .short = "-v",
            .long = "--variadic",
        },
        .{
            .flags = "-p <number>",
            .short = "-p",
            .long = null,
        },
    };
    for (cases) |case| {
        const flags = try option_flags.split_option_flags(case.flags);
        try expect_flag(case.short, flags.short);
        try expect_flag(case.long, flags.long);
    }
}

//
// Goal: a flags string with more words than `max_flag_words` is read up to the limit instead of
// being scanned without bound, and the flags in it are still found.
// Method: split a short and long flag followed by more placeholder words than the limit.
//
test "split_option_flags stops reading at max_flag_words" {
    const flags_text = "-p, --port" ++ " <x>" ** (option_flags.max_flag_words + 4);
    const flags = try option_flags.split_option_flags(flags_text);
    try std.testing.expectEqualStrings("-p", flags.short.?);
    try std.testing.expectEqualStrings("--port", flags.long.?);
}

//
// Goal: each kind of leftover dashed word gets the error matching its commander.js message.
// Method: classify a too-long short flag, a short flag, a long flag and an unrecognised word.
//
test "unsupported_flag_error classifies the leftover word" {
    try std.testing.expectEqual(
        error.OptionShortFlagTooLong,
        option_flags.unsupported_flag_error("-ab"),
    );
    try std.testing.expectEqual(
        error.OptionTooManyShortFlags,
        option_flags.unsupported_flag_error("-a"),
    );
    try std.testing.expectEqual(
        error.OptionTooManyLongFlags,
        option_flags.unsupported_flag_error("--ab"),
    );
    try std.testing.expectEqual(
        error.OptionFlagUnrecognised,
        option_flags.unsupported_flag_error("---a"),
    );
    try std.testing.expectEqual(
        error.OptionFlagUnrecognised,
        option_flags.unsupported_flag_error("-a-"),
    );
}

//
// Goal: a short flag is exactly one dash and one character that is not a dash.
// Method: check short flags and words that differ from one in length, start or second character.
//
test "is_short_flag matches one dash and one character" {
    try std.testing.expect(option_flags.is_short_flag("-p"));
    try std.testing.expect(option_flags.is_short_flag("-1"));
    try std.testing.expect(!option_flags.is_short_flag("-"));
    try std.testing.expect(!option_flags.is_short_flag("-pq"));
    try std.testing.expect(!option_flags.is_short_flag("--"));
    try std.testing.expect(!option_flags.is_short_flag("ab"));
}

//
// Goal: a long flag is two dashes and then a character that is not a dash.
// Method: check long flags and words too short, without two dashes or with a third dash.
//
test "is_long_flag matches two dashes and a name" {
    try std.testing.expect(option_flags.is_long_flag("--port"));
    try std.testing.expect(option_flags.is_long_flag("--p"));
    try std.testing.expect(!option_flags.is_long_flag("--"));
    try std.testing.expect(!option_flags.is_long_flag("-p"));
    try std.testing.expect(!option_flags.is_long_flag("-pp"));
    try std.testing.expect(!option_flags.is_long_flag("---p"));
}

//
// Goal: a separator at the start of the flags makes an empty first word, so no flag is found,
// as in commander.js.
// Method: split flags that start with each separator.
//
test "split_option_flags refuses flags that start with a separator" {
    try std.testing.expectError(error.OptionNoFlags, option_flags.split_option_flags(" -a"));
    try std.testing.expectError(error.OptionNoFlags, option_flags.split_option_flags(",--all"));
    try std.testing.expectError(error.OptionNoFlags, option_flags.split_option_flags("|-a"));
}

//
// Goal: the message for refused flags is the one commander.js throws, word for word.
// Method: write the message for each kind of refused flags and compare with what node prints
// for `new Option(flags)`.
//
test "write_option_flags_error writes the commander.js messages" {
    const short_too_long_help = "- a short flag is a single dash and a single character\n" ++
        "  - either use a single dash and a single character (for a short flag)\n" ++
        "  - or use a double dash for a long option (and can have two, like " ++
        "'--ws, --workspace')";
    const cases = [_][2][]const u8{
        .{ "", "option creation failed due to no flags found in ''." },
        .{
            "-a, -b",
            "option creation failed due to '-b' in option flags '-a, -b'\n- too many short flags",
        },
        .{
            "-é, -x",
            "option creation failed due to '-x' in option flags '-é, -x'\n- too many short flags",
        },
        .{
            "--aa, --bb, --cc",
            "option creation failed due to '--cc' in option flags '--aa, --bb, --cc'\n" ++
                "- too many long flags",
        },
        .{
            "-",
            "option creation failed due to '-' in option flags '-'\n- unrecognised flag format",
        },
        .{
            "---x",
            "option creation failed due to '---x' in option flags '---x'\n" ++
                "- unrecognised flag format",
        },
        .{
            "-ab",
            "option creation failed due to '-ab' in option flags '-ab'\n" ++ short_too_long_help,
        },
        .{
            "-😀",
            "option creation failed due to '-😀' in option flags '-😀'\n" ++
                short_too_long_help,
        },
    };
    for (cases) |case| {
        var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
        defer output.deinit();

        try option_flags.write_option_flags_error(&output.writer, case[0]);
        try std.testing.expectEqualStrings(case[1], output.written());
    }
}

//
// Goal: a short flag is one JavaScript character, so `-é` is one and `-😀`, two UTF-16 code
// units, is refused as too long, as commander.js does.
// Method: check both words with `is_short_flag` and `unsupported_flag_error`, and scan `-é`.
//
test "short flags are counted in UTF-16 code units" {
    try std.testing.expect(option_flags.is_short_flag("-é"));
    try std.testing.expect(!option_flags.is_short_flag("-😀"));
    try std.testing.expectEqual(
        error.OptionShortFlagTooLong,
        option_flags.unsupported_flag_error("-😀"),
    );
    try std.testing.expectEqual(
        error.OptionShortFlagTooLong,
        option_flags.unsupported_flag_error("-éx"),
    );
    try std.testing.expectEqual(
        error.OptionFlagUnrecognised,
        option_flags.unsupported_flag_error("-é-"),
    );
    const scan = option_flags.scan_option_flags("-é, --eacute");
    try std.testing.expectEqualStrings("-é", scan.short.?);
    try std.testing.expectEqualStrings("--eacute", scan.long.?);
    try std.testing.expect(scan.unsupported == null);
}
