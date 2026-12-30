-- Ghost Rider 1.0.5 | GTA VI Story Mode | VISE Luau
-- Based on Vice Wheelie 1.5.2 by Claus (MIT). See LICENSE.txt.
-- https://github.com/Claus-GS/ViceWheelie
local HOP_BUTTON = "CIRCLE"
local KEYBOARD_BUTTON = "B"
local KEYBOARD_THROTTLE = "W"
local KEYBOARD_BRAKE = "S"
local KEYBOARD_BOOST = "X"
local function keyDown(key)
    if not (vise and vise.input and vise.input.is_down) then return false end
    local ok, down = pcall(vise.input.is_down, key)
    return ok and down == true
end
local NORMAL_HOP_HEIGHT = 1.1  -- early Fire Mode charge at 0.35 seconds (metres)
local NORMAL_MODE_MAX_HEIGHT = 2.0 -- twice the original 1 m bicycle target
local NORMAL_MODE_CHARGE_SECONDS = 0.55
local PITCH_ASSIST_THRESHOLD = 0.48
local PITCH_ASSIST_MAX_PUSH = 0.30
local PITCH_ASSIST_HEAVY_MAX_PUSH = 0.42 -- extra leverage for the Avarus
local KEYBOARD_PITCH = "I"
local KEYBOARD_REAR_PITCH = "K"
local FRONT_WHEEL_DRIVE_SPEED = 16.0 -- supplementary drive cutoff, m/s
local FRONT_WHEEL_DRIVE_ACCEL = 5.0
local MAX_HOP_HEIGHT = 15.0     -- full charge target (metres)
local NORMAL_CHARGE_SECONDS = 0.35
local CHARGE_SECONDS = 1.25
local MIN_HEIGHT_FRACTION = 0.30
local COOLDOWN = 0.35
local COYOTE_SECONDS = 0.18
local HOP_FRAMES = 2

-- Hold-to-boost: no wall mode, rider lock or wheelie limiter.
local AIR_BOOST_BUTTON = "L3"
local AIR_BOOST_TARGET = 38.0  -- target speed along nose, metres/second
local AIR_BOOST_ACCEL = 29.0   -- extra forward acceleration
local AIR_SIDE_DAMP = 40.0     -- limit sideways slip correction
-- No gravity compensation: only directional thrust and lateral damping.
local WHEELIE_COOLDOWN = 0.14
local WHEELIE_TAP_HEIGHT = 0.42
local WHEELIE_TAP_MAX = 0.20
local WHEELIE_INPUT_BUFFER = 0.34
local FIRE_HOLD_SECONDS = 2.0
local FIRE_TRIGGER_THRESHOLD = 0.65
local FIRE_SCALE = 0.85          -- five sources around each rim
local GROUND_TRAIL_SCALE = 0.38  -- temporary dark smoke, not a persistent decal
local FIRE_SMOKE_START = 0.75
local FIRE_SMOKE_SCALE = 0.85
local BOOST_FX_SCALE = 1.0
local FIRE_WATCH_GRACE = 2.0
local HORN_ACTION = 0x63A0D258   -- INPUT_VEH_HORN, lower-case joaat
local BOOST_NATIVE_MODELS = "manchez manchez2 manchez3"
local SWEAT_WARMUP = 4.0
local SWEAT_COOLDOWN = 50.0
local SWEAT_MAX = 95.0
local LANDING_HEIGHT = 4.0
local LANDING_FALL_SPEED = 7.5
local LANDING_GRACE = 1.35
local LANDING_FAILSAFE = 8.0

local TAG = "[Ghost Rider 1.0.5]"
if not (vise and vise.on_tick and vise.input and vise.input.pad_is_down
    and vise.native and vise.native.call and vise.native.handle_valid) then
    if vise and vise.log then vise.log(TAG .. " required VISE Luau APIs unavailable") end
    return
end

local models = {}
local excluded = {}
local nativeBoostModels = {}
local function register(list, target, factor)
    if not vise.mm3_64 then return end
    for name in list:gmatch("%S+") do
        local ok, hash = pcall(vise.mm3_64, name)
        if ok and type(hash) == "string" then
            target[hash:upper()] = factor
        end
    end
end

-- Names from Vice Wheelie's original vehicle list, including Manchez variants.
register([[akuma alvinov1 avarus bagger bati bati2 bf400 carbonrs chimera
cliffhanger daemon daemon2 defiler diablous diablous2 double enduro esskey
faggio faggio2 faggio3 fcr fcr2 gargoyle hakuchou hakuchou2 hexer innovation lectro
manchez manchez2 manchez3 nemesis nightblade nightblade2 pcj powersurge pulsebike
ragno ratbike reever rrocket ruffian sanchez sanchez2 sanctus sfb1000 shinobi
shotaro sovereign sovereign107 stryder thrust vader vindicator vortex wolfsbane
zombiea zombieb]], models, 1.0)
register("aphid bmx cruiser crusher eboost erode lombike nimbe scorcher tribike", models, 1.0/1.1)
register("blast blazer blazer2 blazer3 blazer4 blazer5 verus", models, 0.7/1.1)
register("mobilityscooter wheelchair", excluded, true)
register(BOOST_NATIVE_MODELS,nativeBoostModels,true)

local noted = {}
local function invoke(name, signature, ...)
    local ok, val = pcall(vise.native.call, name, signature, ...)
    if not ok then
        if not noted[name] then
            noted[name] = true
            vise.log(TAG .. " " .. name .. ": " .. tostring(val))
        end
        return nil, false
    end
    return val, true
end

local function valid(handle)
    return type(handle) == "string" and vise.native.handle_valid(handle)
end

local state = {car = nil, held = false, armed = false, charge = 0,
    time = 0, lastHop = -100, lastGround = nil, push = 0, impulse = 0, factor = nil,
    boostActive=false,prevPos=nil,heading=nil,
    hopLocked=false,hopSawAir=false,pendingWheelie=nil,wheelieCharge=false,
    landingGuards={},fireMode=false,chordTime=0,chordLocked=false,
    flames={},smoke={},boostFX={},trail={},fireAttempted=false,smokeAttempted=false,
    trailAttempted=false,fireWatch={},fireTripped=false,
    boostFXAttempted=false,wheels=nil,ignitedAt=-100,nativeBoost=false,sweat={}}

local function resetInput(down)
    state.pitchAssist=nil
    state.nextNudge=0
    state.stall=0
    state.lastNose=nil
    state.boostTime=0
    state.held = down
    state.armed = false
    state.charge = 0
    state.push = 0
    state.lastGround = nil
    state.boostActive=false
    state.prevPos=nil
    state.heading=nil
    state.hopLocked=false
    state.hopSawAir=false
    state.pendingWheelie=nil
    state.wheelieCharge=false
end

local function classify(car, ped)
    state.avarus=false
    state.nativeBoost=false
    local hash = invoke("ENTITY::GET_ENTITY_MODEL", "h->u64", car)
    if type(hash) == "string" then
        local key = hash:upper()
        state.nativeBoost=nativeBoostModels[key]==true
        state.avarus=vise.mm3_64 and key==vise.mm3_64("avarus"):upper()
        if excluded[key] then return nil end
        if models[key] then return models[key] end
    end
    if invoke("PED::IS_PED_ON_ANY_BIKE", "h->b", ped) == true then
        return 1.0
    end
    return nil
end

local function finite(x)
    return type(x)=="number" and x==x and math.abs(x)<1000000
end
local function clamp(x,lo,hi)
    return math.max(lo,math.min(hi,x))
end
-- Core particle effects, not actual entity fire: neither tire nor rider burns.
-- Native shapes verified against the 1.0.2.1 Kerosene particle research.
-- Core is normally resident. Names are hashed as 32-bit joaat.
local function hash32(name)
    if vise.joaat then
        local ok,h=pcall(vise.joaat,name)
        if ok and type(h)=="number" then return h%4294967296 end
    end
    -- Pure arithmetic fallback (works without bit32).
    local function xor(a,b)
        local result,bit=0,1
        while a>0 or b>0 do
            if a%2~=b%2 then result=result+bit end
            a,b,bit=math.floor(a/2),math.floor(b/2),bit*2
        end
        return result
    end
    local h=0
    for j=1,#name do
        h=(h+name:lower():byte(j))%4294967296
        h=(h+h*1024)%4294967296
        h=xor(h,math.floor(h/64))
    end
    h=(h+h*8)%4294967296
    h=xor(h,math.floor(h/2048))
    return (h+h*32768)%4294967296
end

local function trigger(axis,alias)
    if vise.input.pad_axis then
        local ok,v=pcall(vise.input.pad_axis,axis)
        if ok and finite(v) and v>=FIRE_TRIGGER_THRESHOLD then return true end
    end
    for _,key in ipairs({axis,alias}) do
        local ok,v=pcall(vise.input.pad_is_down,key)
        if ok and v==true then return true end
    end
    return false
end

local function stopFX(list)
    local remaining={}
    for _,h in ipairs(list) do
        local _,ok=invoke("0xF774ECC4DD68F0C5","i32,b->",h,false)
        if not ok then _,ok=invoke("0x863676D6BA6A670A","i32,b->",h,false) end
        if not ok then remaining[#remaining+1]=h end
    end
    return remaining
end

local function getWheels(car)
    if state.wheels then return state.wheels end
    local wheels={
        {names={"wheel_f","wheel_lf","wheel_front"},y=0.95,z=-0.32},
        {names={"wheel_r","wheel_lr","wheel_rear"},y=-0.95,z=-0.32},
    }
    for _,w in ipairs(wheels) do
        for _,name in ipairs(w.names) do
            local b=invoke("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME","h,u32->i32",car,hash32(name))
            if finite(b) and b>=0 then w.bone=b; break end
        end
    end
    state.wheels=wheels
    return wheels
end

local CORE_HASH=hash32("core")
local function selectCore()
    local _,ok=invoke("GRAPHICS::USE_PARTICLE_FX_ASSET","u32->",CORE_HASH)
    return ok
end

-- All effects are particles only; no fire, damage, or explosion gameplay natives.
local function loopFX(car,w,effects,scale,list,rx)
    for _,effect in ipairs(effects) do
        local fx=hash32(effect)
        if not selectCore() then return false end
        local h
        if w.bone then
            h=invoke("0x4F8D9BFB6F7973B3","u32,h,i32,v3,v3,f32,b,b,b,b,i32->i32",
                fx,car,w.bone,0,w.dy or 0,w.dz or 0,rx or 0,0,0,scale,false,false,false,false,0)
        end
        if type(h)~="number" or h<=0 then
            if not selectCore() then return false end
            h=invoke("0x5841BD5608DDAE5F","u32,h,v3,v3,f32,b,b,b,b,i32->i32",
                fx,car,w.x or 0,w.y,w.z,rx or 0,0,0,scale,false,false,false,false,0)
        end
        if type(h)=="number" and h>0 then list[#list+1]=h;return true end
    end
    return false
end

local function startSmoke(car)
    if state.smokeAttempted then return end
    state.smokeAttempted=true
    local w=getWheels(car)[2]
    -- Extra short burnout cloud at rear tire contact. Native burnout remains.
    loopFX(car,{x=0,y=w.y,z=w.z-0.30},
        {"ent_amb_smoke_factory_generic","veh_engine_smoke_plane"},
        FIRE_SMOKE_SCALE,state.smoke)
end

local function startFlames(car,retry)
    if state.fireAttempted or state.fireTripped then return end
    state.fireAttempted=true
    state.ignitedAt=state.time
    state.nextRetry=state.time+0.8
    state.smoke=stopFX(state.smoke)
    if #state.flames>0 then state.flames=stopFX(state.flames) end
    if not retry and vise.audio and vise.audio.play then
        local ok,played=pcall(vise.audio.play,"ghost_rider_ignite.wav")
        if not ok or played==false then vise.log(TAG.." check scripts/ghost_rider_ignite.wav") end
    end
    for _,w in ipairs(getWheels(car)) do
        for k=0,4 do
            local angle=k*math.pi*0.4
            local dy,dz=0.265*math.sin(angle),0.265*math.cos(angle)
            local rim={bone=w.bone,dy=dy,dz=dz,y=w.y+dy,z=w.z+dz}
            loopFX(car,rim,{"ent_amb_fire_torch"},FIRE_SCALE,state.flames)
        end
    end
    state.hotSpots=stopFX(state.hotSpots or {})
    state.embers=stopFX(state.embers or {})
    state.windNodes={}
    state.windTick=0
    state.hotSpots={}
    state.embers={}
    for _,w in ipairs(getWheels(car)) do
        for side=-1,1,2 do
            local rim={bone=w.bone,dy=side*0.21,dz=0,y=w.y+side*0.21,z=w.z}
            local anchor={y=w.y+side*0.21,z=w.z}
            if loopFX(car,anchor,{"ent_amb_fire_flare","ent_amb_fire_torch"},0.42,state.hotSpots) then
                table.insert(state.windNodes,{id=state.hotSpots[#state.hotSpots],w=w,side=side})
            end
        end
        if loopFX(car,{y=w.y,z=w.z},{"veh_engine_smoke_plane","ent_amb_smoke_factory_generic"},0.22,state.embers) then
            table.insert(state.windNodes,{id=state.embers[#state.embers],w=w,side=0,smoke=true})
        end
        loopFX(car,w,{"ent_amb_fire_sparkler","ent_amb_scrape_sparks_loop"},0.58,state.embers)
    end
    state.nextFlicker=state.time+0.20
    state.pulse=true
    for _,h in ipairs(state.flames) do
        invoke("0x672F6C48E561E3F2","i32,f32->",h,FIRE_SCALE*1.65)
    end
    if #state.flames==0 then vise.log(TAG.." wheel FX unavailable; powers still enabled") end
end

local function stopBoostFX()
    state.boostFX=stopFX(state.boostFX)
    state.boostFXAttempted=false
end

local function updateBoostFX(car,active)
    if state.fireTripped or not active then
        if #state.boostFX>0 or state.boostFXAttempted then stopBoostFX() end
        return
    end
    if state.boostFXAttempted then return end
    state.boostFXAttempted=true
    -- Nose-forward physical thrust, same rearward cosmetic jet for every bike.
    for k=0,1 do
        local w={x=0,y=-1.22-0.18*k,z=0.06}
        loopFX(car,w,{"ent_amb_fire_torch","ent_amb_fire_flare"},
            BOOST_FX_SCALE*(1-0.24*k),state.boostFX,90)
    end
    if #state.boostFX==0 then state.boostFXAttempted=false end
end

-- World-space fire trail. Only particle emitters, no fuel or script fires.
local ROAD_LIFE=2.6
local ROAD_LIMIT=32
local ROAD_SPACING=0.72
local road={}
local lastRoad=nil
local function expireRoad(clear)
    if clear then lastRoad=nil end
    if not vise.native.available() then return end
    for i=#road,1,-1 do
        local mark=road[i]
        if clear or state.time>=mark.ends then
            if #stopFX({mark.id})==0 then table.remove(road,i) end
        end
    end
end
local function placeRoad(x,y,z)
    if #road>=ROAD_LIMIT then
        if #stopFX({road[1].id})>0 then return end
        table.remove(road,1)
    end
    for _,name in ipairs({"ent_amb_fire_bonfire","ent_amb_fire_torch"}) do
        if not selectCore() then return end
        local id=invoke("0x98DF1D7AC33CD18C","u32,v3,v3,f32,b,b,b,b,i32->i32",
            hash32(name),x,y,z,0,0,0,0.48,false,false,false,false,0)
        if type(id)=="number" and id>0 then
            road[#road+1]={id=id,ends=state.time+ROAD_LIFE}
            return
        end
    end
end

local function stopTrail()
    state.trail=stopFX(state.trail)
    state.trailAttempted=false
end

local function updateTrail(car,grounded,vx,vy)
    -- A low, temporary smoke trail follows the contact patch. No real
    -- petrol, fire or guessed decal IDs. Never spawn a trail while airborne.
    local moving=finite(vx) and finite(vy) and vx*vx+vy*vy>=1.5*1.5
    if not state.fireMode or state.fireTripped or not grounded or not moving or #state.flames==0 then
        if #state.trail>0 or state.trailAttempted then stopTrail() end
        return
    end
    if state.trailAttempted then return end
    state.trailAttempted=true
    local w=getWheels(car)[2]
    loopFX(car,{x=0,y=w.y,z=w.z-0.27},{"ent_amb_smoke_factory_generic"},
        GROUND_TRAIL_SCALE,state.trail)
end

local function tripVisuals()
    if not state.fireTripped then
        vise.log(TAG.." safety: real fire detected; visual FX disabled")
    end
    expireRoad(true)
    state.fireTripped=true
    state.hotSpots=stopFX(state.hotSpots or {})
    state.embers=stopFX(state.embers or {})
    state.flames=stopFX(state.flames)
    state.smoke=stopFX(state.smoke)
    stopBoostFX()
    stopTrail()
end

local function watchEntity(entity)
    if valid(entity) then state.fireWatch[entity]=state.time+FIRE_WATCH_GRACE end
end

-- Only current/recent rider and bike are monitored. Real fire triggers
-- emergency FX shutdown and an extinguish attempt rather than god mode.
local function monitorFire()
    for entity,untilTime in pairs(state.fireWatch) do
        if not valid(entity) or state.time>untilTime then
            state.fireWatch[entity]=nil
        else
            local burning,ok=invoke("FIRE::IS_ENTITY_ON_FIRE","h->b",entity)
            if not ok or burning==nil then burning,ok=invoke("0x31DA83C1E4283C8E","h->b",entity) end
            if not ok or (type(burning)~="boolean" and type(burning)~="number") then
                if not state.warnedFire then
                    vise.log(TAG.." fire status unavailable; check rider and bike")
                    state.warnedFire=true
                end
                state.fireWatch[entity]=nil
            elseif burning==true or (type(burning)=="number" and burning~=0) then
                tripVisuals()
                local _,stopped=invoke("FIRE::STOP_ENTITY_FIRE","h,b,b->",entity,true,true)
                if not stopped then invoke("0x3BF3E1677C6F8AE2","h,b,b->",entity,true,true) end
            end
        end
    end
end

local function disableFire(down)
    expireRoad(true)
    if state.fireMode then vise.log(TAG.." Fire Mode OFF") end
    state.fireMode=false
    state.chordTime=0
    state.chordLocked=false
    state.fireAttempted=false
    state.smokeAttempted=false
    state.fireTripped=false
    state.wheels=nil
    if vise.native.available() then
        state.hotSpots=stopFX(state.hotSpots or {})
        state.embers=stopFX(state.embers or {})
        state.flames=stopFX(state.flames)
        state.smoke=stopFX(state.smoke)
        stopBoostFX()
        stopTrail()
    end
    resetInput(down)
end

local function updateFire(car,ped,dt,down,onGround)
    local chord=(trigger("RT","R2") and trigger("LT","L2")) or (keyDown(KEYBOARD_THROTTLE) and keyDown(KEYBOARD_BRAKE))
    if chord or state.fireMode then
        watchEntity(car)
        watchEntity(ped)
        monitorFire()
    end
    if not chord then
        state.chordTime=0
        state.chordLocked=false
        state.smokeAttempted=false
        if #state.smoke>0 then state.smoke=stopFX(state.smoke) end
    elseif not state.chordLocked then
        state.chordTime=state.chordTime+dt
        if not state.fireMode and not state.fireTripped and onGround and state.chordTime>=FIRE_SMOKE_START
            and state.chordTime<FIRE_HOLD_SECONDS then
            startSmoke(car)
        elseif not onGround and #state.smoke>0 then
            state.smoke=stopFX(state.smoke)
            state.smokeAttempted=false
        end
        if state.chordTime>=FIRE_HOLD_SECONDS then
            state.chordLocked=true
            state.fireMode=not state.fireMode
            resetInput(down)
            if state.fireMode then
                vise.log(TAG.." Fire Mode ON")
                state.retries=0
                startFlames(car)
            else
                vise.log(TAG.." Fire Mode OFF")
                state.hotSpots=stopFX(state.hotSpots or {})
                state.embers=stopFX(state.embers or {})
                state.flames=stopFX(state.flames)
                stopBoostFX()
                stopTrail()
                state.fireAttempted=false
                state.fireTripped=false
            end
        end
    end
    if not state.fireMode and #state.flames>0 then state.flames=stopFX(state.flames) end
end

-- Keep a residual heat/sweat state after dismount or manual deactivation.
-- Does not instantly dry the character or affect health.
local function updateSweat(ped,dt)
    if state.sweatUnsupported then return end
    if state.fireMode and valid(ped) and not state.sweat[ped] then
        state.sweat[ped]={amount=15,nextApply=0}
    end
    for entity,heat in pairs(state.sweat) do
        if not valid(entity) then
            state.sweat[entity]=nil
        else
            local hot=state.fireMode and entity==ped
            local delta=hot and SWEAT_MAX/SWEAT_WARMUP or -SWEAT_MAX/SWEAT_COOLDOWN
            heat.amount=clamp(heat.amount+delta*dt,0,SWEAT_MAX)
            if state.time>=heat.nextApply or heat.amount==0 then
                local _,ok=invoke("PED::SET_PED_SWEAT","h,f32->",entity,heat.amount)
                if not ok then _,ok=invoke("0xA69C82E0D84FBFA0","h,f32->",entity,heat.amount) end
                heat.nextApply=state.time+0.20
                if not ok then state.sweatUnsupported=true end
                if not ok or heat.amount==0 then state.sweat[entity]=nil end
            end
        end
    end
end

local function nativeVec(name,sig,...)
    local ok,x,y,z=pcall(vise.native.call,name,sig,...)
    if ok and finite(x) and finite(y) and finite(z) then return x,y,z end
    return nil
end

local function paintRoad(car,contact,vx,vy)
    if not state.fireMode or state.fireTripped then
        if #road>0 or lastRoad then expireRoad(true) end
        return
    end
    expireRoad(false)
    if not contact or not finite(vx) or not finite(vy) or vx*vx+vy*vy<4 then
        lastRoad=nil
        return
    end
    local w=getWheels(car)[2]
    local x,y,z
    if w.bone then
        x,y,z=nativeVec("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",car,w.bone)
    end
    if not x then
        x,y,z=nativeVec("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS","h,v3->v3",car,0,w.y,w.z)
    end
    if not x then lastRoad=nil;return end
    z=z-0.30
    local old=lastRoad
    if not old then lastRoad={x,y,z};return end
    local dx,dy,dz=x-old[1],y-old[2],z-old[3]
    local dist=math.sqrt(dx*dx+dy*dy)
    if dist>6 or math.abs(dz)>1.2 then lastRoad={x,y,z};return end
    if dist<ROAD_SPACING then return end
    -- Use previous contact positions, so the fire stays behind the bike.
    local steps=math.min(4,math.floor(dist/ROAD_SPACING))
    for i=0,steps-1 do
        local t=i/steps
        placeRoad(old[1]+dx*t,old[2]+dy*t,old[3]+dz*t)
    end
    lastRoad={x,y,z}
end

-- Wind velocity relative to the moving bike. The local API exposes only
-- ambient magnitude, so use a slowly veering simulated world bearing.
local function windFX(car,vx,vy,fx,fy)
    if not state.fireMode or state.fireTripped or not state.windNodes or state.time<state.windTick then return end
    local t=state.time
    state.windTick=t+0.05
    local speed=invoke("MISC::GET_WIND_SPEED","->f32")
    speed=finite(speed) and clamp(speed,0,24) or 1.5
    local bearing=0.8+0.6*math.sin(t*0.16)+0.12*math.sin(t*1.9)
    local gust=speed*(1+0.23*math.sin(t*3.7))
    local ax=gust*math.cos(bearing)-(vx or 0)
    local ay=gust*math.sin(bearing)-(vy or 0)
    local len=fx and math.sqrt(fx*fx+fy*fy) or 0
    if len>0.15 then state.wx=fx/len; state.wy=fy/len end
    local x,y=state.wx or 0,state.wy or 1
    local norm=math.sqrt(ax*ax+ay*ay+144)
    local cross=(ax*y-ay*x)/norm
    local along=(ax*x+ay*y)/norm
    for _,node in ipairs(state.windNodes) do
        local reach=node.smoke and 0.30 or 0.095
        local angle=node.smoke and 65 or 43
        local flutter=1+0.12*math.sin(14*t+node.w.y+node.side)
        invoke("0x36B017C42C5B56A0","i32,v3,v3->",node.id,
            cross*reach*flutter,node.w.y+node.side*0.21+along*reach*flutter,node.w.z+0.04,
            -along*angle*flutter,cross*angle*flutter,0)
    end
end

local function wheelGlow(car)
    if not state.fireMode or state.fireTripped or #state.flames==0 then return end
    if state.pulse and state.time-state.ignitedAt>=0.19 then
        state.pulse=false
        for _,h in ipairs(state.flames) do
            invoke("0x672F6C48E561E3F2","i32,f32->",h,FIRE_SCALE)
        end
    end
    if state.time>=(state.nextFlicker or 0) then
        state.nextFlicker=state.time+0.075
        for i,h in ipairs(state.hotSpots or {}) do
            local peak=math.max(0,math.sin(state.time*15+i*math.pi+math.sin(state.time*8+i)))
            invoke("0x672F6C48E561E3F2","i32,f32->",h,0.27+0.28*peak)
        end
        for i,h in ipairs(state.flames) do
            local t=state.time
            local wave=math.sin(24*t+2.4*i)+0.55*math.sin(43*t-i*1.6)
            invoke("0x672F6C48E561E3F2","i32,f32->",h,FIRE_SCALE*(1.21+0.31*wave))
        end
    end
    local flash=math.max(0,1-(state.time-state.ignitedAt)/0.35)
    for _,w in ipairs(getWheels(car)) do
        local x,y,z
        if w.bone then
            x,y,z=nativeVec("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE","h,i32->v3",car,w.bone)
        end
        if not x then x,y,z=nativeVec("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3",car,0,w.y,w.z) end
        if x then
            local flicker=0.95+0.22*math.sin(state.time*31+w.y*3)+0.13*math.sin(state.time*48+w.y)
            invoke("GRAPHICS::DRAW_LIGHT_WITH_RANGE","v3,i32,i32,i32,f32,f32->",
                x,y,z,255,78,9,1.45+0.9*flash,(95+190*flash)*flicker)
        end
    end
end

local function velocity(car,dt)
    local x,y,z=nativeVec("ENTITY::GET_ENTITY_SPEED_VECTOR","h,b->v3",car,false)
    if x then return x,y,z end
    -- Fallback for builds without the velocity native: consecutive world positions.
    local px,py,pz=nativeVec("ENTITY::GET_ENTITY_COORDS","h,b->v3",car,true)
    if not px then return nil end
    local old=state.prevPos
    state.prevPos={px,py,pz}
    if not old then return nil end
    local x1,y1,z1=(px-old[1])/dt,(py-old[2])/dt,(pz-old[3])/dt
    if math.sqrt(x1*x1+y1*y1+z1*z1)>180 then
        return nil
    end
    return x1,y1,z1
end

local function bikeBoost(car,dt,inAir,holding,vx,vy,vz)
    if not holding then
        if state.boostActive then vise.log(TAG.." boost released") end
        state.boostActive=false
        state.heading=nil
        return
    end
    local fx,fy,fz=nativeVec("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",car)
    if not fx then return end
    if not inAir then fz=0 end
    local length=math.sqrt(fx*fx+fy*fy+fz*fz)
    if length<0.001 then return end
    fx,fy,fz=fx/length,fy/length,fz/length
    if not vx then return end
    if not state.boostActive then
        state.boostActive=true
        vise.log(TAG.." boost held")
    end

    -- Follow the CURRENT nose on every tick, including pitch. Do not cache
    -- the launch direction or add power in the direction of sideways momentum.
    local along=vx*fx+vy*fy+vz*fz
    local thrust=clamp(AIR_BOOST_TARGET-along,0,AIR_BOOST_ACCEL*dt)
    local ix,iy,iz=fx*thrust,fy*thrust,fz*thrust

    -- Oppose drift perpendicular to the motor's current horizontal heading.
    -- This is damping, not lateral propulsion. Along/nose thrust is the only
    -- positive driving force. Turning the bike redirects its flight naturally.
    local horizontal=math.sqrt(fx*fx+fy*fy)
    local hx,hy
    if horizontal>0.12 then
        hx,hy=fx/horizontal,fy/horizontal
        state.heading={hx,hy}
    elseif state.heading then
        hx,hy=state.heading[1],state.heading[2]
    end
    if inAir and hx then
        local rx,ry=hy,-hx
        local lateral=vx*rx+vy*ry
        local correction=clamp(-lateral,-AIR_SIDE_DAMP*dt,AIR_SIDE_DAMP*dt)
        ix,iy=ix+rx*correction,iy+ry*correction
    end

    if math.abs(ix)+math.abs(iy)+math.abs(iz)>0.0001 then
        local _,ok=invoke("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS",
            "h,i32,v3,b,b,b,b->",car,1,ix,iy,iz,false,false,true,false)
        if not ok then state.boostActive=false end
    end
end

-- Protect only a high fall and its impact. Never enable the old rider-lock or
-- wheelie limiter. Restore original damageability after the landing.
local function damageable(entity)
    local d,ok=invoke("ENTITY::GET_ENTITY_CAN_BE_DAMAGED","h->b",entity)
    if ok and type(d)=="boolean" then return d end
    d,ok=invoke("0x0D0FFA028A20618C","h->b",entity)
    if ok and type(d)=="boolean" then return d end
    return nil
end

local function guardEntity(entity,owner,vehicle)
    if not valid(entity) or state.landingGuards[entity] then return end
    local before=damageable(entity)
    -- Respect existing trainer god mode and unknown getter behavior.
    if before~=true then return end
    local _,ok=invoke("ENTITY::SET_ENTITY_CAN_BE_DAMAGED","h,b->",entity,false)
    if ok then
        state.landingGuards[entity]={owner=owner,vehicle=vehicle,started=state.time,groundedAt=nil}
        vise.log(TAG.." high-fall damage guard enabled")
    end
end

local function restoreGuard(entity)
    if valid(entity) then
        local _,ok=invoke("ENTITY::SET_ENTITY_CAN_BE_DAMAGED","h,b->",entity,true)
        if not ok then return false end
    end
    state.landingGuards[entity]=nil
    return true
end

local function restoreAllGuards()
    for entity in pairs(state.landingGuards) do restoreGuard(entity) end
end

local function updateGuards(currentPed,currentCar)
    for entity,rec in pairs(state.landingGuards) do
        if not valid(entity) or (valid(currentPed) and rec.owner~=currentPed) then
            restoreGuard(entity)
        else
            local tracked=entity
            if entity==rec.owner and currentCar==rec.vehicle and valid(currentCar) then
                tracked=currentCar
            end
            local air,ok=invoke("ENTITY::IS_ENTITY_IN_AIR","h->b",tracked)
            if ok and air==true then
                rec.groundedAt=nil
            elseif ok and air==false then
                if entity==rec.owner and tracked==entity then
                    local rag=invoke("PED::IS_PED_RAGDOLL","h->b",entity)
                    local speed=invoke("ENTITY::GET_ENTITY_SPEED","h->f32",entity)
                    if rag==true and finite(speed) and speed>2 then
                        rec.groundedAt=nil
                    else
                        rec.groundedAt=rec.groundedAt or state.time
                    end
                else
                    rec.groundedAt=rec.groundedAt or state.time
                end
                if rec.groundedAt and state.time-rec.groundedAt>=LANDING_GRACE then
                    restoreGuard(entity)
                end
            elseif state.time-rec.started>LANDING_FAILSAFE then
                restoreGuard(entity)
            end
        end
    end
end

local function landingGuard(ped,car,inAir,hag,vz)
    if not inAir then return end
    if (finite(hag) and hag>=LANDING_HEIGHT) or (finite(vz) and vz<=-LANDING_FALL_SPEED) then
        guardEntity(ped,ped,car)
        guardEntity(car,ped,car)
    end
end

local function doHop(height,car,inAir)
    local speed=math.sqrt(2*9.81*height*state.factor)
    if inAir then speed=speed*0.75 end
    state.impulse=speed/HOP_FRAMES
    state.push=HOP_FRAMES
    state.lastHop=state.time
    state.hopLocked=true
    state.hopSawAir=false
    state.pendingWheelie=nil
    vise.log(TAG..string.format(" hop %.2f m target",height*state.factor))
end

local function hopHeight(charge,wheelie)
    if not state.fireMode then
        -- Bicycles keep their original 1 m target; motorcycles reach 2 m.
        local cap=state.factor==1.0/1.1 and NORMAL_HOP_HEIGHT or NORMAL_MODE_MAX_HEIGHT
        local base=wheelie and WHEELIE_TAP_HEIGHT or 0.30
        local f=clamp(charge/NORMAL_MODE_CHARGE_SECONDS,0,1)
        return base+(cap-base)*f
    end
    local h
    if charge<=NORMAL_CHARGE_SECONDS then
        local f=charge/NORMAL_CHARGE_SECONDS
        h=NORMAL_HOP_HEIGHT*(MIN_HEIGHT_FRACTION+(1-MIN_HEIGHT_FRACTION)*f)
        if wheelie then h=math.max(h,WHEELIE_TAP_HEIGHT) end
    else
        local f=(charge-NORMAL_CHARGE_SECONDS)/(CHARGE_SECONDS-NORMAL_CHARGE_SECONDS)
        h=NORMAL_HOP_HEIGHT+(MAX_HOP_HEIGHT-NORMAL_HOP_HEIGHT)*math.min(1,f)
    end
    return h
end

local function hopControls(car,dt,inAir,down,wheelie,contact)
    -- Only one hop per actual takeoff. Some bikes keep one wheel touching:
    -- after a short contact interval, a new tap is allowed.
    if state.hopLocked then
        if inAir and not contact then state.hopSawAir=true end
        if contact and (state.hopSawAir or state.time-state.lastHop>=WHEELIE_COOLDOWN) then
            state.hopLocked=false
        end
    end
    if contact then state.lastGround=state.time end
    local coyote=state.lastGround~=nil and state.time-state.lastGround<=COYOTE_SECONDS
    local canHop=(contact or (not wheelie and coyote)) and not state.hopLocked
    local cooldown=wheelie and WHEELIE_COOLDOWN or COOLDOWN
    if down and not state.held then
        state.armed=canHop or wheelie
        state.charge=0
        state.wheelieCharge=wheelie
    end
    if down and state.armed then
        local limit=state.fireMode and CHARGE_SECONDS or NORMAL_MODE_CHARGE_SECONDS
        state.charge=math.min(limit,state.charge+dt)
    end
    if not down and state.held and state.armed then
        local asWheelie=wheelie or state.wheelieCharge
        local height=hopHeight(state.charge,asWheelie)
        if canHop and state.time-state.lastHop>=(asWheelie and WHEELIE_COOLDOWN or cooldown) and state.push==0 then
            doHop(height,car,inAir and not contact)
        elseif asWheelie and state.charge<=WHEELIE_TAP_MAX then
            -- A tap made just before touchdown is queued. No mid-air double jump.
            state.pendingWheelie={height=height,untilTime=state.time+WHEELIE_INPUT_BUFFER}
        end
        state.armed=false
        state.wheelieCharge=false
        state.charge=0
    end
    state.held=down
    local q=state.pendingWheelie
    if q then
        if state.time>q.untilTime then
            state.pendingWheelie=nil
        elseif contact and not state.hopLocked and state.push==0
            and state.time-state.lastHop>=WHEELIE_COOLDOWN then
            doHop(q.height,car,false)
        end
    end
end

-- Ground-only wheelies / rolling front-wheel rides for motorbikes.
-- Stick back lifts the front; stick forward lifts the rear (no brake needed).
-- No forced rotation, orientation lock, rider lock or changes to airborne pitch.
local function pedalAmount(axis,alias,key)
    if keyDown(key) then return 1 end
    if vise.input.pad_axis then
        local ok,v=pcall(vise.input.pad_axis,axis)
        if ok and finite(v) and v>0.02 then return clamp(v,0,1) end
    end
    return trigger(axis,alias) and 1 or 0
end

local function ridePitchAssist(car,dt,contact,fx,fy,fz,vx,vy,boosting)
    if state.factor~=1.0 or not contact or not finite(fz) or not finite(vx)
        or not finite(vy) or vx*fx+vy*fy<=0.65 then
        state.pitchAssist=nil
        return
    end
    local ok,ly=pcall(vise.input.pad_axis,"LY")
    ly=ok and finite(ly) and ly or 0
    local brake=pedalAmount("LT","L2",KEYBOARD_BRAKE)>0.12
    local gas=pedalAmount("RT","R2",KEYBOARD_THROTTLE)
    local throttle=gas>0.12
    local frontKey=keyDown(KEYBOARD_PITCH)
    local rearKey=keyDown(KEYBOARD_REAR_PITCH)
    local keyboard=false
    local sign
    -- Both pedals remain reserved for the Fire Mode burnout chord.
    if not (brake and throttle) then
        if ly>PITCH_ASSIST_THRESHOLD then
            sign=-1
        elseif ly< -PITCH_ASSIST_THRESHOLD and not brake then
            sign=1
        elseif rearKey and (throttle or brake) then
            sign=-1; keyboard=true
        elseif frontKey and brake then
            sign=-1; keyboard=true -- retain the old S + I stoppie shortcut
        elseif frontKey and throttle then
            sign=1; keyboard=true
        end
    end
    if not sign then state.pitchAssist=nil; return end
    local upright=invoke("ENTITY::GET_ENTITY_UPRIGHT_VALUE","h->f32",car)
    if finite(upright) and upright<0.50 then
        state.pitchAssist=nil
        return
    end
    local pitch=math.asin(clamp(fz,-1,1))*sign
    if pitch>0.92 or pitch< -0.32 then state.pitchAssist=nil; return end
    local a=state.pitchAssist
    if not a or a.sign~=sign then
        a={sign=sign,last=pitch,integral=0}
        state.pitchAssist=a
    end
    local rate=clamp((pitch-a.last)/dt,-5,5)
    a.last=pitch
    local amount=keyboard and 1 or clamp((math.abs(ly)-PITCH_ASSIST_THRESHOLD)/(1-PITCH_ASSIST_THRESHOLD),0,1)
    local heavy=state.avarus
    local goal
    if sign==1 then goal=0.40+0.25*amount
    else goal=0.24+0.24*amount end -- progressive rolling attitude, up to ~27 degrees
    local err=goal-pitch
    a.integral=clamp(a.integral+err*dt,0,0.65)
    local maxPush=heavy and PITCH_ASSIST_HEAVY_MAX_PUSH or PITCH_ASSIST_MAX_PUSH
    local kp=heavy and 32 or 23
    local ki=heavy and 20 or 12
    local raw=(err*kp-rate*5+a.integral*ki)*math.min(dt,0.05)
    -- Front lift has only upward support as before. During a held front-wheel
    -- ride, gently counter excessive nose-down rotation to sustain the pose.
    local impulse
    if sign==1 then
        impulse=err< -0.08 and 0 or clamp(raw,0,maxPush)
    else
        local correction=(pitch>goal+0.03 or (pitch>goal-0.08 and rate>0.4))
        impulse=clamp(raw,correction and -maxPush*0.55 or 0,maxPush)
    end
    if math.abs(impulse)>0.0001 then
        -- Vice Wheelie convention: local force, world-space point of application.
        local arm=heavy and 0.95 or 0.75
        for side=-1,1,2 do
            invoke("ENTITY::APPLY_FORCE_TO_ENTITY","h,i32,v3,v3,i32,b,b,b,b,b->",
                car,1,0,0,impulse*side*sign,fx*arm*side,fy*arm*side,fz*arm*side,
                0,true,true,true,false,true)
        end
    end
    -- A lifted driven rear wheel loses traction. Supply modest horizontal
    -- forward drive only while the rider actually holds throttle and the
    -- requested rear lift is already present. No velocity set or free boost.
    if sign==-1 and not brake and throttle and pitch>=0.16 and pitch<=0.80
        and state.push==0 and not (boosting and state.fireMode) then
        local length=math.sqrt(fx*fx+fy*fy)
        if length>0.3 then
            local hx,hy=fx/length,fy/length
            local speed=vx*hx+vy*hy
            local drive=clamp(FRONT_WHEEL_DRIVE_SPEED-speed,0,FRONT_WHEEL_DRIVE_ACCEL*gas*math.min(dt,0.05))
            if drive>0.0001 then
                invoke("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS","h,i32,v3,b,b,b,b->",
                    car,1,hx*drive,hy*drive,0,false,false,true,false)
            end
        end
    end
end

local function tick(dt)
    dt = tonumber(dt) or 0
    local down = vise.input.pad_is_down(HOP_BUTTON) == true
        or keyDown(KEYBOARD_BUTTON)
    local boosting = vise.input.pad_is_down(AIR_BOOST_BUTTON)==true or keyDown(KEYBOARD_BOOST)
    if not vise.native.available() or dt > 0.25 or dt <= 0 then
        disableFire(down)
        if vise.native.available() then restoreAllGuards() end
        return
    end
    state.time = state.time + dt
    monitorFire()

    local faded = invoke("CAM::IS_SCREEN_FADED_OUT", "->b")
    local fading = invoke("CAM::IS_SCREEN_FADING_OUT", "->b")
    if faded == true or fading == true then
        disableFire(down)
        updateSweat(nil,dt)
        restoreAllGuards()
        return
    end

    local ped = invoke("PLAYER::PLAYER_PED_ID", "->h")
    if not valid(ped) then
        updateGuards(nil,nil)
        state.car = nil
        disableFire(down)
        updateSweat(nil,dt)
        return
    end
    local car = invoke("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if not valid(car) or invoke("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", car, -1) ~= ped then
        updateGuards(ped,nil)
        state.car = nil
        disableFire(down)
        updateSweat(nil,dt)
        return
    end

    updateGuards(ped,car)
    if car ~= state.car then
        disableFire(down)
        state.car = car
        state.factor = classify(car, ped)
        resetInput(down)
        if state.factor then vise.log(TAG .. " bike ready; normal hops enabled; hold R2 + L2 / W + S for 2s to enable Fire Mode") end
        updateSweat(nil,dt)
        return
    end
    if not state.factor then
        disableFire(down)
        updateSweat(nil,dt)
        return
    end

    local inAir, airOK = invoke("ENTITY::IS_ENTITY_IN_AIR", "h->b", car)
    updateFire(car,ped,dt,down,airOK and inAir==false)
    updateSweat(ped,dt)
    if state.fireMode and not state.fireTripped and state.nextRetry and state.time>=state.nextRetry and (state.retries or 0)<3 then
        state.nextRetry=state.time+1
        local lost=#state.flames==0
        if not lost then
            local exists,ok=invoke("0x9E1770D5622A500A","i32->b",state.flames[1])
            lost=ok and exists==false
        end
        if lost then
            state.retries=(state.retries or 0)+1
            state.fireAttempted=false
            startFlames(car,true)
        end
    end
    wheelGlow(car)
    if not airOK then
        expireRoad(true)
        stopBoostFX()
        stopTrail()
        resetInput(down)
        return
    end
    local vx,vy,vz=velocity(car,dt)
    local hag=invoke("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND","h,b->f32",car,false)
    local fx,fy,fz=nativeVec("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",car)
    windFX(car,vx,vy,fx,fy)
    local wheelie=finite(fz) and fz>=0.30
    -- Some builds mark the vehicle airborne when only its rear wheel is on
    -- the ground. The conservative near-ground measurement covers that case.
    local rearContact=wheelie and finite(hag) and finite(vz)
        and hag>=0 and hag<=0.60+0.85*fz and math.abs(vz)<1.4
    local contact=not inAir or rearContact
    updateTrail(car,contact,vx,vy)
    paintRoad(car,contact,vx,vy)
    landingGuard(ped,car,inAir,hag,vz)
    -- Front-wheel contact during an assisted stoppie may also be flagged
    -- airborne by the game. Use the conservative near-ground test for torque
    -- only; leave hop, boost and fall detection exactly as before.
    local oneWheelContact=finite(fz) and math.abs(fz)>=0.12
        and finite(hag) and finite(vz) and hag>=0
        and hag<=0.60+0.85*math.abs(fz) and math.abs(vz)<1.4
    ridePitchAssist(car,dt,contact or oneWheelContact,fx,fy,fz,vx,vy,boosting)
    hopControls(car,dt,inAir,down,wheelie,contact)

    if state.push > 0 then
        -- Same world-space, mass-scaled, two-tick center-of-mass impulse as original.
        -- VISE v3 arguments are supplied as three scalar coordinates.
        local _, ok = invoke("ENTITY::APPLY_FORCE_TO_ENTITY_CENTER_OF_MASS",
            "h,i32,v3,b,b,b,b->", car, 1, 0.0, 0.0, state.impulse,
            false, false, true, false)
        if ok then state.push = state.push - 1 else state.push = 0 end
    end
    if not state.fireMode then return end
    local flying=inAir and not contact
    -- Raw L3 drives the same short burst across takeoff and landing.
    if boosting then
        invoke("PAD::DISABLE_CONTROL_ACTION","i32,u32,b->",0,HORN_ACTION,true)
    else
        state.boostTime=0
    end
    local remaining=0.65-(state.boostTime or 0)
    local thrustOn=boosting and remaining>0.000001
    local burstDt=thrustOn and math.min(dt,remaining) or dt
    if thrustOn then state.boostTime=state.boostTime+burstDt end
    bikeBoost(car,burstDt,flying,thrustOn,vx,vy,vz)
    updateBoostFX(car,thrustOn)
    -- Let the game integrate angular momentum. Only assist a stalled nose-up bike.
    if not flying then state.nextNudge=0 end
    local pull=false
    if flying and state.avarus and fx and fz>0.43 then
        local ok,ly=pcall(vise.input.pad_axis,"LY")
        pull=(ok and finite(ly) and ly< -0.72) or keyDown("S")
    end
    local old=state.lastNose
    if pull and old and (fx-old[1])^2+(fy-old[2])^2+(fz-old[3])^2 < (0.38*dt)^2 then
        state.stall=(state.stall or 0)+dt
    else
        state.stall=0
    end
    state.lastNose=pull and {fx,fy,fz} or nil
    if state.stall>=0.11 and state.time>=(state.nextNudge or 0) then
        state.stall=0
        state.nextNudge=state.time+0.33
        -- Equal opposing local impulses at front and rear produce pitch torque.
        for side=-1,1,2 do
            invoke("ENTITY::APPLY_FORCE_TO_ENTITY","h,i32,v3,v3,i32,b,b,b,b,b->",
                car,1,0,0,0.52*side,0,0.82*side,0,0,true,true,true,false,false)
        end
    end
end

if vise.on_unload then
    pcall(vise.on_unload,function() pcall(disableFire,false); pcall(restoreAllGuards) end)
end
vise.on_tick(tick)
vise.log(TAG .. " loaded: Fire Mode R2 + L2 / W + S (2 seconds); Circle / keyboard B, hold then release. Normal max " .. tostring(NORMAL_MODE_MAX_HEIGHT) .. " m, Fire max " .. tostring(MAX_HOP_HEIGHT) .. " m; L3 / X Fire Mode boost (no glide), left stick down wheelie, up front-wheel ride, keyboard W+I / W+K, wheelie taps, high-fall protection")
