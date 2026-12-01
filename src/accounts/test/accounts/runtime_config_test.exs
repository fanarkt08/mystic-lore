defmodule MlAccounts.RuntimeConfigTest do
  @moduledoc "Lecture de `config/runtime.exs` comme au démarrage, pour le dossier de stockage."
  # variables d'environnement du système modifiées le temps d'un test : module synchrone
  use ExUnit.Case, async: false

  @runtime Path.expand("../../config/runtime.exs", __DIR__)
  @var "ACCOUNTS_STORAGE_DIR"
  @prod %{
    "DATABASE_URL" => "ecto://user:pass@localhost/ml_accounts",
    "SECRET_KEY_BASE" => String.duplicate("k", 64)
  }

  @mail_vars ~w(MAIL_PROVIDER MAIL_API_KEY MAIL_FROM)

  setup do
    saved = Map.new([@var | Map.keys(@prod)] ++ @mail_vars, &{&1, System.get_env(&1)})
    Enum.each(@mail_vars, &System.delete_env/1)

    on_exit(fn ->
      Enum.each(saved, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end)
  end

  defp read(env, vars) do
    System.delete_env(@var)
    Enum.each(vars, fn {name, value} -> System.put_env(name, value) end)
    @runtime |> Config.Reader.read!(env: env, target: :host) |> get_in([:accounts, :storage_dir])
  end

  test "an empty or blank value counts as absent: the default directory of the environment is kept" do
    assert read(:dev, %{}) == nil
    assert read(:dev, %{@var => ""}) == nil
    assert read(:dev, %{@var => "   "}) == nil
  end

  test "an absolute directory is used" do
    assert read(:dev, %{@var => "/var/lib/mysticlore/accounts"}) == "/var/lib/mysticlore/accounts"
  end

  test "a relative directory is refused: nothing is ever written to the current directory" do
    assert_raise RuntimeError, ~r/ACCOUNTS_STORAGE_DIR must be an absolute path/, fn ->
      read(:dev, %{@var => "storage"})
    end
  end

  test "in production, a missing or empty directory refuses to start with a clear message" do
    for value <- [nil, "", " "] do
      vars = if value, do: Map.put(@prod, @var, value), else: @prod

      assert_raise RuntimeError, ~r/ACCOUNTS_STORAGE_DIR is missing or empty/, fn ->
        read(:prod, vars)
      end
    end

    assert read(:prod, Map.put(@prod, @var, "/data/accounts")) == "/data/accounts"
  end

  describe "e-mail provider in production" do
    @base Map.put(@prod, "ACCOUNTS_STORAGE_DIR", "/data/accounts")

    defp accounts(vars) do
      Enum.each(vars, fn {name, value} -> System.put_env(name, value) end)
      @runtime |> Config.Reader.read!(env: :prod, target: :host) |> Keyword.fetch!(:accounts)
    end

    test "without MAIL_PROVIDER, the service starts and says that no e-mail can be sent" do
      assert accounts(@base)[:mail_configured] == false
    end

    test "a supported provider is configured with its key and a verified sender" do
      config =
        accounts(
          Map.merge(@base, %{
            "MAIL_PROVIDER" => " Brevo ",
            "MAIL_API_KEY" => "key-from-the-server-env",
            "MAIL_FROM" => "sender@example.org"
          })
        )

      assert config[:mail_configured] == true
      assert config[MlAccounts.Mailer][:adapter] == Swoosh.Adapters.Brevo
      assert config[MlAccounts.Mailer][:api_key] == "key-from-the-server-env"
    end

    test "an unknown provider, a missing key or a test sender refuse to start" do
      assert_raise RuntimeError, ~r/MAIL_PROVIDER=carrier-pigeon is not supported/, fn ->
        accounts(Map.merge(@base, %{"MAIL_PROVIDER" => "carrier-pigeon", "MAIL_API_KEY" => "k"}))
      end

      System.delete_env("MAIL_API_KEY")

      assert_raise RuntimeError, ~r/MAIL_API_KEY is missing/, fn ->
        accounts(Map.merge(@base, %{"MAIL_PROVIDER" => "resend", "MAIL_FROM" => "a@example.org"}))
      end

      assert_raise RuntimeError, ~r/MAIL_FROM must be a sender address/, fn ->
        accounts(
          Map.merge(@base, %{
            "MAIL_PROVIDER" => "postmark",
            "MAIL_API_KEY" => "k",
            "MAIL_FROM" => "no-reply@mysticlore.test"
          })
        )
      end
    end
  end
end
