//
// Tests for option.zig.
//

const std = @import("std");
const arg_parser_module = @import("arg_parser.zig");
const option_module = @import("option.zig");
const value_module = @import("value.zig");

const Allocator = std.mem.Allocator;
const Option = option_module.Option;
const Value = value_module.Value;

//
// Goal: an option with a short flag, a long flag and a required value is read the way the
// commander.js `Option` constructor reads it.
// Method: create `-p, --port <number>` and check every field it sets.
//
test "Option.create reads short and long flags and a required value" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "-p, --port <number>", "port to listen on");
    defer option.destroy(gpa);

    try std.testing.expectEqualStrings("-p, --port <number>", option.flags);
    try std.testing.expectEqualStrings("port to listen on", option.description);
    try std.testing.expect(option.required);
    try std.testing.expect(!option.optional);
    try std.testing.expect(!option.variadic);
    try std.testing.expect(!option.negate);
    try std.testing.expect(!option.mandatory);
    try std.testing.expect(!option.hidden);
    try std.testing.expectEqualStrings("-p", option.short.?);
    try std.testing.expectEqualStrings("--port", option.long.?);
    try std.testing.expectEqualStrings("port", option.attribute_name);
    try std.testing.expectEqualStrings("port", option.name());
    try std.testing.expectEqual(@as(?Value, null), option.default_value);
    try std.testing.expectEqual(@as(usize, 0), option.conflicts_with.items.len);
    try std.testing.expectEqual(@as(usize, 0), option.implied.items.len);
}

//
// Goal: optional and variadic values are recognised from the flags.
// Method: create an option with `[type]` and one with `<files...>`.
//
test "Option.create reads optional and variadic values" {
    const gpa = std.testing.allocator;

    const optional = try Option.create(gpa, "-c, --cheese [type]", "");
    defer optional.destroy(gpa);

    try std.testing.expect(!optional.required);
    try std.testing.expect(optional.optional);
    try std.testing.expect(!optional.variadic);

    const variadic = try Option.create(gpa, "-v, --variadic <files...>", "");
    defer variadic.destroy(gpa);

    try std.testing.expect(variadic.required);
    try std.testing.expect(variadic.variadic);
}

//
// Goal: the attribute name is the camel-cased long name, without `no-` for a negated option,
// and the short name when there is no long flag, as `attributeName()` does in commander.js.
// Method: create options with a dashed name, a negated name, a short flag only and two long
// flags, and check `negate`, `attribute_name` and `name()`.
//
test "Option.create builds the attribute name" {
    const gpa = std.testing.allocator;

    const dashed = try Option.create(gpa, "--dry-run", "");
    defer dashed.destroy(gpa);

    try std.testing.expectEqualStrings("dryRun", dashed.attribute_name);
    try std.testing.expectEqualStrings("dry-run", dashed.name());

    const negated = try Option.create(gpa, "--no-sauce", "");
    defer negated.destroy(gpa);

    try std.testing.expect(negated.negate);
    try std.testing.expectEqualStrings("sauce", negated.attribute_name);
    try std.testing.expectEqualStrings("no-sauce", negated.name());

    const negated_dashed = try Option.create(gpa, "-C, --no-cheese-sauce", "");
    defer negated_dashed.destroy(gpa);

    try std.testing.expectEqualStrings("cheeseSauce", negated_dashed.attribute_name);

    const short_only = try Option.create(gpa, "-p", "");
    defer short_only.destroy(gpa);

    try std.testing.expect(!short_only.negate);
    try std.testing.expectEqualStrings("p", short_only.attribute_name);
    try std.testing.expectEqualStrings("p", short_only.name());

    const two_long = try Option.create(gpa, "--ws, --workspace <path>", "");
    defer two_long.destroy(gpa);

    try std.testing.expectEqualStrings("--ws", two_long.short.?);
    try std.testing.expectEqualStrings("workspace", two_long.attribute_name);
}

//
// Goal: a malformed flags string is refused with the error from option_flags.zig and leaks no
// memory.
// Method: create options from strings with too many short flags and with no flags.
//
test "Option.create refuses malformed flags" {
    const gpa = std.testing.allocator;
    try std.testing.expectError(error.OptionTooManyShortFlags, Option.create(gpa, "-a, -b", ""));
    try std.testing.expectError(error.OptionNoFlags, Option.create(gpa, "sdkjhskjh", ""));
}

//
// Creates and destroys an option, for the allocation failure test.
//
fn create_and_destroy(gpa: Allocator) !void {
    const option = try Option.create(gpa, "--dry-run", "");
    defer option.destroy(gpa);

    try std.testing.expectEqualStrings("dryRun", option.attribute_name);
}

//
// Goal: a failed allocation in `create` frees the attribute name already made.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "Option.create frees its memory when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, create_and_destroy, .{});
}

//
// Goal: each setting method changes its field and returns the option so calls chain, as in the
// commander.js test option.chain.test.js.
// Method: call each method on one option, checking the returned pointer and the field.
//
test "Option setting methods chain and set their fields" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "--donate [amount]", "");
    defer option.destroy(gpa);

    try std.testing.expectEqual(option, option.default(.{
        .integer = 5,
    }, "five"));
    try std.testing.expectEqual(@as(i64, 5), option.default_value.?.integer);
    try std.testing.expectEqualStrings("five", option.default_value_description.?);

    try std.testing.expectEqual(option, option.preset(.{
        .integer = 20,
    }));
    try std.testing.expectEqual(@as(i64, 20), option.preset_arg.?.integer);

    try std.testing.expectEqual(option, option.env("DONATION"));
    try std.testing.expectEqualStrings("DONATION", option.env_var.?);

    try std.testing.expectEqual(option, option.make_option_mandatory(true));
    try std.testing.expect(option.mandatory);
    try std.testing.expectEqual(option, option.make_option_mandatory(false));
    try std.testing.expect(!option.mandatory);

    try std.testing.expectEqual(option, option.hide_help(true));
    try std.testing.expect(option.hidden);
    try std.testing.expectEqual(option, option.hide_help(false));
    try std.testing.expect(!option.hidden);

    try std.testing.expectEqual(option, option.help_group("Payment:"));
    try std.testing.expectEqualStrings("Payment:", option.help_group_heading.?);

    try std.testing.expectEqual(option, option.conflicts(gpa, &.{"free"}));
    try std.testing.expectEqual(option, option.implies(gpa, &.{
        .{
            .name = "receipt",
            .value = .{
                .boolean = true,
            },
        },
    }));
}

//
// Goal: `choices` and `arg_parser` replace each other, the later one winning, as in commander.js
// where both set `parseArg`.
// Method: set a parser then choices, then a parser again, checking the parser and the choices
// check after each.
//
test "Option.choices and Option.arg_parser replace each other" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "--size <size>", "");
    defer option.destroy(gpa);

    _ = option.arg_parser(arg_parser_module.integer);
    try std.testing.expect(option.parser != null);
    try std.testing.expect(!option.arg_choices_checked);

    const sizes = [_][]const u8{ "small", "large" };
    try std.testing.expectEqual(option, option.choices(&sizes));
    try std.testing.expect(option.parser == null);
    try std.testing.expect(option.arg_choices_checked);
    try std.testing.expectEqualStrings("large", option.arg_choices.?[1]);

    try std.testing.expectEqual(option, option.arg_parser(arg_parser_module.float));
    try std.testing.expectEqual(arg_parser_module.float.parse_fn, option.parser.?.parse_fn);
    try std.testing.expect(!option.arg_choices_checked);
}

//
// Goal: conflicting names add up over calls, as `concat` does in commander.js.
// Method: add one name and then two more, and check all three in order.
//
test "Option.conflicts adds names" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "--rgb", "");
    defer option.destroy(gpa);

    _ = option.conflicts(gpa, &.{"cmyk"});
    _ = option.conflicts(gpa, &.{ "ts", "jsx" });
    try std.testing.expectEqual(@as(usize, 3), option.conflicts_with.items.len);
    try std.testing.expectEqualStrings("cmyk", option.conflicts_with.items[0]);
    try std.testing.expectEqualStrings("ts", option.conflicts_with.items[1]);
    try std.testing.expectEqualStrings("jsx", option.conflicts_with.items[2]);
}

//
// Goal: implied values merge by name, a later value replacing an earlier one for the same name,
// as `Object.assign` does in commander.js.
// Method: imply two names, then imply one of them again with a new value and a third name, and
// check the names and values.
//
test "Option.implies merges values by name" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "--free-drink", "");
    defer option.destroy(gpa);

    _ = option.implies(gpa, &.{
        .{
            .name = "drink",
            .value = .{
                .string = "small",
            },
        },
        .{
            .name = "cup",
            .value = .{
                .boolean = true,
            },
        },
    });
    _ = option.implies(gpa, &.{
        .{
            .name = "drink",
            .value = .{
                .string = "large",
            },
        },
        .{
            .name = "straw",
            .value = .{
                .integer = 1,
            },
        },
    });
    const implied = option.implied.items;
    try std.testing.expectEqual(@as(usize, 3), implied.len);
    try std.testing.expectEqualStrings("drink", implied[0].name);
    try std.testing.expectEqualStrings("large", implied[0].value.string);
    try std.testing.expectEqualStrings("cup", implied[1].name);
    try std.testing.expectEqualStrings("straw", implied[2].name);
    try std.testing.expectEqual(@as(i64, 1), implied[2].value.integer);
}

//
// Goal: `configure` applies every setting in the config, with a parser winning over choices.
// Method: configure an option with every field set and check each field.
//
test "Option.configure applies every setting" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "-d, --drink [size]", "");
    defer option.destroy(gpa);

    option.configure(gpa, .{
        .default = .{
            .string = "medium",
        },
        .default_description = "a medium cup",
        .parser = arg_parser_module.integer,
        .preset = .{
            .string = "small",
        },
        .env = "DRINK",
        .choices = &.{ "small", "medium" },
        .conflicts = &.{"water"},
        .implies = &.{
            .{
                .name = "cup",
                .value = .{
                    .boolean = true,
                },
            },
        },
        .mandatory = true,
        .hidden = true,
        .help_group = "Drinks:",
    });
    try std.testing.expectEqualStrings("medium", option.default_value.?.string);
    try std.testing.expectEqualStrings("a medium cup", option.default_value_description.?);
    try std.testing.expect(option.parser != null);
    try std.testing.expect(!option.arg_choices_checked);
    try std.testing.expectEqualStrings("small", option.preset_arg.?.string);
    try std.testing.expectEqualStrings("DRINK", option.env_var.?);
    try std.testing.expectEqual(@as(usize, 2), option.arg_choices.?.len);
    try std.testing.expectEqualStrings("water", option.conflicts_with.items[0]);
    try std.testing.expectEqualStrings("cup", option.implied.items[0].name);
    try std.testing.expect(option.mandatory);
    try std.testing.expect(option.hidden);
    try std.testing.expectEqualStrings("Drinks:", option.help_group_heading.?);
}

//
// Goal: `configure` with only a default description sets that text and leaves every other
// setting at its default, and choices alone turn the choices check on.
// Method: configure one option with a description and choices, and another with nothing.
//
test "Option.configure with a description and no default" {
    const gpa = std.testing.allocator;

    const described = try Option.create(gpa, "--mode <mode>", "");
    defer described.destroy(gpa);

    described.configure(gpa, .{
        .default_description = "the configured mode",
        .choices = &.{ "fast", "slow" },
    });
    try std.testing.expectEqual(@as(?Value, null), described.default_value);
    try std.testing.expectEqualStrings(
        "the configured mode",
        described.default_value_description.?,
    );
    try std.testing.expect(described.arg_choices_checked);
    try std.testing.expect(described.parser == null);

    const plain = try Option.create(gpa, "--mode <mode>", "");
    defer plain.destroy(gpa);

    plain.configure(gpa, .{});
    try std.testing.expectEqual(@as(?Value, null), plain.default_value);
    try std.testing.expectEqual(@as(?[]const u8, null), plain.default_value_description);
    try std.testing.expectEqual(@as(?Value, null), plain.preset_arg);
    try std.testing.expectEqual(@as(?[]const u8, null), plain.env_var);
    try std.testing.expectEqual(@as(?[]const u8, null), plain.help_group_heading);
    try std.testing.expectEqual(@as(usize, 0), plain.conflicts_with.items.len);
    try std.testing.expect(!plain.mandatory);
    try std.testing.expect(!plain.hidden);
}

//
// Creates an option and configures conflicts and implied values, for the allocation failure
// test.
//
fn create_and_configure(gpa: Allocator) !void {
    const option = try Option.create(gpa, "--free-drink", "");
    defer option.destroy(gpa);

    option.configure(gpa, .{
        .conflicts = &.{ "pay", "card" },
        .implies = &.{
            .{
                .name = "drink",
                .value = .{
                    .string = "small",
                },
            },
        },
    });
    if (option.first_error) |err| {
        return err;
    }
    try std.testing.expectEqual(@as(usize, 2), option.conflicts_with.items.len);
    try std.testing.expectEqual(@as(usize, 1), option.implied.items.len);
}

//
// Goal: a failed allocation while adding conflicts or implied values is recorded in
// `first_error` and leaks no memory.
// Method: make each allocation fail in turn; the checker fails on any leak.
//
test "Option.configure records the error when an allocation fails" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, create_and_configure, .{});
}

//
// Goal: `is` matches either flag exactly and nothing else.
// Method: check the short flag, the long flag, the name without dashes and another flag.
//
test "Option.is matches the short and long flag" {
    const gpa = std.testing.allocator;

    const option = try Option.create(gpa, "-p, --port <number>", "");
    defer option.destroy(gpa);

    try std.testing.expect(option.is("-p"));
    try std.testing.expect(option.is("--port"));
    try std.testing.expect(!option.is("port"));
    try std.testing.expect(!option.is("-q"));

    const long_only = try Option.create(gpa, "--port", "");
    defer long_only.destroy(gpa);

    try std.testing.expect(long_only.is("--port"));
    try std.testing.expect(!long_only.is("-p"));

    const short_only = try Option.create(gpa, "-p", "");
    defer short_only.destroy(gpa);

    try std.testing.expect(short_only.is("-p"));
    try std.testing.expect(!short_only.is("--port"));
}

//
// Goal: only an option with no value that is not negated is a plain flag, as `isBoolean()` in
// commander.js.
// Method: check a plain flag, options with a required and an optional value and a negated flag.
//
test "Option.is_boolean is true only for plain flags" {
    const gpa = std.testing.allocator;
    const cases = [_]struct {
        //
        // The flags the option is created with.
        //
        flags: []const u8,

        //
        // Whether the option is expected to be a plain flag.
        //
        is_boolean: bool,
    }{
        .{
            .flags = "--debug",
            .is_boolean = true,
        },
        .{
            .flags = "--port <number>",
            .is_boolean = false,
        },
        .{
            .flags = "--cheese [type]",
            .is_boolean = false,
        },
        .{
            .flags = "--no-colour",
            .is_boolean = false,
        },
    };
    for (cases) |case| {
        const option = try Option.create(gpa, case.flags, "");
        defer option.destroy(gpa);

        try std.testing.expectEqual(case.is_boolean, option.is_boolean());
    }
}

//
// Goal: the name comes from the long flag, else from the short flag, and a lone long flag held
// as the short flag loses both dashes.
// Method: name flags with a long flag, with a short flag only and with a long flag in `short`.
//
test "name_from_flags strips the dashes" {
    try std.testing.expectEqualStrings("port", option_module.name_from_flags(.{
        .short = "-p",
        .long = "--port",
    }));
    try std.testing.expectEqualStrings("p", option_module.name_from_flags(.{
        .short = "-p",
        .long = null,
    }));
    try std.testing.expectEqualStrings("ws", option_module.name_from_flags(.{
        .short = "--ws",
        .long = null,
    }));
}

//
// Goal: a flags string is variadic only when it ends in `...>` or `...]` right after a letter,
// digit, underscore or non-ASCII character, as the commander.js `/\p{ID_Continue}\.\.\.[>\]]$/`.
// A description of custom splitting such as `<a,...>` does not count.
// Method: check strings that match and strings that fail at each step.
//
test "is_variadic_flags matches a value ending in dots" {
    try std.testing.expect(option_module.is_variadic_flags("-f <files...>"));
    try std.testing.expect(option_module.is_variadic_flags("[files...]"));
    try std.testing.expect(option_module.is_variadic_flags("<a...>"));
    try std.testing.expect(option_module.is_variadic_flags("<9...>"));
    try std.testing.expect(option_module.is_variadic_flags("<_...>"));
    try std.testing.expect(option_module.is_variadic_flags("<\xc3\xa9...>"));
    try std.testing.expect(!option_module.is_variadic_flags("..>"));
    try std.testing.expect(!option_module.is_variadic_flags("-f <files...)"));
    try std.testing.expect(!option_module.is_variadic_flags("-f <files>"));
    try std.testing.expect(!option_module.is_variadic_flags("-f <a,...>"));
    try std.testing.expect(!option_module.is_variadic_flags("-f <a ...]"));
}

//
// Goal: when an attribute has a positive and a negated option, the stored value tells which one
// set it, as `DualOptions.valueFromOption` does in commander.js: false (or the negated option's
// preset) came from the negated option and anything else from the positive one.
// Method: declare `--cheese` and `--no-cheese`, then check each value against each option, and
// again with a preset on the negated option.
//
test "is_value_from_option tells which of a dual pair set the value" {
    const gpa = std.testing.allocator;

    const positive = try Option.create(gpa, "--cheese [type]", "");
    defer positive.destroy(gpa);

    const negative = try Option.create(gpa, "--no-cheese", "");
    defer negative.destroy(gpa);

    const other = try Option.create(gpa, "--sauce", "");
    defer other.destroy(gpa);

    const options = [_]*Option{ other, positive, negative };
    const false_value: Value = .{
        .boolean = false,
    };
    const true_value: Value = .{
        .boolean = true,
    };
    try std.testing.expect(option_module.is_value_from_option(&options, false_value, negative));
    try std.testing.expect(!option_module.is_value_from_option(&options, false_value, positive));
    try std.testing.expect(option_module.is_value_from_option(&options, true_value, positive));
    try std.testing.expect(!option_module.is_value_from_option(&options, true_value, negative));

    _ = negative.preset(.{
        .string = "none",
    });
    const none_value: Value = .{
        .string = "none",
    };
    try std.testing.expect(option_module.is_value_from_option(&options, none_value, negative));
    try std.testing.expect(!option_module.is_value_from_option(&options, none_value, positive));
    try std.testing.expect(option_module.is_value_from_option(&options, false_value, positive));
}

//
// Goal: an option without a partner always counts as the source of its value.
// Method: check a positive option alone and a negated option alone with values that would
// otherwise point at the partner.
//
test "is_value_from_option is true without a dual pair" {
    const gpa = std.testing.allocator;

    const positive = try Option.create(gpa, "--cheese", "");
    defer positive.destroy(gpa);

    const negative = try Option.create(gpa, "--no-sauce", "");
    defer negative.destroy(gpa);

    const options = [_]*Option{ positive, negative };
    const false_value: Value = .{
        .boolean = false,
    };
    const true_value: Value = .{
        .boolean = true,
    };
    try std.testing.expect(option_module.is_value_from_option(&options, false_value, positive));
    try std.testing.expect(option_module.is_value_from_option(&options, true_value, negative));
}

//
// Goal: the option `--no-` is a negated option with an empty attribute name, as in commander.js.
// Method: create it and read its fields.
//
test "Option.create accepts --no- with an empty attribute name" {
    const option = try Option.create(std.testing.allocator, "--no-", "");
    defer option.destroy(std.testing.allocator);

    try std.testing.expect(option.negate);
    try std.testing.expectEqualStrings("", option.attribute_name);
}

//
// Goal: the first failed allocation is recorded in `first_error`, every setting method called
// after it does nothing and returns the option, and the methods still chain.
// Method: make `conflicts` fail to allocate, then call every setting method in one chain and
// check that none of them changed the option; then fail `implies` on a second option.
//
test "Option setting methods do nothing after a recorded error" {
    var failing: std.testing.FailingAllocator = .init(std.testing.allocator, .{
        .fail_index = 0,
    });
    const gpa = failing.allocator();

    const option = try Option.create(std.testing.allocator, "-d, --drink [size]", "");
    defer option.destroy(std.testing.allocator);

    const chained = option.conflicts(gpa, &.{"pay"})
        .default(.{
            .string = "small",
        }, "a small cup")
        .preset(.{
            .string = "large",
        })
        .implies(gpa, &.{})
        .conflicts(gpa, &.{"card"})
        .env("DRINK")
        .arg_parser(arg_parser_module.integer)
        .make_option_mandatory(true)
        .hide_help(true)
        .choices(&.{"small"})
        .help_group("Drinks:");
    try std.testing.expectEqual(option, chained);
    try std.testing.expectEqual(@as(?Allocator.Error, error.OutOfMemory), option.first_error);
    try std.testing.expectEqual(@as(usize, 0), option.conflicts_with.items.len);
    try std.testing.expectEqual(@as(?Value, null), option.default_value);
    try std.testing.expectEqual(@as(?[]const u8, null), option.default_value_description);
    try std.testing.expectEqual(@as(?Value, null), option.preset_arg);
    try std.testing.expectEqual(@as(?[]const u8, null), option.env_var);
    try std.testing.expect(option.parser == null);
    try std.testing.expect(!option.mandatory);
    try std.testing.expect(!option.hidden);
    try std.testing.expect(option.arg_choices == null);
    try std.testing.expect(option.help_group_heading == null);

    const implying = try Option.create(std.testing.allocator, "--free-drink", "");
    defer implying.destroy(std.testing.allocator);

    _ = implying.implies(gpa, &.{
        .{
            .name = "drink",
            .value = .{
                .boolean = true,
            },
        },
    });
    try std.testing.expectEqual(@as(?Allocator.Error, error.OutOfMemory), implying.first_error);
    try std.testing.expectEqual(@as(usize, 0), implying.implied.items.len);
}
