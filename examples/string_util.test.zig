//
// Tests for string_util.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const string_util = @import("string_util.zig");

test "string_util" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util" },
        .exit_code = 1,
        .stderr =
        \\Usage: string-util [options] [command]
        \\
        \\CLI to some JavaScript string utilities
        \\
        \\Options:
        \\  -V, --version                output the version number
        \\  -h, --help                   display help for command
        \\
        \\Commands:
        \\  split [options] <string>     Split a string into substrings and display as an
        \\                               array.
        \\  join [options] <strings...>  Join the command-arguments into a single string
        \\  help [command]               display help for command
        \\
        ,
    });
}

test "string_util help split" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "help", "split" },
        .stdout =
        \\Usage: string-util split [options] <string>
        \\
        \\Split a string into substrings and display as an array.
        \\
        \\Arguments:
        \\  string                  string to split
        \\
        \\Options:
        \\  --first                 display just the first substring
        \\  -s, --separator <char>  separator character (default: ",")
        \\  -h, --help              display help for command
        \\
        ,
    });
}

test "string_util split --separator=- a-b-c" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "split", "--separator=-", "a-b-c" },
        .stdout =
        \\[ 'a', 'b', 'c' ]
        \\
        ,
    });
}

test "string_util split --first a,b,c" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "split", "--first", "a,b,c" },
        .stdout =
        \\[ 'a' ]
        \\
        ,
    });
}

test "string_util join a b c d" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "join", "a", "b", "c", "d" },
        .stdout =
        \\a,b,c,d
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "string_util frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(string_util.main, &.{"string_util"}, 0);
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "string_util split --separator= abc" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "split", "--separator=", "abc" },
        .stdout =
        \\[ 'a', 'b', 'c' ]
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "string_util split --separator= --first abc" {
    try forked_main.expect_main_run(string_util.main, &.{
        .args = &.{ "string_util", "split", "--separator=", "--first", "abc" },
        .stdout =
        \\[ 'a' ]
        \\
        ,
    });
}
