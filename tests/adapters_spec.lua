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
}
exports={qbx_core={GetPlayerByCitizenId=function(_,cid)
    for source,currentCid in pairs(players) do
        if currentCid==cid then return {PlayerData={source=source,citizenid=cid}} end
    end
end}}
dofile('server/adapters.lua')
local function event(name,resource,...)
    caller=resource;handlers[name](...)
end
local function money(source,amount,reason)
    event('QBCore:Server:OnMoneyChange','qbx_core',source,'bank',amount,'add',reason)
end
local function removed(item,source,cid)
    return {action='remove',resource='pug-fishing',actor={src=source or 1,cid=cid or 'ONE'},
        parts={{from={type='player',owner=cid or 'ONE'},rows={{item=item or 'fish',count=1}}}}}
end
local total=0
for activity,rule in pairs(Config.Activities) do
    if rule.signal=='job' then
        local reason='job-pay'
        if rule.reasons then for value in pairs(rule.reasons) do reason=value;break end end
        if rule.payment then money(1,1000,reason) end
        event('pv_poe:job:complete',rule.resource,1,rule.resource,rule.payment and 1000 or nil)
        if rule.soldItems then
            eq(#calls,total,'sale waits for item removal')
            event('satou_logging:inventory','ox_inventory',removed('fish'))
        end
        total=total+1
        eq(#calls,total,'working adapter '..activity)
        eq(calls[#calls].activity,activity)
        if rule.payment then
            event('pv_poe:job:complete',rule.resource,1,rule.resource,1000)
            eq(#calls,total,'same payment cannot count twice')
        end
    end
end
event('skybp:mining:done','jim-recycle',1);total=total+1;eq(calls[total].activity,'recycle')
event('skybp:boostComplete','gg_boosting',1);total=total+1;eq(calls[total].activity,'boosting')
event('satou_houserobbery:server:completed','satou_houserobbery',1,1,1,{1,1,2})
total=total+2;eq(#calls,total,'house participants deduplicated')
local before=#calls
-- Untrusted network origin, forged job key and non-allowlisted resource.
money(1,2000,'job-pay')
event('pv_poe:job:complete',nil,1,'gg_busjob',2000)
event('pv_poe:job:complete','evil',1,'gg_busjob',2000)
event('pv_poe:job:complete','gg_busjob',1,'gg_garbagejob',2000)
event('skybp:mining:done',nil,1)
event('skybp:boostComplete','skybp_events',1)
event('satou_houserobbery:server:completed',nil,1,1,1,{1,2})
eq(#calls,before)
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',2000);before=before+1;eq(#calls,before)
money(1,3000,'job-pay');timer=timer+2001
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',3000);eq(#calls,before,'expired payment')
money(1,4000,'dailyquest:42')
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',4000);eq(#calls,before,'quest rewards excluded')
event('QBCore:Server:OnMoneyChange',nil,1,'bank',5000,'add','job-pay')
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',5000);eq(#calls,before,'network money spoof')
money(1,6000,'sell-gems')
event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',6000);eq(#calls,before,'gem sales not fishing')
money(1,6001,'sell-crabs')
event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',6001);eq(#calls,before,'crab payment alone is insufficient')
event('satou_logging:inventory','ox_inventory',removed('bluecrab'));before=before+1;eq(#calls,before)
money(1,7000,'job-pay');players[1]='OTHER'
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',7000);eq(#calls,before,'source reuse')
money(1,8000,'job-pay')
event('QBCore:Server:OnPlayerUnload','qbx_core',1)
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',8000);eq(#calls,before,'logout clears credits')
money(1,9000,'job-pay')
event('QBCore:Server:PlayerLoaded','qbx_core',{PlayerData={source=1}})
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',9000);eq(#calls,before,'reload clears credits')
states['jim-recycle']='stopped'
event('skybp:mining:done','jim-recycle',1);eq(#calls,before,'stopped resource')
-- No job progress from removal/set/zero/fractional/NaN monetary data.
for _,amount in ipairs({0,-1,1.5,0/0}) do
    money(1,amount,'job-pay')
    event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',amount)
end
eq(#calls,before)
money(1,2,'job-pay')
event('pv_poe:job:complete','gg_busjob',1,'gg_busjob',1.5)
before=before+1;eq(#calls,before,'unrounded job payout matches Qbox rounding')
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

-- Uride counts only driver payouts from its own server, including NPC missions.
for i,reason in ipairs({'rideshare-earning','npc-mission-reward'}) do
    before=#calls
    money(1,10000+i,reason)
    eq(#calls,before,'money alone is not a trip')
    event('pv_poe:job:complete','fr-ride',1,'fr-ride',10000+i)
    eq(#calls,before+1,reason);eq(calls[#calls].activity,'uride')
end
before=#calls
money(1,11000,'rideshare-fare')
event('pv_poe:job:complete','fr-ride',1,'fr-ride',11000)
event('pv_poe:job:complete','fr-ride',1,'fr-ride',12000)
event('pv_poe:job:complete',nil,1,'fr-ride',12000)
eq(#calls,before,'passenger payments, missing credits and network reports are excluded')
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
-- Fishing payouts lose their reason in the installed wrapper, so require the sold-item removal too.
players[1],players[2]='ONE','TWO'
local saleAmount=20000
local function sale(reason)
    event('QBCore:Server:OnPlayerUnload','qbx_core',1)
    saleAmount=saleAmount+1
    money(1,saleAmount,reason or 'unknown')
    event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',saleAmount)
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
    event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',saleAmount)
    event('satou_logging:inventory','ox_inventory',op)
    eq(#calls,before+1,'payment cannot be reused')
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
money(1,30000,'unknown')
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'money and removal need a completion')
event('QBCore:Server:OnPlayerUnload','qbx_core',1)
event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',30001)
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'completion and removal need payment')
sale()
event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',saleAmount+1)
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'later unmatched completion clears prior sale')
sale('sell-gems')
event('satou_logging:inventory','ox_inventory',removed('fish'));eq(#calls,before,'explicit gem payment still rejected')
event('QBCore:Server:OnPlayerUnload','qbx_core',1)
event('satou_logging:inventory','ox_inventory',removed('fish'))
money(1,30002,'unknown')
event('pv_poe:job:complete','pug-fishing',1,'pug-fishing',30002)
eq(#calls,before,'earlier removals cannot satisfy a later sale')
sale('sell-fish')
event('satou_logging:inventory','ox_inventory',removed('fish'))
eq(#calls,before+1,'correctly forwarded reasons still require and accept removal')

print(('adapters: %d assertions passed'):format(count))
