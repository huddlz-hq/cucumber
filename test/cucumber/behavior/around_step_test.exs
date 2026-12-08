defmodule Cucumber.AroundStepTest do
  use Cucumber.BehaviorCase

  alias Cucumber.BehaviorCase.Collector

  defmodule Steps do
    use Cucumber.StepDefinition

    step "item {int}", %{args: [item]} do
      %{item: item}
    end

    step "done", %{item: 42} do
      Collector.record(:done)
      :ok
    end

    step "broken", _context do
      raise "missing receipt"
    end
  end

  defmodule Hooks do
    use Cucumber.Hooks

    around_step context, run do
      Collector.record({context.step.text, context.args})
      run.()
      Collector.record(:leave)
    end

    around_step "@browser", _context, run do
      Collector.record(:enter_browser)
      run.()
      Collector.record(:leave_browser)
    end
  end

  @tag :tmp_dir
  test "hooks nest by definition order and see only this step's arguments", %{tmp_dir: dir} do
    run =
      run_feature(
        """
        Feature: Arguments
          Background:
            Given item 42
          @browser
          Scenario: Browser
            Then done
          Scenario: Ordinary
            Then done
        """,
        steps: [Steps],
        hooks: [Hooks],
        seed: 0,
        messages: Path.join(dir, "run.ndjson")
      )

    assert run.failures == 0

    assert run.events == [
             {"item 42", [42]},
             :enter_browser,
             :leave_browser,
             :leave,
             {"done", []},
             :enter_browser,
             :done,
             :leave_browser,
             :leave,
             {"item 42", [42]},
             :leave,
             {"done", []},
             :done,
             :leave
           ]
  end

  defmodule ChildHook do
    use Cucumber.Hooks

    around_step _context, run do
      Task.async(fn ->
        try do
          run.()
        rescue
          Cucumber.AroundStep.ContractError -> Collector.record(:child_rejected)
        end
      end)
      |> Task.await()

      run.()
    end
  end

  test "a rescued child-process call poisons a later owner call" do
    run =
      run_feature(
        """
        @retry-1
        Feature: Ownership
          Scenario: Invalid hook
            Given item 42
        """,
        steps: [Steps],
        hooks: [ChildHook]
      )

    assert run.failures == 1
    assert run.events == [:child_rejected]
    assert run.output =~ "exactly once in the test process"
  end

  defmodule RescuingHook do
    use Cucumber.Hooks

    around_step context, run do
      try do
        run.()
      rescue
        error -> Collector.record({context.retry_attempt, Exception.message(error)})
      end
    end
  end

  defmodule InvalidHooks do
    use Cucumber.Hooks

    around_step "@missing", _context, _run do
      :ok
    end

    around_step "@twice", _context, run do
      run.()

      try do
        run.()
      rescue
        Cucumber.AroundStep.ContractError -> :ok
      end
    end

    after_step context do
      Collector.record(context.step_status)
    end
  end

  test "missing and repeated calls fail the step even when the hook returns normally" do
    run =
      run_feature(
        """
        Feature: Invalid hooks
          @missing
          Scenario: No call
            Given item 42
          @twice
          Scenario: Two calls
            Given item 42
        """,
        steps: [Steps],
        hooks: [InvalidHooks]
      )

    assert run.failures == 2
    assert run.events == [:failed, :failed]
  end

  test "a rescued step failure still fails and reruns the hook on retry" do
    run =
      run_feature(
        """
        @retry-1
        Feature: Failure
          Scenario: Still broken
            Then broken
        """,
        steps: [Steps],
        hooks: [RescuingHook]
      )

    assert run.failures == 1
    assert run.events == [{1, "missing receipt"}, {2, "missing receipt"}]
    assert run.output =~ "missing receipt"
  end
end
