defmodule Langu.Content.Progress do
  @moduledoc """
  Broadcasts content creation progress to users via PubSub.
  Allows users to navigate freely while content is being generated.
  """

  @topic_prefix "content_progress"

  def subscribe(user_id) do
    Phoenix.PubSub.subscribe(Langu.PubSub, "#{@topic_prefix}:#{user_id}")
  end

  def broadcast(user_id, message) do
    Phoenix.PubSub.broadcast(Langu.PubSub, "#{@topic_prefix}:#{user_id}", message)
  end

  @doc """
  Broadcasts a progress step update with step number and total.
  """
  def update(user_id, task_id, step, current \\ nil, total \\ nil) do
    broadcast(user_id, {:progress, task_id, step, current, total})
  end

  @doc """
  Broadcasts that a task completed successfully.
  """
  def complete(user_id, task_id, source_id, title) do
    broadcast(user_id, {:progress_complete, task_id, source_id, title})
  end

  @doc """
  Broadcasts that a task failed.
  """
  def error(user_id, task_id, reason) do
    broadcast(user_id, {:progress_error, task_id, reason})
  end
end
