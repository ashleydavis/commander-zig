//
// Help laid out like a manual page: each term on its own line, with its description on the lines
// below. It is the Zig port of the commander.js example man-style-help.mjs, and replaces
// `format_item` as that example passes `formatItem` to `configureHelp`.
//
//   $ man_style_help --help
//   Usage: man_style_help [options] [command]
//
//   Options:
//     -s
//         short flag
//
//     -f, --flag
//         short and long flag
//
//     --long <number>
//         l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l
//         l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l l
//         l l l l l l l l l l l l l l l l l l l l l l l l l l
//
//     -h, --help
//         display help for command
//
//
//   Commands:
//     sub1
//         sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss
//         sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss sssss
//         sssss sssss sssss sssss sssss sssss sssss sssss sssss
//
//     sub2
//         subcommand 2 description
//
//     help [command]
//         display help for command
//
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Declares the options and subcommands with the manual page layout, then parses the command line.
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
    _ = program.configure_help(.{
        .format_item = format_manual_item,
    });

    _ = program
        .option(gpa, "-s", "short flag", .{})
        .option(gpa, "-f, --flag", "short and long flag", .{})
        .option(gpa, "--long <number>", "l " ** 100, .{});

    //
    // The commander.js example declares these two as stand-alone executable subcommands in one
    // chain, which works there because declaring one returns the program. The Zig port does not
    // support them, so they are declared as subcommands, one statement each, and their help is
    // the same.
    //
    _ = program.command(gpa, "sub1", .{}).description("sssss " ** 33);
    _ = program.command(gpa, "sub2", .{}).description("subcommand 2 description");

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Lays out one entry as a manual page does: the term indented by 2 on its own line, then the
// description wrapped to six columns less than the help width and indented by 6, then a blank
// line. Returns the entry owned by the caller.
//
pub fn format_manual_item(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    item: commander.FormatItemOptions,
) anyerror![]u8 {
    const term_indent = "  ";
    const description_indent = "      ";
    var help_width: usize = help.help_width orelse 0;
    if (help_width == 0) {
        help_width = 80;
    }
    assert(help_width > description_indent.len);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    try result.appendSlice(gpa, term_indent);
    try result.appendSlice(gpa, item.term);
    try result.append(gpa, '\n');
    if (item.description.len > 0) {
        const wrapped = try help.box_wrap(
            gpa,
            help,
            item.description,
            help_width - description_indent.len,
        );
        defer gpa.free(wrapped);

        try result.appendSlice(gpa, description_indent);
        for (wrapped) |character| {
            try result.append(gpa, character);
            if (character == '\n') {
                try result.appendSlice(gpa, description_indent);
            }
        }
        try result.append(gpa, '\n');
    }
    return result.toOwnedSlice(gpa);
}

test {
    _ = @import("man_style_help.test.zig");
}
