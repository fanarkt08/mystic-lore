defmodule MysticWeb.SitemapControllerTest do
  use MysticWeb.ConnCase, async: true

  test "the sitemap lists the public pages and the adventures of the catalogue", %{conn: conn} do
    stub_api(%{
      {"GET", "/api/adventures"} =>
        {200,
         %{"entries" => [%{"slug" => "la-foret-des-murmures"}, %{"slug" => "l-atlas-celeste"}]}}
    })

    conn = get(conn, ~p"/sitemap.xml")
    assert ["application/xml" <> _] = get_resp_header(conn, "content-type")
    xml = response(conn, 200)

    assert xml =~ ~s(<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">)
    assert xml =~ "/adventures/la-foret-des-murmures</loc>"
    assert xml =~ "/legal/privacy</loc>"
    refute xml =~ "/dashboard"
  end

  test "learning unreachable: the public pages are still listed", %{conn: conn} do
    stub_api(%{{"GET", "/api/adventures"} => :unavailable})
    xml = conn |> get(~p"/sitemap.xml") |> response(200)
    assert xml =~ "/adventures</loc>"
    refute xml =~ "/adventures/"
  end

  test "robots.txt points to the sitemap and keeps the member area out of search engines", %{
    conn: conn
  } do
    text = conn |> get(~p"/robots.txt") |> response(200)
    assert text =~ ~r{Sitemap: http.*/sitemap.xml}
    assert text =~ "Disallow: /settings"
  end

  test "every page carries a description for search engines", %{conn: conn} do
    stub_api(%{})
    html = conn |> get(~p"/login") |> html_response(200)
    assert html =~ ~s(<meta name="description" content="Short lessons that begin with a story)
  end
end
