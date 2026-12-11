//
// Tests for pass_through_options.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const forked_main = @import("forked_main");
const pass_through_options = @import("pass_through_options.zig");

test "pass_through_options git status" {
    try forked_main.expect_main_run(pass_through_options.main, &.{
        .args = &.{ "pass_through_options", "git", "status" },
        .stdout =
        \\Running: git status
        \\
        ,
    });
}

test "pass_through_options git --version" {
    try forked_main.expect_main_run(pass_through_options.main, &.{
        .args = &.{ "pass_through_options", "git", "--version" },
        .stdout =
        \\Running: git --version
        \\
        ,
    });
}

test "pass_through_options --dry-run git checkout -b new-branch" {
    try forked_main.expect_main_run(pass_through_options.main, &.{
        .args = &.{ "pass_through_options", "--dry-run", "git", "checkout", "-b", "new-branch" },
        .stdout =
        \\Would run: git checkout -b new-branch
        \\
        ,
    });
}

test "pass_through_options git push --dry-run" {
    try forked_main.expect_main_run(pass_through_options.main, &.{
        .args = &.{ "pass_through_options", "git", "push", "--dry-run" },
        .stdout =
        \\Running: git push --dry-run
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "pass_through_options frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        pass_through_options.main,
        &.{"pass_through_options"},
        0,
    );
}
