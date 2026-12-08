# Changelog

## v1.3.0 (2026-12-08)

### Added

- `config :cucumber, case_template: MyAppWeb.FeatureCase` (or the `:case_template` option of `Cucumber.compile_features!/1`) makes generated feature modules `use` that case template, with the feature's `async` flag, instead of `ExUnit.Case`. The template's `setup` callbacks and its `test` macro apply to every scenario; step definition modules still import what they use. A replacement `test` must be `test/3`, and replaces ExUnit's once ExUnit's `test/3` is no longer imported, e.g. with `import ExUnit.Case, except: [test: 3]` (a library's `use` may already do this). Before-scenario hooks run inside the test, after the template's `setup` callbacks. With retries, the template's `setup` and `test` wrapper run once around all attempts, so put per-attempt setup in `before_scenario` hooks.
- Add `around_step` hooks for tools that need to run a Gherkin step inside a trace or report.

### Changed

- The optional Igniter dependency accepts any 0.x release from 0.8.0 (`~> 0.8`, previously `~> 0.8.3`). Projects that resolve Igniter 0.9 can now depend on Cucumber, and later 0.x releases no longer need a Cucumber release first.

### Fixed

- Generated tests register at their scenario's line instead of line 0, so ExUnit's failure output and the test's `:line` tag point at the scenario (`feature:4` rather than `feature:0`). Outline rows share the outline's line.

## v1.2.0 (2026-11-24)

### Fixed

- Separate calls to `Cucumber.compile_features!/1` in one run now reject overlapping generated test module names. Previously ExUnit could run the second file twice and report success while skipping the first.
- Discovery registers every step-definition module in a matching file, including modules after the first definition. Conflicting definitions in previously ignored modules now participate in duplicate and ambiguous step checks.
- Before hooks merge `{:ok, map}` into the existing context, as documented. This preserves earlier setup, scenario metadata, and attachment attribution when a hook returns a partial map. Omitting a key from the returned map keeps its previous value.
- Hooks match tags from the Gherkin source. Use `context.feature_tags` for feature-level tags and `context.scenario_tags` for scenario, rule, outline, and Examples tags. Generated ExUnit filter tags such as `:cucumber` only select hooks when explicitly authored.
- With Cucumber Messages enabled, scenarios no longer go missing from the stream when `Cucumber.compile_features!/1` is called from a test file (#71). ExUnit starts an `@async` feature as soon as its module is defined, and messages only turned on after every feature was compiled, so the first features' scenarios could run unrecorded. Messages now turn on before any feature module is defined.
- Calling `Cucumber.compile_features!/1` more than once in a run preserves earlier attachments and adds features to the same Cucumber Messages stream with run-unique ids (#71). Calls with the same ordered `before_all` and `after_all` hook lists share one setup. Each distinct group runs teardown with its own setup context. A step definition, hook or parameter type that several calls share is listed once. Envelopes for a call made after scenarios started land after `testRunStarted`.

### Changed

- Compiled feature modules share their registry and hooks for the duration of the Cucumber run. Mix’s `--repeat-until-failure` reuses the compiled modules with fresh hook setup and Messages on each repetition. After the final suite teardown, call `Cucumber.compile_features!/1` again before rerunning a feature. An explicit ExUnit rerun of an expired module now fails with that instruction.
- Errors raised by the runner store `{status, step}` pairs in `StepError.step_history`, omitting the scenario context from each entry. Only the final occurrence of a repeated step is labeled failed. Existing error constructors still accept history entries with context.
- Test cases select step hooks once. Pickle steps and scenario hooks now share the same Cucumber Messages start and finish handling, including attachment attribution and crash reporting.
- Each compile call expands its pickles once. Static Cucumber Messages IDs have a per-call prefix so other compile calls and running scenarios can allocate IDs concurrently.
- The Cucumber Messages stream is built by a pure message recorder that `Cucumber.RunCoordinator` holds. The undocumented (`@doc false`) `Cucumber.RunCoordinator.record_message/1` replaces `message_context/0`, `take_message_ids/1`, `emit_runtime/1`, `finish_test_case/3` and `skip_unfinished_steps/3`.
- Undocumented (`@doc false`) run coordination functions changed: `Cucumber.RunCoordinator.configure_messages/1` takes each call's static envelopes grouped by kind, and the new `start_or_join/0` and `end_run/0` manage a run that spans several `compile_features!/1` calls.

## v1.1.1 (2026-10-25)

### Fixed

- With Cucumber Messages enabled, a custom parameter type's `transform` no longer runs an extra time for every step when the scenario starts, before its hooks and for steps that never run. A transform now runs only when its step does, once per attempt, and one that raises fails that step (reported as a failed test step) rather than the scenario before anything ran.
- A step that matches more than one definition always fails with `Cucumber.AmbiguousStepError`. Matching it used to run the parameter type transforms of every definition it matched, so a transform that raised surfaced as that error instead of the ambiguity. Its transforms no longer run.

### Changed

- Undocumented (`@doc false`) hook and Cucumber Messages functions changed shape:
  - `Cucumber.Hooks.run_before_hooks/3` and `run_after_hooks/3` take the scenario's hooks already selected by tag, instead of every hook plus the scenario's tags (`run_before_hooks/4`, `run_after_hooks/4`). Their around-callback now receives the hook's test step and the function that runs it, `(hook_step, fun)`, instead of `(index, name, fun)`, and the `Cucumber.Hooks.around` type is no longer documented.
  - `Cucumber.Hooks.before_scenario_hooks/2` and `after_scenario_hooks/2` are removed.
  - `Cucumber.Messages.Emitter.open_test_case/1` takes the scenario's test case instead of `open_test_case/2`; `hook_around/1` no longer takes a hook kind (was `hook_around/2`); `step_message/2` takes a test step instead of a test step id; and `step_id/2` is removed.

## v1.1.0 (2026-10-14)

### Behavior changes

These follow the reference Gherkin parser or fix silent misbehavior, but can change what an existing suite sees:

- Empty data table and Examples cells now keep their column as `""`, in both `.feature` and `.feature.md` files (#54). Previously they were dropped, which shifted later cells left; a row like `| Doritos |  | 9 oz |` now parses as `["Doritos", "", "9 oz"]` instead of `["Doritos", "9 oz"]`, so step code that matched on row length may need updating.
- A table row whose cell count differs from its table's first row now raises `Gherkin.ParseError` at that row, as the reference Gherkin parser does. Previously the row's values were silently lost or misplaced when zipped against the header.
- Text after the last `|` of an unterminated table row (`| a | b`) is no longer read as a cell, matching the reference parser.
- Table cells support the reference Gherkin escapes in both `.feature` and `.feature.md` files: `\|` is a literal pipe, `\\` a backslash and `\n` a newline. Previously `\|` split the cell in two, so a row containing one now has the cell count its header expects instead of failing the row-width check. Any other backslash is kept as written.
- `.feature` parse errors read naturally and point at the right place. A line the parser cannot read now says `Expected a step, table row, doc string, tag, comment or keyword line` instead of `Expected Unexpected content; parser stopped before end of file`, and a file with no feature says `Expected feature` instead of `Expected expected feature`. The column is now 1-based at the start of the line's content rather than a byte offset, and `Near:` quotes only that line.
- `Cucumber.Discovery`, `Cucumber.Runtime`, and `Cucumber.Compiler` are now internal (`@moduledoc false`); see `docs/adr/0001-pipeline-modules-are-internal.md`. Code that read `DiscoveryResult.step_registry` as a map of `{:expression, source}` / `{:regex, {source, opts}}` keys must use `Cucumber.StepRegistry` instead, and `DiscoveryResult.parameter_types` is gone (use `StepRegistry.parameter_types/1`).
- `Cucumber.AmbiguousStepError` lists matching definitions in definition order (file, then line) rather than alphabetically by pattern.

### Added

- **Step matching moved into `Cucumber.StepRegistry`.** The registry is built once from step definition and parameter type modules (`StepRegistry.new/2`) and answers `StepRegistry.match/2` with `{:ok, definition, args}`, `:undefined`, or `{:ambiguous, matches}`. Every pattern now compiles once when the registry is built instead of on each match.
- `Gherkin.ParseError` names the feature file it came from. Errors raised while discovering or compiling features (anything parsed with `Gherkin.Parser.parse/2`) set the new `file` field and lead with `path:line:column`, e.g. `Gherkin parse error at test/features/checkout.feature:6:7:`, for `.feature` and `.feature.md` files alike. `Gherkin.Parser.parse/1` has no path and keeps the `line N, column N` form.

### Changed

- Upgrade the emitted Messages protocol to 34.2.1 and the pinned Cucumber Compatibility Kit to 31.0.0, with 43 of 49 samples approved. The new `data-tables-doc-strings` sample is excluded: a step carrying both a data table and a doc string is not yet supported.
- `Cucumber.Expression.compile/2` no longer caches compiled expressions in `:persistent_term`.
- Refresh Mix dependencies and the Elixir/Erlang and GitHub Actions toolchains.

### Deprecated

These keep working in 1.x and will be removed in 2.0:

- `Cucumber.Messages.step_definition/3` (registry key + source reference). Use `step_definition/2`, which takes a `Cucumber.StepRegistry.Definition`.
- `Cucumber.Messages.Emitter.configure/6`. Its `parameter_types` argument is now ignored, because the step registry carries the parameter types. Enable messages with `config :cucumber, messages: path`. `Cucumber.Messages.Emitter` will become internal in 2.0.

### Bug Fixes

- Regex step definitions with flags (e.g. `~r/.../i`) no longer crash when a step matches them on Elixir versions where `Regex.opts/1` returns a list.
- Attaching from a `before_all` hook (`Cucumber.attach/4`, `Cucumber.log/2`, `Cucumber.link/2`) no longer deadlocks the run coordinator and fails every scenario (#57). `before_all` hooks now run in the calling test process; the coordinator still guarantees they run exactly once per run, and concurrent `@async` features wait for the first caller's result. The attachment is recorded with no phase.
- A `.feature` file that starts with blank lines now reports its true line numbers everywhere they surface — error `file:line` links, the `scenario_line` tag, failure stack frames, and Cucumber Messages locations. Previously the parser stripped leading newlines before parsing, shifting every line up by the number of leading blank lines and disagreeing with the `.feature.md` parser (#58).
- Attachments from `before_all` and `after_all` hooks now appear in the Cucumber Messages stream as `attachment` envelopes carrying the hook's `testRunHookStartedId`, between its `testRunHookStarted` and `testRunHookFinished` envelopes (#59). Previously they were emitted with no reference at all. The CCK `global-hooks-attachments` sample is now approved.

## v1.0.0 (2026-07-02)

This release completes the Cucumber Compatibility Kit roadmap (#17–#29) and marks 1.0. Cucumber for Elixir is now CCK compliant: the official [CCK](https://github.com/cucumber/compatibility-kit) runs as an approval suite in this repo, comparing the Cucumber Messages we emit against the reference implementation's output. Full documentation for every feature below lives in the [guides](https://hexdocs.pm/cucumber).

### Breaking and behavior changes

- **The scenario lifecycle now runs entirely inside the test body.** Before hooks, background steps, scenario steps, and after hooks all run in the test process — no longer split across ExUnit `setup` and `on_exit`. A failing background step is reported as a normal in-test failure (previously a setup failure), and after hooks run on pass and fail alike.
- **A scenario with no steps of its own no longer runs the background** (matches the reference compiler; previously background steps ran anyway).
- The compiler now generates one ExUnit test per pickle. `Cucumber.Compiler.expand_feature/1` and `expand_all_scenarios/1` are removed — use `Gherkin.Pickles.compile/2` — and the dormant `Gherkin.Scenario.rule` field is gone.
- The generated per-module `step/2` dispatcher is removed; dispatch happens once, in `Cucumber.Runtime`, via the step registry. Registry keys are now `{:expression, source}` / `{:regex, {source, opts}}` tuples (**breaking** for code reading `DiscoveryResult.step_registry` directly).
- Hook internals changed shape: hook tuples are now `{type, tag, name, {module, function}}`, `Cucumber.Hooks.run_before_hooks`/`run_after_hooks` take an optional around-callback and return `{:error, reason, hook_name}` on failure, and `Cucumber.RunCoordinator.record_attachment/2` takes a message reference.
- A `.feature` and `.feature.md` file that would generate the same test module now fail compilation with a clear error (previously the second silently redefined the first).

### New Features

- **Cucumber Messages** (#28). Setting `config :cucumber, messages: "cucumber-messages.ndjson"` writes a complete [Cucumber Messages](https://github.com/cucumber/messages) NDJSON stream for the run — sources, Gherkin documents, pickles, step definitions, hooks, and the full test-case/test-step lifecycle with statuses, durations, retry attempts, and attachments. Without the config nothing is emitted and the runtime path is unchanged. Known deltas from the reference stream are documented in `Cucumber.Messages`.
- **Markdown feature files** (#29). `*.feature.md` files ([Markdown with Gherkin](https://github.com/cucumber/gherkin/blob/main/MARKDOWN_WITH_GHERKIN.md)) are discovered alongside `*.feature`: keyword headings, bullet-list steps, fenced-code docstrings, indented tables, code-span tags — everything else is prose. Error locations and message locations reference the Markdown source lines.
- **Retry** (#26). Retry failing scenarios with `config :cucumber, retry: n`, overridable per scenario/examples/outline/rule/feature with `@retry-n` tags (most specific wins; `@retry-0` exempts). Each attempt re-runs the full lifecycle with a fresh context (`context.retry_attempt`); undefined, ambiguous, and pending scenarios never retry.
- **Attachments** (#25). `Cucumber.attach/4` (plus `Cucumber.log/2` and `Cucumber.link/2`) attaches data to the current step or hook from any step definition or hook. Failing steps list their scenario's attachments; with messages enabled each attachment is emitted as an `attachment` envelope.
- **Run-level, step-level, and named hooks** (#27). `before_all`/`after_all` run once per test run (lazily, `@async`-safe, with the `before_all` context merged into every scenario); `before_step`/`after_step` bracket every step, with `after_step` seeing the step's status; any hook takes `name:`, which shows up in failure output and lifts the one-hook-per-kind-per-module limit.
- **Pending and skipped step results** (#21). Steps and before hooks can return `:pending`/`{:pending, message}` — halts the scenario and fails it with `Cucumber.PendingStepError` — or `:skipped`/`{:skipped, reason}` — halts without failing (ExUnit has no runtime-skip API, so the summary counts it as passed). After hooks still run in both cases.
- **Custom parameter types** (#23). Register domain types in support files with `use Cucumber.ParameterTypes` and `parameter_type :flight, regexp: ~r/.../, transform: fn ... end`, then use `{flight}` in step patterns like any built-in.
- **Regular expression step definitions** (#24). The `step` macro accepts `~r//` regexes alongside cucumber expressions; the regex must match the entire step text, and captures arrive in `context.args` as strings.
- **The Rule keyword** (#19). Rules group scenarios with their own description, tags, and `Background:` (run order: feature background → rule background → steps); `Example:` is accepted as a synonym for `Scenario:`.
- **Backtick docstrings and media types** (#18). ` ``` ` works as an alternative docstring delimiter, and an optional media type after the opening delimiter (e.g. ` ```json `) is available as `context.docstring_media_type`.
- **Section descriptions** (#17). Free-form description text after `Background:`, `Scenario:`, `Scenario Outline:`, and `Examples:` headers now parses (previously a parse error) and is captured on the structs, as is the feature-level description.

### Bug Fixes

- **Ambiguous steps are now detected** (#20). A step matching more than one definition previously executed an arbitrary first match and passed silently; it now raises `Cucumber.AmbiguousStepError` listing every matching pattern with its `file:line`.
- **Step failure stack traces point at the feature file** (#22). The first frame of a failing step's trace is now `feature_file:step_line`, followed by the step definition; internal runtime frames are filtered out.
- The parser no longer hangs on a feature file that ends in description text.
- `Cucumber.Hooks.collect_hooks/1` now finds hook modules compiled into the application but not yet loaded (previously they were silently dropped).
- Running discovery more than once in the same VM no longer crashes on already-loaded step files or silently drops hooks and parameter types — `Cucumber.Discovery` now caches each file's modules for the passes where `Code.require_file/1` returns `nil`. A step or support file loaded by something other than discovery (where the modules are unknowable) now raises a clear error instead of yielding an empty registry.
- `context.docstring_media_type` now substitutes scenario outline placeholders, like the docstring content does.

### Improvements

- The emitted `gherkinDocument` carries source comments, per-tag source lines, and docstring delimiter styles (new parser fields; published struct shapes unchanged), and step statuses follow CCK semantics — e.g. unexecuted steps after a failure report `UNDEFINED`/`AMBIGUOUS` when they'd have been, rather than blanket `SKIPPED`.
- Generated feature modules no longer embed the step registry and hook list in their AST; both live in `:persistent_term` under per-compilation keys.
- New `Cucumber.BehaviorCase` test harness (repo-internal) makes failing, pending, undefined, and ambiguous scenarios assertable in the test suite, backed by vendored CCK fixtures.
- Bumped Credo to 1.7.19 for Elixir 1.20 compatibility.

## v0.9.1 (2026-05-12)

### Bug Fixes

- **Gherkin parser: comment lines no longer drop scenarios.** Previously, a `# …` line between Background and the first Scenario, between scenarios, between steps, or between a tag and the following `Scenario:` / `Examples:` keyword caused **scenarios in the file to be silently dropped**, with no error raised. The parser now recognizes `#`-prefixed lines as skippable wherever blank lines are valid (including interspersed within tag groups). Comments inside docstrings remain content (unchanged); comments inside data tables and trailing inline comments are still not supported.
- **Parser no longer silently truncates on partial parses.** `Gherkin.Parser.parse/1` used to return a partial feature when the parser stopped before end of file — masking exactly the kind of bug above. It now raises `Gherkin.ParseError` if any non-whitespace content remains unconsumed.

### Improvements

- **Empty-feature warning.** `Cucumber.Compiler` now emits `IO.warn` if a feature file parses to zero scenarios — a defensive net for parser regressions of the shape above. The warning fires when `Cucumber.compile_features!/1` runs (typically from `test/test_helper.exs` at `mix test` time). **Heads-up for `mix test --warnings-as-errors`:** projects that check in scaffold `.feature` files with no scenarios will trip this and abort the test suite until at least one scenario is added. (`mix compile --warnings-as-errors` is unaffected — the warning is not emitted during `.ex` compilation.)

## v0.9.0 (2026-02-10)

### New Features

- **Igniter Installer**: Added `mix cucumber.install` task for automated project setup
  - Adds `Cucumber.compile_features!()` to `test/test_helper.exs`
  - Configures `test_ignore_filters` in `mix.exs`

### Improvements

- **Expression Caching**: Compiled expressions are now cached with `:persistent_term` for better performance
- **Elixir 1.20 Compatibility**: Pin operators in bitstring size specifiers for forward compatibility
- **CI Pipeline**: Added GitHub Actions workflow with Elixir 1.19/OTP 28 and Elixir 1.20-rc allow-failure job
- **Precommit Alias**: `mix precommit` now includes `credo --strict`
- **Error Handling**: Improved discovery error propagation — syntax errors in step files and hooks are no longer silenced
- **Bumped Credo** to 1.7.16

## v0.8.0 (2025-11-29)

### Breaking Changes

- **Official Cucumber Expression Syntax**: Updated to match the official Cucumber Expression syntax
  - `(text)` now means **optional text** (was alternation with `|`)
  - `word1/word2` is the new **alternation** syntax (replaces `(a|b)`)
  - New escape sequences: `\(`, `\)`, `\/`, `\\`
  - Example: `"I have {int} cucumber(s)"` matches both singular and plural
  - Example: `"I click/tap the button"` matches either verb

### Migration from v0.7.0

If you were using the old alternation syntax, update your step definitions:

```elixir
# Old (v0.7.0)
step "I (click|tap) the button", context do

# New (v0.8.0)
step "I click/tap the button", context do
```

## v0.7.0 (2025-11-26)

### New Features

- **NimbleParsec Gherkin Parser**: Replaced line-by-line regex parser with compiled NimbleParsec parser
  - Better error messages with line and column information
  - Foundation for future i18n support
  - Improved maintainability with bottom-up combinator composition

## v0.6.0 (2025-11-26)

### New Features

- **Scenario Outline Support**: Run the same scenario with different data sets
  - Use `<placeholders>` in step text with values from `Examples:` tables
  - Each Examples row generates a separate test case
  - Named Examples blocks for better organization (e.g., `Examples: valid credentials`)
  - Tagged Examples blocks for selective test execution
  - Placeholders work in doc strings and data tables
  - Full tag inheritance from Feature → Scenario Outline → Examples

### Documentation

- Added comprehensive Scenario Outline documentation to feature files guide
- Examples for named and tagged Examples blocks
- Placeholder usage in doc strings and data tables

## v0.5.0 (2025-11-26)

### New Features

- **Expression Engine Rewrite**: Replaced regex-based expression parsing with NimbleParsec
  - Pure parser combinators and binary pattern matching (no regex)
  - Better foundation for future Gherkin parser improvements

- **Optional Parameters**: Use `{int?}` for optional matching
  - Returns the value if present, `nil` if absent
  - Example: `"I have {int?} items"` matches both "I have 5 items" and "I have items"

- **Alternation**: Use `(option1|option2)` for alternative text
  - Matches any option but does not capture
  - Example: `"I (click|tap) the button"` matches either verb

- **Escape Sequences**: Use `\{` and `\}` for literal braces
  - Example: `"I see \{placeholder\}"` matches "I see {placeholder}"

- **Atom Parameter Type**: Use `{atom}` to match and convert to atoms
  - Example: `"status is {atom}"` matches "status is pending" and returns `:pending`

### Breaking Changes

- **Compiled Expression Format**: `Expression.compile/1` now returns an AST list instead of `{Regex.t(), [function]}` tuple
  - The `match/2` function signature and return values are unchanged
  - Direct users of `compile/1` return value will need updates

## v0.4.2 (2025-11-25)

### Bug Fixes

- **Hook Execution Order**: Fixed timing issue where hooks were running after background steps
  - All hooks (global, feature-level, and scenario-specific) now execute in ExUnit's setup block
  - Hooks run before background steps, ensuring database connections are ready
  - Simplified architecture: hooks match against combined feature + scenario tags
  - Prevents database connection errors when background steps require database access

### Improvements

- **Descriptive Hook Function Names**: Hook functions now use readable names like `before_scenario_database` instead of numeric IDs
- **Duplicate Hook Detection**: Compile-time error when defining the same hook twice
- **Updated Dependencies**: mix_test_watch 1.4.0, credo, ex_doc

## v0.4.1 (2025-06-06)

### New Features

- **Enhanced Error Formatting**: Significantly improved error messages for better debugging experience
  - Added scenario line numbers to error messages with clickable file:line format (e.g., `test/features/example.feature:9`)
  - Display contextual information including feature file path and scenario name
  - Show step execution history with clear pass/fail indicators
  - Improved PhoenixTest HTML element formatting with proper indentation
  - Better assertion error extraction and formatting for readability
  - Preserve stack traces with reraise for comprehensive debugging

### Internal Improvements

- Added comprehensive test coverage for error formatting scenarios
- Added unit tests for StepError module covering all error cases
- Added tests for Runtime error handling and formatting

## v0.4.0 (2025-05-28)

### New Features

- **Hooks Support**: Added before/after scenario hooks for setup and teardown
  - Define hooks in `test/features/support/` files
  - Global hooks run for all scenarios
  - Tag-filtered hooks run only for matching scenarios (e.g., `@database`)
  - Hooks can modify test context
  - Support for async scenarios
  - Auto-discovery of support files

### Documentation

- Added comprehensive hooks documentation guide
- Updated README with hooks feature
- Added practical examples for database setup, authentication, and performance monitoring

### Examples

- Added database setup example showing selective setup with `@database` tag
- Demonstrates how to avoid unnecessary setup for tests that don't need it

## v0.3.1 (2025-05-28)

### New Features

- **Async Test Execution**: Added support for concurrent test execution using the `@async` tag
  - Features marked with `@async` run concurrently with other async tests
  - Improves test suite performance for independent features
  - Safe to use with Ecto SQL sandbox in shared mode
  - Comprehensive documentation added

### Documentation

- Updated README with async feature documentation
- Enhanced feature files guide with `@async` tag usage
- Added async examples to getting started guide

## v0.3.0 (2025-05-28)

### Complete Architecture Redesign

This release completely redesigns the Cucumber library to follow Ruby Cucumber conventions with auto-discovery of features and step definitions.

#### Breaking Changes

1. **Auto-Discovery Architecture**
   - Tests are now auto-discovered - no need for explicit test modules
   - Feature files must be in `test/features/`
   - Step definitions must be in `test/features/step_definitions/`
   - Support files can be in `test/features/support/`
   - Just call `Cucumber.compile_features!()` in `test_helper.exs`

2. **New Step Definition Syntax**
   - Use `step` macro instead of `defstep`
   - Step definitions now use `use Cucumber.StepDefinition`
   - No more `use Cucumber, feature: "..."`

3. **Simplified API**
   - Main module only exports `compile_features!/1`
   - Step definitions are registered automatically
   - Background steps become ExUnit setup blocks

#### New Features

1. **Ruby Cucumber Compatibility**
   - Directory structure matches Ruby Cucumber conventions
   - Configurable paths using glob patterns
   - One ExUnit test module generated per feature file

2. **Better Integration**
   - Seamless `mix test` integration
   - ExUnit tags work as expected
   - Standard ExUnit context for state management

#### Migration from v0.2.0

1. Move your test files:
   ```
   # Old structure
   test/my_feature_test.exs

   # New structure
   test/features/my_feature.feature
   test/features/step_definitions/my_steps.exs
   ```

2. Update step definitions:
   ```elixir
   # Old
   defmodule MyFeatureTest do
     use Cucumber, feature: "my_feature.feature"

     defstep "I do something", context do
       {:ok, context}
     end
   end

   # New
   defmodule MySteps do
     use Cucumber.StepDefinition

     step "I do something", context do
       {:ok, context}
     end
   end
   ```

3. Update test_helper.exs:
   ```elixir
   # Old
   ExUnit.start()

   # New
   ExUnit.start()
   Cucumber.compile_features!()
   ```

## v0.2.0 (2025-05-23)

 New Features

  1. Shared Steps Support (Major Feature)
    - Added Cucumber.SharedSteps module for creating reusable step definitions
    - Allows step definitions to be defined in separate modules and imported
    - Supports composition of step libraries across test files
    - Maintains proper error reporting with accurate line numbers
    - Full test coverage with integration tests

  Breaking Changes

  1. Step Return Value Handling (Aligns with ExUnit)
    - Maps now merge into context instead of replacing it
    - Removed support for nil return values
    - Removed catch-all for arbitrary return values - now raises clear errors
    - Added support for keyword list return values
    - Valid returns: :ok, map, keyword_list, {:ok, map_or_keyword_list}, {:error, reason}

  Improvements

  1. Code Quality
    - Eliminated major duplication in Gherkin parser (68 lines removed, 16% reduction)
    - Replaced all List.first(context.args) with idiomatic pattern matching
    - Refactored to meet Credo strict standards
    - Improved documentation and examples
  2. Developer Experience
    - Better error messages for invalid step return values
    - More idiomatic Elixir patterns throughout
    - Cleaner API that matches ExUnit conventions

  Infrastructure

  1. Release Automation
    - Added scripts/release.sh for automated releases
    - Improved release process documentation

  Migration Guide

  For v0.1.0 users upgrading to v0.2.0:

  1. Step return values:
    - Change nil returns to :ok
    - Ensure maps are being merged (not replaced) as expected
    - Remove any non-standard return values
  2. Pattern matching:
    - Update List.first(context.args) to %{args: [var]} = context

## v0.1.0 (2024-05-13)

* Initial release
* Core features:
  * Gherkin parser with Background, Scenario, Step support
  * Cucumber expressions with parameter types ({string}, {int}, {float}, {word})
  * Data tables and docstring support
  * Tag filtering
  * Context passing between steps
  * Detailed error reporting
