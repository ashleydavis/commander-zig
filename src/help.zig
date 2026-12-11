//
// Builds the help text of a command: usage, description, arguments, options and subcommands,
// with descriptions lined up and wrapped to the terminal width. It is the Zig form of the
// commander.js `Help` class, and lays help out the same way.
//

const std = @import("std");
const argument_module = @import("argument.zig");
const command_module = @import("command.zig");
const option_module = @import("option.zig");
const terminal_text_module = @import("terminal_text.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const Argument = argument_module.Argument;
const Command = command_module.Command;
const Option = option_module.Option;
const assert = std.debug.assert;

//
// What `prepare_context` is told about the output help is going to. It is the commander.js
// `contextOptions` of `prepareContext`.
//
pub const PrepareContextOptions = struct {
    //
    // Help goes to the error output because of an error.
    //
    is_error: bool = false,

    //
    // The width of that output, or null when it has none, such as when it is not a terminal.
    //
    help_width: ?usize = null,

    //
    // That output shows colour.
    //
    output_has_colors: bool = false,
};

//
// One entry of a help list, for `group_items`: an option or a subcommand. commander.js groups
// either kind with one function; Zig function pointers cannot be generic, so the kinds are cases.
//
pub const HelpItem = union(enum) {
    //
    // An option of the command, or of an ancestor.
    //
    option: *const Option,

    //
    // A subcommand.
    //
    command: *Command,
};

//
// The entries of help grouped under their headings, in the order the headings first appear. It is
// the `Map` the commander.js `groupItems` returns. Free it with `free_help_groups`.
//
pub const HelpGroups = std.StringArrayHashMapUnmanaged(std.ArrayList(HelpItem));

//
// Frees the lists of `groups` and the map. The headings and the items are borrowed.
//
pub fn free_help_groups(gpa: Allocator, groups: *HelpGroups) void {
    for (groups.values()) |*items| {
        items.deinit(gpa);
    }
    groups.deinit(gpa);
    groups.* = .empty;
}

//
// What `format_item` lays out: a term, the width it is padded to, and its description.
//
pub const FormatItemOptions = struct {
    //
    // The styled term, such as `-p, --port <number>`.
    //
    term: []const u8,

    //
    // The width terms are padded to, so descriptions line up.
    //
    term_width: usize,

    //
    // The styled description. Empty for a term with no description.
    //
    description: []const u8,
};

//
// How help is laid out, and the functions that lay it out. It is the Zig form of the commander.js
// `Help` class and of the object `configureHelp()` takes: the data fields are the `Help`
// properties, and each function field is one `Help` method. A function field holds the
// commander.js default, the public function of the same name in this file, until a program
// replaces it, as `configureHelp({ formatHelp })` or a `Help` subclass replaces a method. Help
// calls every method through these fields, as commander.js calls them on `helper`, so a
// replacement changes every place the method is used. A replacement gets the `Help` it was called
// on in place of `this`, and can call the default it replaces. Subcommands copy the program's
// `Help` when they are created.
//
pub const Help = struct {
    //
    // Data a replacement function reads, such as the program's own settings, as a commander.js
    // `Help` subclass keeps its own properties. Null when none is needed.
    //
    context: ?*anyopaque = null,

    //
    // The width help wraps to. Null takes the output's width in `prepare_context`, or 80.
    //
    help_width: ?usize = null,

    //
    // Descriptions narrower than this are not wrapped, because wrapping them makes them harder to
    // read.
    //
    min_width_to_wrap: usize = 40,

    //
    // Subcommands are listed alphabetically instead of in the order they were added.
    //
    sort_subcommands: bool = false,

    //
    // Options are listed alphabetically instead of in the order they were added.
    //
    sort_options: bool = false,

    //
    // The options of parent commands are listed under "Global Options:".
    //
    show_global_options: bool = false,

    //
    // Takes in what help is told about its output before it is formatted. See `prepare_context`.
    //
    prepare_context: *const fn (
        help: *Help,
        options: PrepareContextOptions,
    ) void = prepare_context,

    //
    // Returns the subcommands help lists. See `visible_commands`.
    //
    visible_commands: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!std.ArrayList(*Command) = visible_commands,

    //
    // Orders two options when `sort_options` is set. See `compare_options`.
    //
    compare_options: *const fn (
        help: *const Help,
        left: *const Option,
        right: *const Option,
    ) std.math.Order = compare_options,

    //
    // Returns the options help lists. See `visible_options`.
    //
    visible_options: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!VisibleOptions = visible_options,

    //
    // Returns the options of ancestors help lists. See `visible_global_options`.
    //
    visible_global_options: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!std.ArrayList(*const Option) = visible_global_options,

    //
    // Returns the arguments help lists. See `visible_arguments`.
    //
    visible_arguments: *const fn (
        help: *const Help,
        command: *Command,
    ) []const *Argument = visible_arguments,

    //
    // Returns how a subcommand is listed. See `subcommand_term`.
    //
    subcommand_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror![]u8 = subcommand_term,

    //
    // Returns how an option is listed. See `option_term`.
    //
    option_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        option: *const Option,
    ) anyerror![]u8 = option_term,

    //
    // Returns how an argument is listed. See `argument_term`.
    //
    argument_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        argument: *const Argument,
    ) anyerror![]u8 = argument_term,

    //
    // Returns the width of the widest styled subcommand term. See
    // `longest_subcommand_term_length`.
    //
    longest_subcommand_term_length: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!usize = longest_subcommand_term_length,

    //
    // Returns the width of the widest styled option term. See `longest_option_term_length`.
    //
    longest_option_term_length: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!usize = longest_option_term_length,

    //
    // Returns the width of the widest styled global option term. See
    // `longest_global_option_term_length`.
    //
    longest_global_option_term_length: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!usize = longest_global_option_term_length,

    //
    // Returns the width of the widest styled argument term. See `longest_argument_term_length`.
    //
    longest_argument_term_length: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!usize = longest_argument_term_length,

    //
    // Returns the usage line after "Usage:". See `command_usage`.
    //
    command_usage: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror![]u8 = command_usage,

    //
    // Returns the description at the top of help. See `command_description`.
    //
    command_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror![]u8 = command_description,

    //
    // Returns the description of a listed subcommand. See `subcommand_description`.
    //
    subcommand_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror![]u8 = subcommand_description,

    //
    // Returns the description of a listed option. See `option_description`.
    //
    option_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        option: *const Option,
    ) anyerror![]u8 = option_description,

    //
    // Returns the description of a listed argument. See `argument_description`.
    //
    argument_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        argument: *const Argument,
    ) anyerror![]u8 = argument_description,

    //
    // Returns the lines of one list: heading, entries, blank line. See `format_item_list`.
    //
    format_item_list: *const fn (
        gpa: Allocator,
        help: *const Help,
        heading: []const u8,
        items: []const []const u8,
    ) anyerror![][]u8 = format_item_list,

    //
    // Groups entries under their headings. See `group_items`.
    //
    group_items: *const fn (
        gpa: Allocator,
        help: *const Help,
        unsorted_items: []const HelpItem,
        visible_items: []const HelpItem,
        heading_of: *const fn (item: HelpItem) []const u8,
    ) anyerror!HelpGroups = group_items,

    //
    // Returns the whole help text. See `format_help`.
    //
    format_help: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror![]u8 = format_help,

    //
    // Returns the columns text takes on screen. See `display_width`.
    //
    display_width: *const fn (help: *const Help, text: []const u8) usize = display_width,

    //
    // Styles a heading. See `style_title`.
    //
    style_title: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_title,

    //
    // Styles the usage line. See `style_usage`.
    //
    style_usage: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_usage,

    //
    // Styles the command's description. See `style_command_description`.
    //
    style_command_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_command_description,

    //
    // Styles an option's description. See `style_option_description`.
    //
    style_option_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_option_description,

    //
    // Styles a subcommand's description. See `style_subcommand_description`.
    //
    style_subcommand_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_subcommand_description,

    //
    // Styles an argument's description. See `style_argument_description`.
    //
    style_argument_description: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_argument_description,

    //
    // Styles any description. See `style_description_text`.
    //
    style_description_text: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_description_text,

    //
    // Styles an option term. See `style_option_term`.
    //
    style_option_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_option_term,

    //
    // Styles a subcommand term. See `style_subcommand_term`.
    //
    style_subcommand_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_subcommand_term,

    //
    // Styles an argument term. See `style_argument_term`.
    //
    style_argument_term: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_argument_term,

    //
    // Styles option flags and `[options]`. See `style_option_text`.
    //
    style_option_text: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_option_text,

    //
    // Styles argument names. See `style_argument_text`.
    //
    style_argument_text: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_argument_text,

    //
    // Styles subcommand names and `[command]`. See `style_subcommand_text`.
    //
    style_subcommand_text: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_subcommand_text,

    //
    // Styles the command names at the start of usage. See `style_command_text`.
    //
    style_command_text: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
    ) anyerror![]u8 = style_command_text,

    //
    // Returns the width terms are padded to. See `pad_width`.
    //
    pad_width: *const fn (
        gpa: Allocator,
        help: *const Help,
        command: *Command,
    ) anyerror!usize = pad_width,

    //
    // Returns whether a description is laid out by its author. See `is_preformatted`.
    //
    is_preformatted: *const fn (help: *const Help, text: []const u8) bool = is_preformatted,

    //
    // Lays out one entry of a list. See `format_item`.
    //
    format_item: *const fn (
        gpa: Allocator,
        help: *const Help,
        item: FormatItemOptions,
    ) anyerror![]u8 = format_item,

    //
    // Wraps text to a width. See `box_wrap`.
    //
    box_wrap: *const fn (
        gpa: Allocator,
        help: *const Help,
        text: []const u8,
        width: usize,
    ) anyerror![]u8 = box_wrap,
};

//
// The options help lists for a command. When the command's own options take one of the help
// option's flags, the help option is listed with only its other flag, which needs an option of
// its own; `help_variant` owns it.
//
pub const VisibleOptions = struct {
    //
    // The options to list, in order. The list is owned; the options are borrowed.
    //
    items: std.ArrayList(*const Option) = .empty,

    //
    // The help option with one of its flags removed, owned.
    //
    help_variant: ?*Option = null,

    //
    // Frees the list and the help variant.
    //
    pub fn deinit(visible: *VisibleOptions, gpa: Allocator) void {
        visible.items.deinit(gpa);
        if (visible.help_variant) |variant| {
            variant.destroy(gpa);
        }
        visible.help_variant = null;
    }
};

//
// Sets `help_width` from the output's width when the program has not set it, falling back to 80.
// Commander calls it after `create_help` and before `format_help`; a replacement can also read
// whether help goes to the error output and whether that output shows colour, as a commander.js
// `Help` subclass can.
//
pub fn prepare_context(help: *Help, options: PrepareContextOptions) void {
    if (help.help_width == null) {
        help.help_width = options.help_width orelse 80;
    }
    assert(help.help_width != null);
}

//
// Returns the subcommands help lists: those not hidden, then the help command, sorted when
// `sort_subcommands` is set. The list is owned by the caller.
//
pub fn visible_commands(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!std.ArrayList(*Command) {
    var result: std.ArrayList(*Command) = .empty;
    errdefer result.deinit(gpa);

    for (command.commands.items) |subcommand| {
        if (!subcommand.hidden) {
            try result.append(gpa, subcommand);
        }
    }
    if (try command.__get_help_command(gpa)) |help_command| {
        if (!help_command.hidden) {
            try result.append(gpa, help_command);
        }
    }
    if (help.sort_subcommands) {
        std.mem.sort(*Command, result.items, {}, is_command_less);
    }
    return result;
}

//
// Orders two subcommands by name, for `sort_subcommands`.
//
pub fn is_command_less(context: void, left: *Command, right: *Command) bool {
    _ = context;
    return compare_locale(left.get_name(), right.get_name()) == .lt;
}

//
// Orders two options by their short flag, or long flag when there is no short flag, without
// dashes, for `sort_options`.
//
pub fn compare_options(
    help: *const Help,
    left: *const Option,
    right: *const Option,
) std.math.Order {
    _ = help;
    return compare_locale(option_sort_key(left), option_sort_key(right));
}

//
// Orders two options with the `compare_options` of `help`, for sorting a list of options.
//
pub fn is_option_less(help: *const Help, left: *const Option, right: *const Option) bool {
    return help.compare_options(help, left, right) == .lt;
}

//
// Returns the text an option is sorted by: its short flag without the dash, or its long flag
// without the dashes.
//
pub fn option_sort_key(option: *const Option) []const u8 {
    if (option.short) |short| {
        assert(short.len > 1);
        return short[1..];
    }
    const long = option.long.?;
    assert(long.len > 2);
    return long[2..];
}

//
// Compares two strings the way `localeCompare` orders plain words: ignoring case first, then
// putting lower case before upper case.
//
pub fn compare_locale(left: []const u8, right: []const u8) std.math.Order {
    const length = @min(left.len, right.len);
    for (left[0..length], right[0..length]) |left_character, right_character| {
        const left_lower = std.ascii.toLower(left_character);
        const right_lower = std.ascii.toLower(right_character);
        if (left_lower != right_lower) {
            return std.math.order(left_lower, right_lower);
        }
    }
    if (left.len != right.len) {
        return std.math.order(left.len, right.len);
    }
    for (left, right) |left_character, right_character| {
        if (left_character != right_character) {
            if (std.ascii.isLower(left_character)) {
                return .lt;
            }
            return .gt;
        }
    }
    return .eq;
}

//
// Returns the options help lists: those not hidden, then the help option, sorted when
// `sort_options` is set. When the command's own options take one of the help option's flags,
// the help option is listed with only its other flag, made with the command's `create_option`,
// or not at all.
//
pub fn visible_options(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!VisibleOptions {
    var visible: VisibleOptions = .{};
    errdefer visible.deinit(gpa);

    for (command.options.items) |option| {
        if (!option.hidden) {
            try visible.items.append(gpa, option);
        }
    }
    if (try command.__get_help_option(gpa)) |help_option| {
        if (!help_option.hidden) {
            var is_short_taken = false;
            if (help_option.short) |short| {
                is_short_taken = command.__find_option(short) != null;
            }
            var is_long_taken = false;
            if (help_option.long) |long| {
                is_long_taken = command.__find_option(long) != null;
            }
            if (!is_short_taken and !is_long_taken) {
                try visible.items.append(gpa, help_option);
            } else {
                var remaining_flag: ?[]const u8 = null;
                if (help_option.long != null and !is_long_taken) {
                    remaining_flag = help_option.long;
                } else {
                    if (help_option.short != null and !is_short_taken) {
                        remaining_flag = help_option.short;
                    }
                }
                if (remaining_flag) |flag| {
                    try visible.items.ensureUnusedCapacity(gpa, 1);
                    const variant = try command.create_option(gpa, flag, help_option.description);
                    variant.help_group_heading = help_option.help_group_heading;
                    visible.help_variant = variant;
                    visible.items.appendAssumeCapacity(variant);
                }
            }
        }
    }
    if (help.sort_options) {
        std.mem.sort(*const Option, visible.items.items, help, is_option_less);
    }
    return visible;
}

//
// Returns the options of the command's ancestors that are not hidden, for "Global Options:",
// or an empty list when `show_global_options` is off. The list is owned by the caller.
//
pub fn visible_global_options(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!std.ArrayList(*const Option) {
    var result: std.ArrayList(*const Option) = .empty;
    errdefer result.deinit(gpa);

    if (!help.show_global_options) {
        return result;
    }
    var ancestor = command.parent;
    while (ancestor) |ancestor_command| {
        for (ancestor_command.options.items) |option| {
            if (!option.hidden) {
                try result.append(gpa, option);
            }
        }
        ancestor = ancestor_command.parent;
    }
    if (help.sort_options) {
        std.mem.sort(*const Option, result.items, help, is_option_less);
    }
    return result;
}

//
// Returns the arguments help lists: all of them when any has a description, otherwise none,
// because a list of bare names repeats the usage line. The list is borrowed from the command.
// First it gives each argument without a description the one `command.args_description` names
// for it, as commander.js `visibleArguments` applies the legacy descriptions before help shows
// the arguments.
//
pub fn visible_arguments(help: *const Help, command: *Command) []const *Argument {
    _ = help;
    for (command.registered_arguments.items) |argument| {
        if (argument.description.len > 0) {
            continue;
        }
        for (command.args_description) |legacy| {
            if (std.mem.eql(u8, legacy.name, argument.name)) {
                argument.description = legacy.description;
                break;
            }
        }
    }
    for (command.registered_arguments.items) |argument| {
        if (argument.description.len > 0) {
            return command.registered_arguments.items;
        }
    }
    return &.{};
}

//
// Returns how a subcommand is listed in its parent's help: its name, first alias, `[options]`
// when it has options, and its arguments, such as `serve|s [options] <port>`. Returns a string
// owned by the caller.
//
pub fn subcommand_term(gpa: Allocator, help: *const Help, command: *Command) anyerror![]u8 {
    _ = help;
    var result: std.Io.Writer.Allocating = .init(gpa);
    errdefer result.deinit();

    const writer = &result.writer;
    writer.writeAll(command.get_name()) catch return error.OutOfMemory;
    if (command.get_alias()) |alias| {
        writer.print("|{s}", .{alias}) catch return error.OutOfMemory;
    }
    if (command.options.items.len > 0) {
        writer.writeAll(" [options]") catch return error.OutOfMemory;
    }
    for (command.registered_arguments.items) |argument| {
        writer.writeByte(' ') catch return error.OutOfMemory;
        argument_module.write_human_readable_arg_name(writer, argument) catch {
            return error.OutOfMemory;
        };
    }
    return result.toOwnedSlice();
}

//
// Returns how an option is listed: its flags as declared. Returns a string owned by the caller.
//
pub fn option_term(gpa: Allocator, help: *const Help, option: *const Option) anyerror![]u8 {
    _ = help;
    assert(option.flags.len > 0);
    return gpa.dupe(u8, option.flags);
}

//
// Returns how an argument is listed: its name. Returns a string owned by the caller.
//
pub fn argument_term(gpa: Allocator, help: *const Help, argument: *const Argument) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, argument.name);
}

//
// Returns the display width of the widest subcommand term, styled, so the list lines up.
//
pub fn longest_subcommand_term_length(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!usize {
    var commands = try help.visible_commands(gpa, help, command);
    defer commands.deinit(gpa);

    var widest: usize = 0;
    for (commands.items) |subcommand| {
        const term = try help.subcommand_term(gpa, help, subcommand);
        defer gpa.free(term);

        const styled = try help.style_subcommand_term(gpa, help, term);
        defer gpa.free(styled);

        widest = @max(widest, help.display_width(help, styled));
    }
    return widest;
}

//
// Returns the display width of the widest option term, styled, so the list lines up.
//
pub fn longest_option_term_length(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!usize {
    var options = try help.visible_options(gpa, help, command);
    defer options.deinit(gpa);

    return widest_option_term(gpa, help, options.items.items);
}

//
// Returns the display width of the widest global option term, styled, so the list lines up.
//
pub fn longest_global_option_term_length(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!usize {
    var options = try help.visible_global_options(gpa, help, command);
    defer options.deinit(gpa);

    return widest_option_term(gpa, help, options.items);
}

//
// Returns the display width of the widest styled term of `options`, for
// `longest_option_term_length` and `longest_global_option_term_length`.
//
pub fn widest_option_term(
    gpa: Allocator,
    help: *const Help,
    options: []const *const Option,
) anyerror!usize {
    var widest: usize = 0;
    for (options) |option| {
        const term = try help.option_term(gpa, help, option);
        defer gpa.free(term);

        const styled = try help.style_option_term(gpa, help, term);
        defer gpa.free(styled);

        widest = @max(widest, help.display_width(help, styled));
    }
    return widest;
}

//
// Returns the display width of the widest argument term, styled, so the list lines up.
//
pub fn longest_argument_term_length(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror!usize {
    var widest: usize = 0;
    for (help.visible_arguments(help, command)) |argument| {
        const term = try help.argument_term(gpa, help, argument);
        defer gpa.free(term);

        const styled = try help.style_argument_term(gpa, help, term);
        defer gpa.free(styled);

        widest = @max(widest, help.display_width(help, styled));
    }
    return widest;
}

//
// Returns the usage line after "Usage:": the ancestor command names, the command name with its
// first alias, and its usage, such as `pm install|i [options] <package>`. Returns a string owned
// by the caller.
//
pub fn command_usage(gpa: Allocator, help: *const Help, command: *Command) anyerror![]u8 {
    _ = help;
    var chain: [command_module.max_command_depth]*const Command = undefined;
    var depth: usize = 0;
    var ancestor = command.parent;
    while (ancestor) |ancestor_command| {
        assert(depth < command_module.max_command_depth);
        chain[depth] = ancestor_command;
        depth += 1;
        ancestor = ancestor_command.parent;
    }

    const usage_text = try command.get_usage(gpa);
    defer gpa.free(usage_text);

    var result: std.Io.Writer.Allocating = .init(gpa);
    errdefer result.deinit();

    const writer = &result.writer;
    var index = depth;
    while (index > 0) {
        index -= 1;
        writer.print("{s} ", .{chain[index].get_name()}) catch return error.OutOfMemory;
    }
    writer.writeAll(command.get_name()) catch return error.OutOfMemory;
    if (command.get_alias()) |alias| {
        writer.print("|{s}", .{alias}) catch return error.OutOfMemory;
    }
    writer.print(" {s}", .{usage_text}) catch return error.OutOfMemory;
    return result.toOwnedSlice();
}

//
// Returns the description shown at the top of a command's help. Returns a string owned by the
// caller.
//
pub fn command_description(gpa: Allocator, help: *const Help, command: *Command) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, command.get_description());
}

//
// Returns the description shown for a subcommand in its parent's help: its summary, or its
// description when it has no summary. Returns a string owned by the caller.
//
pub fn subcommand_description(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
) anyerror![]u8 {
    _ = help;
    if (command.get_summary().len > 0) {
        return gpa.dupe(u8, command.get_summary());
    }
    return gpa.dupe(u8, command.get_description());
}

//
// Returns an option's description with its extra details in brackets: choices, default, preset
// and environment variable, such as `port to use (default: 80, env: PORT)`. The default of a
// flag is shown only when it is a boolean, as commander.js does. Returns a string owned by the
// caller.
//
pub fn option_description(gpa: Allocator, help: *const Help, option: *const Option) anyerror![]u8 {
    _ = help;
    var extra: std.Io.Writer.Allocating = .init(gpa);
    defer extra.deinit();

    var extra_count: usize = 0;
    const writer = &extra.writer;
    if (option.arg_choices) |choices| {
        write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
        write_choices(writer, choices) catch return error.OutOfMemory;
    }
    if (option.default_value) |default_value| {
        var is_shown = option.required or option.optional;
        if (option.is_boolean()) {
            if (default_value == .boolean) {
                is_shown = true;
            }
        }
        if (is_shown) {
            write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
            write_default(writer, default_value, option.default_value_description) catch {
                return error.OutOfMemory;
            };
        }
    }
    if (option.preset_arg) |preset_value| {
        if (option.optional) {
            write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
            writer.writeAll("preset: ") catch return error.OutOfMemory;
            value_module.write_value_json(writer, preset_value) catch return error.OutOfMemory;
        }
    }
    if (option.env_var) |env_var| {
        write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
        writer.print("env: {s}", .{env_var}) catch return error.OutOfMemory;
    }
    return join_description(gpa, option.description, extra.written());
}

//
// Returns an argument's description with its choices and default in brackets. Returns a string
// owned by the caller.
//
pub fn argument_description(
    gpa: Allocator,
    help: *const Help,
    argument: *const Argument,
) anyerror![]u8 {
    _ = help;
    var extra: std.Io.Writer.Allocating = .init(gpa);
    defer extra.deinit();

    var extra_count: usize = 0;
    const writer = &extra.writer;
    if (argument.arg_choices) |choices| {
        write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
        write_choices(writer, choices) catch return error.OutOfMemory;
    }
    if (argument.default_value) |default_value| {
        write_extra_separator(writer, &extra_count) catch return error.OutOfMemory;
        write_default(writer, default_value, argument.default_value_description) catch {
            return error.OutOfMemory;
        };
    }
    return join_description(gpa, argument.description, extra.written());
}

//
// Writes `, ` before every extra detail but the first, and counts the details.
//
pub fn write_extra_separator(writer: *std.Io.Writer, extra_count: *usize) std.Io.Writer.Error!void {
    if (extra_count.* > 0) {
        try writer.writeAll(", ");
    }
    extra_count.* += 1;
}

//
// Writes `choices: "a", "b"`.
//
pub fn write_choices(writer: *std.Io.Writer, choices: []const []const u8) std.Io.Writer.Error!void {
    assert(choices.len > 0);
    try writer.writeAll("choices: ");
    for (choices, 0..) |choice, index| {
        if (index > 0) {
            try writer.writeAll(", ");
        }
        try value_module.write_string_json(writer, choice);
    }
}

//
// Writes `default: ` and the default's description, or the default as JSON.
//
pub fn write_default(
    writer: *std.Io.Writer,
    default_value: value_module.Value,
    description: ?[]const u8,
) std.Io.Writer.Error!void {
    try writer.writeAll("default: ");
    if (description) |text| {
        if (text.len > 0) {
            return writer.writeAll(text);
        }
    }
    try value_module.write_value_json(writer, default_value);
}

//
// Joins a description and its extra details: `description (extra)`, `(extra)` or the description
// alone. Returns a string owned by the caller.
//
pub fn join_description(
    gpa: Allocator,
    description: []const u8,
    extra: []const u8,
) Allocator.Error![]u8 {
    if (extra.len == 0) {
        return gpa.dupe(u8, description);
    }
    if (description.len == 0) {
        return std.fmt.allocPrint(gpa, "({s})", .{extra});
    }
    return std.fmt.allocPrint(gpa, "{s} ({s})", .{ description, extra });
}

//
// Returns the lines of one list of help: the styled heading, the formatted entries in `items`
// and a blank line, or no lines when there are no entries. `format_help` joins the lines of every
// list. Returns the lines and the list owned by the caller; free them with `free_line_slice`.
//
pub fn format_item_list(
    gpa: Allocator,
    help: *const Help,
    heading: []const u8,
    items: []const []const u8,
) anyerror![][]u8 {
    var lines: std.ArrayList([]u8) = .empty;
    defer free_lines(gpa, &lines);

    if (items.len == 0) {
        return lines.toOwnedSlice(gpa);
    }
    try lines.ensureTotalCapacity(gpa, items.len + 2);
    lines.appendAssumeCapacity(try help.style_title(gpa, help, heading));
    for (items) |item| {
        lines.appendAssumeCapacity(try gpa.dupe(u8, item));
    }
    lines.appendAssumeCapacity(try gpa.dupe(u8, ""));
    assert(lines.items.len == items.len + 2);
    return lines.toOwnedSlice(gpa);
}

//
// Frees lines returned as an owned slice, such as by `format_item_list`.
//
pub fn free_line_slice(gpa: Allocator, lines: [][]u8) void {
    for (lines) |line| {
        gpa.free(line);
    }
    gpa.free(lines);
}

//
// Groups help entries under their headings, as `heading_of` names them. Headings come in the
// order they first appear in `unsorted_items` (every option or subcommand, hidden or not) and
// then `visible_items`; each heading lists the entries of `visible_items` under it, in order.
// Returns the groups owned by the caller; free them with `free_help_groups`.
//
pub fn group_items(
    gpa: Allocator,
    help: *const Help,
    unsorted_items: []const HelpItem,
    visible_items: []const HelpItem,
    heading_of: *const fn (item: HelpItem) []const u8,
) anyerror!HelpGroups {
    _ = help;
    var groups: HelpGroups = .empty;
    errdefer free_help_groups(gpa, &groups);

    for (unsorted_items) |item| {
        const entry = try groups.getOrPut(gpa, heading_of(item));
        if (!entry.found_existing) {
            entry.value_ptr.* = .empty;
        }
    }
    for (visible_items) |item| {
        const entry = try groups.getOrPut(gpa, heading_of(item));
        if (!entry.found_existing) {
            entry.value_ptr.* = .empty;
        }
        try entry.value_ptr.append(gpa, item);
    }
    assert(groups.count() <= unsorted_items.len + visible_items.len);
    return groups;
}

//
// Returns the heading an option is listed under: its help group, or "Options:".
//
pub fn option_group_heading(item: HelpItem) []const u8 {
    return item.option.help_group_heading orelse "Options:";
}

//
// Returns the heading a subcommand is listed under: its help group, or "Commands:" when it has
// none or an empty one, as commander.js treats an empty heading as unset here.
//
pub fn command_group_heading(item: HelpItem) []const u8 {
    const heading = item.command.help_group_heading orelse "";
    if (heading.len == 0) {
        return "Commands:";
    }
    return heading;
}

//
// Builds the whole help text of `command`: usage, description, and the lists of arguments,
// options, global options and subcommands, wrapped to `help_width` (80 when it is null). Every
// part is made by the function fields of `help`, so a replacement of any of them shows here.
// Returns a string owned by the caller.
//
pub fn format_help(gpa: Allocator, help: *const Help, command: *Command) anyerror![]u8 {
    const term_width = try help.pad_width(gpa, help, command);
    const help_width = help.help_width orelse 80;

    var output: std.ArrayList([]u8) = .empty;
    defer free_lines(gpa, &output);

    {
        const title = try help.style_title(gpa, help, "Usage:");
        defer gpa.free(title);

        const usage_text = try help.command_usage(gpa, help, command);
        defer gpa.free(usage_text);

        const styled_usage = try help.style_usage(gpa, help, usage_text);
        defer gpa.free(styled_usage);

        try append_line(
            gpa,
            &output,
            try std.fmt.allocPrint(gpa, "{s} {s}", .{ title, styled_usage }),
        );
        try append_line(gpa, &output, try gpa.dupe(u8, ""));
    }

    {
        const description = try help.command_description(gpa, help, command);
        defer gpa.free(description);

        if (description.len > 0) {
            const styled = try help.style_command_description(gpa, help, description);
            defer gpa.free(styled);

            try append_line(gpa, &output, try help.box_wrap(gpa, help, styled, help_width));
            try append_line(gpa, &output, try gpa.dupe(u8, ""));
        }
    }

    {
        var items: std.ArrayList([]u8) = .empty;
        defer free_lines(gpa, &items);

        for (help.visible_arguments(help, command)) |argument| {
            try append_line(gpa, &items, try format_argument_item(gpa, help, argument, term_width));
        }
        try append_item_list(gpa, help, &output, "Arguments:", items.items);
    }

    {
        var visible = try help.visible_options(gpa, help, command);
        defer visible.deinit(gpa);

        const unsorted_items = try option_items(gpa, command.options.items);
        defer gpa.free(unsorted_items);

        const visible_items = try option_items(gpa, visible.items.items);
        defer gpa.free(visible_items);

        var groups = try help.group_items(
            gpa,
            help,
            unsorted_items,
            visible_items,
            option_group_heading,
        );
        defer free_help_groups(gpa, &groups);

        for (groups.keys(), groups.values()) |heading, group| {
            var items: std.ArrayList([]u8) = .empty;
            defer free_lines(gpa, &items);

            for (group.items) |item| {
                try append_line(
                    gpa,
                    &items,
                    try format_option_item(gpa, help, item.option, term_width),
                );
            }
            try append_item_list(gpa, help, &output, heading, items.items);
        }
    }

    if (help.show_global_options) {
        var global_options = try help.visible_global_options(gpa, help, command);
        defer global_options.deinit(gpa);

        var items: std.ArrayList([]u8) = .empty;
        defer free_lines(gpa, &items);

        for (global_options.items) |option| {
            try append_line(gpa, &items, try format_option_item(gpa, help, option, term_width));
        }
        try append_item_list(gpa, help, &output, "Global Options:", items.items);
    }

    {
        var visible = try help.visible_commands(gpa, help, command);
        defer visible.deinit(gpa);

        const unsorted_items = try command_items(gpa, command.commands.items);
        defer gpa.free(unsorted_items);

        const visible_items = try command_items(gpa, visible.items);
        defer gpa.free(visible_items);

        var groups = try help.group_items(
            gpa,
            help,
            unsorted_items,
            visible_items,
            command_group_heading,
        );
        defer free_help_groups(gpa, &groups);

        for (groups.keys(), groups.values()) |heading, group| {
            var items: std.ArrayList([]u8) = .empty;
            defer free_lines(gpa, &items);

            for (group.items) |item| {
                try append_line(
                    gpa,
                    &items,
                    try format_command_item(gpa, help, item.command, term_width),
                );
            }
            try append_item_list(gpa, help, &output, heading, items.items);
        }
    }

    return std.mem.join(gpa, "\n", output.items);
}

//
// Returns `options` as help entries, for `group_items`. The slice is owned by the caller.
//
pub fn option_items(gpa: Allocator, options: []const *const Option) Allocator.Error![]HelpItem {
    const items = try gpa.alloc(HelpItem, options.len);
    for (options, items) |option, *item| {
        item.* = .{
            .option = option,
        };
    }
    return items;
}

//
// Returns `commands` as help entries, for `group_items`. The slice is owned by the caller.
//
pub fn command_items(gpa: Allocator, commands: []const *Command) Allocator.Error![]HelpItem {
    const items = try gpa.alloc(HelpItem, commands.len);
    for (commands, items) |command, *item| {
        item.* = .{
            .command = command,
        };
    }
    return items;
}

//
// Appends the lines `format_item_list` returns for `heading` and `items` to `output`, which
// takes ownership of them.
//
pub fn append_item_list(
    gpa: Allocator,
    help: *const Help,
    output: *std.ArrayList([]u8),
    heading: []const u8,
    items: []const []const u8,
) anyerror!void {
    const lines = try help.format_item_list(gpa, help, heading, items);
    output.ensureUnusedCapacity(gpa, lines.len) catch |err| {
        free_line_slice(gpa, lines);
        return err;
    };
    output.appendSliceAssumeCapacity(lines);
    gpa.free(lines);
}

//
// Appends `line`, which the list takes ownership of, freeing it if the list cannot grow.
//
pub fn append_line(gpa: Allocator, lines: *std.ArrayList([]u8), line: []u8) Allocator.Error!void {
    lines.append(gpa, line) catch |err| {
        gpa.free(line);
        return err;
    };
}

//
// Frees a list of owned lines.
//
pub fn free_lines(gpa: Allocator, lines: *std.ArrayList([]u8)) void {
    for (lines.items) |line| {
        gpa.free(line);
    }
    lines.deinit(gpa);
}

//
// Formats one argument as a help entry: its styled term and styled description.
//
pub fn format_argument_item(
    gpa: Allocator,
    help: *const Help,
    argument: *const Argument,
    term_width: usize,
) anyerror![]u8 {
    const plain_term = try help.argument_term(gpa, help, argument);
    defer gpa.free(plain_term);

    const term = try help.style_argument_term(gpa, help, plain_term);
    defer gpa.free(term);

    const plain_description = try help.argument_description(gpa, help, argument);
    defer gpa.free(plain_description);

    const description = try help.style_argument_description(gpa, help, plain_description);
    defer gpa.free(description);

    return help.format_item(gpa, help, .{
        .term = term,
        .term_width = term_width,
        .description = description,
    });
}

//
// Formats one option as a help entry: its styled term and styled description.
//
pub fn format_option_item(
    gpa: Allocator,
    help: *const Help,
    option: *const Option,
    term_width: usize,
) anyerror![]u8 {
    const plain_term = try help.option_term(gpa, help, option);
    defer gpa.free(plain_term);

    const term = try help.style_option_term(gpa, help, plain_term);
    defer gpa.free(term);

    const plain_description = try help.option_description(gpa, help, option);
    defer gpa.free(plain_description);

    const description = try help.style_option_description(gpa, help, plain_description);
    defer gpa.free(description);

    return help.format_item(gpa, help, .{
        .term = term,
        .term_width = term_width,
        .description = description,
    });
}

//
// Formats one subcommand as a help entry: its styled term and styled description.
//
pub fn format_command_item(
    gpa: Allocator,
    help: *const Help,
    command: *Command,
    term_width: usize,
) anyerror![]u8 {
    const plain_term = try help.subcommand_term(gpa, help, command);
    defer gpa.free(plain_term);

    const term = try help.style_subcommand_term(gpa, help, plain_term);
    defer gpa.free(term);

    const plain_description = try help.subcommand_description(gpa, help, command);
    defer gpa.free(plain_description);

    const description = try help.style_subcommand_description(gpa, help, plain_description);
    defer gpa.free(description);

    return help.format_item(gpa, help, .{
        .term = term,
        .term_width = term_width,
        .description = description,
    });
}

//
// Returns the columns `text` takes on screen, leaving out colour escape sequences. Padding and
// wrapping use it so coloured text lines up.
//
pub fn display_width(help: *const Help, text: []const u8) usize {
    _ = help;
    return terminal_text_module.display_width(text);
}

//
// Styles a heading such as "Usage:" or "Options:". The default leaves it plain. Returns a string
// owned by the caller.
//
pub fn style_title(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Styles the usage line word by word: `[options]` as option text, `[command]` as subcommand text,
// words starting with `[` or `<` as argument text and other words as command text. Returns a
// string owned by the caller.
//
pub fn style_usage(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    var words = std.mem.splitScalar(u8, text, ' ');
    var is_first = true;
    while (words.next()) |word| {
        if (!is_first) {
            try result.append(gpa, ' ');
        }
        is_first = false;
        var styled: []u8 = undefined;
        if (std.mem.eql(u8, word, "[options]")) {
            styled = try help.style_option_text(gpa, help, word);
        } else {
            if (std.mem.eql(u8, word, "[command]")) {
                styled = try help.style_subcommand_text(gpa, help, word);
            } else {
                if (is_argument_word(word)) {
                    styled = try help.style_argument_text(gpa, help, word);
                } else {
                    styled = try help.style_command_text(gpa, help, word);
                }
            }
        }
        defer gpa.free(styled);

        try result.appendSlice(gpa, styled);
    }
    return result.toOwnedSlice(gpa);
}

//
// Returns whether a word of usage or of a subcommand term is an argument: it starts with `[` or
// `<`.
//
pub fn is_argument_word(word: []const u8) bool {
    if (word.len == 0) {
        return false;
    }
    return word[0] == '[' or word[0] == '<';
}

//
// Styles the command's description at the top of help as description text. Returns a string
// owned by the caller.
//
pub fn style_command_description(
    gpa: Allocator,
    help: *const Help,
    text: []const u8,
) anyerror![]u8 {
    return help.style_description_text(gpa, help, text);
}

//
// Styles an option's description as description text. Returns a string owned by the caller.
//
pub fn style_option_description(
    gpa: Allocator,
    help: *const Help,
    text: []const u8,
) anyerror![]u8 {
    return help.style_description_text(gpa, help, text);
}

//
// Styles a subcommand's description as description text. Returns a string owned by the caller.
//
pub fn style_subcommand_description(
    gpa: Allocator,
    help: *const Help,
    text: []const u8,
) anyerror![]u8 {
    return help.style_description_text(gpa, help, text);
}

//
// Styles an argument's description as description text. Returns a string owned by the caller.
//
pub fn style_argument_description(
    gpa: Allocator,
    help: *const Help,
    text: []const u8,
) anyerror![]u8 {
    return help.style_description_text(gpa, help, text);
}

//
// Styles any description. The default leaves it plain. Returns a string owned by the caller.
//
pub fn style_description_text(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Styles an option term as option text. Returns a string owned by the caller.
//
pub fn style_option_term(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    return help.style_option_text(gpa, help, text);
}

//
// Styles a subcommand term word by word: `[options]` as option text, words starting with `[` or
// `<` as argument text and other words as subcommand text. Returns a string owned by the caller.
//
pub fn style_subcommand_term(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    var words = std.mem.splitScalar(u8, text, ' ');
    var is_first = true;
    while (words.next()) |word| {
        if (!is_first) {
            try result.append(gpa, ' ');
        }
        is_first = false;
        var styled: []u8 = undefined;
        if (std.mem.eql(u8, word, "[options]")) {
            styled = try help.style_option_text(gpa, help, word);
        } else {
            if (is_argument_word(word)) {
                styled = try help.style_argument_text(gpa, help, word);
            } else {
                styled = try help.style_subcommand_text(gpa, help, word);
            }
        }
        defer gpa.free(styled);

        try result.appendSlice(gpa, styled);
    }
    return result.toOwnedSlice(gpa);
}

//
// Styles an argument term as argument text. Returns a string owned by the caller.
//
pub fn style_argument_term(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    return help.style_argument_text(gpa, help, text);
}

//
// Styles option flags and `[options]`. The default leaves them plain. Returns a string owned by
// the caller.
//
pub fn style_option_text(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Styles argument names. The default leaves them plain. Returns a string owned by the caller.
//
pub fn style_argument_text(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Styles subcommand names and `[command]`. The default leaves them plain. Returns a string owned
// by the caller.
//
pub fn style_subcommand_text(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Styles the command names at the start of usage. The default leaves them plain. Returns a
// string owned by the caller.
//
pub fn style_command_text(gpa: Allocator, help: *const Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, text);
}

//
// Returns the width terms are padded to: the widest of the option, global option, subcommand and
// argument terms, so descriptions line up in one column.
//
pub fn pad_width(gpa: Allocator, help: *const Help, command: *Command) anyerror!usize {
    var widest = try help.longest_option_term_length(gpa, help, command);
    widest = @max(widest, try help.longest_global_option_term_length(gpa, help, command));
    widest = @max(widest, try help.longest_subcommand_term_length(gpa, help, command));
    widest = @max(widest, try help.longest_argument_term_length(gpa, help, command));
    return widest;
}

//
// Returns whether `text` is laid out by its author: a line break followed by indentation. Help
// leaves such descriptions alone instead of wrapping them.
//
pub fn is_preformatted(help: *const Help, text: []const u8) bool {
    _ = help;
    return terminal_text_module.is_preformatted(text);
}

//
// Lays out one entry of a list: two spaces, the term padded to `term_width`, two spaces and the
// description wrapped to the space left of `help_width` (80 when it is null) and indented under
// itself. Descriptions with their own indented lines, and space narrower than
// `min_width_to_wrap`, leave the description unwrapped. Returns a string owned by the caller.
//
pub fn format_item(gpa: Allocator, help: *const Help, item: FormatItemOptions) anyerror![]u8 {
    const item_indent = "  ";
    const spacer_width: usize = 2;
    if (item.description.len == 0) {
        return std.fmt.allocPrint(gpa, "{s}{s}", .{ item_indent, item.term });
    }

    const help_width = help.help_width orelse 80;
    const used_width = item.term_width + spacer_width + item_indent.len;
    var formatted: []u8 = undefined;
    var is_wrapped = false;
    if (help_width >= used_width) {
        const remaining_width = help_width - used_width;
        if (remaining_width >= help.min_width_to_wrap) {
            if (!help.is_preformatted(help, item.description)) {
                is_wrapped = true;
                const wrapped = try help.box_wrap(gpa, help, item.description, remaining_width);
                defer gpa.free(wrapped);

                formatted = try indent_lines(gpa, wrapped, item.term_width + spacer_width);
            }
        }
    }
    if (!is_wrapped) {
        formatted = try gpa.dupe(u8, item.description);
    }
    defer gpa.free(formatted);

    const indented = try indent_lines(gpa, formatted, item_indent.len);
    defer gpa.free(indented);

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    try result.appendSlice(gpa, item_indent);
    try result.appendSlice(gpa, item.term);
    const term_display_width = help.display_width(help, item.term);
    if (term_display_width < item.term_width) {
        try result.appendNTimes(gpa, ' ', item.term_width - term_display_width);
    }
    try result.appendNTimes(gpa, ' ', spacer_width);
    try result.appendSlice(gpa, indented);
    return result.toOwnedSlice(gpa);
}

//
// Puts `indent` spaces after every line break in `text`, so continuation lines sit under the
// first. Returns a string owned by the caller.
//
pub fn indent_lines(gpa: Allocator, text: []const u8, indent: usize) Allocator.Error![]u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    for (text) |character| {
        try result.append(gpa, character);
        if (character == '\n') {
            try result.appendNTimes(gpa, ' ', indent);
        }
    }
    assert(result.items.len >= text.len);
    return result.toOwnedSlice(gpa);
}

//
// Wraps `text` so no line is wider than `width` columns, as measured by `display_width`, breaking
// at whitespace and keeping the text's own line breaks. Words wider than `width` stay whole, and
// whitespace at the end of a line is dropped. Text is returned unwrapped when `width` is below
// `min_width_to_wrap`, because wrapping to a narrow width makes it harder to read. Returns a
// string owned by the caller.
//
pub fn box_wrap(gpa: Allocator, help: *const Help, text: []const u8, width: usize) anyerror![]u8 {
    if (width < help.min_width_to_wrap) {
        return gpa.dupe(u8, text);
    }

    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);

    var lines = std.mem.splitScalar(u8, text, '\n');
    var is_first_line = true;
    while (lines.next()) |raw_line| {
        var line = raw_line;
        if (line.len > 0) {
            if (line[line.len - 1] == '\r') {
                line = line[0 .. line.len - 1];
            }
        }
        if (!is_first_line) {
            try result.append(gpa, '\n');
        }
        is_first_line = false;
        try box_wrap_line(gpa, help, &result, line, width);
    }
    return result.toOwnedSlice(gpa);
}

//
// Wraps one line for `box_wrap`, appending it to `result`. The line is split into chunks of
// leading whitespace plus a word, and chunks are added to the current line while they fit, as
// commander.js does. Whitespace is every character JavaScript's `\s` matches. A chunk that
// starts a new line loses its leading whitespace.
//
pub fn box_wrap_line(
    gpa: Allocator,
    help: *const Help,
    result: *std.ArrayList(u8),
    line: []const u8,
    width: usize,
) Allocator.Error!void {
    const result_length = result.items.len;
    var line_width: usize = 0;
    var is_line_empty = true;
    var index: usize = 0;
    while (index < line.len) {
        const chunk_start = index;
        while (index < line.len) {
            const space_length = terminal_text_module.whitespace_length(line[index..]);
            if (space_length == 0) {
                break;
            }
            index += space_length;
        }
        const word_start = index;
        while (index < line.len) {
            if (terminal_text_module.whitespace_length(line[index..]) > 0) {
                break;
            }
            index += terminal_text_module.code_point_byte_length(line[index..]);
        }
        if (word_start == index) {
            break;
        }

        const chunk = line[chunk_start..index];
        const chunk_width = help.display_width(help, chunk);
        if (is_line_empty) {
            try result.appendSlice(gpa, chunk);
            line_width = chunk_width;
            is_line_empty = false;
        } else {
            if (line_width + chunk_width <= width) {
                try result.appendSlice(gpa, chunk);
                line_width += chunk_width;
            } else {
                const word = line[word_start..index];
                try result.append(gpa, '\n');
                try result.appendSlice(gpa, word);
                line_width = help.display_width(help, word);
            }
        }
    }
    assert(result.items.len >= result_length);
}

test {
    _ = @import("help.test.zig");
}
