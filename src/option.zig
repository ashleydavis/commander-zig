//
// Declares one command-line option: its flags, whether it takes a value, and the settings that
// change how its value is found (default, preset, environment variable, parser, choices,
// conflicts and implied values). It is the Zig form of the commander.js `Option` class.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const camelcase_module = @import("camelcase.zig");
const option_flags_module = @import("option_flags.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const ArgParser = arg_parser_module.ArgParser;
const Value = value_module.Value;
const assert = std.debug.assert;

//
// A value an option sets on another option when it is used, such as `--free-drink` setting
// `drink` to `"small"`.
//
pub const ImpliedValue = struct {
    //
    // The attribute name of the option that is set, such as `drink`.
    //
    name: []const u8,

    //
    // The value it is set to.
    //
    value: Value,
};

//
// Settings for an option, applied when it is created. Every setting has the same meaning as the
// matching `Option` field or method, so the common case fits in one `command.option(...)` call.
//
pub const OptionConfig = struct {
    //
    // The value the option has when it is not given. Sets `default_value`.
    //
    default: ?Value = null,

    //
    // Text shown in help instead of the default value. Sets `default_value_description`.
    //
    default_description: ?[]const u8 = null,

    //
    // Converts the option-argument text to a value. Sets `parser`.
    //
    parser: ?ArgParser = null,

    //
    // The value used when the option is given without its optional value. Sets `preset_arg`.
    //
    preset: ?Value = null,

    //
    // The environment variable the value is read from when the option is not given. Sets
    // `env_var`.
    //
    env: ?[]const u8 = null,

    //
    // The only values the option accepts. Sets `arg_choices`.
    //
    choices: ?[]const []const u8 = null,

    //
    // The attribute names of options this option cannot be used with.
    //
    conflicts: []const []const u8 = &.{},

    //
    // Values this option sets on other options when it is used.
    //
    implies: []const ImpliedValue = &.{},

    //
    // Whether the option must have a value after parsing. Sets `mandatory`.
    //
    mandatory: bool = false,

    //
    // Whether the option is left out of help. Sets `hidden`.
    //
    hidden: bool = false,

    //
    // The heading the option is listed under in help. Sets `help_group_heading`.
    //
    help_group: ?[]const u8 = null,
};

//
// One option of a command. Create it with `create`, call its setting methods, which return the
// option so they chain, then hand it to `Command.add_option`, which takes ownership whether it
// accepts the option or not. `Command.option` does all three at once. Strings it holds (flags,
// description, defaults, choices) are borrowed and must outlive it.
//
pub const Option = struct {
    //
    // The flags string the option was declared with, such as `-p, --port <number>`. Help shows
    // it as written.
    //
    flags: []const u8,

    //
    // What the option does, shown in help.
    //
    description: []const u8,

    //
    // A value must follow the option when it is given: `<value>` in the flags.
    //
    required: bool,

    //
    // A value may follow the option when it is given: `[value]` in the flags.
    //
    optional: bool,

    //
    // The option takes every following argument that is not an option: `<value...>` or
    // `[value...]` in the flags.
    //
    variadic: bool,

    //
    // The option must have a value after parsing, from the command line, a default or the
    // environment. Set by `Command.required_option` or `make_option_mandatory`.
    //
    mandatory: bool = false,

    //
    // The short flag, such as `-p`, or the first of two long flags.
    //
    short: ?[]const u8,

    //
    // The long flag, such as `--port`.
    //
    long: ?[]const u8,

    //
    // The long flag starts with `--no-`, so the option sets its attribute to false.
    //
    negate: bool,

    //
    // The value the option has when it is not given.
    //
    default_value: ?Value = null,

    //
    // Text shown in help instead of the default value, for defaults that are clearer in words.
    //
    default_value_description: ?[]const u8 = null,

    //
    // The value used when the option is given without its optional value.
    //
    preset_arg: ?Value = null,

    //
    // The environment variable that gives the value when the option is not on the command line.
    // Help shows its name, and errors name it for a value from `env_value`.
    //
    env_var: ?[]const u8 = null,

    //
    // The value of `env_var`, which the program reads from its environment and sets before the
    // parse, because the library reads no environment. The parse uses it as commander.js uses the
    // variable's value: when the option is not on the command line. Null when the variable is not
    // set. The program owns the text, which must outlive the parse.
    //
    env_value: ?[]const u8 = null,

    //
    // The custom parser for the option-argument.
    //
    parser: ?ArgParser = null,

    //
    // The option is left out of help.
    //
    hidden: bool = false,

    //
    // The only values the option accepts.
    //
    arg_choices: ?[]const []const u8 = null,

    //
    // The option checks its value against `arg_choices` when parsed. `choices` turns this on and
    // `arg_parser` turns it off, which is how a later parser replaces the choices check.
    //
    arg_choices_checked: bool = false,

    //
    // The attribute names of options this option cannot be used with. Owned by the option; the
    // names are borrowed.
    //
    conflicts_with: std.ArrayList([]const u8) = .empty,

    //
    // The values this option sets on other options when it is used. Owned by the option; the
    // names and values are borrowed.
    //
    implied: std.ArrayList(ImpliedValue) = .empty,

    //
    // The heading the option is listed under in help. Null lists it under "Options:".
    //
    help_group_heading: ?[]const u8 = null,

    //
    // The key the option's value is stored under: the camel-cased long name without `no-`, such
    // as `dryRun` for `--dry-run` and `sauce` for `--no-sauce`. Owned by the option.
    //
    attribute_name: []u8,

    //
    // The first error a setting method of this option found, or null when there was none. The
    // methods return the option so calls chain, so they record the error here instead of
    // returning it, and every later setting method does nothing. `Command.add_option` refuses an
    // option that has one, and `Command.check_definition` and `Command.parse` return it for an
    // option already added.
    //
    first_error: ?Allocator.Error = null,

    //
    // Makes an option from its flags and description, on the heap so commands can keep a stable
    // pointer to it. Returns the option, owned by the caller until handed to a command; free it
    // with `destroy`. Fails when the flags string is malformed.
    //
    pub fn create(
        gpa: Allocator,
        flags: []const u8,
        description: []const u8,
    ) (Allocator.Error || option_flags_module.OptionFlagsError)!*Option {
        const option_flags = try option_flags_module.split_option_flags(flags);
        assert(option_flags.short != null or option_flags.long != null);

        var negate = false;
        if (option_flags.long) |long| {
            negate = std.mem.startsWith(u8, long, "--no-");
        }

        const option_name = name_from_flags(option_flags);
        var attribute_source = option_name;
        if (negate) {
            attribute_source = option_name["no-".len..];
        }
        const attribute_name = try camelcase_module.camelcase(gpa, attribute_source);
        errdefer gpa.free(attribute_name);

        const option = try gpa.create(Option);
        option.* = .{
            .flags = flags,
            .description = description,
            .required = std.mem.indexOfScalar(u8, flags, '<') != null,
            .optional = std.mem.indexOfScalar(u8, flags, '[') != null,
            .variadic = is_variadic_flags(flags),
            .short = option_flags.short,
            .long = option_flags.long,
            .negate = negate,
            .attribute_name = attribute_name,
        };
        return option;
    }

    //
    // Frees an option made by `create`, with its lists. A command destroys the options it owns.
    //
    pub fn destroy(option: *Option, gpa: Allocator) void {
        option.conflicts_with.deinit(gpa);
        option.implied.deinit(gpa);
        gpa.free(option.attribute_name);
        gpa.destroy(option);
    }

    //
    // Applies every setting in `config` to the option. `Command.option` and
    // `Command.required_option` use it so a whole option is declared in one call. A failure to
    // allocate is recorded in `first_error`.
    //
    pub fn configure(option: *Option, gpa: Allocator, config: OptionConfig) void {
        if (config.default) |default_value| {
            _ = option.default(default_value, config.default_description);
        } else {
            option.default_value_description = config.default_description;
        }
        if (config.choices) |choices_values| {
            _ = option.choices(choices_values);
        }
        if (config.parser) |parser| {
            _ = option.arg_parser(parser);
        }
        if (config.preset) |preset_value| {
            _ = option.preset(preset_value);
        }
        if (config.env) |env_name| {
            _ = option.env(env_name);
        }
        _ = option.conflicts(gpa, config.conflicts);
        _ = option.implies(gpa, config.implies);
        _ = option.make_option_mandatory(config.mandatory);
        _ = option.hide_help(config.hidden);
        if (config.help_group) |heading| {
            _ = option.help_group(heading);
        }
    }

    //
    // Sets the value the option has when it is not given, and optionally the text help shows for
    // it. Returns the option so settings can be chained.
    //
    pub fn default(option: *Option, value: Value, description: ?[]const u8) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.default_value = value;
        option.default_value_description = description;
        return option;
    }

    //
    // Sets the value used when the option is given without its optional value, such as
    // `--donate` meaning `--donate 20`. Returns the option.
    //
    pub fn preset(option: *Option, value: Value) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.preset_arg = value;
        return option;
    }

    //
    // Adds the attribute names of options this option cannot be used with. The names are
    // borrowed. Returns the option; a failure to allocate is recorded in `first_error`.
    //
    pub fn conflicts(option: *Option, gpa: Allocator, names: []const []const u8) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.conflicts_with.appendSlice(gpa, names) catch |err| {
            option.first_error = err;
        };
        return option;
    }

    //
    // Adds values this option sets on other options when it is used, unless the user gave those
    // options too. A later value for the same name replaces the earlier one, as `Object.assign`
    // does in commander.js. Returns the option; a failure to allocate is recorded in
    // `first_error`, and the values before the one that failed stay added.
    //
    pub fn implies(option: *Option, gpa: Allocator, values: []const ImpliedValue) *Option {
        if (option.first_error != null) {
            return option;
        }
        for (values) |implied_value| {
            var is_replaced = false;
            for (option.implied.items) |*existing| {
                if (std.mem.eql(u8, existing.name, implied_value.name)) {
                    existing.value = implied_value.value;
                    is_replaced = true;
                }
            }
            if (!is_replaced) {
                option.implied.append(gpa, implied_value) catch |err| {
                    option.first_error = err;
                    return option;
                };
            }
        }
        return option;
    }

    //
    // Sets the environment variable that gives the option's value when it is not on the command
    // line. The program reads it and sets `env_value`. Returns the option.
    //
    pub fn env(option: *Option, variable_name: []const u8) *Option {
        assert(variable_name.len > 0);
        if (option.first_error != null) {
            return option;
        }
        option.env_var = variable_name;
        return option;
    }

    //
    // Sets the custom parser for the option-argument. It replaces the check `choices` adds, as
    // in commander.js. Returns the option.
    //
    pub fn arg_parser(option: *Option, parser: ArgParser) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.parser = parser;
        option.arg_choices_checked = false;
        return option;
    }

    //
    // Sets whether the option must have a value after parsing. Returns the option.
    //
    pub fn make_option_mandatory(option: *Option, mandatory: bool) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.mandatory = mandatory;
        return option;
    }

    //
    // Sets whether the option is left out of help. Returns the option.
    //
    pub fn hide_help(option: *Option, hide: bool) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.hidden = hide;
        return option;
    }

    //
    // Limits the option to `values`, rejecting anything else with "Allowed choices are ...".
    // The values are borrowed. It replaces a parser set earlier, as in commander.js. Returns the
    // option.
    //
    pub fn choices(option: *Option, values: []const []const u8) *Option {
        assert(values.len > 0);
        if (option.first_error != null) {
            return option;
        }
        option.arg_choices = values;
        option.parser = null;
        option.arg_choices_checked = true;
        return option;
    }

    //
    // Sets the heading the option is listed under in help. Returns the option.
    //
    pub fn help_group(option: *Option, heading: []const u8) *Option {
        if (option.first_error != null) {
            return option;
        }
        option.help_group_heading = heading;
        return option;
    }

    //
    // Returns the option's name: the long flag without its dashes, or the short flag without its
    // dash when there is no long flag. The name is how errors and the help option refer to it.
    //
    pub fn name(option: *const Option) []const u8 {
        return name_from_flags(.{
            .short = option.short,
            .long = option.long,
        });
    }

    //
    // Returns whether `arg` is one of the option's flags, so the parser can match a command-line
    // word to its option.
    //
    pub fn is(option: *const Option, arg: []const u8) bool {
        if (option.short) |short| {
            if (std.mem.eql(u8, short, arg)) {
                return true;
            }
        }
        if (option.long) |long| {
            if (std.mem.eql(u8, long, arg)) {
                return true;
            }
        }
        return false;
    }

    //
    // Returns whether the option is a plain flag: it takes no value and is not negated. A plain
    // flag stores true when given.
    //
    pub fn is_boolean(option: *const Option) bool {
        if (option.required) {
            return false;
        }
        if (option.optional) {
            return false;
        }
        return !option.negate;
    }
};

//
// Returns the name for an option's flags: the long flag without `--`, or the short flag without
// `-`. `Option.name` and `Option.create` share it.
//
pub fn name_from_flags(option_flags: option_flags_module.OptionFlags) []const u8 {
    if (option_flags.long) |long| {
        assert(long.len > 2);
        return long[2..];
    }
    const short = option_flags.short.?;
    assert(short.len > 1);
    if (std.mem.startsWith(u8, short, "--")) {
        return short[2..];
    }
    return short[1..];
}

//
// Returns whether a flags string declares a variadic value: it ends in `...>` or `...]` right
// after a letter, digit or underscore. A description of custom splitting such as `<a,...>` does
// not count, matching the commander.js test.
//
pub fn is_variadic_flags(flags: []const u8) bool {
    if (flags.len < 5) {
        return false;
    }
    const last = flags[flags.len - 1];
    if (last != '>') {
        if (last != ']') {
            return false;
        }
    }
    if (!std.mem.eql(u8, flags[flags.len - 4 .. flags.len - 1], "...")) {
        return false;
    }
    const before = flags[flags.len - 5];
    if (std.ascii.isAlphanumeric(before)) {
        return true;
    }
    if (before == '_') {
        return true;
    }
    return before >= 0x80;
}

//
// Returns whether the stored `value` for `option` came from that option rather than from its
// negated or positive partner. It applies when a program declares both `--cheese` and
// `--no-cheese`, which share one attribute; the value is compared with what the negated option
// would store. This is the commander.js `DualOptions.valueFromOption`.
//
pub fn is_value_from_option(options: []const *Option, value: Value, option: *const Option) bool {
    var negative_option: ?*const Option = null;
    var has_positive_option = false;
    for (options) |candidate| {
        if (!std.mem.eql(u8, candidate.attribute_name, option.attribute_name)) {
            continue;
        }
        if (candidate.negate) {
            negative_option = candidate;
        } else {
            has_positive_option = true;
        }
    }
    const negative = negative_option orelse {
        return true;
    };
    if (!has_positive_option) {
        return true;
    }
    var negative_value: Value = .{
        .boolean = false,
    };
    if (negative.preset_arg) |preset_value| {
        negative_value = preset_value;
    }
    return option.negate == value_module.are_values_equal(negative_value, value);
}

test {
    _ = @import("option.test.zig");
}
