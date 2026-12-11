---
description: Bring the Zig port up to date with the newest commander.js, then record the new base commit.
---

Upgrade this Zig port of commander.js to the newest commit of commander.js, following `docs/upgrading.md`.

1. Read `docs/upgrading.md`. Take the base commit from its "Base commit" table.
2. Clone `git@github.com:tj/commander.js.git` over SSH into `tmp/commander.js`, or fetch and fast-forward it if it is already there. Use the newest commit of its default branch as the target.
3. If the target is the base commit, report that the port is up to date and stop.
4. List the commits and changed files from the base commit to the target. Read every diff under `lib`, `docs`, `examples`, `tests` and `Readme.md`.
5. Port each change as the procedure in `docs/upgrading.md` describes: library code, tests, examples, `docs/guide.md` and the in-depth docs. Keep error messages and help text identical to commander.js. Features Zig cannot support stay out; the guide and `docs/faithfulness.md` say so.
   - A new method that returns `this` in commander.js must chain like the others: return the receiver, record a failure in the receiver's `first_error` instead of returning it, keep only the first error and do nothing once the receiver has one, so that `check_definition` and `parse` return it. Name its getter `get_<name>`, and give a field that shares its name the commander.js private name, such as `_name`.
   - Never port stand-alone executable subcommands or any change to them: `.command(nameAndArgs, description)`, `executableFile`, `.executableDir()`, `_executeSubCommand`, signal forwarding, their tests, their fixtures and the `pm` examples. They were removed from the port on purpose and stay removed. Report such commits as left out.
6. Run `zig build test --summary all`, `zig build examples` and `zig build test -Dcoverage=tmp/coverage` through `mise exec --`. Fix every failure, and add tests until the coverage run reports every line of `src/`, `examples/` and `tools/` as run.
7. Only when every check passes, update the "Base commit" table in `docs/upgrading.md` with the target's full commit hash, its commander.js version from `package.json` and its commit date.
8. Report the old and new commits, the commander.js changes ported, the changes left out and why, and the results of the checks.
