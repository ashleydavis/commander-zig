//
// Tests for custom_help_text_all.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const custom_help_text_all = @import("custom_help_text_all.zig");

test "custom_help_text_all --help" {
    try forked_main.expect_main_run(custom_help_text_all.main, &.{
        .args = &.{ "custom_help_text_all", "--help" },
        .stdout =
        \\A W E S O M E
        \\
        \\Usage: awesome [options] [command]
        \\
        \\Options:
        \\  -h, --help      display help for command
        \\
        \\Commands:
        \\  extra
        \\  help [command]  display help for command
        \\
        \\See web site for further help
        \\
        ,
    });
}

test "custom_help_text_all extra --help" {
    try forked_main.expect_main_run(custom_help_text_all.main, &.{
        .args = &.{ "custom_help_text_all", "extra", "--help" },
        .stdout =
        \\A W E S O M E
        \\
        \\Note: the extra command does not do anything
        \\Usage: awesome extra [options]
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        \\Examples:
        \\  awesome extra --help
        \\  awesome help extra
        \\
        \\See web site for further help
        \\
        ,
    });
}

test "custom_help_text_all" {
    try forked_main.expect_main_run(custom_help_text_all.main, &.{
        .args = &.{ "custom_help_text_all" },
        .exit_code = 1,
        .stderr =
        \\A W E S O M E
        \\
        \\Usage: awesome [options] [command]
        \\
        \\Options:
        \\  -h, --help      display help for command
        \\
        \\Commands:
        \\  extra
        \\  help [command]  display help for command
        \\
        \\Help being displayed for an error
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "custom_help_text_all frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        custom_help_text_all.main,
        &.{"custom_help_text_all"},
        0,
    );
}
