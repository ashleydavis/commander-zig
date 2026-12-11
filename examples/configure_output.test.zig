//
// Tests for configure_output.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const configure_output = @import("configure_output.zig");

const testing = std.testing;

test "configure_output --version" {
    try forked_main.expect_main_run(configure_output.main, &.{
        .args = &.{ "configure_output", "--version" },
        .stdout =
        \\[OUT] 1.2.3
        \\
        ,
    });
}

test "configure_output --unknown" {
    try forked_main.expect_main_run(configure_output.main, &.{
        .args = &.{ "configure_output", "--unknown" },
        .exit_code = 1,
        .stdout =
        "[ERR] \x1b[31merror: unknown option '--unknown'\n"
        ++ "\x1b[0m",
    });
}

test "configure_output --help" {
    try forked_main.expect_main_run(configure_output.main, &.{
        .args = &.{ "configure_output", "--help" },
        .stdout =
        \\[OUT] Usage: configure_output [options] [command]
        \\
        \\Options:
        \\  -V, --version   output the version number
        \\  -c, --compress
        \\  -h, --help      display help for command
        \\
        \\Commands:
        \\  sub-command
        \\  help [command]  display help for command
        \\
        ,
    });
}

test "configure_output" {
    try forked_main.expect_main_run(configure_output.main, &.{
        .args = &.{ "configure_output" },
        .exit_code = 1,
        .stdout =
        \\[ERR] Usage: configure_output [options] [command]
        \\
        \\Options:
        \\  -V, --version   output the version number
        \\  -c, --compress
        \\  -h, --help      display help for command
        \\
        \\Commands:
        \\  sub-command
        \\  help [command]  display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "configure_output frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        configure_output.main,
        &.{"configure_output"},
        0,
    );
}

//
// Goal: the prefix writer passes on every slice it is given with one prefix, and repeats the
// last slice `splat` times, as `std.Io.Writer` asks of a drain.
// Method: write three slices, the last splatted twice, through a writer whose buffer holds one
// byte, so each write goes to the drain.
//
test "prefix_writer_drain writes every slice after one prefix" {
    var target: std.Io.Writer.Allocating = .init(testing.allocator);
    defer target.deinit();

    var buffer: [1]u8 = undefined;
    var prefix_writer = configure_output.prefix_writer_init(&buffer, "[OUT] ", &target.writer);
    try testing.expectEqual(@as(usize, 7), try prefix_writer.interface.writeSplat(&.{
        "ab",
        "c",
        "de",
    }, 2));
    try testing.expectEqualStrings("[OUT] abcdede", target.written());
}
