//
// Tests for argument.zig: each command line in its header comment, run through the example's `main`
// in a forked child, writes what the header shows and ends with the exit code commander.js ends
// with.
//

const forked_main = @import("forked_main");
const argument = @import("argument.zig");

test "argument --help" {
    try forked_main.expect_main_run(argument.main, &.{
        .args = &.{ "argument", "--help" },
        .stdout =
        \\Usage: connect [options] <server> [user]
        \\
        \\Example program with argument descriptions
        \\
        \\Arguments:
        \\  server      connect to the specified server
        \\  user        user account for connection (default: "guest")
        \\
        \\Options:
        \\  -h, --help  display help for command
        \\
        ,
    });
}

test "argument main.remote.site" {
    try forked_main.expect_main_run(argument.main, &.{
        .args = &.{ "argument", "main.remote.site" },
        .stdout =
        \\server: main.remote.site
        \\user: guest
        \\
        ,
    });
}

test "argument main.remote.site admin" {
    try forked_main.expect_main_run(argument.main, &.{
        .args = &.{ "argument", "main.remote.site", "admin" },
        .stdout =
        \\server: main.remote.site
        \\user: admin
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "argument frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(argument.main, &.{"argument"}, 0);
}
