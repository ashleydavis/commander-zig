//
// Tests for custom_command_class.zig: each command line in its header comment, run through the
// example's `main` in a forked child, writes what the header shows and ends with the exit code
// commander.js ends with.
//

const std = @import("std");
const commander = @import("commander");
const forked_main = @import("forked_main");
const custom_command_class = @import("custom_command_class.zig");

const testing = std.testing;

test "custom_command_class --help" {
    try forked_main.expect_main_run(custom_command_class.main, &.{
        .args = &.{ "custom_command_class", "--help" },
        .stdout =
        \\Usage: program [options] [command]
        \\
        \\Options:
        \\  -v, --verbose
        \\  -h, --help                   display help for command
        \\
        \\Commands:
        \\  serve [options] [params...]
        \\  build [options] <target>
        \\
        ,
    });
}

test "custom_command_class serve --help" {
    try forked_main.expect_main_run(custom_command_class.main, &.{
        .args = &.{ "custom_command_class", "serve", "--help" },
        .stdout =
        \\Usage: program serve [options] [params...]
        \\
        \\Options:
        \\  -t, --trace          display extra information when run command
        \\  -p, --port <number>  port number
        \\  -h, --help           display help for command
        \\
        ,
    });
}

test "custom_command_class serve -t -p 80 a b c" {
    try forked_main.expect_main_run(custom_command_class.main, &.{
        .args = &.{ "custom_command_class", "serve", "-t", "-p", "80", "a", "b", "c" },
        .stdout =
        \\Called 'serve'
        \\args: a,b,c
        \\opts: { trace: true, port: '80' }
        \\
        ,
    });
}

test "custom_command_class build --trace foo" {
    try forked_main.expect_main_run(custom_command_class.main, &.{
        .args = &.{ "custom_command_class", "build", "--trace", "foo" },
        .stdout =
        \\Called 'build'
        \\args: foo
        \\opts: { trace: true }
        \\
        ,
    });
}

//
// Goal: `main` frees what it allocated and returns the error when an allocation fails.
// Method: fail the first allocation through `init.gpa`.
//
test "custom_command_class frees its memory when an allocation fails" {
    try forked_main.expect_main_allocation_failure(
        custom_command_class.main,
        &.{"custom_command_class"},
        0,
    );
}

//
// Goal: `write_js_value` writes numbers and lists as `console.log` does with `%o`, which the
// options of this program never hold.
// Method: write an integer, a float and a list of two.
//
test "write_js_value writes numbers and lists" {
    var output: std.Io.Writer.Allocating = .init(testing.allocator);
    defer output.deinit();

    const items = [_]commander.Value{
        .{
            .string = "a",
        },
        .{
            .integer = 2,
        },
    };
    try custom_command_class.write_js_value(&output.writer, .{
        .integer = 42,
    });
    try output.writer.writeByte(' ');
    try custom_command_class.write_js_value(&output.writer, .{
        .float = 2.5,
    });
    try output.writer.writeByte(' ');
    try custom_command_class.write_js_value(&output.writer, .{
        .list = &items,
    });
    try testing.expectEqualStrings("42 2.5 [ 'a', 2, [length]: 2 ]", output.written());
}

//
// Makes a subcommand with `create_command_with_trace` and destroys it, for the allocation
// failure test.
//
fn create_and_destroy_traced(gpa: std.mem.Allocator, program: *commander.Command) !void {
    const created = try custom_command_class.create_command_with_trace(gpa, null, program, "serve");
    created.destroy(gpa);
}

//
// Goal: `create_command_with_trace` frees the subcommand when an allocation fails.
// Method: fail each allocation in turn.
//
test "create_command_with_trace frees its memory when an allocation fails" {
    var program: commander.Command = .{};
    defer program.deinit(testing.allocator);

    try testing.checkAllAllocationFailures(testing.allocator, create_and_destroy_traced, .{
        &program,
    });
}
