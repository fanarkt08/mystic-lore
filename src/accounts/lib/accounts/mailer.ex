defmodule MlAccounts.Mailer do
  @moduledoc """
  E-mails du service. `send_email/1` ne lève jamais d'exception et ne fait jamais sortir l'appelant :
  un fournisseur absent ou en panne rend `{:error, raison}`.
  """
  use Swoosh.Mailer, otp_app: :accounts
  require Logger

  @doc "Vrai si un moyen d'envoi est configuré (toujours vrai hors production)."
  def configured?, do: Application.get_env(:accounts, :mail_configured, true)

  @doc "Envoie l'e-mail : `{:ok, meta}`, `{:error, :not_configured}` ou `{:error, :delivery_failed}`."
  def send_email(%Swoosh.Email{} = email) do
    if configured?(), do: safe_deliver(email), else: {:error, :not_configured}
  end

  # La raison détaillée peut citer le destinataire : seul son type est journalisé.
  defp safe_deliver(email) do
    case deliver(email) do
      {:ok, _} = ok ->
        ok

      {:error, reason} ->
        Logger.error("mailer refused the e-mail: #{summary(reason)}")
        {:error, :delivery_failed}
    end
  rescue
    exception ->
      Logger.error("mailer raised #{inspect(exception.__struct__)}")
      {:error, :delivery_failed}
  catch
    :exit, _reason ->
      Logger.error("mailer process exited")
      {:error, :delivery_failed}
  end

  defp summary({status, _body}) when is_integer(status), do: "HTTP #{status}"
  defp summary(_reason), do: "provider error"
end
