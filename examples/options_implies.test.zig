//
// Tests for options_implies.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const options_implies = @import("options_implies.zig");

test "options_implies" {
    try forked_main.expect_main_run(options_implies.main, &.{
        .args = &.{ "options_implies" },
        .stdout =
        \\{ logLevel: 'info' }
        \\
        ,
    });
}

test "options_implies --quiet" {
    try forked_main.expect_main_run(options_implies.main, &.{
        .args = &.{ "options_implies", "--quiet" },
        .stdout =
        \\{ logLevel: 'off', quiet: true }
        \\
        ,
    });
}

test "options_implies --log-level=warning --quiet" {
    try forked_main.expect_main_run(options_implies.main, &.{
        .args = &.{ "options_implies", "--log-level=warning", "--quiet" },
        .stdout =
        \\{ logLevel: 'warning', quiet: true }
        \\
        ,
    });
}

test "options_implies --cheese=cheddar" {
    try forked_main.expect_main_run(options_implies.main, &.{
        .args = &.{ "options_implies", "--cheese=cheddar" },
        .stdout =
        \\{ logLevel: 'info', cheese: 'cheddar', dairy: true }
        \\
        ,
    });
}

test "options_implies --no-cheese" {
    try forked_main.expect_main_run(options_implies.main, &.{
        .args = &.{ "options_implies", "--no-cheese" },
        .stdout =
        \\{ logLevel: 'info', cheese: false, dairy: false }
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "options_implies frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(options_implies.main, &.{"options_implies"}, 0);
}
