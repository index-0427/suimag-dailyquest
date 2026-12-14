DQ = {}

function DQ.integer(value, min, max)
    return type(value) == 'number' and value == value and value % 1 == 0
        and value >= (min or 0) and value <= (max or 2147483647)
end

function DQ.identifier(value, max)
    return type(value) == 'string' and #value > 0 and #value <= (max or 64)
        and value:match('^[%w_%-]+$') ~= nil
end

function DQ.activityAvailable(rule, state)
    return state(rule.resource) == 'started' and (rule.signal ~= 'job' or DQ.payoutBridge ~= false)
        and ((rule.signal ~= 'loot' and not rule.soldItems) or state('satou_logging') == 'started')
end

function DQ.validate(config)
    assert(DQ.identifier(config.Command), 'Invalid command')
    assert(type(config.DebugAce)=='string' and #config.DebugAce>0 and #config.DebugAce<=128, 'Invalid debug ACE')
    assert(config.Key == nil or type(config.Key) == 'string', 'Invalid key')
    assert(DQ.integer(config.TickSeconds, 5, 60), 'TickSeconds must be 5..60')
    assert(type(config.AutoClaim)=='table' and DQ.integer(config.AutoClaim.intervalSeconds,5,300), 'Invalid auto-claim interval')
    assert(DQ.integer(config.AutoClaim.batchSize,1,100),'Invalid auto-claim batch size')
    assert(DQ.integer(config.RequestCooldownMs, 250, 60000), 'Invalid request cooldown')
    assert(DQ.integer(config.ConsumeCooldownSeconds, 1, 60), 'Invalid consume cooldown')
    assert(DQ.integer(config.Reset.offsetMinutes, -720, 840), 'Invalid UTC offset')
    assert(DQ.integer(config.Reset.hour, 0, 23), 'Invalid reset hour')
    assert(DQ.integer(config.Reset.weekDay, 1, 7), 'Invalid reset weekday')
    assert(type(config.AutoCreateTables) == 'boolean', 'Invalid AutoCreateTables')
    assert(type(config.Rewards)=='table' and (config.Rewards.account=='bank' or config.Rewards.account=='cash'), 'Invalid reward account')
    for _,kind in ipairs({'daily','dailyComplete','weekly'}) do
        assert(DQ.integer(config.Rewards[kind],1,10000000), 'Invalid common reward amount')
    end
    assert(type(config.CoinRewards)=='table', 'Missing coin rewards')
    for _,kind in ipairs({'daily','weekly','dailyComplete'}) do
        assert(DQ.integer(config.CoinRewards[kind],1,255),'Invalid coin count')
    end
    for _,tag in ipairs({'crime','employment','dailyCompleteItem'}) do
        assert(DQ.identifier(config.CoinRewards[tag]),'Invalid coin item')
    end
    for name, value in pairs(config.Consumables) do
        assert(DQ.identifier(name) and value == true, 'Invalid consumable')
    end
    local food = config.RestaurantFood
    assert(food == nil or (type(food) == 'table' and DQ.identifier(food.resource) and DQ.identifier(food.item)), 'Invalid restaurant food')
    assert(type(config.Tracking) == 'table' and DQ.integer(config.Tracking.sampleSeconds, 1, 10), 'Invalid tracking interval')
    for _, mode in ipairs({ 'walk', 'cycle', 'drive' }) do
        assert(DQ.integer(config.Tracking.maxSpeed[mode], 1, 150), 'Invalid movement speed cap')
    end
    assert(type(config.Tracking.bicycles) == 'table' and #config.Tracking.bicycles > 0, 'Missing bicycle models')
    for _, model in ipairs(config.Tracking.bicycles) do assert(DQ.identifier(model), 'Invalid bicycle model') end
    for job, excluded in pairs(config.Tracking.excludedJobs) do
        assert(DQ.identifier(job) and excluded == true, 'Invalid excluded job')
    end
    local signalSources = {}
    for name, activity in pairs(config.Activities) do
        assert(DQ.identifier(name), 'Invalid activity')
        assert(activity.signal == 'job' or activity.signal == 'recycle' or activity.signal == 'house'
            or activity.signal == 'boosting' or activity.signal == 'loot' or activity.signal == 'cargo', 'Invalid activity signal')
        if activity.signal == 'loot' then assert(DQ.identifier(activity.item), 'Missing loot item') end
        assert(DQ.identifier(activity.resource), 'Missing signal resource')
        assert(DQ.integer(activity.cooldown, 1, 3600), 'Invalid signal cooldown')
        local signalKey = activity.signal .. ':' .. activity.resource
        assert(not signalSources[signalKey], 'Ambiguous signal resource')
        signalSources[signalKey] = true
        if activity.soldItems ~= nil then
            assert(activity.signal == 'job', 'Sales require job payments')
            assert(type(activity.soldItems) == 'table' and next(activity.soldItems), 'Missing sale items')
            for item, allowed in pairs(activity.soldItems) do
                assert(DQ.identifier(item) and allowed == true, 'Invalid sale item')
            end
        end
        for reason, allowed in pairs(activity.reasons or {}) do
            assert(type(reason) == 'string' and #reason <= 128 and allowed == true, 'Invalid payment reason')
        end
    end

    assert(config.Draw and DQ.integer(config.Draw.daily,1,20) and DQ.integer(config.Draw.weekly,1,20), 'Invalid draw size')
    local definitions = {}
    assert(#config.Quests > 0 and #config.Quests <= 64, 'Define 1..64 quests')
    for _, quest in ipairs(config.Quests) do
        assert(DQ.identifier(quest.id) and not definitions[quest.id], 'Invalid or duplicate quest id')
        assert(quest.period == 'daily' or quest.period == 'weekly', 'Invalid period')
        assert(quest.metric == 'attendance' or quest.metric == 'playtime'
            or quest.metric == 'consume' or quest.metric == 'activity' or quest.metric == 'distance'
            or quest.metric == 'duty', 'Invalid metric')
        assert(DQ.integer(quest.target, 1, 10000000), 'Invalid target')
        assert(type(quest.title) == 'string' and #quest.title > 0 and #quest.title <= 160, 'Invalid title')
        assert(type(quest.description) == 'string' and #quest.description <= 1000, 'Invalid description')
        assert(quest.unit == nil or type(quest.unit) == 'string', 'Invalid unit')
        if quest.metric == 'distance' then
            assert(quest.mode == 'walk' or quest.mode == 'cycle' or quest.mode == 'drive', 'Invalid movement mode')
        elseif quest.metric == 'attendance' then
            assert(quest.target <= (quest.period == 'daily' and 1 or 7), 'Impossible attendance target')
        elseif quest.metric == 'activity' then
            assert(config.Activities[quest.activity], 'Missing activity definition')
        end

        assert(quest.quick == nil or type(quest.quick) == 'boolean', 'Invalid quick flag')
        assert(quest.defaultOff == nil or quest.defaultOff == true, 'Invalid default pool flag')
        for tag, enabled in pairs(quest.tags or {}) do
            assert((tag=='crime' or tag=='employment') and enabled==true, 'Invalid quest tag')
        end
        local req = quest.requirements or {}
        assert(req.employed == nil or type(req.employed)=='boolean', 'Invalid employment requirement')
        if req.employed or req.jobs or req.types then
            assert(quest.tags and quest.tags.employment, 'Job requirements need employment tag')
        end
        for name, grade in pairs(req.jobs or {}) do
            assert(DQ.identifier(name) and DQ.integer(grade,0,100), 'Invalid required job')
        end
        for name, allowed in pairs(req.types or {}) do
            assert(type(name)=='string' and #name>0 and #name<=64 and allowed==true, 'Invalid required job type')
        end
        assert(quest.reward == nil, 'Configure rewards centrally in Config.Rewards')
        definitions[quest.id] = quest
    end
    return definitions
end

-- Epoch arithmetic only: host timezone and DST cannot affect the configured reset.
function DQ.period(kind, timestamp, reset)
    local shift = reset.offsetMinutes * 60 - reset.hour * 3600
    local day = math.floor((timestamp + shift) / 86400)
    if kind == 'weekly' then
        local weekDay = (day + 3) % 7 + 1 -- 1970-01-01 was Thursday (4).
        day = day - (weekDay - reset.weekDay) % 7
    end
    local start = day * 86400 - shift
    return { start = start, finish = start + (kind == 'weekly' and 604800 or 86400) }
end

function DQ.segments(kind, from, to, reset)
    local result = {}
    while from < to do
        local period = DQ.period(kind, from, reset)
        local finish = math.min(to, period.finish)
        result[#result + 1] = { period = period, amount = finish - from }
        from = finish
    end
    return result
end

function DQ.resetLabel(timestamp, reset)
    local offset = reset.offsetMinutes
    return os.date('!%m/%d %H:%M', timestamp + offset * 60)
        .. (' (UTC%s%02d:%02d)'):format(offset < 0 and '-' or '+', math.abs(offset) // 60, math.abs(offset) % 60)
end

-- Count only observed monotonic time. Discard clock jumps, stalls and timer wraps.
function DQ.elapsed(last, now, timer, maxSeconds)
    local seconds = math.floor((timer - last.timer) / 1000)
    local wall = now - last.wall
    if seconds < 0 or seconds > maxSeconds or wall < 0 or math.abs(wall - seconds) > 2 then return nil end
    return wall
end

-- A fresh value prevents accidental per-quest overrides or mutations of shared configuration.
function DQ.reward(kind)
    assert(kind=='daily' or kind=='weekly' or kind=='dailyComplete', 'Invalid reward kind')
    return {type=Config.Rewards.account,amount=Config.Rewards[kind]}
end

function DQ.coins(quest)
    local tags=quest.tags or {}
    local tag=tags.crime and 'crime' or tags.employment and 'employment'
    if not tag then return '',0 end
    return Config.CoinRewards[tag],Config.CoinRewards[quest.period]
end
