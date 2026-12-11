//
// Tests for custom_help_text.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const custom_help_text = @import("custom_help_text.zig");

test "custom_help_text --help" {
    try forked_main.expect_main_run(custom_help_text.main, &.{
        .args = &.{ "custom_help_text", "--help" },
        .stdout =
        \\Usage: custom_help_text [options]
        \\
        \\Options:
        \\  -f, --foo   enable some foo
        \\  -h, --help  display help for command
        \\
        \\
        \\Example call:
        \\  $ custom_help_text --help
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "custom_help_text frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        custom_help_text.main,
        &.{"custom_help_text"},
        0,
    );
}
