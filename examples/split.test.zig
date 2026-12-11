//
// Tests for split.zig: each command line in its header comment, run through the example's `main` in
// a forked child, writes what the header shows and ends with the exit code commander.js ends with.
//

const forked_main = @import("forked_main");
const split = @import("split.zig");

test "split -s - --fits a-b-c" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "-s", "-", "--fits", "a-b-c" },
        .exit_code = 1,
        .stderr =
        \\error: unknown option '--fits'
        \\(Did you mean --first?)
        \\
        ,
    });
}

test "split -s - --first a-b-c" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "-s", "-", "--first", "a-b-c" },
        .stdout =
        \\[ 'a' ]
        \\
        ,
    });
}

test "split --separator=, a,b,c" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "--separator=,", "a,b,c" },
        .stdout =
        \\[ 'a', 'b', 'c' ]
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "split frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(split.main, &.{"split"}, 0);
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "split abc" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "abc" },
        .stdout =
        \\[ 'abc' ]
        \\
        ,
    });
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "split -s '' abc" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "-s", "", "abc" },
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
test "split -s '' --first abc" {
    try forked_main.expect_main_run(split.main, &.{
        .args = &.{ "split", "-s", "", "--first", "abc" },
        .stdout =
        \\[ 'a' ]
        \\
        ,
    });
}
