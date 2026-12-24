//
// Colours and styles in help, added by replacing the `style_*` functions of help. Colour is used
// when the environment turns it on (such as `FORCE_COLOR=1`), or when the output is a terminal and
// the environment does not turn it off (such as `NO_COLOR=1`). It is the Zig port of the
// commander.js example color-help.mjs.
//
// Without colour, as when the output is not a terminal:
//
//   $ color_help --help
//   Usage: color_help [options] [command]
//
//   program description program description program description program description
//   program description program description program description program description
//   program description program description
//
//   Options:
//     -s                          short description
//     --long <number>             long description long description long description
//                                 long description long description long description
//                                 long description long description long description
//                                 long description
//     -h, --help                  display help for command
//
//   Commands:
//     esses                       sssss sssss sssss sssss sssss sssss sssss sssss
//                                 sssss sssss sssss sssss sssss sssss sssss sssss
//                                 sssss sssss sssss sssss sssss sssss sssss sssss
//                                 sssss sssss sssss sssss sssss sssss sssss sssss
//                                 sssss
//     print [options] <files...>  print files
//     help [command]              display help for command
//
//   This is additional help text.
//
// With colour the same text has escape codes around each part, shown here with `^[` for the
// escape character. The usage line is wrapped below; the program prints it on one line.
//
//   $ FORCE_COLOR=1 color_help help print
//   ^[[1mUsage:^[[22m ^[[36mcolor_help^[[39m ^[[36mprint^[[39m ^[[32m[options]^[[39m
//   ^[[33m<files...>^[[39m
//
//   ^[[35mprint files^[[39m
//
//   ^[[1mArguments:^[[22m
//     ^[[33mfiles^[[39m           ^[[3mfiles to queue for printing^[[23m
//
//   ^[[1mOptions:^[[22m
//     ^[[32m--double-sided^[[39m  ^[[3mprint on both sides^[[23m
//     ^[[32m-h, --help^[[39m      ^[[3mdisplay help for command^[[23m
//

const std = @import("std");
const commander = @import("commander");
const output_color = @import("output_color.zig");

const assert = std.debug.assert;

//
// Declares the program with long descriptions to show wrapping and sets the style functions, then
// parses the command line. Exits with the code commander chose when the parse stops for help or
// an error.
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
    // With what `read_terminal_output` finds and the colour the environment gives, help shows
    // colour as commander.js decides it for the real outputs.
    //
    program.output = .{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
        .color = output_color.output_color(init.environ_map),
    };
    try commander.read_terminal_output(init.io, &program.output);

    //
    // The style functions add escape codes only when stdout shows colour, as the JavaScript
    // `styleText` in the commander.js example checks stdout. Codes removed after the layout would
    // leave the spaces they held, such as the space at the end of a wrapped description.
    //
    var stdout_has_colors = switch (program.output.color) {
        .never => false,
        .always => true,
        .when_terminal => program.output.out_is_terminal,
    };
    _ = program.configure_help(.{
        .context = &stdout_has_colors,
        .style_title = style_bold,
        .style_command_text = style_cyan,
        .style_command_description = style_magenta,
        .style_description_text = style_italic,
        .style_option_text = style_green,
        .style_argument_text = style_yellow,
        .style_subcommand_text = style_blue,
    });

    _ = program.description("program description " ** 10);
    _ = program
        .option(gpa, "-s", "short description", .{})
        .option(gpa, "--long <number>", "long description " ** 10, .{});

    var after_text: []const u8 = "\nThis is additional help text.";
    if (stdout_has_colors) {
        after_text = "\x1b[3m\nThis is additional help text.\x1b[23m";
    }
    _ = program.add_help_text(gpa, .after, .{
        .text = after_text,
    });

    _ = program.command(gpa, "esses", .{}).description("sssss " ** 33);

    _ = program.command(gpa, "print", .{})
        .description("print files")
        .argument(gpa, "<files...>", "files to queue for printing", .{})
        .option(gpa, "--double-sided", "print on both sides", .{});

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns `text` between the escape code that turns on a style, `start_code`, and the one that
// turns it off, `end_code`, when stdout shows colour, as `help.context` records, otherwise `text`
// alone. The codes are those Node's `styleText` writes. Returns the text owned by the caller.
//
pub fn style_text(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    start_code: u8,
    end_code: u8,
    text: []const u8,
) anyerror![]u8 {
    assert(start_code > 0);
    assert(end_code > start_code);
    const stdout_has_colors: *const bool = @ptrCast(help.context.?);
    if (!stdout_has_colors.*) {
        return gpa.dupe(u8, text);
    }
    return std.fmt.allocPrint(gpa, "\x1b[{d}m{s}\x1b[{d}m", .{ start_code, text, end_code });
}

//
// Styles a heading in bold.
//
pub fn style_bold(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 1, 22, text);
}

//
// Styles the command names of usage in cyan.
//
pub fn style_cyan(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 36, 39, text);
}

//
// Styles the command's description in magenta.
//
pub fn style_magenta(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 35, 39, text);
}

//
// Styles descriptions in italic.
//
pub fn style_italic(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 3, 23, text);
}

//
// Styles option text in green.
//
pub fn style_green(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 32, 39, text);
}

//
// Styles argument text in yellow.
//
pub fn style_yellow(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 33, 39, text);
}

//
// Styles subcommand text in blue.
//
pub fn style_blue(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_text(gpa, help, 34, 39, text);
}

test {
    _ = @import("color_help.test.zig");
}
