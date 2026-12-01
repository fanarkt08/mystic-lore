defmodule MysticWeb.Uploads do
  @moduledoc "Fichiers téléversés par LiveView (un seul par champ), lus seulement une fois leur envoi terminé."
  import Phoenix.LiveView, only: [uploaded_entries: 2, consume_uploaded_entries: 3]

  @doc "`{:ok, contenu}` si le fichier est arrivé, `:uploading` si son envoi continue, `:none` sans fichier choisi."
  def read(socket, name) do
    case uploaded_entries(socket, name) do
      {_done, [_ | _]} ->
        :uploading

      {[_entry], []} ->
        [bytes] =
          consume_uploaded_entries(socket, name, fn %{path: path}, _entry ->
            {:ok, File.read!(path)}
          end)

        {:ok, bytes}

      {[], []} ->
        :none
    end
  end
end
