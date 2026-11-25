--[[
  MIT License

  Copyright (c) 2026 Michael Wiesendanger

  Permission is hereby granted, free of charge, to any person obtaining a copy
  of this software and associated documentation files (the "Software"), to deal
  in the Software without restriction, including without limitation the rights
  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
  copies of the Software, and to permit persons to whom the Software is
  furnished to do so, subject to the following conditions:

  The above copyright notice and this permission notice shall be included in all
  copies or substantial portions of the Software.

  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
  SOFTWARE.
]]--

--[[
  Spec for the item filtering in code/ItemManager.lua GetItemsForInventoryType - the source of
  both the trinketMenu and the gearBar change menu.

  Covered:
    - the quality filter drops items below the configured quality
    - items with an onUse effect are listed regardless of the quality filter (engineering
      trinkets are of common quality)
    - items whose data is not yet cached by the client are requested and the menus refresh once
      GET_ITEM_INFO_RECEIVED delivered the data (itemManager.OnItemInfoReceived)

  The bag contents come from a stubbed mod.itemLocationCache.GetBagEntries; item data from a
  per-test `itemInfoById` fixture backing the C_Item stubs.
]]--

local wowStubs = require("WowStubs")

describe("ItemManager GetItemsForInventoryType", function()
  local itemManager
  local restore
  local previousModules
  -- list of { bagNumber, bagPos, itemId, enchantId } entries returned by the location cache stub
  local bagEntries
  -- itemId -> { name, quality, equipSlot, icon, spellId }
  local itemInfoById
  -- backs the mod.configuration stub
  local filterItemQuality
  -- itemIds passed to C_Item.RequestLoadItemDataByID
  local requestedItemIds
  -- number of menu refreshes requested through itemManager.RequestBagUpdate
  local bagUpdateRequests

  local TRINKET = { "INVTYPE_TRINKET" }

  local function addBagItem(itemId, info)
    itemInfoById[itemId] = info
    table.insert(bagEntries, { bagNumber = 0, bagPos = #bagEntries + 1, itemId = itemId })
  end

  local function listedIds(items)
    local ids = {}

    for i = 1, #items do
      ids[i] = items[i].id
    end

    return ids
  end

  before_each(function()
    bagEntries = {}
    itemInfoById = {}
    filterItemQuality = 2
    requestedItemIds = {}
    bagUpdateRequests = 0

    previousModules = {
      logger = rggm.logger,
      configuration = rggm.configuration,
      itemLocationCache = rggm.itemLocationCache,
      itemManager = rggm.itemManager
    }

    restore = wowStubs.install({
      C_Item = {
        GetItemInfo = function(itemId)
          local info = itemInfoById[itemId]
          if not info then return nil end
          return info.name, nil, info.quality, nil, nil, nil, nil, nil, info.equipSlot, info.icon
        end,
        GetItemSpell = function(itemId)
          local info = itemInfoById[itemId]
          if not info or not info.spellId then return nil end
          return info.name .. " effect", info.spellId
        end,
        RequestLoadItemDataByID = function(itemId)
          table.insert(requestedItemIds, itemId)
        end
      }
    })

    rggm.logger = {
      LogDebug = function() end,
      LogWarn = function() end,
      LogError = function() end
    }
    rggm.configuration = {
      GetFilterItemQuality = function() return filterItemQuality end
    }

    dofile("code/ItemManager.lua")
    itemManager = rggm.itemManager
    itemManager.RequestBagUpdate = function() bagUpdateRequests = bagUpdateRequests + 1 end

    rggm.itemLocationCache = {
      GetBagEntries = function() return bagEntries end
    }
  end)

  after_each(function()
    restore()

    rggm.logger = previousModules.logger
    rggm.configuration = previousModules.configuration
    rggm.itemLocationCache = previousModules.itemLocationCache
    rggm.itemManager = previousModules.itemManager
  end)

  describe("quality filter", function()
    it("lists an item at or above the configured quality", function()
      addBagItem(100, { name = "Green Trinket", quality = 2, equipSlot = "INVTYPE_TRINKET", icon = 1 })

      assert.are.same({ 100 }, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
    end)

    it("drops an item below the configured quality without an onUse effect", function()
      addBagItem(101, { name = "White Trinket", quality = 1, equipSlot = "INVTYPE_TRINKET", icon = 1 })

      assert.are.same({}, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
    end)

    it("lists an item below the configured quality when it has an onUse effect", function()
      addBagItem(4396, {
        name = "Mechanical Dragonling", quality = 1, equipSlot = "INVTYPE_TRINKET", icon = 1, spellId = 4073
      })

      assert.are.same({ 4396 }, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
    end)

    it("still ignores onUse items that do not match the inventory type", function()
      addBagItem(102, { name = "Usable Ring", quality = 1, equipSlot = "INVTYPE_FINGER", icon = 1, spellId = 1 })

      assert.are.same({}, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
    end)
  end)

  describe("item data not yet loaded", function()
    local function addUncachedBagItem(itemId)
      table.insert(bagEntries, { bagNumber = 0, bagPos = #bagEntries + 1, itemId = itemId })
    end

    it("skips the item and requests its data", function()
      addUncachedBagItem(200)

      assert.are.same({}, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
      assert.are.same({ 200 }, requestedItemIds)
    end)

    it("requests the data of an item only once while it is pending", function()
      addUncachedBagItem(200)

      itemManager.GetItemsForInventoryType(TRINKET)
      itemManager.GetItemsForInventoryType(TRINKET)

      assert.are.same({ 200 }, requestedItemIds)
    end)

    it("refreshes the menus once the requested item data arrived", function()
      addUncachedBagItem(200)
      itemManager.GetItemsForInventoryType(TRINKET)

      itemManager.OnItemInfoReceived(200, true)

      assert.are.equal(1, bagUpdateRequests)
    end)

    it("lists the item on the refresh after its data arrived", function()
      addUncachedBagItem(200)
      itemManager.GetItemsForInventoryType(TRINKET)

      itemInfoById[200] = { name = "Late Trinket", quality = 3, equipSlot = "INVTYPE_TRINKET", icon = 1 }
      itemManager.OnItemInfoReceived(200, true)

      assert.are.same({ 200 }, listedIds(itemManager.GetItemsForInventoryType(TRINKET)))
    end)

    it("ignores item data the addon did not request", function()
      itemManager.OnItemInfoReceived(300, true)

      assert.are.equal(0, bagUpdateRequests)
    end)

    it("does not refresh when loading the requested item data failed", function()
      addUncachedBagItem(200)
      itemManager.GetItemsForInventoryType(TRINKET)

      itemManager.OnItemInfoReceived(200, false)

      assert.are.equal(0, bagUpdateRequests)
    end)
  end)
end)
