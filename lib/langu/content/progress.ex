defmodule Langu.Content.Progress do
  @moduledoc """
  Broadcasts content creation progress to users via PubSub.
  Persists active tasks in ETS (owned by ProgressStore GenServer)
  so they survive page refreshes.
  """

  @topic_prefix "content_progress"
  @library_topic_prefix "library_updates"
  @table :langu_tasks
  # Tasks expire from ETS after 5 minutes
  @task_ttl_seconds 300

  def subscribe(user_id) do
    Phoenix.PubSub.subscribe(Langu.PubSub, "#{@topic_prefix}:#{user_id}")
  end

  def subscribe_library(user_id) do
    Phoenix.PubSub.subscribe(Langu.PubSub, "#{@library_topic_prefix}:#{user_id}")
  end

  def broadcast(user_id, message) do
    Phoenix.PubSub.broadcast(Langu.PubSub, "#{@topic_prefix}:#{user_id}", message)
  end

  @doc """
  Broadcasts a progress step update with step number and total.
  """
  def update(user_id, task_id, step, current \\ nil, total \\ nil) do
    store_task(user_id, task_id, %{
      title: "Processing...",
      status: :in_progress,
      message: step,
      current: current || 0,
      total: total || 0
    })

    broadcast(user_id, {:progress, task_id, step, current, total})
  end

  @doc """
  Broadcasts that a task completed successfully.
  Also notifies the library to refresh.
  """
  def complete(user_id, task_id, source_id, title) do
    store_task(user_id, task_id, %{
      title: title || "Content ready",
      status: :complete,
      message: "Ready to play!",
      source_id: source_id,
      current: 0,
      total: 0
    })

    broadcast(user_id, {:progress_complete, task_id, source_id, title})
    Phoenix.PubSub.broadcast(Langu.PubSub, "#{@library_topic_prefix}:#{user_id}", :library_updated)
  end

  @doc """
  Broadcasts that a task failed.
  """
  def error(user_id, task_id, reason) do
    store_task(user_id, task_id, %{
      title: "Generation failed",
      status: :error,
      message: String.slice(to_string(reason), 0, 100),
      current: 0,
      total: 0
    })

    broadcast(user_id, {:progress_error, task_id, reason})
  end

  @doc """
  Returns active tasks for a user from ETS (survives LiveView refresh).
  Automatically cleans up expired tasks.
  """
  def get_active_tasks(user_id) do
    if :ets.whereis(@table) == :undefined do
      %{}
    else
      now = System.monotonic_time(:second)

      :ets.match_object(@table, {{user_id, :_}, :_})
      |> Enum.reduce(%{}, fn {{_uid, task_id}, task}, acc ->
        if now - task.updated_at < @task_ttl_seconds do
          Map.put(acc, task_id, Map.delete(task, :updated_at))
        else
          :ets.delete(@table, {user_id, task_id})
          acc
        end
      end)
    end
  end

  @doc """
  Removes a task from the ETS store (on dismiss).
  """
  def dismiss_task(user_id, task_id) do
    if :ets.whereis(@table) != :undefined do
      :ets.delete(@table, {user_id, task_id})
    end
  end

  defp store_task(user_id, task_id, task) do
    if :ets.whereis(@table) != :undefined do
      :ets.insert(@table, {{user_id, task_id}, Map.put(task, :updated_at, System.monotonic_time(:second))})
    end
  end
end
