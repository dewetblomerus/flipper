defmodule Flipper.NiftyStub do
  @moduledoc """
  A signed-in Nifty that answers each tool, and reports each call to the test.
  """

  alias Flipper.Nifty.Store

  def sign_in do
    Store.write_session(%{
      "access_token" => "token",
      "expires_at" => System.os_time(:second) + 3600,
      "signed_in_at" => System.os_time(:second)
    })
  end

  def predefined(attribute, member),
    do: enum(attribute, %{"type" => "predefined", "id" => member})

  def dynamic(attribute, external, name),
    do: enum(attribute, %{"type" => "dynamic", "externalId" => external, "name" => name})

  defp enum(attribute, member),
    do: %{"type" => "enum", "attributeId" => attribute, "members" => [member]}

  @doc """
  `overrides` maps a tool to a function of its arguments that returns its data.
  """
  def stub(overrides \\ %{}) do
    test = self()
    {:ok, applied} = Agent.start_link(fn -> false end)

    Req.Test.stub(Flipper.Nifty, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      case conn.method do
        "PUT" -> Plug.Conn.send_resp(conn, 200, "")
        _mcp -> mcp(conn, Jason.decode!(body), {test, applied, overrides})
      end
    end)
  end

  defp mcp(conn, %{"method" => "tools/call", "id" => id, "params" => params}, state) do
    %{"name" => name, "arguments" => arguments} = params
    {test, applied, overrides} = state
    send(test, {:nifty, name, arguments})

    result =
      case overrides do
        %{^name => fun} -> fun.(arguments)
        _ -> %{structuredContent: result(name, arguments, applied)}
      end

    Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: result})
  end

  defp mcp(conn, %{"id" => id}, _state),
    do: Req.Test.json(conn, %{jsonrpc: "2.0", id: id, result: %{}})

  defp mcp(conn, _notification, _state), do: Plug.Conn.send_resp(conn, 202, "")

  # The item shows its photos once the edits are applied.
  defp result("get_inventory_item", _arguments, applied) do
    listings =
      for {marketplace, id} <- [{"eBay", "listing_e"}, {"Poshmark", "listing_p"}],
          do: %{id: id, marketplace: marketplace, status: "DRAFTED"}

    images = if Agent.get(applied, & &1), do: ["img_1"], else: []
    %{item: %{listings: listings, imageIds: images}}
  end

  defp result("apply_item_edits_action", _arguments, applied) do
    Agent.update(applied, fn _ -> true end)
    %{status: "EXECUTED"}
  end

  defp result("search_categories", %{"marketplace" => "eBay"}, _applied) do
    %{
      categories: [
        %{id: "e1", name: "Work Lights", namePath: ["Home", "Lamps"]},
        %{id: "e2", name: "Other", namePath: ["Business"]}
      ]
    }
  end

  defp result("search_categories", _arguments, _applied),
    do: %{categories: [%{id: "p1", name: "Lanterns", namePath: ["Home", "Decor"]}]}

  defp result("get_category_attributes", %{"marketplace" => "eBay"}, _applied) do
    %{
      attributes: [
        attribute("offers", "Allow best offers?", [%{id: "no", name: "No"}]),
        attribute("type", "Type", [%{id: "flashlight", name: "Flashlight"}]),
        attribute("size", "Size", [], %{
          scales: [%{id: "uk", name: "UK"}, %{id: "us", name: "US"}]
        }),
        attribute("ship", "Shipping policy", [], %{dynamicProvider: %{id: "policies"}}),
        attribute("returns", "Return policy", []),
        %{id: "brand", name: "Brand", type: "enum", required: false}
      ]
    }
  end

  defp result("get_category_attributes", _arguments, _applied) do
    price = %{id: "price", name: "Original price", type: "numeric", required: true}
    %{attributes: [Map.put(price, :inputs, [%{id: "dollars"}])]}
  end

  defp result("search_attribute_members", _arguments, _applied) do
    members = [
      %{id: "large-uk", name: "Large", scaleId: "uk"},
      %{id: "large", name: "Large", scaleId: "us"},
      %{
        id: "small",
        name: "Small",
        scaleId: "us",
        availableWhen: [%{attributeId: "type", members: [%{id: "lantern", name: "Lantern"}]}]
      }
    ]

    %{attribute: %{id: "size", members: members}}
  end

  defp result("load_dynamic_attributes", _arguments, _applied) do
    %{
      attributes: [
        %{
          id: "ship",
          members: [policy("111", "Ground $6.99"), policy("222", "Ground $8.99")]
        },
        %{
          id: "returns",
          members: [policy("333", "Returns Accepted,Buyer,30 Days,Money Back,Int")]
        }
      ]
    }
  end

  defp result("create_draft_item", _arguments, _applied), do: %{itemId: "item_1"}
  defp result("edit_item", _arguments, _applied), do: %{errors: [], marketplacesToRepublish: []}
  defp result("get_pending_edits", _arguments, _applied), do: %{pendingEdits: []}

  defp result("get_photo_upload_url", _arguments, _applied),
    do: %{uploadId: "upl_1", uploadUrl: "https://upload.test/1", contentType: "image/jpeg"}

  defp attribute(id, name, members, more \\ %{}) do
    Map.merge(
      %{
        id: id,
        name: name,
        type: "enum",
        required: true,
        members: members,
        allowsCustomMembers: false
      },
      more
    )
  end

  defp policy(id, name),
    do: %{id: "member-#{id}", externalId: id, name: name, type: "dynamic"}
end
