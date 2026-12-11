//
// Tests for global_options_nested.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const global_options_nested = @import("global_options_nested.zig");

const testing = std.testing;

test "global_options_nested --global sub --local" {
    try forked_main.expect_main_run(global_options_nested.main, &.{
        .args = &.{ "global_options_nested", "--global", "sub", "--local" },
        .stdout =
        \\{
        \\  opts: { local: true },
        \\  optsWithGlobals: { local: true, global: true }
        \\}
        \\
        ,
    });
}

test "global_options_nested sub --help" {
    try forked_main.expect_main_run(global_options_nested.main, &.{
        .args = &.{ "global_options_nested", "sub", "--help" },
        .stdout =
        \\Usage: global_options_nested sub [options]
        \\
        \\Options:
        \\  -l, --local
        \\  -h, --help    display help for command
        \\
        \\Global Options:
        \\  -g, --global
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "global_options_nested frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        global_options_nested.main,
        &.{"global_options_nested"},
        0,
    );
}

//
// Goal: `write_js_object` keeps an object that fits on one line, as `console.log` does; the
// command lines of this program print one that does not fit.
// Method: write an object of two short properties.
//
test "write_js_object writes a short object on one line" {
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try global_options_nested.write_js_object(&output.writer, &.{ "opts", "more" }, &.{
        "{}",
        "{ a: true }",
    });
    try testing.expectEqualStrings("{ opts: {}, more: { a: true } }", output.written());
}
