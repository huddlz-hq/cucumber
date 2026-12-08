defmodule Cucumber.AroundStep do
  @moduledoc false

  defmodule ContractError do
    @moduledoc false
    defexception [:message]

    @impl true
    def exception({name, {module, function}}) do
      hook = if name, do: inspect(name), else: Exception.format_mfa(module, function, 2)
      %__MODULE__{message: "around_step #{hook} must call run exactly once in the test process"}
    end
  end

  def run([], _context, body), do: body.()

  def run([{_name, {module, function}} = hook | rest], context, body) do
    owner = self()
    # A child can report a violation even if it rescues its own exception.
    calls = :atomics.new(1, [])

    next = fn ->
      if self() != owner or :atomics.add_get(calls, 1, 1) != 1 do
        :atomics.put(calls, 1, 2)
        raise ContractError, hook
      end

      outcome = capture(fn -> run(rest, context, body) end)
      Process.put(calls, outcome)
      complete(outcome)
    end

    try do
      hook_result = capture(fn -> apply(module, function, [context, next]) end)
      call_count = :atomics.exchange(calls, 1, 2)
      result = Process.get(calls)

      cond do
        call_count > 1 -> raise ContractError, hook
        match?({:raised, _, _, _}, result) -> complete(result)
        match?({:raised, _, _, _}, hook_result) -> complete(hook_result)
        is_nil(result) -> raise ContractError, hook
        true -> complete(result)
      end
    after
      Process.delete(calls)
    end
  end

  defp capture(fun) do
    {:returned, fun.()}
  catch
    kind, reason -> {:raised, kind, reason, __STACKTRACE__}
  end

  defp complete({:returned, result}), do: result
  defp complete({:raised, kind, reason, trace}), do: :erlang.raise(kind, reason, trace)
end
