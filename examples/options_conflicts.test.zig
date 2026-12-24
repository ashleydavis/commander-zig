//
// Tests for options_conflicts.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const options_conflicts = @import("options_conflicts.zig");

const testing = std.testing;

test "options_conflicts pay --cash --credit-card" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "pay", "--cash", "--credit-card" },
        .exit_code = 1,
        .stderr =
        \\error: option '--cash' cannot be used with option '--credit-card'
        \\
        ,
    });
}

test "options_conflicts source" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "source" },
        .stdout =
        \\Running server on port: 80
        \\
        ,
    });
}

test "options_conflicts source --interactive" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "source", "--interactive" },
        .stdout =
        \\What do you want to do today?
        \\
        ,
    });
}

test "options_conflicts source --port 8080 --interactive" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "source", "--port", "8080", "--interactive" },
        .exit_code = 1,
        .stderr =
        \\error: option '--interactive' cannot be used with option '-p, --port <number>'
        \\
        ,
    });
}

test "PORT=8080 options_conflicts source --interactive" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "PORT",
            .value = "8080",
        },
    };
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "source", "--interactive" },
        .environment = &environment,
        .exit_code = 1,
        .stderr =
        \\error: option '--interactive' cannot be used with environment variable 'PORT'
        \\
        ,
    });
}

test "options_conflicts paint --colour=red --summer" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--colour=red", "--summer" },
        .exit_code = 1,
        .stderr =
        \\error: option '--summer' cannot be used with option '--colour <shade>'
        \\
        ,
    });
}

test "options_conflicts paint --no-colour --autumn" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--no-colour", "--autumn" },
        .exit_code = 1,
        .stderr =
        \\error: option '--autumn' cannot be used with option '--no-colour'
        \\
        ,
    });
}

test "options_conflicts paint --autumn" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--autumn" },
        .stdout =
        \\Painting colour is autumn
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_conflicts frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_conflicts.main,
        &.{"options_conflicts"},
        0,
    );
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts pay --cash" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "pay", "--cash" },
        .stdout =
        \\Paying by cash
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts pay --credit-card" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "pay", "--credit-card" },
        .stdout =
        \\Paying by credit card
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts pay" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "pay" },
        .stdout =
        \\Payment method unknown
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "PORT=8080 options_conflicts source" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "PORT",
            .value = "8080",
        },
    };
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "source" },
        .environment = &environment,
        .stdout =
        \\Running server on port: 8080
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts paint --colour=red" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--colour=red" },
        .stdout =
        \\Painting colour is red
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts paint --no-colour" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--no-colour" },
        .stdout =
        \\Painting colour is natural
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts paint --summer" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint", "--summer" },
        .stdout =
        \\Painting colour is summer
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_conflicts paint" {
    try forked_main.expect_main_run(options_conflicts.main, &.{
        .args = &.{ "options_conflicts", "paint" },
        .stdout =
        \\Painting colour is not specified
        \\
        ,
    });
}

//
// Runs `action_fn` on a command whose option `key` is `value`, for the tests below.
//
fn run_action_with_option(
    comptime action_fn: anytype,
    key: []const u8,
    value: commander.Value,
) anyerror!void {
    const gpa = testing.allocator;
    var output: std.Io.Writer.Allocating = .init(gpa);
    defer output.deinit();

    var command: commander.Command = .{};
    defer command.deinit(gpa);

    command.output = .{
        .out = &output.writer,
        .err = &output.writer,
    };
    _ = command.set_option_value(gpa, key, value);
    try command.check_definition();
    try action_fn(gpa, testing.io, &command);
}

//
// Runs `source_action` with a boolean port, for the test below.
//
fn source_with_boolean_port(unused: void) anyerror!void {
    _ = unused;
    try run_action_with_option(options_conflicts.source_action, "port", .{
        .boolean = true,
    });
}

//
// Goal: `source_action` stops on a port that is not a number or text, which the `--port` option
// never holds.
// Method: run it in a forked child with a boolean port.
//
test "source_action stops on a boolean port" {
    try forked_main.expect_child_panic({}, source_with_boolean_port, "reached unreachable code");
}

//
// Runs `paint_action` with a number for the colour, for the test below.
//
fn paint_with_number_colour(unused: void) anyerror!void {
    _ = unused;
    try run_action_with_option(options_conflicts.paint_action, "colour", .{
        .integer = 1,
    });
}

//
// Goal: `paint_action` stops on a colour that is not a boolean or text, which the `--colour` and
// `--no-colour` options never hold.
// Method: run it in a forked child with a number for the colour.
//
test "paint_action stops on a number for the colour" {
    try forked_main.expect_child_panic({}, paint_with_number_colour, "reached unreachable code");
}
