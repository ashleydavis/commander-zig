//
// Tests for color_help_replacement.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const color_help_replacement = @import("color_help_replacement.zig");

const testing = std.testing;

test "color_help_replacement --help" {
    try forked_main.expect_main_run(color_help_replacement.main, &.{
        .args = &.{ "color_help_replacement", "--help" },
        .stdout =
        \\Usage: color_help_replacement [options] [command]
        \\
        \\program description program description program description program description
        \\program description program description program description program description
        \\program description program description
        \\
        \\Options:
        \\  -s                          short description
        \\  --long <number>             long description long description long description
        \\                              long description long description long description
        \\                              long description long description long description
        \\                              long description
        \\  --color                     force color output
        \\  --no-color                  disable color output
        \\  -h, --help                  display help for command
        \\
        \\Commands:
        \\  esses                       sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss
        \\  print [options] <files...>  print files
        \\  help [command]              display help for command
        \\
        \\This is additional help text.
        \\
        ,
    });
}

test "color_help_replacement --color help print" {
    try forked_main.expect_main_run(color_help_replacement.main, &.{
        .args = &.{ "color_help_replacement", "--color", "help", "print" },
        .stdout =
        "\x1b[1mUsage:\x1b[22m \x1b[36mcolor_help_replacement\x1b[39m \x1b[36mprint\x1b[39m \x1b"
        ++ "[32m[options]\x1b[39m \x1b[33m<files...>\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[35mprint files\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[1mArguments:\x1b[22m\n"
        ++ "  \x1b[33mfiles\x1b[39m           \x1b[3mfiles to queue for printing\x1b[23m\n"
        ++ "\n"
        ++ "\x1b[1mOptions:\x1b[22m\n"
        ++ "  \x1b[32m--double-sided\x1b[39m  \x1b[3mprint on both sides\x1b[23m\n"
        ++ "  \x1b[32m-h, --help\x1b[39m      \x1b[3mdisplay help for command\x1b[23m\n",
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "color_help_replacement frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        color_help_replacement.main,
        &.{"color_help_replacement"},
        0,
    );
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "color_help_replacement" {
    try forked_main.expect_main_run(color_help_replacement.main, &.{
        .args = &.{ "color_help_replacement" },
        .exit_code = 1,
        .stderr =
        \\Usage: color_help_replacement [options] [command]
        \\
        \\program description program description program description program description
        \\program description program description program description program description
        \\program description program description
        \\
        \\Options:
        \\  -s                          short description
        \\  --long <number>             long description long description long description
        \\                              long description long description long description
        \\                              long description long description long description
        \\                              long description
        \\  --color                     force color output
        \\  --no-color                  disable color output
        \\  -h, --help                  display help for command
        \\
        \\Commands:
        \\  esses                       sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss sssss sssss sssss sssss sssss sssss sssss
        \\                              sssss
        \\  print [options] <files...>  print files
        \\  help [command]              display help for command
        \\
        \\This is additional help text.
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "color_help_replacement --color --help" {
    try forked_main.expect_main_run(color_help_replacement.main, &.{
        .args = &.{ "color_help_replacement", "--color", "--help" },
        .stdout =
        "\x1b[1mUsage:\x1b[22m \x1b[36mcolor_help_replacement\x1b[39m \x1b[32m[options]\x1b[39m "
        ++ "\x1b[34m[command]\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[35mprogram description program description program description program description"
        ++ "\x1b[39m\n"
        ++ "\x1b[35mprogram description program description program description program description"
        ++ "\x1b[39m\n"
        ++ "\x1b[35mprogram description program description\x1b[39m\n"
        ++ "\n"
        ++ "\x1b[1mOptions:\x1b[22m\n"
        ++ "  \x1b[32m-s\x1b[39m                          \x1b[3mshort description\x1b[23m\n"
        ++ "  \x1b[32m--long <number>\x1b[39m             \x1b[3mlong description long description "
        ++ "long description\x1b[23m\n"
        ++ "                              \x1b[3mlong description long description long description"
        ++ "\x1b[23m\n"
        ++ "                              \x1b[3mlong description long description long description"
        ++ "\x1b[23m\n"
        ++ "                              \x1b[3mlong description\x1b[23m\n"
        ++ "  \x1b[32m--color\x1b[39m                     \x1b[3mforce color output\x1b[23m\n"
        ++ "  \x1b[32m--no-color\x1b[39m                  \x1b[3mdisable color output\x1b[23m\n"
        ++ "  \x1b[32m-h, --help\x1b[39m                  \x1b[3mdisplay help for command\x1b[23m\n"
        ++ "\n"
        ++ "\x1b[1mCommands:\x1b[22m\n"
        ++ "  \x1b[34messes\x1b[39m                       \x1b[3msssss sssss sssss sssss sssss ssss"
        ++ "s sssss sssss\x1b[23m\n"
        ++ "                              \x1b[3msssss sssss sssss sssss sssss sssss sssss sssss"
        ++ "\x1b[23m\n"
        ++ "                              \x1b[3msssss sssss sssss sssss sssss sssss sssss sssss"
        ++ "\x1b[23m\n"
        ++ "                              \x1b[3msssss sssss sssss sssss sssss sssss sssss sssss"
        ++ "\x1b[23m\n"
        ++ "                              \x1b[3msssss\x1b[23m\n"
        ++ "  \x1b[34mprint\x1b[39m \x1b[32m[options]\x1b[39m \x1b[33m<files...>\x1b[39m  \x1b[3mpr"
        ++ "int files\x1b[23m\n"
        ++ "  \x1b[34mhelp\x1b[39m \x1b[33m[command]\x1b[39m              \x1b[3mdisplay help for c"
        ++ "ommand\x1b[23m\n"
        ++ "\x1b[3m\x1b[23m\n"
        ++ "\x1b[3mThis is additional help text.\x1b[23m\n",
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "color_help_replacement --no-color -- --color" {
    try forked_main.expect_main_run(color_help_replacement.main, &.{
        .args = &.{ "color_help_replacement", "--no-color", "--", "--color" },
        .exit_code = 1,
        .stderr =
        \\error: unknown command '--color'
        \\
        ,
    });
}

//
// Returns what `supports_color` answers for the error output with `FORCE_COLOR` set to
// `force_color`, or unset when null, and the arguments `argv`.
//
fn supports_color_with(force_color: ?[]const u8, argv: []const []const u8) !bool {
    var environ_map: std.process.Environ.Map = .init(testing.allocator);
    defer environ_map.deinit();

    if (force_color) |value| {
        try environ_map.put("FORCE_COLOR", value);
    }
    return color_help_replacement.supports_color(
        testing.io,
        std.Io.File.stderr(),
        &environ_map,
        argv,
    );
}

//
// Goal: `supports_color` decides as chalk does: `FORCE_COLOR` first, then the flags before `--`.
// Method: try each value of `FORCE_COLOR` chalk reads, then the flags. `FORCE_COLOR=x` makes the
// terminal check give false whether or not the error output is a terminal, so the case that
// stops at `--` has one answer.
//
test "supports_color reads FORCE_COLOR then the flags" {
    const program_only = [_][]const u8{"color_help_replacement"};
    const no_color = [_][]const u8{ "color_help_replacement", "--no-color" };
    const color_after_end = [_][]const u8{ "color_help_replacement", "--", "--color" };
    try testing.expect(!try supports_color_with("false", &program_only));
    try testing.expect(!try supports_color_with("0", &program_only));
    try testing.expect(try supports_color_with("", &program_only));
    try testing.expect(try supports_color_with("true", &program_only));
    try testing.expect(try supports_color_with("2", &program_only));
    try testing.expect(try supports_color_with("x", &.{ "color_help_replacement", "--color" }));
    try testing.expect(!try supports_color_with(null, &no_color));
    try testing.expect(!try supports_color_with("x", &color_after_end));
}

//
// Goal: the text after help is in italic when the output shows colour, with the style closed and
// opened again around the line break, as chalk writes it.
// Method: ask for the text with a chalk that shows colour.
//
test "additional_help_text is italic with colour" {
    var program: commander.Command = .{};
    defer program.deinit(testing.allocator);

    var chalk: color_help_replacement.Chalk = .{
        .has_colors = true,
    };
    try testing.expectEqualStrings(
        "\x1b[3m\x1b[23m\n\x1b[3mThis is additional help text.\x1b[23m",
        color_help_replacement.additional_help_text(&chalk, .{
            .is_error = false,
            .has_colors = true,
            .command = &program,
        }),
    );
}

//
// Goal: `ansi_sequence_length` measures `ESC [ ... final` and nothing else.
// Method: measure a style code, text that is not a sequence, an escape not followed by `[`, and
// a sequence with no final byte.
//
test "ansi_sequence_length" {
    const ansi_sequence_length = color_help_replacement.ansi_sequence_length;
    try testing.expectEqual(@as(usize, 4), ansi_sequence_length("\x1b[1mab"));
    try testing.expectEqual(@as(usize, 0), ansi_sequence_length("ab"));
    try testing.expectEqual(@as(usize, 0), ansi_sequence_length("\x1b(B"));
    try testing.expectEqual(@as(usize, 0), ansi_sequence_length("\x1b[12"));
}

//
// Strips the escape sequences from a styled word and checks the text left, for the tests below.
//
fn strip_styled_word(gpa: std.mem.Allocator) !void {
    const stripped = try color_help_replacement.strip_ansi(gpa, null, "a\x1b[1mbc\x1b[22m");
    defer gpa.free(stripped);

    try testing.expectEqualStrings("abc", stripped);
}

//
// Goal: `strip_ansi` removes escape sequences and keeps the text.
// Method: strip a word with a bold part.
//
test "strip_ansi removes escape sequences" {
    try strip_styled_word(testing.allocator);
}

//
// Goal: `strip_ansi` frees what it allocated when an allocation fails.
// Method: fail each allocation in turn.
//
test "strip_ansi frees its memory when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, strip_styled_word, .{});
}

//
// Goal: `wrap_hard` keeps the line breaks of the text, and breaks a word wider than the width
// every `width` visible columns, keeping its escape codes and reopening its style on each row.
// Method: wrap two lines, the second a bold word of eight letters, to a width of three.
//
test "wrap_hard breaks lines and wide words" {
    var chalk: color_help_replacement.Chalk = .{
        .has_colors = true,
    };
    const help: commander.Help = .{
        .context = &chalk,
        .display_width = color_help_replacement.display_width_without_ansi,
    };
    const wrapped = try color_help_replacement.wrap_hard(
        testing.allocator,
        &help,
        "ab\n\x1b[1mabcdefgh\x1b[22m",
        3,
    );
    defer testing.allocator.free(wrapped);

    try testing.expectEqualStrings(
        "ab\n\x1b[1mabc\x1b[22m\n\x1b[1mdef\x1b[22m\n\x1b[1mgh\x1b[22m",
        wrapped,
    );
}

//
// Reopens the styles of a bold line broken in two, with a sequence that is not a style code
// before it, and checks the result, for the tests below.
//
fn reopen_bold_lines(gpa: std.mem.Allocator) !void {
    const reopened = try color_help_replacement.reopen_styles(gpa, "\x1b[1;2m\x1b[1ma\nb\x1b[22m");
    defer gpa.free(reopened);

    try testing.expectEqualStrings("\x1b[1;2m\x1b[1ma\x1b[22m\n\x1b[1mb\x1b[22m", reopened);
}

//
// Goal: `reopen_styles` closes a style open at a line break and opens it again after it, and a
// sequence that is not a single code opens no style.
// Method: reopen a bold line broken in two, after a two-code sequence.
//
test "reopen_styles reopens a style across a line break" {
    try reopen_bold_lines(testing.allocator);
}

//
// Goal: `reopen_styles` frees what it allocated when an allocation fails.
// Method: fail each allocation in turn.
//
test "reopen_styles frees its memory when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, reopen_bold_lines, .{});
}
