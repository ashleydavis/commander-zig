//
// Tests for positional_options.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const positional_options = @import("positional_options.zig");

const testing = std.testing;

test "positional_options upload test.js" {
    try forked_main.expect_main_run(positional_options.main, &.{
        .args = &.{ "positional_options", "upload", "test.js" },
        .stdout =
        \\Uploading test.js to port 80
        \\
        ,
    });
}

test "positional_options -p upload test.js" {
    try forked_main.expect_main_run(positional_options.main, &.{
        .args = &.{ "positional_options", "-p", "upload", "test.js" },
        .stdout =
        \\Starting upload...
        \\Uploading test.js to port 80
        \\Finished upload
        \\
        ,
    });
}

test "positional_options upload -p 8080 test.js" {
    try forked_main.expect_main_run(positional_options.main, &.{
        .args = &.{ "positional_options", "upload", "-p", "8080", "test.js" },
        .stdout =
        \\Uploading test.js to port 8080
        \\
        ,
    });
}

test "positional_options -p upload -p 8080 test.js" {
    try forked_main.expect_main_run(positional_options.main, &.{
        .args = &.{ "positional_options", "-p", "upload", "-p", "8080", "test.js" },
        .stdout =
        \\Starting upload...
        \\Uploading test.js to port 8080
        \\Finished upload
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "positional_options frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        positional_options.main,
        &.{"positional_options"},
        0,
    );
}

//
// Runs `upload_action` on an `upload` subcommand whose port is a boolean, for the test below.
//
fn upload_with_boolean_port(unused: void) anyerror!void {
    _ = unused;
    const gpa = testing.allocator;
    var output: std.Io.Writer.Allocating = .init(gpa);
    defer output.deinit();

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    const upload_command = program.command(gpa, "upload", .{});
    try program.check_definition();
    upload_command.output = .{
        .out = &output.writer,
        .err = &output.writer,
    };
    try upload_command.processed_args.append(gpa, try commander.clone_value(gpa, .{
        .string = "test.js",
    }));
    _ = upload_command.set_option_value(gpa, "port", .{
        .boolean = true,
    });
    try upload_command.check_definition();
    try positional_options.upload_action(gpa, testing.io, upload_command);
}

//
// Goal: `upload_action` stops on a port that is not a number or text, which the `--port` option
// never holds.
// Method: run it in a forked child with a boolean port.
//
test "upload_action stops on a boolean port" {
    try forked_main.expect_child_panic({}, upload_with_boolean_port, "reached unreachable code");
}
