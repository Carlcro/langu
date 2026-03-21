defmodule LanguWeb.ProgressNotifications do
  @moduledoc """
  Floating progress notifications for background content generation tasks.
  Positioned top-right to align with flash notifications.
  """
  use LanguWeb, :html

  attr :tasks, :map, required: true

  def progress_toasts(assigns) do
    ~H"""
    <div
      :if={@tasks != %{}}
      id="progress-notifications"
      class="fixed top-20 right-4 z-50 flex flex-col gap-2.5 w-80"
    >
      <div
        :for={{task_id, task} <- @tasks}
        id={"task-#{task_id}"}
        class={[
          "rounded-xl border shadow-lg backdrop-blur-sm transition-all duration-300",
          task_border_class(task.status)
        ]}
      >
        <div class="px-4 py-3 space-y-2.5">
          <%!-- Header row: icon + title + dismiss --%>
          <div class="flex items-center gap-2.5">
            <span
              :if={task.status == :in_progress}
              class="loading loading-spinner loading-xs shrink-0 text-primary"
            />
            <.icon
              :if={task.status == :complete}
              name="hero-check-circle-solid"
              class="size-4 shrink-0 text-success"
            />
            <.icon
              :if={task.status == :error}
              name="hero-exclamation-triangle-solid"
              class="size-4 shrink-0 text-error"
            />

            <p class="text-sm font-semibold truncate flex-1">{task.title}</p>

            <button
              phx-click="dismiss_task"
              phx-value-task-id={task_id}
              class="btn btn-xs btn-ghost btn-circle opacity-30 hover:opacity-100 transition-opacity -mr-1"
              aria-label="Dismiss"
            >
              <.icon name="hero-x-mark" class="size-3" />
            </button>
          </div>

          <%!-- Status message --%>
          <p class={["text-xs leading-relaxed", task_text_class(task.status)]}>
            {task.message}
          </p>

          <%!-- Progress bar (only for in-progress with meaningful totals) --%>
          <div :if={task.status == :in_progress && task.total > 0} class="space-y-1">
            <div class="w-full h-1.5 rounded-full bg-base-content/5 overflow-hidden">
              <div
                class="h-full rounded-full bg-primary transition-all duration-500 ease-out"
                style={"width: #{progress_percent(task.current, task.total)}%"}
              />
            </div>
            <p class="text-[10px] text-base-content/30 text-right tabular-nums">
              Step {task.current} of {task.total}
            </p>
          </div>

          <%!-- Play button on completion --%>
          <button
            :if={task.status == :complete && task[:source_id]}
            phx-click="open_completed_task"
            phx-value-task-id={task_id}
            phx-value-source-id={task.source_id}
            class="flex items-center justify-center gap-1.5 w-full py-1.5 rounded-lg text-xs font-semibold text-success bg-success/10 hover:bg-success/20 transition-colors cursor-pointer"
          >
            <.icon name="hero-play-solid" class="size-3.5" /> Listen now
          </button>
        </div>
      </div>
    </div>
    """
  end

  defp task_border_class(:in_progress), do: "bg-base-100/95 border-primary/20"
  defp task_border_class(:complete), do: "bg-base-100/95 border-success/30"
  defp task_border_class(:error), do: "bg-base-100/95 border-error/30"
  defp task_border_class(_), do: "bg-base-100/95 border-base-300"

  defp task_text_class(:in_progress), do: "text-base-content/50"
  defp task_text_class(:complete), do: "text-success"
  defp task_text_class(:error), do: "text-error/80"
  defp task_text_class(_), do: "text-base-content/50"

  defp progress_percent(current, total) when total > 0, do: round(current / total * 100)
  defp progress_percent(_, _), do: 0
end
