defmodule LanguWeb.ProgressNotifications do
  @moduledoc """
  Function component that renders floating progress notifications with progress bars.
  Reads from the @bg_tasks assign managed by ProgressHook.
  """
  use LanguWeb, :html

  attr :tasks, :map, required: true

  def progress_toasts(assigns) do
    ~H"""
    <div
      :if={@tasks != %{}}
      id="progress-notifications"
      class="fixed bottom-4 right-4 z-50 flex flex-col gap-3 w-80"
    >
      <div
        :for={{task_id, task} <- @tasks}
        id={"task-#{task_id}"}
        class={[
          "card shadow-xl transition-all duration-300 border",
          task.status == :in_progress && "bg-base-100 border-info/30",
          task.status == :complete && "bg-base-100 border-success/30",
          task.status == :error && "bg-base-100 border-error/30"
        ]}
      >
        <div class="card-body p-4 gap-2">
          <div class="flex items-start gap-2">
            <span :if={task.status == :in_progress} class="loading loading-spinner loading-xs shrink-0 mt-0.5 text-info" />
            <.icon :if={task.status == :complete} name="hero-check-circle" class="size-4 shrink-0 mt-0.5 text-success" />
            <.icon :if={task.status == :error} name="hero-exclamation-circle" class="size-4 shrink-0 mt-0.5 text-error" />

            <div class="flex-1 min-w-0">
              <p class="text-sm font-semibold truncate">{task.title}</p>
            </div>

            <button
              phx-click="dismiss_task"
              phx-value-task-id={task_id}
              class="btn btn-xs btn-ghost btn-circle opacity-50 hover:opacity-100"
            >
              <.icon name="hero-x-mark" class="size-3" />
            </button>
          </div>

          <p class={[
            "text-xs",
            task.status == :in_progress && "text-info",
            task.status == :complete && "text-success",
            task.status == :error && "text-error"
          ]}>
            {task.message}
          </p>

          <%!-- Progress bar --%>
          <div :if={task.total > 0} class="w-full">
            <progress
              class={[
                "progress w-full h-2",
                task.status == :in_progress && "progress-info",
                task.status == :complete && "progress-success",
                task.status == :error && "progress-error"
              ]}
              value={task.current}
              max={task.total}
            />
            <p class="text-xs text-base-content/40 mt-0.5 text-right">
              {task.current}/{task.total}
            </p>
          </div>

          <.link
            :if={task.status == :complete}
            navigate={~p"/player/#{task.source_id}"}
            class="btn btn-sm btn-success btn-outline w-full mt-1"
          >
            <.icon name="hero-play" class="size-4" /> Open in Player
          </.link>
        </div>
      </div>
    </div>
    """
  end
end
