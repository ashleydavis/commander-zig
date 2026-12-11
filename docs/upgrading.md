# Upgrading the port to a newer commander.js

This library is a port of commander.js. When commander.js changes, the port is brought up to date by porting each change made since the commit it was last based on.

## Base commit

| | |
| --- | --- |
| Repository | `git@github.com:tj/commander.js.git` |
| Commit | `a5a7dc084d4d2b7932e85ca049c5204e50a2c721` |
| Version | 15.1.0 |
| Commit date | 2026-11-07 |

The port matches commander.js as it was at this commit, except for what [faithfulness.md](faithfulness.md#not-supported) lists as not supported. The upgrade command replaces the commit, version and date in this table after each upgrade. Nothing else should change them.

## Running an upgrade

In Claude Code, run `/upgrade-commander` from the root of this repository. The command follows the procedure below. A person can follow the same procedure without Claude Code.

## Procedure

1. **Get commander.js.** Clone it over SSH into `tmp/commander.js` (ignored by git), or fetch if it is already there:

   ```sh
   git clone git@github.com:tj/commander.js.git tmp/commander.js
   ```

2. **Find what changed.** List the commits and the changed files between the base commit and the newest commit on the default branch:

   ```sh
   git -C tmp/commander.js log --oneline a5a7dc084d4d2b7932e85ca049c5204e50a2c721..HEAD
   git -C tmp/commander.js diff --stat a5a7dc084d4d2b7932e85ca049c5204e50a2c721..HEAD -- lib docs examples tests Readme.md CHANGELOG.md
   ```

   When nothing under `lib`, `docs`, `examples`, `tests` or `Readme.md` changed, only update the base commit.

3. **Port each change.** Read the diff of each file and make the same change in the Zig port:

   | commander.js | Port |
   | --- | --- |
   | `lib/command.js` | `src/command.zig` |
   | `lib/option.js` | `src/option.zig`, `src/option_flags.zig`, `src/camelcase.zig` |
   | `lib/argument.js` | `src/argument.zig` |
   | `lib/help.js` | `src/help.zig`, `src/terminal_text.zig` |
   | `lib/suggestSimilar.js` | `src/suggest_similar.zig` |
   | `lib/error.js` | `src/commander_error.zig`, `src/arg_parser.zig` |
   | `tests/*.test.js` | the matching `src/*.test.zig` |
   | `tests/fixtures/*` | none: the fixtures are programs for stand-alone executable subcommands, which the port does not support |
   | `examples/*.js` | `examples/*.zig`, with the name in snake_case, listed in `build.zig` and in `examples/examples.test.zig`, with its tests in `examples/<name>.test.zig` |
   | `Readme.md` | `docs/guide.md` |
   | `docs/*.md` | the `docs/*.md` file of the same name |

   - A changed error message or help layout changes the Zig text to match exactly.
   - A new feature that Zig cannot support (such as `.storeOptionsAsProperties()`) stays out; say so in its section of [guide.md](guide.md) and in [faithfulness.md](faithfulness.md).
   - Stand-alone executable subcommands stay out, and so does every change to them: `.command(nameAndArgs, description)`, `executableFile`, `.executableDir()`, `_executeSubCommand`, its signal forwarding, its tests (such as `command.executableSubcommand.*.test.js`), its fixtures and the examples `pm`, `pm-install` and `pm-list.js`. They were removed from the port on purpose. Do not add them back. An example that declares executable subcommands only to show them in help, such as `configure-help.js`, is ported with `command` and a description, so its help is the same. See [faithfulness.md](faithfulness.md#not-supported).
   - A new public method gets its Zig form and a section in [guide.md](guide.md).
   - A new method that returns `this` in commander.js chains the same way as the others: it returns its receiver, records a failure in the receiver's `first_error` field instead of returning it, keeps only the first error and does nothing once the receiver has one. `check_definition` and `parse` then return the recorded error. A getter that shares the method's name is `get_<name>`, and a field that shares it takes the commander.js private name, such as `_name`. See [faithfulness.md](faithfulness.md#how-the-api-was-mapped-to-zig).
   - A new example gets a Zig example. A new test gets a Zig test.

4. **Check.** Every step must pass:

   ```sh
   zig build test --summary all
   zig build examples
   zig build test -Dcoverage=tmp/coverage
   ```

   The coverage run must report every line of `src/`, `examples/` and `tools/` as run. [coverage.md](coverage.md) describes it.

5. **Record the new base.** In the table above, set the commit to the commit that was ported, the version to the commander.js version in its `package.json` and the date to its commit date:

   ```sh
   git -C tmp/commander.js log -1 --format='%H %cs'
   ```
