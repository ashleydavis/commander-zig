//
// Tests for options_negatable.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const options_negatable = @import("options_negatable.zig");

test "options_negatable" {
    try forked_main.expect_main_run(options_negatable.main, &.{
        .args = &.{ "options_negatable" },
        .stdout =
        \\You ordered a pizza with sauce and mozzarella cheese
        \\
        ,
    });
}

test "options_negatable --no-sauce" {
    try forked_main.expect_main_run(options_negatable.main, &.{
        .args = &.{ "options_negatable", "--no-sauce" },
        .stdout =
        \\You ordered a pizza with no sauce and mozzarella cheese
        \\
        ,
    });
}

test "options_negatable --cheese=blue" {
    try forked_main.expect_main_run(options_negatable.main, &.{
        .args = &.{ "options_negatable", "--cheese=blue" },
        .stdout =
        \\You ordered a pizza with sauce and blue cheese
        \\
        ,
    });
}

test "options_negatable --no-sauce --no-cheese" {
    try forked_main.expect_main_run(options_negatable.main, &.{
        .args = &.{ "options_negatable", "--no-sauce", "--no-cheese" },
        .stdout =
        \\You ordered a pizza with no sauce and no cheese
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_negatable frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_negatable.main,
        &.{"options_negatable"},
        0,
    );
}
