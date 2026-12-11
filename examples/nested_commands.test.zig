//
// Tests for nested_commands.zig: each command line in its header comment, run through the example's
// `main` in a forked child, writes what the header shows and ends with the exit code commander.js
// ends with.
//

const std = @import("std");
const forked_main = @import("forked_main");
const nested_commands = @import("nested_commands.zig");

const testing = std.testing;

test "nested_commands brew tea" {
    try forked_main.expect_main_run(nested_commands.main, &.{
        .args = &.{ "nested_commands", "brew", "tea" },
        .stdout =
        \\brew tea
        \\
        ,
    });
}

test "nested_commands heat jug" {
    try forked_main.expect_main_run(nested_commands.main, &.{
        .args = &.{ "nested_commands", "heat", "jug" },
        .stdout =
        \\heat jug
        \\
        ,
    });
}

test "nested_commands brew" {
    try forked_main.expect_main_run(nested_commands.main, &.{
        .args = &.{ "nested_commands", "brew" },
        .exit_code = 1,
        .stderr =
        \\Usage: nested_commands brew [options] [command]
        \\
        \\Options:
        \\  -h, --help      display help for command
        \\
        \\Commands:
        \\  tea
        \\  coffee
        \\  help [command]  display help for command
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "nested_commands frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(nested_commands.main, &.{"nested_commands"}, 0);
}

//
// Goal: `main` frees what it allocated and returns the error when any allocation fails,
// including one in `add_command`, which destroys the `heat` command it cannot add.
// Method: run `nested_commands heat jug` with each allocation failing in turn.
//
test "nested_commands frees its memory when any allocation fails" {
    try forked_main.expect_main_allocation_failures(nested_commands.main, &.{
        .args = &.{ "nested_commands", "heat", "jug" },
        .stdout = "heat jug\n",
    });
}

//
// Makes the `heat` command with `create_heat_command` and destroys it, for the allocation
// failure test.
//
fn create_and_destroy_heat(gpa: std.mem.Allocator) !void {
    var output: std.Io.Writer.Discarding = .init(&.{});
    const heat_command = try nested_commands.create_heat_command(gpa, .{
        .out = &output.writer,
        .err = &output.writer,
    });
    heat_command.destroy(gpa);
}

//
// Goal: `create_heat_command` frees the command when an allocation fails.
// Method: fail each allocation in turn.
//
test "create_heat_command frees its memory when an allocation fails" {
    try testing.checkAllAllocationFailures(testing.allocator, create_and_destroy_heat, .{});
}
