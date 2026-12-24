//
// Replacing the colour and wrapping support of help with code of the program's own, as an example
// of replacing layout and style in depth. It is the Zig port of the commander.js example
// color-help-replacement.mjs, which uses the packages chalk, wrap-ansi and strip-ansi. Zig has no
// such packages, so this program stands in for them with small functions of its own:
//
//   chalk          `Chalk`: whether one output shows colour, and the escape codes chalk writes.
//                  `supports_color` decides as chalk's supports-color does for these cases:
//                  `FORCE_COLOR`, then the `--color` and `--no-color` flags, then whether the
//                  output is a terminal with colour, which the library's `terminal.file_has_colors`
//                  answers as Node does.
//   wrap-ansi      `wrap_hard`: wraps at spaces, breaks words wider than the width, drops spaces
//                  at line ends, and closes the open style at each line end and opens it again on
//                  the next line, as wrap-ansi with `hard: true` does for single styles.
//   strip-ansi     `strip_ansi` and `ansi_sequence_length`: remove escape sequences.
//
// As in the commander.js example, help replaces `prepare_context` (to pick the standard output's
// or the error output's colour), `display_width`, `box_wrap` and the `style_*` functions, and the
// output replaces `get_out_has_colors`, `get_err_has_colors` and `strip_color`.
//
// Without colour, as when the output is not a terminal:
//
//   $ color_help_replacement --help
//   Usage: color_help_replacement [options] [command]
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
//     --color                     force color output
//     --no-color                  disable color output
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
// With colour each part has escape codes around it, shown here with `^[` for the escape
// character, and each wrapped line has its own:
//
//   $ color_help_replacement --color help print
//   ^[[1mUsage:^[[22m ^[[36mcolor_help_replacement^[[39m ^[[36mprint^[[39m ^[[32m[options]^[[39m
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
// The usage line is wrapped above; the program prints it on one line.
//

const std = @import("std");
const commander = @import("commander");

const assert = std.debug.assert;

//
// The escape character that starts every escape sequence.
//
const escape: u8 = 0x1b;

//
// What chalk keeps for one output: whether it shows colour. `error_chalk` is set on the standard
// output's `Chalk` and points to the error output's, so `prepare_context` can switch to it.
//
pub const Chalk = struct {
    //
    // The output shows colour, so styles write escape codes.
    //
    has_colors: bool,

    //
    // The error output's `Chalk`, or null on that one itself.
    //
    error_chalk: ?*Chalk = null,
};

//
// Works out colour for both outputs, configures help and the output to use this program's
// functions, declares the options and subcommands, then parses the command line. Exits with the
// code commander chose when the parse stops for help or an error.
//
pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const argv = try init.minimal.args.toSlice(init.arena.allocator());

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    var stderr_buffer: [4096]u8 = undefined;
    var stderr_writer = std.Io.File.stderr().writer(init.io, &stderr_buffer);

    var chalk_stderr: Chalk = .{
        .has_colors = try supports_color(init.io, std.Io.File.stderr(), init.environ_map, argv),
    };
    var chalk_stdout: Chalk = .{
        .has_colors = try supports_color(init.io, std.Io.File.stdout(), init.environ_map, argv),
        .error_chalk = &chalk_stderr,
    };

    var program: commander.Command = .{};
    defer program.deinit(gpa);

    //
    // The colour of each output comes from chalk, and colour codes are removed with strip-ansi,
    // so removing codes and measuring text agree. `read_terminal_output` gives the default width
    // functions the terminal's width.
    //
    _ = program.configure_output(.{
        .out = &stdout_writer.interface,
        .err = &stderr_writer.interface,
        .environ_map = init.environ_map,
        .get_out_has_colors = .{
            .context = &chalk_stdout,
            .get_fn = chalk_has_colors,
        },
        .get_err_has_colors = .{
            .context = &chalk_stderr,
            .get_fn = chalk_has_colors,
        },
        .strip_color = .{
            .strip_fn = strip_ansi,
        },
    });
    try commander.read_terminal_output(init.io, &program.output);

    //
    // Subcommands copy the help configuration when they are made, so this goes first.
    //
    const help = &program.help_configuration;
    help.context = &chalk_stdout;
    help.prepare_context = prepare_chalk_context;
    help.display_width = display_width_without_ansi;
    help.box_wrap = box_wrap_hard;
    help.style_title = style_bold;
    help.style_command_text = style_cyan;
    help.style_command_description = style_magenta;
    help.style_description_text = style_italic;
    help.style_option_text = style_green;
    help.style_argument_text = style_yellow;
    help.style_subcommand_text = style_blue;

    _ = program.description("program description " ** 10);
    _ = program
        .option(gpa, "-s", "short description", .{})
        .option(gpa, "--long <number>", "long description " ** 10, .{})
        .option(gpa, "--color", "force color output", .{})
        .option(gpa, "--no-color", "disable color output", .{});

    _ = program.add_help_text(gpa, .after, .{
        .generator = .{
            .context = &chalk_stdout,
            .text_fn = additional_help_text,
        },
    });

    _ = program.command(gpa, "esses", .{}).description("sssss " ** 33);

    _ = program.command(gpa, "print", .{})
        .description("print files")
        .argument(gpa, "<files...>", "files to queue for printing", .{})
        .option(gpa, "--double-sided", "print on both sides", .{});

    _ = try program.parse(gpa, init.io, argv, .{});
}

//
// Returns whether chalk would colour what goes to `file`: `FORCE_COLOR` decides when it is set,
// then the `--no-color` and `--color` flags in `argv` before `--`, then whether `file` is a
// terminal with colour.
//
pub fn supports_color(
    io: std.Io,
    file: std.Io.File,
    environ_map: *const std.process.Environ.Map,
    argv: []const []const u8,
) !bool {
    if (environ_map.get("FORCE_COLOR")) |force_color| {
        if (std.mem.eql(u8, force_color, "false")) {
            return false;
        }
        if (std.mem.eql(u8, force_color, "0")) {
            return false;
        }
        if (force_color.len == 0) {
            return true;
        }
        if (std.mem.eql(u8, force_color, "true")) {
            return true;
        }
        if (std.ascii.isDigit(force_color[0])) {
            return true;
        }
    }
    for (argv[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--")) {
            break;
        }
        if (std.mem.eql(u8, arg, "--no-color")) {
            return false;
        }
        if (std.mem.eql(u8, arg, "--color")) {
            return true;
        }
    }
    return commander.terminal.file_has_colors(io, file, environ_map);
}

//
// Returns whether the output whose `Chalk` is `context` shows colour, for `get_out_has_colors`
// and `get_err_has_colors`.
//
pub fn chalk_has_colors(
    context: ?*anyopaque,
    output: *const commander.OutputConfiguration,
) anyerror!bool {
    assert(output.out != null);
    const chalk: *const Chalk = @ptrCast(@alignCast(context.?));
    return chalk.has_colors;
}

//
// Sets the help width as the default does, then styles with the error output's chalk when help
// goes to the error output, as the commander.js example's `prepareContext` does.
//
pub fn prepare_chalk_context(
    help: *commander.Help,
    options: commander.PrepareContextOptions,
) void {
    commander.help.prepare_context(help, options);
    if (options.is_error) {
        const chalk: *Chalk = @ptrCast(@alignCast(help.context.?));
        help.context = chalk.error_chalk.?;
    }
}

//
// Returns the text after the help, in italic when the output help goes to shows colour, as the
// commander.js example's `addHelpText` function does with chalk. chalk closes and opens the style
// again around the line break.
//
pub fn additional_help_text(
    context: ?*anyopaque,
    help_context: commander.HelpTextContext,
) []const u8 {
    var chalk: *const Chalk = @ptrCast(@alignCast(context.?));
    if (help_context.is_error) {
        chalk = chalk.error_chalk.?;
    }
    if (chalk.has_colors) {
        return "\x1b[3m\x1b[23m\n\x1b[3mThis is additional help text.\x1b[23m";
    }
    return "\nThis is additional help text.";
}

//
// Returns how many bytes of escape sequence start at the beginning of `text`, or zero when it
// does not start with one: `ESC [`, parameters, and a final byte from `@` to `~`. These are the
// sequences chalk writes and strip-ansi removes.
//
pub fn ansi_sequence_length(text: []const u8) usize {
    if (text.len < 2) {
        return 0;
    }
    if (text[0] != escape) {
        return 0;
    }
    if (text[1] != '[') {
        return 0;
    }
    var index: usize = 2;
    while (index < text.len) {
        if (text[index] >= '@') {
            if (text[index] <= '~') {
                return index + 1;
            }
        }
        index += 1;
    }
    return 0;
}

//
// Returns `text` without escape sequences, as strip-ansi does, owned by the caller. It replaces
// `strip_color`, so removing codes agrees with `display_width_without_ansi`.
//
pub fn strip_ansi(gpa: std.mem.Allocator, context: ?*anyopaque, text: []const u8) anyerror![]u8 {
    assert(context == null);
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    var index: usize = 0;
    while (index < text.len) {
        const sequence_length = ansi_sequence_length(text[index..]);
        if (sequence_length > 0) {
            index += sequence_length;
            continue;
        }
        try result.append(gpa, text[index]);
        index += 1;
    }
    return result.toOwnedSlice(gpa);
}

//
// Returns the length of `text` without escape sequences, as `stripAnsi(str).length` does.
//
pub fn display_width_without_ansi(help: *const commander.Help, text: []const u8) usize {
    assert(help.context != null);
    var width: usize = 0;
    var index: usize = 0;
    while (index < text.len) {
        const sequence_length = ansi_sequence_length(text[index..]);
        if (sequence_length > 0) {
            index += sequence_length;
            continue;
        }
        width += 1;
        index += 1;
    }
    return width;
}

//
// Wraps `text` to `width` with `wrap_hard`, as the commander.js example's `boxWrap` calls
// `wrapAnsi(str, width, { hard: true })`. Returns the text owned by the caller.
//
pub fn box_wrap_hard(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
    width: usize,
) anyerror![]u8 {
    return wrap_hard(gpa, help, text, width);
}

//
// Wraps each line of `text` at spaces to `width` visible columns, as wrap-ansi with `hard: true`
// does: words wider than `width` are broken, spaces at line ends are dropped, words with no
// visible text (escape codes alone) join the word before them, and a style open at a line end is
// closed there and opened again on the next line. Returns the text owned by the caller.
//
pub fn wrap_hard(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
    width: usize,
) anyerror![]u8 {
    assert(width > 0);
    var wrapped: std.ArrayList(u8) = .empty;
    defer wrapped.deinit(gpa);

    var lines = std.mem.splitScalar(u8, text, '\n');
    var is_first_line = true;
    while (lines.next()) |line| {
        if (!is_first_line) {
            try wrapped.append(gpa, '\n');
        }
        is_first_line = false;
        var row_width: usize = 0;
        var words = std.mem.splitScalar(u8, line, ' ');
        while (words.next()) |word| {
            const word_width = help.display_width(help, word);
            if (word_width == 0) {
                try wrapped.appendSlice(gpa, word);
                continue;
            }
            if (row_width > 0) {
                if (row_width + 1 + word_width <= width) {
                    try wrapped.append(gpa, ' ');
                    row_width += 1;
                } else {
                    try wrapped.append(gpa, '\n');
                    row_width = 0;
                }
            }
            row_width = try append_word_hard(gpa, help, &wrapped, word, row_width, width);
        }
    }
    return reopen_styles(gpa, wrapped.items);
}

//
// Appends `word` to the row of `wrapped` that is `row_width` wide, breaking it onto new rows
// every `width` visible columns, and returns the width of the last row.
//
pub fn append_word_hard(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    wrapped: *std.ArrayList(u8),
    word: []const u8,
    row_width: usize,
    width: usize,
) !usize {
    if (row_width + help.display_width(help, word) <= width) {
        try wrapped.appendSlice(gpa, word);
        return row_width + help.display_width(help, word);
    }
    var current_width = row_width;
    var index: usize = 0;
    while (index < word.len) {
        const sequence_length = ansi_sequence_length(word[index..]);
        if (sequence_length > 0) {
            try wrapped.appendSlice(gpa, word[index .. index + sequence_length]);
            index += sequence_length;
            continue;
        }
        if (current_width == width) {
            try wrapped.append(gpa, '\n');
            current_width = 0;
        }
        try wrapped.append(gpa, word[index]);
        current_width += 1;
        index += 1;
    }
    return current_width;
}

//
// Returns `text` with the style open at each line break closed before it and opened again after
// it, as wrap-ansi does, so each line carries its own codes. Returns the text owned by the
// caller.
//
pub fn reopen_styles(gpa: std.mem.Allocator, text: []const u8) anyerror![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    var open_code: ?u8 = null;
    var index: usize = 0;
    while (index < text.len) {
        const sequence_length = ansi_sequence_length(text[index..]);
        if (sequence_length > 0) {
            const sequence = text[index .. index + sequence_length];
            open_code = null;
            if (std.fmt.parseInt(u8, sequence[2 .. sequence.len - 1], 10)) |code| {
                if (close_code(code) != null) {
                    open_code = code;
                }
            } else |_| {
                open_code = null;
            }
            try result.appendSlice(gpa, sequence);
            index += sequence_length;
            continue;
        }
        if (text[index] == '\n') {
            if (open_code) |code| {
                try result.print(gpa, "\x1b[{d}m\n\x1b[{d}m", .{ close_code(code).?, code });
                index += 1;
                continue;
            }
        }
        try result.append(gpa, text[index]);
        index += 1;
    }
    return result.toOwnedSlice(gpa);
}

//
// Returns the code that closes the style `code` opens, or null when `code` opens no style, such
// as a code that closes one.
//
pub fn close_code(code: u8) ?u8 {
    if (code == 1) {
        return 22;
    }
    if (code == 3) {
        return 23;
    }
    if (code >= 30) {
        if (code <= 37) {
            return 39;
        }
    }
    return null;
}

//
// Returns `text` between the escape code that turns on a style, `start_code`, and the one that
// turns it off, `end_code`, when the output whose `Chalk` is `help.context` shows colour,
// otherwise `text` alone, as a chalk style function does. Returns the text owned by the caller.
//
pub fn style_with_chalk(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    start_code: u8,
    end_code: u8,
    text: []const u8,
) anyerror![]u8 {
    assert(close_code(start_code) == end_code);
    const chalk: *const Chalk = @ptrCast(@alignCast(help.context.?));
    if (!chalk.has_colors) {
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
    return style_with_chalk(gpa, help, 1, 22, text);
}

//
// Styles the command names of usage in cyan.
//
pub fn style_cyan(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 36, 39, text);
}

//
// Styles the command's description in magenta.
//
pub fn style_magenta(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 35, 39, text);
}

//
// Styles descriptions in italic.
//
pub fn style_italic(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 3, 23, text);
}

//
// Styles option text in green.
//
pub fn style_green(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 32, 39, text);
}

//
// Styles argument text in yellow.
//
pub fn style_yellow(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 33, 39, text);
}

//
// Styles subcommand text in blue.
//
pub fn style_blue(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    text: []const u8,
) anyerror![]u8 {
    return style_with_chalk(gpa, help, 34, 39, text);
}

test {
    _ = @import("color_help_replacement.test.zig");
}
