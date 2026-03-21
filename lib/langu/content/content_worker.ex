defmodule Langu.Content.ContentWorker do
  @moduledoc """
  Runs content creation tasks in the background with progress updates via PubSub.
  Users can navigate freely while content is being generated.
  """

  alias Langu.Content
  alias Langu.Content.{AIGenerator, YouTube, Podcast, LevelDetector, Progress}

  @doc """
  Starts AI content generation in a background task.
  """
  def generate_ai(user, params) do
    task_id = "ai_#{System.unique_integer([:positive])}"

    # Seed progress into ETS immediately so it's visible before the task runs
    Progress.update(user.id, task_id, "Starting generation...", 0, 6)

    Task.Supervisor.start_child(Langu.TaskSupervisor, fn ->
      do_generate_ai(user, params, task_id)
    end)

    task_id
  end

  @doc """
  Starts YouTube content processing in a background task.
  """
  def process_youtube(user, url) do
    task_id = "yt_#{System.unique_integer([:positive])}"

    Progress.update(user.id, task_id, "Starting...", 0, 3)

    Task.Supervisor.start_child(Langu.TaskSupervisor, fn ->
      do_process_youtube(user, url, task_id)
    end)

    task_id
  end

  @doc """
  Starts podcast content processing in a background task.
  """
  def process_podcast(user, url, title \\ nil) do
    task_id = "pod_#{System.unique_integer([:positive])}"

    Progress.update(user.id, task_id, "Starting...", 0, 4)

    Task.Supervisor.start_child(Langu.TaskSupervisor, fn ->
      do_process_podcast(user, url, title, task_id)
    end)

    task_id
  end

  # --- AI Generation (6 steps) ---

  defp do_generate_ai(user, params, task_id) do
    total = 6
    Progress.update(user.id, task_id, "Writing script with AI...", 1, total)

    {:ok, source} =
      Content.create_source(user, %{
        url: "ai://#{System.unique_integer([:positive])}",
        type: "ai",
        title: "Generating..."
      })

    opts = [
      topic: params["topic"],
      level: params["level"],
      content_type: params["content_type"],
      language: params["language"],
      lang_code: params["lang_code"],
      grammar_focus: params["grammar_focus"],
      voice1: params["voice1"],
      voice2: params["voice2"],
      source_id: source.id,
      progress_fn: fn msg, step ->
        Progress.update(user.id, task_id, msg, step, total)
      end
    ]

    case AIGenerator.generate(opts) do
      {:ok, info} ->
        Progress.update(user.id, task_id, "Saving to library...", 6, total)

        Content.update_source(source, %{
          title: info.title,
          audio_url: info.audio_url,
          language: info.language,
          level: info.level
        })

        {:ok, transcript} =
          Content.create_transcript(source, %{
            language: info.language,
            status: "completed"
          })

        Content.insert_segments(transcript, info.segments)
        Progress.complete(user.id, task_id, source.id, info.title)

      {:error, reason} ->
        Content.delete_source(source)
        Progress.error(user.id, task_id, reason)
    end
  end

  # --- YouTube (3 steps) ---

  defp do_process_youtube(user, url, task_id) do
    total = 3
    Progress.update(user.id, task_id, "Fetching YouTube video...", 1, total)

    case Content.get_source_by_url(url) do
      nil ->
        video_id = YouTube.extract_video_id(url)

        case YouTube.fetch_video_with_captions(video_id) do
          {:ok, %{segments: []}} ->
            Progress.error(user.id, task_id, "No captions found for this video.")

          {:ok, info} ->
            Progress.update(user.id, task_id, "Saving \"#{info.title}\"...", 2, total)

            {:ok, source} =
              Content.create_source(user, %{
                url: url,
                type: "youtube",
                title: info.title,
                duration: info.duration,
                language: info.language
              })

            {:ok, transcript} =
              Content.create_transcript(source, %{
                language: info.language,
                status: "completed"
              })

            Content.insert_segments(transcript, info.segments)

            Progress.update(user.id, task_id, "Detecting level...", 3, total)
            detect_and_set_level(source, info.segments)
            Progress.complete(user.id, task_id, source.id, info.title)

          {:error, reason} ->
            Progress.error(user.id, task_id, "Failed: #{reason}")
        end

      existing ->
        Progress.complete(user.id, task_id, existing.id, existing.title)
    end
  end

  # --- Podcast (4 steps) ---

  defp do_process_podcast(user, url, title, task_id) do
    total = 4
    Progress.update(user.id, task_id, "Downloading audio...", 1, total)

    case Content.get_source_by_url(url) do
      nil ->
        {:ok, source} =
          Content.create_source(user, %{url: url, type: "podcast", title: title || "Processing..."})

        dest = Podcast.audio_dest_path(source.id, "mp3")

        case Podcast.fetch_and_transcribe(url, dest) do
          {:ok, info} ->
            Progress.update(user.id, task_id, "Saving transcript...", 3, total)
            audio_url = Podcast.audio_url_path(source.id, "mp3")

            Content.update_source(source, %{
              title: title || info.title,
              audio_url: audio_url,
              language: info.language
            })

            {:ok, transcript} =
              Content.create_transcript(source, %{
                language: info.language,
                status: "completed"
              })

            Content.insert_segments(transcript, info.segments)

            Progress.update(user.id, task_id, "Detecting level...", 4, total)
            detect_and_set_level(source, info.segments)
            Progress.complete(user.id, task_id, source.id, title || info.title)

          {:error, reason} ->
            Content.delete_source(source)
            Progress.error(user.id, task_id, "Failed: #{reason}")
        end

      existing ->
        Progress.complete(user.id, task_id, existing.id, existing.title)
    end
  end

  defp detect_and_set_level(source, segments) do
    case LevelDetector.detect(segments) do
      {:ok, level} -> Content.update_source(source, %{level: level})
      _ -> :ok
    end
  rescue
    _ -> :ok
  end
end
