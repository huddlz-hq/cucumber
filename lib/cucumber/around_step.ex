defmodule Cucumber.AroundStep do
  @moduledoc false

  defmodule ContractError do
    @moduledoc false
    defexception message: "around_step must call run exactly once in the test process"
  end

  def run([], _context, body), do: body.()

  def run([{_name, {module, function}} | rest], context, body) do
    owner = self()
    # A child can report a violation even if it rescues its own exception.
    calls = :atomics.new(1, [])

    next = fn ->
      if self() != owner or :atomics.add_get(calls, 1, 1) != 1 do
        :atomics.put(calls, 1, 2)
        raise ContractError
      end

      outcome = capture(fn -> run(rest, context, body) end)
      Process.put(calls, outcome)
      complete(outcome)
    end

    try do
      hook = capture(fn -> apply(module, function, [context, next]) end)
      result = Process.get(calls)

      cond do
        :atomics.get(calls, 1) > 1 -> raise ContractError
        match?({:raised, _, _, _}, result) -> complete(result)
        match?({:raised, _, _, _}, hook) -> complete(hook)
        is_nil(result) -> raise ContractError
        true -> complete(result)
      end
    after
      # An escaped callback must not execute a step after its hook returned.
      :atomics.put(calls, 1, 2)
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
