//
// Tests for global_options_added.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const global_options_added = @import("global_options_added.zig");

const testing = std.testing;

test "global_options_added --help" {
    try forked_main.expect_main_run(global_options_added.main, &.{
        .args = &.{ "global_options_added", "--help" },
        .stdout =
        \\Usage: global_options_added [options] [command]
        \\
        \\Options:
        \\  -h, --help                display help for command
        \\
        \\Commands:
        \\  print [options]
        \\  serve [options]
        \\  help [options] [command]  display help for command
        \\
        ,
    });
}

test "global_options_added print --help" {
    try forked_main.expect_main_run(global_options_added.main, &.{
        .args = &.{ "global_options_added", "print", "--help" },
        .stdout =
        \\Usage: global_options_added print [options]
        \\
        \\Options:
        \\  -v, --verbose  use verbose logging
        \\  --a4           Use A4 sized paper
        \\  -d, --debug
        \\  -h, --help     display help for command
        \\
        ,
    });
}

test "global_options_added serve --help" {
    try forked_main.expect_main_run(global_options_added.main, &.{
        .args = &.{ "global_options_added", "serve", "--help" },
        .stdout =
        \\Usage: global_options_added serve [options]
        \\
        \\Options:
        \\  -v, --verbose        use verbose logging
        \\  -p, --port <number>  port number for server
        \\  -d, --debug
        \\  -h, --help           display help for command
        \\
        ,
    });
}

test "global_options_added serve --debug --verbose" {
    try forked_main.expect_main_run(global_options_added.main, &.{
        .args = &.{ "global_options_added", "serve", "--debug", "--verbose" },
        .stdout =
        \\serve options: { debug: true, verbose: true }
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "global_options_added frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        global_options_added.main,
        &.{"global_options_added"},
        0,
    );
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "global_options_added serve --port 80" {
    try forked_main.expect_main_run(global_options_added.main, &.{
        .args = &.{ "global_options_added", "serve", "--port", "80" },
        .stdout =
        \\serve options: { port: '80' }
        \\
        ,
    });
}

//
// Makes a subcommand with `create_command_with_verbose` and destroys it, for the allocation
// failure test.
//
fn create_and_destroy_verbose(gpa: std.mem.Allocator, program: *commander.Command) !void {
    const created = try global_options_added.create_command_with_verbose(
        gpa,
        null,
        program,
        "serve",
    );
    created.destroy(gpa);
}

//
// Goal: `create_command_with_verbose` frees the subcommand when an allocation fails.
// Method: fail each allocation in turn.
//
test "create_command_with_verbose frees its memory when an allocation fails" {
    var program: commander.Command = .{};
    defer program.deinit(testing.allocator);

    try testing.checkAllAllocationFailures(testing.allocator, create_and_destroy_verbose, .{
        &program,
    });
}

//
// Writes option values holding a number with `write_js_options`, for the test below.
//
fn write_number_option(unused: void) anyerror!void {
    _ = unused;
    var values: commander.OptionValueMap = .empty;
    defer values.deinit(testing.allocator);

    try values.put(testing.allocator, "port", .{
        .integer = 80,
    });
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try global_options_added.write_js_options(&output.writer, &values);
}

//
// Goal: `write_js_options` stops on a value that is not a boolean or text, which the options of
// this program never hold.
// Method: write a number in a forked child.
//
test "write_js_options stops on a number" {
    try forked_main.expect_child_panic({}, write_number_option, "reached unreachable code");
}
