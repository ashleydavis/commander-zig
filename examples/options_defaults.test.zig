//
// Tests for options_defaults.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const options_defaults = @import("options_defaults.zig");

test "options_defaults" {
    try forked_main.expect_main_run(options_defaults.main, &.{
        .args = &.{ "options_defaults" },
        .stdout =
        \\cheese: blue
        \\
        ,
    });
}

test "options_defaults --cheese stilton" {
    try forked_main.expect_main_run(options_defaults.main, &.{
        .args = &.{ "options_defaults", "--cheese", "stilton" },
        .stdout =
        \\cheese: stilton
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_defaults frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        options_defaults.main,
        &.{"options_defaults"},
        0,
    );
}
