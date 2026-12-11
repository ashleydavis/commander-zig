//
// Tests for hook.zig: each command line in its header comment, run through the example's `main` in
// a forked child, writes what the header shows and ends with the exit code commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const hook = @import("hook.zig");

const testing = std.testing;

test "hook start" {
    try forked_main.expect_main_run(hook.main, &.{
        .args = &.{ "hook", "start" },
        .stdout =
        \\Starting server.js on port 8080
        \\
        ,
    });
}

test "hook --trace start --port 9000 test.js" {
    try forked_main.expect_main_run(hook.main, &.{
        .args = &.{ "hook", "--trace", "start", "--port", "9000", "test.js" },
        .stdout =
        \\>>>>
        \\About to call action handler for subcommand: start
        \\arguments: [ 'test.js' ]
        \\options: { port: '9000' }
        \\<<<<
        \\Starting test.js on port 9000
        \\
        ,
    });
}

//
// Goal: `--profile` writes how long the subcommand took, in seconds from one second up and in
// milliseconds below, as the header shows `command duration: 1.000s`.
// Method: run `start` with a delay of one second and with none. The duration varies from run to
// run, so only its form is checked: the unit, and the whole seconds for the delay of one second.
//
test "hook --profile start --delay 1" {
    try expect_profile_run(&.{ "hook", "--profile", "start", "--delay", "1" }, "1.", "s\n");
    try expect_profile_run(&.{ "hook", "--profile", "start" }, "", "ms\n");
}

//
// Runs hook with `args` and checks it writes the start line, then a duration line that starts
// with `duration_start` after `command duration: ` and ends with `line_end`, and exits with 0.
//
fn expect_profile_run(
    args: []const [*:0]const u8,
    duration_start: []const u8,
    line_end: []const u8,
) !void {
    const gpa = testing.allocator;
    const forked_run = try forked_main.run_main_forked(gpa, hook.main, &.{
        .args = args,
    });
    defer gpa.free(forked_run.stdout);
    defer gpa.free(forked_run.stderr);

    const start_line = "Starting server.js on port 8080\ncommand duration: ";
    try testing.expectStringStartsWith(forked_run.stdout, start_line);
    try testing.expectStringStartsWith(forked_run.stdout[start_line.len..], duration_start);
    try testing.expectStringEndsWith(forked_run.stdout, line_end);
    try testing.expectEqualStrings("", forked_run.stderr);
    try testing.expectEqual(std.process.Child.Term{ .exited = 0 }, forked_run.term);
}

test "hook --env=production.env start" {
    try forked_main.expect_main_run(hook.main, &.{
        .args = &.{ "hook", "--env=production.env", "start" },
        .stdout =
        \\Reading production.env...
        \\About to call subcommand: start
        \\Starting server.js on port 80
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "hook frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(hook.main, &.{"hook"}, 0);
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "hook --trace start" {
    try forked_main.expect_main_run(hook.main, &.{
        .args = &.{ "hook", "--trace", "start" },
        .stdout =
        \\>>>>
        \\About to call action handler for subcommand: start
        \\arguments: []
        \\options: { port: 8080 }
        \\<<<<
        \\Starting server.js on port 8080
        \\
        ,
    });
}

//
// Runs `start_action` on a `start` command whose port is a boolean, for the test below.
//
fn start_with_boolean_port(unused: void) anyerror!void {
    _ = unused;
    const gpa = testing.allocator;
    var output: std.Io.Writer.Allocating = .init(gpa);
    defer output.deinit();

    var environ_map: std.process.Environ.Map = .init(gpa);
    defer environ_map.deinit();

    var state: hook.HookState = .{
        .io = testing.io,
        .environ_map = &environ_map,
    };
    var command: commander.Command = .{
        ._name = "start",
    };
    defer command.deinit(gpa);

    command.output = .{
        .out = &output.writer,
        .err = &output.writer,
    };
    try command.processed_args.append(gpa, try commander.clone_value(gpa, .{
        .string = "server.js",
    }));
    _ = command.set_option_value(gpa, "port", .{
        .boolean = true,
    });
    try command.check_definition();
    try hook.start_action(gpa, &state, &command);
}

//
// Goal: `start_action` stops on a port that is not a number or text, which the `--port` option
// never holds.
// Method: run it in a forked child with a boolean port.
//
test "start_action stops on a boolean port" {
    try forked_main.expect_child_panic({}, start_with_boolean_port, "reached unreachable code");
}

//
// Writes option values holding a boolean with `write_js_options`, for the test below.
//
fn write_boolean_option(unused: void) anyerror!void {
    _ = unused;
    var values: commander.OptionValueMap = .empty;
    defer values.deinit(testing.allocator);

    try values.put(testing.allocator, "trace", .{
        .boolean = true,
    });
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try hook.write_js_options(&output.writer, &values);
}

//
// Goal: `write_js_options` stops on a value that is not text or a number, which the options of
// the `start` command never hold.
// Method: write a boolean in a forked child.
//
test "write_js_options stops on a boolean" {
    try forked_main.expect_child_panic({}, write_boolean_option, "reached unreachable code");
}
