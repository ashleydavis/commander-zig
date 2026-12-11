//
// Reporting the program's own errors the way commander reports parse errors: the message on the
// error output, then an exit with code 1 or a code the program chooses. It shows `report_error`,
// the Zig form of `.error()` from the "Display error" section of the commander.js README. The
// first command line below exits with code 1, the second with code 2 and the third with code 0.
//
//   $ display_error abc
//   Password must be longer than four characters
//
//   $ display_error secret --simulate-failure
//   Custom processing has failed
//
//   $ display_error secret
//   Password accepted
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the argument and option, then parses the command line and runs the action. Exits with
// the code commander chose when the parse stops for help or an error, including the errors the
// action reports.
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
        .argument(gpa, "<password>", "password to check", .{})
        .option(
            gpa,
            "--simulate-failure",
            "report a failure with exit code 2 after checking the password",
            .{},
        )
        .action(.{
            .action_fn = check_password_action,
        });

    _ = try program.parse(gpa, argv, .{});
}

//
// Checks the password: reports an error with exit code 1 when it is too short, and an error with
// exit code 2 when `--simulate-failure` is given. Otherwise prints that it was accepted.
//
pub fn check_password_action(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
) anyerror!void {
    assert(command.processed_args.items.len == 1);
    _ = context;

    const password = command.processed_args.items[0].?.string;
    if (password.len <= 4) {
        return command.report_error(gpa, "Password must be longer than four characters", .{
            .exit_code = 1,
            .code = .@"error",
        });
    }
    if (command.get_option_value("simulateFailure") != null) {
        return command.report_error(gpa, "Custom processing has failed", .{
            .exit_code = 2,
            .custom_code = "my.custom.error",
        });
    }
    const writer = command.output.out.?;
    try writer.writeAll("Password accepted\n");
    try writer.flush();
}

test {
    _ = @import("display_error.test.zig");
}
