//
// Tests for options_choices.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const options_choices = @import("options_choices.zig");

test "options_choices --help" {
    try forked_main.expect_main_run(options_choices.main, &.{
        .args = &.{ "options_choices", "--help" },
        .stdout =
        \\Usage: options_choices [options]
        \\
        \\Options:
        \\  -d, --drink <size>   drink cup size (choices: "small", "medium", "large")
        \\  --log-level <level>  how much to log (choices: "info", "warning", "error",
        \\                       default: "info")
        \\  -h, --help           display help for command
        \\
        ,
    });
}

test "options_choices --drink medium" {
    try forked_main.expect_main_run(options_choices.main, &.{
        .args = &.{ "options_choices", "--drink", "medium" },
        .stdout =
        \\drink: medium
        \\log level: info
        \\
        ,
    });
}

test "options_choices --log-level=error" {
    try forked_main.expect_main_run(options_choices.main, &.{
        .args = &.{ "options_choices", "--log-level=error" },
        .stdout =
        \\drink: none
        \\log level: error
        \\
        ,
    });
}

test "options_choices --drink huge" {
    try forked_main.expect_main_run(options_choices.main, &.{
        .args = &.{ "options_choices", "--drink", "huge" },
        .exit_code = 1,
        .stderr =
        "error: option '-d, --drink <size>' argument 'huge' is invalid. Allowed choices are smal"
        ++ "l, medium, large.\n",
    });
}

test "options_choices --log-level=debug" {
    try forked_main.expect_main_run(options_choices.main, &.{
        .args = &.{ "options_choices", "--log-level=debug" },
        .exit_code = 1,
        .stderr =
        "error: option '--log-level <level>' argument 'debug' is invalid. Allowed choices are in"
        ++ "fo, warning, error.\n",
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_choices frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(options_choices.main, &.{"options_choices"}, 0);
}
