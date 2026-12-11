# Adds the canned descriptions to an empty table, from the seller's eBay description
# templates. A person edits them on /descriptions, so seeds never overwrite.
#
# In dev, `mix run` boots the app, and its boot import reads eBay. Run this without it:
#
#     mix run --no-start -e 'Application.ensure_all_started(:ecto_sql); Flipper.Repo.start_link(); Code.require_file("priv/repo/seeds.exs")'

alias Flipper.Descriptions

if Descriptions.list_canned() == [] do
  for attrs <- [
        %{
          title: "Towels",
          body: """
          Gently Pre-owned, but do keep in mind this is a vintage item, it will have some signs of aging or wear of use. There are some loose threads here and there as to be expected and shown in photos.

          Please be sure to ZOOM into photos to see details and (if provided) measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.
          """
        },
        %{
          title: "Vintage",
          body: """
          Gently Pre-owned, but do keep in mind this is a vintage item, it will have some signs of aging or wear of use.

          Please be sure to ZOOM into photos to see details and (if provided) measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.
          """
        },
        %{
          title: "New!",
          body: """
          This item is 100% Brand New, unused.

          Please be sure to ZOOM into photos to see details and (if provided) measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.
          """
        },
        %{
          title: "Clothing",
          body: """
          Gently Pre-owned, but do keep in mind this is a used item and may show some signs of wear. No rips, tears, or stains unless explicitly noted in the photos or description.

          Zipper checked, working.

          Please be sure to ZOOM in to see the measurements in the photos to ensure a proper fit.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.

          This item comes from a smoke-free home and will be packaged with care. Tracking number is provided upon shipment for your peace of mind.
          """
        },
        %{
          title: "Clothing - Stain",
          body: """
          Gently Pre-owned, but do keep in mind this is a used item and may show some signs of wear. No rips, tears, or stains unless explicitly noted in the photos or description.

          👉🏼 Note the last photo with a small slight blemish I noticed. I have not tried to launder it, it could be an easy fix. Price is competitive and best offer on as a result.

          Please be sure to ZOOM into photos to see details and (if provided) measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.

          I package and ship quickly usually same day or next business day if your order was placed later in the day. This item comes from a smoke-free home and will be packaged with care. Tracking number is provided upon shipment for your peace of mind.

          My goal is to get your item out the door and on its way to you as quickly as possible. I'm a small-scale seller who doesn't have dozens of orders to process each day, so yours is important to me!
          """
        },
        %{
          title: "Nightgowns",
          body: """
          Gently Pre-owned, but do keep in mind this is a vintage item, it will have some signs of aging or wear of use.

          That said, it is IMMACULATE and closely inspected:

          - Lace is pristine, not discolored or broken
          - This is an authentic rare piece from a collector who had the most expansive jaw-dropping collection I've ever seen.
          - Clean, crisp, barely worn, incredible pieces. I would dare say 'Museum Quality' if you are familiar with that term in the antique world.
          - At the time of listing, I had several more from his designer and in this size, search my store if you want to treat yourself to more than just one and save on shipping.
          - Will ship with insurance in rain/weather protection packaging
          - Tinest flaw shown in the ________

          Truly a one-of-a-kind piece for any curated collection or thoughtful gift.

          - Please be sure to ZOOM into photos to see details and measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.

          I package and ship quickly usually same day or next business day if your order was placed later in the day. This item comes from a smoke-free home and will be packaged with care. Tracking number is provided upon shipment for your peace of mind.

          My goal is to get your item out the door and on its way to you as quickly as possible. I'm a small-scale seller who doesn't have dozens of orders to process each day, so yours is important to me!
          """
        },
        %{
          title: "Book",
          body: """
          Gently Pre-owned, but in great condition. It will have some signs of aging or wear of use. That said, it seems unused to me. I can't check every page, but I see no writing, highlighting, or creasing. Crisp pages. Not read or flipped through much.

          Note the last photos for any obvious imperfections pointed out.

          ----Gently Pre-owned, but in need of repairs and TLC. It will have some signs of aging or wear of use and age/improper storage. It has been well read & loved. A perfect candidate for rebinding. Does have some writing throughout, but not excessive. The embroidered hanky is the best. If you know, you know.

          Look carefully at the photos. Selling AS IS.

          _____

          Please be sure to ZOOM into photos to see details and (if provided) measurements.

          This is the actual photo of the actual item(s) you are buying, not a stock photo. Each item is inspected as if I were buying it ourselves and I try to give you as accurate a description as possible using both words or photos. Included are as many well-lit photos as possible so you can examine them closely for any details or defects.

          Please let me know if you have any questions. I'm here to help you decide with confidence.

          I'm a 100% US seller based in Atlanta, Georgia.

          I package and ship quickly usually same day or next business day if your order was placed later in the day. This item comes from a smoke-free home and will be packaged with care. Tracking number is provided upon shipment for your peace of mind.

          My goal is to get your item out the door and on its way to you as quickly as possible. I'm a small-scale seller who doesn't have dozens of orders to process each day, so yours is important to me!
          """
        }
      ] do
    {:ok, _canned} = Descriptions.create_canned(Map.update!(attrs, :body, &String.trim/1))
  end
end
