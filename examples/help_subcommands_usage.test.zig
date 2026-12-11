//
// Tests for help_subcommands_usage.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const help_subcommands_usage = @import("help_subcommands_usage.zig");

test "help_subcommands_usage help" {
    try forked_main.expect_main_run(help_subcommands_usage.main, &.{
        .args = &.{ "help_subcommands_usage", "help" },
        .stdout =
        \\Usage: help_subcommands_usage [options] [command]
        \\
        \\Options:
        \\  -h, --help                            display help for command
        \\
        \\Commands:
        \\  make -root ROOTDIR [-abc] <FILENAME>  example command with custom usage
        \\  serve [options] <SERVICE>             example command with default simple
        \\                                        usage
        \\  help [command]                        display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "help_subcommands_usage frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        help_subcommands_usage.main,
        &.{"help_subcommands_usage"},
        0,
    );
}
