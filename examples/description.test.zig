//
// Tests for description.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const description = @import("description.zig");

test "description -h" {
    try forked_main.expect_main_run(description.main, &.{
        .args = &.{ "description", "-h" },
        .stdout =
        \\Usage: description [options]
        \\
        \\Application simple description
        \\
        \\Options:
        \\  -V, --version  output the version number
        \\  -f, --foo      enable some foo
        \\  -b, --bar      enable some bar
        \\  -B, --baz      enable some baz
        \\  -h, --help     display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "description frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(description.main, &.{"description"}, 0);
}

//
// A command line beyond those in the header comment, for code they leave unrun. commander.js
// writes the same output and exits with the same code.
//
test "description" {
    try forked_main.expect_main_run(description.main, &.{
        .args = &.{ "description" },
        .stdout =
        \\Usage: description [options]
        \\
        \\Application simple description
        \\
        \\Options:
        \\  -V, --version  output the version number
        \\  -f, --foo      enable some foo
        \\  -b, --bar      enable some bar
        \\  -B, --baz      enable some baz
        \\  -h, --help     display help for command
        \\
        ,
    });
}
