defmodule Langu.Content.ProgressStore do
  @moduledoc """
  A supervised process that owns the ETS table for progress task persistence.
  ETS tables are destroyed when their owner process dies, so this GenServer
  ensures the table outlives individual LiveView processes.
  """

  use GenServer

  @table :langu_tasks

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, :ok, name: __MODULE__)
  end

  @impl true
  def init(:ok) do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:named_table, :public, :set])
    end

    {:ok, %{}}
  end
end
