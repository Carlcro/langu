defmodule LanguWeb.ProgressHook do
  @moduledoc """
  LiveView on_mount hook that subscribes to content progress PubSub
  and manages the tasks assign for ProgressNotifications component.
  """

  import Phoenix.LiveView
  import Phoenix.Component

  alias Langu.Content.Progress

  def on_mount(:default, _params, _session, socket) do
    socket = assign(socket, :bg_tasks, %{})

    if connected?(socket) do
      case socket.assigns do
        %{current_scope: %{user: %{id: user_id}}} ->
          Progress.subscribe(user_id)

        _ ->
          :ok
      end
    end

    {:cont,
     socket
     |> attach_hook(:progress_handler, :handle_info, &handle_progress/2)
     |> attach_hook(:progress_events, :handle_event, &handle_event/3)}
  end

  defp handle_progress({:progress, task_id, step, current, total}, socket) do
    tasks = socket.assigns.bg_tasks
    existing = Map.get(tasks, task_id, %{title: "Processing...", status: :in_progress, message: step, current: 0, total: 0})

    task = %{existing |
      message: step,
      status: :in_progress,
      current: current || existing.current,
      total: total || existing.total
    }

    {:halt, assign(socket, bg_tasks: Map.put(tasks, task_id, task))}
  end

  defp handle_progress({:progress_complete, task_id, source_id, title}, socket) do
    tasks = socket.assigns.bg_tasks
    existing = Map.get(tasks, task_id, %{current: 0, total: 0})

    task = %{
      title: title || "Content ready",
      status: :complete,
      message: "Ready to play!",
      source_id: source_id,
      current: existing.total,
      total: existing.total
    }

    {:halt, assign(socket, bg_tasks: Map.put(tasks, task_id, task))}
  end

  defp handle_progress({:progress_error, task_id, reason}, socket) do
    tasks = socket.assigns.bg_tasks
    existing = Map.get(tasks, task_id, %{current: 0, total: 0})

    task = %{
      title: "Generation failed",
      status: :error,
      message: String.slice(to_string(reason), 0, 100),
      current: existing.current,
      total: existing.total
    }

    {:halt, assign(socket, bg_tasks: Map.put(tasks, task_id, task))}
  end

  defp handle_progress(_message, socket) do
    {:cont, socket}
  end

  defp handle_event("dismiss_task", %{"task-id" => task_id}, socket) do
    tasks = Map.delete(socket.assigns.bg_tasks, task_id)
    {:halt, assign(socket, bg_tasks: tasks)}
  end

  defp handle_event(_event, _params, socket) do
    {:cont, socket}
  end
end
