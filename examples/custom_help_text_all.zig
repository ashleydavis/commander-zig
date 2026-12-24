//
// Extra help text at every position: before and after the help of every command, and before and
// after the help of one subcommand. The text after all help depends on whether help is shown for
// an error. It is the Zig port of the commander.js example custom-help-text.js; the example
// custom_help_text.zig is the port of custom-help.
//
//   $ custom_help_text_all --help
//   A W E S O M E
//
//   Usage: awesome [options] [command]
//
//   Options:
//     -h, --help      display help for command
//
//   Commands:
//     extra
//     help [command]  display help for command
//
//   See web site for further help
//
//   $ custom_help_text_all extra --help
//   A W E S O M E
//
//   Note: the extra command does not do anything
//   Usage: awesome extra [options]
//
//   Options:
//     -h, --help  display help for command
//
//   Examples:
//     awesome extra --help
//     awesome help extra
//
//   See web site for further help
//
//   $ custom_help_text_all
//   A W E S O M E
//
//   Usage: awesome [options] [command]
//
//   Options:
//     -h, --help      display help for command
//
//   Commands:
//     extra
//     help [command]  display help for command
//
//   Help being displayed for an error
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// Declares the program name, the extra help text and the `extra` subcommand, then parses the
// command line. Exits with the code commander chose when the parse stops for help or an error.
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
    _ = program.name("awesome");

    _ = program
        .add_help_text(gpa, .before_all, .{
            .text = "A W E S O M E\n",
        })
        .add_help_text(gpa, .after_all, .{
            .generator = .{
                .text_fn = after_all_text,
            },
        });

    _ = program.command(gpa, "extra", .{})
        .add_help_text(gpa, .before, .{
            .text = "Note: the extra command does not do anything",
        })
        .add_help_text(gpa, .after, .{
            .text = "\nExamples:\n  awesome extra --help\n  awesome help extra",
        });

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns the text written after all help: a note that help is shown for an error when it goes
// to the error output, and a pointer to the web site otherwise.
//
pub fn after_all_text(
    context: ?*anyopaque,
    help_context: commander.HelpTextContext,
) []const u8 {
    assert(context == null);
    if (help_context.is_error) {
        return "\nHelp being displayed for an error";
    }
    return "\nSee web site for further help";
}

test {
    _ = @import("custom_help_text_all.test.zig");
}
