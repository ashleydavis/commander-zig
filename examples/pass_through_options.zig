//
// Passing options through to another program: options after the first command-argument are kept
// as arguments instead of being parsed. It is the Zig port of the commander.js example
// pass-through-options.js.
//
//   $ pass_through_options git status
//   Running: git status
//
//   $ pass_through_options git --version
//   Running: git --version
//
//   $ pass_through_options --dry-run git checkout -b new-branch
//   Would run: git checkout -b new-branch
//
//   $ pass_through_options git push --dry-run
//   Running: git push --dry-run
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the arguments and the `--dry-run` option with pass-through on, parses the command line
// and runs the action. Exits with the code commander chose when the parse stops for help or an
// error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
    };
    _ = program
        .argument(gpa, "<utility>", "", .{})
        .argument(gpa, "[args...]", "", .{})
        .pass_through_options(gpa, true)
        .option(gpa, "-d, --dry-run", "", .{})
        .action(.{
            .action_fn = run_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Prints the utility and its arguments, saying it would run them when `--dry-run` is given. As in
// the commander.js example, a space follows the utility even when it has no arguments.
//
pub fn run_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    _ = gpa;
    assert(context == null);
    assert(command.processed_args.items.len == 2);

    var action_text: []const u8 = "Running";
    if (command.get_option_value("dryRun") != null) {
        action_text = "Would run";
    }
    const utility = command.processed_args.items[0].?.string;
    const utility_args = command.processed_args.items[1].?.list;
    const writer = command.output.out.?;
    try writer.print("{s}: {s} ", .{ action_text, utility });
    for (utility_args, 0..) |utility_arg, index| {
        if (index > 0) {
            try writer.writeByte(' ');
        }
        try writer.writeAll(utility_arg.string);
    }
    try writer.writeByte('\n');
    try writer.flush();
}

test {
    _ = @import("pass_through_options.test.zig");
}
