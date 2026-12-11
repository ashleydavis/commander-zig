//
// Tests for options_env.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const options_env = @import("options_env.zig");

const testing = std.testing;

test "options_env --help" {
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env", "--help" },
        .stdout =
        \\Usage: options_env [options]
        \\
        \\Options:
        \\  -p, --port <number>  specify port number (default: 80, env: PORT)
        \\  -c, --colour         turn on colour output (env: COLOUR)
        \\  -C, --no-colour      turn off colour output (env: NO_COLOUR)
        \\  -s, --size <type>    specify size of drink (choices: "small", "medium",
        \\                       "large", env: SIZE)
        \\  -h, --help           display help for command
        \\
        ,
    });
}

test "options_env" {
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .stdout =
        \\{ port: 80 }
        \\
        ,
    });
}

test "PORT=9001 options_env" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "PORT",
            .value = "9001",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .environment = &environment,
        .stdout =
        \\{ port: '9001' }
        \\
        ,
    });
}

test "PORT=9001 options_env --port 123" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "PORT",
            .value = "9001",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env", "--port", "123" },
        .environment = &environment,
        .stdout =
        \\{ port: '123' }
        \\
        ,
    });
}

test "COLOUR= options_env" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "COLOUR",
            .value = "",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, colour: true }
        \\
        ,
    });
}

test "COLOUR= options_env --no-colour" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "COLOUR",
            .value = "",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env", "--no-colour" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, colour: false }
        \\
        ,
    });
}

test "NO_COLOUR= options_env" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "NO_COLOUR",
            .value = "",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, colour: false }
        \\
        ,
    });
}

test "NO_COLOUR= options_env --colour" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "NO_COLOUR",
            .value = "",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env", "--colour" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, colour: true }
        \\
        ,
    });
}

test "SIZE=small options_env" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "SIZE",
            .value = "small",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, size: 'small' }
        \\
        ,
    });
}

test "SIZE=enormous options_env" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "SIZE",
            .value = "enormous",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env" },
        .environment = &environment,
        .exit_code = 1,
        .stderr =
        "error: option '-s, --size <type>' value 'enormous' from env 'SIZE' is invalid. Allowed "
        ++ "choices are small, medium, large.\n",
    });
}

test "SIZE=enormous options_env --size=large" {
    const environment = [_]forked_main.EnvironmentVariable{
        .{
            .name = "SIZE",
            .value = "enormous",
        },
    };
    try forked_main.expect_main_run(options_env.main, &.{
        .args = &.{ "options_env", "--size=large" },
        .environment = &environment,
        .stdout =
        \\{ port: 80, size: 'large' }
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_env frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(options_env.main, &.{"options_env"}, 0);
}

//
// Writes a list with `write_js_value`, for the test below.
//
fn write_list_value(unused: void) anyerror!void {
    _ = unused;
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try options_env.write_js_value(&output.writer, .{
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

//
// Goal: `write_js_value` writes a float as `console.log` does, which the options of this
// program never hold.
// Method: write 2.5.
//
test "write_js_value writes a float" {
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    try options_env.write_js_value(&output.writer, .{
        .float = 2.5,
    });
    try testing.expectEqualStrings("2.5", output.written());
}
