# Help in Depth

The built-in help is formatted using `commander.Help`, which the command keeps in its `help_configuration` field. You can configure the help behaviour by passing a `Help` with its data fields set and its function fields replaced to `configure_help`, which is the Zig form of `.configureHelp()`, or by setting the command's `help_factory`, which is the Zig form of overriding `.createHelp()` with a `Help` subclass. `configure_help` replaces the whole configuration, as `.configureHelp()` does. To change one field, assign it through `get_configure_help()`, such as `program.get_configure_help().sort_options = true;`.

Example file: [configure_help.zig](../examples/configure_help.zig)

```zig
_ = program.configure_help(.{
    .sort_subcommands = true,
    .subcommand_term = subcommand_name_only, // Just show the name, instead of short usage.
});
```

- [Help in Depth](#help-in-depth)
  - [Data Properties](#data-properties)
  - [Stringify and Style](#stringify-and-style)
  - [Layout](#layout)

## Data Properties

The data properties are fields of `Help`:

- `help_width`: specify the wrap width, useful for unit tests
- `min_width_to_wrap`: specify required width to allow wrapping (default 40)
- `show_global_options`: show a section with the global options from the parent command(s)
- `sort_subcommands`: sort the subcommands alphabetically
- `sort_options`: sort the options alphabetically
- `context`: a pointer for the data your replacement functions read, as a `Help` subclass keeps its own properties

A subcommand copies the help configuration from its parent when it is created, so configure it on the program before adding subcommands.

Example files:
- [configure_help.zig](../examples/configure_help.zig)
- [global_options_nested.zig](../examples/global_options_nested.zig)

## Stringify and Style

`Help` has narrowly focused function fields to allow customising the displayed help. Each field holds the commander.js default, the public function of the same name in `commander.help`, until you replace it. A replacement gets the `Help` it was called on, in place of `this`, and can call the default it replaces, as a subclass calls `super`.

The stringify functions take a `Command`, `Option` or `Argument` and produce a string, owned by the caller. For example you could change the way subcommands are listed:

```zig
fn subcommand_name_only(
    gpa: std.mem.Allocator,
    help: *const commander.Help,
    command: *commander.Command,
) anyerror![]u8 {
    _ = help;
    return gpa.dupe(u8, command.get_name()); // just show the name instead of usage
}

_ = program.configure_help(.{
    .subcommand_term = subcommand_name_only,
});
```

The style functions take just a string. For example to make the titles bold:

```zig
fn bold_title(gpa: std.mem.Allocator, help: *const commander.Help, text: []const u8) anyerror![]u8 {
    _ = help;
    return std.fmt.allocPrint(gpa, "\x1b[1m{s}\x1b[22m", .{text});
}

_ = program.configure_help(.{
    .style_title = bold_title,
});
```

The program decides when help shows colour, in the `color` field of the command's `output`: `.never`, `.always`, or `.when_terminal`. The library reads no environment, so respecting `NO_COLOR`, `FORCE_COLOR` and `CLICOLOR_FORCE` is the program's job. [output_color.zig](../examples/output_color.zig) does it as commander.js does. `commander.read_terminal_output(init.io, &program.output)` records whether the program's standard output and error output are terminals, which `.when_terminal` reads, and their widths. The style functions always get called and color is stripped afterwards if needed using the `strip_color` field of the command's `output`.

This annotated help output shows where the stringify and style functions are used. The first output is for a program with subcommands, and the second output is for a subcommand with arguments.

```text
Usage: color-help [options] [command]
<-1--> <-------------2-------------->
       <---a----> <---b---> <---c--->

program description
<--------3-------->

Options:
<--1--->
  -h, --help                  display help for command
  <---4---->                  <---------5------------>

Commands:
<---1--->
  print [options] <files...>  print files
  <-----------6------------>  <----7---->
  <-c-> <---b---> <---d---->
  help [command]              display help for command
```

|  | stringify(object) | style(string) | default style |
| - | - | - | - |
| 1 | | `style_title` | |
| 2 | `command_usage` | `style_usage` | a, b, c, d |
| 3 | `command_description` | `style_command_description` | `style_description_text` |
| 4 | `option_term` | `style_option_term` | `style_option_text` |
| 5 | `option_description` | `style_option_description` | `style_description_text` |
| 6 | `subcommand_term` | `style_subcommand_term` | b, c, d |
| 7 | `subcommand_description` | `style_subcommand_description` | `style_description_text` |
| 8 | `argument_term` | `style_argument_term` | `style_argument_text` |
| 9 | `argument_description` | `style_argument_description` | `style_description_text` |
| a | | `style_command_text` | |
| b | | `style_option_text` | |
| c | | `style_subcommand_text` | |
| d | | `style_argument_text` | |

```text
Usage: color-help print [options] <files...>
<-1--> <---------------2------------------->
       <---a----> <-a-> <---b---> <---d---->

Arguments:
<---1---->
  files           files to queue for printing
  <-8->           <------------9------------>
...
```

Color example files:

- [color_help.zig](../examples/color_help.zig)
- [color_help_replacement.zig](../examples/color_help_replacement.zig)

Stringify example files (`subcommand_term`):

- [help_subcommands_usage.zig](../examples/help_subcommands_usage.zig)
- [configure_help.zig](../examples/configure_help.zig)

## Layout

Utility functions which control the layout include `pad_width`, `box_wrap`, and `format_item`. Replace them to change the layout, or to use an alternative implementation.

Example files:

- `format_item`: [help_centered.zig](../examples/help_centered.zig)
- `format_item`: [man_style_help.zig](../examples/man_style_help.zig)
- `box_wrap`: [color_help_replacement.zig](../examples/color_help_replacement.zig)
