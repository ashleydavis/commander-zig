//
// Tests for options_required.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const options_required = @import("options_required.zig");

test "options_required" {
    try forked_main.expect_main_run(options_required.main, &.{
        .args = &.{ "options_required" },
        .exit_code = 1,
        .stderr =
        \\error: required option '-c, --cheese <type>' not specified
        \\
        ,
    });
}

test "options_required --cheese blue" {
    try forked_main.expect_main_run(options_required.main, &.{
        .args = &.{ "options_required", "--cheese", "blue" },
        .stdout =
        \\Cheese type: blue
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_required frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_required.main,
        &.{"options_required"},
        0,
    );
}
