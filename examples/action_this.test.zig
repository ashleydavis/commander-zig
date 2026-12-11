//
// Tests for action_this.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const forked_main = @import("forked_main");
const action_this = @import("action_this.zig");

test "action_this serve --port 8080 index.js" {
    try forked_main.expect_main_run(action_this.main, &.{
        .args = &.{ "action_this", "serve", "--port", "8080", "index.js" },
        .stderr =
        \\Run script index.js on port 8080
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "action_this frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(action_this.main, &.{"action_this"}, 0);
}
