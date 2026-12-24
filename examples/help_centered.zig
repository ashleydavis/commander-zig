//
// Help with the terms right-aligned, so they line up against the descriptions. It is the Zig port
// of the commander.js example help-centered.mjs, which subclasses `Help` to replace `formatItem`
// and subclasses `Command` so `createHelp` returns that `Help`. Here the program's `help_factory`
// returns its help configuration with `format_item` replaced, and its `command_factory` gives each
// subcommand both factories, as the subclass's `createCommand` returns another instance of the
// subclass.
//
//   $ help_centered --help
//   Usage: help_centered [options] [command]
//
//   Options:
//                  -s  short flag
//          -f, --flag  short and long flag
//     --long <number>  long flag
//          -h, --help  display help for command
//
//   Commands:
//           compile|c  compile something
//                 run  run something
//               print  print something
//      help [command]  display help for command
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Declares the options and subcommands with the right-aligned help, then parses the command line.
// Exits with the code commander chose when the parse stops for help or an error.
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

    //
    // With what `read_terminal_output` finds and the colour the environment gives, the help width
    // and colour are those of the real outputs, as commander.js does.
    //
    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
        .color = output_color.output_color(init.environ_map),
    };
    try commander.read_terminal_output(init.io, &program.output);
    program.help_factory = .{
        .create_fn = create_right_aligned_help,
    };
    program.command_factory = .{
        .create_fn = create_right_aligned_command,
    };

    _ = program
        .option(gpa, "-s", "short flag", .{})
        .option(gpa, "-f, --flag", "short and long flag", .{})
        .option(gpa, "--long <number>", "long flag", .{});

    _ = program.command(gpa, "compile", .{}).alias(gpa, "c").description("compile something");

    //
    // The commander.js example declares these two as stand-alone executable subcommands in one
    // chain, which works there because declaring one returns the program. The Zig port does not
    // support them, so they are declared as subcommands, one statement each, and their help is
    // the same.
    //
    _ = program.command(gpa, "run", .{}).description("run something");
    _ = program.command(gpa, "print", .{}).description("print something");

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns the command's help configuration with `format_item` replaced by
// `format_right_aligned_item`, as the commander.js example's `createHelp` returns a `MyHelp`.
//
pub fn create_right_aligned_help(
    context: ?*anyopaque,
    command: *const commander.Command,
) commander.Help {
    assert(context == null);
    var help = commander.default_create_help(null, command);
    help.format_item = format_right_aligned_item;
    return help;
}

//
// Makes a subcommand with `Command.create` and gives it this program's factories, so its help is
// right-aligned too. Returns the subcommand owned by the caller.
//
pub fn create_right_aligned_command(
    gpa: std.mem.Allocator,
    context: ?*anyopaque,
    command: *commander.Command,
    name: []const u8,
) commander.DefinitionError!*commander.Command {
    assert(context == null);
    const created = try commander.Command.create(gpa, name);
    created.command_factory = command.command_factory;
    created.help_factory = command.help_factory;
    return created;
}

//
// Pads the term with spaces at its start to `term_width`, then lays out the entry with the default
// `format_item`, as the commander.js example's `formatItem` calls `super.formatItem`. Returns the
// entry owned by the caller.
//
pub fn format_right_aligned_item(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    item: commander.FormatItemOptions,
) anyerror![]u8 {
    var padded_term: std.ArrayList(u8) = .empty;
    defer padded_term.deinit(gpa);

    const term_display_width = help.display_width(help, item.term);
    if (term_display_width < item.term_width) {
        try padded_term.appendNTimes(gpa, ' ', item.term_width - term_display_width);
    }
    try padded_term.appendSlice(gpa, item.term);
    return commander.help.format_item(gpa, help, .{
        .term = padded_term.items,
        .term_width = item.term_width,
        .description = item.description,
    });
}

test {
    _ = @import("help_centered.test.zig");
}
