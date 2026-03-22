defmodule Langu.Content.AIGenerator do
  @moduledoc """
  Generates language learning content using OpenAI + ElevenLabs:
  1. GPT-4o-mini generates a dialogue script with two speakers
  2. ElevenLabs TTS converts each line to audio (parallel, different voices, level-based speed)
  3. ffmpeg stitches lines with silence gaps into one file
  4. Whisper transcribes the final audio for word-level timestamps
  """

  alias Langu.Content.{Podcast, Whisper}

  @api_url "https://api.openai.com/v1/chat/completions"
  @elevenlabs_tts_url "https://api.elevenlabs.io/v1/text-to-speech"
  @elevenlabs_model "eleven_multilingual_v2"
  @silence_ms 500

  # ElevenLabs voice IDs — clear, natural voices that work well across languages
  @voices %{
    "alice" => "Xb7hH8MSUJpSbSDYk0k2",   # Female, British, clear educator
    "lily" => "pFZP5JQG7iQjIQuC4Bku",     # Female, British, velvety
    "sarah" => "EXAVITQu4vr4xnSDxMaL",    # Female, American, reassuring
    "jessica" => "cgSgspJ2msm6clMCkdW9",  # Female, American, warm
    "george" => "JBFqnCBsd6RMkjVDRZzb",   # Male, British, storyteller
    "daniel" => "onwK4e9ZLuTAKqWW03F9",   # Male, British, steady broadcaster
    "eric" => "cjVigY5qzO86Huf0OWal",     # Male, American, smooth
    "charlie" => "IKne3meq5aSn9XLyUdCD",  # Male, Australian, conversational
    "brian" => "nPczCjzI2devNBz1zQrb",     # Male, American, deep narrator
    "roger" => "CwhRBWXzGAHq8TQ4Fs17"     # Male, American, laid-back
  }

  # Speed mapping by CEFR level — slower for beginners, natural for advanced
  @level_speed %{
    "A1" => 0.75,
    "A2" => 0.8,
    "B1" => 0.9,
    "B2" => 1.0,
    "C1" => 1.1,
    "C2" => 1.2
  }

  @doc """
  Generates a complete content piece with two-voice dialogue.
  """
  def generate(opts) do
    openai_key = System.get_env("OPENAI_API_KEY")
    elevenlabs_key = System.get_env("ELEVENLABS_API_KEY")

    cond do
      is_nil(openai_key) or openai_key == "" ->
        {:error, "OPENAI_API_KEY not set"}

      is_nil(elevenlabs_key) or elevenlabs_key == "" ->
        {:error, "ELEVENLABS_API_KEY not set"}

      true ->
        topic = opts[:topic] || "daily life"
        level = opts[:level] || "A2"
        content_type = opts[:content_type] || "dialogue"
        language = opts[:language] || "French"
        lang_code = opts[:lang_code] || "fr"
        grammar_focus = opts[:grammar_focus]
        voice1 = opts[:voice1] || "alice"
        voice2 = opts[:voice2] || "george"
        source_id = opts[:source_id]
        progress = opts[:progress_fn] || fn _msg, _step -> :ok end
        speed = Map.get(@level_speed, level, 1.0)

        progress.("Writing script...", 1)

        with {:ok, %{title: title, lines: lines}} <-
               generate_script(topic, level, language, grammar_focus, content_type, openai_key),
             _ = progress.("Generating audio (#{length(lines)} lines)...", 2),
             {:ok, audio_path, audio_url, segments} <-
               generate_and_align_dialogue(
                 lines,
                 voice1,
                 voice2,
                 source_id,
                 elevenlabs_key,
                 progress,
                 lang_code,
                 speed
               ) do
          script = Enum.map_join(lines, " ", & &1["text"])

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

  defp generate_script(topic, level, language, grammar_focus, content_type, api_key) do
    grammar_hint =
      if grammar_focus && grammar_focus != "" do
        "The content should naturally incorporate practice of: #{grammar_focus}. "
      else
        ""
      end

    level_guidelines = level_description(level)
    type_instructions = content_type_instructions(content_type)

    prompt = """
    Create a #{language} #{content_type_label(content_type)} about "#{topic}" at CEFR level #{level}.

    #{level_guidelines}

    #{grammar_hint}

    #{type_instructions}

    General requirements:
    - The content MUST be 3-5 minutes when spoken at a natural pace — this is very important, do not make it shorter
    - Aim for at least 40-60 lines of dialogue/text to reach this duration
    - Use vocabulary and grammar appropriate for #{level} learners
    - Make the content interesting and engaging
    - Include some repetition of key phrases for learning reinforcement
    - Use PROPER PUNCTUATION: periods, commas, question marks, exclamation marks
    - Do NOT use ellipsis (...)
    - Each line should be a complete thought or sentence
    - Write ONLY the spoken words — no stage directions or descriptions

    Respond in JSON with exactly these fields:
    - "title": a short, descriptive title in English (max 60 chars)
    - "lines": an array of objects, each with "speaker" and "text" (the spoken line)

    #{speaker_format_instructions(content_type)}

    Respond with ONLY the JSON object, no markdown.
    """

    body = %{
      "model" => "gpt-4o-mini",
      "messages" => [
        %{
          "role" => "system",
          "content" =>
            "You are an expert #{language} language teacher who creates engaging, level-appropriate content for language learners. Respond only with valid JSON."
        },
        %{"role" => "user", "content" => prompt}
      ],
      "temperature" => 0.8,
      "max_tokens" => 8000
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

  # --- Dialogue Audio Generation + Global Whisper Alignment ---

  defp generate_and_align_dialogue(lines, voice1, voice2, source_id, elevenlabs_key, progress, lang_code, speed) do
    tmp_dir = System.tmp_dir!()
    run_id = System.unique_integer([:positive])

    voice1_id = Map.get(@voices, voice1, voice1)
    voice2_id = Map.get(@voices, voice2, voice2)

    # Step 1: Generate TTS for each line in parallel
    line_files =
      lines
      |> Enum.with_index()
      |> Task.async_stream(
        fn {line, index} ->
          voice_id = if line["speaker"] == "speaker_1", do: voice1_id, else: voice2_id
          path = Path.join(tmp_dir, "langu_line_#{run_id}_#{index}.mp3")
          :ok = generate_tts_line(line["text"], voice_id, path, elevenlabs_key, speed)
          {index, path}
        end,
        max_concurrency: 2,
        timeout: 180_000
      )
      |> Enum.map(fn {:ok, result} -> result end)
      |> Enum.sort_by(fn {index, _} -> index end)
      |> Enum.map(fn {_, path} -> path end)

    progress.("Stitching audio...", 3)

    # Step 2: Generate silence file and stitch all TTS lines
    silence_path = Path.join(tmp_dir, "langu_silence_#{run_id}.mp3")
    generate_silence(@silence_ms, silence_path)
    files_with_silence = Enum.intersperse(line_files, silence_path)

    dest = Podcast.audio_dest_path(source_id, "mp3")
    File.mkdir_p!(Path.dirname(dest))

    case stitch_audio(files_with_silence, dest) do
      :ok ->
        progress.("Aligning word timestamps...", 4)

        # Step 3: Whisper the FINAL stitched audio for perfectly accurate global timestamps
        # This eliminates cumulative offset drift from per-line transcription
        whisper_opts = if lang_code, do: [language: lang_code], else: []

        case Whisper.transcribe(dest, whisper_opts) do
          {:ok, whisper_segments} ->
            # Step 4: Align original script words with Whisper output
            full_script = Enum.map_join(lines, " ", & &1["text"])
            segments = align_script_with_timestamps(full_script, whisper_segments)

            Enum.each(line_files, &File.rm/1)
            File.rm(silence_path)

            audio_url = Podcast.audio_url_path(source_id, "mp3")
            {:ok, dest, audio_url, segments}

          {:error, reason} ->
            Enum.each(line_files, &File.rm/1)
            File.rm(silence_path)
            {:error, "Whisper transcription failed: #{inspect(reason)}"}
        end

      {:error, reason} ->
        Enum.each(line_files, &File.rm/1)
        File.rm(silence_path)
        {:error, reason}
    end
  end

  defp generate_tts_line(text, voice_id, output_path, elevenlabs_key, speed, retries \\ 3) do
    url = "#{@elevenlabs_tts_url}/#{voice_id}?output_format=mp3_44100_128"

    body = %{
      "text" => text,
      "model_id" => @elevenlabs_model,
      "voice_settings" => %{
        "stability" => 0.5,
        "similarity_boost" => 0.75,
        "style" => 0.0,
        "speed" => speed
      }
    }

    case Req.post(url,
           json: body,
           headers: [{"xi-api-key", elevenlabs_key}],
           receive_timeout: 60_000
         ) do
      {:ok, %{status: 200, body: body_data}} ->
        File.write!(output_path, body_data)
        :ok

      {:ok, %{status: 429}} when retries > 0 ->
        Process.sleep(2_000)
        generate_tts_line(text, voice_id, output_path, elevenlabs_key, speed, retries - 1)

      {:ok, %{status: status, body: resp}} ->
        detail = if is_map(resp), do: inspect(resp), else: ""
        {:error, "ElevenLabs TTS failed (#{status}): #{detail}"}

      {:error, reason} ->
        {:error, "ElevenLabs TTS request failed: #{inspect(reason)}"}
    end
  end

  defp generate_silence(duration_ms, output_path) do
    duration_s = duration_ms / 1000

    System.cmd(
      "ffmpeg",
      [
        "-y",
        "-f",
        "lavfi",
        "-i",
        "anullsrc=r=44100:cl=mono",
        "-t",
        "#{duration_s}",
        "-q:a",
        "9",
        output_path
      ], stderr_to_stdout: true)
  end

  defp stitch_audio(files, output_path) do
    # Create ffmpeg concat file
    concat_content = Enum.map_join(files, "\n", &"file '#{&1}'")

    concat_file =
      Path.join(System.tmp_dir!(), "langu_concat_#{System.unique_integer([:positive])}.txt")

    File.write!(concat_file, concat_content)

    case System.cmd(
           "ffmpeg",
           [
             "-y",
             "-f",
             "concat",
             "-safe",
             "0",
             "-i",
             concat_file,
             "-ar",
             "44100",
             "-ac",
             "1",
             "-b:a",
             "128k",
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

  # --- Content Type Instructions ---

  defp content_type_label("dialogue"), do: "dialogue"
  defp content_type_label("interview"), do: "interview"
  defp content_type_label("debate"), do: "debate"
  defp content_type_label("story"), do: "story"
  defp content_type_label("news"), do: "news bulletin"
  defp content_type_label("monologue"), do: "monologue"
  defp content_type_label(_), do: "dialogue"

  defp content_type_instructions("dialogue") do
    "Write a natural conversation between two people (speaker_1 and speaker_2). " <>
      "They should take turns speaking naturally, with questions and responses."
  end

  defp content_type_instructions("interview") do
    "Write an interview where speaker_1 is the host/interviewer and speaker_2 is the guest/expert. " <>
      "The host asks questions and the guest provides interesting answers. " <>
      "The host should introduce the topic at the beginning."
  end

  defp content_type_instructions("debate") do
    "Write a debate where speaker_1 and speaker_2 have opposing views on the topic. " <>
      "Each speaker should present arguments, counter-arguments, and express agreement or disagreement. " <>
      "Keep it respectful but with clear differences of opinion."
  end

  defp content_type_instructions("story") do
    "Write a short narrative story told by a single narrator (speaker_1 only). " <>
      "Break the story into natural paragraphs, each as a separate line. " <>
      "Include a beginning, middle, and end. Make it vivid and engaging."
  end

  defp content_type_instructions("news") do
    "Write a news bulletin read by a single news anchor (speaker_1 only). " <>
      "Break it into separate news items or paragraphs, each as a separate line. " <>
      "Use a formal but clear tone. Include who, what, where, when details."
  end

  defp content_type_instructions("monologue") do
    "Write an instructional or descriptive monologue by a single speaker (speaker_1 only). " <>
      "Break it into natural sections, each as a separate line. " <>
      "The speaker explains, describes, or gives advice about the topic step by step."
  end

  defp content_type_instructions(_), do: content_type_instructions("dialogue")

  defp speaker_format_instructions(type) when type in ~w(story news monologue) do
    ~s(Use "speaker_1" for all lines since this is a single-voice format.\n) <>
      ~s(Example: {"title": "A Day in Paris", "lines": [{"speaker": "speaker_1", "text": "Il était une fois..."}, {"speaker": "speaker_1", "text": "Le lendemain matin..."}]})
  end

  defp speaker_format_instructions(_type) do
    ~s(Use "speaker_1" and "speaker_2" for the two speakers.\n) <>
      ~s(Example: {"title": "At the Bakery", "lines": [{"speaker": "speaker_1", "text": "Bonjour, je voudrais une baguette."}, {"speaker": "speaker_2", "text": "Bien sûr ! Autre chose ?"}]})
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
              segment = %{
                text: script_word,
                start_time: whisper_seg.start_time,
                end_time: whisper_seg.end_time,
                position: length(acc)
              }

              {acc ++ [segment], whisper_idx + 1}

            String.contains?(norm_script, "'") ->
              parts = String.split(norm_script, "'", parts: 2)

              if length(parts) == 2 and Enum.at(parts, 0) == norm_whisper do
                next_norm = Enum.at(whisper_normalized, whisper_idx + 1, "")
                next_seg = Enum.at(whisper_segments, whisper_idx + 1)

                if next_seg && Enum.at(parts, 1) == next_norm do
                  segment = %{
                    text: script_word,
                    start_time: whisper_seg.start_time,
                    end_time: next_seg.end_time,
                    position: length(acc)
                  }

                  {acc ++ [segment], whisper_idx + 2}
                else
                  segment = %{
                    text: script_word,
                    start_time: whisper_seg.start_time,
                    end_time: whisper_seg.end_time,
                    position: length(acc)
                  }

                  {acc ++ [segment], whisper_idx + 1}
                end
              else
                segment = %{
                  text: script_word,
                  start_time: whisper_seg.start_time,
                  end_time: whisper_seg.end_time,
                  position: length(acc)
                }

                {acc ++ [segment], whisper_idx + 1}
              end

            String.match?(norm_script, ~r/^\s*$/) ->
              if acc != [] do
                prev = List.last(acc)

                segment = %{
                  text: script_word,
                  start_time: prev.end_time,
                  end_time: prev.end_time,
                  position: length(acc)
                }

                {acc ++ [segment], whisper_idx}
              else
                {acc, whisper_idx}
              end

            String.starts_with?(norm_script, norm_whisper) or
                String.starts_with?(norm_whisper, norm_script) ->
              segment = %{
                text: script_word,
                start_time: whisper_seg.start_time,
                end_time: whisper_seg.end_time,
                position: length(acc)
              }

              {acc ++ [segment], whisper_idx + 1}

            true ->
              segment = %{
                text: script_word,
                start_time: whisper_seg.start_time,
                end_time: whisper_seg.end_time,
                position: length(acc)
              }

              {acc ++ [segment], whisper_idx + 1}
          end
        end
      end)

    aligned
  end
end
