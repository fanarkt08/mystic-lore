defmodule MysticWeb.SitemapController do
  @moduledoc "Plan du site pour les moteurs de recherche : les pages publiques et les aventures du catalogue."
  use MysticWeb, :controller

  @public ~w(/ /adventures /community /help /contact /register /login /legal /legal/privacy /legal/terms
             /legal/cookies /legal/accessibility)

  def show(conn, _params) do
    # sans learning, le plan garde les pages publiques plutôt que d'échouer
    adventures =
      case MlShared.Client.get(:learning, "/api/adventures") do
        {:ok, %{"entries" => entries}} ->
          for %{"slug" => slug} <- entries, do: "/adventures/" <> slug

        _ ->
          []
      end

    base = MysticWeb.Endpoint.url()

    urls =
      for path <- @public ++ adventures,
          do: ["  <url><loc>", xml_escape(base <> path), "</loc></url>\n"]

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, [
      ~s(<?xml version="1.0" encoding="UTF-8"?>\n),
      ~s(<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n),
      urls,
      "</urlset>\n"
    ])
  end

  @doc "robots.txt : tout est indexable sauf l'espace des membres, et le plan du site est indiqué."
  def robots(conn, _params) do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(200, """
    User-agent: *
    Disallow: /dashboard
    Disallow: /settings
    Disallow: /messages
    Disallow: /admin
    Sitemap: #{MysticWeb.Endpoint.url()}/sitemap.xml
    """)
  end

  defp xml_escape(text),
    do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
