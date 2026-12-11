//
// Tests for default_command.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const default_command = @import("default_command.zig");

test "default_command build" {
    try forked_main.expect_main_run(default_command.main, &.{
        .args = &.{ "default_command", "build" },
        .stdout =
        \\build
        \\
        ,
    });
}

test "default_command serve -p 8080" {
    try forked_main.expect_main_run(default_command.main, &.{
        .args = &.{ "default_command", "serve", "-p", "8080" },
        .stdout =
        \\server on port 8080
        \\
        ,
    });
}

test "default_command -p 443" {
    try forked_main.expect_main_run(default_command.main, &.{
        .args = &.{ "default_command", "-p", "443" },
        .stdout =
        \\server on port 443
        \\
        ,
    });
}

test "default_command --help" {
    try forked_main.expect_main_run(default_command.main, &.{
        .args = &.{ "default_command", "--help" },
        .stdout =
        \\Usage: default_command [options] [command]
        \\
        \\Options:
        \\  -h, --help       display help for command
        \\
        \\Commands:
        \\  build            build web site for deployment
        \\  deploy           deploy web site to production
        \\  serve [options]  launch web server
        \\  help [command]   display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "default_command frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(default_command.main, &.{"default_command"}, 0);
}
