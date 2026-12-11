//
// Tests for options_common.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const options_common = @import("options_common.zig");

const testing = std.testing;

test "options_common -p" {
    try forked_main.expect_main_run(options_common.main, &.{
        .args = &.{ "options_common", "-p" },
        .exit_code = 1,
        .stderr =
        \\error: option '-p, --pizza-type <type>' argument missing
        \\
        ,
    });
}

test "options_common -d -s -p vegetarian" {
    try forked_main.expect_main_run(options_common.main, &.{
        .args = &.{ "options_common", "-d", "-s", "-p", "vegetarian" },
        .stdout =
        \\{ debug: true, small: true, pizzaType: 'vegetarian' }
        \\pizza details:
        \\- small pizza size
        \\- vegetarian
        \\
        ,
    });
}

test "options_common --pizza-type=cheese" {
    try forked_main.expect_main_run(options_common.main, &.{
        .args = &.{ "options_common", "--pizza-type=cheese" },
        .stdout =
        \\pizza details:
        \\- cheese
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_common frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(options_common.main, &.{"options_common"}, 0);
}

//
// Goal: `write_js_value` writes numbers and lists as `console.log` does, which the options of
// this program never hold.
// Method: write an integer, a float, an empty list and a list of two.
//
test "write_js_value writes numbers and lists" {
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    const items = [_]commander.Value{
        .{
            .string = "a",
        },
        .{
            .integer = 2,
        },
    };
    try options_common.write_js_value(&output.writer, .{
        .integer = 42,
    });
    try output.writer.writeByte(' ');
    try options_common.write_js_value(&output.writer, .{
        .float = 2.5,
    });
    try output.writer.writeByte(' ');
    try options_common.write_js_value(&output.writer, .{
        .list = &.{},
    });
    try output.writer.writeByte(' ');
    try options_common.write_js_value(&output.writer, .{
        .list = &items,
    });
    try testing.expectEqualStrings("42 2.5 [] [ 'a', 2 ]", output.written());
}
