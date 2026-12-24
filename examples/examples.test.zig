//
// Runs the tests of every example: references each example, whose test block imports its own
// test file. build.zig makes this file the root of the examples' test binary.
//

test {
    _ = @import("action_this.zig");
    _ = @import("alias.zig");
    _ = @import("argument.zig");
    _ = @import("arguments_custom_processing.zig");
    _ = @import("arguments_extra.zig");
    _ = @import("color_help.zig");
    _ = @import("color_help_replacement.zig");
    _ = @import("configure_help.zig");
    _ = @import("configure_output.zig");
    _ = @import("custom_command_class.zig");
    _ = @import("custom_help_description.zig");
    _ = @import("custom_help_text.zig");
    _ = @import("custom_help_text_all.zig");
    _ = @import("custom_version.zig");
    _ = @import("default_command.zig");
    _ = @import("deploy.zig");
    _ = @import("description.zig");
    _ = @import("display_error.zig");
    _ = @import("global_options_added.zig");
    _ = @import("global_options_nested.zig");
    _ = @import("help_centered.zig");
    _ = @import("help_groups.zig");
    _ = @import("help_subcommands_usage.zig");
    _ = @import("hook.zig");
    _ = @import("man_style_help.zig");
    _ = @import("nested_commands.zig");
    _ = @import("option_env.zig");
    _ = @import("options_boolean_or_value.zig");
    _ = @import("options_choices.zig");
    _ = @import("options_common.zig");
    _ = @import("options_conflicts.zig");
    _ = @import("options_custom_processing.zig");
    _ = @import("options_defaults.zig");
    _ = @import("options_env.zig");
    _ = @import("options_extra.zig");
    _ = @import("options_implies.zig");
    _ = @import("options_negatable.zig");
    _ = @import("options_required.zig");
    _ = @import("options_variadic.zig");
    _ = @import("output_color.zig");
    _ = @import("pass_through_options.zig");
    _ = @import("pizza.zig");
    _ = @import("positional_options.zig");
    _ = @import("split.zig");
    _ = @import("string_util.zig");
    _ = @import("thank.zig");
}
