defmodule MlLearning.GroveScript do
  @moduledoc """
  Interpréteur du mini-langage borné GroveScript, analysé ligne à ligne sans jamais évaluer de code Elixir.
  """

  @max_bytes 600
  @max_lines 20
  @max_iterations 10
  @max_steps 100
  @default_plants 3

  @doc "Analyse et exécute : `{:ok, [{plant, :loop | :literal}]}` dans l'ordre d'arrosage, ou `{:error, message}`."
  def run(source) do
    case run_coded(source) do
      {:ok, events} -> {:ok, events}
      {:error, {code, params}} -> {:error, message(code, params)}
    end
  end

  # Même analyse, l'erreur sous forme de code et de paramètres, que web traduit dans la langue du membre.
  defp run_coded(source) when byte_size(source) > @max_bytes,
    do: {:error, {"script_too_long", %{"max" => @max_bytes}}}

  defp run_coded(source) when is_binary(source) do
    lines =
      source
      |> String.split(["\r\n", "\n", "\r"])
      |> Enum.map(&(&1 |> String.split("#", parts: 2) |> hd() |> String.trim_trailing()))
      |> Enum.reject(&(&1 == ""))

    cond do
      lines == [] -> {:error, {"script_empty", %{}}}
      length(lines) > @max_lines -> {:error, {"script_too_many_lines", %{"max" => @max_lines}}}
      true -> with {:ok, program} <- parse(lines, []), do: execute(program)
    end
  end

  @doc """
  Corrige un script pour `plants` plants (2..10, défaut 3) : `%{correct, feedback, feedback_code, feedback_params,
  trace}` (`feedback` en anglais ; `trace` = plants arrosés, `nil` si erreur).
  """
  def grade(source, plants \\ @default_plants)

  def grade(source, plants) when is_integer(plants) and plants in 2..10 do
    case run_coded(source) do
      {:ok, events} ->
        trace = Enum.map(events, &elem(&1, 0))
        exact? = Enum.sort(trace) == Enum.to_list(0..(plants - 1))
        by_loop? = Enum.all?(events, &match?({_, :loop}, &1))
        {code, params} = outcome(exact?, by_loop?, trace, plants)

        %{
          correct: exact? and by_loop?,
          feedback: message(code, params),
          feedback_code: code,
          feedback_params: params,
          trace: trace
        }

      {:error, {code, params}} ->
        %{
          correct: false,
          feedback: "Script error: " <> message(code, params),
          feedback_code: code,
          feedback_params: params,
          trace: nil
        }
    end
  end

  def grade(source, _invalid), do: grade(source, @default_plants)

  defp outcome(true, true, _, n), do: {"grove_watered", %{"plants" => n}}
  defp outcome(true, false, _, n), do: {"grove_by_hand", %{"plants" => n}}
  defp outcome(false, _, trace, n), do: {"grove_wrong", %{"plants" => n, "watered" => trace}}

  @doc "Le message anglais d'un code de retour (les autres langues sont composées par web)."
  def message("grove_watered", %{"plants" => n}),
    do: "The grove drinks: plants #{plant_list(n)} were each watered exactly once by your loop."

  def message("grove_by_hand", %{"plants" => n}),
    do: "Every sapling got water, but by hand. Let a for loop over range(#{n}) do the watering."

  def message("grove_wrong", %{"plants" => n, "watered" => trace}),
    do:
      "You watered plants [#{Enum.join(trace, ", ")}]. Water plants #{plant_list(n)}, each exactly once, with a loop."

  def message("script_too_long", %{"max" => max}), do: "Script too long (max #{max} bytes)."
  def message("script_empty", _), do: "Write at least one instruction."
  def message("script_too_many_lines", %{"max" => max}), do: "Too many lines (max #{max})."

  def message("script_unexpected_indent", %{"line" => line}),
    do: "Unexpected indentation: #{line}"

  def message("script_loop_syntax", _),
    do: "Loop syntax: for plant in range(3): then an indented water(plant) line."

  def message("script_range_limit", %{"max" => max}),
    do: "range is limited to #{max} iterations."

  def message("script_loop_body", _), do: "A loop needs an indented body."
  def message("script_nested_loop", _), do: "Nested loops are not supported."

  def message("script_unknown_name", %{"name" => name}),
    do: "Unknown name: #{name}. Only the loop variable can be watered by name."

  def message("script_unknown_instruction", %{"line" => line}),
    do: "Unknown instruction: #{line}"

  def message("script_too_many_steps", %{"max" => max}), do: "Too many steps (max #{max})."

  # 3 → "0, 1 and 2" ; 4 → "0, 1, 2 and 3"
  defp plant_list(n) do
    {init, [last]} = Enum.split(Enum.to_list(0..(n - 1)), n - 1)
    Enum.join(init, ", ") <> " and " <> Integer.to_string(last)
  end

  ## Analyse

  defp parse([], acc), do: {:ok, Enum.reverse(acc)}

  defp parse([line | rest], acc) do
    cond do
      indented?(line) ->
        {:error, {"script_unexpected_indent", %{"line" => excerpt(line)}}}

      captures = Regex.run(loop_regex(), line, capture: :all_but_first) ->
        {body, rest} = Enum.split_while(rest, &indented?/1)

        with {:ok, var, first, last} <- loop_range(captures),
             {:ok, statements} <- parse_body(body, var, []) do
          parse(rest, [{:loop, first, last, statements} | acc])
        end

      loop?(line) ->
        {:error, {"script_loop_syntax", %{}}}

      true ->
        with {:ok, statement} <- parse_water(line, nil), do: parse(rest, [statement | acc])
    end
  end

  defp loop_range([var, n]), do: loop_range([var, "0", n])

  defp loop_range([var, a, b]) do
    {first, last} = {String.to_integer(a), String.to_integer(b)}

    if last - first > @max_iterations,
      do: {:error, {"script_range_limit", %{"max" => @max_iterations}}},
      else: {:ok, var, first, last}
  end

  defp parse_body([], _var, []), do: {:error, {"script_loop_body", %{}}}
  defp parse_body([], _var, acc), do: {:ok, Enum.reverse(acc)}

  defp parse_body([line | rest], var, acc) do
    line = String.trim_leading(line)

    if loop?(line),
      do: {:error, {"script_nested_loop", %{}}},
      else: with({:ok, s} <- parse_water(line, var), do: parse_body(rest, var, [s | acc]))
  end

  defp parse_water(line, var) do
    case Regex.run(water_regex(), line, capture: :all_but_first) do
      [plant] ->
        {:ok, {:water, String.to_integer(plant)}}

      ["", ^var] ->
        {:ok, {:water, :loop}}

      ["", name] ->
        {:error, {"script_unknown_name", %{"name" => name}}}

      nil ->
        {:error, {"script_unknown_instruction", %{"line" => excerpt(line)}}}
    end
  end

  defp loop_regex,
    do:
      ~r/^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+range\(\s*(\d{1,3})\s*(?:,\s*(\d{1,3})\s*)?\)\s*:$/

  defp water_regex, do: ~r/^water\(\s*(?:(\d{1,3})|([A-Za-z_][A-Za-z0-9_]*))\s*\)$/
  defp loop?(line), do: Regex.match?(~r/^for\b/, line)
  defp indented?(line), do: String.starts_with?(line, [" ", "\t"])
  defp excerpt(line), do: line |> String.trim() |> String.slice(0, 40)

  ## Exécution : au plus 19 arrosages × 10 itérations, puis contrôle du budget d'étapes

  defp execute(program) do
    events =
      Enum.flat_map(program, fn
        {:water, plant} -> [{plant, :literal}]
        {:loop, first, last, body} -> for i <- first..(last - 1)//1, s <- body, do: water(s, i)
      end)

    if length(events) > @max_steps,
      do: {:error, {"script_too_many_steps", %{"max" => @max_steps}}},
      else: {:ok, events}
  end

  defp water({:water, :loop}, i), do: {i, :loop}
  defp water({:water, plant}, _i), do: {plant, :literal}
end
