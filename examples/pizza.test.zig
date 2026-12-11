//
// Tests for pizza.zig: each command line in its header comment, run through the example's `main` in
// a forked child, writes what the header shows and ends with the exit code commander.js ends with.
//

const forked_main = @import("forked_main");
const pizza = @import("pizza.zig");

test "pizza --help" {
    try forked_main.expect_main_run(pizza.main, &.{
        .args = &.{ "pizza", "--help" },
        .stdout =
        \\Usage: pizza [options]
        \\
        \\An application for pizza ordering
        \\
        \\Options:
        \\  -p, --peppers        Add peppers
        \\  -c, --cheese <type>  Add the specified type of cheese (default: "marble")
        \\  -C, --no-cheese      You do not want any cheese
        \\  -h, --help           display help for command
        \\
        ,
    });
}

test "pizza --peppers --cheese=blue" {
    try forked_main.expect_main_run(pizza.main, &.{
        .args = &.{ "pizza", "--peppers", "--cheese=blue" },
        .stdout =
        \\you ordered a pizza with:
        \\  - peppers
        \\  - blue cheese
        \\
        ,
    });
}

test "pizza --no-cheese" {
    try forked_main.expect_main_run(pizza.main, &.{
        .args = &.{ "pizza", "--no-cheese" },
        .stdout =
        \\you ordered a pizza with:
        \\  - no cheese
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "pizza frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(pizza.main, &.{"pizza"}, 0);
}
