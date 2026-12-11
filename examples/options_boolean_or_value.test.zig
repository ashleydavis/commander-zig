//
// Tests for options_boolean_or_value.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const options_boolean_or_value = @import("options_boolean_or_value.zig");

test "options_boolean_or_value" {
    try forked_main.expect_main_run(options_boolean_or_value.main, &.{
        .args = &.{ "options_boolean_or_value" },
        .stdout =
        \\no cheese
        \\
        ,
    });
}

test "options_boolean_or_value --cheese" {
    try forked_main.expect_main_run(options_boolean_or_value.main, &.{
        .args = &.{ "options_boolean_or_value", "--cheese" },
        .stdout =
        \\add cheese
        \\
        ,
    });
}

test "options_boolean_or_value --cheese mozzarella" {
    try forked_main.expect_main_run(options_boolean_or_value.main, &.{
        .args = &.{ "options_boolean_or_value", "--cheese", "mozzarella" },
        .stdout =
        \\add cheese type mozzarella
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_boolean_or_value frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_boolean_or_value.main,
        &.{"options_boolean_or_value"},
        0,
    );
}
