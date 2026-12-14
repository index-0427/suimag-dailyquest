dofile('config.lua')
dofile('server/domain.lua')
local handlers,calls,players,states={}, {}, {[1]='ONE',[2]='TWO'}, {}
local timer,caller,count=1000,nil,0
local function eq(a,b,label) count=count+1;assert(a==b,(label or 'mismatch')..': '..tostring(a)..' ~= '..tostring(b)) end
AddEventHandler=function(name,fn) handlers[name]=fn end
RegisterNetEvent=function() error('Adapter must not expose network progress') end
GetInvokingResource=function() return caller end
GetGameTimer=function() return timer end
GetResourceState=function(name) return states[name] or 'started' end
DQRuntime={
    identity=function(source) return players[source] end,
    signal=function(source,cid,activity) calls[#calls+1]={source=source,cid=cid,activity=activity} end,
    consume=function(source,cid) calls[#calls+1]={source=source,cid=cid,activity='consume'} end,
}
exports={qbx_core={GetPlayerByCitizenId=function(_,cid)
    for source,currentCid in pairs(players) do
        if currentCid==cid then return {PlayerData={source=source,citizenid=cid}} end
    end
end}}
LoadResourceFile=function(resource,path)
    if resource=='qbx_core' and path=='server/player.lua' then return "TriggerEvent('satou_logging:money', {})" end
end
dofile('server/adapters.lua')
eq(DQ.payoutBridge,true,'payout bridge detected in qbx_core')
local function event(name,resource,...)
    caller=resource;handlers[name](...)
end
local function paid(source,amount,reason,payer,extra)
    local p={kind='player',owner=players[source],account='cash',action='add',amount=amount,
        balance=1,reason=reason,resource=payer,src=source,offline=false}
    for key,value in pairs(extra or {}) do p[key]=value end
    event('satou_logging:money','qbx_core',p)
end
local function removed(item,source,cid)
    return {action='remove',resource='pug-fishing',actor={src=source or 1,cid=cid or 'ONE'},
        parts={{from={type='player',owner=cid or 'ONE'},rows={{item=item or 'fish',count=1}}}}}
end
local total=0
for activity,rule in pairs(Config.Activities) do
    if rule.signal=='job' then
        local reason='unknown'
        if rule.reasons then for value in pairs(rule.reasons) do reason=value;break end end
        paid(1,1000,reason,rule.resource)
        if rule.soldItems then
            eq(#calls,total,'sale waits for item removal')
            event('satou_logging:inventory','ox_inventory',removed('fish'))
        end
        total=total+1
        eq(#calls,total,'working adapter '..activity)
        eq(calls[#calls].activity,activity)
    end
end
event('skybp:mining:done','jim-recycle',1);total=total+1;eq(calls[total].activity,'recycle')
event('skybp:boostComplete','gg_boosting',1);total=total+1;eq(calls[total].activity,'boosting')
event('satou_houserobbery:server:completed','satou_houserobbery',1,1,1,{1,1,2})
total=total+2;eq(#calls,total,'house participants deduplicated')
local before=#calls
-- Jobs paying through the qb compatibility object are reported as qbx_core; their job reason names them.
for reason,activity in pairs({['job:wais-hunting:sell']='hunting',['job:tw-builderjob:pay']='construction',
        ['job:gg_busjob:pay']='bus',['job:kq_powerwashing:pay']='cleaning'}) do
    paid(1,2000,reason,'qbx_core');before=before+1
    eq(#calls,before,reason);eq(calls[#calls].activity,activity)
end
paid(1,2000,'job:kq_powerwashing:pay','kq_link');before=before+1;eq(calls[#calls].activity,'cleaning')
paid(1,2000,'job:kq_powerwashing:refund','kq_link')
paid(1,2000,'npc-mission-reward','evil')
paid(1,2000,'job:wais-hunting:sell','gg_busjob');before=before+1;eq(calls[#calls].activity,'bus','reported payer wins over reason')
DQ.payoutBridge=false;paid(1,2000,'job:gg_busjob:pay','gg_busjob');DQ.payoutBridge=true
eq(DQ.activityAvailable(Config.Activities.recycle,GetResourceState),true)
DQ.payoutBridge=false;eq(DQ.activityAvailable(Config.Activities.bus,GetResourceState),false,'no bridge, no job draw');DQ.payoutBridge=true
-- Untrusted origins, unrelated payouts and malformed credits never count.
paid(1,2000,'unknown','kq_link')
paid(1,2000,'tw-builderjob hourly top-up','qbx_core')
paid(1,2000,'tw-builderjob hourly top-up','tw-builderjob')
paid(1,2000,'job:gg_taxijob:pay','gg_taxijob')
paid(1,2000,'job:evil:pay','evil')
paid(1,2000,'unknown','qbx_core')
paid(1,2000,'unknown',nil)
paid(1,4000,'dailyquest:42','suimag-dailyquest')
paid(1,6000,'sell-gems','pug-fishing')
for _,origin in ipairs({false,'evil','satou_logging','gg_busjob'}) do
    caller=origin or nil
    handlers['satou_logging:money']({kind='player',owner='ONE',account='cash',action='add',amount=2000,
        reason='job:gg_busjob:pay',resource='gg_busjob',src=1})
end
event('satou_logging:money','qbx_core',false)
for _,extra in ipairs({{kind='society'},{action='remove'},{action='set'},{account='crypto'},{offline=true},
        {amount=0},{amount=-1},{amount=1.5},{amount=0/0},{src='1'},{src=0},{owner='OTHER'}}) do
    paid(1,2000,'job:gg_busjob:pay','gg_busjob',extra)
end
players[1]='OTHER';paid(1,7000,'job:gg_busjob:pay','gg_busjob',{owner='ONE'});players[1]='ONE'
states['wais-hunting']='stopped';paid(1,2000,'job:wais-hunting:sell','wais-hunting');states['wais-hunting']=nil
eq(#calls,before,'rejected payouts')
paid(1,6001,'sell-crabs','pug-fishing');eq(#calls,before,'crab payment alone is insufficient')
event('satou_logging:inventory','ox_inventory',removed('bluecrab'));before=before+1;eq(#calls,before)
states['jim-recycle']='stopped'
event('skybp:mining:done','jim-recycle',1);eq(#calls,before,'stopped resource')
event('skybp:mining:done',nil,1)
event('skybp:boostComplete','skybp_events',1)
event('satou_houserobbery:server:completed',nil,1,1,1,{1,2})
eq(#calls,before,'untrusted completion origins')
-- Capture all member identities before a yielding operation can recycle another member source.
local original=DQRuntime.signal
DQRuntime.signal=function(source,cid,activity)
    original(source,cid,activity)
    players[1],players[2]='REPLACED','REPLACED'
end
players[1],players[2]='A','B'
event('satou_houserobbery:server:completed','satou_houserobbery',1,1,1,{1,2})
local cids={[calls[#calls].cid]=true,[calls[#calls-1].cid]=true}
eq(cids.A,true);eq(cids.B,true)
DQRuntime.signal=original
players[1],players[2]='ONE','TWO'

-- Uride counts only driver payouts, including NPC missions.
for i,reason in ipairs({'rideshare-earning','npc-mission-reward'}) do
    before=#calls
    paid(1,10000+i,reason,'fr-ride')
    eq(#calls,before+1,reason);eq(calls[#calls].activity,'uride')
end
before=#calls
paid(1,11000,'rideshare-fare','fr-ride')
eq(#calls,before,'passenger payments are excluded')
eq(handlers['pv_poe:job:complete'],nil,'no completion hook is required from job resources')
eq(handlers['rideshare:npc:completeMission'],nil,'no client mission subscription')
eq(handlers['projectx-atmrobbery:server:AddExperience'],nil,'no client minigame subscription')

local ATM=Config.Activities.atm.resource
local function loot(resource)
    return {action='add',resource=resource,actor={src=1,cid='ONE'},
        parts={{to={type='player',id='ONE',owner='ONE'},rows={{item='black_money',count=15000}}}}}
end
for _,activity in ipairs({'atm','store'}) do
    local resource=Config.Activities[activity].resource
    local op=loot(resource)
    op.parts[1].rows[2]={item='black_money',count=5000}
    before=#calls
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before+1,'multiple slots in one grant count once')
    eq(calls[#calls].activity,activity)
    states[resource]='stopped'
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before+1,'stopped robbery resource')
    states[resource]=nil
end
before=#calls
for _,resource in ipairs({'satou_logging',ATM,'evil'}) do
    event('satou_logging:inventory',resource,loot(ATM))
end
event('satou_logging:inventory',nil,loot(ATM))
for _,action in ipairs({'remove','set','give','admin','craft','buy'}) do
    local op=loot(ATM);op.action=action
    event('satou_logging:inventory','ox_inventory',op)
end
for _,mutate in ipairs({
    function(op) op.resource='qbx_core' end,
    function(op) op.resource='projectx-storerobbery' end,
    function(op) op.actor=nil end,
    function(op) op.actor.src='1' end,
    function(op) op.actor.cid='OTHER' end,
    function(op) op.parts={} end,
    function(op) op.parts[1].to.type='stash' end,
    function(op) op.parts[1].to.owner='OTHER' end,
    function(op) op.parts[1].from={type='player'} end,
    function(op) op.parts[1].rows={} end,
    function(op) op.parts[1].rows[1].item='atmmotherboard' end,
    function(op) op.parts[1].rows[1].item='black_coin' end,
    function(op) op.parts[1].rows[1].count=0 end,
    function(op) op.parts[1].rows[1].count=-1 end,
    function(op) op.parts[1].rows[1].count=0/0 end,
    function(op) op.parts[1].rows[1].count=1.5 end,
}) do
    local op=loot(ATM);mutate(op)
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before,'invalid inventory grant')
end
event('satou_logging:inventory','ox_inventory',false)
states.satou_logging='stopped'
event('satou_logging:inventory','ox_inventory',loot(ATM))
states.satou_logging=nil
players[1]='REPLACED'
event('satou_logging:inventory','ox_inventory',loot(ATM))
eq(#calls,before,'observer unavailable and source reuse')
-- Cargo heists (satou_cargoheist) report participants by network source, like house robberies.
players[1],players[2],players[3]='ONE','TWO','HOST'
before=#calls
event('satou_cargoheist:server:completed','satou_cargoheist','port',3,{1,1,2})
eq(#calls,before+2,'cargo deduplicates members')
local cargoSources={}
for i=before+1,#calls do cargoSources[calls[i].source]=true;eq(calls[i].activity,'cargo') end
eq(cargoSources[1],true);eq(cargoSources[2],true);eq(cargoSources[3],nil,'hosting alone is not participation')
before=#calls
for _,resource in ipairs({'evil','lunar_heistcontracts','satou_houserobbery'}) do
    event('satou_cargoheist:server:completed',resource,'port',1,{1})
end
event('satou_cargoheist:server:completed',nil,'port',1,{1})
for _,locationId in ipairs({1,false,{}}) do
    event('satou_cargoheist:server:completed','satou_cargoheist',locationId,1,{1})
end
event('satou_cargoheist:server:completed','satou_cargoheist','port',1,false)
event('satou_cargoheist:server:completed','satou_cargoheist','port',1,{false,{},'1',0,-1,1.5})
local oversized={}
for i=1,129 do oversized[i]=1 end
event('satou_cargoheist:server:completed','satou_cargoheist','port',1,oversized)
states.satou_cargoheist='stopped'
event('satou_cargoheist:server:completed','satou_cargoheist','port',1,{1})
states.satou_cargoheist=nil
eq(handlers['lunar_contracts:heistCompleted'],nil,'the retired lunar cargo adapter is gone')
eq(#calls,before,'cargo rejects spoofed origins and malformed members')
DQRuntime.signal=function(source,cid,activity)
    original(source,cid,activity)
    players[1],players[2]='REPLACED','REPLACED'
end
event('satou_cargoheist:server:completed','satou_cargoheist','port',1,{1,2})
eq(#calls,before+2,'all cargo identities captured before storage can yield')
local captured={[calls[#calls].cid]=true,[calls[#calls-1].cid]=true}
eq(captured.ONE,true);eq(captured.TWO,true)
DQRuntime.signal=original
-- Fishing payouts may lose their reason, so require the sold-item removal too.
players[1],players[2]='ONE','TWO'
local saleAmount=20000
local function sale(reason)
    event('QBCore:Server:OnPlayerUnload','qbx_core',1)
    saleAmount=saleAmount+1
    paid(1,saleAmount,reason or 'unknown','pug-fishing')
end
for item in pairs(Config.Activities.fishing.soldItems) do
    before=#calls
    sale()
    eq(#calls,before,'unclassified sale waits for actual items')
    local op=removed(item)
    op.parts[1].rows[2]={item=item,count=2}
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before+1,'sold '..item)
    eq(calls[#calls].activity,'fishing')
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before+1,'removal cannot be reused')
end
for _,item in ipairs({'diamond','emerald','ruby','sapphire','yellowdiamond','captainskull','fishingrod'}) do
    before=#calls
    sale()
    event('satou_logging:inventory','ox_inventory',removed(item))
    event('satou_logging:inventory','ox_inventory',removed('fish'))
    eq(#calls,before,'non-fish removal consumes pending sale without progress')
end
for _,origin in ipairs({'pug-fishing','satou_logging','evil'}) do
    before=#calls;sale()
    event('satou_logging:inventory',origin,removed('fish'))
    eq(#calls,before,'untrusted removal origin')
end
before=#calls;sale()
event('satou_logging:inventory',nil,removed('fish'));eq(#calls,before,'network removal')
for _,action in ipairs({'add','set','give','craft','admin','clear'}) do
    before=#calls;sale()
    local op=removed('fish');op.action=action
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before,'only direct successful removals qualify')
end
for _,mutate in ipairs({
    function(op) op.resource='qbx_core' end,
    function(op) op.actor=nil end,
    function(op) op.actor.src='1' end,
    function(op) op.actor.src=2 end,
    function(op) op.actor.cid='OTHER' end,
    function(op) op.parts={} end,
    function(op) op.parts[2]=op.parts[1] end,
    function(op) op.parts[1].to={type='stash'} end,
    function(op) op.parts[1].from=nil end,
    function(op) op.parts[1].from.type='stash' end,
    function(op) op.parts[1].from.owner='OTHER' end,
    function(op) op.parts[1].rows={} end,
    function(op) op.parts[1].rows[1].item=nil end,
    function(op) op.parts[1].rows[1].count=0 end,
    function(op) op.parts[1].rows[1].count=-1 end,
    function(op) op.parts[1].rows[1].count=0/0 end,
    function(op) op.parts[1].rows[1].count=1.5 end,
    function(op) op.parts[1].rows[2]={item='diamond',count=1} end,
    function(op) op.parts[1].rows[2]={item='salmon',count=1} end,
}) do
    before=#calls;sale()
    local op=removed('fish');mutate(op)
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before,'invalid fishing removal')
end
before=#calls;sale();timer=timer+2001
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'sale expired')
sale();timer=timer-1
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'timer went backwards')
sale();players[1]='REPLACED'
event('satou_logging:inventory','ox_inventory',removed('fish',1,'REPLACED'))
eq(#calls,before,'source reused after sale');players[1]='ONE'
sale();event('QBCore:Server:OnPlayerUnload','qbx_core',1)
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'logout clears pending sale')
sale();event('QBCore:Server:PlayerLoaded','qbx_core',{PlayerData={source=1}})
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'reload clears pending sale')
sale();source=1;event('playerDropped',nil);source=nil
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'disconnect clears pending sale')
sale();states.satou_logging='stopped'
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'observer stopped')
sale();states.satou_logging=nil
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'unavailable sale cannot count after restart')
sale();states['pug-fishing']='stopped'
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'fishing stopped')
states['pug-fishing']=nil
event('QBCore:Server:OnPlayerUnload','qbx_core',1)
paid(1,30000,'unknown','evil')
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'payout from an unrelated resource is not a sale')
paid(1,30003,'unknown','qbx_core')
event('satou_logging:inventory','ox_inventory',removed('fish'));before=before+1
eq(#calls,before,'sale paid through the qb wrapper still counts with the removal')
sale()
paid(1,30004,'sell-fish','pug-fishing',{owner='OLD'})
event('satou_logging:inventory','ox_inventory',removed('fish'));before=before+1
eq(#calls,before,'a payout for another character does not discard the pending sale')
sale()
paid(1,30001,'sell-gems','pug-fishing')
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'later gem payout clears prior sale')
sale('sell-gems')
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'explicit gem payment still rejected')
event('QBCore:Server:OnPlayerUnload','qbx_core',1)
event('satou_logging:inventory','ox_inventory',removed('fish'))
paid(1,30002,'unknown','pug-fishing')
eq(#calls,before,'earlier removals cannot satisfy a later sale')
sale('sell-fish')
event('satou_logging:inventory','ox_inventory',removed('fish'))
eq(#calls,before+1,'correctly forwarded reasons still require and accept removal')


-- Restaurant dishes count when qbx_core feeds the player and mt_restaurants removes exactly one dish.
local function dish(extra)
    local op={action='remove',resource='mt_restaurants',actor={src=1,cid='ONE'},
        parts={{from={type='player',owner='ONE'},rows={{item='restaurant_food',count=1,metadata={type='food',label='Any'}}}}}}
    if extra then extra(op) end
    return op
end
local function feed(key,origin) caller=origin or 'qbx_core';handlers['qbx_core:server:onSetMetaData'](key or 'hunger',0,50,1) end
local function eat(extra) feed('thirst');feed();event('satou_logging:inventory','ox_inventory',dish(extra)) end
players[1]='ONE';before=#calls
for _,kind in ipairs({'food','drink','dessert'}) do
    eat(function(op) op.parts[1].rows[1].metadata={type=kind,label='renamed in game'} end)
end
eat(function(op) op.parts[1].rows[1].metadata=nil end)
eq(#calls,before+4,'any restaurant dish counts once');eq(calls[#calls].activity,'consume');eq(calls[#calls].cid,'ONE')
before=#calls
event('satou_logging:inventory','ox_inventory',dish())
feed('thirst');event('satou_logging:inventory','ox_inventory',dish())
feed(nil,'evil');event('satou_logging:inventory','ox_inventory',dish())
feed();timer=timer+501;event('satou_logging:inventory','ox_inventory',dish())
feed();event('satou_logging:inventory','ox_inventory',dish());event('satou_logging:inventory','ox_inventory',dish())
before=before+1;eq(#calls,before,'feeding is consumed by one removal')
for _,mutate in ipairs({
    function(op) op.resource='ox_inventory' end,
    function(op) op.parts[1].rows[1].count=2 end,
    function(op) op.parts[1].rows[1].item='burger' end,
    function(op) op.parts[1].rows[1].metadata.type='packing' end,
    function(op) op.parts[1].rows[2]={item='restaurant_food',count=1} end,
    function(op) op.parts[1].to={type='stash'} end,
    function(op) op.parts[1].from.owner='OTHER' end,
    function(op) op.parts[1].from.type='stash' end,
    function(op) op.actor.cid='OTHER' end,
    function(op) op.actor.src='1' end,
    function(op) op.parts[2]=op.parts[1] end,
    function(op) op.action='move' end,
}) do eat(mutate) end
caller='evil';feed();handlers['satou_logging:inventory'](dish())
states.mt_restaurants='stopped';eat();states.mt_restaurants=nil
local food=Config.RestaurantFood;Config.RestaurantFood=nil;eat();Config.RestaurantFood=food
feed();event('QBCore:Server:OnPlayerUnload','qbx_core',1);event('satou_logging:inventory','ox_inventory',dish())
eq(#calls,before,'packing, deliveries, moves and spoofed reports are not meals')

print(('adapters: %d assertions passed'):format(count))
