defmodule MlAccountsWeb.MailFailureTest do
  @moduledoc """
  E-mails impossibles ou en panne : aucun appel ne plante, rien n'est annoncé comme envoyé, et l'inscription ne crée
  pas de compte impossible à confirmer.
  """
  # configuration globale du mailer modifiée le temps d'un test : module synchrone
  use MlAccountsWeb.ConnCase, async: false
  alias MlAccounts.{Repo, User}

  @moduletag :capture_log

  # Reproduit la production d'avant : le processus de stockage du mailer n'existe pas, l'envoi fait sortir l'appelant.
  defmodule ExitingAdapter do
    use Swoosh.Adapter

    @impl true
    def deliver(_email, _config), do: exit(:noproc)
  end

  @new %{
    "email" => "new.reader@example.test",
    "username" => "new_reader",
    "password" => "twelve chars"
  }

  setup do
    saved = Application.get_env(:accounts, MlAccounts.Mailer)

    on_exit(fn ->
      Application.put_env(:accounts, MlAccounts.Mailer, saved)
      Application.delete_env(:accounts, :mail_configured)
    end)
  end

  defp post_json(path, params, user_id \\ nil),
    do: build_conn() |> internal(user_id) |> post(path, params)

  defp notification_email(user, actor) do
    build_conn()
    |> put_req_header(
      "authorization",
      "Bearer " <> MlShared.InternalToken.sign("notifications", nil)
    )
    |> put_req_header("content-type", "application/json")
    |> post(
      "/api/internal/users/#{user.id}/notification-email",
      Jason.encode!(%{
        "kind" => "message_received",
        "actor_id" => actor.id,
        "count" => 1,
        "params" => %{"conversation_id" => Ecto.UUID.generate(), "conversation_kind" => "direct"}
      })
    )
  end

  describe "no mail provider configured" do
    setup do
      Application.put_env(:accounts, :mail_configured, false)
    end

    test "sign-up is refused with a clear code and creates no account" do
      assert %{"error" => "mail_unavailable"} =
               post_json("/api/users", @new) |> json_response(503)

      refute Repo.get_by(User, email: "new.reader@example.test")
    end

    test "confirmation resend and password reset say so, for known and unknown addresses alike" do
      user = user_fixture()

      for email <- [user.email, "nobody@example.test"] do
        assert %{"error" => "mail_unavailable"} =
                 post_json("/api/users/resend-confirmation", %{email: email})
                 |> json_response(503)

        assert %{"error" => "mail_unavailable"} =
                 post_json("/api/password-resets", %{email: email}) |> json_response(503)
      end
    end

    test "an e-mail change is refused before anything changes" do
      user = user_fixture()
      params = %{email: "other.home@example.test", password: password()}

      assert %{"error" => "mail_unavailable"} =
               post_json("/api/me/email", params, user.id) |> json_response(503)

      assert Repo.get!(User, user.id).email == user.email
    end

    test "a notification e-mail is abandoned (409), so the notifications service doesn't retry" do
      user = user_fixture()
      actor = user_fixture()

      assert %{"error" => "mail_not_configured"} =
               notification_email(user, actor) |> json_response(409)
    end
  end

  describe "a provider that crashes" do
    setup do
      Application.put_env(:accounts, MlAccounts.Mailer, adapter: ExitingAdapter)
    end

    test "sign-up creates the account and reports that the confirmation e-mail failed" do
      assert %{"user" => %{"confirmed" => false}, "confirmation_email" => "failed"} =
               post_json("/api/users", @new) |> json_response(201)

      # le membre peut redemander le lien plus tard : la demande répond normalement
      assert post_json("/api/users/resend-confirmation", %{email: @new["email"]}).status == 204
    end

    test "a password reset still answers 204 (no account enumeration) without crashing" do
      user = user_fixture()
      assert post_json("/api/password-resets", %{email: user.email}).status == 204
    end

    test "an e-mail change reports the failure" do
      user = user_fixture()
      params = %{email: "other.home@example.test", password: password()}

      assert %{"error" => "mail_failed"} =
               post_json("/api/me/email", params, user.id) |> json_response(503)
    end

    test "a notification e-mail answers 503 so that it can be retried" do
      user = user_fixture()
      actor = user_fixture()

      assert %{"error" => "mailer_unavailable"} =
               notification_email(user, actor) |> json_response(503)
    end
  end
end
