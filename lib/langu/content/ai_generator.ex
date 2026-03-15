defmodule Langu.Content.AIGenerator do
  @moduledoc """
  Generates language learning content using OpenAI:
  1. GPT-4o-mini generates a dialogue script with two speakers
  2. OpenAI TTS converts each line to audio (parallel, different voices)
  3. ffmpeg stitches lines with silence gaps into one file
  4. Whisper transcribes the final audio for word-level timestamps
  """

  alias Langu.Content.{Podcast, Whisper}

  @api_url "https://api.openai.com/v1/chat/completions"
  @tts_url "https://api.openai.com/v1/audio/speech"
  @silence_ms 500

  @doc """
  Generates a complete content piece with two-voice dialogue.
  """
  def generate(opts) do
    api_key = System.get_env("OPENAI_API_KEY")

    if is_nil(api_key) or api_key == "" do
      {:error, "OPENAI_API_KEY not set"}
    else
      topic = opts[:topic] || "daily life"
      level = opts[:level] || "A2"
      language = opts[:language] || "French"
      lang_code = opts[:lang_code] || "fr"
      grammar_focus = opts[:grammar_focus]
      voice1 = opts[:voice1] || "nova"
      voice2 = opts[:voice2] || "echo"
      source_id = opts[:source_id]

      with {:ok, %{title: title, lines: lines}} <-
             generate_dialogue_script(topic, level, language, grammar_focus, api_key),
           {:ok, audio_path, audio_url} <-
             generate_dialogue_audio(lines, voice1, voice2, source_id, api_key),
           {:ok, whisper_segments} <- Whisper.transcribe(audio_path) do
        # Build the full script text from lines for alignment
        script = Enum.map_join(lines, " ", & &1["text"])
        segments = align_script_with_timestamps(script, whisper_segments)

        {:ok,
         %{
           title: title,
           script: script,
           audio_path: audio_path,
           audio_url: audio_url,
           segments: segments,
           level: level,
           language: lang_code
         }}
      end
    end
  end

  # --- Script Generation ---

  defp generate_dialogue_script(topic, level, language, grammar_focus, api_key) do
    grammar_hint =
      if grammar_focus && grammar_focus != "" do
        "The dialogue should naturally incorporate practice of: #{grammar_focus}. "
      else
        ""
      end

    level_guidelines = level_description(level)

    prompt = """
    Create a #{language} dialogue about "#{topic}" at CEFR level #{level}.

    #{level_guidelines}

    #{grammar_hint}

    Requirements:
    - Write a natural conversation between two speakers (speaker_1 and speaker_2)
    - The dialogue should be 2-4 minutes when spoken
    - Use vocabulary and grammar appropriate for #{level} learners
    - Make the content interesting and engaging
    - Include some repetition of key phrases for learning reinforcement
    - Use PROPER PUNCTUATION: periods, commas, question marks, exclamation marks
    - Do NOT use ellipsis (...)
    - Each line should be a complete thought or sentence
    - Write ONLY the spoken words — no stage directions or descriptions

    Respond in JSON with exactly these fields:
    - "title": a short, descriptive title in English (max 60 chars)
    - "lines": an array of objects, each with "speaker" (either "speaker_1" or "speaker_2") and "text" (the spoken line)

    Example format:
    {"title": "At the Bakery", "lines": [{"speaker": "speaker_1", "text": "Bonjour, je voudrais une baguette."}, {"speaker": "speaker_2", "text": "Bien sûr ! Autre chose ?"}]}

    Respond with ONLY the JSON object, no markdown.
    """

    body = %{
      "model" => "gpt-4o-mini",
      "messages" => [
        %{
          "role" => "system",
          "content" =>
            "You are an expert #{language} language teacher who creates engaging, level-appropriate dialogues. Respond only with valid JSON."
        },
        %{"role" => "user", "content" => prompt}
      ],
      "temperature" => 0.8,
      "max_tokens" => 4000
    }

    case Req.post(@api_url,
           json: body,
           headers: [{"authorization", "Bearer #{api_key}"}],
           receive_timeout: 60_000
         ) do
      {:ok, %{status: 200, body: resp}} ->
        content = get_in(resp, ["choices", Access.at(0), "message", "content"]) || ""
        parse_dialogue(content)

      {:ok, %{status: status, body: resp}} ->
        error = get_in(resp, ["error", "message"]) || inspect(resp)
        {:error, "Script generation failed (#{status}): #{error}"}

      {:error, reason} ->
        {:error, "Script generation request failed: #{inspect(reason)}"}
    end
  end

  defp parse_dialogue(content) do
    json_str =
      content
      |> String.replace(~r/```json\s*/, "")
      |> String.replace(~r/```\s*/, "")
      |> String.trim()

    case Jason.decode(json_str) do
      {:ok, %{"title" => title, "lines" => lines}} when is_list(lines) ->
        {:ok, %{title: title, lines: lines}}

      {:ok, _} ->
        {:error, "Unexpected dialogue format"}

      {:error, _} ->
        {:error, "Failed to parse dialogue response"}
    end
  end

  # --- Dialogue Audio Generation ---

  defp generate_dialogue_audio(lines, voice1, voice2, source_id, api_key) do
    tmp_dir = System.tmp_dir!()
    run_id = System.unique_integer([:positive])

    # Step 1: Generate all TTS lines in parallel
    line_files =
      lines
      |> Enum.with_index()
      |> Task.async_stream(
        fn {line, index} ->
          voice = if line["speaker"] == "speaker_1", do: voice1, else: voice2
          path = Path.join(tmp_dir, "langu_line_#{run_id}_#{index}.mp3")
          :ok = generate_tts_line(line["text"], voice, path, api_key)
          {index, path}
        end,
        max_concurrency: 5,
        timeout: 120_000
      )
      |> Enum.map(fn {:ok, result} -> result end)
      |> Enum.sort_by(fn {index, _} -> index end)
      |> Enum.map(fn {_, path} -> path end)

    # Step 2: Generate silence file
    silence_path = Path.join(tmp_dir, "langu_silence_#{run_id}.mp3")
    generate_silence(@silence_ms, silence_path)

    # Step 3: Interleave lines with silence gaps
    files_with_silence =
      line_files
      |> Enum.intersperse(silence_path)

    # Step 4: Stitch with ffmpeg
    dest = Podcast.audio_dest_path(source_id, "mp3")
    File.mkdir_p!(Path.dirname(dest))

    case stitch_audio(files_with_silence, dest) do
      :ok ->
        # Cleanup temp files
        Enum.each(line_files, &File.rm/1)
        File.rm(silence_path)

        audio_url = Podcast.audio_url_path(source_id, "mp3")
        {:ok, dest, audio_url}

      {:error, reason} ->
        Enum.each(line_files, &File.rm/1)
        File.rm(silence_path)
        {:error, reason}
    end
  end

  defp generate_tts_line(text, voice, output_path, api_key) do
    body = %{
      "model" => "tts-1",
      "input" => text,
      "voice" => voice,
      "response_format" => "mp3",
      "speed" => 1.0
    }

    case Req.post(@tts_url,
           json: body,
           headers: [{"authorization", "Bearer #{api_key}"}],
           receive_timeout: 60_000
         ) do
      {:ok, %{status: 200, body: body_data}} ->
        File.write!(output_path, body_data)
        :ok

      {:ok, %{status: status}} ->
        {:error, "TTS failed (#{status})"}

      {:error, reason} ->
        {:error, "TTS request failed: #{inspect(reason)}"}
    end
  end

  defp generate_silence(duration_ms, output_path) do
    duration_s = duration_ms / 1000

    System.cmd("ffmpeg", [
      "-y",
      "-f", "lavfi",
      "-i", "anullsrc=r=24000:cl=mono",
      "-t", "#{duration_s}",
      "-q:a", "9",
      output_path
    ], stderr_to_stdout: true)
  end

  defp stitch_audio(files, output_path) do
    # Create ffmpeg concat file
    concat_content = Enum.map_join(files, "\n", &"file '#{&1}'")
    concat_file = Path.join(System.tmp_dir!(), "langu_concat_#{System.unique_integer([:positive])}.txt")
    File.write!(concat_file, concat_content)

    case System.cmd("ffmpeg", [
           "-y",
           "-f", "concat",
           "-safe", "0",
           "-i", concat_file,
           "-c", "copy",
           output_path
         ], stderr_to_stdout: true) do
      {_, 0} ->
        File.rm(concat_file)
        :ok

      {output, code} ->
        File.rm(concat_file)
        {:error, "ffmpeg failed (exit #{code}): #{String.slice(output, 0, 200)}"}
    end
  end

  # --- Level Descriptions ---

  defp level_description("A1") do
    "A1 level: Use only the most basic vocabulary (100-500 words). " <>
      "Very short, simple sentences — maximum 5-6 words per sentence. " <>
      "Present tense only. Common everyday topics. " <>
      "Use many short sentences ending with periods. Repeat key phrases for reinforcement."
  end

  defp level_description("A2") do
    "A2 level: Basic vocabulary (500-1000 words). Simple sentences, some compound ones. " <>
      "Present tense mainly, simple past for common verbs. Everyday situations and routines. " <>
      "Keep sentences short (under 10 words). Use periods and commas for natural pacing."
  end

  defp level_description("B1") do
    "B1 level: Intermediate vocabulary. Varied sentence structures. " <>
      "Past, present, future tenses. Can discuss familiar topics, opinions, and experiences."
  end

  defp level_description("B2") do
    "B2 level: Upper-intermediate vocabulary including some idiomatic expressions. " <>
      "Complex sentences, subjunctive mood, conditional. Abstract topics, arguments, nuance."
  end

  defp level_description("C1") do
    "C1 level: Advanced vocabulary, idiomatic and colloquial expressions. " <>
      "Sophisticated grammar, all tenses and moods. Complex arguments, implicit meaning, humor."
  end

  defp level_description("C2") do
    "C2 level: Near-native vocabulary including rare words, slang, literary expressions. " <>
      "Full grammatical range. Nuanced, stylistically varied text on any topic."
  end

  defp level_description(_), do: level_description("B1")

  # --- Script/Timestamp Alignment ---

  defp align_script_with_timestamps(script, whisper_segments) do
    script_words =
      script
      |> String.split(~r/\s+/, trim: true)

    normalize = fn word ->
      word
      |> String.downcase()
      |> String.replace(~r/[.,!?;:«»""…\-]/, "")
      |> String.replace("'", "'")
    end

    whisper_normalized =
      Enum.map(whisper_segments, fn seg -> normalize.(seg.text) end)

    {aligned, _} =
      Enum.reduce(script_words, {[], 0}, fn script_word, {acc, whisper_idx} ->
        if whisper_idx >= length(whisper_segments) do
          {acc, whisper_idx}
        else
          norm_script = normalize.(script_word)
          norm_whisper = Enum.at(whisper_normalized, whisper_idx, "")
          whisper_seg = Enum.at(whisper_segments, whisper_idx)

          cond do
            norm_script == norm_whisper ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}

            String.contains?(norm_script, "'") ->
              parts = String.split(norm_script, "'", parts: 2)

              if length(parts) == 2 and Enum.at(parts, 0) == norm_whisper do
                next_norm = Enum.at(whisper_normalized, whisper_idx + 1, "")
                next_seg = Enum.at(whisper_segments, whisper_idx + 1)

                if next_seg && Enum.at(parts, 1) == next_norm do
                  segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: next_seg.end_time, position: length(acc)}
                  {acc ++ [segment], whisper_idx + 2}
                else
                  segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
                  {acc ++ [segment], whisper_idx + 1}
                end
              else
                segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
                {acc ++ [segment], whisper_idx + 1}
              end

            String.match?(norm_script, ~r/^\s*$/) ->
              if acc != [] do
                prev = List.last(acc)
                segment = %{text: script_word, start_time: prev.end_time, end_time: prev.end_time, position: length(acc)}
                {acc ++ [segment], whisper_idx}
              else
                {acc, whisper_idx}
              end

            String.starts_with?(norm_script, norm_whisper) or String.starts_with?(norm_whisper, norm_script) ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}

            true ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}
          end
        end
      end)

    aligned
  end
end
