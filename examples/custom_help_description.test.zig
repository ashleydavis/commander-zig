//
// Tests for custom_help_description.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const custom_help_description = @import("custom_help_description.zig");

test "custom_help_description -c" {
    try forked_main.expect_main_run(custom_help_description.main, &.{
        .args = &.{ "custom_help_description", "-c" },
        .stdout =
        \\Usage: custom_help_description [options] [command]
        \\
        \\Options:
        \\  -s, --sessions           add session support
        \\  -t, --template <engine>  specify template engine (default: "jade")
        \\  -c, --HELP               custom help message
        \\
        \\Commands:
        \\  child [options]
        \\  help [command]           display help for command
        \\
        ,
    });
}

test "custom_help_description child --HELP" {
    try forked_main.expect_main_run(custom_help_description.main, &.{
        .args = &.{ "custom_help_description", "child", "--HELP" },
        .stdout =
        \\Usage: custom_help_description child [options]
        \\
        \\Options:
        \\  --gender    specific gender of child
        \\  -c, --HELP  custom help message
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "custom_help_description frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        custom_help_description.main,
        &.{"custom_help_description"},
        0,
    );
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "custom_help_description child" {
    try forked_main.expect_main_run(custom_help_description.main, &.{
        .args = &.{ "custom_help_description", "child" },
        .stdout =
        \\Childsubcommand...
        \\
        ,
    });
}
