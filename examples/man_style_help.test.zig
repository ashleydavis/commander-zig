//
// Tests for man_style_help.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const man_style_help = @import("man_style_help.zig");

const testing = std.testing;

//
// Formats an item with a description that wraps at a help width of 50, and frees it, for the
// tests below.
//
fn format_narrow_item(gpa: std.mem.Allocator) !void {
    const help: commander.Help = .{
        .help_width = 50,
    };
    const item = try man_style_help.format_manual_item(gpa, &help, .{
        .term = "-s",
        .term_width = 2,
        .description = "one two three four five six seven eight nine ten eleven twelve",
    });
    defer gpa.free(item);

    try testing.expectEqualStrings(
        "  -s\n      one two three four five six seven eight nine\n      ten eleven twelve\n",
        item,
    );
}

//
// Goal: `format_manual_item` wraps the description to six columns less than the help width,
// when the help width is set; the command lines of this program leave it unset.
// Method: format an item with a help width of 50, which wraps the description at 44.
//
test "format_manual_item wraps to the help width" {
    try format_narrow_item(testing.allocator);
}

//
// Goal: `format_manual_item` frees what it allocated when an allocation fails.
// Method: fail each allocation in turn.
//
test "format_manual_item frees its memory when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, format_narrow_item, .{});
}

test "man_style_help --help" {
    try forked_main.expect_main_run(man_style_help.main, &.{
        .args = &.{ "man_style_help", "--help" },
        .stdout =
        \\Usage: man_style_help [options] [command]
        \\
        \\Options:
        \\  -s
        \\      short flag
        \\
        \\  -f, --flag
        \\      short and long flag
        \\
        \\  --long <number>
        \\      l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l
        \\      l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l
        \\      l l l l l l l l l l l l l l l l l l l l l l l l l l
        \\
        \\  -h, --help
        \\      display help for command
        \\
        \\
        \\Commands:
        \\  sub1
        \\      sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss
        \\      sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss
        \\      sssss sssss sssss sssss sssss sssss sssss sssss sssss
        \\
        \\  sub2
        \\      subcommand 2 description
        \\
        \\  help [command]
        \\      display help for command
        \\
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "man_style_help frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(man_style_help.main, &.{"man_style_help"}, 0);
}


//
// Goal: `format_manual_item` wraps to 80 columns when the help width is unset, as the
// commander.js example's `this.helpWidth || 80` does.
// Method: format an item whose description wraps at 74 with the default help.
//
test "format_manual_item wraps to 80 columns without a help width" {
    const help: commander.Help = .{};
    const item = try man_style_help.format_manual_item(testing.allocator, &help, .{
        .term = "-s",
        .term_width = 2,
        .description = "word " ** 15 ++ "last",
    });
    defer testing.allocator.free(item);

    try testing.expectEqualStrings("  -s\n      " ++ "word " ** 14 ++ "word\n      last\n", item);
}
