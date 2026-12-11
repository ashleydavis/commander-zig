//
// Tests for alias.zig: each command line in its header comment, run through the example's `main` in
// a forked child, writes what the header shows and ends with the exit code commander.js ends with.
//

const forked_main = @import("forked_main");
const alias = @import("alias.zig");

test "alias --help" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "--help" },
        .stdout =
        \\Usage: alias [options] [command]
        \\
        \\Options:
        \\  -h, --help        display help for command
        \\
        \\Commands:
        \\  exec|ex <script>
        \\  print|p <file>
        \\  help [command]    display help for command
        \\
        ,
    });
}

test "alias exec script" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "exec", "script" },
        .stdout =
        \\execute: script
        \\
        ,
    });
}

test "alias ex script" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "ex", "script" },
        .stdout =
        \\execute: script
        \\
        ,
    });
}

test "alias print file" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "print", "file" },
        .stdout =
        \\print: file
        \\
        ,
    });
}

test "alias pr file" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "pr", "file" },
        .stdout =
        \\print: file
        \\
        ,
    });
}

test "alias show file" {
    try forked_main.expect_main_run(alias.main, &.{
        .args = &.{ "alias", "show", "file" },
        .stdout =
        \\print: file
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "alias frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(alias.main, &.{"alias"}, 0);
}
