defmodule Cucumber.Hooks do
  @moduledoc """
  Provides hooks for setup and teardown in Cucumber tests.

  Four levels of hooks are supported, mirroring reference Cucumber
  implementations:

    * `before_all`/`after_all` — run once per group of run-level hooks (see below)
    * `before_scenario`/`after_scenario` — run around each scenario
    * `before_step`/`after_step` — run around each step (including
      background steps)

  Scenario and step hooks can be filtered by tag. Hooks of the same kind
  run in the order they are defined (module order, then definition order),
  with after-hooks running in reverse. Any hook can be given a `name:`,
  which appears in failure output (and in Cucumber Messages, eventually).

  ## Examples

      defmodule DatabaseSupport do
        use Cucumber.Hooks

        # Runs once before the first scenario of the run
        before_all context do
          {:ok, Map.put(context, :api_started, true)}
        end

        # Runs once after the whole run, in reverse definition order
        after_all _context do
          :ok
        end

        # Global before hook - runs for all scenarios
        before_scenario context, name: "prepare database" do
          {:ok, Map.put(context, :setup, true)}
        end

        # Tagged before hook - only runs for @database scenarios
        before_scenario "@database", context do
          :ok = Ecto.Adapters.SQL.Sandbox.checkout(MyApp.Repo)

          if context.async do
            Ecto.Adapters.SQL.Sandbox.mode(MyApp.Repo, {:shared, self()})
          end

          {:ok, context}
        end

        # After hooks run in reverse order
        after_scenario _context do
          # Cleanup code
          :ok
        end

        # Step hooks bracket every step; after_step sees the step's status
        after_step context do
          log_step(context.step, context.step_status)
          :ok
        end
      end

  ## Run-level hooks

  Calls to `Cucumber.compile_features!/1` with the same ordered lists of
  `before_all` and `after_all` hooks share a setup context. Different lists
  form separate groups. A hook shared by two groups runs once in each.

  `before_all` hooks run lazily, before the first scenario in their group. They run in that scenario's test process;
  `Cucumber.RunCoordinator` guarantees they run only once, and `@async`
  features that reach them concurrently wait for the result. They may
  attach via `Cucumber.attach/4` and friends. Their accumulated context map is
  merged into each scenario's context in that group. If a `before_all` hook fails, the
  remaining `before_all` hooks still run (to set up as much as possible for
  cleanup), but every scenario in that group fails with the original error.

  `after_all` hooks run once after the whole suite via `ExUnit.after_suite/1`,
  in reverse definition order, receiving their group's accumulated setup context plus the
  ExUnit suite summary under `:suite_result`. A failing `after_all` hook
  fails the run; the remaining `after_all` hooks still run.

  Run-level hooks cannot be tagged (they don't belong to any scenario).

  ## One hook per kind — unless named

  A module may define only one *global* and one *per-tag* hook of each kind;
  giving hooks a `name:` lifts that restriction, so a module can define any
  number of distinctly-named hooks of the same kind.
  """

  defmacro __using__(_opts) do
    quote do
      import Cucumber.Hooks
      Module.register_attribute(__MODULE__, :cucumber_hooks, accumulate: true)
      @before_compile Cucumber.Hooks
    end
  end

  @doc """
  Defines a before_scenario hook that runs before each scenario.

  Can optionally be filtered by tag and/or given a `name:`. The hook
  receives the test context and must return one of:

  - `{:ok, map}` (merged into context)
  - `:ok` (keeps context unchanged)
  - map (merged into context)
  - keyword list (merged into context)
  - `{:error, reason}` (fails the scenario; steps and after hooks don't run)
  - `:skipped` / `{:skipped, reason}` (skips the whole scenario without
    failing it; remaining before hooks and all steps are skipped, after
    hooks still run)
  - `:pending` / `{:pending, message}` (like `:skipped`, but the scenario
    fails with `Cucumber.PendingStepError`)
  """
  defmacro before_scenario(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :before_scenario, nil, nil, context_var, block)
  end

  defmacro before_scenario(tag, context_var, do: block) when is_binary(tag) do
    build_hook_ast(__CALLER__.module, :before_scenario, tag, nil, context_var, block)
  end

  defmacro before_scenario(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :before_scenario, nil, opts[:name], context_var, block)
  end

  defmacro before_scenario(tag, context_var, opts, do: block)
           when is_binary(tag) and is_list(opts) do
    build_hook_ast(__CALLER__.module, :before_scenario, tag, opts[:name], context_var, block)
  end

  @doc """
  Defines an after_scenario hook that runs after each scenario.

  Can optionally be filtered by tag and/or given a `name:`. After hooks run
  in reverse order of definition and receive the post-background context.
  Their return values are ignored.
  """
  defmacro after_scenario(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :after_scenario, nil, nil, context_var, block)
  end

  defmacro after_scenario(tag, context_var, do: block) when is_binary(tag) do
    build_hook_ast(__CALLER__.module, :after_scenario, tag, nil, context_var, block)
  end

  defmacro after_scenario(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :after_scenario, nil, opts[:name], context_var, block)
  end

  defmacro after_scenario(tag, context_var, opts, do: block)
           when is_binary(tag) and is_list(opts) do
    build_hook_ast(__CALLER__.module, :after_scenario, tag, opts[:name], context_var, block)
  end

  @doc """
  Defines a before_step hook that runs before each step (including
  background steps) of matching scenarios.

  Can optionally be filtered by tag and/or given a `name:`. The hook
  receives the step's prepared context — including `:step` (the
  `Gherkin.Step`), `:args`, and any `:datatable`/`:docstring` — and supports
  the same return values as `before_scenario` (a `:skipped`/`:pending`
  signal skips the rest of the scenario; `{:error, reason}` fails it
  without running the step body).
  """
  defmacro before_step(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :before_step, nil, nil, context_var, block)
  end

  defmacro before_step(tag, context_var, do: block) when is_binary(tag) do
    build_hook_ast(__CALLER__.module, :before_step, tag, nil, context_var, block)
  end

  defmacro before_step(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :before_step, nil, opts[:name], context_var, block)
  end

  defmacro before_step(tag, context_var, opts, do: block)
           when is_binary(tag) and is_list(opts) do
    build_hook_ast(__CALLER__.module, :before_step, tag, opts[:name], context_var, block)
  end

  @doc """
  Defines an after_step hook that runs after each step (including failing
  ones) of matching scenarios.

  Can optionally be filtered by tag and/or given a `name:`. The hook
  receives the step's context with `:step_status` set to `:passed`,
  `:failed`, `:pending`, or `:skipped`. After-step hooks run in reverse
  order of definition; their return values are ignored.
  """
  defmacro after_step(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :after_step, nil, nil, context_var, block)
  end

  defmacro after_step(tag, context_var, do: block) when is_binary(tag) do
    build_hook_ast(__CALLER__.module, :after_step, tag, nil, context_var, block)
  end

  defmacro after_step(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :after_step, nil, opts[:name], context_var, block)
  end

  defmacro after_step(tag, context_var, opts, do: block)
           when is_binary(tag) and is_list(opts) do
    build_hook_ast(__CALLER__.module, :after_step, tag, opts[:name], context_var, block)
  end

  @doc """
  Defines a before_all hook that runs before the first scenario in its run-level hook group.

  The hook receives the accumulated before_all context (starting from an
  empty map) and may return `:ok`, a map, a keyword list, `{:ok, map}`, or
  `{:error, reason}`. The final context map is merged into each scenario's
  context in that group. Cannot be tagged; can be given a `name:`.
  """
  defmacro before_all(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :before_all, nil, nil, context_var, block)
  end

  defmacro before_all(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :before_all, nil, opts[:name], context_var, block)
  end

  @doc """
  Defines an after_all hook that runs once per run-level hook group after the suite, in
  reverse definition order.

  The hook receives its group's accumulated setup context with the ExUnit suite summary
  merged under `:suite_result`. A raise or `{:error, reason}` fails the
  run, but the remaining after_all hooks still run. Cannot be tagged; can
  be given a `name:`.
  """
  defmacro after_all(context_var, do: block) do
    build_hook_ast(__CALLER__.module, :after_all, nil, nil, context_var, block)
  end

  defmacro after_all(context_var, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :after_all, nil, opts[:name], context_var, block)
  end

  @doc """
  Wraps a matched step body. Call `run.()` once in the test process.

      around_step "@browser", context, run do
        MyTracer.span(context.step.text, run)
      end

  Hooks enter in module and definition order and unwind in reverse.
  """
  defmacro around_step(context, run, do: block) do
    build_hook_ast(__CALLER__.module, :around_step, nil, nil, context, block, [run])
  end

  defmacro around_step(tag, context, run, do: block) when is_binary(tag) do
    build_hook_ast(__CALLER__.module, :around_step, tag, nil, context, block, [run])
  end

  defmacro around_step(context, run, opts, do: block) when is_list(opts) do
    build_hook_ast(__CALLER__.module, :around_step, nil, opts[:name], context, block, [run])
  end

  defmacro around_step(tag, context, run, opts, do: block)
           when is_binary(tag) and is_list(opts) do
    build_hook_ast(__CALLER__.module, :around_step, tag, opts[:name], context, block, [run])
  end

  defp build_hook_ast(caller_module, hook_type, tag, name, context, block, extra_args \\ []) do
    validate_name!(hook_type, name)
    func_name = hook_func_name(hook_type, tag, name)
    defined = Module.get_attribute(caller_module, :cucumber_hook_names) || []

    if func_name in defined do
      raise CompileError,
        description:
          "Duplicate hook: #{func_name} already defined#{duplicate_hint(tag, name)}. " <>
            "Give hooks a distinct name: to define several #{hook_type} hooks in one module."
    end

    Module.put_attribute(caller_module, :cucumber_hook_names, [func_name | defined])

    quote do
      def unquote(func_name)(unquote(context), unquote_splicing(extra_args)), do: unquote(block)

      @cucumber_hooks {unquote(hook_type), unquote(tag), unquote(name),
                       {__MODULE__, unquote(func_name)}}
    end
  end

  defp validate_name!(hook_type, name) do
    unless is_nil(name) or (is_binary(name) and name != "") do
      raise CompileError,
        description:
          "Hook name for #{hook_type} must be a non-empty string, got: #{inspect(name)}"
    end
  end

  defp hook_func_name(type, nil, nil), do: :"#{type}_global"
  defp hook_func_name(type, tag, nil), do: :"#{type}_#{slug(String.trim_leading(tag, "@"))}"
  defp hook_func_name(type, _tag, name), do: :"#{type}_named_#{slug(name)}"

  defp slug(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
  end

  defp duplicate_hint(tag, name) do
    cond do
      name -> " for name #{inspect(name)}"
      tag -> " for tag #{tag}"
      true -> ""
    end
  end

  defmacro __before_compile__(_env) do
    quote do
      def __cucumber_hooks__ do
        @cucumber_hooks |> Enum.reverse()
      end
    end
  end

  @type hook_type ::
          :before_scenario
          | :after_scenario
          | :before_step
          | :around_step
          | :after_step
          | :before_all
          | :after_all

  @type hook :: {hook_type(), String.t() | nil, String.t() | nil, {module(), atom()}}

  @doc false
  @spec collect_hooks([module()]) :: [hook()]
  def collect_hooks(modules) do
    modules
    |> Enum.flat_map(fn module ->
      # ensure_loaded?: hook modules may be compiled into an application
      # (e.g. under test/support) rather than loaded via Code.require_file;
      # function_exported? alone would silently drop them.
      if Code.ensure_loaded?(module) and function_exported?(module, :__cucumber_hooks__, 0) do
        module.__cucumber_hooks__()
      else
        []
      end
    end)
  end

  @doc false
  @spec filter_hooks([hook()], hook_type(), [String.t()]) :: [
          {String.t() | nil, {module(), atom()}}
        ]
  def filter_hooks(hooks, type, tags) do
    hooks
    |> Enum.filter(fn
      {^type, nil, _name, _fun} ->
        # Global hooks always run
        true

      {^type, tag, _name, _fun} ->
        # Handle both with and without @ prefix
        tag in tags or String.trim_leading(tag, "@") in tags

      _ ->
        false
    end)
    |> Enum.map(fn {_type, _tag, name, hook_ref} -> {name, hook_ref} end)
  end

  # Wraps each scenario hook invocation — receives the hook's
  # Cucumber.TestCase.HookStep and a one-arity function that executes the
  # hook with the given context overrides merged in; must return that
  # function's result. The scenario runner uses this to bracket hooks with
  # Cucumber Messages events and to inject each hook's message reference.
  @typedoc false
  @type around :: (Cucumber.TestCase.HookStep.t(), (map() -> term()) -> term())

  @doc false
  # Runs a test case's before_scenario hooks (already selected by tag, in
  # run order). `{:halted, status, reason}` is returned when a hook signals
  # `:pending` or `:skipped`; remaining hooks are not run (the runner then
  # skips the scenario's steps but still runs after hooks).
  # `{:error, reason, name}` carries the failing hook's name (nil if
  # unnamed) for error reporting.
  @spec run_before_hooks([Cucumber.TestCase.HookStep.t()], map(), around() | nil) ::
          {:ok, map()}
          | {:error, term(), String.t() | nil}
          | {:halted, :pending | :skipped, String.t() | nil}
  def run_before_hooks(hook_steps, context, around \\ nil) do
    run_halting_hooks(hook_steps, context, around || (&unwrapped/2))
  end

  @doc false
  # Same contract as run_before_hooks/3, for before_step hooks, which are
  # already selected by tag (they are not test steps).
  @spec run_before_step_hooks([{String.t() | nil, {module(), atom()}}], map()) ::
          {:ok, map()}
          | {:error, term(), String.t() | nil}
          | {:halted, :pending | :skipped, String.t() | nil}
  def run_before_step_hooks(hooks, context) do
    hooks
    |> Enum.map(fn {name, ref} -> %{name: name, ref: ref} end)
    |> run_halting_hooks(context, &unwrapped/2)
  end

  defp unwrapped(_hook_step, hook_fun), do: hook_fun.(%{})

  # Each hook is a map or struct with :name and :ref — a test case's
  # HookStep, or a before_step hook — and is what `around` receives.
  defp run_halting_hooks(hooks, context, around) do
    Enum.reduce(hooks, {:ok, context}, fn
      _hook, {:error, _, _} = error ->
        error

      _hook, {:halted, _status, _reason} = halted ->
        halted

      hook, {:ok, context} ->
        invoke_halting_hook(around, hook, context)
    end)
  end

  defp invoke_halting_hook(around, %{name: name, ref: {module, func_name}} = hook, context) do
    run = fn overrides -> apply_before_hook(module, func_name, Map.merge(context, overrides)) end

    case around.(hook, run) do
      {:error, reason} -> {:error, reason, name}
      other -> other
    end
  end

  defp apply_before_hook(module, func_name, context) do
    result = apply(module, func_name, [context])

    case halt_signal(result) do
      {status, reason} -> {:halted, status, reason}
      nil -> merge_hook_result(result, context, module, func_name)
    end
  end

  # A pending/skipped return from a before hook is a control signal: the
  # scenario's steps are skipped, after hooks still run.
  defp halt_signal(:pending), do: {:pending, nil}
  defp halt_signal(:skipped), do: {:skipped, nil}
  defp halt_signal({:pending, message}) when is_binary(message), do: {:pending, message}
  defp halt_signal({:skipped, reason}) when is_binary(reason), do: {:skipped, reason}
  defp halt_signal(_result), do: nil

  defp merge_hook_result(result, context, module, func_name) do
    case result do
      :ok ->
        {:ok, context}

      {:ok, %{} = updates} ->
        {:ok, Map.merge(context, updates)}

      %{} = new_context ->
        {:ok, Map.merge(context, new_context)}

      keyword when is_list(keyword) ->
        {:ok, Map.merge(context, Map.new(keyword))}

      {:error, _} = error ->
        error

      other ->
        raise "Invalid hook return value from #{inspect(module)}.#{func_name}/1: #{inspect(other)}. " <>
                "Expected :ok, {:ok, map}, a map, a keyword list, {:error, reason}, " <>
                ":pending, {:pending, message}, :skipped, or {:skipped, reason}"
    end
  end

  @doc false
  # Runs a test case's after_scenario hooks (already selected by tag, in
  # run order — i.e. reverse definition order). Return values are ignored —
  # an after hook returning :skipped only marks itself skipped (CCK
  # semantics); subsequent after hooks still run.
  @spec run_after_hooks([Cucumber.TestCase.HookStep.t()], map(), around() | nil) :: :ok
  def run_after_hooks(hook_steps, context, around \\ nil) do
    around = around || (&unwrapped/2)

    Enum.each(hook_steps, fn %{ref: {module, func_name}} = hook_step ->
      around.(hook_step, fn overrides ->
        apply(module, func_name, [Map.merge(context, overrides)])
      end)
    end)
  end

  @doc false
  # The test case supplies after_step hooks in execution order. Each hook
  # receives :step_status in the context.
  @spec run_after_step_hooks([{String.t() | nil, {module(), atom()}}], map(), atom()) :: :ok
  def run_after_step_hooks(hooks, context, status) do
    context = Map.put(context, :step_status, status)

    Enum.each(hooks, fn {_name, {module, func_name}} -> apply(module, func_name, [context]) end)
  end
end
