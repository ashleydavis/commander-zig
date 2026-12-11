//
// Tests for options_custom_processing.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const options_custom_processing = @import("options_custom_processing.zig");

test "options_custom_processing -f 1e2" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "-f", "1e2" },
        .stdout =
        \\float: 100
        \\
        ,
    });
}

test "options_custom_processing --integer 2" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "--integer", "2" },
        .stdout =
        \\integer: 2
        \\
        ,
    });
}

test "options_custom_processing --integer x" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "--integer", "x" },
        .exit_code = 1,
        .stderr =
        \\error: option '-i, --integer <number>' argument 'x' is invalid. Not a number.
        \\
        ,
    });
}

test "options_custom_processing -f 2.5kg --integer 12abc" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "-f", "2.5kg", "--integer", "12abc" },
        .stdout =
        \\float: 2.5
        \\integer: 12
        \\
        ,
    });
}

test "options_custom_processing -v -v -v" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "-v", "-v", "-v" },
        .stdout =
        \\verbosity: 3
        \\
        ,
    });
}

test "options_custom_processing -c a -c b -c c" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "-c", "a", "-c", "b", "-c", "c" },
        .stdout =
        \\[ 'a', 'b', 'c' ]
        \\
        ,
    });
}

test "options_custom_processing --list x,y,z" {
    try forked_main.expect_main_run(options_custom_processing.main, &.{
        .args = &.{ "options_custom_processing", "--list", "x,y,z" },
        .stdout =
        \\[ 'x', 'y', 'z' ]
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_custom_processing frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_custom_processing.main,
        &.{"options_custom_processing"},
        0,
    );
}
