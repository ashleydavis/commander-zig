//
// Tests for configure_help.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const configure_help = @import("configure_help.zig");

test "configure_help --help" {
    try forked_main.expect_main_run(configure_help.main, &.{
        .args = &.{ "configure_help", "--help" },
        .stdout =
        \\Usage: configure_help [options] [command]
        \\
        \\Options:
        \\  --pond
        \\  --river
        \\  -h, --help  display help for command
        \\
        \\Commands:
        \\  aardvark    medium-sized, burrowing, nocturnal mammal
        \\  beaver      large, semiaquatic rodent
        \\  help        display help for command
        \\  zebra       African equines with distinctive black-and-white striped coats
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "configure_help frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(configure_help.main, &.{"configure_help"}, 0);
}
