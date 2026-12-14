-- Observes existing local server events. It neither replaces handlers nor cancels them.
-- All source-resource checks happen before an await; no network progress endpoints.
local sales = {}

local function identity(source)
    return DQRuntime.identity(tonumber(source))
end

local function findRule(signal, caller)
    if not caller then return end
    for activity, rule in pairs(Config.Activities) do
        if rule.signal == signal and rule.resource == caller
            and DQ.activityAvailable(rule, GetResourceState) then return activity, rule end
    end
end

-- Job quests are counted from payouts that qbx_core reports through its satou_logging patch.
-- Without that patch no job quest could progress, so they are kept out of the draw.
local core = LoadResourceFile('qbx_core', 'server/player.lua')
DQ.payoutBridge = type(core) == 'string' and core:find("'satou_logging:money'", 1, true) ~= nil
if not DQ.payoutBridge then
    print('^3[suimag-dailyquest] qbx_core does not emit satou_logging:money; job quests are disabled.^0')
end

-- Resources that pay on behalf of a job; their payouts are attributed by reason instead.
-- qbx_core is reported when a job pays through the qb compatibility object, kq_link pays for kq jobs.
local FORWARDERS = { qbx_core=true, kq_link=true }

local function findPayout(payer, reason)
    local available = {}
    for activity, rule in pairs(Config.Activities) do
        if rule.signal == 'job' and DQ.activityAvailable(rule, GetResourceState) then
            if rule.resource == payer then return activity, rule end
            available[activity] = rule
        end
    end
    if not FORWARDERS[payer] then return end
    local job = reason:match('^job:([^:]+):')
    for activity, rule in pairs(available) do
        if rule.resource == job or (rule.reasons and rule.reasons[reason]) then return activity, rule end
    end
end

-- Jobs are counted at payout, so no job resource needs a completion hook.
AddEventHandler('satou_logging:money', function(p)
    if GetInvokingResource() ~= 'qbx_core' or type(p) ~= 'table' or p.kind ~= 'player' or p.action ~= 'add'
        or p.offline or (p.account ~= 'cash' and p.account ~= 'bank')
        or not DQ.integer(p.amount, 1, 1000000000) or not DQ.integer(p.src, 1) then return end
    local reason = type(p.reason) == 'string' and p.reason or 'unknown'
    local activity, rule = findPayout(type(p.resource) == 'string' and p.resource or nil, reason)
    if not rule then return end
    local source = p.src
    local cid = identity(source)
    if not cid or cid ~= p.owner then return end
    if rule.soldItems then sales[source] = nil end
    if rule.reasons and not rule.reasons[reason] then return end
    if rule.soldItems then
        -- Pug pays before removing the sold items; wait for the successful removal.
        sales[source] = { cid=cid, resource=rule.resource, at=GetGameTimer() }
        return
    end
    DQRuntime.signal(source, cid, activity)
end)

local function simple(signal, source)
    local activity = findRule(signal, GetInvokingResource())
    if not activity or not DQ.integer(source, 1) then return end
    local cid = identity(source)
    if cid then DQRuntime.signal(source, cid, activity) end
end

-- These notifications are emitted by the job resource itself, even with skybp_events stopped.
AddEventHandler('skybp:mining:done', function(source) simple('recycle', source) end)
AddEventHandler('skybp:boostComplete', function(source) simple('boosting', source) end)

AddEventHandler('satou_houserobbery:server:completed', function(houseId, tier, host, members)
    local activity = findRule('house', GetInvokingResource())
    if not activity or type(members) ~= 'table' or #members > 128
        or (type(houseId) ~= 'number' and type(houseId) ~= 'string') then return end
    local identities = {}
    -- Bind all participants before the first DB yield; source IDs can be reused on disconnect.
    for _, source in ipairs(members) do
        if DQ.integer(source, 1) and not identities[source] then identities[source] = identity(source) end
    end
    for source, cid in pairs(identities) do DQRuntime.signal(source, cid, activity) end
end)

-- 2026-11-17 lunar_heistcontracts の cargo から satou_cargoheist へ置き換え(members は source の一覧)
AddEventHandler('satou_cargoheist:server:completed', function(locationId, host, members)
    local activity = findRule('cargo', GetInvokingResource())
    if not activity or type(locationId) ~= 'string' or type(members) ~= 'table' or #members > 128 then return end
    local identities = {}
    -- Bind all participants before the first DB yield; source IDs can be reused on disconnect.
    for _, source in ipairs(members) do
        if DQ.integer(source, 1) and not identities[source] then identities[source] = identity(source) end
    end
    for source, cid in pairs(identities) do DQRuntime.signal(source, cid, activity) end
end)

-- Restaurant dishes bypass ox_inventory's use flow: eating sets hunger/thirst through qbx_core,
-- then removes exactly one dish. Packing and deliveries remove dishes without feeding anyone.
local fed = {}
AddEventHandler('qbx_core:server:onSetMetaData', function(key, _, _, sourceId)
    if GetInvokingResource() == 'qbx_core' and key == 'hunger' and DQ.integer(sourceId, 1) then
        fed[sourceId] = GetGameTimer()
    end
end)

local function ateDish(op)
    local food = Config.RestaurantFood
    if not food or op.resource ~= food.resource or GetResourceState(food.resource) ~= 'started'
        or type(op.actor) ~= 'table' or not DQ.integer(op.actor.src, 1)
        or type(op.parts) ~= 'table' or #op.parts ~= 1 then return end
    local sourceId, part = op.actor.src, op.parts[1]
    local at, now = fed[sourceId], GetGameTimer()
    fed[sourceId] = nil
    if not at or now < at or now - at > 500 then return end
    local cid = identity(sourceId)
    if not cid or op.actor.cid ~= cid or type(part) ~= 'table' or part.to ~= nil or type(part.from) ~= 'table'
        or part.from.type ~= 'player' or part.from.owner ~= cid or type(part.rows) ~= 'table' or #part.rows ~= 1 then return end
    local row = part.rows[1]
    if type(row) ~= 'table' or row.item ~= food.item or row.count ~= 1
        or (type(row.metadata) == 'table' and row.metadata.type == 'packing') then return end
    DQRuntime.consume(sourceId, cid)
end

-- The installed inventory bridge reports successful item changes with their original resource and owner.
AddEventHandler('satou_logging:inventory', function(op)
    if GetInvokingResource() ~= 'ox_inventory' or type(op) ~= 'table' then return end
    if op.action == 'remove' then
        ateDish(op)
        local activity, rule = findRule('job', op.resource)
        if not rule or not rule.soldItems or type(op.actor) ~= 'table' or not DQ.integer(op.actor.src, 1) then return end
        local sourceId = op.actor.src
        local sale = sales[sourceId]
        sales[sourceId] = nil
        local cid, now = identity(sourceId), GetGameTimer()
        if not sale or sale.cid ~= cid or sale.resource ~= op.resource or op.actor.cid ~= cid
            or now < sale.at or now - sale.at > 2000 or type(op.parts) ~= 'table' or #op.parts ~= 1 then return end
        local part = op.parts[1]
        if type(part) ~= 'table' or part.to ~= nil or type(part.from) ~= 'table'
            or part.from.type ~= 'player' or part.from.owner ~= cid
            or type(part.rows) ~= 'table' or #part.rows == 0 or #part.rows > 128 then return end
        local item
        for _, row in ipairs(part.rows) do
            if type(row) ~= 'table' or type(row.item) ~= 'string' or not rule.soldItems[row.item]
                or not DQ.integer(row.count, 1, 1000000000) or (item and item ~= row.item) then return end
            item = row.item
        end
        DQRuntime.signal(sourceId, cid, activity)
        return
    end
    if op.action ~= 'add' then return end
    local activity, rule = findRule('loot', op.resource)
    if not rule or type(op.actor) ~= 'table' or not DQ.integer(op.actor.src, 1)
        or type(op.parts) ~= 'table' or #op.parts ~= 1 then return end
    local sourceId = op.actor.src
    local cid = identity(sourceId)
    if not cid or op.actor.cid ~= cid then return end
    local part = op.parts[1]
    if type(part) ~= 'table' or part.from ~= nil or type(part.to) ~= 'table'
        or part.to.type ~= 'player' or part.to.owner ~= cid
        or type(part.rows) ~= 'table' or #part.rows > 128 then return end
    for _, row in ipairs(part.rows) do
        if type(row) == 'table' and row.item == rule.item and DQ.integer(row.count, 1, 1000000000) then
            DQRuntime.signal(sourceId, cid, activity)
            return
        end
    end
end)

local function clear(sourceId)
    sourceId = tonumber(sourceId)
    if sourceId then sales[sourceId], fed[sourceId] = nil, nil end
end
AddEventHandler('playerDropped', function() clear(source) end)
AddEventHandler('QBCore:Server:OnPlayerUnload', function(sourceId)
    if GetInvokingResource() == 'qbx_core' then clear(sourceId) end
end)
AddEventHandler('QBCore:Server:PlayerLoaded', function(player)
    if GetInvokingResource() == 'qbx_core' and type(player) == 'table' and player.PlayerData then clear(player.PlayerData.source) end
end)
