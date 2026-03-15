defmodule Langu.Content.AIGenerator do
  @moduledoc """
  Generates language learning content using OpenAI:
  1. GPT-4o-mini generates a script at the specified CEFR level
  2. OpenAI TTS converts the script to audio
  3. Whisper transcribes the audio back to get word-level timestamps
  """

  alias Langu.Content.{Podcast, Whisper}

  @api_url "https://api.openai.com/v1/chat/completions"
  @tts_url "https://api.openai.com/v1/audio/speech"

  @doc """
  Generates a complete content piece.
  Returns `{:ok, %{title: ..., script: ..., audio_path: ..., audio_url: ..., segments: ..., level: ..., language: ...}}`
  or `{:error, reason}`.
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
      voice = opts[:voice] || "nova"
      source_id = opts[:source_id]

      with {:ok, %{title: title, script: script}} <-
             generate_script(topic, level, language, grammar_focus, api_key),
           {:ok, audio_path, audio_url} <-
             text_to_speech(script, voice, lang_code, source_id, api_key, level),
           {:ok, whisper_segments} <- Whisper.transcribe(audio_path) do
        # Use Whisper for timestamps but overlay the original script text
        # (which has proper punctuation and apostrophes)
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

  defp generate_script(topic, level, language, grammar_focus, api_key) do
    grammar_hint =
      if grammar_focus && grammar_focus != "" do
        "The script should naturally incorporate practice of: #{grammar_focus}. "
      else
        ""
      end

    level_guidelines = level_description(level)

    prompt = """
    Create a #{language} listening exercise script about "#{topic}" at CEFR level #{level}.

    #{level_guidelines}

    #{grammar_hint}

    Requirements:
    - Write a natural-sounding monologue or narrative (2-4 minutes when spoken)
    - Use vocabulary and grammar appropriate for #{level} learners
    - Make the content interesting and engaging, not textbook-dry
    - Include some repetition of key phrases for learning reinforcement
    - Use PROPER PUNCTUATION throughout: periods, commas, question marks, exclamation marks
    - Write in complete sentences with natural pauses between thoughts
    - Add paragraph breaks between different sections or topic shifts
    - Do NOT use ellipsis (...) — use periods and commas instead for pacing
    - The text will be read by text-to-speech, so punctuation controls pacing
    - Do NOT include stage directions, speaker labels, or any non-spoken text
    - Write ONLY the words that should be spoken aloud, as a single narrator

    Respond in JSON with exactly these fields:
    - "title": a short, descriptive title in English (max 60 chars)
    - "script": the full #{language} script text (only spoken words)

    Respond with ONLY the JSON object, no markdown.
    """

    body = %{
      "model" => "gpt-4o-mini",
      "messages" => [
        %{
          "role" => "system",
          "content" =>
            "You are an expert #{language} language teacher who creates engaging, level-appropriate content. Respond only with valid JSON."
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
        parse_script(content)

      {:ok, %{status: status, body: resp}} ->
        error = get_in(resp, ["error", "message"]) || inspect(resp)
        {:error, "Script generation failed (#{status}): #{error}"}

      {:error, reason} ->
        {:error, "Script generation request failed: #{inspect(reason)}"}
    end
  end

  defp parse_script(content) do
    json_str =
      content
      |> String.replace(~r/```json\s*/, "")
      |> String.replace(~r/```\s*/, "")
      |> String.trim()

    case Jason.decode(json_str) do
      {:ok, %{"title" => title, "script" => script}} ->
        {:ok, %{title: title, script: script}}

      {:ok, _} ->
        {:error, "Unexpected script format"}

      {:error, _} ->
        {:error, "Failed to parse script response"}
    end
  end

  defp text_to_speech(script, voice, _lang_code, source_id, api_key, _level) do
    body = %{
      "model" => "tts-1",
      "input" => script,
      "voice" => voice,
      "response_format" => "mp3",
      "speed" => 1.0
    }

    dest = Podcast.audio_dest_path(source_id, "mp3")
    File.mkdir_p!(Path.dirname(dest))

    case Req.post(@tts_url,
           json: body,
           headers: [{"authorization", "Bearer #{api_key}"}],
           receive_timeout: 120_000,
           into: File.stream!(dest)
         ) do
      {:ok, %{status: 200}} ->
        audio_url = Podcast.audio_url_path(source_id, "mp3")
        {:ok, dest, audio_url}

      {:ok, %{status: status}} ->
        {:error, "TTS failed (#{status})"}

      {:error, reason} ->
        {:error, "TTS request failed: #{inspect(reason)}"}
    end
  end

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

  @doc false
  defp align_script_with_timestamps(script, whisper_segments) do
    # Split the script into words, preserving punctuation attached to words
    # e.g. "Bonjour, comment ça va ? Je suis à l'heure."
    # becomes ["Bonjour,", "comment", "ça", "va", "?", "Je", "suis", "à", "l'heure."]
    script_words =
      script
      |> String.split(~r/\s+/, trim: true)
      |> Enum.flat_map(fn word ->
        # Split standalone punctuation but keep punctuation attached to words
        # "va?" -> ["va?"], "..." -> ["..."], "«" -> ["«"]
        [word]
      end)

    # Normalize a word for matching (lowercase, strip punctuation, expand contractions)
    normalize = fn word ->
      word
      |> String.downcase()
      |> String.replace(~r/[.,!?;:«»""…\-]/, "")
      |> String.replace("'", "'")
    end

    # Build a list of normalized whisper words for matching
    whisper_normalized =
      Enum.map(whisper_segments, fn seg ->
        normalize.(seg.text)
      end)

    # For each script word, find the best matching whisper segment
    # Walk through both lists in order, handling contractions like l'eau → [l, eau]
    {aligned, _} =
      Enum.reduce(script_words, {[], 0}, fn script_word, {acc, whisper_idx} ->
        if whisper_idx >= length(whisper_segments) do
          # No more whisper segments, skip remaining script words
          {acc, whisper_idx}
        else
          norm_script = normalize.(script_word)
          norm_whisper = Enum.at(whisper_normalized, whisper_idx, "")
          whisper_seg = Enum.at(whisper_segments, whisper_idx)

          cond do
            # Direct match
            norm_script == norm_whisper ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}

            # Script has contraction (l'eau) but Whisper split it (l, eau)
            String.contains?(norm_script, "'") ->
              parts = String.split(norm_script, "'", parts: 2)

              if length(parts) == 2 and Enum.at(parts, 0) == norm_whisper do
                # First part matches, check if second part matches next whisper word
                next_norm = Enum.at(whisper_normalized, whisper_idx + 1, "")
                next_seg = Enum.at(whisper_segments, whisper_idx + 1)

                if next_seg && Enum.at(parts, 1) == next_norm do
                  # Merge: use start_time from first, end_time from second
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

            # Script word is just punctuation (standalone ? or !)
            String.match?(norm_script, ~r/^\s*$/) ->
              # Attach to previous segment's timing if possible
              if acc != [] do
                prev = List.last(acc)
                segment = %{text: script_word, start_time: prev.end_time, end_time: prev.end_time, position: length(acc)}
                {acc ++ [segment], whisper_idx}
              else
                {acc, whisper_idx}
              end

            # Fuzzy: script word starts with whisper word (e.g. script "bien." vs whisper "bien")
            String.starts_with?(norm_script, norm_whisper) or String.starts_with?(norm_whisper, norm_script) ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}

            # No match, skip this whisper segment and try again
            true ->
              segment = %{text: script_word, start_time: whisper_seg.start_time, end_time: whisper_seg.end_time, position: length(acc)}
              {acc ++ [segment], whisper_idx + 1}
          end
        end
      end)

    aligned
  end

end
