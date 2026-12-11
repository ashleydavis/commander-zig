//
// Tests for thank.zig: each command line in its header comment, run through the example's `main` in
// a forked child, writes what the header shows and ends with the exit code commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const thank = @import("thank.zig");

const testing = std.testing;

test "thank John" {
    try forked_main.expect_main_run(thank.main, &.{
        .args = &.{ "thank", "John" },
        .stdout =
        \\Thank-you John
        \\
        ,
    });
}

test "thank Doe --title Mr" {
    try forked_main.expect_main_run(thank.main, &.{
        .args = &.{ "thank", "Doe", "--title", "Mr" },
        .stdout =
        \\Thank-you Mr Doe
        \\
        ,
    });
}

test "thank --debug Doe --title Mr" {
    try forked_main.expect_main_run(thank.main, &.{
        .args = &.{ "thank", "--debug", "Doe", "--title", "Mr" },
        .stdout =
        \\Thank-you Mr Doe
        \\
        ,
        .stderr =
        \\Called thank with options { debug: true, title: 'Mr' }
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "thank frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(thank.main, &.{"thank"}, 0);
}

//
// Writes option values holding a number with `write_js_options`, for the test below.
//
fn write_number_option(unused: void) anyerror!void {
    _ = unused;
    var values: commander.OptionValueMap = .empty;
    defer values.deinit(testing.allocator);

    try values.put(testing.allocator, "title", .{
        .integer = 1,
    });
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try thank.write_js_options(&output.writer, &values);
}

//
// Goal: `write_js_options` stops on a value that is not a boolean or text, which the options of
// this program never hold.
// Method: write a number in a forked child.
//
test "write_js_options stops on a number" {
    try forked_main.expect_child_panic({}, write_number_option, "reached unreachable code");
}
