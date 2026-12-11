//
// Tests for help_centered.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const help_centered = @import("help_centered.zig");

test "help_centered --help" {
    try forked_main.expect_main_run(help_centered.main, &.{
        .args = &.{ "help_centered", "--help" },
        .stdout =
        \\Usage: help_centered [options] [command]
        \\
        \\Options:
        \\               -s  short flag
        \\       -f, --flag  short and long flag
        \\  --long <number>  long flag
        \\       -h, --help  display help for command
        \\
        \\Commands:
        \\        compile|c  compile something
        \\              run  run something
        \\            print  print something
        \\   help [command]  display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "help_centered frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(help_centered.main, &.{"help_centered"}, 0);
}
