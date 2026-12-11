//
// Tests for options_variadic.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const options_variadic = @import("options_variadic.zig");

const testing = std.testing;

test "options_variadic -n 1 2 3 --letter a b c" {
    try forked_main.expect_main_run(options_variadic.main, &.{
        .args = &.{ "options_variadic", "-n", "1", "2", "3", "--letter", "a", "b", "c" },
        .stdout =
        \\Options:  { number: [ '1', '2', '3' ], letter: [ 'a', 'b', 'c' ] }
        \\Remaining arguments:  []
        \\
        ,
    });
}

test "options_variadic --letter=A -n80 operand" {
    try forked_main.expect_main_run(options_variadic.main, &.{
        .args = &.{ "options_variadic", "--letter=A", "-n80", "operand" },
        .stdout =
        \\Options:  { letter: [ 'A' ], number: [ '80' ] }
        \\Remaining arguments:  [ 'operand' ]
        \\
        ,
    });
}

test "options_variadic --letter -n 1 -n 2 3 -- operand" {
    try forked_main.expect_main_run(options_variadic.main, &.{
        .args = &.{ "options_variadic", "--letter", "-n", "1", "-n", "2", "3", "--", "operand" },
        .stdout =
        \\Options:  { letter: true, number: [ '1', '2', '3' ] }
        \\Remaining arguments:  [ 'operand' ]
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_variadic frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_variadic.main,
        &.{"options_variadic"},
        0,
    );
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
    try options_variadic.write_js_value(&output.writer, .{
        .integer = 42,
    });
    try output.writer.writeByte(' ');
    try options_variadic.write_js_value(&output.writer, .{
        .float = 2.5,
    });
    try output.writer.writeByte(' ');
    try options_variadic.write_js_value(&output.writer, .{
        .list = &.{},
    });
    try output.writer.writeByte(' ');
    try options_variadic.write_js_value(&output.writer, .{
        .list = &items,
    });
    try testing.expectEqualStrings("42 2.5 [] [ 'a', 2 ]", output.written());
}
