//
// Tests for custom_version.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const custom_version = @import("custom_version.zig");

test "custom_version -v" {
    try forked_main.expect_main_run(custom_version.main, &.{
        .args = &.{ "custom_version", "-v" },
        .stdout =
        \\0.0.1
        \\
        ,
    });
}

test "custom_version --VERSION" {
    try forked_main.expect_main_run(custom_version.main, &.{
        .args = &.{ "custom_version", "--VERSION" },
        .stdout =
        \\0.0.1
        \\
        ,
    });
}

test "custom_version --help" {
    try forked_main.expect_main_run(custom_version.main, &.{
        .args = &.{ "custom_version", "--help" },
        .stdout =
        \\Usage: custom_version [options]
        \\
        \\Options:
        \\  -v, --VERSION            new version message
        \\  -s, --sessions           add session support
        \\  -t, --template <engine>  specify template engine (default: "jade")
        \\  -h, --help               display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "custom_version frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(custom_version.main, &.{"custom_version"}, 0);
}
