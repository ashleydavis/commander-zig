//
// Tests for options_extra.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const options_extra = @import("options_extra.zig");

const testing = std.testing;

test "options_extra --help" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--help" },
        .stdout =
        \\Usage: options_extra [options]
        \\
        \\Options:
        \\  -t, --timeout <delay>  timeout in seconds (default: one minute)
        \\  -d, --drink <size>     drink cup size (choices: "small", "medium", "large")
        \\  -p, --port <number>    port number (env: PORT)
        \\  --donate [amount]      optional donation in dollars (preset: "20")
        \\  --disable-server       disables the server
        \\  --free-drink           small drink included free
        \\  -h, --help             display help for command
        \\
        ,
    });
}

test "options_extra --drink huge" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--drink", "huge" },
        .exit_code = 1,
        .stderr =
        "error: option '-d, --drink <size>' argument 'huge' is invalid. Allowed choices are smal"
        ++ "l, medium, large.\n",
    });
}

test "options_extra --free-drink" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--free-drink" },
        .stdout =
        \\Options:  { timeout: 60, freeDrink: true, drink: 'small' }
        \\
        ,
    });
}

test "PORT=80 options_extra" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "PORT",
            .value = "80",
        },
    };
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra" },
        .environment = &environment,
        .stdout =
        \\Options:  { timeout: 60, port: '80' }
        \\
        ,
    });
}

test "options_extra --donate" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--donate" },
        .stdout =
        \\Options:  { timeout: 60, donate: 20 }
        \\
        ,
    });
}

test "options_extra --donate 30.50" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--donate", "30.50" },
        .stdout =
        \\Options:  { timeout: 60, donate: 30.5 }
        \\
        ,
    });
}

test "options_extra --donate abc" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--donate", "abc" },
        .stdout =
        \\Options:  { timeout: 60, donate: NaN }
        \\
        ,
    });
}

test "options_extra --disable-server --port 8000" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--disable-server", "--port", "8000" },
        .exit_code = 1,
        .stderr =
        \\error: option '--disable-server' cannot be used with option '-p, --port <number>'
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_extra frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(options_extra.main, &.{"options_extra"}, 0);
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "options_extra --donate=-0" {
    try forked_main.expect_main_run(options_extra.main, &.{
        .args = &.{ "options_extra", "--donate=-0" },
        .stdout =
        \\Options:  { timeout: 60, donate: -0 }
        \\
        ,
    });
}

//
// Writes a list with `write_js_value`, for the test below.
//
fn write_list_value(unused: void) anyerror!void {
    _ = unused;
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try options_extra.write_js_value(&output.writer, .{
        .list = &.{},
    });
}

//
// Goal: `write_js_value` stops on a list, which the options of this program never hold.
// Method: write an empty list in a forked child.
//
test "write_js_value stops on a list" {
    try forked_main.expect_child_panic({}, write_list_value, "reached unreachable code");
}
