return function(self, dt, area)
    updateBattlefieldCommonState(self, dt)

      local timeStopActive = (self.timeStopT or 0) > 0

      -- Forward declare battle helpers to handle mutual recursion and scoping
      local beginDeath, damageAlly, damageEnemy, updateCollider, computePreciseMarkAnchor

      beginDeath = function(ent)
      if not ent or ent.dying then return end

      -- If time stop is active, we do not allow units to die.
      -- They will be processed when the time stop duration ends.
      if (self.timeStopT or 0) > 0 then
        return
      end

      -- Track ally deaths for wave economy (moved to top of beginDeath)
      if ent.side == 'ally' then
        self._allyDeathsWave = (self._allyDeathsWave or 0) + 1
      end

      -- Undying Soul Imprint intercept
      if ent.side == 'ally' and ent.imprints and not ent.isUndyingSoul and not ent.undyingSoulRising then
        local si, imp = findImprintSlotById(ent, 'undying_soul')
        if imp then
          ent.undyingSoulRising = true
          ent.reviveT = 0
          ent.dying = true
          ent.hp = 0
          ent.invuln = true -- Stay invulnerable while rising
          ent.coolTicks = 999999

          local atkFrac = (imp.stats and imp.stats.atkFrac) or 0.4
          ent._undyingSoulAtkFrac = atkFrac

          -- Play death animation normally
          if ent.anim then
            ent.anim.name = 'death'
            ent.anim.t = 0
            ent.anim.frame = 1
            ent.anim.reverse = nil
          end

          return
        end
      end

      -- Revival Imprint intercept
      if ent.side == 'ally' and ent.imprints and not ent.revivedAlready then
        local si, imp = findImprintSlotById(ent, 'revival')
        if imp then
          ent.revivedAlready = true
          ent.reviving = true
          ent.reviveT = 0
          ent.reviveDur = 1.6 -- Fall+Down+Rise (Will be dynamic in update)
          ent.dying = true
          ent.hp = 0
          ent.invuln = true -- Stay invulnerable while reviving
          ent.coolTicks = 999999

          local hpFrac = (imp.stats and imp.stats.hpFrac) or 0.4
          local atkBoost = (imp.stats and imp.stats.atkBoost) or 0.2
          local duration = (imp.stats and imp.stats.duration) or 4

          ent._reviveHpFrac = hpFrac
          ent._reviveAtkBoost = atkBoost
          ent._reviveBuffDur = duration
          ent.hitFlash = nil
          ent.hitShake = nil

          if ent.anim then
            ent.anim.name = 'death'
            ent.anim.t = 0
            ent.anim.frame = 1
            ent.anim.reverse = nil
          end
          return
        end
      end

      -- Self Destruct Imprint intercept
      local hasSelfDestruct = false
      if ent.imprints then
        for _, imp in pairs(ent.imprints) do
          if imp and imp.id == 'self_destruct' then
            hasSelfDestruct = true
            break
          end
        end
      end

      if hasSelfDestruct then
        ent.selfDestructing = true
        ent.selfDestructT = 0
        ent.selfDestructDur = 0.5 -- 0.5s of "brightening"
        ent.dying = true          -- Mark as dying to stop AI and targeting
        ent.hp = 0
        ent.coolTicks = 999999
        ent.hitFlash = nil
        ent.hitShake = nil
        -- Force idle animation during self destruct priming
        if ent.anim then
          ent.anim.name = 'idle'
          ent.anim.t = 0
          ent.anim.frame = 1
          ent.anim.reverse = nil
        end
        return
      end

      ent.dying = true
      ent.hp = 0
      ent.coolTicks = 999999 -- prevent further attacks
      -- Clear status effects on death to prevent visual ghosts
      ent.fearT = nil
      ent.poison = nil
      -- Note: hitFlash and hitShake are intentionally preserved so a death-blow still shows the hit effect
      if ent.anim then
        ent.anim.name = 'death'
        ent.anim.t = 0
        ent.anim.frame = 1
        ent.anim.reverse = nil
      end
      -- Track death elapsed to provide a safety finalizer in case an anim never completes
      ent.deathT = 0.0
    end

    local hitSfxWindow = { t = 0, count = 0 }
    local function canPlayHitSfx()
      local now = love.timer.getTime()
      if (not hitSfxWindow.t) or (now - hitSfxWindow.t > 0.60) then
        hitSfxWindow.t = now
        hitSfxWindow.count = 0
      end
      if hitSfxWindow.count >= 1 then
        return false
      end
      hitSfxWindow.count = hitSfxWindow.count + 1
      return true
    end

    local function playHitMetalFleshSfx()
      local sfx = self.assets and self.assets.audio and self.assets.audio.hitMetalFlesh
      if not sfx then return end
      if not canPlayHitSfx() then return end
      local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
      local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.hitMetalFlesh) or 1.0
      -- Pitch random: ±4% ~ ±8% (overall slightly lower)
      local mag = 0.04 + love.math.random() * 0.04
      local sign = (love.math.random() < 0.5) and -1 or 1
      local pitch = 0.94 + sign * mag
      -- Volume random: ±3 dB
      local db = (love.math.random() * 6.0 - 3.0)
      local volMul = math.pow(10, db / 20)
      if sfx.setVolume then sfx:setVolume(baseVol * baseGain * volMul * 0.90) end
      if sfx.setPitch then sfx:setPitch(pitch) end
      if sfx.isPlaying and sfx:isPlaying() then sfx:stop() end
      if sfx.play then sfx:play() end
    end

    -- Elite Orc (정예 오크) stun: 5% chance on hit, 1.0s duration, 3.0s internal cooldown
    local function tryEliteOrcStun(source, target)
      if not (source and source.alive and target and target.alive) then return end
      if not (source.skin == 'Orc Veteran' or source.kind == 'Orc Veteran' or source.kind == '정예 오크' or source.kind == '(정예 오크) Orc Veteran' or source.nameKo == '정예 오크') then
        return
      end
      local currT = love.timer.getTime()
      if source._orcVetStunICDT and currT < source._orcVetStunICDT then return end
      if love.math.random() < 0.10 then
        target.stunT = (target.stunT or 0) + 1.0
        source._orcVetStunICDT = currT + 3.0
        if _G.Render2 and _G.Render2.addBashEffect then
          local tx, ty = computePreciseMarkAnchor(target)
          _G.Render2.addBashEffect(tx, ty)
        end
      end
    end

    local function markFirstHitUsed(source)
      if not source or source.firstHitUsed or not source.randomOptions then return end
      local has = false
      for _, opt in ipairs(source.randomOptions) do
        if opt and opt.id == '04' then
          has = true; break
        end
      end
      if has then
        source.firstHitUsed = true
        -- Refresh stats to remove the bonus for subsequent hits
        if source.side == 'ally' then
          source._firstHitRefreshed = true
          local enemyCount = 0
          if self.enemies then
            for _, e in ipairs(self.enemies) do
              if e.alive and not e.dying then enemyCount = enemyCount + 1 end
            end
          end
          local jungsuBalance = (self.ui and self.ui.jungsuBalance) or 0
          local deadAllyCount = (self._allyDeathsWave or 0)
          applyRandomOptionsToAllyEntity(source, nil, enemyCount, jungsuBalance, deadAllyCount, self.isJudgementWave,
            self.isBossWave)
          source._firstHitRefreshed = nil
        end
      end
    end

    local function tryCounterStanceReflect(target, source, amount)
      if not (target and source and source.alive and not source.dying) then return end
      if not (target.skill and target.skill.kind == 'CounterStance') then return end
      local s = target.skill
      local active = (s.active == true) or (s.state == 'active')
      if not active then return end
      local reflected = math.max(0, math.floor((tonumber(amount) or 0) * (tonumber(s.reflectFrac or 1.0) or 1.0) + 0.5))
      if reflected <= 0 then return end
      damageEnemy(source, reflected, target)
      self.vfx = self.vfx or {}
      local tx, ty = computePreciseMarkAnchor(source)
      local ang = -math.pi * 0.25
      local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
      table.insert(self.vfx,
        { kind = 'riposte_chop', t = 0, dur = 0.14, x = tx, y = ty, ang = ang, len = len, w = 3, col = { 0.78, 0.86, 1.0 } })
    end

    -- Damage application with aura/self DR for allies
    damageAlly = function(target, amount, source)
      -- Blind check: if source exists and is blinded, this attack misses
      if source and (source.blindT or 0) > 0 then
        if target then
          target.hitFlash = { t = 0, dur = 0.16 }
        end
        return
      end

      -- Pre-cast invulnerability: if unit is currently invulnerable, ignore damage entirely
      if target and (target.invuln == true or (target._invulnT or 0) > 0) then
        target.hpbarShowT = math.max(target.hpbarShowT or 0, 0.25)
        target.hitFlash = { t = 0, dur = (self.ui and self.ui.battle and self.ui.battle.hitFlashDur) or 0.16 }
        -- Show fortify pulse effect when shielding (same visual as 견고함 imprint hit)
        if target.skill and (target.skill.kind == 'ShieldWall' or target.skill.kind == 'CounterStance') then
          target._fortifyPulseStart = love.timer.getTime()
        end
        tryCounterStanceReflect(target, source, amount)
        return
      end
      local drAura = 0
      for _, a in ipairs(self.allies) do
        if a.alive and a.aura then
          local dx, dy = target.x - a.x, target.y - a.y
          if (dx * dx + dy * dy) <= (a.auraRadius or 0) ^ 2 then
            drAura = math.max(drAura, a.auraDR or 0)
          end
        end
      end
      local drSelf = math.max(0, math.min(1, target and target.selfDR or 0))
      -- Combine DR multiplicatively (non-stacking): total = 1 - (1-aura)*(1-self)
      local totalDR = 1 - (1 - drAura) * (1 - drSelf)

      -- Block check (from block imprint)
      if target and target.imprints and not target.isUndyingSoul then
        for _, imp in pairs(target.imprints) do
          if imp.id == 'block' and imp.stats and imp.stats.blockProb then
            if love.math.random() < imp.stats.blockProb then
              -- Blocked! Show visual feedback (hit flash) but bypass damage calculation
              target.hpbarShowT = 2.0
              target.hitFlash = { t = 0, dur = (self.ui and self.ui.battle and self.ui.battle.hitFlashDur) or 0.16 }
              -- Set block indicator timer for UI icon display
              target.blockT = 0.4
              return
            end
          end
        end
      end

      -- Elite Orc (Orc Veteran) stun
      tryEliteOrcStun(source, target)

      -- If an ally takes damage, broadcast engagement so all allies join the fight
      if source and source.alive and not source.dying then
        self.allyDetectUnlocked = true
        self.globalAggroTarget = source
      end

      -- Apply Imprint DR
      if target and target.imprints and not target.isUndyingSoul then
        for _, imp in pairs(target.imprints) do
          if imp.stats and imp.stats.damageReduction then
            totalDR = 1 - (1 - totalDR) * (1 - imp.stats.damageReduction)
          end
        end
      end

      -- Consume "First Hit" random option bonus after this hit
      markFirstHitUsed(source)

      -- Apply Random Option 08: Madness (광기) - Damage taken increase
      if target and target.randomOptions then
        local dmgInc = 0
        for _, opt in ipairs(target.randomOptions) do
          if opt and opt.id == '08' then
            local p = parsePercentValue(opt.variant and (opt.variant.dmgTaken or opt.variant.value))
            if p then dmgInc = dmgInc + p end
          end
        end
        if dmgInc > 0 then
          amount = amount * (1.0 + dmgInc)
        end
      end

      if totalDR < 0 then totalDR = 0 elseif totalDR > 0.70 then totalDR = 0.70 end -- cap at 70%
      local final = math.max(0, math.floor(amount * (1 - totalDR) + 0.5))
      if final > 0 then
        playHitMetalFleshSfx()
      end
      target.hp = target.hp - final
      if final > 0 then
        target.damagePopups = target.damagePopups or {}
        local _si = math.min(1, #target.damagePopups)
        table.insert(target.damagePopups, { amt = math.floor(final + 0.5), t = 0, dur = 0.7, stackIdx = _si })
        if #target.damagePopups > 2 then
          table.remove(target.damagePopups, 1)
        end
      end
      -- Check for RandomOption 06 (배수진) / 09 (피의 가속) update on HP change
      if target.side == 'ally' and target.randomOptions then
        local enemyCount = 0
        if self.enemies then
          for _, e in ipairs(self.enemies) do
            if e.alive and not e.dying then enemyCount = enemyCount + 1 end
          end
        end
        local jungsuBalance = (self.ui and self.ui.jungsuBalance) or 0
        local deadAllyCount = (self._allyDeathsWave or 0)
        applyRandomOptionsToAllyEntity(target, nil, enemyCount, jungsuBalance, deadAllyCount, self.isJudgementWave,
          self.isBossWave)
      end
      -- Fortify imprint: brief inner rim highlight pulse on each hit that deals damage
      if final > 0 and target and target.imprints and not target.isUndyingSoul then
        for _, imp in pairs(target.imprints) do
          if imp and imp.id == 'fortify' then
            target._fortifyPulseStart = love.timer.getTime()
            break
          end
        end
      end

      -- Enlarge imprint trigger: 15% chance when hit; cannot re-trigger while active.
      if target and target.alive and not (target.enlargeT and target.enlargeT > 0) and target.imprints and not target.isUndyingSoul then
        for _, imp in pairs(target.imprints) do
          if imp and imp.id == 'enlarge' and imp.stats then
            local chance = imp.stats.chance or 0.15
            if love.math.random() < chance then
              local dur = imp.stats.duration or 4
              target.enlargeT = dur
              -- Apply bonuses: +30% Max HP (and current HP), +25% ATK
              local hpBoost = imp.stats.hpBoost or 0.30
              local atkBoost = imp.stats.atkBoost or 0.25
              target._enlargeAddedHP = math.floor((target.maxhp or 0) * hpBoost)
              target._enlargeAddedDmg = math.floor((target.dmg or 0) * atkBoost)
              target.maxhp = (target.maxhp or 0) + target._enlargeAddedHP
              target.hp = (target.hp or 1) + target._enlargeAddedHP
              target.dmg = (target.dmg or 0) + target._enlargeAddedDmg

              -- Visual feedback
              target.hitFlash = { t = 0, dur = 0.25 }
            end
          end
        end
      end
      -- Trigger HP bar visibility on hit
      target.hpbarShowT = 2.0
      -- White hit flash FX timer
      do
        local hfDur = (self.ui and self.ui.battle and self.ui.battle.hitFlashDur) or 0.16
        target.hitFlash = { t = 0, dur = hfDur }
      end
      -- Hit shake FX timer
      do
        local hs = (self.ui and self.ui.battle and self.ui.battle.hitShake) or { ampPx = 4, dur = 0.18 }
        target.hitShake = { t = 0, dur = hs.dur or 0.18, amp = hs.ampPx or 4 }
      end

      -- Random Option 07: Indomitable (불굴) - Survive once with 1 HP
      if target.hp <= 0 and target.side == 'ally' and target.randomOptions and not target._indomitableUsed then
        for _, opt in ipairs(target.randomOptions) do
          if opt and opt.id == '07' then
            target.hp = 1
            target._indomitableUsed = true
            target._invulnT = math.max(target._invulnT or 0, 1.0)
            target.invuln = true
            target.hitFlash = { t = 0, dur = 0.5 } -- longer flash for survival
            break
          end
        end
      end

      if target.hp <= 0 and not target.dying then beginDeath(target) end
    end

    local function rollBasicPierceProc(unit)
      if not (unit and unit.imprints) then return nil end
      if unit.sym ~= 'A' and unit.sym ~= 'M' then return nil end
      if unit.isUndyingSoul or not hasImprintId(unit, 'pierce') then return nil end
      local maxPierceTargets = getPierceParams(unit)
      if maxPierceTargets <= 0 then return nil end
      return { additionalHits = maxPierceTargets }
    end

    damageEnemy = function(target, amount, source, kb)
      if not (target and target.alive) then return end

      -- Consume "First Hit" random option bonus after this hit
      markFirstHitUsed(source)

      -- Imprint: Earthquake (지진) - On damage hit 8%
      if source and source.imprints and hasImprintId(source, 'earthquake') and source.alive then
        local now = love.timer.getTime()
        source._lastEarthquakeTime = source._lastEarthquakeTime or 0
        local dmgMult, chance, icd, stunDur = getEarthquakeParams(source)
        if now - source._lastEarthquakeTime >= icd then
          if love.math.random() < chance then
            source._lastEarthquakeTime = now
            self.earthquakeT = 1.2 -- Shake/Float duration increased from 0.8
            local enemies = (source.side == 'ally') and self.enemies or self.allies
            if enemies then
              local baseAtk = source.dmg or 0
              local eqDmg = math.floor(baseAtk * dmgMult + 0.5)
              for _, e in ipairs(enemies) do
                if e and e.alive and not e.dying then
                  if (self.timeStopT or 0) > 0 then
                    e._storedDamage = (e._storedDamage or 0) + eqDmg
                    e.hpbarShowT = 2.0
                    e.hitFlash = { t = 0, dur = 0.16 }
                    if eqDmg > 0 then
                      e.damagePopups = e.damagePopups or {}
                      local _si = math.min(1, #e.damagePopups)
                      table.insert(e.damagePopups, { amt = math.floor(eqDmg + 0.5), t = 0, dur = 0.7, stackIdx = _si })
                      if #e.damagePopups > 2 then table.remove(e.damagePopups, 1) end
                    end
                  else
                    e.hp = e.hp - eqDmg
                    if eqDmg > 0 then
                      e.damagePopups = e.damagePopups or {}
                      local _si = math.min(1, #e.damagePopups)
                      table.insert(e.damagePopups, { amt = math.floor(eqDmg + 0.5), t = 0, dur = 0.7, stackIdx = _si })
                      if #e.damagePopups > 2 then table.remove(e.damagePopups, 1) end
                    end
                    if e.hp <= 0 then beginDeath(e) end
                  end
                  e.stunT = (e.stunT or 0) + self.earthquakeT + stunDur
                  e.hitShake = { t = 0, dur = 0.4, amp = 6 }
                end
              end
            end
            -- Allies also float/cannot move during shake
            for _, a in ipairs(self.allies) do
              if a.alive and not a.dying then
                a.stunT = (a.stunT or 0) + self.earthquakeT
                a.hitShake = { t = 0, dur = 0.3, amp = 4 }
              end
            end
            if _G.Render2 and _G.Render2.addEarthquakeEffect then
              -- Use separated visual duration (2s) vs gameplay stun duration (1.2s)
              _G.Render2.addEarthquakeEffect(
                const.vfx.earthquake.visualDuration or 2.0,
                self.earthquakeT or 1.2
              )
            end
          end
        end
      end

      -- Apply damage amplification from Precise Mark if present
      local final = amount

      -- Focus Fire damage taken increase
      if target and target.focusFireMult then
        final = math.max(0, math.floor(final * target.focusFireMult + 0.5))
      end

      -- Imprint: Annihilation (궤멸) - On attack 35% chance splash
      if source and source.imprints and hasImprintId(source, 'annihilation') and source.alive and not source._inAnnihilationProcess then
        local dmgMult, chance, maxTargets, range = getAnnihilationParams(source)
        if love.math.random() < chance then
          local baseAtk = source.dmg or 0
          final = math.floor(baseAtk * dmgMult + 0.5)

          -- Visual for main target
          if Render2 and Render2.addAnnihilationEffect then
            Render2.addAnnihilationEffect(target.x, target.y)
          end

          local enemies = (source.side == 'ally') and self.enemies or self.allies
          if enemies then
            local count = 1 -- including main target
            for _, e in ipairs(enemies) do
              if e ~= target and e.alive and not e.dying then
                local dx = e.x - target.x
                local dy = e.y - target.y
                if dx * dx + dy * dy <= range * range then
                  if (self.timeStopT or 0) > 0 then
                    e._storedDamage = (e._storedDamage or 0) + final
                    e.hpbarShowT = 2.0
                    e.hitFlash = { t = 0, dur = 0.16 }
                  else
                    -- Use damageEnemy instead of direct HP subtraction to trigger kill effects (like Overlord)
                    source._inAnnihilationProcess = true
                    damageEnemy(e, final, source)
                    source._inAnnihilationProcess = nil
                  end
                  e.hitShake = { t = 0, dur = 0.2, amp = 3 }

                  -- Visual for splash target
                  if Render2 and Render2.addAnnihilationEffect then
                    Render2.addAnnihilationEffect(e.x, e.y)
                  end

                  count = count + 1
                  if count >= maxTargets then break end
                end
              end
            end
          end
        end
      end

      -- Imprint: Timeless (타임리스) - On attack 8% chance (Time Stop)
      if source and source.imprints and hasImprintId(source, 'timeless') and source.alive then
        local chance, duration, icd = getTimelessParams(source)
        source._timelessICD = source._timelessICD or 0
        local now = love.timer.getTime()
        if now >= source._timelessICD and not ((self.timeStopT or 0) > 0) then
          if love.math.random() < chance then
            -- Start internal cooldown AFTER time stop ends (requested)
            source._timelessICD = math.huge
            self.timeStopT = duration
            self.timeStopSource = source
            self._timelessEndCooldown = { source = source, icd = icd }
            -- User request: Stop everything and remove white filters from stopped units
            for _, a in ipairs(self.allies) do
              if not isTimeless(a) then a.hitFlash = nil end
            end
            for _, e in ipairs(self.enemies) do
              if not isTimeless(e) then e.hitFlash = nil end
            end
            -- Visual/Audio feedback for time stop could be added here
            if _G.Render2 and _G.Render2.addTimeStopEffect then
              _G.Render2.addTimeStopEffect(duration, source.x, source.y)
            end
          end
        end
      end

      -- Imprint: Meteor (메테오) - On attack 10% chance
      if source and source.imprints and hasImprintId(source, 'meteor') and source.alive then
        local dmgMult, chance, icd = getMeteorParams(source)
        source._meteorICD = (source._meteorICD or 0)
        local currT = love.timer.getTime()
        if currT >= source._meteorICD and love.math.random() < chance then
          source._meteorICD = currT + icd
          local baseAtk = source.dmg or 0
          local metDmg = math.floor(baseAtk * dmgMult + 0.5)

          if Render2 and Render2.addMeteorEffect then
            Render2.addMeteorEffect(target.x, target.y)
          end

          -- Queue area damage for 1.3s later (matching visual fallDur)
          self.meteors = self.meteors or {}
          table.insert(self.meteors, {
            x = target.x,
            y = target.y,
            t = 0,
            fallDur = 1.3,
            dmg = metDmg,
            side = source.side,
            source = source
          })
        end
      end

      if target and target.preciseMark and (target.preciseMark.active ~= false) then
        final = math.max(0, math.floor(final * 1.15 + 0.5))
      end
      -- Apply damage amplification from Curse of Rot if present
      if target and target.curseOfRot and (target.curseOfRot.dur or 0) > 0 then
        final = math.max(0, math.floor(final * (1.0 + (target.curseOfRot.amp or 0.20)) + 0.5))
      end
      if final and final > 0 then
        playHitMetalFleshSfx()
      end
      -- Time Stop: Accumulate damage instead of immediate health reduction
      if (self.timeStopT or 0) > 0 then
        target._storedDamage = (target._storedDamage or 0) + final
        -- Give visual hit feedback anyway (User requested hit effects during stop)
        target.hpbarShowT = 2.0
        target.hitFlash = { t = 0, dur = 0.16 }
        target.hitShake = { t = 0, dur = 0.18, amp = 4 }
        if final > 0 then
          target.damagePopups = target.damagePopups or {}
          local _si = math.min(1, #target.damagePopups)
          table.insert(target.damagePopups, { amt = math.floor(final + 0.5), t = 0, dur = 0.7, stackIdx = _si })
          if #target.damagePopups > 2 then table.remove(target.damagePopups, 1) end
        end
        return
      end
      target.hp = target.hp - final
      if final > 0 then
        target.damagePopups = target.damagePopups or {}
        local _si = math.min(1, #target.damagePopups)
        table.insert(target.damagePopups, { amt = math.floor(final + 0.5), t = 0, dur = 0.7, stackIdx = _si })
        if #target.damagePopups > 2 then table.remove(target.damagePopups, 1) end
      end

      -- Apply Knockback if provided
      if type(kb) == 'table' and target and target.alive and not target.dying then
        local dist = kb.dist or 30
        local kx, ky = 0, 0
        if source then
          kx = (target.x - source.x)
          ky = (target.y - source.y)
          local len = math.sqrt(kx * kx + ky * ky)
          if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = (source.side == 'ally' and 1 or -1), 0 end
        else
          kx = (target.side == 'ally' and -1 or 1) -- Default direction if no source
        end

        target._kb = target._kb or {}
        local force = dist * 20
        target._kb.vx = (target._kb.vx or 0) + kx * force
        target._kb.vy = (target._kb.vy or 0) + ky * (force * 0.5)
        target._kb.t = 0.0
        target._kb.dur = 0.4

        -- Visual: Knockback impact (Render2)
        if _G.Render2 and _G.Render2.addKnockbackEffect then
          local tx, ty = computePreciseMarkAnchor(target)
          _G.Render2.addKnockbackEffect(tx, ty)
        end
      end

      -- Imprint: Bash (충격타) - On damage hit
      if source and source.imprints and hasImprintId(source, 'bash') then
        local chance, stunDur, icd = getBashParams(source)
        local currT = love.timer.getTime()
        if not source._bashICDT or currT >= source._bashICDT then
          if love.math.random() < chance then
            if target and target.alive and not target.dying then
              target.stunT = (target.stunT or 0) + stunDur
              source._bashICDT = currT + icd
              if _G.Render2 and _G.Render2.addBashEffect then
                local tx, ty = computePreciseMarkAnchor(target)
                _G.Render2.addBashEffect(tx, ty)
              end
            end
          end
        end
      end

      -- Imprint: Blind (실명) - On damage hit
      if source and source.imprints and hasImprintId(source, 'blind') then
        local chance, blindDur, icd = getBlindParams(source)
        local currT = love.timer.getTime()
        if not source._blindICDT or currT >= source._blindICDT then
          if love.math.random() < chance then
            if target and target.alive and not target.dying then
              target.blindT = (target.blindT or 0) + blindDur
              source._blindICDT = currT + icd
              -- Visual: Blind overlay trigger (currently no persistent effect in Render2 per user request)
              if _G.Render2 and _G.Render2.addBlindEffect then
                local tx, ty = computePreciseMarkAnchor(target)
                _G.Render2.addBlindEffect(tx, ty)
              end
            end
          end
        end
      end

      -- Imprint: Fear (공포) - On damage hit
      if source and source.imprints and hasImprintId(source, 'fear') then
        local chance, duration = getFearParams(source)
        if love.math.random() < chance then
          if target and target.alive and not target.dying then
            target.fearT = duration
            -- Fear visual: reuse dizzy or similar if available, or just blueish tint
            if _G.Render2 and _G.Render2.addBlindEffect then
              local tx, ty = computePreciseMarkAnchor(target)
              _G.Render2.addBlindEffect(tx, ty) -- Placeholder VFX
            end
          end
        end
      end

      -- Imprint: Chill (냉기) - On hit
      if source and source.imprints and hasImprintId(source, 'chill') then
        local slowFrac, duration = getChillParams(source)
        if target and target.alive and not target.dying then
          target.chill = target.chill or { slowFrac = 0, dur = 0 }
          -- Use the strongest slow currently applied
          target.chill.slowFrac = math.max(target.chill.slowFrac, slowFrac)
          target.chill.dur = duration -- Refresh duration
        end
      end

      -- Imprint: Poison (독) - On damage hit
      if source and source.imprints and hasImprintId(source, 'poison') then
        local chance, duration, maxHPFrac, maxStacks, tickInterval = getPoisonParams(source)
        if love.math.random() < chance then
          target.poison = target.poison or { stacks = 0, dur = 0, timer = 0, tickDmgBase = 0 }
          target.poison.stacks = math.min(maxStacks, target.poison.stacks + 1)
          target.poison.dur = duration
          -- maxHPFrac is the 1.2% per tick logic
          target.poison.maxHPFrac = maxHPFrac
          if _G.Render2 and _G.Render2.addPoisonTickEffect then
            local tx, ty = computePreciseMarkAnchor(target)
            _G.Render2.addPoisonTickEffect(tx, ty)
          end
        end
      end

      -- Imprint: Execute (처형) - On damage hit (Direct attacks only)
      if source and source.imprints and hasImprintId(source, 'execute') and not source._inChainProcess then
        local threshold = getExecuteParams(source)
        if target and target.alive and not target.dying and not target.isBoss and target.hp > 0 then
          if (target.hp / (target.maxhp or 1)) <= threshold then
            target.hp = 0
            if _G.Render2 then
              local tx, ty = computePreciseMarkAnchor(target)
              if _G.Render2.addOverdriveEffect then
                _G.Render2.addOverdriveEffect(tx, ty)
              end
              if _G.Render2.addExecuteEffect then
                _G.Render2.addExecuteEffect(tx, ty)
              end
            end
          end
        end
      end

      -- Imprint: Chain (연쇄) - On damage hit (triggered only on primary hits)
      if source and source.imprints and hasImprintId(source, 'chain') and not source._inChainProcess then
        local chance, bounceFrac, maxBounces = getChainParams(source)
        if love.math.random() < chance then
          -- Queue the first bounce after a short delay
          table.insert(self._chainQueue, {
            source = source,
            currentSrc = target,
            bouncesLeft = maxBounces,
            bounceFrac = bounceFrac,
            hitTable = { [target] = true },
            timer = 0.08 -- First bounce delay
          })
        end
      end

      -- Imprint: Lifesteal (흡혈) - On damage hit
      if source and source.imprints and not source.isUndyingSoul then
        for _, imp in pairs(source.imprints) do
          if imp.id == 'lifesteal' and imp.stats and imp.stats.stealFrac then
            local heal = math.floor(final * imp.stats.stealFrac + 0.5)
            if heal > 0 and source.alive and not source.dying then
              source.hp = math.min(source.maxhp or source.hp or 0, source.hp + heal)
              -- Trigger red-ish lifesteal effect from Render2 instead of green healPlus
              if _G.Render2 and _G.Render2.addLifestealEffect then
                local tx, ty = computePreciseMarkAnchor(target)
                local sx, sy = computePreciseMarkAnchor(source)
                _G.Render2.addLifestealEffect(tx, ty, sx, sy)
              end
            end
            break
          end
        end
      end

      -- Handle Kill Effects (Overdrive, Overlord) for the Monarch and their subordinates
      -- Note: Added 'not target.dying' check to prevent duplicate triggers from multiple hits in one frame
      if target.hp <= 0 and not target.dying and source and source.side == 'ally' then
        -- We want to attribute the kill both to the killer AND its monarch (if any)
        -- so both can trigger their on-kill imprints.
        local potentialKillers = {}
        table.insert(potentialKillers, source)

        -- If source is a summon/minion, its master also counts as a killer
        if source.master and source.master.alive and not source.master.dying then
          table.insert(potentialKillers, source.master)
        end

        -- If NO ONE in the immediate chain has Overlord, but someone on the battlefield does,
        -- we attribute it to the "primary" Monarch for soul extraction.
        local mainMonarch = nil
        local mainMonarchImp = nil

        -- Find main monarch if they aren't already in the potential killers
        local function checkOverlord(unit)
          if unit and unit.imprints and not unit.isUndyingSoul then
            for _, imp in pairs(unit.imprints) do
              if imp.id == 'overlord' then return imp end
            end
          end
          return nil
        end

        for _, k in ipairs(potentialKillers) do
          local imp = checkOverlord(k)
          if imp and not k.isShadowMinion then
            mainMonarch = k
            mainMonarchImp = imp
            break
          end
        end

        if not mainMonarch then
          for _, a in ipairs(self.allies) do
            if a.alive and not a.dying and not a.isShadowMinion then
              local imp = checkOverlord(a)
              if imp then
                mainMonarch = a
                mainMonarchImp = imp
                break
              end
            end
          end
        end

        -- Now trigger effects for everyone who qualifies
        -- 1. Overdrive
        for _, k in ipairs(potentialKillers) do
          if k.imprints and not k.isUndyingSoul then
            for _, imp in pairs(k.imprints) do
              if imp.id == 'overdrive' then
                k._overdriveActive = true
                break
              end
            end
          end
        end
        -- If source killed but Monarch has Overdrive, Monarch also gets it
        if mainMonarch then
          if mainMonarch.imprints and not mainMonarch.isUndyingSoul then
            for _, imp in pairs(mainMonarch.imprints) do
              if imp.id == 'overdrive' then
                mainMonarch._overdriveActive = true
                break
              end
            end
          end
        end

        -- 2. Overlord (Extraction) - Primary Monarch takes priority
        if mainMonarch and mainMonarchImp then
          if self:spawnShadowMinion(target, mainMonarch, mainMonarchImp.stats) then
            if _G.Render2 and _G.Render2.addSoulExtractEffect then
              local tx, ty = self:computePreciseMarkAnchor(target)
              _G.Render2.addSoulExtractEffect(tx, ty)
            end
            target._shadowConsumedPending = { source = mainMonarch }
          end
        elseif source.isShadowMinion then
          -- Fallback: if shadow minion killed and we still haven't found a monarch,
          -- let the shadow minion extract (original behavior)
          local imp = checkOverlord(source)
          if imp then
            if self:spawnShadowMinion(target, source, imp.stats) then
              if _G.Render2 and _G.Render2.addSoulExtractEffect then
                local tx, ty = self:computePreciseMarkAnchor(target)
                _G.Render2.addSoulExtractEffect(tx, ty)
              end
              target._shadowConsumedPending = { source = source }
            end
          end
        end
      end

      -- Trigger HP bar visibility on hit
      target.hpbarShowT = 2.0
      -- White hit flash FX timer
      do
        local hfDur = (self.ui and self.ui.battle and self.ui.battle.hitFlashDur) or 0.16
        target.hitFlash = { t = 0, dur = hfDur }
      end
      -- Hit shake FX timer
      do
        local hs = (self.ui and self.ui.battle and self.ui.battle.hitShake) or { ampPx = 4, dur = 0.18 }
        target.hitShake = { t = 0, dur = hs.dur or 0.18, amp = hs.ampPx or 4 }
      end
      if target.hp <= 0 and not target.dying then
        -- Timeless requirement: don't die immediately during time stop
        if (self.timeStopT or 0) > 0 then
          -- Mark it so it can't attack/be targeted but don't play death animation yet
          -- target.hp <= 0 is enough for targeting check if we updated pickTargetForAlly
        else
          beginDeath(target)
        end
      end

      -- Imprint: Transfer (전이)
      if source and source.imprints and not source._inTransferProcess then
        local hasTransfer = false
        local spreadFrac = 0.40
        local spreadTargets = 1
        local spreadRange = 36
        for _, imp in pairs(source.imprints) do
          if imp.id == 'transfer' then
            hasTransfer = true
            if imp.stats then
              if imp.stats.spreadFrac then spreadFrac = imp.stats.spreadFrac end
              if imp.stats.spreadTargets then spreadTargets = imp.stats.spreadTargets end
              if imp.stats.spreadRange then spreadRange = imp.stats.spreadRange end
            end
            break
          end
        end

        if hasTransfer then
          local candidates = {}
          local spreadRangeSq = spreadRange * spreadRange
          for _, e in ipairs(self.enemies) do
            if e.alive and e ~= target and not e.dying then
              local dx = e.x - target.x
              local dy = e.y - target.y
              local d = dx * dx + dy * dy
              if d <= spreadRangeSq then
                table.insert(candidates, { e = e, d = d })
              end
            end
          end
          table.sort(candidates, function(a, b) return a.d < b.d end)

          local count = 0
          for i = 1, #candidates do
            if count >= spreadTargets then break end
            local bestE = candidates[i].e
            local spreadDmg = math.max(1, math.floor(final * spreadFrac + 0.5))
            -- Pass source so that kill effects (Overlord) trigger, guarded by flag
            source._inTransferProcess = true
            damageEnemy(bestE, spreadDmg, source)
            source._inTransferProcess = nil

            -- Visual: Lightning/Beam from target to bestE
            if self.vfx then
              local tx, ty = target.x, target.y
              if target.colX then
                tx = target.colX + target.colW / 2; ty = target.colY + target.colH / 2
              end
              local ex, ey = bestE.x, bestE.y
              if bestE.colX then
                ex = bestE.colX + bestE.colW / 2; ey = bestE.colY + bestE.colH / 2
              end
              table.insert(self.vfx, {
                kind = 'chain_lightning',
                x1 = tx,
                y1 = ty,
                x2 = ex,
                y2 = ey,
                t = 0,
                dur = 0.2,
                color = { 0.5, 0.8, 1.0, 1.0 } -- Light blue
              })
            end
            count = count + 1
          end
        end
      end
    end

    -- Capture raw dt for animation/visuals (to keep them smooth even if game speed is low)
    local rawDt = dt

    -- Apply global battle speed modifier (Base 0.95 + Upgrade + manual battle speed)
    local speedMul = Upgrade.getBattleSpeedMultiplier()
    local sandboxMul = tonumber(self.sandboxBattleSpeedMultiplier or 1.0) or 1.0
    -- Additive upgrade bonus: (0.95 + (1.05-1.0)) = 1.00
    local baseSpeed = 0.95
    local upgradeBonus = speedMul - 1.0

    -- Logic DT (slowed down for gameplay)
    dt = rawDt * (baseSpeed + upgradeBonus) * sandboxMul

    -- Animation DT (keep closer to 1.0x speed for smoothness, but still respect pause/sandbox)
    -- We use baseSpeed=1.0 for animations so they don't look laggy/choppy
    local animDt = rawDt * (1.0 + upgradeBonus) * sandboxMul

    if area then self.area = area end
    -- Sun/Moon intro/outro transition for judgement waves
    do
      local tr = self.judgeTransition
      if tr and tr.active then
        tr.t = (tr.t or 0) + animDt
        local u = math.max(0, math.min(1, (tr.t or 0) / math.max(0.0001, tr.dur or 1)))

        if tr.mode == 'out' then
          -- Reverse: 1 -> 0
          tr.progress = 1 - u
        else
          -- Intro: 0 -> 1
          tr.progress = u
        end

        if u >= 1 then
          tr.active = false
          if tr.mode ~= 'out' and self._pendingJudgementInit then
            self._pendingJudgementInit = nil
            -- Initialize judgement tint after transition completes
            -- Start at full strength (phase='intro') because the moon rise transition handled the fade-in
            self.judgement = {
              active = true,
              phase = 'intro',
              t = 0,
              durIn = 0,
              holdDur = 0.0,
              durOut = 1.2,
              strength = 1,
              introHold = (self.ui and self.ui.battle and self.ui.battle.judgementEnemySpawnDelay) or 3.0,
              introHoldT = 0.0
            }
            -- Reset enemy spawn delay to judgement delay now that tint will begin
            local judgeDelay = (self.ui and self.ui.battle and self.ui.battle.judgementEnemySpawnDelay) or 3.0
            self._enemySpawnDelayT = 0
            self._enemySpawnDelayDur = judgeDelay
          end
        end
      end
    end
    -- Advance judgement tint fade regardless of mode (battle or spin)
    do
      local j = self.judgement
      if j and j.active then
        j.t = (j.t or 0) + dt
        if j.phase == 'in' then
          local u = math.max(0, math.min(1, j.t / math.max(0.0001, j.durIn or 1)))
          j.strength = u * u * (3 - 2 * u)
          if u >= 1 then
            -- Fade-in finished: start intro hold (combat lock delay) if configured
            if (j.introHold or 0) > 0 and self._judgementIntroLockActive then
              j.phase = 'intro' -- special phase (not rendered differently; strength stays at 1)
              j.t = 0
              j.strength = 1.0
              j.introHoldT = 0.0
            else
              j.phase = 'hold'
              j.t = 0
              j.strength = 1.0
              self._judgementIntroLockActive = false
            end
          end
        elseif j.phase == 'intro' then
          -- Intro hold: keep full strength, count delay, then transition to hold (combat begins)
          j.strength = 1.0
          j.introHoldT = (j.introHoldT or 0) + dt
          if (j.introHoldT or 0) >= (j.introHold or 0) then
            j.phase = 'hold'
            j.t = 0
            j.strength = 1.0
            self._judgementIntroLockActive = false
          end
        elseif j.phase == 'hold' then
          j.strength = 1.0
          if (j.holdDur or 0) > 0 then
            local u = math.max(0, math.min(1, j.t / math.max(0.0001, j.holdDur)))
            if u >= 1 then
              j.phase = 'out'
              j.t = 0
            end
          end
        elseif j.phase == 'out' then
          local u = math.max(0, math.min(1, j.t / math.max(0.0001, j.durOut or 1)))
          local inv = 1 - u
          j.strength = inv * inv
          if u >= 1 then
            j.phase = 'off'
            j.active = false
            j.strength = 0
          end
        end
      end
    end
    -- Update transient battle effects (prime strength visuals)
    if self.effects then
      for i = #self.effects, 1, -1 do
        local e = self.effects[i]
        e.t = (e.t or 0) + dt
        if e.dur and e.dur > 0 and e.t >= e.dur then
          table.remove(self.effects, i)
        end
      end
    end

    -- Update background visual effects
    if self.bgEffects then
      for i = #self.bgEffects, 1, -1 do
        local e = self.bgEffects[i]
        e.t = (e.t or 0) + dt

        -- Rainbow disappearing sound
        if e.type == 'rainbow' and not e.playedHideSfx then
          -- threshold: (total duration) - (how long disappearing lasts)
          -- Adding a small delay (0.2s) to make it sound "slightly later" as requested
          local threshold = (e.dur or 5.0) - (e.hideDur or 2.5) + 0.2
          if e.t >= threshold then
            e.playedHideSfx = true
            local rbSfx = self.assets and self.assets.audio and self.assets.audio.rainbow
            if rbSfx then
              if rbSfx.isPlaying and rbSfx:isPlaying() then rbSfx:stop() end
              rbSfx:play()
            end
          end
        end

        if e.dur and e.dur > 0 and e.t >= e.dur then
          table.remove(self.bgEffects, i)
        end
      end
    end

    -- Update item buffs (expiration)
    if self.itemBuffs and self.itemBuffs.global then
      local now = love.timer.getTime()
      local g = self.itemBuffs.global

      -- Brick Shield expiration
      if g.brickShield and g.brickShield.active then
        if now > (g.brickShield.t0 or 0) + (g.brickShield.dur or 0) then
          g.brickShield.active = false
          if self.itemBuffs.perAlly then
            for _, ally in ipairs(self.allies) do
              local id = ally._id or ally
              local entry = self.itemBuffs.perAlly[id]
              if entry and entry.hpBonus then
                ally.maxhp = math.max(1, (ally.maxhp or 0) - entry.hpBonus)
                if ally.hp > ally.maxhp then ally.hp = ally.maxhp end
                entry.hpBonus = nil
              end
            end
          end
        end
      end
      -- Forest Fragment upkeep & expiration
      if g.forestFragment and g.forestFragment.active then
        if now > (g.forestFragment.t0 or 0) + (g.forestFragment.dur or 0) then
          g.forestFragment.active = false
          for _, ally in ipairs(self.allies) do
            ally._forestDmgMul = nil
          end
        else
          -- Apply buff to newly spawned ranged allies (role=='archer'/'mage' or distance>=100)
          for _, ally in ipairs(self.allies) do
            if not ally._forestDmgMul then
              local dist = ally.distance or 0
              local role = ally.role
              local isRanged = (role == 'archer') or (role == 'mage') or (dist >= 100)
              if isRanged then
                ally._forestDmgMul = g.forestFragment.atkMul or 1.15
              end
            end
          end
        end
      end
      -- Guardian Rally expiration
      if g.guardianRally and g.guardianRally.active then
        if now > (g.guardianRally.t0 or 0) + (g.guardianRally.dur or 0) then
          g.guardianRally.active = false
        end
      end
    end

    -- In spin mode, tick idle animations for roster units so they feel alive
    if self.mode ~= 'battle' then
      local ar = self.area
      if not ar and area then ar = area end
      if not ar then return end

      -- Keep spawn meta length aligned with symbols to avoid index drift
      if #self.rosterSpawnMeta < #self.rosterSymbols then
        for i = #self.rosterSpawnMeta + 1, #self.rosterSymbols do
          self.rosterSpawnMeta[i] = {}
        end
      elseif #self.rosterSpawnMeta > #self.rosterSymbols then
        for i = #self.rosterSpawnMeta, #self.rosterSymbols + 1, -1 do
          table.remove(self.rosterSpawnMeta, i)
        end
      end

      -- Compute ground band similar to renderer to place units nicely
      local gx, gy, gw, gh = computeContentRect(self.ui, ar)
      local groundTopY, groundBotY = computeGroundBand(gx, gy, gw, gh)

      -- Determine ally draw size for band-safe clamping (match renderer)
      local basePx = 32
      local allySize
      if self.ui.battle and self.ui.battle.allySize32 and self.ui.battle.allySize32 > 0 then
        allySize = math.max(basePx, math.floor(self.ui.battle.allySize32 / basePx) * basePx)
      else
        local targetA = math.floor(math.min(gw, gh) * 0.12 * (self.ui.battle and self.ui.battle.unitScale or 1))
        local aMul = math.max(1, math.ceil(targetA / basePx))
        allySize = basePx * aMul
      end
      local aHalf = math.floor(allySize / 2)

      -- Ensure rosterUnits length grows with rosterSymbols but never re-randomize existing
      local minAX, maxAX = computeAllyXRange(gx, gw, aHalf)
      local minAY = groundTopY + aHalf
      local maxAY = groundBotY - aHalf
      if #self.rosterUnits < #self.rosterSymbols then
        for i = #self.rosterUnits + 1, #self.rosterSymbols do
          local sym = self.rosterSymbols[i]
          local rx = love.math.random(minAX, maxAX)
          local ry = love.math.random(minAY, maxAY)
          -- Adjust spawn so it differs by >=5px in X or Y from existing units (avoid immediate cover)
          do
            local function isTooClose(x, y, other)
              return math.abs((other.x or 0) - x) < 5 and math.abs((other.y or 0) - y) < 5
            end
            local tries = 0
            while tries < 24 do
              local conflict = false
              for _, other in ipairs(self.rosterUnits) do
                if other and isTooClose(rx, ry, other) then
                  conflict = true; break
                end
              end
              if not conflict then break end
              -- Deterministic small offset pattern cycling four directions
              local pattern = {
                { 5, 0 }, { -5, 0 }, { 0, 5 }, { 0, -5 },
                { 6, 3 }, { -6, -3 }, { 3, 6 }, { -3, -6 }
              }
              local p = pattern[(tries % #pattern) + 1]
              local nx = rx + p[1]
              local ny = ry + p[2]
              -- Clamp inside band
              if nx < minAX then nx = minAX elseif nx > maxAX then nx = maxAX end
              if ny < minAY then ny = minAY elseif ny > maxAY then ny = maxAY end
              rx, ry = nx, ny
              tries = tries + 1
            end
          end
          local p = allyPresets[sym] or allyPresets.W
          local aspd = (p.atkPeriod and p.atkPeriod > 0) and (1 / p.atkPeriod) or 1.0
          local meta = self.rosterSpawnMeta and self.rosterSpawnMeta[i]
          local startRank = (meta and meta.rankOverride) or 1
          -- Spawn VFX init (0.8s total) for roster units
          local rnd = (love and love.math and love.math.random) or math.random
          local d1, d2, d3 = 0.20, 0.35, 0.25
          local n1 = 2 + (rnd(0, 1) or 0)
          local p1dots = {}
          local rad = math.max(2, math.floor(allySize * 0.22 + 0.5))
          for j = 1, n1 do
            local ang = (rnd() or 0.0) * (2 * math.pi)
            local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
            p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
          end
          local tint = { 0.9, 0.9, 0.9 }
          local g = meta and meta.grade or 'normal'
          if g == 'prism' then
            tint = { 1.0, 1.0, 1.0 }
          elseif g == 'legendary' then
            tint = { 0.99, 0.80, 0.22 }
          elseif g == 'rare' then
            tint = { 0.25, 0.65, 1.0 }
          elseif g == 'advanced' then
            tint = { 0.35, 1.0, 0.55 }
          else
            -- Normal grade: use class color for variety
            if sym == 'W' then
              tint = { 0.95, 0.65, 0.65 }
            elseif sym == 'A' then
              tint = { 0.65, 0.90, 0.75 }
            elseif sym == 'S' then
              tint = { 0.65, 0.75, 0.95 }
            elseif sym == 'H' then
              tint = { 0.85, 0.70, 0.95 } -- Horseman: Purple
            elseif sym == 'M' then
              tint = { 0.95, 0.90, 0.60 } -- Mage: Yellow
            elseif sym == 'D' then
              tint = { 0.95, 0.85, 0.70 } -- PrinceMan: Gold/Tan
            else
              tint = { 0.9, 0.9, 0.9 }
            end
          end
          local isShadow = (type(sym) == 'string' and sym:find('ENEMY_') == 1)
          local ru = {
            sym = sym,
            x = rx,
            y = ry,
            anim = { name = 'idle', t = 0, frame = 1 },
            stats = { hp = p.hp or 0, atk = p.dmg or 0, aspd = aspd, distance = p.distance or 50 },
            absorbLV = 1,
            _absorbLvApplied = 1,
            rank = startRank,
            index = i,
            grade = g,
            gradeChance = meta and meta.gradeChance or nil,
            spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = tint },
            -- One-shot sheet animation (render2); not used on promote/evolve (same ru table).
            firstSpawnSheetFx = { t = 0, frameDur = 0.70 / 8, frames = 8 },
            imprints = {},
            isShadowMinion = isShadow,
          }
          if meta and meta.subclass then ru.subclass = meta.subclass end
          if meta and meta.subclassName then ru.subclassName = meta.subclassName end
          if meta and meta.subclassKey then ru.subclassKey = meta.subclassKey end
          applyDefaultRankOneSubclass(ru)
          remapLegacyElfCavalrySubclass(ru)
          if meta and meta.randomOptions then
            ru.randomOptions = meta.randomOptions
          elseif meta and meta.randomOption then
            ru.randomOptions = { meta.randomOption }
          elseif RandomOption and RandomOption.rollForSpawn then
            ru.randomOptions = (RandomOption.rollList and RandomOption.rollList(1, nil, g)) or
                { RandomOption.rollForSpawn(g) }
          end
          ru.randomOption = ru.randomOptions and ru.randomOptions[1] or nil
          if meta and ru.randomOptions then
            meta.randomOptions = ru.randomOptions
            meta.randomOption = ru.randomOptions[1]
          end

          -- Initialize imprint slot cap (defaults to 1 if unknown)
          do
            local icfg = const and const.imprint and const.imprint.slots
            local gg = ru.grade or 'normal'
            if meta and meta.specialJackpot5th == true then gg = UNIT_GRADE_KEYS.prism end
            if icfg then
              ru.maxImprintSlots = icfg[gg] or 1
            else
              ru.maxImprintSlots = 1
            end
          end

          -- Apply grade starting multipliers once at spawn.
          if ru and ru.grade then
            applyGradeStartToRosterStats(ru, ru.grade)
          end
          -- Apply Absorb LV scaling (initially 0, but keeps applied-state consistent)
          applyAbsorbLvToRosterStats(ru)
          -- 서브클래스 절대 스탯 오버라이드 (1성 고유 유닛 포함)
          if (ru.subclass or ru.subclassName) then
            local sb = PromotionStats.getSubclassBaseStats({ id = ru.subclass, name = ru.subclassName })
            if sb then
              local lvEff   = math.max(0, math.floor(tonumber(ru.absorbLV or 1) or 1) - 1)
              local evo2    = (const and const.evolution) or {}
              local absM    = (evo2.getAbsorbLvMultipliers and evo2.getAbsorbLvMultipliers(lvEff)) or
                  { hp = 1.0, atk = 1.0, aspd = 1.0 }
              ru.stats.hp   = math.max(1, math.floor((sb.hp or ru.stats.hp) * (absM.hp or 1.0) + 0.5))
              ru.stats.atk  = math.max(0, (sb.atk or ru.stats.atk) * (absM.atk or 1.0))
              ru.stats.aspd = math.max(0.05, (sb.aspd or ru.stats.aspd) * (absM.aspd or 1.0))
              if sb.distance then ru.stats.distance = sb.distance end
            end
          end
          -- Apply Prosperfang stat buff (multiplicative) if present in spawn meta
          if meta and meta.statBuffMul and ru and ru.stats then
            local k = tonumber(meta.statBuffMul) or 1
            if k > 1 then
              ru.stats.hp = math.max(1, math.floor((ru.stats.hp or 1) * k + 0.5))
              ru.stats.atk = math.max(0, math.floor((ru.stats.atk or 0) * k + 0.5))
              ru.stats.aspd = math.max(0.05, (ru.stats.aspd or 0.05) * k)
            end
          end
          -- Apply random option effects (e.g., Battle Instinct ATK%)
          local jungsuBalance = (self.ui and self.ui.jungsuBalance) or 0
          applyRandomOptionsToRosterStats(ru, jungsuBalance)
          -- Prism (jackpot-5th): grade multipliers already applied via grade='prism'.
          -- Keep only flags/bonuses here.
          if meta and meta.specialJackpot5th == true and ru and ru.stats then
            ru.absorbEfficiencyBonus = 0.30
            ru.jackpot5th = true
            ru.grade = UNIT_GRADE_KEYS.prism
          end
          table.insert(self.rosterUnits, ru)
        end
      elseif #self.rosterUnits > #self.rosterSymbols then
        -- Truncate extras (not expected in current flow but safe)
        for i = #self.rosterUnits, #self.rosterSymbols + 1, -1 do
          table.remove(self.rosterUnits, i)
          if self.rosterSpawnMeta and #self.rosterSpawnMeta >= i then table.remove(self.rosterSpawnMeta, i) end
        end
      end

      -- If any roster entries requested class selection, open modal now (one at a time)
      if (not self.classSelect) and self.rosterUnits then
        local n = #self.rosterUnits
        for i = 1, n do
          local ru = self.rosterUnits[i]
          local meta = self.rosterSpawnMeta and self.rosterSpawnMeta[i] or nil
          local needs = (meta and meta.needsClassSelect) or (ru and ru.needsClassSelect)
          if needs then
            local targetRank = (meta and meta.classSelectTargetRank) or (ru and ru.classSelectTargetRank) or 3
            local r = ru and (ru.pendingRank or ru.rank or 1) or 1
            local okRank = (targetRank == 2 and r >= 2) or (targetRank == 3 and r >= 3) or (targetRank == 4 and r >= 4) or
                (targetRank == 5 and r >= 5)
            if ru and okRank then
              local options = Promotion and Promotion.getPromotionOptions and
                  Promotion.getPromotionOptions(ru, targetRank)
              if options and #options >= 1 then
                if ru and ru.stats and not ru.classSelectBaseStats then
                  ru.classSelectBaseStats = { hp = ru.stats.hp, atk = ru.stats.atk, aspd = ru.stats.aspd }
                end

                -- Assign a unique random option to each card that the unit doesn't have yet.
                do
                  if ru and options and RandomOption and RandomOption.rollForSpawnExcluding then
                    local exclude = {}
                    if type(ru.randomOptions) == 'table' then
                      for _, ro in ipairs(ru.randomOptions) do
                        if ro and ro.id then exclude[tostring(ro.id)] = true end
                      end
                    end
                    if ru.randomOption and ru.randomOption.id then
                      exclude[tostring(ru.randomOption.id)] = true
                    end
                    for _, choice in ipairs(options) do
                      if not (choice and choice.locked) then
                        local ro = RandomOption.rollForSpawnExcluding(exclude, nil, ru.grade, targetRank)
                        if ro then
                          choice.randomOption = ro
                          exclude[tostring(ro.id)] = true
                        end
                      end
                    end
                  end
                end

                local baseStats = ru and ru.classSelectBaseStats or nil
                self.classSelect = {
                  ru = ru,
                  options = options,
                  t = 0,
                  targetRank = targetRank,
                  prevRank = targetRank -
                      1,
                  baseStats = baseStats
                }
                if meta then meta.needsClassSelect = false end
                if ru then ru.needsClassSelect = false end
                break
              else
                if meta then meta.needsClassSelect = false end
                if ru then ru.needsClassSelect = false end
              end
            else
              if meta then meta.needsClassSelect = false end
              if ru then ru.needsClassSelect = false end
            end
          end
        end
      end

      -- Tick class selection modal timer if open (for appear animation) and update hover lift progress with hysteresis
      if self.classSelect then
        self.classSelect.t = (self.classSelect.t or 0) + dt
        if self.classSelect.press then
          local p = self.classSelect.press
          p.t = (p.t or 0) + dt
          local dur = p.dur or 0.12
          if p.t >= dur then
            self.classSelect.press = nil
          end
        end
        if self.classSelect.lockedShake then
          local s = self.classSelect.lockedShake
          s.t = (s.t or 0) + dt
          if (s.t or 0) >= (s.dur or 0.28) then
            self.classSelect.lockedShake = nil
          end
        end
        if self.classSelect.resolving then
          local res = self.classSelect.resolving
          res.t = (res.t or 0) + dt
          self.classSelect.hoveredIndex = 0
          if self.classSelect.hoverProg then
            for i = 1, #self.classSelect.hoverProg do
              local p = self.classSelect.hoverProg[i] or 0
              local speed = (self.classSelect.hoverReleaseSpeed or 8)
              local step = math.min(1, dt * speed)
              self.classSelect.hoverProg[i] = p + (0 - p) * step
            end
          end
          local outTotal = res.outTotal or res.outDur or res.dur or 0.25
          local moveDur = res.moveDur or 0.35
          if res.t >= outTotal + moveDur and not res.impactSfxPlayed then
            res.impactSfxPlayed = true
            local sfx = self.assets and self.assets.audio and self.assets.audio.upgrade
            if sfx then
              local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
              local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.upgrade) or 1.0
              if sfx.setVolume then sfx:setVolume(baseVol * baseGain * 0.8) end
              if sfx.setPitch then sfx:setPitch(1.0) end
              if sfx.play then sfx:play() end
            end
          end

          if res.t >= outTotal and not res.holySfxStarted then
            local s = self.assets and self.assets.audio and self.assets.audio.holyRay
            if s then
              local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
              local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.holyRay) or 1.0
              res.holySfxStarted = true
              res.holySfx = s
              res.holySfxT = 0
              res.holySfxDur = 0.45
              res.holySfxBase = baseVol * baseGain * 0.36
              res.holySfxLife = 0
              res.holySfxMax = 1.6
              if s.setLooping then s:setLooping(true) end
              if s.setPitch then s:setPitch(0.92) end
              if s.setVolume then s:setVolume(0) end
              if s.isPlaying and s:isPlaying() then s:stop() end
              if s.play then s:play() end
            end
          end
          if res.holySfx then
            res.holySfxT = (res.holySfxT or 0) + dt
            res.holySfxLife = (res.holySfxLife or 0) + dt
            local u = math.max(0, math.min(1, (res.holySfxT or 0) / math.max(0.0001, res.holySfxDur or 0.45)))
            local eased = u * u * (3 - 2 * u)
            if res.holySfx.setVolume then res.holySfx:setVolume((res.holySfxBase or 1.0) * eased) end
            if (res.holySfxLife or 0) >= (res.holySfxMax or 2.6) and not self._holyRayFade then
              self._holyRayFade = { src = res.holySfx, t = 0, dur = 0.6, base = res.holySfxBase or 1.0 }
              res.holySfx = nil
            end
          end
          local function computeClassSelectStats(ru, choice, baseStats)
            if not (choice and ru and ru.stats) then return nil end
            local usedGenericRank = false
            local bs = baseStats or ru.classSelectBaseStats or ru.stats
            local hp0 = bs and bs.hp or 0
            local atk0 = bs and bs.atk or 0
            local aspd0 = math.max(0.05, (bs and bs.aspd) or 0)
            local cname = tostring(choice.name or choice.id or '')

            -- Use shared valid promotion logic
            local fHP, fATK, fASPD, pwrMult, pUG = PromotionStats.getPromotionMultipliers({
              id = choice.id,
              name = cname,
              asset = choice.asset,
              sym = ru.sym,
              rank = targetRank, -- Use targetRank if available, or infer
              choiceIndex = choice.index
            })

            usedGenericRank = pUG

            local hpBase = math.max(1, math.floor(hp0 * fHP + 0.5))
            local atkBase = math.max(0, math.floor(atk0 * fATK + 0.5))
            local aspdBase = math.max(0.05, aspd0 * fASPD)
            local baseP = (Power.powerSimple and Power.powerSimple(hp0, atk0, aspd0)) or 0
            local evo = (const and const.evolution) or {}
            local cbonus = (evo.classBonus and evo.classBonus[ru.sym or 'W']) or 0
            local afterBonus = math.floor(baseP * (1 + cbonus))
            local finalP = afterBonus
            local deltaP = math.max(0, finalP - baseP)
            if deltaP > 0 then
              local scaled = deltaP * (pwrMult or 1.0)
              local share = scaled / 3
              local dHP = (Power.solveDeltaHP and Power.solveDeltaHP(hp0, atk0, aspd0, share)) or 0
              local dATK = (Power.solveDeltaATK and Power.solveDeltaATK(hp0, atk0, aspd0, share)) or 0
              local dASPD = (Power.solveDeltaASPD and Power.solveDeltaASPD(hp0, atk0, aspd0, share)) or 0
              do
                local ag = (evo and evo.aspdGrowth) or {}
                dASPD = dASPD * (ag.internalScale or 1.0)
              end
              hpBase = math.max(1, math.floor(hpBase + math.max(0, math.floor(dHP + 0.5)) + 0.5))
              atkBase = math.max(0, math.floor(atkBase + math.max(0, math.floor(dATK + 0.5)) + 0.5))
              aspdBase = math.max(0.05, aspdBase + math.max(0, dASPD))
            end
            -- 서브클래스 절대 스탯 오버라이드 (미리보기, 흡수 레벨 배수 포함)
            do
              local sb = PromotionStats.getSubclassBaseStats({ id = choice.id, name = cname })
              if sb then
                local lvEff = math.max(0, math.floor(tonumber(ru.absorbLV or 1) or 1) - 1)
                local evo2  = (const and const.evolution) or {}
                local absM  = (evo2.getAbsorbLvMultipliers and evo2.getAbsorbLvMultipliers(lvEff)) or
                    { hp = 1.0, atk = 1.0, aspd = 1.0 }
                hpBase      = math.max(1, math.floor((sb.hp or hpBase) * (absM.hp or 1.0) + 0.5))
                atkBase     = math.max(0, (sb.atk or atkBase) * (absM.atk or 1.0))
                aspdBase    = math.max(0.05, (sb.aspd or aspdBase) * (absM.aspd or 1.0))
              end
            end
            local curPWR = (Power.power and Power.power(hp0, atk0, aspd0)) or 0
            if type(curPWR) == 'table' then curPWR = curPWR[1] or 0 end
            local nxtPWR = (Power.power and Power.power(hpBase, atkBase, aspdBase)) or 0
            if type(nxtPWR) == 'table' then nxtPWR = nxtPWR[1] or 0 end
            local aspdScale = 1
            do
              local uic = (const and const.ui and const.ui.aspd) or nil
              aspdScale = (uic and uic.displayScale) or 1
              if aspdScale <= 0 then aspdScale = 1 end
            end
            local curASPDd = math.floor((aspd0 * aspdScale) + 0.5)
            local nxtASPDd = math.floor((aspdBase * aspdScale) + 0.5)

            local distBase = bs and bs.distance or 50
            if choice.id == '엘프 현자' or cname == '엘프 현자' then
              distBase = 140
            elseif choice.id == '원시법사' or cname == '원시법사' then
              distBase = 50
            elseif choice.id == '대주술사' or cname == '대주술사' then
              distBase = 150
            elseif choice.id == '해골 마도사' or cname == '해골 마도사' then
              distBase = 130
            end

            -- Apply random options (existing + card's new option) to the preview stats
            local tempOpts = {}
            if ru.randomOptions then
              for _, o in ipairs(ru.randomOptions) do table.insert(tempOpts, o) end
            elseif ru.randomOption then
              table.insert(tempOpts, ru.randomOption)
            end
            if choice.randomOption then table.insert(tempOpts, choice.randomOption) end

            -- Apply HP/ATK/ASPD random option multipliers so preview PWR matches battlefield tooltip PWR.
            -- Mirror the div-prev/mul-new pattern used by applyRandomOptionsToRosterStats + applyRandomOptionsToAllyEntity:
            -- final = hpBase / prevMul * newBattleMul
            do
              local enemyCount = 0
              if self.enemies then
                for _, e in ipairs(self.enemies) do
                  if e.alive and not e.dying then enemyCount = enemyCount + 1 end
                end
              end
              local jungsuBalance = 0
              if self.cores and self.cores.count then jungsuBalance = self.cores.count end
              local deadAllyCount   = (self._allyDeathsWave or 0)
              local isJudgementWave = self.isJudgementWave
              local isBossWave      = self.isBossWave

              local prevAtkMul      = tonumber(ru._randomOptionAtkMul) or 1.0
              local prevHpMul       = tonumber(ru._randomOptionHpMul) or 1.0
              local prevAspdMul     = tonumber(ru._randomOptionAspdMul) or 1.0
              if prevAtkMul <= 0 then prevAtkMul = 1.0 end
              if prevHpMul <= 0 then prevHpMul = 1.0 end
              if prevAspdMul <= 0 then prevAspdMul = 1.0 end

              local hpMul   = computeRandomOptionHpMul(tempOpts)
              local atkMul  = computeRandomOptionAtkMul(tempOpts, false, true, enemyCount,
                hpBase, hpBase, deadAllyCount, isJudgementWave, isBossWave)
              local aspdMul = computeRandomOptionAspdMul(tempOpts, jungsuBalance)

              hpBase        = math.max(1, math.floor(((hpBase / prevHpMul) * hpMul) + 0.5))
              atkBase       = math.max(0, (atkBase / prevAtkMul) * atkMul)
              aspdBase      = math.max(0.05, (aspdBase / prevAspdMul) * aspdMul)

              -- Recompute PWR and ASPD display after multipliers so UI matches in-battle tooltip
              nxtPWR        = (Power.power and Power.power(hpBase, atkBase, aspdBase)) or 0
              if type(nxtPWR) == 'table' then nxtPWR = nxtPWR[1] or 0 end
              nxtASPDd = math.floor((aspdBase * aspdScale) + 0.5)
            end

            local rm = computeRandomOptionRangeMul(tempOpts, ru.sym)
            distBase = math.floor(distBase * rm + 0.5)

            return {
              hp0 = hp0,
              atk0 = atk0,
              hp = hpBase,
              atk = atkBase,
              curASPDd = curASPDd,
              nxtASPDd = nxtASPDd,
              curPWR = curPWR,
              nxtPWR = nxtPWR,
              dist = distBase
            }
          end

          local applyT = outTotal + (res.statDur or 1.0)
          -- Play stat-up SFX starting when stats are actually applied
          local sfxEarly = 0.05
          if res.t >= (applyT - sfxEarly) and res.t <= (applyT + (res.statDur or 1.0)) then
            res.statSfxStats = res.statSfxStats or
                computeClassSelectStats(self.classSelect.ru, res.choice, self.classSelect.baseStats)
            local stats = res.statSfxStats
            if stats then
              if res.statSfxDelayT == nil then res.statSfxDelayT = 0.0 end
              res.statSfxDelayT = (res.statSfxDelayT or 0) - dt
              res.statSfxCooldown = (res.statSfxCooldown or 0) - dt
              local p = math.max(0, math.min(1, (res.t - (applyT - sfxEarly)) / math.max(0.001, res.statDur or 1.0)))
              local sfx = self.assets and self.assets.audio and self.assets.audio.statUp
              if p > 0 and (res.statSfxDelayT or 0) <= 0 and sfx then
                local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
                local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.statUp) or 1.0
                local pFast = math.min(1, p * 1.6)
                local pitch = 1.05 + 0.45 * pFast
                if (res.statSfxCooldown or 0) <= 0 then
                  local playSrc = sfx
                  if sfx.clone then
                    playSrc = sfx:clone()
                  end
                  if playSrc and playSrc.setLooping then playSrc:setLooping(false) end
                  if playSrc and playSrc.setVolume then playSrc:setVolume(baseVol * baseGain * 0.7) end
                  if playSrc and playSrc.setPitch then playSrc:setPitch(pitch) end
                  if playSrc and playSrc.play then playSrc:play() end
                  res.statSfxCooldown = 0.08
                end
              end
            end
          else
            res.statSfxLast = nil
            res.statSfxStats = nil
            res.statSfxCooldown = nil
            res.statSfxDelayT = nil
          end
          if not res.applied and res.t >= applyT then
            res.applied = true
            res.readyCloseT = 0
          end
          if res.applied then
            res.readyCloseT = (res.readyCloseT or 0) + dt
            local autoCloseDur = (res.autoCloseDur or 3.0)
            if res.readyCloseT >= autoCloseDur then
              if self.classSelect and self.classSelect.ru then
                self.classSelect.ru.classSelectBaseStats = nil
              end
              if not res.finalized then
                applyClassSelection(self, self.classSelect.pendingChoice)
                res.finalized = true
              end
              if res.holySfx and not self._holyRayFade then
                self._holyRayFade = { src = res.holySfx, t = 0, dur = 0.45, base = res.holySfxBase or 1.0 }
              end
              self.classSelect = nil
              return
            end
          end
        else
          -- Smooth hover progress per card (0..1)
          do
            local ui = self.ui
            local ar = self.area or area
            local mx = (ui and ui.tooltip and ui.tooltip.mouseX) or 0
            local my = (ui and ui.tooltip and ui.tooltip.mouseY) or 0
            -- Layout matching renderer
            local gx, gy, gw, gh = computeContentRect(ui, ar)
            local rw, rh = gw, gh
            local pad = math.floor(12 * ui.scale)
            local cardW = math.floor(math.min(180, rw * 0.28))
            local cardH = math.floor(math.min(320, rh * 0.80))
            local gapMul = (ui and ui.classCard and ui.classCard.gapMul) or 0.20
            local gap = math.floor(cardW * gapMul)
            local opts = self.classSelect.options or {}
            local nCards = math.max(1, math.min(3, #opts))
            local totalW = cardW * nCards + gap * math.max(0, nCards - 1)
            local startX = gx + math.floor((rw - totalW) / 2)
            local yBase = gy + math.floor((rh - cardH) / 2)
            local appear = (ui and ui.classCard and ui.classCard.appear) or { offsetPx = 24, dur = 0.25, delay = 0.08 }
            local t = self.classSelect.t or 0
            local function clamp(u, a, b) if u < a then return a elseif u > b then return b else return u end end
            local function easeOutCubic(u)
              u = clamp(u, 0, 1); return 1 - (1 - u) * (1 - u) * (1 - u)
            end
            self.classSelect.hoverProg = self.classSelect.hoverProg or {}
            for i = 1, nCards do
              if self.classSelect.hoverProg[i] == nil then self.classSelect.hoverProg[i] = 0 end
            end
            local liftPx = (ui and ui.classCard and ui.classCard.hover and ui.classCard.hover.liftPx) or 6
            local insetEnter = (ui and ui.classCard and ui.classCard.hover and ui.classCard.hover.insetEnterPx) or 6
            local leaveExpand = (ui and ui.classCard and ui.classCard.hover and ui.classCard.hover.leaveExpandPx) or 2
            -- Determine hovered index with hysteresis to avoid flicker on edges
            local sfBlock = self.classSelect._skillFrameHoveredCardIndex or 0
            local prevHover = self.classSelect.hoveredIndex or 0
            local hoveredIndex = 0
            if sfBlock > 0 then
              -- Mouse is over a skill frame: suppress all card hover detection.
              hoveredIndex = 0
            else
              -- First, if previously hovering a card, keep it hovered until mouse leaves an expanded rect
              if prevHover >= 1 and prevHover <= nCards then
                local i = prevHover
                local x = startX + (i - 1) * (cardW + gap)
                local delay = (i - 1) * (appear.delay or 0)
                local u = clamp((t - delay) / (appear.dur or 0.25), 0, 1)
                local e = easeOutCubic(u)
                local yOff = math.floor(((appear.offsetPx or 24) * (1 - e)) + 0.5)
                local y = yBase + yOff
                local p = self.classSelect.hoverProg[i] or 0
                y = y - math.floor(liftPx * p + 0.5)
                if e > 0.05 then
                  local left = x - leaveExpand
                  local top = y - leaveExpand
                  local right = x + cardW + leaveExpand
                  local bottom = y + cardH + leaveExpand
                  if mx >= left and mx <= right and my >= top and my <= bottom then
                    hoveredIndex = i
                  end
                end
              end
              -- If not kept by hysteresis, consider entering a new hover only when inside an inset rect
              if hoveredIndex == 0 then
                for i = 1, nCards do
                  local x = startX + (i - 1) * (cardW + gap)
                  local delay = (i - 1) * (appear.delay or 0)
                  local u = clamp((t - delay) / (appear.dur or 0.25), 0, 1)
                  local e = easeOutCubic(u)
                  local yOff = math.floor(((appear.offsetPx or 24) * (1 - e)) + 0.5)
                  local y = yBase + yOff
                  local p = self.classSelect.hoverProg[i] or 0
                  y = y - math.floor(liftPx * p + 0.5)
                  if e > 0.05 then
                    local left = x + insetEnter
                    local top = y + insetEnter
                    local right = x + cardW - insetEnter
                    local bottom = y + cardH - insetEnter
                    if mx >= left and mx <= right and my >= top and my <= bottom then
                      hoveredIndex = i
                      break
                    end
                  end
                end
              end
            end
            self.classSelect.hoveredIndex = hoveredIndex
            -- Advance hover progress toward target smoothly
            local inRate = 12  -- per second toward 1 when hovered
            local outRate = 10 -- per second toward 0 when not hovered
            for i = 1, nCards do
              local x = startX + (i - 1) * (cardW + gap)
              local delay = (i - 1) * (appear.delay or 0)
              local u = clamp((t - delay) / (appear.dur or 0.25), 0, 1)
              local e = easeOutCubic(u)
              local target = (hoveredIndex == i and e > 0.05) and 1 or 0
              local p = self.classSelect.hoverProg[i] or 0
              if target > p then
                p = math.min(1, p + inRate * dt)
              elseif target < p then
                p = math.max(0, p - outRate * dt)
              end
              self.classSelect.hoverProg[i] = p
            end
          end
        end
      end
      -- Fade out holy ray SFX after closing
      if self._holyRayFade and self._holyRayFade.src then
        local f = self._holyRayFade
        f.t = (f.t or 0) + dt
        local u = math.max(0, math.min(1, f.t / math.max(0.0001, f.dur or 0.45)))
        local eased = 1 - (u * u * (3 - 2 * u))
        if f.src.setVolume then f.src:setVolume((f.base or 1.0) * eased) end
        if u >= 1 then
          if f.src.isPlaying and f.src:isPlaying() then f.src:stop() end
          if f.src.setLooping then f.src:setLooping(false) end
          self._holyRayFade = nil
        end
      end

      -- Update layout positions and advance idle animations
      for i, sym in ipairs(self.rosterSymbols) do
        local ru = self.rosterUnits[i]
        if ru then
          ru.sym = sym
          -- keep within band even if area changes slightly
          local minAY = groundTopY + aHalf
          local maxAY = groundBotY - aHalf
          if ru.y < minAY then ru.y = minAY elseif ru.y > maxAY then ru.y = maxAY end
          -- Clamp X to left half light-green ground region
          if ru.x < minAX then ru.x = minAX elseif ru.x > maxAX then ru.x = maxAX end
          -- Animate idle if we have sprite assets
          if self.assets and self.assets.units then
            local unit = resolveUnitAsset(self, ru, sym)
            if unit then
              ru.anim = ru.anim or { name = 'idle', t = 0, frame = 1 }
              -- Tick down sandbox skill preview timer
              if (ru._skillPreviewT or 0) > 0 then
                ru._skillPreviewT = ru._skillPreviewT - animDt
                if ru._skillPreviewT <= 0 then
                  ru._skillPreviewT = 0
                  ru.invuln = false
                  ru._amplifyShieldStampStart = nil
                  ru.anim.name = 'idle'; ru.anim.t = 0; ru.anim.frame = 1
                end
                -- Don't force idle while skill preview is active
              else
                if ru.anim.name ~= 'idle' then
                  ru.anim.name = 'idle'; ru.anim.t = 0; ru.anim.frame = 1
                end
              end
              local animDef = unit.animations.idle or { frames = 1, speed = 0.2, loop = true }
              -- Apply a small random phase/frame offset once to avoid perfect sync
              if not ru.anim._desynced then
                local spd0 = animDef.speed or 0.2
                local frames0 = animDef.frames or 1
                if frames0 > 1 then
                  ru.anim.frame = love.math.random(1, frames0)
                else
                  ru.anim.frame = 1
                end
                ru.anim.t = love.math.random() * spd0 * 0.9 -- keep within [0, ~0.9*spd)
                ru.anim._desynced = true
              end
              ru.anim.t = (ru.anim.t or 0) + animDt
              local spd = animDef.speed or 0.2
              while ru.anim.t >= spd do
                ru.anim.t = ru.anim.t - spd
                ru.anim.frame = (ru.anim.frame or 1) + 1
                if ru.anim.frame > (animDef.frames or 1) then
                  ru.anim.frame = 1
                end
              end
            end
          end

          -- Update lift/hover/drop visuals (offset and shadow modulation)
          if ru.lift then
            local L = ru.lift
            if L.state == 'rising' then
              L.t = (L.t or 0) + animDt
              local u = clamp(L.t / LIFT_UP_TIME, 0, 1)
              local off = LIFT_UP_PX * easeOutQuad(u)
              L.offset = off
              if u >= 1 - 1e-4 then
                if ru._held then
                  L.state = 'held'
                  L.t = 0
                  L.hoverPhase = L.hoverPhase or 0
                else
                  -- Immediately drop back if not held anymore
                  L.state = 'dropping'
                  L.t = 0
                  L.startOffset = L.offset or LIFT_UP_PX
                end
              end
            elseif L.state == 'held' then
              L.hoverPhase = (L.hoverPhase or 0) + animDt * 2 * math.pi * HOVER_FREQ_HZ
              local hover = HOVER_AMP_PX * math.sin(L.hoverPhase)
              L.offset = LIFT_UP_PX + hover
              if not ru._held then
                L.state = 'dropping'
                L.t = 0
                L.startOffset = L.offset or LIFT_UP_PX
              end
            elseif L.state == 'dropping' then
              L.t = (L.t or 0) + animDt
              local u = clamp(L.t / DROP_TIME, 0, 1)
              -- 1 -> 0 with slight overshoot using easeOutBack
              local y = 1 - easeOutBack(u) -- goes slightly negative mid-way
              local off = (L.startOffset or LIFT_UP_PX) * y
              L.offset = off
              if u >= 1 - 1e-4 then
                ru.lift = nil
              end
            end
            -- Shadow scaling and fading with normalized lift amount
            local n = clamp(((L and L.offset) or 0) / LIFT_UP_PX, 0, 1)
            -- Shrink up to ~10% at max lift
            if L then L.shadowScaleMul = 1 - 0.10 * n end
            -- Fade up to ~25% lighter at max lift
            if L then L.shadowAlphaMul = 1 - 0.25 * n end
          end

          -- Absorb flash/pulse timers
          if ru.absorbFlash then
            ru.absorbFlash.t = (ru.absorbFlash.t or 0) + animDt
            if (ru.absorbFlash.t or 0) >= (ru.absorbFlash.dur or 0.4) then ru.absorbFlash = nil end
          end
          if ru.absorbPulse then
            ru.absorbPulse.t = (ru.absorbPulse.t or 0) + animDt
            if (ru.absorbPulse.t or 0) >= (ru.absorbPulse.dur or 0.4) then ru.absorbPulse = nil end
          end
          if ru.absorbSweep then
            ru.absorbSweep.t = (ru.absorbSweep.t or 0) + animDt
            if (ru.absorbSweep.t or 0) >= (ru.absorbSweep.dur or 0.6) then ru.absorbSweep = nil end
          end

          -- Promotion visual hold timer (delay sprite swap/flicker window)
          if ru.promoteVis then
            ru.promoteVis.t = (ru.promoteVis.t or 0) + dt
            if (ru.promoteVis.t or 0) >= (ru.promoteVis.dur or 0.45) then ru.promoteVis = nil end
          end

          -- Tick spawn VFX (3 phases: 0.20 / 0.35 / 0.25) for roster units
          if ru.spawnVFX then
            local v = ru.spawnVFX
            local oldPhase = v.phase or 1
            v.t = (v.t or 0) + dt
            local d1, d2, d3 = (v.dur and v.dur[1]) or 0.20, (v.dur and v.dur[2]) or 0.35, (v.dur and v.dur[3]) or 0.25
            if oldPhase == 1 and v.t >= d1 then
              v.phase = 2; v.t = 0.0
              v.hl = { t = 0.0, dur = 2 / 30 }
              v.p2dots = {}
              local rnd = (love and love.math and love.math.random) or math.random
              local n2 = 3 + (rnd(0, 2) or 0)
              local baseSpeed = math.max(12, math.floor((self.ui and self.ui.scale or 1) * 40 + 0.5))
              for j = 1, n2 do
                local ang = (rnd() or 0.0) * (2 * math.pi)
                local spd = baseSpeed * (0.8 + (rnd() or 0.4))
                v.p2dots[j] = {
                  x = ru.x,
                  y = ru.y,
                  vx = spd * math.cos(ang),
                  vy = spd * math.sin(ang),
                  age = 0.0,
                  life =
                      d2
                }
              end
            elseif oldPhase == 2 and v.t >= d2 then
              v.phase = 3; v.t = 0.0
              v.puff = { t = 0.0, dur = math.max(0.10, math.min(0.25, d3)), r0 = 3, r1 = 6 }
            elseif oldPhase == 3 and v.t >= d3 then
              ru.spawnVFX = nil
            end
            if v.hl then
              v.hl.t = (v.hl.t or 0) + dt
              if (v.hl.t or 0) >= (v.hl.dur or 0.07) then v.hl = nil end
            end
            if v.p2dots then
              for j = #v.p2dots, 1, -1 do
                local p = v.p2dots[j]
                p.age = (p.age or 0) + dt
                p.x = (p.x or ru.x) + (p.vx or 0) * dt
                p.y = (p.y or ru.y) + (p.vy or 0) * dt
                if p.age >= (p.life or d2) then table.remove(v.p2dots, j) end
              end
              if #v.p2dots == 0 then v.p2dots = nil end
            end
            if v.puff then
              v.puff.t = (v.puff.t or 0) + dt
              if (v.puff.t or 0) >= (v.puff.dur or 0.20) then v.puff = nil end
            end
          end

          -- First-spawn sheet VFX timer (render2 draws; cleared when animation completes)
          if ru.firstSpawnSheetFx then
            local fx = ru.firstSpawnSheetFx
            local fd = fx.frameDur or (0.70 / 8)
            local nf = fx.frames or 8
            fx.t = (fx.t or 0) + dt
            if (fx.t or 0) >= fd * nf then ru.firstSpawnSheetFx = nil end
          end

          -- Gentle y-physics for placement bounce: integrate transient vy with damping and band clamping
          if not ru._held then
            local vy = ru.vy or 0
            if math.abs(vy) > 0.01 then
              -- Integrate
              ru.y = ru.y + vy * dt
              -- Clamp to band and reflect with loss
              local minY, maxY = groundTopY + aHalf, groundBotY - aHalf
              if ru.y < minY then
                ru.y = minY; vy = -vy * 0.35
              end
              if ru.y > maxY then
                ru.y = maxY; vy = -vy * 0.35
              end
              -- Damping
              local damp = 8.0
              local f = math.max(0, 1 - damp * dt)
              vy = vy * f
              if math.abs(vy) < 4 then vy = 0 end
              ru.vy = vy
            end
          end
        end
      end
      -- Update absorb VFX particles: scatter phase then suction phase
      do
        local keep = {}
        for _, eff in ipairs(self.vfx or {}) do
          eff.t = (eff.t or 0) + dt




          -- If this is a death VFX with a deferred absorb FX, trigger around the middle of the victim's death animation
          if eff.kind == 'death' and eff.triggerAbsorbFX and not eff._fxDone then
            local fall = eff.fallDur or 0
            local ddur = eff.deathDur or 0
            local midT
            if ddur > 0 then
              -- Trigger at: end of fall + 0% of the death anim duration (immediate upon landing)
              midT = fall
            else
              -- Fallback: 0% of total effect duration
              midT = 0
            end
            if (eff.t or 0) >= midT then
              local r = eff.absorber
              if r then
                -- Trigger the absorber's upgrade sweep (and keep subtle pulse)
                -- Longer, slower absorb feedback
                r.absorbSweep = { t = 0, dur = 0.9, band = 0.28, color = { 1.0, 0.93, 0.55 }, alpha = 1.0 }
                r.absorbPulse = { t = 0, dur = 0.80, amp = 0.06, beats = 1 }
                -- Clean up any item flash state
                r.absorbFlash = nil
              end
              eff._fxDone = true
            end
          end
          if eff.particles and eff.ax and eff.ay then
            local scatterDur = 0.15 -- scatter for first 0.15s
            local suctionStart = scatterDur
            for _, p in ipairs(eff.particles) do
              if p.age < (p.life or 0.6) then
                p.age = p.age + dt
                local t = eff.t or 0
                if t < scatterDur then
                  -- Scatter phase: particles spread outward with initial velocity
                  p.x = p.x + (p.vx or 0) * dt
                  p.y = p.y + (p.vy or 0) * dt
                  -- Dampen velocity gradually
                  p.vx = (p.vx or 0) * 0.95
                  p.vy = (p.vy or 0) * 0.95
                else
                  -- Suction phase: strong pull toward absorber
                  local dx, dy = (eff.ax - p.x), (eff.ay - p.y)
                  local d = math.sqrt(dx * dx + dy * dy)
                  local nx, ny = 0, 0
                  if d > 1e-3 then nx, ny = dx / d, dy / d end
                  -- Ramp up suction strength after scatter
                  local suctionT = (t - suctionStart) / ((eff.dur or 0.75) - suctionStart)
                  local accel = 120 * (0.3 + suctionT * 1.5)
                  p.vx = (p.vx or 0) + nx * accel * dt
                  p.vy = (p.vy or 0) + ny * accel * dt
                  p.x = p.x + (p.vx or 0) * dt
                  p.y = p.y + (p.vy or 0) * dt
                end
              end
            end
          end
          -- keep generic VFX like aura/death for their duration window
          if (eff.alive ~= false) and ((eff.t or 0) < (eff.dur or 0.75) + 0.25) then
            table.insert(keep, eff)
          end
        end
        self.vfx = keep
      end

      -- Soft separation: center-distance based, frame-rate independent
      do
        local units = self.rosterUnits
        if units and #units > 1 then
          local sepR  = aHalf * 0.25 -- separation radius (slightly smaller than sprite)
          local xGate = aHalf * 0.90 -- ignore pairs that are far apart in X
          local speed = 10           -- pixels per second to push apart
          local minY  = groundTopY + aHalf
          local maxY  = groundBotY - aHalf
          local mdt   = math.min(dt, 1 / 30)
          for i = 1, #units - 1 do
            local a = units[i]
            if a and a.x and a.y and (math.abs(a.vy or 0) < 1) and not (self.absorbMode and a._held) then
              for j = i + 1, #units do
                local b = units[j]
                if b and b.x and b.y and (math.abs(b.vy or 0) < 1) and not (self.absorbMode and b._held) then
                  local dx = a.x - b.x
                  if math.abs(dx) < xGate then
                    local dy   = a.y - b.y
                    local dist = math.sqrt(dx * dx + dy * dy)
                    local minD = sepR * 2
                    if dist < minD then
                      local pen        = minD - dist
                      -- Normal slight overlap: speed * mdt cap stays the same.
                      -- Deep crowd overlap (pen > sepR): cap scales up proportionally
                      -- so heavily piled units resolve faster without affecting normal push feel.
                      local crowdScale = 1.0 + math.max(0.0, (pen - sepR) / sepR)
                      local step       = math.min(pen * 0.5, speed * mdt * crowdScale)
                      local nx, ny
                      if dist > 0.5 then
                        nx = dx / dist; ny = dy / dist
                        if math.abs(nx) < 0.01 then nx = (i % 2 == 0) and 0.1 or -0.1 end
                        if math.abs(ny) < 0.01 then ny = 0.0 end
                        local d2 = math.sqrt(nx * nx + ny * ny)
                        nx = nx / d2; ny = ny / d2
                      else
                        -- Deterministic push: separate along X using index parity
                        nx = (i % 2 == 0) and 1.0 or -1.0; ny = 0.0
                      end

                      a.x = a.x + nx * step; b.x = b.x - nx * step
                      a.y = a.y + ny * step; b.y = b.y - ny * step

                      -- Clamping A and transferring remaining bounds push to B
                      local remX_A, remY_A = 0, 0
                      if a.x < minAX then
                        remX_A = minAX - a.x
                        a.x = minAX
                      elseif a.x > maxAX then
                        remX_A = maxAX - a.x
                        a.x = maxAX
                      end
                      if a.y < minY then
                        remY_A = minY - a.y
                        a.y = minY
                      elseif a.y > maxY then
                        remY_A = maxY - a.y
                        a.y = maxY
                      end

                      b.x = b.x + remX_A
                      b.y = b.y + remY_A

                      -- Clamping B and transferring remaining bounds push back to A
                      local remX_B, remY_B = 0, 0
                      if b.x < minAX then
                        remX_B = minAX - b.x
                        b.x = minAX
                      elseif b.x > maxAX then
                        remX_B = maxAX - b.x
                        b.x = maxAX
                      end
                      if b.y < minY then
                        remY_B = minY - b.y
                        b.y = minY
                      elseif b.y > maxY then
                        remY_B = maxY - b.y
                        b.y = maxY
                      end

                      a.x = a.x + remX_B
                      a.y = a.y + remY_B
                    end
                  end
                end
              end
            end
          end
        end
      end
      return
    end

    local ar = self.area
    if not ar then return end
    -- Accumulate wave time while in battle
    self._waveTimeAcc = (self._waveTimeAcc or 0) + dt
    local targetXLeft = ar.x + math.floor(ar.w * 0.15)
    local baseLineX = ar.x + math.floor(8 * self.ui.scale)
    -- Recompute ground band to stay in sync with renderer even if area changes
    local gx, gy, gw, gh = computeContentRect(self.ui, ar)
    local bandTop, bandBot = computeGroundBand(gx, gy, gw, gh)
    self.groundTopY, self.groundBotY = bandTop, bandBot
    -- Sizes for clamping entire sprite within band (use fixed sizes if set)
    local basePx = 32
    local allySize
    if self.ui.battle and self.ui.battle.allySize32 and self.ui.battle.allySize32 > 0 then
      allySize = math.max(basePx, math.floor(self.ui.battle.allySize32 / basePx) * basePx)
    else
      local targetA = math.floor(math.min(gw, gh) * 0.12 * (self.ui.battle and self.ui.battle.unitScale or 1))
      local aMul = math.max(1, math.ceil(targetA / basePx))
      allySize = basePx * aMul
    end
    -- Match enemy size to ally size so all 32x32 sheets scale identically
    local enemySize = allySize
    local allyHalf, enemyHalf = math.floor(allySize / 2), math.floor(enemySize / 2)
    -- Spawn clamp uses narrow range; battle movement expands to full width for combat
    local spawnMinX, spawnMaxX = computeAllyXRange(gx, gw, allyHalf)
    local battleMinX = gx + 10
    local battleMaxX = gx + gw - 10
    local archerUnit = self.assets and self.assets.units and self.assets.units.MiniArcherMan
    local arrowAsset = self.assets and self.assets.projectiles and self.assets.projectiles.HumanArrow
    local arrowScale = 1
    if archerUnit and (archerUnit.frameW or 0) > 0 then
      arrowScale = allySize / (archerUnit.frameW or basePx)
    else
      arrowScale = allySize / basePx
    end

    -- Update AABB colliders for all units to match visible sprite pixels (tight mask)
    local function getUnitAssetForAlly(a) return self:getUnitAssetForAlly(a) end
    local function getUnitAssetForEnemy(e) return self:getUnitAssetForEnemy(e) end
    local function fetchBounds(unit, animName, frame) return self:fetchBounds(unit, animName, frame) end
    computePreciseMarkAnchor = function(target) return self:computePreciseMarkAnchor(target) end

    -- Update Timeless state (Resume logic requires damageEnemy/beginDeath to be defined)
    if timeStopActive then
      local animBlock = (_G.Render2 and _G.Render2.isTimeStopAnimBlocking and _G.Render2.isTimeStopAnimBlocking()) or
          false
      if not animBlock then
        self.timeStopT = self.timeStopT - dt
      end
      if self.timeStopT <= 0 then
        self.timeStopT = nil
        -- Time resumed: Apply stored damage for all units (Allies and Enemies)
        local allUnits = {}
        if self.allies then for _, u in ipairs(self.allies) do table.insert(allUnits, u) end end
        if self.enemies then for _, u in ipairs(self.enemies) do table.insert(allUnits, u) end end

        for _, e in ipairs(allUnits) do
          if e._storedDamage and e._storedDamage > 0 then
            local sd = e._storedDamage
            e._storedDamage = 0
            if e.side == 'ally' then
              damageAlly(e, sd)
            else
              damageEnemy(e, sd, self.timeStopSource)
            end
          end
          -- Ensure units that hit 0 or negative HP actually die now
          if e.alive and e.hp <= 0 and not e.dying then
            beginDeath(e)
          end
        end
        -- Start Timeless internal cooldown AFTER time stop ends
        if self._timelessEndCooldown and self._timelessEndCooldown.source then
          local s = self._timelessEndCooldown.source
          local cd = self._timelessEndCooldown.icd or 0
          s._timelessICD = love.timer.getTime() + cd
        end
        self._timelessEndCooldown = nil
        self.timeStopSource = nil
        timeStopActive = false
      end
    end
    local function computeAllySpriteCenter(a)
      if not a then return 0, 0 end
      local unit = getUnitAssetForAlly(a)
      if not unit then return a.x or 0, a.y or 0 end
      local frameW = unit.frameW or allySize
      local frameH = unit.frameH or allySize
      if not frameW or frameW == 0 then frameW = 32 end
      if not frameH or frameH == 0 then frameH = 32 end
      local animName = (a.anim and a.anim.name) or 'idle'
      local frameIdx = (a.anim and a.anim.frame) or 1
      if unit and unit.animations then
        local animDef = unit.animations[animName]
        if animDef and animDef.frames and animDef.frames > 0 then
          if frameIdx < 1 or frameIdx > animDef.frames then
            frameIdx = math.max(1, math.min(frameIdx, animDef.frames))
          end
        end
      end
      local bounds = fetchBounds(unit, animName, frameIdx)
      if not bounds then bounds = fetchBounds(unit, 'idle', 1) end
      local cx = a.x or 0
      local cy = a.y or 0
      if bounds then
        local baseW = frameW ~= 0 and frameW or 32
        local baseH = frameH ~= 0 and frameH or 32
        local base = baseH
        local scaleX = allySize / base
        local scaleY = allySize / base
        local defaultCx = baseW * 0.5
        local defaultCy = baseH * 0.5
        local bw = (bounds.w and bounds.w > 0) and bounds.w or baseW
        local bh = (bounds.h and bounds.h > 0) and bounds.h or baseH
        local localCx = (bounds.x or 0) + bw * 0.5
        local localCy = (bounds.y or 0) + bh * 0.5
        cx = cx + (localCx - defaultCx) * scaleX
        cy = cy + (localCy - defaultCy) * scaleY
      end
      return cx, cy
    end
    updateCollider = function(e, size, isEnemy)
      if not e then return end
      local unit = isEnemy and getUnitAssetForEnemy(e) or getUnitAssetForAlly(e)
      local frameW = unit and unit.frameW or 32
      local frameH = unit and unit.frameH or 32
      local sx, sy
      if not isEnemy then
        local base = frameH
        if not base or base == 0 then base = 32 end
        sx = size / base
        sy = size / base
      else
        sx = size / frameW
        sy = size / frameH
      end
      local animName = (e.anim and e.anim.name) or 'idle'
      if unit and unit.animations and not unit.animations[animName] then
        animName = 'idle'
      end
      local frames = (unit and unit.animations and unit.animations[animName] and unit.animations[animName].frames) or 1
      local frame = math.max(1, math.min((e.anim and e.anim.frame) or 1, frames))
      local b = fetchBounds(unit, animName, frame)
      -- Fallback to full-size box if bounds missing
      local bx, by, bw, bh
      if b and b.w and b.h then
        bx, by, bw, bh = b.x or 0, b.y or 0, b.w or frameW, b.h or frameH
      else
        bx, by, bw, bh = 0, 0, frameW, frameH
      end

      -- FIXED visual width based on 'idle' frame 1 as requested
      local ib = fetchBounds(unit, 'idle', 1)
      local iw = (ib and ib.w and ib.w > 0) and ib.w or frameW

      if not isEnemy then
        -- Allies draw from top-left (dx= x - size/2)
        local dx = (e.x or 0) - size / 2
        local dy = (e.y or 0) - size / 2
        e.colX = dx + bx * sx
        e.colY = dy + by * sy
        e.colW = bw * sx
        e.colH = bh * sy
        -- Visual center offset
        e._visCenterXOff = (bx + bw * 0.5 - frameW * 0.5) * sx
        e._visCenterYOff = (by + bh * 0.5 - frameH * 0.5) * sy
        e._visWidth = iw * sx
      else
        -- Enemies draw centered with origin (frameW/2, frameH/2) and may flip horizontally
        local baseX = (e.x or 0) - (frameW / 2) * sx
        local baseY = (e.y or 0) - (frameH / 2) * sy
        local facing = (e.facing or -1)
        local useBx = bx
        if facing < 0 then
          -- mirror within frame when facing left
          useBx = frameW - (bx + bw)
        end
        e.colX = baseX + useBx * sx
        e.colY = baseY + by * sy
        e.colW = bw * sx
        e.colH = bh * sy
        -- Visual center offset (relative to e.x, e.y center)
        e._visCenterXOff = (useBx + bw * 0.5 - frameW * 0.5) * sx
        e._visCenterYOff = (by + bh * 0.5 - frameH * 0.5) * sy
        e._visWidth = iw * sx
      end
    end

    -- Tight AABB overlap using per-frame bounds (optionally padded)
    local function aabbOverlap(a, b, pad)
      pad = pad or 0
      if not (a and b and a.colX and a.colY and a.colW and a.colH and b.colX and b.colY and b.colW and b.colH) then
        return false
      end
      local ax1 = a.colX - pad
      local ay1 = a.colY - pad
      local ax2 = ax1 + a.colW + pad * 2
      local ay2 = ay1 + a.colH + pad * 2
      local bx1 = b.colX
      local by1 = b.colY
      local bx2 = bx1 + b.colW
      local by2 = by1 + b.colH
      return not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1)
    end

    -- Helper: find nearest opponent within a list (ignore dying)
    local function findNearest(me, list)
      -- If Guardian Rally is active, and the list we're searching is allies,
      -- enemies should target the ally with the highest max HP.
      if list == self.allies and self.itemBuffs and self.itemBuffs.global and self.itemBuffs.global.guardianRally and self.itemBuffs.global.guardianRally.active then
        local highestHP = -1
        local candidates = {}
        for _, o in ipairs(list) do
          if isNumericallyAlive(o, me, self) and not o.isUndyingSoul then
            local hp = o.maxhp or o.hp or 0
            if hp > highestHP then
              highestHP = hp
              candidates = { o }
            elseif hp == highestHP and hp > 0 then
              table.insert(candidates, o)
            end
          end
        end
        if #candidates > 0 then
          -- If multiple candidates have the same highest HP, pick the nearest one.
          local bestC, bd2C
          for _, c in ipairs(candidates) do
            local dx, dy = (c.x - me.x), (c.y - me.y)
            local d2 = dx * dx + dy * dy
            if not bd2C or d2 < bd2C then bestC, bd2C = c, d2 end
          end
          return bestC, bd2C and math.sqrt(bd2C) or math.huge
        end
      end

      local best, bd2
      for _, o in ipairs(list) do
        if isNumericallyAlive(o, me, self) and not o.isUndyingSoul then
          local dx, dy = (o.x - me.x), (o.y - me.y)
          local d2 = dx * dx + dy * dy
          if not bd2 or d2 < bd2 then best, bd2 = o, d2 end
        end
      end
      return best, bd2 and math.sqrt(bd2) or math.huge
    end

    -- Pass-through enemies (Eye Bat): ignore allies, never attack, only march left
    local function isPassThroughEnemy(ent)
      if not ent then return false end
      if ent.passThrough == true then return true end
      return ent.kind == 'Eye Bat' or ent.kind == '눈알박쥐' or ent.kind == '눈알박쥐 (Eye Bat)'
          or ent.skin == 'Eye Bat'
    end

    -- Helper: pick target based on ally's attackTarget mode
    -- Modes:
    --   '가까운' : nearest enemy (default)
    --   '먼'     : farthest enemy
    --   '약한'   : lowest power (enemy.power) then nearest tie-break
    --   '강한'   : highest power (enemy.power) then nearest tie-break
    local function pickTargetForAlly(a, list)
      local mode = (a and a.attackTarget) or '가까운'
      -- Fast path: nearest
      if mode == '가까운' or mode == nil then
        return findNearest(a, list)
      end
      local best, bestMetric, bestD2
      if mode == '먼' then
        for _, o in ipairs(list) do
          if isNumericallyAlive(o, a, self) and not o.isUndyingSoul then
            local dx, dy = (o.x - a.x), (o.y - a.y)
            local d2 = dx * dx + dy * dy
            if not bestMetric or d2 > bestMetric then
              best, bestMetric, bestD2 = o, d2, d2
            end
          end
        end
      elseif mode == '약한' then
        for _, o in ipairs(list) do
          if isNumericallyAlive(o, a, self) and not o.isUndyingSoul then
            local p = o.power or 0
            if (not bestMetric) or p < bestMetric then
              best, bestMetric = o, p
              local dx, dy = (o.x - a.x), (o.y - a.y)
              bestD2 = dx * dx + dy * dy
            elseif p == bestMetric then
              -- Tie-break by nearer distance
              local dx, dy = (o.x - a.x), (o.y - a.y)
              local d2 = dx * dx + dy * dy
              if bestD2 and d2 < bestD2 then
                best, bestD2 = o, d2
              end
            end
          end
        end
      elseif mode == '강한' then
        for _, o in ipairs(list) do
          if isNumericallyAlive(o, a, self) and not o.isUndyingSoul then
            local p = o.power or 0
            if (not bestMetric) or p > bestMetric then
              best, bestMetric = o, p
              local dx, dy = (o.x - a.x), (o.y - a.y)
              bestD2 = dx * dx + dy * dy
            elseif p == bestMetric then
              -- Tie-break by nearer distance (keeps focus tight)
              local dx, dy = (o.x - a.x), (o.y - a.y)
              local d2 = dx * dx + dy * dy
              if bestD2 and d2 < bestD2 then
                best, bestD2 = o, d2
              end
            end
          end
        end
      else
        -- Unknown mode: fall back to nearest
        return findNearest(a, list)
      end
      if best then
        return best, bestD2 and math.sqrt(bestD2) or math.huge
      end
      return nil, math.huge
    end

    -- Movement uses a clamped dt to avoid large first-frame steps (reduces visible snaps).
    -- Note: We use a local mdt for movement calculations.
    local mdt = math.min(dt, 1 / 60)
    -- If time stop is active, global movement is frozen; however, Timeless units should still move.
    -- This is handled inside the unit loops using curMdt.


    -- Integer tick-based cooldowns (60Hz)
    -- During combat lock, freeze cooldown tick countdown so first volleys aren't pre-charged
    if not combatLocked then
      self._tickAcc = (self._tickAcc or 0) + dt * 60
    end
    -- Handle delayed enemy spawning after beginBattle
    if self._enemySpawnQueue and (not self._enemySpawned) then
      self._enemySpawnDelayT = (self._enemySpawnDelayT or 0) + dt
      local canSpawn = false
      -- If judgement intro lock is active, wait until it's released regardless of timer
      if self._judgementIntroLockActive then
        canSpawn = false
      else
        canSpawn = (self._enemySpawnDelayT or 0) >= (self._enemySpawnDelayDur or 0)
      end
      if canSpawn then
        local area = ar
        local gx, gy, gw, gh = computeContentRect(self.ui, area)
        local groundTopY, groundBotY = computeGroundBand(gx, gy, gw, gh)
        -- Spawn enemies now using queued composition
        local comp = self._enemySpawnQueue or {}
        local scaleHP, scaleDMG = 1, 1
        -- Compute spawn X range: optionally off-screen to the right
        local exMin, exMax
        do
          local cfg = self.ui and self.ui.battle and self.ui.battle.enemyOffscreenSpawn
          if cfg and cfg.enabled then
            local offset = math.max(0, math.floor((cfg.offsetPx or 0) + 0.5))
            local var = math.max(0, math.floor((cfg.variancePx or 0) + 0.5))
            exMin = area.x + area.w + offset
            exMax = exMin + var
          else
            -- Item in-bounds spawn near right side
            exMin = area.x + math.floor(area.w * 0.78)
            exMax = area.x + math.floor(area.w * 0.92)
          end
        end
        for _, kind in ipairs(comp) do
          local minEY = groundTopY + enemyHalf
          local maxEY = groundBotY - enemyHalf
          local ey = love.math.random(minEY, maxEY)
          local ex = love.math.random(exMin, exMax)
          local enemy = makeEnemy(kind, ex, ey, scaleHP, scaleDMG)
          do
            local offMax = (self.ui and self.ui.battle and self.ui.battle.animDesync and self.ui.battle.animDesync.attackOffsetMax) or
                0.12
            enemy.animAttackOffset = enemy.animAttackOffset or (love.math.random() * offMax)
          end
          if kind == 'Goblin' then enemy.skin = 'MiniGoblin' end
          if kind == 'GoblinTheif' or kind == 'GoblinThief' then enemy.skin = 'MiniGoblinThief' end
          if kind == 'Orc' then enemy.skin = 'MiniOrc' end
          if kind == 'Orc Axe Raider' or kind == '오크 습격자' then enemy.skin = 'Orc Axe Raider' end
          if kind == 'Charge Orc' or kind == '돌격 오크' then enemy.skin = 'Charge Orc' end
          -- Boss skin mapping (wave spawn path) for Grimwolf Orc
          if kind == 'Grimwolf Orc' or kind == '그림울프 오크' then enemy.skin = 'Grimwolf Orc' end
          -- Wolf skin mapping (wave spawn path)
          if kind == 'Wolf' or kind == '늑대' then enemy.skin = 'Wolf' end
          if kind == 'Eye Crawler' or kind == '눈알벌레' or kind == '눈알벌레 (Eye Crawler)' then enemy.skin = 'Eye Crawler' end
          if kind == 'Eye Bat' or kind == '눈알박쥐' or kind == '눈알박쥐 (Eye Bat)' then enemy.skin = 'Eye Bat' end
          table.insert(self.enemies, enemy)
          -- Capture boss reference on boss wave (first matching enemy becomes boss)
          if self.boss and self.boss.active and (not self.boss.ref) then
            if kind == 'Grimwolf Orc' or kind == '그림울프 오크' then
              self.boss.ref = enemy
            end
          end
        end
        self._enemySpawned = true
        self._enemySpawnQueue = nil
      end
    end
    local tickSteps = math.floor(self._tickAcc)
    if tickSteps > 0 then
      self._tickAcc = self._tickAcc - tickSteps
      for _, e in ipairs(self.allies) do
        if e.alive then
          local steps = tickSteps
          if timeStopActive and not isTimeless(e) then
            steps = 0
          end
          if steps > 0 then
            if e.chill and (e.chill.dur or 0) > 0 then
              steps = steps * (1 - (e.chill.slowFrac or 0.30))
            end
            e.coolTicks = math.max(0, (e.coolTicks or 0) - steps)
          end
        end
      end
      for _, e in ipairs(self.enemies) do
        if e.alive then
          local steps = tickSteps
          if timeStopActive then
            steps = 0
          end
          if steps > 0 then
            if e.chill and (e.chill.dur or 0) > 0 then
              steps = steps * (1 - (e.chill.slowFrac or 0.30))
            end
            e.coolTicks = math.max(0, (e.coolTicks or 0) - steps)
          end
        end
      end
    end

    -- Process Sequential Chain Hits
    if self._chainQueue and #self._chainQueue > 0 then
      local keep = {}
      for _, c in ipairs(self._chainQueue) do
        c.timer = (c.timer or 0) - dt
        if c.timer <= 0 then
          local nextTarget = nil
          local minDist = 999999
          if self.enemies then
            for _, e in ipairs(self.enemies) do
              if e.alive and not e.dying and not c.hitTable[e] then
                local dx = e.x - c.currentSrc.x
                local dy = e.y - c.currentSrc.y
                local d2 = dx * dx + dy * dy
                if d2 < minDist then
                  minDist = d2
                  nextTarget = e
                end
              end
            end
          end

          if nextTarget then
            local ad = c.source.atk or 10
            local chainDmg = math.floor(ad * (c.bounceFrac or 0.60) + 0.5)

            -- Guard against recursive loops
            c.source._inChainProcess = true
            damageEnemy(nextTarget, chainDmg, c.source)
            c.source._inChainProcess = nil

            -- Visual VFX
            if _G.Render2 and _G.Render2.addChainEffect then
              local x1, y1 = computePreciseMarkAnchor(c.currentSrc)
              local x2, y2 = computePreciseMarkAnchor(nextTarget)
              _G.Render2.addChainEffect(x1, y1, x2, y2)
            end

            c.hitTable[nextTarget] = true
            c.currentSrc = nextTarget
            c.bouncesLeft = c.bouncesLeft - 1
            c.timer = 0.08 -- Delay for NEXT bounce

            if c.bouncesLeft > 0 then
              table.insert(keep, c)
            end
          end
        else
          table.insert(keep, c)
        end
      end
      self._chainQueue = keep
    end

    -- Decay transient HP bar timers
    for _, e in ipairs(self.allies) do
      if e.alive then
        local curDt = (timeStopActive and not isTimeless(e)) and 0 or dt
        e.hpbarShowT = math.max(0, (e.hpbarShowT or 0) - curDt)
        if e.hitFlash then
          -- User request: Keep hit effects (visual feedback) even during time stop.
          e.hitFlash.t = (e.hitFlash.t or 0) + dt
          if (e.hitFlash.t or 0) >= (e.hitFlash.dur or 0.16) then e.hitFlash = nil end
        end
        if e.hitShake then
          e.hitShake.t = (e.hitShake.t or 0) + dt
          if (e.hitShake.t or 0) >= (e.hitShake.dur or 0.18) then e.hitShake = nil end
        end
        if e.poisonHitFlash then
          e.poisonHitFlash.t = (e.poisonHitFlash.t or 0) + dt
          if (e.poisonHitFlash.t or 0) >= (e.poisonHitFlash.dur or 0.32) then e.poisonHitFlash = nil end
        end
        if e.bleedHitFlash then
          e.bleedHitFlash.t = (e.bleedHitFlash.t or 0) + dt
          if (e.bleedHitFlash.t or 0) >= (e.bleedHitFlash.dur or 0.32) then e.bleedHitFlash = nil end
        end

        -- Self Destruct Priming
        if e.selfDestructing then
          e.selfDestructT = (e.selfDestructT or 0) + curDt
          -- Force idle animation during self destruct priming
          if e.anim and e.anim.name ~= 'idle' then
            e.anim.name = 'idle'
            e.anim.t = 0
            e.anim.frame = 1
          end
          if e.selfDestructT >= (e.selfDestructDur or 0.5) then
            -- 1. AOE Damage logic
            local radius = 70 -- Standard explosion radius
            local stats = nil
            if e.imprints then
              for _, imp in pairs(e.imprints) do
                if imp and imp.id == 'self_destruct' then
                  stats = imp.stats
                  break
                end
              end
            end
            local frac = (stats and stats.atkDamageFrac) or 2.0
            local baseAtk = math.max(0, (e._baseDmg or 0), (e.dmg or 0))
            local dmg = baseAtk * frac

            local vx = e.x + (e._visCenterXOff or 0)
            local vy = e.y + (e._visCenterYOff or 0)

            local targets = (e.side == 'ally') and self.enemies or self.allies
            if targets then
              for _, t in ipairs(targets) do
                if t.alive and not t.dying then
                  local dx, dy = t.x - vx, t.y - vy -- Distance from visual center
                  if dx * dx + dy * dy <= radius * radius then
                    if e.side == 'ally' then
                      damageEnemy(t, dmg, e)
                    else
                      damageAlly(t, dmg, e)
                    end
                  end
                end
              end
            end

            -- 2. VFX
            if _G.Render2 and _G.Render2.addExplosionEffect then
              -- Spawn slightly above the shadow (feet)
              _G.Render2.addExplosionEffect(e.x, e.y + 5, radius)
            end

            -- 3. Finalize Death
            e.alive = false
          end
        end

        -- Stun handling for allies: suppress actions & force idle while active
        if (e.stunT or 0) > 0 then
          e.stunT = e.stunT - curDt
          if e.stunT <= 0 then
            e.stunT = nil
            e._stunIdleApplied = nil
            if e._suppressAttack and not e._casting then e._suppressAttack = false end
          else
            e._suppressAttack = true
            e._casting = false
            -- Interrupted: clear pending action flags
            e.shotPending = false
            e._howlPending = false
            e._howlApplied = false
            e._berserkPending = false
            e._berserkApplied = false
            e._pendingOrcHit = nil
            e._pendingHowlHit = nil
            if e.anim then
              if not e._stunIdleApplied then
                if e.anim.name ~= 'idle' then
                  e.anim.name = 'idle'; e.anim.frame = 1; e.anim.t = 0
                end
                e._stunIdleApplied = true
              end
              -- Allow idle animation to advance elsewhere; do NOT reset frame/t each tick
            end
          end
        end
      end
    end
    for _, e in ipairs(self.enemies) do
      if e.alive then
        local curDt = (timeStopActive and not isTimeless(e)) and 0 or dt
        e.hpbarShowT = math.max(0, (e.hpbarShowT or 0) - curDt)
        if e.hitFlash then
          -- User request: Keep hit effects (visual feedback) even during time stop.
          e.hitFlash.t = (e.hitFlash.t or 0) + dt
          if (e.hitFlash.t or 0) >= (e.hitFlash.dur or 0.16) then e.hitFlash = nil end
        end
        if e.hitShake then
          e.hitShake.t = (e.hitShake.t or 0) + dt
          if (e.hitShake.t or 0) >= (e.hitShake.dur or 0.18) then e.hitShake = nil end
        end
        if e.poisonHitFlash then
          e.poisonHitFlash.t = (e.poisonHitFlash.t or 0) + dt
          if (e.poisonHitFlash.t or 0) >= (e.poisonHitFlash.dur or 0.32) then e.poisonHitFlash = nil end
        end
        if e.bleedHitFlash then
          e.bleedHitFlash.t = (e.bleedHitFlash.t or 0) + dt
          if (e.bleedHitFlash.t or 0) >= (e.bleedHitFlash.dur or 0.32) then e.bleedHitFlash = nil end
        end
        if e.braceSquash then
          e.braceSquash.t = (e.braceSquash.t or 0) + curDt
          if (e.braceSquash.t or 0) >= (e.braceSquash.dur or 0.18) then e.braceSquash = nil end
        end

        -- Self Destruct Priming (Enemies)
        if e.selfDestructing then
          e.selfDestructT = (e.selfDestructT or 0) + curDt
          -- Force idle while priming
          if e.anim and e.anim.name ~= 'idle' then
            e.anim.name = 'idle'
            e.anim.t = 0
            e.anim.frame = 1
          end
          if e.selfDestructT >= (e.selfDestructDur or 0.5) then
            local radius = 70
            local stats = nil -- Enemies usually don't have imprints, but just in case
            if e.imprints then
              for _, imp in pairs(e.imprints) do
                if imp and imp.id == 'self_destruct' then
                  stats = imp.stats; break
                end
              end
            end
            local frac = (stats and stats.atkDamageFrac) or 2.0
            local baseAtk = math.max(0, (e._baseDmg or 0), (e.dmg or 0))
            local dmg = baseAtk * frac

            local vx = e.x + (e._visCenterXOff or 0)
            local vy = e.y + (e._visCenterYOff or 0)

            local targets = self.allies -- Enemies explode against allies
            if targets then
              for _, t in ipairs(targets) do
                if t.alive and not t.dying then
                  local dx, dy = t.x - vx, t.y - vy
                  if dx * dx + dy * dy <= radius * radius then
                    damageAlly(t, dmg, e)
                  end
                end
              end
            end

            if _G.Render2 and _G.Render2.addExplosionEffect then
              -- Spawn slightly above the shadow (feet)
              _G.Render2.addExplosionEffect(e.x, e.y - 30, radius)
            end
            e.alive = false
          end
        end

        -- Stun handling for enemies: suppress actions & force idle while active
        if (e.stunT or 0) > 0 then
          e.fearT = nil -- Stun overrides fear
          e.stunT = e.stunT - curDt
          if e.stunT <= 0 then
            e.stunT = nil
            e._stunIdleApplied = nil
            if e._suppressAttack and not e._casting then e._suppressAttack = false end
          else
            e._suppressAttack = true
            e._casting = false
            -- Interrupted: clear pending action flags to avoid stuck state
            e.shotPending = false
            e._summonPending = false
            e._summonFired = false
            e._howlPending = false
            e._howlApplied = false
            e._berserkPending = false
            e._berserkApplied = false
            e._pendingOrcHit = nil
            e._pendingHowlHit = nil
            e._pendingGoblinHit = nil
            if e.anim then
              if not e._stunIdleApplied then
                if e.anim.name ~= 'idle' then
                  e.anim.name = 'idle'; e.anim.frame = 1; e.anim.t = 0
                end
                e._stunIdleApplied = true
              end
            end
          end
        end

        -- Dark Harvest target FX timers
        if e.dhFlash then
          e.dhFlash.t = (e.dhFlash.t or 0) + curDt
          if (e.dhFlash.t or 0) >= (e.dhFlash.dur or 0.10) then e.dhFlash = nil end
        end
        if e.dhSweep then
          e.dhSweep.t = (e.dhSweep.t or 0) + curDt
          if (e.dhSweep.t or 0) >= (e.dhSweep.dur or 0.12) then e.dhSweep = nil end
        end
        -- Precise Mark timer
        if e.preciseMark then
          e.preciseMark.t = (e.preciseMark.t or 0) + dt
          if (e.preciseMark.t or 0) >= (e.preciseMark.dur or 2.0) then e.preciseMark = nil end
        end
        if e.curseOfRot then
          e.curseOfRot.dur = (e.curseOfRot.dur or 0) - dt
          if e.curseOfRot.dur <= 0 then e.curseOfRot = nil end
        end
        -- Blind handling: when blindT > 0, unit's next attack is forced to miss
        if (e.blindT or 0) > 0 then
          e.blindT = e.blindT - dt
          if e.blindT <= 0 then e.blindT = nil end
        end
        -- Block indicator timer
        if (e.blockT or 0) > 0 then
          e.blockT = e.blockT - dt
          if e.blockT <= 0 then e.blockT = nil end
        end
        -- Tick spawn VFX (3 phases) for enemies (used by summoned wolves)
        if e.spawnVFX then
          local v = e.spawnVFX
          local oldPhase = v.phase or 1
          v.t = (v.t or 0) + dt
          local d1, d2, d3 = (v.dur and v.dur[1]) or 0.20, (v.dur and v.dur[2]) or 0.35, (v.dur and v.dur[3]) or 0.25
          if oldPhase == 1 and v.t >= d1 then
            v.phase = 2; v.t = 0.0
            v.hl = { t = 0.0, dur = 2 / 30 }
            v.p2dots = {}
            local rnd = (love and love.math and love.math.random) or math.random
            local n2 = 3 + (rnd(0, 2) or 0)
            local baseSpeed = math.max(12, math.floor((self.ui and self.ui.scale or 1) * 40 + 0.5))
            for i = 1, n2 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local spd = baseSpeed * (0.8 + (rnd() or 0.4))
              v.p2dots[i] = { x = e.x, y = e.y, vx = spd * math.cos(ang), vy = spd * math.sin(ang), age = 0.0, life = d2 }
            end
          elseif oldPhase == 2 and v.t >= d2 then
            v.phase = 3; v.t = 0.0
            v.puff = { t = 0.0, dur = math.max(0.10, math.min(0.25, d3)), r0 = 3, r1 = 6 }
          elseif oldPhase == 3 and v.t >= d3 then
            e.spawnVFX = nil
          end
          if v.hl then
            v.hl.t = (v.hl.t or 0) + dt
            if (v.hl.t or 0) >= (v.hl.dur or 0.07) then v.hl = nil end
          end
          if v.p2dots then
            for i = #v.p2dots, 1, -1 do
              local p = v.p2dots[i]
              p.age = (p.age or 0) + dt
              p.x = (p.x or e.x) + (p.vx or 0) * dt
              p.y = (p.y or e.y) + (p.vy or 0) * dt
              if p.age >= (p.life or d2) then table.remove(v.p2dots, i) end
            end
            if #v.p2dots == 0 then v.p2dots = nil end
          end
          if v.puff then
            v.puff.t = (v.puff.t or 0) + dt
            if (v.puff.t or 0) >= (v.puff.dur or 0.20) then v.puff = nil end
          end
        end
      end
    end

    -- Projectile helpers
    local function spawnArrow(x, y, tx, ty, dmg, scale, assetName, extra)
      -- Use per-asset travel speed if available
      local projAssets = self.assets and self.assets.projectiles
      local arr = projAssets and ((assetName and projAssets[assetName]) or projAssets.HumanArrow) or nil
      local speed = (extra and extra.speed) or (arr and arr.travelSpeed) or 240 -- px/sec
      local dx, dy = (tx - x), (ty - y)
      local d = math.sqrt(dx * dx + dy * dy)
      local nx, ny = 1, 0
      if d > 1e-5 then nx, ny = dx / d, dy / d end
      local angle
      if math.atan2 then
        angle = math.atan2(ny, nx)
      else
        -- Fallback for Lua without atan2: atan(ny/nx) with quadrant correction
        if nx == 0 then
          angle = (ny >= 0) and (math.pi / 2) or (-math.pi / 2)
        else
          angle = math.atan(ny / nx)
          if nx < 0 then angle = angle + math.pi end
        end
      end
      table.insert(self.projectiles, {
        kind = 'arrow',
        x = x,
        y = y,
        startX = x,
        startY = y,
        vx = nx * speed,
        vy = ny * speed,
        rot = angle,
        dmg = ((dmg or 5) * ((arr and arr.dmgMul) or 1.0)),
        alive = true,
        animT = 0,
        frame = 1,
        life = 2.5, -- seconds max
        maxTravel = extra and extra.maxTravel,
        scale = scale or 1,
        asset = assetName or 'HumanArrow',
        maxTargets = extra and extra.maxTargets,
        animFrames = (extra and extra.animFrames),
        side = (extra and extra.side) or 'ally',
        isBrace = (extra and extra.isBrace) or false,
        overdriveChop = (extra and extra.overdriveChop) or false,
        pierce = (extra and extra.pierce) or nil,
        hitTargets = (extra and extra.hitTargets) or {},
        knockback = (extra and extra.knockback),
        owner = (extra and extra.owner),
      })
    end
    -- Black Rain projectile: abyssarrow2 visual with staged behavior
    local function spawnAbyssArrow2(x, yHover, groundY, dmg, scale, targets)
      table.insert(self.projectiles, {
        kind = 'arrow',
        asset = 'AbyssArrow2',
        x = x,
        y = yHover,
        vx = 0,
        vy = 0,
        rot = 0,
        dmg = dmg,
        alive = true,
        life = 3.0,
        scale = scale or 1,
        phase = 'hover', -- 'hover' (frames 1-2), 'fall' (frame 3), 'impact' (frames 4-6)
        groundY = groundY,
        targetsRef = targets,
        didDamage = false,
      })
    end

    -- Allies AI: advance toward nearest enemy and seek vertically when no enemy at same Y level
    -- Update per-ally skills (CDs, actives, auras) before AI
    local function getEntityCenter(ent)
      if ent and ent.colX and ent.colY and ent.colW and ent.colH then
        return ent.colX + ent.colW * 0.5, ent.colY + ent.colH * 0.5
      end
      return (ent and ent.x) or 0, (ent and ent.y) or 0
    end

    local function doesProjectileHitOpaqueUnitPixel(p, arr, target)
      if not (p and arr and arr.imageData and target and target.colX and target.colY and target.colW and target.colH) then
        return false
      end

      local targetUnit = (target.side == 'ally') and getUnitAssetForAlly(target) or getUnitAssetForEnemy(target)
      if not (targetUnit and targetUnit.imageData and targetUnit.quads and targetUnit.bounds) then
        return true
      end

      local targetAnim = (target.anim and target.anim.name) or 'idle'
      if targetUnit.animations and not targetUnit.animations[targetAnim] then
        targetAnim = 'idle'
      end
      local targetFrames = (targetUnit.animations and targetUnit.animations[targetAnim] and targetUnit.animations[targetAnim].frames) or
          1
      local targetFrame = math.max(1, math.min((target.anim and target.anim.frame) or 1, targetFrames))
      local targetBounds = fetchBounds(targetUnit, targetAnim, targetFrame)
      local targetQuad = targetUnit.quads[targetAnim] and targetUnit.quads[targetAnim][targetFrame]
      local projBounds = arr.bounds and arr.bounds[p.frame or 1]
      local projQuad = arr.quads and arr.quads[p.frame or 1]
      if not (targetBounds and targetQuad and projBounds and projQuad) then
        return true
      end

      local pScale = p.scale or arrowScale
      local projQx, projQy = projQuad:getViewport()
      local targetQx, targetQy = targetQuad:getViewport()
      local targetScaleX = (targetBounds.w and targetBounds.w > 0) and ((target.colW or 0) / targetBounds.w) or 1
      local targetScaleY = (targetBounds.h and targetBounds.h > 0) and ((target.colH or 0) / targetBounds.h) or 1
      local targetFacing = target.facing or 1
      local threshold = 0.05
      local innerInsetX = 0
      local innerInsetY = 0
      if p.asset == 'PierceProjectile' then
        innerInsetX = math.max(1, (projBounds.w or 1) * 0.22)
        innerInsetY = math.max(1, (projBounds.h or 1) * 0.30)
      end

      local ix1 = math.floor(math.max(p.colX or 0, target.colX))
      local iy1 = math.floor(math.max(p.colY or 0, target.colY))
      local ix2 = math.ceil(math.min((p.colX or 0) + (p.colW or 0), target.colX + target.colW))
      local iy2 = math.ceil(math.min((p.colY or 0) + (p.colH or 0), target.colY + target.colH))

      if p.asset == 'ElfKnightSword' then
        local ox = (projBounds.x or 0) + (projBounds.w or 1) * 0.5
        local oy = (projBounds.y or 0) + (projBounds.h or 1) * 0.5
        local rot = p.rot or 0
        local cosR = math.cos(rot)
        local sinR = math.sin(rot)
        for iy = iy1, iy2 do
          for ix = ix1, ix2 do
            local wx = ix + 0.5
            local wy = iy + 0.5
            local dx = wx - (p.x or 0)
            local dy = wy - (p.y or 0)
            local plx = ox + (cosR * dx + sinR * dy) / math.max(1e-9, pScale)
            local ply = oy + (-sinR * dx + cosR * dy) / math.max(1e-9, pScale)
            if plx >= (projBounds.x or 0) and ply >= (projBounds.y or 0)
                and plx < (projBounds.x or 0) + (projBounds.w or 1)
                and ply < (projBounds.y or 0) + (projBounds.h or 1) then
              local ptx = math.floor(projQx + plx)
              local pty = math.floor(projQy + ply)
              local _, _, _, pa = arr.imageData:getPixel(ptx, pty)
              if pa and pa > threshold then
                local tlx = (wx - target.colX) / math.max(1e-9, targetScaleX)
                local tly = (wy - target.colY) / math.max(1e-9, targetScaleY)
                if tlx >= 0 and tly >= 0 and tlx < (targetBounds.w or 1) and tly < (targetBounds.h or 1) then
                  local sampleX = tlx
                  if targetFacing < 0 then
                    sampleX = (targetBounds.w or 1) - 1 - tlx
                  end
                  local ttx = math.floor(targetQx + (targetBounds.x or 0) + sampleX + 0.0)
                  local tty = math.floor(targetQy + (targetBounds.y or 0) + tly + 0.0)
                  local _, _, _, ta = targetUnit.imageData:getPixel(ttx, tty)
                  if ta and ta > threshold then
                    return true
                  end
                end
              end
            end
          end
        end
        return false
      end

      for iy = iy1, iy2 do
        for ix = ix1, ix2 do
          local plx = (ix - (p.colX or 0)) / math.max(1e-9, pScale)
          local ply = (iy - (p.colY or 0)) / math.max(1e-9, pScale)
          if plx >= 0 and ply >= 0 and plx < (projBounds.w or 1) and ply < (projBounds.h or 1) then
            if not (plx < innerInsetX or plx >= ((projBounds.w or 1) - innerInsetX) or ply < innerInsetY or ply >= ((projBounds.h or 1) - innerInsetY)) then
              local ptx = math.floor(projQx + (projBounds.x or 0) + plx + 0.0)
              local pty = math.floor(projQy + (projBounds.y or 0) + ply + 0.0)
              local _, _, _, pa = arr.imageData:getPixel(ptx, pty)
              if pa and pa > threshold then
                local tlx = (ix - target.colX) / math.max(1e-9, targetScaleX)
                local tly = (iy - target.colY) / math.max(1e-9, targetScaleY)
                if tlx >= 0 and tly >= 0 and tlx < (targetBounds.w or 1) and tly < (targetBounds.h or 1) then
                  local sampleX = tlx
                  if targetFacing < 0 then
                    sampleX = (targetBounds.w or 1) - 1 - tlx
                  end
                  local ttx = math.floor(targetQx + (targetBounds.x or 0) + sampleX + 0.0)
                  local tty = math.floor(targetQy + (targetBounds.y or 0) + tly + 0.0)
                  local _, _, _, ta = targetUnit.imageData:getPixel(ttx, tty)
                  if ta and ta > threshold then
                    return true
                  end
                end
              end
            end
          end
        end
      end

      return false
    end

    local function spawnMeleePierceProjectile(source, target, amount, kb)
      if not (source and target and source.imprints) then return end
      if source.isUndyingSoul or not hasImprintId(source, 'pierce') then return end
      local maxPierceTargets = getPierceParams(source)
      if maxPierceTargets <= 0 then return end

      local sx, sy = getEntityCenter(source)
      local tx, ty = getEntityCenter(target)
      local dx = tx - sx
      local dy = (ty - sy) * 0.22
      local dist = math.sqrt(dx * dx + dy * dy)
      local nx, ny
      if dist > 1e-5 then
        nx, ny = dx / dist, dy / dist
      else
        local dir = source._attackFacing or source.facing or 1
        nx, ny = (dir >= 0) and 1 or -1, 0
      end

      local distStat = tonumber(source.distance or (source.stats and source.stats.distance) or 50) or 50
      local startPush = math.max(10, math.floor(((target.colW or enemySize or 32) * 0.55) + 0.5))
      local remainingDist = math.max(4, distStat - dist)
      local travelDist = math.min(math.max(4, remainingDist), math.max(8, distStat * 0.30))
      local startX = tx + nx * startPush
      local startY = ty + ny * startPush

      spawnArrow(startX, startY, startX + nx * travelDist, startY + ny * travelDist, amount, 2, 'PierceProjectile', {
        owner = source,
        side = source.side or 'ally',
        knockback = kb,
        pierce = { additionalHits = maxPierceTargets, _primaryHitDone = true },
        hitTargets = { [target] = true },
        animFrames = 2,
        maxTravel = travelDist,
      })
    end

    local function updateAllySkill(a, dt)
      if not a then return end
      if not a.skill then return end
      local s = a.skill
      local function isOffensiveSkill(kind)
        return not (
          kind == 'ShieldWall'
          or kind == 'CounterStance'
          or kind == 'GuardianChallenge'
          or kind == 'IronwallChallenge'
          or kind == 'IronFormation'
          or kind == 'HolyWardAura'
          or kind == 'SacredMend'
          or kind == 'HealingField'
          or kind == 'HealingSanctuary'
          or kind == 'BattleCry'
          or kind == 'SpiritBlessing'
          or kind == 'WindSprint'
        )
      end
      local function nearestSkillEnemy(range)
        local ax, ay = a.x or 0, a.y or 0
        local best, bestD2 = nil, math.huge
        local limit = tonumber(range or s.range or s.radius or a.distance or 160) or 160
        limit = math.max(limit, tonumber(a.distance or 0) or 0, 48)
        local limit2 = limit * limit
        for _, e in ipairs(self.enemies or {}) do
          if isNumericallyAlive(e, a, self) then
            local dx = (e.x or 0) - ax
            local dy = (e.y or 0) - ay
            local d2 = dx * dx + dy * dy
            if d2 <= limit2 and d2 < bestD2 then
              best, bestD2 = e, d2
            end
          end
        end
        return best
      end
      local function faceSkillTarget(target)
        target = (target and isNumericallyAlive(target, a, self)) and target or nil
        target = target or nearestSkillEnemy()
        if not target then return false end
        local dir = ((target.x or 0) >= (a.x or 0)) and 1 or -1
        a._attackFacing = dir
        a.facing = dir
        return true
      end
      if isOffensiveSkill(s.kind)
          and (s.state == 'active'
            or s.state == 'casting'
            or s.state == 'precast'
            or s.ready == true
            or ((tonumber(s.cd or 0) or 0) > 0 and (tonumber(s.cdT or 0) or 0) >= (tonumber(s.cd or 0) or 0))) then
        local target = s.targetRef or s.target or a._skillTarget or a.target
        if a._pendingCleaveBurst and a._pendingCleaveBurst.targets then target = a._pendingCleaveBurst.targets[1] or target end
        if a._pendingAssaultGuard then target = a._pendingAssaultGuard.target or target end
        if a._pendingGuardThrust then target = a._pendingGuardThrust.target or target end
        if a._pendingDuelistHit then target = a._pendingDuelistHit.target or target end
        faceSkillTarget(target)
      end
      -- Sandbox: force skill to fire once — must happen BEFORE rank check to bypass it
      local isForcedFire = s._forceFireOnce
      if isForcedFire then
        s._forceFireOnce = nil
        s._initDelayApplied = true -- skip random delay
        if s.state then
          s.state = nil; s.active = false; s.activeT = 0
        end
        s.cdT = s.cd or 2.0
      end
      -- Normal rank gate: skip for forced fire
      if not isForcedFire and (a.rank or 1) < (tonumber(s.minRank or 3) or 3) then return end
      -- First-activation random delay: inject once per skill instance.
      -- Attack skills: 0~2s extra delay; Defense skills: 1~3s extra delay.
      if not s._initDelayApplied then
        s._initDelayApplied = true
        local isDefense = (s.kind == 'ShieldWall' or s.kind == 'CounterStance'
          or s.kind == 'HolyWardAura' or s.kind == 'SacredMend'
          or s.kind == 'IronFormation' or s.kind == 'WindSprint'
          or s.kind == 'SpiritBlessing')
        local delay
        if isDefense then
          delay = 1.0 + love.math.random() * 2.0 -- 1~3초
        else
          delay = love.math.random() * 2.0       -- 0~2초
        end
        -- Subtract delay from cdT so the first trigger is pushed back
        s.cdT = (s.cdT or 0) - delay
      end
      if s.kind == 'ShieldWall' or s.kind == 'CounterStance' then
        -- State machine with pre-cast: cd -> precast (invuln during shield anim loop) -> active (DR) -> cd
        -- Back-compat: collapse item fields into state
        if s.active and not s.state then
          s.state = 'active'
        end
        s.cd = s.cd or 2.0
        s.dur = s.dur or 1.0
        local invulnPrecast = s.invulnerableWhilePrecast ~= false
        local invulnActive = s.invulnerableWhileActive == true
        local suppressWhileActive = s.suppressAttackWhileActive == true
        local activeAnim = s.activeAnim
        s.cdT = s.cdT or 0.0
        -- Advance by state
        if s.state == 'precast' then
          -- During precast, keep invulnerable and play shield animation
          s.preT = (s.preT or 0) + dt
          a.invuln = invulnPrecast
          -- Amplify Shield: grant invuln to allies behind the warrior while precast (count depends on level)
          if invulnPrecast and hasImprintId(a, 'amplify') then
            a._amplifyShieldActive = true
            -- Determine max protected allies from imprint level
            local ampLevel = 1
            local imps = a.imprints or a.imps
            if imps then
              for _, imp in pairs(imps) do
                if imp and imp.id == 'amplify' then
                  ampLevel = tonumber(imp.level) or 1
                  break
                end
              end
            end
            local maxProtected = 2
            if ampLevel >= 5 then
              maxProtected = 4
            elseif ampLevel >= 3 then
              maxProtected = 3
            end
            -- Reset protection flags each frame (allies may move)
            for _, ally in ipairs(self.allies) do
              if ally._amplifyShieldProtected then
                ally._amplifyShieldProtected = nil
              end
            end
            local shieldRadius = 45
            local protected = 0
            for _, ally in ipairs(self.allies) do
              if protected >= maxProtected then break end
              if ally ~= a and ally.alive and not ally.dying then
                local adx = (ally.x or 0) - (a.x or 0)
                local ady = (ally.y or 0) - (a.y or 0)
                -- "Behind" the shield = on the opposite side of where the warrior faces
                if (adx * adx + ady * ady) <= (shieldRadius * shieldRadius)
                    and (adx * (a.facing or 1)) <= 0 then
                  ally._amplifyShieldProtected = true
                  ally.invuln = true
                  protected = protected + 1
                end
              end
            end
          end
          a._suppressAttack = true
          a._casting = true
          -- Force shield animation while precasting
          if activeAnim and a.anim and a.anim.name ~= activeAnim then
            a.anim.name = activeAnim; a.anim.t = 0; a.anim.frame = 1
          end
          local preDur = math.max(0, s.preDur or 0.30)
          if s.preT >= preDur then
            -- End invuln, begin active effect window
            a.invuln = false
            -- Amplify Shield: clear ally protection when precast ends
            if a._amplifyShieldActive then
              a._amplifyShieldActive = false
              for _, ally in ipairs(self.allies) do
                if ally._amplifyShieldProtected then
                  ally._amplifyShieldProtected = nil
                  ally.invuln = false
                end
              end
            end
            s.state = 'active'; s.active = true; s.activeT = 0.0
            if not suppressWhileActive then
              a._casting = false
              a._suppressAttack = false
            end
            -- Leave shield animation immediately so AI can resume normal behavior
            if (not activeAnim) and a.anim and a.anim.name == 'shield' then
              a.anim.name = 'idle'; a.anim.t = 0; a.anim.frame = 1
            end
            -- Allow animation to return to normal (AI will pick idle/walk/attack)
          end
        elseif s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a.invuln = invulnActive
          a._casting = suppressWhileActive
          a._suppressAttack = suppressWhileActive
          if activeAnim and a.anim and a.anim.name ~= activeAnim then
            a.anim.name = activeAnim; a.anim.t = 0; a.anim.frame = 1
          end
          if s.activeT >= (s.dur or 1.0) then
            s.state = nil; s.active = false; s.activeT = 0.0
            -- Resume cooldown after active completes
            s.cdT = 0.0
            a.invuln = false
            a._casting = false
            a._suppressAttack = false
            if activeAnim and a.anim and a.anim.name == activeAnim then
              a.anim.name = 'idle'; a.anim.t = 0; a.anim.frame = 1
            end
          end
        else
          -- Idle: build cooldown
          a.invuln = false
          a._casting = false
          -- Ensure any previous suppression is cleared outside of precast
          if a._suppressAttack then a._suppressAttack = false end
          -- Amplify Shield: safety cleanup if still active
          if a._amplifyShieldActive then
            a._amplifyShieldActive = false
            for _, ally in ipairs(self.allies) do
              if ally._amplifyShieldProtected then
                ally._amplifyShieldProtected = nil
                ally.invuln = false
              end
            end
          end
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 2.0) then
            local canTrigger = true
            if s.requireNearbyEnemy and not isForcedFire then
              canTrigger = false
              local triggerRange = math.max(1,
                (tonumber(a.distance or 50) or 50) + (tonumber(s.triggerRangePadding or 0) or 0))
              local triggerRangeSq = triggerRange * triggerRange
              for _, enemy in ipairs(self.enemies or {}) do
                if enemy and enemy.alive and not enemy.dying then
                  local dx = (enemy.x or 0) - (a.x or 0)
                  local dy = (enemy.y or 0) - (a.y or 0)
                  if (dx * dx + dy * dy) <= triggerRangeSq then
                    canTrigger = true
                    break
                  end
                end
              end
            end
            if canTrigger then
              local preDur = s.preDur
              -- Compute one-loop duration from asset if available
              if preDur == nil then
                local unit = getUnitAssetForAlly(a)
                local animDef = unit and unit.animations and (unit.animations.shield or unit.animations.idle)
                local frames = (animDef and animDef.frames) or 1
                local spd = (animDef and animDef.speed) or 0.12
                preDur = math.max(0.12, frames * spd)
              end
              s.preDur = math.max(0, preDur or 0)
              -- Consume cooldown and apply invuln + play shield animation
              s.cdT = 0.0
              if s.preDur <= 0 then
                s.state = 'active'; s.active = true; s.activeT = 0.0
                if activeAnim and a.anim then
                  a.anim.name = activeAnim; a.anim.t = 0; a.anim.frame = 1
                end
              else
                s.state = 'precast'; s.preT = 0.0
                if activeAnim and a.anim then
                  a.anim.name = activeAnim; a.anim.t = 0; a.anim.frame = 1
                end
              end
            end
          end
        end
        -- Apply DR only for ShieldWall during active window; CounterStance blocks via invuln instead.
        if s.kind == 'ShieldWall' then
          a.selfDR = (s.state == 'active') and 0.40 or 0.0
        else
          a.selfDR = 0.0
        end
      elseif s.kind == 'IronFormation' then
        -- Active: Every cd seconds, gain 1s of 40% DR; if hit during that window, counter for 50% ATK
        s.cd = s.cd or 2.0
        s.dur = s.dur or 1.0
        s.dr = s.dr or 0.40
        s.counterFrac = s.counterFrac or 0.50
        -- Advance cooldown only when not active
        if not s.active then
          s.cdT = (s.cdT or 0.0) + dt
          if (s.cdT or 0.0) >= (s.cd or 2.0) then
            s.active = true; s.activeT = 0.0
            -- VFX: activation cue every activation at sprite center
            local centerX, centerY = computeAllySpriteCenter(a)
            self.vfx = self.vfx or {}
            table.insert(self.vfx, {
              kind = 'iron_on',
              t = 0,
              dur = 0.25,
              cx = centerX,
              cy = centerY,
              r0 = 4,
              r1 = math.floor(allySize * 0.42),
              col = { 0.78, 0.86, 1.00 }
            })
          end
        else
          s.activeT = (s.activeT or 0.0) + dt
          if (s.activeT or 0.0) >= (s.dur or 1.0) then
            s.active = false; s.activeT = 0.0; s.cdT = 0.0
            -- No deactivation ring; circle appears only on the first activation
          end
        end
        if s.active then
          a.selfDR = math.max(a.selfDR or 0, s.dr)
        else
          -- Clear only if no other skill is applying DR this frame
          local keep = false
          if a.skill and a.skill.kind == 'ShieldWall' and a.skill.state == 'active' then keep = true end
          -- IronwallShot removed: no extra DR retention.
          if not keep then a.selfDR = 0.0 end
        end
      elseif s.kind == 'DarkHarvest' then
        if not s.ready then
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 2.0) then s.ready = true end
        end
      elseif s.kind == 'DarkBullet' then
        if not s.ready then
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 3.0) then s.ready = true end
        end
      elseif s.kind == 'CurseOfRot' then
        -- Every cd seconds, apply curse to 1 random enemy for dur seconds
        s.cd = s.cd or 4.0
        s.dur = s.dur or 3.0
        s.cdT = (s.cdT or 0) + dt
        if (s.cdT or 0) >= (s.cd or 4.0) then
          -- Find a target (random alive enemy)
          local targets = {}
          if self.enemies then
            for _, e in ipairs(self.enemies) do
              if e.alive and not e.dying then table.insert(targets, e) end
            end
          end
          if #targets > 0 then
            local target = targets[love.math.random(1, #targets)]
            -- Apply curse
            target.curseOfRot = { dur = s.dur, amp = s.dmgAmp or 0.20 }
            s.cdT = 0.0

            -- Play attack2 animation on Bone Mage
            a._forceAnim = 'attack2'
            a._forceAnimT = 0.8
            if a.anim then
              a.anim.name = 'attack2'
              a.anim.frame = 1
              a.anim.t = 0
            end
          end
        end
      elseif s.kind == 'SanctifiedStrike' then
        -- Every cd seconds, empower next melee attack with a bonus hit equal to ATK*1.5
        s.cd = s.cd or 3.0
        if not s.ready then
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 3.0) then s.ready = true end
        end
      elseif s.kind == 'SpiritBlessing' then
        -- Periodic: every cd seconds (default 4s) apply ATK +30% buff to highest-ATK alive ally for buffDur seconds (default 2s)
        s.cd = s.cd or 4.0
        s.buffDur = s.buffDur or 2.0
        s.atkMul = s.atkMul or 1.30
        s.cdT = (s.cdT or 0) + dt
        -- Maintain active buff
        if s.active then
          s.activeT = (s.activeT or 0) + dt
          local expired = (s.activeT or 0) >= (s.buffDur or 2.0) or (not s.targetRef) or
              (s.targetRef and (not s.targetRef.alive))
          if expired then
            if s.targetRef and s.targetRef._spiritBlessingBaseDmg then
              s.targetRef.dmg = s.targetRef._spiritBlessingBaseDmg
              s.targetRef._spiritBlessingBaseDmg = nil
            end
            if s.targetRef then s.targetRef._spiritBlessingMul = nil end
            s.active = false; s.activeT = 0.0; s.targetRef = nil
          end
        end
        -- Trigger new buff when off cooldown and no active
        if (not s.active) and (s.cdT or 0) >= (s.cd or 4.0) then
          local best, bestAtk = nil, -1
          for _, u in ipairs(self.allies) do
            if u.alive and not u.dying then
              local aVal = u.dmg or 0
              if aVal > bestAtk then
                bestAtk = aVal; best = u
              end
            end
          end
          if best then
            s.targetRef = best
            best._spiritBlessingBaseDmg = best.dmg
            best.dmg = math.max(0, math.floor(best.dmg * (s.atkMul or 1.30) + 0.5))
            best._spiritBlessingMul = s.atkMul or 1.30
            -- Visual effect: Aura similar to Prime Strength
            best._spiritBlessingStart = (love and love.timer and love.timer.getTime()) or 0
            best._spiritBlessingDur = s.buffDur or 2.0

            s.active = true; s.activeT = 0.0
            s.cdT = 0.0

            -- Play attack2 animation on Sage Elf
            a._forceAnim = 'attack2'
            a._forceAnimT = 0.8 -- Lock for approx duration
            if a.anim then
              a.anim.name = 'attack2'
              a.anim.frame = 1
              a.anim.t = 0
            end
            a.shotPending = false -- Cancel any pending attack to avoid stuck state
          end
        end
      elseif s.kind == 'HealingField' then
        s.cd = s.cd or 4.0
        s.dur = s.dur or 3.0
        s.range = s.range or 120
        s.healFrac = s.healFrac or 0.05
        s.maxTargets = s.maxTargets or 2
        s.cyclePause = s.cyclePause or 0.45
        if s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a._casting = true
          a._suppressAttack = true
          a.shotPending = false
          a._healerHoldDone = true
          a._healerHealDone = true
          a._healerHoldT = nil

          local curFrame = 0
          local passedHealFrame = false
          if s._cycleState == 'pause' then
            s._pauseT = math.max(0, (s._pauseT or 0) - dt)
            if a.anim and a.anim.name ~= 'idle' then
              a.anim.name = 'idle'; a.anim.frame = 1; a.anim.t = 0
            end
            if (s._pauseT or 0) <= 0 then
              s._pauseT = nil
              s._cycleState = 'cast'
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
                a.anim._desynced = true
              end
              s._lastHealFrame = 0
            end
          else
            s._cycleState = 'cast'
            if a.anim and a.anim.name ~= 'attack2' then
              a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
              a.anim._desynced = true
              s._lastHealFrame = 0
            end

            curFrame = a.anim and a.anim.frame or 0
            passedHealFrame = curFrame >= 5 and (s._lastHealFrame or 0) < 5
          end

          if passedHealFrame and not s.fixedRings then
            local initCandidates = {}
            local rangeSq = (s.range or 70) * (s.range or 70)
            for _, ally in ipairs(self.allies or {}) do
              if ally ~= a and ally and ally.alive and not ally.dying then
                local dx = (ally.x or 0) - (a.x or 0)
                local dy = (ally.y or 0) - (a.y or 0)
                if (dx * dx + dy * dy) <= rangeSq then
                  local maxhp = math.max(1, ally.maxhp or ally.hp or 1)
                  initCandidates[#initCandidates + 1] = { unit = ally, frac = (ally.hp or maxhp) / maxhp }
                end
              end
            end
            table.sort(initCandidates, function(c1, c2) return c1.frac < c2.frac end)
            s.fixedRings = {}
            for i = 1, math.min(s.maxTargets or 2, #initCandidates) do
              local u = initCandidates[i].unit
              s.fixedRings[i] = { x = u.x or 0, y = u.y or 0, t = 0, dur = s.dur or 3.0 }
            end
          end

          if passedHealFrame and s.fixedRings and #s.fixedRings > 0 then
            local healed = {}
            local healedCount = 0
            local ringRadius = 32
            for _, ring in ipairs(s.fixedRings or {}) do
              if healedCount >= (s.maxTargets or 2) then break end
              local best, bestFrac = nil, math.huge
              for _, ally in ipairs(self.allies or {}) do
                if ally ~= a and ally and ally.alive and not ally.dying and not healed[ally] then
                  local dx = (ally.x or 0) - ring.x
                  local dy = (ally.y or 0) - ring.y
                  if (dx * dx + dy * dy) <= (ringRadius * ringRadius) then
                    local maxhp = math.max(1, ally.maxhp or ally.hp or 1)
                    local frac = (ally.hp or maxhp) / maxhp
                    if frac < bestFrac then
                      bestFrac = frac
                      best = ally
                    end
                  end
                end
              end
              if best then
                healed[best] = true
                healedCount = healedCount + 1
                local maxhp = math.max(1, best.maxhp or best.hp or 1)
                local heal = math.max(1, math.floor(maxhp * (s.healFrac or 0.05) + 0.5))
                best.hp = math.min(best.maxhp or best.hp or 0, (best.hp or 0) + heal)
                best.hpbarShowT = math.max(best.hpbarShowT or 0, 1.0)
                if self.vfxList then
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = 0,
                    dur = 0.8,
                    scale = 3.2,
                    color = { 0.2, 0.9, 0.4 },
                    drift = 18
                  })
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = -0.15,
                    dur = 0.7,
                    scale = 2.4,
                    color = { 0.3, 0.95, 0.5 },
                    drift = 12,
                    offsetY = 4,
                    offsetX = 8
                  })
                end
              end
            end
          end
          s._lastHealFrame = curFrame

          for _, ring in ipairs(s.fixedRings or {}) do
            ring.t = (ring.t or 0) + dt
          end
          a._healingRings = s.fixedRings

          if (s.activeT or 0) >= (s.dur or 3.0) then
            s.state = nil
            s.active = false
            s.activeT = 0.0
            s.cdT = 0.0
            s.fixedRings = nil
            s._cycleState = nil
            s._pauseT = nil
            s._lastHealFrame = nil
            a._casting = false
            a._suppressAttack = false
            a._healerHoldDone = nil
            a._healerHealDone = nil
            a._healerHoldT = nil
            a._healingRings = nil
          end
        else
          a._casting = false
          a._suppressAttack = false
          s.fixedRings = nil
          s._cycleState = nil
          s._pauseT = nil
          s._lastHealFrame = nil
          a._healingRings = nil
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 4.0) then
            local hasTargets = false
            local checkRangeSq = (s.range or 70) * (s.range or 70)
            for _, ally in ipairs(self.allies or {}) do
              if ally ~= a and ally and ally.alive and not ally.dying then
                local dx = (ally.x or 0) - (a.x or 0)
                local dy = (ally.y or 0) - (a.y or 0)
                if (dx * dx + dy * dy) <= checkRangeSq then
                  hasTargets = true; break
                end
              end
            end
            if hasTargets then
              s.cdT = 0.0
              s.state = 'active'
              s.active = true
              s.activeT = 0.0
              s._cycleState = 'cast'
              s._pauseT = nil
              s._lastHealFrame = 0
              a._casting = true
              a._suppressAttack = true
              a.shotPending = false
              a._healerHoldDone = true
              a._healerHealDone = true
              a._healerHoldT = nil
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
                a.anim._desynced = true
              end
            else
              s.cdT = s.cd or 4.0
            end
          end
        end
      elseif s.kind == 'HealingSanctuary' then
        s.cd = s.cd or 4.0
        s.dur = s.dur or 3.0
        s.range = s.range or 120
        s.healFrac = s.healFrac or 0.07
        s.maxTargets = s.maxTargets or 3
        s.cyclePause = s.cyclePause or 0.45
        local _sanctuaryHealFrame = 4
        if s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a._casting = true
          a._suppressAttack = true
          a.shotPending = false
          a._healerHoldDone = true
          a._healerHealDone = true
          a._healerHoldT = nil

          local curFrame = 0
          local passedHealFrame = false
          if s._cycleState == 'pause' then
            s._pauseT = math.max(0, (s._pauseT or 0) - dt)
            if a.anim and a.anim.name ~= 'idle' then
              a.anim.name = 'idle'; a.anim.frame = 1; a.anim.t = 0
            end
            if (s._pauseT or 0) <= 0 then
              s._pauseT = nil
              s._cycleState = 'cast'
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
                a.anim._desynced = true
              end
              s._lastHealFrame = 0
            end
          else
            s._cycleState = 'cast'
            if a.anim and a.anim.name ~= 'attack2' then
              a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
              a.anim._desynced = true
              s._lastHealFrame = 0
            end

            curFrame = a.anim and a.anim.frame or 0
            passedHealFrame = curFrame >= _sanctuaryHealFrame and (s._lastHealFrame or 0) < _sanctuaryHealFrame
          end

          if passedHealFrame and not s.fixedRings then
            local initCandidates = {}
            local rangeSq = (s.range or 70) * (s.range or 70)
            for _, ally in ipairs(self.allies or {}) do
              if ally ~= a and ally and ally.alive and not ally.dying then
                local dx = (ally.x or 0) - (a.x or 0)
                local dy = (ally.y or 0) - (a.y or 0)
                if (dx * dx + dy * dy) <= rangeSq then
                  local maxhp = math.max(1, ally.maxhp or ally.hp or 1)
                  initCandidates[#initCandidates + 1] = { unit = ally, frac = (ally.hp or maxhp) / maxhp }
                end
              end
            end
            table.sort(initCandidates, function(c1, c2) return c1.frac < c2.frac end)
            s.fixedRings = {}
            for i = 1, math.min(s.maxTargets or 3, #initCandidates) do
              local u = initCandidates[i].unit
              s.fixedRings[i] = { x = u.x or 0, y = u.y or 0, t = 0, dur = s.dur or 3.0, kind = 'HealingSanctuary' }
            end
          end

          if passedHealFrame and s.fixedRings and #s.fixedRings > 0 then
            local healed = {}
            local healedCount = 0
            local ringRadius = 32
            for _, ring in ipairs(s.fixedRings or {}) do
              if healedCount >= (s.maxTargets or 3) then break end
              local best, bestFrac = nil, math.huge
              for _, ally in ipairs(self.allies or {}) do
                if ally ~= a and ally and ally.alive and not ally.dying and not healed[ally] then
                  local dx = (ally.x or 0) - ring.x
                  local dy = (ally.y or 0) - ring.y
                  if (dx * dx + dy * dy) <= (ringRadius * ringRadius) then
                    local maxhp = math.max(1, ally.maxhp or ally.hp or 1)
                    local frac = (ally.hp or maxhp) / maxhp
                    if frac < bestFrac then
                      bestFrac = frac
                      best = ally
                    end
                  end
                end
              end
              if best then
                healed[best] = true
                healedCount = healedCount + 1
                local maxhp = math.max(1, best.maxhp or best.hp or 1)
                local heal = math.max(1, math.floor(maxhp * (s.healFrac or 0.07) + 0.5))
                best.hp = math.min(best.maxhp or best.hp or 0, (best.hp or 0) + heal)
                best.hpbarShowT = math.max(best.hpbarShowT or 0, 1.0)
                if self.vfxList then
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = 0,
                    dur = 0.9,
                    scale = 4.0,
                    color = { 0.9, 0.85, 0.3 },
                    drift = 24
                  })
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = -0.15,
                    dur = 0.8,
                    scale = 3.0,
                    color = { 1.0, 0.95, 0.5 },
                    drift = 16,
                    offsetY = 4,
                    offsetX = 8
                  })
                end
              end
            end
          end
          s._lastHealFrame = curFrame

          for _, ring in ipairs(s.fixedRings or {}) do
            ring.t = (ring.t or 0) + dt
          end
          a._healingRings = s.fixedRings

          if (s.activeT or 0) >= (s.dur or 3.0) then
            s.state = nil
            s.active = false
            s.activeT = 0.0
            s.cdT = 0.0
            s.fixedRings = nil
            s._cycleState = nil
            s._pauseT = nil
            s._lastHealFrame = nil
            a._casting = false
            a._suppressAttack = false
            a._healerHoldDone = nil
            a._healerHealDone = nil
            a._healerHoldT = nil
            a._healingRings = nil
          end
        else
          a._casting = false
          a._suppressAttack = false
          s.fixedRings = nil
          s._cycleState = nil
          s._pauseT = nil
          s._lastHealFrame = nil
          a._healingRings = nil
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 4.0) then
            local hasTargets = false
            local checkRangeSq = (s.range or 70) * (s.range or 70)
            for _, ally in ipairs(self.allies or {}) do
              if ally ~= a and ally and ally.alive and not ally.dying then
                local dx = (ally.x or 0) - (a.x or 0)
                local dy = (ally.y or 0) - (a.y or 0)
                if (dx * dx + dy * dy) <= checkRangeSq then
                  hasTargets = true; break
                end
              end
            end
            if hasTargets then
              s.cdT = 0.0
              s.state = 'active'
              s.active = true
              s.activeT = 0.0
              s._cycleState = 'cast'
              s._pauseT = nil
              s._lastHealFrame = 0
              a._casting = true
              a._suppressAttack = true
              a.shotPending = false
              a._healerHoldDone = true
              a._healerHealDone = true
              a._healerHoldT = nil
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
                a.anim._desynced = true
              end
            else
              s.cdT = s.cd or 4.0
            end
          end
        end
      elseif s.kind == 'AbyssThrust' then
        -- Every cd seconds, next melee attack heals for a fraction of damage dealt
        s.cd = s.cd or 3.0
        if not s.ready then
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 3.0) then s.ready = true end
        end
      elseif s.kind == 'DownStrike' then
        -- Every s.cd seconds, replace the next basic attack with the DownStrike slam
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
            -- coolTicks was already reset when the skill fired (same moment as basic attack) — no extra reset needed
          end
        else
          -- Accumulate CD; mark ready once expired (stop accumulating when ready)
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          -- Only fire when the basic attack cycle naturally expires — skill replaces that attack
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 50) -- same as basic attack range
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingDownStrike = { dmgMul = s.dmgMul or 1.40, maxTargets = s.maxTargets or 1 }
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              -- Reset coolTicks immediately, same as when a basic attack fires — no extra delay after animation
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'ImpactStrike' then
        -- Every s.cd seconds, replace the next basic attack with the ImpactStrike slam + knockback
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingImpactStrike = { dmgMul = s.dmgMul or 1.70, maxTargets = s.maxTargets or 1 }
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'BleedingStrike' then
        -- Every s.cd seconds, replace the next basic attack with a slash that applies bleed DoT
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingBleedingStrike = {
                hitDmgMul          = s.hitDmgMul or 0.50,
                bleedDmgMulPerTick = s.bleedDmgMulPerTick or 0.10,
                bleedDur           = s.bleedDur or 3.0,
                bleedTickInterval  = s.bleedTickInterval or 0.5,
                maxTargets         = s.maxTargets or 1,
              }
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'SavageSlash' then
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingSavageSlash = {
                hitDmgMul          = s.hitDmgMul or 1.30,
                hitDmgMulBleeding  = s.hitDmgMulBleeding or 1.70,
                bleedDmgMulPerTick = s.bleedDmgMulPerTick or 0.15,
                bleedDur           = s.bleedDur or 3.0,
                bleedTickInterval  = s.bleedTickInterval or 0.5,
                maxTargets         = s.maxTargets or 1,
              }
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'GroundSlam' then
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'jump' and a.anim.frame >= 3 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'jump')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingGroundSlam = {
                status = 'queued',
                dmgMul = s.dmgMul or 0.60,
                maxTargets = s.maxTargets or 2,
                range = a.distance or 55,
              }
              if a.anim then
                a.anim.name = 'jump'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'CrushingSlam' then
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'jump' and a.anim.frame >= 3 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'jump')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingCrushingSlam = {
                status = 'queued',
                dmgMul = s.dmgMul or 0.70,
                maxTargets = s.maxTargets or 2,
                range = a.distance or 55,
                stunDur = s.stunDur or 0.5,
              }
              if a.anim then
                a.anim.name = 'jump'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'EarthCrush' then
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a._forceAnim = 'attack2'
          a._forceAnimT = 0.1
          if a.anim and a.anim.name ~= 'attack2' then
            a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
          end
          a._casting = true
          a._suppressAttack = true
          if s.activeT >= (s.dur or 0.7) then
            s.state = nil
            s.activeT = 0.0
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 55)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              s.activeT = 0.0
              s.dur = 0.7
              a._pendingEarthCrush = {
                status = 'queued',
                dmgMul = s.dmgMul or 1.60,
                maxTargets = s.maxTargets or 2,
                range = a.distance or 55,
              }
              a._forceAnim = 'attack2'
              a._forceAnimT = 0.7
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'SacredMend' then
        s.t = (s.t or 0) + dt
        local iv = s.interval or 1.0
        while (s.t or 0) >= iv do
          s.t = s.t - iv
          -- Find lowest HP fraction ally within range (including self), alive and not dying
          local best, bestFrac
          local r = s.range or 120
          local r2 = r * r
          for _, b in ipairs(self.allies) do
            if b and b.alive and not b.dying then
              local dx, dy = (b.x - a.x), (b.y - a.y)
              if (dx * dx + dy * dy) <= r2 then
                local maxhp = math.max(1, b.maxhp or b.hp or 1)
                local frac = (b.hp or maxhp) / maxhp
                if (best == nil) or (frac < bestFrac) then
                  best, bestFrac = b, frac
                end
              end
            end
          end
          if best then
            local palMax = math.max(1, a.maxhp or a.hp or 1)
            local heal = math.max(0, math.floor(palMax * (s.healFracOfPalMax or 0.02) + 0.5))
            best.hp = math.min(best.maxhp or best.hp or 0, (best.hp or 0) + heal)
            -- Show HP bar on heal for player feedback
            best.hpbarShowT = math.max(best.hpbarShowT or 0, 1.0)
            -- Trigger/refresh heal VFX (tiny plus only; HP bar glint removed)
            local rng = (love and love.math and love.math.random) or math.random
            -- Plus pop: slight vertical drift variance, soft refresh
            local pp = best.healPlus
            local baseDurPlus = 0.18
            local jitterPlus = ((rng() or 0.5) - 0.5) * 0.08           -- ±0.04s
            local durPlus = baseDurPlus + jitterPlus
            local driftPx = 2 + math.floor(((rng() or 0.5) * 2) + 0.5) -- 2..3 px
            if pp then
              pp.t = math.max(0, (pp.t or 0) - 0.04)
              pp.dur = math.min(0.28, math.max(pp.dur or 0.0, durPlus))
              pp.drift = pp.drift or driftPx
            else
              best.healPlus = { t = 0.0, dur = durPlus, drift = driftPx }
            end
          end
        end
      elseif s.kind == 'IroncladBreakthrough' then
        -- Active: Every 4s, next attack deals 180% ATK
        s.cd = s.cd or 4.0
        if not s.ready then
          s.cdT = (s.cdT or 0) + dt
          if (s.cdT or 0) >= (s.cd or 4.0) then s.ready = true end
        end
      elseif s.kind == 'CleaveBurst' then
        -- Active: Every 4s, deal 180% ATK to max 3 enemies
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          -- While active, force animation and stop movement
          s.activeT = (s.activeT or 0) + dt
          a._forceAnim = 'attack'
          a._forceAnimT = 0.1 -- Keep refreshing it
          if a.anim and a.anim.name ~= 'attack' then
            a.anim.name = 'attack'
            a.anim.frame = 1
            a.anim.t = 0
          end
          a._casting = true        -- Stops movement
          a._suppressAttack = true -- Stops other attacks

          if s.activeT >= (s.dur or 0.6) then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            -- Require nearby enemies: melee-trigger only (no ranged auto-cast)
            local meleeRange = math.max(30, math.floor((a.distance or 50) + 0.5))
            -- Find targets in a forward cone AoE for reliable multi-hit
            local targets = {}
            local coneRadius = math.min(s.radius or 140, meleeRange + 20) -- px; clamp near melee
            local coneHalfAngle = (s.halfAngle or (math.pi * 0.35))       -- ~63°
            local ax, ay = a.x or 0, a.y or 0
            local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
            local anyClose = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist2 = dx * dx + dy * dy
                if dist2 <= (coneRadius * coneRadius) then
                  -- Forward check: allies face right, require dx >= 0
                  if (dx * faceSign) >= -4 then
                    -- Angle check against forward (1,0)
                    local len = math.sqrt(dist2)
                    local nx = (len > 1e-5) and ((dx * faceSign) / len) or 1.0
                    local ny = (len > 1e-5) and (dy / len) or 0.0
                    local ang = math.acos(math.max(-1, math.min(1, nx))) -- angle from +X
                    if ang <= coneHalfAngle then
                      table.insert(targets, e)
                      if dist2 <= (meleeRange * meleeRange) then anyClose = true end
                    end
                  end
                end
              end
            end
            -- If no enemy is within melee range, do not trigger the skill
            if not anyClose or #targets == 0 then
              -- Keep counting cooldown but don't enter active state
            else
              -- Trigger Skill
              s.state = 'active'
              s.activeT = 0.0
              s.dur = 0.6 -- Animation duration

              -- Store pending info for delayed hit at frame 7
              a._pendingCleaveBurst = {
                targets = targets,
                dmgMul = s.dmgMul or 1.80,
                maxTargets = s.maxTargets or 3,
                radius = coneRadius,
                halfAngle = coneHalfAngle
              }

              -- Initial animation set
              a._forceAnim = 'attack'
              a._forceAnimT = 0.6
              if a.anim then
                a.anim.name = 'attack'
                a.anim.frame = 1
                a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'ArcaneOrb' then
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          a.speed = 0 -- Ultimate move lock
          local animDone = (a.anim and a.anim.name == 'attack3' and a.anim.frame >= 8) or
              (a.anim and a.anim.name ~= 'attack3')
          if animDone then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
            if a._origSpeed then
              a.speed = a._origSpeed; a._origSpeed = nil
            end
          end
        else
          if (s.cdT or 0) >= s.cd then
            local ax, ay = a.x or 0, a.y or 0
            local bestTarget
            local bestDist = 99999
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist <= 300 and dist < bestDist then -- Medium range
                  bestDist = dist
                  bestTarget = e
                end
              end
            end

            if bestTarget then
              s.state = 'active'
              a._pendingArcaneOrb = {
                status = 'queued',
                dmgMul = s.dmgMul or 1.10,
                maxTargets = s.maxTargets or 3,
                target = bestTarget,
                t = 0,
              }
              a._forceAnim = 'attack3'
              a._forceAnimT = 0.8
              a.vx = 0
              a.vy = 0
              a._origSpeed = a.speed or 30
              a.speed = 0 -- Ultimate move lock
              if a.anim then
                a.anim.name = 'attack3'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'ArcaneCore' then
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          a.speed = 0 -- Move lock
          local animDone = (a.anim and a.anim.name == 'attack2' and a.anim.frame >= 9) or
              (a.anim and a.anim.name ~= 'attack2') or (a.anim and a.anim.name ~= 'attack2')
          if animDone then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
            if a._origSpeed then
              a.speed = a._origSpeed; a._origSpeed = nil
            end
          end
        else
          if (s.cdT or 0) >= s.cd then
            local ax, ay = a.x or 0, a.y or 0
            local bestTarget
            local bestDist = 99999
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist = math.sqrt(dx * dx + dy * dy)
                local atkRange = a.distance or 50
                if dist <= atkRange and dist < bestDist then
                  bestDist = dist
                  bestTarget = e
                end
              end
            end

            if bestTarget then
              s.state = 'active'
              a._pendingArcaneCore = {
                status = 'queued',
                dmgMul = s.dmgMul or 0.40,
                maxTargets = s.maxTargets or 3,
                target = bestTarget,
                t = 0,
              }
              a._forceAnim = 'attack2'
              a._forceAnimT = 0.8
              a.vx = 0; a.vy = 0
              a._origSpeed = a.speed or 30
              a.speed = 0
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'BladeWave' then
        -- Active: Every 4s, deal 120% ATK to up to 2 forward enemies via a blade wave projectile
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          -- Keep the unit locked during the attack animation; do NOT re-force anim every tick
          -- so the animation plays through naturally (non-loop, 5 frames × 0.08s = 0.4s)
          a._casting = true
          a._suppressAttack = true
          -- End the active state once the attack animation finishes (returns to non-attack)
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            -- Find enemies in a forward cone (medium-close range)
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = tonumber(s.radius or 90)
            local coneHalfAngle = math.pi * 0.30
            local meleeRange = math.max(30, math.floor((a.distance or 50) + 0.5))
            local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
            local targets = {}
            local anyClose = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist2 = dx * dx + dy * dy
                if dist2 <= (coneRadius * coneRadius) then
                  if (dx * faceSign) >= -8 then
                    local elen = math.sqrt(dist2)
                    local nx = (elen > 1e-5) and ((dx * faceSign) / elen) or 1.0
                    local ang = math.acos(math.max(-1, math.min(1, nx)))
                    if ang <= coneHalfAngle then
                      table.insert(targets, e)
                      if dist2 <= (meleeRange * meleeRange) then anyClose = true end
                    end
                  end
                end
              end
            end
            if #targets > 0 then
              s.state = 'active'
              a._pendingBladeWave = {
                dmgMul = s.dmgMul or 1.20,
                maxTargets = s.maxTargets or 2,
              }
              -- Start attack animation from frame 1 (plays once, loop=false)
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'BloodPrice' then
        -- Active: Every 4s, consume 10% HP (tick-feel) and deal 200% ATK to up to 2 forward enemies (no projectile)
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            local ax, ay = a.x or 0, a.y or 0
            local atkRange = math.max(20, tonumber(a.distance or 50) or 50)
            local coneRadius = tonumber(s.radius or 90)
            -- For BloodPrice-like melee strike skills, only allow casting when at least one enemy
            -- is within actual attack range (prevents "air cast" when only far enemies exist).
            coneRadius = math.min(coneRadius, atkRange)
            local coneHalfAngle = math.pi * 0.30
            local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
            local targets = {}
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist2 = dx * dx + dy * dy
                if dist2 <= (coneRadius * coneRadius) and (dx * faceSign) >= -8 then
                  local elen = math.sqrt(dist2)
                  local nx = (elen > 1e-5) and ((dx * faceSign) / elen) or 1.0
                  local ang = math.acos(math.max(-1, math.min(1, nx)))
                  if ang <= coneHalfAngle then
                    table.insert(targets, { e = e, d2 = dist2 })
                  end
                end
              end
            end

            if #targets > 0 then
              table.sort(targets, function(x, y) return (x.d2 or 0) < (y.d2 or 0) end)
              local picked = {}
              local maxTargets = tonumber(s.maxTargets or 2) or 2
              for i = 1, math.min(maxTargets, #targets) do
                table.insert(picked, targets[i].e)
              end

              -- Start cast: HP cost is applied in small ticks for visual feel
              local maxHp = tonumber(a.maxhp or a.maxHp or a.hpMax or a.stats and a.stats.hp or a.hp or 1) or 1
              local costFrac = tonumber(s.hpCostFrac) or 0.10
              local totalCost = maxHp * math.max(0, costFrac)
              a._pendingBloodPrice = {
                t = 0.0,
                dur = tonumber(s.preDur or 0.28) or 0.28,
                ticks = 5,
                tickT = 0.0,
                tickInterval = 0.06,
                costTotal = totalCost,
                costApplied = 0.0,
                dmgMul = tonumber(s.dmgMul or 2.0) or 2.0,
                targets = picked,
                coneRadius = coneRadius,
                coneHalfAngle = coneHalfAngle,
                _damageDone = false,
              }

              s.state = 'active'
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'StormBlade' then
        -- Active: Every 4s, launch a storm blade projectile dealing 180% ATK to up to 3 enemies
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          -- Keep the unit locked; attack animation plays naturally once (5 frames × 0.08s)
          a._casting = true
          a._suppressAttack = true
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            -- Find enemies in a forward cone (medium-close range)
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = tonumber(s.radius or 90)
            local coneHalfAngle = math.pi * 0.30
            local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
            local targets = {}
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                local dist2 = dx * dx + dy * dy
                if dist2 <= (coneRadius * coneRadius) and (dx * faceSign) >= -8 then
                  local elen = math.sqrt(dist2)
                  local nx = (elen > 1e-5) and ((dx * faceSign) / elen) or 1.0
                  local ang = math.acos(math.max(-1, math.min(1, nx)))
                  if ang <= coneHalfAngle then
                    table.insert(targets, e)
                  end
                end
              end
            end
            if #targets > 0 then
              s.state = 'active'
              a._pendingStormBlade = {
                dmgMul = s.dmgMul or 1.80,
                maxTargets = s.maxTargets or 3,
              }
              -- Start attack animation from frame 1 (plays once, loop=false)
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'TwinBolt' then
        -- Passive cooldown: when charged, arm the next natural attack as a Multishot
        s.cd = s.cd or 4.0
        if not a._twinBoltReady then
          s.cdT = math.min((s.cdT or 0) + dt, s.cd or 4.0)
          if (s.cdT or 0) >= (s.cd or 4.0) then
            a._twinBoltReady = { dmgMul = s.dmgMul or 1.10 }
          end
        end
        -- No casting/suppression: normal attacks continue freely; next shot becomes Multishot
      elseif s.kind == 'TripleShot' then
        -- Passive cooldown: when charged, arm the next natural attack as a TripleShot
        s.cd = s.cd or 4.0
        if not a._tripleShotReady then
          s.cdT = math.min((s.cdT or 0) + dt, s.cd or 4.0)
          if (s.cdT or 0) >= (s.cd or 4.0) then
            a._tripleShotReady = { dmgMul = s.dmgMul or 1.20 }
          end
        end
        -- No casting/suppression: normal attacks continue freely; next shot becomes TripleShot
      elseif s.kind == 'PrecisionShot' then
        -- Passive cooldown: when charged, arm the next natural attack as a PrecisionShot
        s.cd = s.cd or 4.0
        if not a._precisionShotReady then
          s.cdT = math.min((s.cdT or 0) + dt, s.cd or 4.0)
          if (s.cdT or 0) >= (s.cd or 4.0) then
            a._precisionShotReady = { dmgMul = s.dmgMul or 1.80 }
          end
        end
        -- No casting/suppression: normal attacks continue freely; next shot becomes PrecisionShot
      elseif s.kind == 'Headshot' then
        -- Passive cooldown: when charged, arm the next natural attack as a Headshot
        s.cd = s.cd or 4.0
        if not a._headshotReady then
          s.cdT = math.min((s.cdT or 0) + dt, s.cd or 4.0)
          if (s.cdT or 0) >= (s.cd or 4.0) then
            a._headshotReady = { dmgMul = s.dmgMul or 2.00, bonusDmgMul = s.bonusDmgMul or 0.50 }
          end
        end
        -- No casting/suppression: normal attacks continue freely; next shot becomes Headshot
      elseif s.kind == 'DarkOrbCrash' then
        -- Active: Every 4s, play attack2; spawn DarkOrbCrash projectile at attack2 frame 6
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a._forceAnim = 'attack2'
          a._forceAnimT = 0.1
          if a.anim and a.anim.name ~= 'attack2' then
            a.anim.name = 'attack2'
            a.anim.frame = 1
            a.anim.t = 0
          end
          a._casting = true
          a._suppressAttack = true
          if s.activeT >= (s.dur or 0.6) then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            -- Acquire single target (nearest enemy)
            local tgt, dist = findNearest(a, self.enemies)
            if tgt and dist <= (s.range or 200) and tgt.alive and not tgt.dying then
              s.state = 'active'
              s.activeT = 0.0
              s.dur = 0.6
              -- Store pending info for delayed projectile spawn gate
              a._pendingDarkOrbCrash = {
                target = tgt,
                dmgMul = s.dmgMul or 1.20,
                maxTargets = s.maxTargets or 3,
                stunDur = s.stunDur or 1.0,
              }
              a._forceAnim = 'attack2'
              a._forceAnimT = 0.6
              if a.anim then
                a.anim.name = 'attack2'
                a.anim.frame = 1
                a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'RootStrike' then
        -- Active: Every 4s, roots emerge from ground at target feet
        -- Trigger: attack2 frame 3
        -- VFX: WoodWardenAttack (11 frames), damage at frame 4
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          s.activeT = (s.activeT or 0) + dt
          a._forceAnim = 'attack2'
          a._forceAnimT = 0.1
          if a.anim and a.anim.name ~= 'attack2' then
            a.anim.name = 'attack2'
            a.anim.frame = 1
            a.anim.t = 0
          end
          a._casting = true
          a._suppressAttack = true

          -- Trigger frame check (frame 3)
          if a.anim and a.anim.frame >= 3 and not s.fired then
            s.fired = true
            -- Find targets
            local targets = {}
            local range = s.range or 150
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = e.x - a.x
                local dy = e.y - a.y
                if dx * dx + dy * dy <= range * range then
                  table.insert(targets, e)
                end
              end
            end
            table.sort(targets, function(a, b) return (a.x or 0) < (b.x or 0) end)
            local maxT = s.maxTargets or 3
            local hitCount = 0
            for i = 1, math.min(#targets, maxT) do
              local t = targets[i]
              -- Spawn root VFX at target feet
              -- VFX handles damage at its own frame 4
              local vfx = {
                x = t.x,
                y = t.y + 34, -- feet position + offset (lower anchor to make roots emerge from ground)
                anim = { name = 'play', frames = 11, speed = 0.12, loop = false, t = 0, frame = 1 },
                stats = { hp = p.hp or 0, atk = p.dmg or 0, aspd = aspd, distance = p.distance or 50, speed = p.speed or 55 },
                scale = 2.0,
                -- Custom logic for delayed damage
                _damagePending = true,
                _damageTarget = t,
                _damageSource = a,
                _damageMul = s.dmgMul or 1.40,
                _damageFrame = 4
              }
              table.insert(self.vfxList, vfx)
              hitCount = hitCount + 1
            end
          end

          if s.activeT >= (s.dur or 0.64) then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
            a._forceAnim = nil
            a._forceAnimT = 0
          end
        else
          if (s.cdT or 0) >= s.cd then
            -- Check if any enemy in range
            local tgt, dist = findNearest(a, self.enemies)
            if tgt and dist <= (s.range or 150) then
              s.state = 'active'
              s.activeT = 0.0
              s.dur = 0.64 -- duration of attack2 animation (8 * 0.08)
              s.fired = false
              a._forceAnim = 'attack2'
              a._forceAnimT = 0.8
              if a.anim then
                a.anim.name = 'attack2'
                a.anim.frame = 1
                a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'HolyHornBash' then
        -- Active: Every 4s, deal 140% ATK to max 2 enemies and knockback; trigger attack2
        s.cd = s.cd or 4.0
        s.cdT = (s.cdT or 0) + dt

        if s.state == 'active' then
          -- While active, force animation and stop movement
          s.activeT = (s.activeT or 0) + dt
          a._forceAnim = 'attack2'
          a._forceAnimT = 0.1 -- Keep refreshing it
          if a.anim and a.anim.name ~= 'attack2' then
            a.anim.name = 'attack2'
            a.anim.frame = 1
            a.anim.t = 0
          end
          a._casting = true        -- Stops movement
          a._suppressAttack = true -- Stops other attacks

          if s.activeT >= (s.dur or 0.6) then
            s.state = nil
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if (s.cdT or 0) >= (s.cd or 4.0) then
            -- Find targets using tight AABB overlap (hit visible sprite)
            local targets = {}
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                -- Use AABB overlap for precise hit detection
                if aabbOverlap(a, e, 0) then
                  table.insert(targets, e)
                end
              end
            end

            if #targets > 0 then
              -- Trigger Skill
              s.state = 'active'
              s.activeT = 0.0
              s.dur = 0.6 -- Animation duration

              -- Apply effects immediately
              table.sort(targets, function(x, y)
                local d1 = (x.x - a.x) ^ 2 + (x.y - a.y) ^ 2
                local d2 = (y.x - a.x) ^ 2 + (y.y - a.y) ^ 2
                return d1 < d2
              end)

              local count = 0
              local maxTargets = 2
              local dmgMul = s.dmgMul or 1.40
              local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
              local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))

              for i = 1, math.min(#targets, maxTargets) do
                local t = targets[i]
                damageEnemy(t, dmg, a)
                -- Knockback: push away from ally
                local kx = (t.x - a.x)
                local ky = (t.y - a.y)
                local len = math.sqrt(kx * kx + ky * ky)
                if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = 1, 0 end

                -- Apply impulse
                t._kb = t._kb or {}
                local force = 300 -- px/sec (Adjusted)
                t._kb.vx = (t._kb.vx or 0) + kx * force
                t._kb.vy = (t._kb.vy or 0) + ky * (force * 0.5)
                t._kb.t = 0.0
                t._kb.dur = 0.4

                count = count + 1
              end

              -- Initial animation set
              a._forceAnim = 'attack2'
              a._forceAnimT = 0.6
              if a.anim then
                a.anim.name = 'attack2'
                a.anim.frame = 1
                a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
            end
          end
        end
      elseif s.kind == 'WindSprint' then
        -- Active: Every 4s, gain +30% ASPD for 3s
        s.cd = s.cd or 4.0
        s.dur = s.dur or 3.0

        if s.active then
          s.activeT = (s.activeT or 0) + dt
          if s.activeT >= s.dur then
            s.active = false
            s.cdT = 0.0
            a._aspdBuff = nil
          else
            a._aspdBuff = s.aspdBonus or 0.30
          end
        else
          s.cdT = (s.cdT or 0) + dt
          if s.cdT >= s.cd then
            s.active = true
            s.activeT = 0.0
          end
        end
      elseif s.kind == 'BlackRain' then
        -- Active: Every cd seconds, play attack3 and at a specific frame spawn visuals; damage applies on impact
        s.cd = s.cd or 2.0
        s.arrows = s.arrows or 3
        s.frac = s.frac or 0.40
        s.cdT = (s.cdT or 0) + dt
        if s.state == 'casting' then
          -- Keep special animation during cast; actual spawn happens in the ally anim step at frame gate
          if a.anim and a.anim.name ~= 'attack3' then
            a.anim.name = 'attack3'; a.anim.t = 0; a.anim.frame = 1
          end
          a._casting = true
        else
          -- Not casting yet: when cooldown filled, begin cast and capture targets
          if (s.cdT or 0) >= (s.cd or 2.0) then
            s.state = 'casting'; s.castT = 0; s.spawned = false
            -- Capture up to s.arrows nearest enemies
            local list = {}
            for _, e in ipairs(self.enemies) do if isNumericallyAlive(e, a, self) then table.insert(list, e) end end
            table.sort(list, function(x, y)
              local dx, dy = (x.x - a.x), (x.y - a.y)
              local d1 = dx * dx + dy * dy
              local ex, ey = (y.x - a.x), (y.y - a.y)
              local d2 = ex * ex + ey * ey
              return d1 < d2
            end)
            s.targets = {}
            for i = 1, math.min(s.arrows or 3, #list) do s.targets[i] = list[i] end
            -- Kick animation immediately
            if a.anim then
              a.anim.name = 'attack3'; a.anim.t = 0; a.anim.frame = 1
            end
            a._suppressAttack = true
          end
        end
      elseif s.kind == 'PreciseMark' then
        -- Every cd seconds, launch a traveling mark from archer to nearest enemy; upon arrival, apply 2s mark
        s.cd = s.cd or 2.0
        s.markDur = s.markDur or 2.0
        s.cdT = (s.cdT or 0) + dt
        if (s.cdT or 0) >= (s.cd or 2.0) then
          s.cdT = 0.0
          -- Find nearest alive enemy
          local t = ({ findNearest(a, self.enemies) })[1]
          if t and t.alive and not t.dying then
            -- Ensure only one mark per archer: clear any existing marks applied by this archer
            for _, e in ipairs(self.enemies) do
              if e.alive and e.preciseMark and e.preciseMark.by == a then
                e.preciseMark = nil
              end
            end
            -- Remove any in-flight travel VFX from this archer before spawning a new one
            do
              local keep = {}
              for _, eff in ipairs(self.vfx or {}) do
                if not (eff.kind == 'precisemark_travel' and eff.by == a) then
                  table.insert(keep, eff)
                end
              end
              self.vfx = keep
            end
            -- Spawn a traveling mark VFX; actual mark applies on arrival
            local tx, ty, fixedS, offsetX, offsetY = computePreciseMarkAnchor(t)
            -- Start from the same origin as the archer's arrow spawn (use unit bounds & current anim)
            local startX, startY
            do
              local unit = getUnitAssetForAlly(a)
              if unit and unit.bounds then
                -- Prefer current animation bounds; fallback to attack, then idle
                local animName = (a.anim and a.anim.name) or 'idle'
                local animBounds = unit.bounds[animName] or unit.bounds.attack or unit.bounds.idle
                if animBounds then
                  local maxFrame = #animBounds
                  -- If we're on attack anim, use that frame; otherwise clamp to current or last
                  local idx
                  if animName == 'attack' and a.anim and a.anim.frame then
                    idx = math.max(1, math.min(a.anim.frame, maxFrame))
                  else
                    idx = math.max(1, math.min((a.anim and a.anim.frame) or maxFrame, maxFrame))
                  end
                  local b = animBounds[idx] or animBounds[maxFrame]
                  local frameW = unit.frameW or 32
                  local frameH = unit.frameH or 32
                  local scale = allySize / (frameW > 0 and frameW or 32)
                  local baseX = (a.x or 0) - allySize / 2
                  local baseY = (a.y or 0) - allySize / 2
                  -- Match arrow release: use right edge for X and ~60% down the box for Y (adjust for flip)
                  local facing = a._attackFacing or a.facing or 1
                  local localX
                  if b then
                    if facing < 0 then
                      localX = frameW - ((b.x or 0) + (b.w or frameW))
                    else
                      localX = (b.x or 0) + (b.w or frameW)
                    end
                  else
                    localX = frameW * ((facing < 0) and 0.25 or 0.75)
                  end
                  local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
                  startX = baseX + localX * scale
                  startY = baseY + localY * scale
                end
              end
              -- Geometric fallback if bounds are missing
              if not startX or not startY then
                local tdx, tdy = (tx - a.x), (ty - a.y)
                local d = math.sqrt(tdx * tdx + tdy * tdy)
                local nx, ny = 1, 0
                if d > 1e-5 then nx, ny = tdx / d, tdy / d end
                startX = a.x + nx * (allyHalf * 0.35)
                startY = a.y + ny * (allyHalf * 0.10)
              end
            end
            table.insert(self.vfx, {
              kind = 'precisemark_travel',
              t = 0.0,
              dur = 0.22,
              sx = startX,
              sy = startY,
              tx = tx,
              ty = ty,
              tw = fixedS,
              th = fixedS,
              target = t,
              by = a,
              markDur = s.markDur or 2.0,
              offsetX = offsetX,
              offsetY = offsetY,
            })
          end
        end
      elseif s.kind == 'BloodSurge' then
        -- Active: drink pre-anim (0.6s), then 3 rapid attacks on nearest enemy over 2s
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._bloodSurgeActive = true
          a._casting = true
          a._suppressAttack = true
          a.vx = 0; a.vy = 0
          -- hits are processed by _pendingBloodSurge loop; end when cleared
          if not a._pendingBloodSurge then
            s.state = nil
            a._bloodSurgeActive = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        elseif s.state == 'pre' then
          -- drinking animation
          a._bloodSurgeActive = true
          a._casting = true
          a._suppressAttack = true
          a.vx = 0; a.vy = 0
          -- Force drink anim every tick (prevents idle/walk override)
          if a.anim and a.anim.name ~= 'drink' then
            a.anim.name = 'drink'; a.anim.frame = 1; a.anim.t = 0
          end
          s._preT = (s._preT or 0) + dt
          local preDur = s.preDuration or 0.6
          if (s._preT or 0) >= preDur then
            s.state = 'active'
            s._preT = 0
            a._pendingBloodSurge = {
              hitsLeft    = s.hitCount or 3,
              hitT        = s.hitInterval or 0.22,
              hitInterval = s.hitInterval or 0.22,
              dmgMul      = s.dmgMul or 0.80,
              maxTargets  = s.maxTargets or 1,
              totalT      = 0,
              dur         = s.duration or 2.0,
            }
            if a.anim then
              a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
            end
          end
        else
          a._bloodSurgeActive = false
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if s.cdT >= s.cd then s.ready = true end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay    = a.x or 0, a.y or 0
            local range     = (a.distance or 55) + (s.triggerRangePadding or 6)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (range * range)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'pre'
              s._preT = 0
              if a.anim then
                a.anim.name = 'drink'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'EmperorsRoar' then
        -- Pre: 포효 roar animation (attack2, ~0.55s), then single 300% ATK strike
        s.cd = s.cd or 5.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 9 and a.anim.t >= 0.06)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone and not a._pendingEmperorsRoar then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        elseif s.state == 'pre' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          s._preT = (s._preT or 0) + dt

          -- Spawn Roar VFX at attack2 animation's 2nd frame
          if a.anim and a.anim.name == 'attack2' and a.anim.frame == 2 and not s._roarVFXSpawned then
            s._roarVFXSpawned = true
            if self.vfx then
              table.insert(self.vfx, {
                kind = 'roar_shockwave',
                x = a.x,
                y = a.y + 9, -- 입 위치에 맞게 더 아래로 조정
                t = 0,
                dur = 0.5,
                radius = 25
              })
            end
            -- Play roar sound if available
            local sfx = self.assets and self.assets.audio and self.assets.audio.roar
            if sfx then love.audio.play(sfx) end
          end

          if (s._preT or 0) >= (s.preDuration or 1.2) then
            s.state = 'active'
            s._preT = 0
            s._roarVFXSpawned = false -- Reset for next cast
            a._pendingEmperorsRoar = { dmgMul = s.dmgMul or 3.0 }
            a._emperorsRoarFollowup = {
              holdDur = 0.14,
              fallDur = 0.16,
              riseDur = 0.08,
              squashDur = 0.06,
              peakY = 10,
              squashX = 0.04,
              squashY = 0.08,
            }
            if a.anim then
              a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
            end
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if s.cdT >= s.cd then s.ready = true end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local range = (a.distance or 55) + (s.triggerRangePadding or 6)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (range * range)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'pre'
              s._preT = 0
              if a.anim then
                a.anim.name = 'attack2'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      elseif s.kind == 'PiercingThrust' then
        -- Active: Every 4s, replace the next basic attack with a piercing thrust
        -- hitting up to 2 forward enemies for 120% ATK
        s.cd = s.cd or 4.0
        if s.state == 'active' then
          a._casting = true
          a._suppressAttack = true
          a.vx = 0
          a.vy = 0
          local animDone = (a.anim and a.anim.name == 'attack' and a.anim.frame >= 5 and a.anim.t >= 0.08)
              or (a.anim and a.anim.name ~= 'attack')
          if animDone then
            s.state = nil
            s.ready = false
            a._casting = false
            a._suppressAttack = false
            s.cdT = 0.0
          end
        else
          if not s.ready then
            s.cdT = (s.cdT or 0) + dt
            if (s.cdT or 0) >= (s.cd or 4.0) then
              s.ready = true
            end
          end
          if s.ready and (a.coolTicks or 1) <= 0 then
            local ax, ay = a.x or 0, a.y or 0
            local coneRadius = (a.distance or 50)
            local hasTarget = false
            for _, e in ipairs(self.enemies) do
              if isNumericallyAlive(e, a, self) then
                local dx = (e.x or 0) - ax
                local dy = (e.y or 0) - ay
                if (dx * dx + dy * dy) <= (coneRadius * coneRadius)
                    and (dx * (((a._attackFacing or a.facing or 1) >= 0) and 1 or -1)) >= -8 then
                  hasTarget = true; break
                end
              end
            end
            if hasTarget then
              s.ready = false
              s.state = 'active'
              a._pendingPiercingThrust = { dmgMul = s.dmgMul or 1.20, maxTargets = s.maxTargets or 2 }
              if a.anim then
                a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
              end
              a._casting = true
              a._suppressAttack = true
              a.coolTicks = a.atkTicks or 48
            end
          end
        end
      end
    end

    -- Imprint: Ruin (섬멸) - 1s tick damage to all enemies based on ATK
    if self.mode == 'battle' and not self.gameOver and self.allies and self.enemies then
      self._ruinTick = (self._ruinTick or 0) + dt
      if self._ruinTick >= 1.0 then
        self._ruinTick = self._ruinTick - 1.0
        for _, a in ipairs(self.allies) do
          if a.alive and not a.dying and a.imprints then
            for _, imp in pairs(a.imprints) do
              if imp.id == 'ruin' then
                local ratio = 0.06
                local def = const.imprint and const.imprint.definitions and const.imprint.definitions.ruin
                if def and def.levels then
                  local lvData = def.levels[math.max(1, math.min(imp.level or 1, #def.levels))]
                  if lvData and lvData.stats then ratio = lvData.stats.dotRatio or 0.06 end
                end
                local dmg = (a.dmg or a.atk or 0) * ratio
                if dmg > 0 then
                  local finalDmg = math.floor(dmg + 0.5)
                  for _, e in ipairs(self.enemies) do
                    if e.alive and not e.dying then
                      damageEnemy(e, finalDmg, a)
                      -- Ensure HP bar is shown for continuous damage per user request
                      e.hpbarShowT = 2.0
                      -- Add visual effect for Annihilation (섬멸) tick
                      if _G.Render2 and _G.Render2.addRuinTickEffect then
                        local tx, ty = computePreciseMarkAnchor(e)
                        _G.Render2.addRuinTickEffect(tx, ty)
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end

    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying then
        local curDt = (timeStopActive and not isTimeless(a)) and 0 or dt
        updateAllySkill(a, curDt)
        a._healerMelee = nil
        a._healerIdle = nil
        if a._suppressAttack == true and not a._pendingPrecisionShot and not a._pendingHeadshot then a._suppressAttack = nil end
      end
    end

    -- Sandbox: non-battle skill fire pass (runs after updateAllySkill is defined)
    if self.sandboxMode and self.mode ~= 'battle' and self.allies then
      for _, a in ipairs(self.allies) do
        if a and a.alive and not a.dying and a.skill and a.skill._forceFireOnce then
          updateAllySkill(a, dt)
        end
      end
    end
    -- Update ally colliders each tick before logic uses positions
    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying then
        -- Advance any positional lerps created at spawn to avoid snaps
        if a._posLerp then
          a._posLerp.t = (a._posLerp.t or 0) + dt
          local u = math.min(1, (a._posLerp.t or 0) / (a._posLerp.dur or 0.12))
          -- ease-out
          local eu = 1 - (1 - u) * (1 - u)
          a.x = a._posLerp.fromX + (a._posLerp.toX - a._posLerp.fromX) * eu
          a.y = a._posLerp.fromY + (a._posLerp.toY - a._posLerp.fromY) * eu
          if u >= 1 - 1e-4 then a._posLerp = nil end
        end
        updateCollider(a, allySize, false)
        -- Tick heal VFX timers (HP bar glint removed)
        if a.healPlus then
          a.healPlus.t = (a.healPlus.t or 0) + dt
          if (a.healPlus.t or 0) >= (a.healPlus.dur or 0.14) then a.healPlus = nil end
        end
        -- Tick Dark Harvest self-glow
        if a.dhGlow then
          a.dhGlow.t = (a.dhGlow.t or 0) + dt
          if (a.dhGlow.t or 0) >= (a.dhGlow.dur or 0.12) then a.dhGlow = nil end
        end
        -- Block indicator timer
        if (a.blockT or 0) > 0 then
          a.blockT = a.blockT - dt
          if a.blockT <= 0 then a.blockT = nil end
        end
        -- Enlarge timer and visual scaling update
        local targetES = 1.0
        if (a.enlargeT or 0) > 0 then
          targetES = 1.4
          a.enlargeT = a.enlargeT - dt
          if a.enlargeT <= 0 then
            a.enlargeT = nil
            -- Remove bonuses
            if a._enlargeAddedHP then
              a.maxhp = math.max(1, (a.maxhp or 0) - a._enlargeAddedHP)
              a.hp = math.min(a.maxhp, math.max(1, (a.hp or 0) - a._enlargeAddedHP))
              a._enlargeAddedHP = nil
            end
            if a._enlargeAddedDmg then
              a.dmg = math.max(0, (a.dmg or 0) - a._enlargeAddedDmg)
              a._enlargeAddedDmg = nil
            end
          end
        end
        -- Smooth visual scaling (interpolating enlargeScale toward targetES)
        a.enlargeScale = a.enlargeScale or 1.0
        if a.enlargeScale < targetES then
          a.enlargeScale = math.min(targetES, a.enlargeScale + dt * 2.0) -- Grow over ~0.2s
        elseif a.enlargeScale > targetES then
          a.enlargeScale = math.max(targetES, a.enlargeScale - dt * 1.5) -- Shrink slightly slower
        end

        -- Tick spawn VFX (3 phases: 0.20 / 0.35 / 0.25)
        if a.spawnVFX then
          local v = a.spawnVFX
          local oldPhase = v.phase or 1
          v.t = (v.t or 0) + dt
          local d1, d2, d3 = (v.dur and v.dur[1]) or 0.20, (v.dur and v.dur[2]) or 0.35, (v.dur and v.dur[3]) or 0.25
          if oldPhase == 1 and v.t >= d1 then
            v.phase = 2; v.t = 0.0
            -- On enter phase 2: spawn highlight (2 frames ~0.07s) and outward dots (3-5)
            v.hl = { t = 0.0, dur = 2 / 30 } -- ~0.066s (2 frames @30fps-equivalent)
            v.p2dots = {}
            local rnd = (love and love.math and love.math.random) or math.random
            local n2 = 3 + (rnd(0, 2) or 0) -- 3..5
            local baseSpeed = math.max(12, math.floor((self.ui and self.ui.scale or 1) * 40 + 0.5))
            for i = 1, n2 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local spd = baseSpeed * (0.8 + (rnd() or 0.4))
              v.p2dots[i] = { x = a.x, y = a.y, vx = spd * math.cos(ang), vy = spd * math.sin(ang), age = 0.0, life = d2 }
            end
          elseif oldPhase == 2 and v.t >= d2 then
            v.phase = 3; v.t = 0.0
            -- On enter phase 3: one tiny ring puff
            v.puff = { t = 0.0, dur = math.max(0.10, math.min(0.25, d3)), r0 = 3, r1 = 6 }
          elseif oldPhase == 3 and v.t >= d3 then
            a.spawnVFX = nil
          end
          -- Advance transient elements
          if v.hl then
            v.hl.t = (v.hl.t or 0) + dt
            if (v.hl.t or 0) >= (v.hl.dur or 0.07) then v.hl = nil end
          end
          if v.p2dots then
            for i = #v.p2dots, 1, -1 do
              local p = v.p2dots[i]
              p.age = (p.age or 0) + dt
              p.x = (p.x or a.x) + (p.vx or 0) * dt
              p.y = (p.y or a.y) + (p.vy or 0) * dt
              if p.age >= (p.life or d2) then table.remove(v.p2dots, i) end
            end
            if #v.p2dots == 0 then v.p2dots = nil end
          end
          if v.puff then
            v.puff.t = (v.puff.t or 0) + dt
            if (v.puff.t or 0) >= (v.puff.dur or 0.20) then v.puff = nil end
          end
        end
      end
    end
    -- Gate ally combat logic during judgement intro lock (movement/AI paused, but spawn ramp & lerp can finish)
    local combatLocked = (self._judgementIntroLockActive == true)
    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying then
        local curDt = (timeStopActive and not isTimeless(a)) and 0 or dt
        local curMdt = (timeStopActive and not isTimeless(a)) and 0 or mdt
        a.spawnT = (a.spawnT or 0) + curDt

        -- Shadow Orc Berserker Periodic Skill
        if (a.kind == 'Orc Berserker' or a.kind == '오크 광전사' or a.skin == 'Orc Berserker') then
          a._berserkCd = (a._berserkCd or 0) + curDt
          if (a._berserkCd >= 5.0) and (not a._berserkPending) then
            a._berserkPending = true
            a._berserkApplied = false
            a._berserkCd = 0
          end
        end

        -- Imprint: Relentless (집요함)
        -- Reset stacks if the unit has not been in an attack animation for resetAfter seconds.
        do
          local hasRelentless = hasImprintId(a, 'relentless')
          if hasRelentless then
            local _, _, resetAfter = getRelentlessParams(a)
            local an = a.anim and a.anim.name
            local inAttackAnim = (type(an) == 'string') and (string.sub(an, 1, 6) == 'attack')
            if inAttackAnim then
              a._relentlessNoAttackAnimT = 0
            else
              a._relentlessNoAttackAnimT = (a._relentlessNoAttackAnimT or 0) + curDt
              if (a._relentlessNoAttackAnimT or 0) >= resetAfter then
                a._relentlessStacks = 0
                a._relentlessASPD = 0
                a._relentlessNoAttackAnimT = 0
              end
            end
          else
            a._relentlessStacks = nil
            a._relentlessASPD = nil
            a._relentlessNoAttackAnimT = nil
          end
        end

        local rampDur = a.spawnRamp or 0.2
        local rampU = math.min(1, (a.spawnT or 0) / rampDur)
        local rampMul = rampU * rampU -- ease-in quad (0->1)
        local oldX, oldY = a.x, a.y

        -- Handle fear status
        if a.fearT and a.fearT > 0 then
          a.fearT = a.fearT - curDt
          if a.fearT <= 0 then a.fearT = nil end
        end

        -- Revival ATK buff timer
        if (a._reviveBuffT or 0) > 0 then
          a._reviveBuffT = a._reviveBuffT - curDt
          if a._reviveBuffT <= 0 then
            a._reviveBuffT = nil
            if a._reviveAtkAdd then
              a.dmg = math.max(0, a.dmg - a._reviveAtkAdd)
              a._reviveAtkAdd = nil
            end
          end
        end

        -- Invulnerability timer (used by revival and potentially other effects)
        if (a._invulnT or 0) > 0 then
          a._invulnT = a._invulnT - curDt
          a.invuln = true
          if a._invulnT <= 0 then
            a._invulnT = nil
            a.invuln = false
          end
        end

        -- Handle Chill status
        if a.chill and (a.chill.dur or 0) > 0 then
          a.chill.dur = a.chill.dur - curDt
          if a.chill.dur <= 0 then a.chill = nil end
        end

        -- Apply knockback impulse (if any): smooth push with damping, feels like bounce
        if a._kb then
          local k = a._kb
          k.t = (k.t or 0) + curDt
          local damp = math.exp(-6.0 * curDt)
          k.vx = (k.vx or 0) * damp
          k.vy = (k.vy or 0) * damp
          a.x = (a.x or 0) + (k.vx or 0) * curDt
          a.y = (a.y or 0) + (k.vy or 0) * curDt
          -- Clamp Y inside ground band to avoid leaving the lane
          local minY, maxY = bandTop + allyHalf, bandBot - allyHalf
          if a.y < minY then a.y = minY elseif a.y > maxY then a.y = maxY end
          if (k.t or 0) >= (k.dur or 0.30) or (math.abs(k.vx or 0) + math.abs(k.vy or 0)) < 5 then
            a._kb = nil
          end
        end
        -- Pick target according to ally's attackTarget preference
        local t, dist
        if not combatLocked then
          -- Enemy 감지 경계: config에 따라 x 값이 detectX 이하인 적만 타겟 후보에 포함
          local detectX
          do
            local cfg = self.ui and self.ui.battle
            if cfg then
              if cfg.enemyDetectXPx and type(cfg.enemyDetectXPx) == 'number' then
                detectX = (self.area and self.area.x or 0) + (cfg.enemyDetectXPx or 0) -- 절대 픽셀 (area 기준)
              else
                local frac = (cfg.enemyDetectXFrac ~= nil) and cfg.enemyDetectXFrac or 0.70
                if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
                detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * frac
              end
            else
              detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * 0.70
            end
          end
          -- Global ally detect unlock: once any ally detects an enemy past the detect gate, remove detect limits for all allies
          if self.allyDetectUnlocked == nil then self.allyDetectUnlocked = false end
          local filtered = {}
          local nowT = love.timer.getTime()
          if a._retargetIgnoreT and nowT >= a._retargetIgnoreT then
            a._retargetIgnoreT = nil
            a._retargetIgnore = nil
          end
          for _, e in ipairs(self.enemies) do
            if e.alive and not e.dying then
              local withinDetectGate
              if self.allyDetectUnlocked then
                withinDetectGate = true
              else
                -- Compute detectX per unit: allow separate front/back gates via ui config
                do
                  local cfg = self.ui and self.ui.battle
                  if cfg then
                    local isBack = (a.role == 'archer')
                    local px = (isBack and cfg.enemyDetectXPxBack) or cfg.enemyDetectXPxFront
                    if px == nil then px = cfg.enemyDetectXPx end
                    if px ~= nil and type(px) == 'number' then
                      detectX = (self.area and self.area.x or 0) + px
                    else
                      local frac = (isBack and cfg.enemyDetectXFracBack) or cfg.enemyDetectXFracFront
                      if frac == nil then frac = cfg.enemyDetectXFrac end
                      if frac == nil then frac = 0.70 end
                      if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
                      detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * frac
                    end
                  else
                    detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * 0.70
                  end
                end
                withinDetectGate = (e.x or 0) <= detectX
                -- If any ally has an enemy within detect gate, unlock detection globally (even if target is numerically dead)
                if withinDetectGate then self.allyDetectUnlocked = true end
              end

              -- Targeting check: Timeless units ignore numerically dead enemies during Time Stop.
              -- If Time Stop is active and unit is Timeless, also ignore detect gate and range limits to hunt remaining enemies.
              if isNumericallyAlive(e, a, self) and (not (a._retargetIgnore and a._retargetIgnore == e and a._retargetIgnoreT and nowT < a._retargetIgnoreT)) then
                local dx = (e.x or 0) - (a.x or 0)
                local enemyRange = (e.distance or 50)
                local allyRange = (a.distance or 50)
                local extendedRange = math.max(allyRange, enemyRange, 140)
                local horizClose = math.abs(dx) <= extendedRange

                if withinDetectGate or horizClose or (timeStopActive and isTimeless(a)) then
                  filtered[#filtered + 1] = e
                end
              end
            end
          end
          if #filtered > 0 then
            t, dist = pickTargetForAlly(a, filtered)
          else
            t, dist = nil, math.huge
          end
          -- Global aggro broadcast: once any ally acquires a target, all allies pursue that same enemy regardless of distance
          if self.globalAggroTarget and (not self.globalAggroTarget.alive or self.globalAggroTarget.dying) then
            -- Clear stale reference when dead
            self.globalAggroTarget = nil
          end

          local aggro = self.globalAggroTarget
          -- Focus Fire: Ranged allies (archer, mage, high-range) prioritize Focus Fire target
          local isRanged = (a.role == 'archer') or (a.role == 'mage') or ((a.distance or 0) >= 100)
          if self.focusFireTarget and isRanged and isNumericallyAlive(self.focusFireTarget, a, self) then
            aggro = self.focusFireTarget
          end

          local forceRetarget = (a._forceRetarget == true)
          if a._ignoreGlobalAggroT and nowT >= a._ignoreGlobalAggroT then
            a._ignoreGlobalAggroT = nil
          end
          if (not forceRetarget)
              and (not (a._ignoreGlobalAggroT and nowT < a._ignoreGlobalAggroT))
              and (not (a._retargetIgnore and a._retargetIgnoreT and nowT < a._retargetIgnoreT and aggro == a._retargetIgnore))
              and isNumericallyAlive(aggro, a, self) then
            -- Override local selection with shared focus target (distance ignored; movement code will walk toward it)
            t = aggro
            -- Recompute distance for movement/attack range decisions
            local dx, dy = (t.x - a.x), (t.y - a.y)
            dist = math.sqrt(dx * dx + dy * dy)
          elseif t and t.alive and not t.dying then
            -- First acquisition this frame: publish as global aggro target
            if (not forceRetarget) and not self.globalAggroTarget then
              self.globalAggroTarget = t
            end
          end
          if forceRetarget then
            a._forceRetarget = nil
          end
          if t and (not isNumericallyAlive(t, a, self)) then
            t = nil
          end
          a.target = t
        end
        if (not combatLocked) and (a.fearT and a.fearT > 0) then
          -- Fleeing: move away (for allies, move left)
          local spd = (a.speed or 30) * rampMul * 0.8
          a.x = a.x - spd * curMdt
          a.facing = -1
          a._meleeLoop = false
          -- Interrupt current animation for walk
          if not timeStopActive and a.anim and a.anim.name ~= 'walk' then
            a.anim.name = 'walk'
          end
        elseif (not combatLocked) and t and isNumericallyAlive(t, a, self) then
          local faceDx = (t.x or 0) - (a.x or 0)
          -- 공격 애니메이션 중에는 facing 변경 안함
          local isAttacking = a.anim and
              (a.anim.name == 'attack' or a.anim.name == 'attack2' or a.anim.name == 'attack3')
          if (not isAttacking) and math.abs(faceDx) > 0.05 then
            a.facing = (faceDx >= 0) and 1 or -1
          end
          local melee = (a.role ~= 'archer')
          -- Y-center constraint: prevent fighting across visually different lanes
          local _yCenterOk = math.abs((a.y or 0) - (t.y or 0)) <= (allyHalf + enemyHalf) * 1.1
          local inContact = aabbOverlap(a, t, 5) and _yCenterOk
          local isHowl = (a.kind == 'Howl Orc' or a.kind == '하울 오크' or a.skin == 'Howl Orc' or a.skin == '하울 오크')
          local isBerserker = (a.kind == 'Orc Berserker' or a.kind == '오크 광전사' or a.skin == 'Orc Berserker')
          local haltForHowl = isHowl and a.anim and (a.anim.name == 'attack3')
          local haltForBerserk = isBerserker and a.anim and (a.anim.name == 'attack3')
          if isBerserker then
            if a._berserkPending then
              melee = true
            else
              melee = (dist < 40)
            end
          end


          local healerBusy = (
            a.skill and (a.skill.kind == 'HealingField' or a.skill.kind == 'HealingSanctuary') and a.skill.state == 'active'
          )
          if healerBusy then
            a._meleeLoop = false
          end

          a._meleeLoop = melee and inContact
          local atkRange = (a.distance or 50)
          local dxOnly = (t.x - a.x)
          local dxAbs = math.abs(dxOnly)
          local inRanged = (not melee) and (dxAbs <= (atkRange + 1))
          -- Allow archers to attack even if generic _casting is set elsewhere; only block during explicit suppress
          -- But never allow if HealingField is active (healerBusy)
          local canAttackCastingGate = (not healerBusy) and ((a.role == 'archer') or (not a._casting))
          -- Ranged attack based on horizontal range to avoid vertical-separation stalls
          local rangedOk = (not melee) and inRanged
          if canAttackCastingGate and (not a._suppressAttack) and (not healerBusy) and (not haltForHowl) and (not haltForBerserk) and ((melee and inContact) or rangedOk) and ((a.coolTicks or 0) == 0) then
            -- Note: For Timeless units in Time Stop, we allow them to proceed with the attack.
            if t and t.x and a.x then
              a._lastAttackTarget = t
              local faceDx = (t.x or 0) - (a.x or 0)
              if math.abs(faceDx) > 0.05 then
                a._attackFacing = (faceDx >= 0) and 1 or -1
                a.facing = a._attackFacing -- 즉시 facing 적용
              end
            end
            if melee then
              -- Imprint: Knockback (넉백)
              local kb = nil
              if hasImprintId(a, 'knockback') then
                local chance, dist, icd = getKnockbackParams(a)
                local currT = love.timer.getTime()
                if not a._knockbackICD or currT >= a._knockbackICD then
                  if love.math.random() < chance then
                    kb = { dist = dist }
                    a._forceRetarget = true
                    a._retargetIgnore = t
                    a._retargetIgnoreT = currT + 1.5
                    a._ignoreGlobalAggroT = currT + 1.5
                    -- a.target = nil -- 제거: 공격 끝날 때까지 타겟 유지하여 facing 유지하도록 함
                    a._knockbackICD = currT + icd
                  end
                end
              end

              -- Imprint: Brace (굳히기)
              -- Pattern: normal basic attack -> +0.25s extra delay -> next basic attack +60% dmg (consume) -> back to normal.
              local hasBrace = false
              if a.imprints then
                for _, imp in pairs(a.imprints) do
                  if imp and imp.id == 'brace' then
                    hasBrace = true; break
                  end
                end
              end
              -- Orc War Chief (Shadow) uses Brace natively
              -- (Handled separately further down)

              local braceWasNext = (a._braceNextHit == true)
              a._isBraceAttack = braceWasNext

              -- Imprint: Overdrive (폭주)
              -- If active (from kill), boost damage by 75% and consume
              local overdriveMul = 1.0
              local overdriveChop = false
              if a._overdriveActive then
                local boost = 0.75
                if a.imprints then
                  for _, imp in pairs(a.imprints) do
                    if imp.id == 'overdrive' and imp.stats and imp.stats.killDamageBoost then
                      boost = imp.stats.killDamageBoost
                      break
                    end
                  end
                end
                overdriveMul = 1.0 + boost
                a._overdriveActive = false
                -- Defer the Dark Swordsman-style diagonal slash until the damage frame.
                overdriveChop = true
              end

              local base = a.dmg or 5
              local mul = (a._dmgBuffMul or 1.0) * getItemAtkMul(self) * (a._forestDmgMul or 1.0) * overdriveMul
              local dealt = math.max(0, math.floor(base * mul + 0.5))

              -- Custom Logic for Shadow Orc War Chief
              local isOrcChief = (a.skin == 'Orc_War_Chief')
              local isShadowOrcVeteran = (a.skin == 'Orc Veteran' or a.kind == 'Orc Veteran' or a.kind == '정예 오크' or a.kind == '(정예 오크) Orc Veteran')

              -- Imprint: Volley (연사) for Melee
              local hasVolley = false
              local volleyEvery = 3
              local volleyFrac = 0.40
              if a.imprints then
                for _, imp in pairs(a.imprints) do
                  if imp and imp.id == 'volley' then
                    hasVolley = true
                    if imp.stats then
                      volleyEvery = tonumber(imp.stats.every) or volleyEvery
                      volleyFrac = tonumber(imp.stats.extraHitFrac) or volleyFrac
                    end
                    break
                  end
                end
              end

              if a._isVolleyShot then
                dealt = math.max(0, math.floor(dealt * volleyFrac + 0.5))
                a._isVolleyShot = false
              elseif hasVolley and volleyEvery and volleyEvery > 0 then
                a._volleyShotCount = (a._volleyShotCount or 0) + 1
                if (a._volleyShotCount % volleyEvery) == 0 then
                  a._volleyFollowup = true
                end
              end

              -- Ironclad Breakthrough: if ready, deal 180% damage
              local ironcladActive = false
              if a.skill and a.skill.kind == 'IroncladBreakthrough' and a.skill.ready then
                local bonusMul = (a.skill.dmgMul or 1.80)
                dealt = math.floor(dealt * bonusMul)
                a.skill.ready = false
                a.skill.cdT = 0.0
                ironcladActive = true
              end
              -- Abyss Thrust: if ready, enable lifesteal on this hit (no bonus damage)
              local abyssHealFrac, abyssActive = nil, false
              if a.skill and a.skill.kind == 'AbyssThrust' and a.skill.ready then
                abyssHealFrac = a.skill.healFrac or 0.25
                abyssActive = true
              end
              -- Sanctified Strike: add ATK*1.5 bonus damage if ready and consume
              if a.skill and a.skill.kind == 'SanctifiedStrike' and a.skill.ready then
                local baseATK = (a.dmg or 0) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
                local bonusMul = a.skill.bonusFrac or 1.5
                local bonus = math.max(0, math.floor(baseATK * bonusMul + 0.5))
                dealt = dealt + bonus
                a.skill.ready = false; a.skill.cdT = 0.0
                -- Defer VFX to attack animation frame gate (frame 5 of Eldguard attack)
                a._sanctFlash = { pending = true, target = t }
              end

              -- Apply Brace empowered hit (+60%) and consume.
              if hasBrace and braceWasNext then
                local bMult = getBraceMult(a)
                dealt = math.max(0, math.floor(dealt * bMult + 0.5))
                -- Keep _braceNextHit true so VFX stays during wind-up
                -- Spawn impact VFX
                if self.vfxList then
                  table.insert(self.vfxList, {
                    kind = 'brace_impact',
                    x = t.x,
                    y = t.y,
                    t = 0,
                    dur = 0.4,
                    target = t
                  })
                end
                -- Enhanced squash for Brace hit impact feel
                t.braceSquash = { t = 0, dur = 0.18 }
              end

              local actual = math.max(0, math.min(dealt, t.hp or dealt))
              if a.sym == 'H' then
                -- Cavalry: delay damage application until attack animation frame gate (default 4; Holy Cavalier hits earlier)
                a._pendingCavalryHit = {
                  target = t,
                  dmg = dealt,
                  isIronclad = ironcladActive,
                  overdriveChop =
                      overdriveChop
                }
              elseif a.sym == 'D' then
                -- Duelist: delay damage to attack frame based on rank/subclass
                --   Rank 1 (결투사): frame 3; Rank 2+ (황제): frame 6; 엔트·빅터: frame 3; 엔트로드: frame 4; 프랑켄슈타인: frame 5
                a._pendingDuelistHit = { target = t, dmg = dealt, overdriveChop = overdriveChop }
              elseif a.sym == 'W' then
                -- Warrior (MiniSwordMan): apply damage on attack animation frame 3
                a._pendingWarriorHit = { target = t, dmg = dealt, overdriveChop = overdriveChop, knockback = kb }
              elseif a.sym == 'S' then
                -- Spearman (MiniSpearMan): apply damage on attack animation frame 4
                a._pendingSpearHit = { target = t, dmg = dealt, overdriveChop = overdriveChop, knockback = kb }
              elseif a.sym == '흑표범 (Black Panther)' then
                -- Panther: apply damage on attack animation frame 3
                a._pendingPantherHit = { target = t, dmg = dealt }
              elseif a.sym == '거신 (Colossus)' then
                -- Colossus: apply damage on attack animation frame 5
                a._pendingColossusHit = { target = t, dmg = dealt }
              elseif isHowl then
                -- Howl Orc (Shadow Minion Ally): delay hit to frame 3 and use the attack/attack2 alternation
                local cur = (a.anim and a.anim.name) or 'idle'
                local nextAnim = cur
                if cur ~= 'attack' and cur ~= 'attack2' then
                  nextAnim = (a._lastAttackAnim == 'attack') and 'attack2' or 'attack'
                end
                a._pendingHowlHit = {
                  target = t,
                  dmg = dealt,
                  anim = nextAnim,
                  overdriveChop = overdriveChop,
                  knockback =
                      kb
                }
              elseif isBerserker then
                local nextAnim = (a._berserkPending and 'attack3') or 'attack'
                a._pendingBerserkHit = { target = t, dmg = dealt, anim = nextAnim, knockback = kb }
              elseif isOrcChief then
                -- Shadow Orc Chief (Ally): use pending hit (frame 3) instead of immediate
                local nextAnim = 'attack'
                a._pendingOrcHit = { target = t, dmg = dealt, anim = nextAnim }
              elseif isShadowOrcVeteran then
                -- Shadow Orc Veteran (Ally): delay hit to attack frame 3
                local nextAnim = 'attack'
                a._pendingOrcHit = { target = t, dmg = dealt, anim = nextAnim }
              else
                damageEnemy(t, dealt, a, kb)
                spawnMeleePierceProjectile(a, t, dealt, kb)

                if overdriveChop and self.vfx and t then
                  local txc, tyc
                  if t.colX and t.colY and t.colW and t.colH then
                    txc = t.colX + (t.colW or 0) * 0.5
                    tyc = t.colY + (t.colH or 0) * 0.5
                  else
                    txc, tyc = t.x, t.y
                  end
                  -- Stronger squash for Overdrive impact feel
                  t.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                  if txc and tyc then
                    local ang = -math.pi * 0.25
                    local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                    local w = 3
                    local col = { 1.00, 0.90, 0.60 }
                    table.insert(self.vfx,
                      {
                        kind = 'riposte_chop',
                        t = 0,
                        dur = 0.20,
                        x = txc,
                        y = tyc,
                        ang = ang,
                        len = len,
                        w = w,
                        col =
                            col
                      })
                  end
                end
                if a._isBraceAttack then
                  a._braceNextHit = false
                  a._braceVFXVisible = false
                  a._isBraceAttack = false
                end
              end
              -- Abyss Thrust heal triggers on the empowered attack and consumes the charge
              if abyssActive and a.sym ~= 'H' then
                local heal = math.max(0, math.floor(actual * (abyssHealFrac or 0) + 0.5))
                a.hp = math.min(a.maxhp or a.hp or 0, (a.hp or 0) + heal)
                a.skill.ready = false; a.skill.cdT = 0.0
                -- VFX: reuse Dark Knight lifesteal visuals (chop + souls + brief self glow)
                local col = (self.ui and self.ui.battle and self.ui.battle.darkHarvestColor) or { 0.12, 0.08, 0.13 }
                if t and t.alive then
                  -- enqueue chop at target center (same style as DK)
                  local txc, tyc
                  if t.colX and t.colY and t.colW and t.colH then
                    txc = t.colX + (t.colW or 0) * 0.5
                    tyc = t.colY + (t.colH or 0) * 0.5
                  else
                    txc, tyc = t.x, t.y
                  end
                  local ang = -math.pi * 0.25 -- fixed diagonal
                  local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                  local w = 3
                  table.insert(self.vfx,
                    { kind = 'riposte_chop', t = 0, dur = 0.14, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
                end
                -- Brief self glow on the Dark Swordsman (use DK tint for parity)
                a.dhGlow = { t = 0, dur = 0.12, color = col }
                -- Particle souls toward the Dark Swordsman (same as DK, without siphon beam line)
                if t then
                  local pxs = {}
                  local n = 8 +
                      (((love and love.math and love.math.random) and love.math.random(0, 6)) or math.random(0, 6))
                  local tx, ty
                  if t.colX and t.colY and t.colW and t.colH then
                    tx = t.colX + (t.colW or 0) * 0.5
                    ty = t.colY + (t.colH or 0) * 0.5
                  else
                    tx = t.x; ty = t.y
                  end
                  for i = 1, n do
                    local px, py
                    if t.colX and t.colY and t.colW and t.colH then
                      local rx = (love and love.math and love.math.random) and love.math.random() or math.random()
                      local ry = (love and love.math and love.math.random) and love.math.random() or math.random()
                      px = t.colX + (t.colW or 0) * rx
                      py = t.colY + (t.colH or 0) * ry
                    else
                      px = t.x; py = t.y
                    end
                    local ang = ((love and love.math and love.math.random) and love.math.random() or math.random()) * 2 *
                        math.pi
                    local spd = 40 +
                        (((love and love.math and love.math.random) and love.math.random(0, 40)) or math.random(0, 40))
                    table.insert(pxs,
                      { x = px, y = py, vx = math.cos(ang) * spd, vy = math.sin(ang) * spd, age = 0, life = 0.6, size = 1 })
                  end
                  table.insert(self.vfx,
                    {
                      kind = 'darkharvest',
                      t = 0,
                      dur = 0.75,
                      tint = col,
                      ax = a.x,
                      ay = a.y,
                      tx = tx,
                      ty = ty,
                      particles =
                          pxs
                    })
                end
              end
              -- Dark Harvest: if ready, heal for fraction of damage dealt and consume (with VFX)
              if a.sym ~= 'H' and a.skill and a.skill.kind == 'DarkHarvest' and a.skill.ready then
                local frac = a.skill.healFrac or 0.25
                local heal = math.max(0, math.floor(actual * frac + 0.5))
                a.hp = math.min(a.maxhp or a.hp or 0, (a.hp or 0) + heal)
                a.skill.ready = false; a.skill.cdT = 0.0
                -- VFX: diagonal chop at the target (DK-colored), siphon beam + particles; brief DK glow
                local col = (self.ui and self.ui.battle and self.ui.battle.darkHarvestColor) or { 0.12, 0.08, 0.13 }
                if t and t.alive then
                  -- enqueue DK chop (reuse riposte_chop renderer)
                  local txc, tyc
                  if t.colX and t.colY and t.colW and t.colH then
                    txc = t.colX + (t.colW or 0) * 0.5
                    tyc = t.colY + (t.colH or 0) * 0.5
                  else
                    txc, tyc = t.x, t.y
                  end
                  local ang = -math.pi * 0.25 -- fixed diagonal
                  local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                  local w = 3
                  table.insert(self.vfx,
                    { kind = 'riposte_chop', t = 0, dur = 0.14, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
                end
                -- Brief self glow on the Dark Knight
                a.dhGlow = { t = 0, dur = 0.12, color = col }
                -- Particle VFX + siphon beam: emit from target region toward Dark Knight and draw beam from target center
                if t then
                  local pxs = {}
                  local n = 8 + ((love and love.math and love.math.random(0, 6)) or math.random(0, 6))
                  local tx, ty
                  if t.colX and t.colY and t.colW and t.colH then
                    tx = t.colX + (t.colW or 0) * 0.5
                    ty = t.colY + (t.colH or 0) * 0.5
                  else
                    tx = t.x; ty = t.y
                  end
                  for i = 1, n do
                    local px, py
                    if t.colX and t.colY and t.colW and t.colH then
                      local rx = (love and love.math and love.math.random) and love.math.random() or math.random()
                      local ry = (love and love.math and love.math.random) and love.math.random() or math.random()
                      px = t.colX + (t.colW or 0) * rx
                      py = t.colY + (t.colH or 0) * ry
                    else
                      px = t.x; py = t.y
                    end
                    local ang = ((love and love.math and love.math.random) and love.math.random() or math.random()) * 2 *
                        math.pi
                    local spd = 40 +
                        (((love and love.math and love.math.random) and love.math.random(0, 40)) or math.random(0, 40))
                    table.insert(pxs,
                      { x = px, y = py, vx = math.cos(ang) * spd, vy = math.sin(ang) * spd, age = 0, life = 0.6, size = 1 })
                  end
                  table.insert(self.vfx,
                    {
                      kind = 'darkharvest',
                      t = 0,
                      dur = 0.75,
                      tint = col,
                      ax = a.x,
                      ay = a.y,
                      tx = tx,
                      ty = ty,
                      particles =
                          pxs
                    })
                end
              end
              -- For cavalry, record pending heals/VFX to trigger at the delayed hit frame
              if a.sym == 'H' then
                if abyssActive then
                  a._pendingCavalryAbyss = { healFrac = abyssHealFrac }
                end
                if a.skill and a.skill.kind == 'DarkHarvest' and a.skill.ready then
                  a._pendingCavalryDH = true
                end
              end
              local baseTicks = (a.atkTicks or 48)
              do
                -- Imprint: Relentless (집요함) — on attack, gain +ASPD per consecutive attack (up to maxStacks)
                local aspdBonus = (a._aspdBuff or 0)
                if hasImprintId(a, 'relentless') then
                  local per, maxStacks = getRelentlessParams(a)
                  local s = math.max(0, math.floor(tonumber(a._relentlessStacks or 0) or 0))
                  s = math.min(maxStacks, s + 1)
                  a._relentlessStacks = s
                  a._relentlessASPD = s * per
                  aspdBonus = aspdBonus + (a._relentlessASPD or 0)
                  if self.vfx then
                    table.insert(self.vfx, {
                      kind = 'relentless_burst',
                      t = 0,
                      dur = 0.15,
                      x = a.x,
                      y = a.y,
                      stacks = s,
                      sym = a.sym,
                      rank = a.rank,
                      subclass = (a.subclass or a.subclassName or a.subclassKey),
                      side = a.side,
                      skin = a.skin
                    })
                  end
                elseif a._relentlessASPD then
                  aspdBonus = aspdBonus + (a._relentlessASPD or 0)
                end
                if aspdBonus and aspdBonus > 0 then
                  baseTicks = math.max(1, math.floor(baseTicks / (1 + aspdBonus)))
                end
              end

              -- Brace: after a NORMAL basic attack, add a fixed +0.25s delay and prime next hit.
              if hasBrace and (not braceWasNext) then
                local extra = math.max(1, math.floor(0.25 * 60 + 0.5))
                baseTicks = baseTicks + extra
                a._braceNextHit = true
                a._braceVFXVisible = true
              end

              a.coolTicks = baseTicks

              if isHowl then
                -- Howl Orc: if already attacking, let seamless chain handle; otherwise start from the opposite of last
                local cur = (a.anim and a.anim.name) or 'idle'
                if cur ~= 'attack' and cur ~= 'attack2' then
                  local nextAnim = (a._lastAttackAnim == 'attack') and 'attack2' or 'attack'
                  a._lastAttackAnim = nextAnim
                  if a.anim then
                    a.anim.name = nextAnim
                    a.anim.t = (a.animAttackOffset or 0)
                    a.anim.frame = 1
                  end
                  if a._pendingHowlHit then a._pendingHowlHit.anim = nextAnim end
                end
              elseif isBerserker then
                local nextAnim = 'attack'
                if a._berserkPending then
                  nextAnim = 'attack3'
                  a._berserkApplied = false
                end
                if a.anim then
                  a.anim.name = nextAnim
                  a.anim.t = (a.animAttackOffset or 0)
                  a.anim.frame = 1
                end
              elseif isOrcChief then
                local nextAnim = 'attack'
                if a._lastAttackAnim == 'attack' then
                  nextAnim = 'attack2'
                  a._lastAttackAnim = 'attack2'
                  -- Powered hit: 1.6x multiplier
                  dealt = math.floor(dealt * 1.6 + 0.5)
                  a.coolTicks = (a.atkTicks or 48)
                  a._braceVFXVisible = false
                  a._isBraceAttack = true
                else
                  nextAnim = 'attack'
                  a._lastAttackAnim = 'attack'
                  -- Normal hit: delay next
                  -- Wait for Anim(24) + Gap(15) = 39 ticks
                  a.coolTicks = 39
                  a._braceVFXVisible = true
                  a._isBraceAttack = false
                end
                -- Override pending hit storage immediately (before damage loop sees it)
                if a.anim then
                  a.anim.name = nextAnim
                  a.anim.t = (a.animAttackOffset or 0)
                  a.anim.frame = 1
                end
                a._pendingOrcHit = { target = t, dmg = dealt, anim = nextAnim }
              elseif isShadowOrcVeteran then
                local nextAnim = 'attack'
                if a.anim then
                  a.anim.name = nextAnim
                  a.anim.t = (a.animAttackOffset or 0)
                  a.anim.frame = 1
                end
                a._pendingOrcHit = { target = t, dmg = dealt, anim = nextAnim }
                -- If currently playing shield, don't override; otherwise play attack
              elseif not (a.anim and a.anim.name == 'shield') then
                local isWarlord = (
                  (a.subclass == '검황')
                  or (a.subclassName == '검황')
                  or (a.subclassKey == '검황')
                )
                local isSwordEmperor = (
                  (a.subclass == '검성제')
                  or (a.subclassName == '검성제')
                  or (a.subclassKey == '검성제')
                )
                local isBagg = (
                  (a.subclass == '바그')
                  or (a.subclassName == '바그')
                  or (a.subclassKey == '바그')
                )
                local isSpecter = (
                  (a.subclass == '스펙터')
                  or (a.subclassName == '스펙터')
                  or (a.subclassKey == '스펙터')
                )
                local animName = 'attack'
                if a.sym == '거신 (Colossus)' and (a._earthSmashCount or 0) >= 4 then
                  animName = 'attack2'
                end
                if isBagg then
                  animName = 'attack2'
                end
                if isSpecter then
                  animName = 'attack2'
                end
                if isSwordEmperor then
                  if a._lastAttackAnim == 'attack2' then
                    animName = 'attack'
                  else
                    animName = 'attack2'
                  end
                  a._lastAttackAnim = animName
                end
                a.anim.name = animName; a.anim.t = (a.animAttackOffset or 0); a.anim.frame = 1
                -- Base Warrior (01MiniSwordMan) hit SFX on attack start (frame 1)
                if a.sym == 'W' and animName == 'attack' and (a.rank or 1) == 1 and not (a.subclass or a.subclassKey or a.subclassName) then
                  local sfx = self.assets and self.assets.audio and self.assets.audio.slashAttackSword1
                  if sfx then
                    local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
                    local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.slashAttackSword1) or
                        1.0
                    -- Pitch random: ±2% ~ ±4%
                    local mag = 0.02 + love.math.random() * 0.02
                    local sign = (love.math.random() < 0.5) and -1 or 1
                    local pitch = 1.0 + sign * mag
                    -- Volume random: ±1 dB
                    local db = (love.math.random() * 2.0 - 1.0)
                    local volMul = math.pow(10, db / 20)
                    if sfx.setVolume then sfx:setVolume(baseVol * baseGain * volMul) end
                    if sfx.setPitch then sfx:setPitch(pitch) end
                    if sfx.isPlaying and sfx:isPlaying() then sfx:stop() end
                    if sfx.play then sfx:play() end
                  end
                end
              end
            else
              -- Archer/Mage: start a new shot only if not already mid-attack to avoid animation resets
              if not a.shotPending and not a._forceAnim then
                -- Imprint: Knockback (넉백)
                local kb = nil
                if hasImprintId(a, 'knockback') then
                  local chance, dist, icd = getKnockbackParams(a)
                  local currT = love.timer.getTime()
                  if not a._knockbackICD or currT >= a._knockbackICD then
                    if love.math.random() < chance then
                      kb = { dist = dist }
                      a._knockbackICD = currT + icd
                    end
                  end
                end
                a._knockbackNextShot = kb

                -- Imprint: Brace (굳히기) state update at attack start so the projectile release can use it.
                local hasBrace = false
                if a.imprints then
                  for _, imp in pairs(a.imprints) do
                    if imp and imp.id == 'brace' then
                      hasBrace = true; break
                    end
                  end
                end
                local braceWasNext = (a._braceNextHit == true)
                a._isBraceAttack = braceWasNext
                if hasBrace and braceWasNext then
                  a._braceShotBoosted = true
                  a._braceVFXVisible = true
                  -- Keep _braceNextHit true so VFX stays during wind-up
                end

                a.shotPending = true
                a.pendingTarget = t
                -- 공격 시작 시 facing 고정 (죽은 타겟이어도 공격할거면 바라봄)
                if t and t.x and a.x then
                  local faceDx = t.x - a.x
                  if math.abs(faceDx) > 0.05 then
                    a._attackFacing = (faceDx >= 0) and 1 or -1
                    a.facing = a._attackFacing
                  end
                end
                -- If Precise Mark is active on target, grant +15% ASPD for this attack (shorter cooldown)
                local bonus = 1.0
                local isMarked = (t and t.preciseMark) and true or false
                if a.skill and a.skill.kind == 'PreciseMark' and isMarked then
                  bonus = 0.85
                  a._attackTargetIsMarked = true
                else
                  a._attackTargetIsMarked = false
                end
                local baseTicks = (a.atkTicks or 48)
                do
                  -- Imprint: Relentless (집요함) — on attack, gain +ASPD per consecutive attack (up to maxStacks)
                  local aspdBonus = (a._aspdBuff or 0)
                  if hasImprintId(a, 'relentless') then
                    local per, maxStacks = getRelentlessParams(a)
                    local s = math.max(0, math.floor(tonumber(a._relentlessStacks or 0) or 0))
                    s = math.min(maxStacks, s + 1)
                    a._relentlessStacks = s
                    a._relentlessASPD = s * per
                    aspdBonus = aspdBonus + (a._relentlessASPD or 0)
                    if self.vfx then
                      table.insert(self.vfx, {
                        kind = 'relentless_burst',
                        t = 0,
                        dur = 0.15,
                        x = a.x,
                        y = a.y,
                        stacks = s,
                        sym = a.sym,
                        rank = a.rank,
                        subclass = (a.subclass or a.subclassName or a.subclassKey),
                        side = a.side,
                        skin = a.skin
                      })
                    end
                  elseif a._relentlessASPD then
                    aspdBonus = aspdBonus + (a._relentlessASPD or 0)
                  end
                  if aspdBonus and aspdBonus > 0 then
                    baseTicks = math.max(1, math.floor(baseTicks / (1 + aspdBonus)))
                  end
                end

                -- Brace: after a NORMAL basic attack, add a fixed +0.25s delay and prime next hit.
                if hasBrace and (not braceWasNext) then
                  local extra = math.max(1, math.floor(0.25 * 60 + 0.5))
                  baseTicks = baseTicks + extra
                  a._bracePendingPrime = true
                  -- Do NOT show the Brace empowered VFX on the normal (priming) shot.
                  a._braceVFXVisible = false
                end

                a.coolTicks = math.max(1, math.floor(baseTicks * bonus + 0.5))
                -- Archers won't have ShieldWall; still guard current shield anim just in case
                if not (a.anim and a.anim.name == 'shield') then
                  local isBoneMage = (a.sym == 'M')
                      and (
                        (a.subclass == '본메이지')
                        or (a.subclassName == '본메이지')
                        or (a.subclassKey == '본메이지')
                      )
                  local isHealer = (a.sym == 'M')
                      and (
                        (a.subclass == '치유술사')
                        or (a.subclassName == '치유술사')
                        or (a.subclassKey == '치유술사')
                      )
                  local isSwordEmperor = (
                    (a.subclass == '검성제')
                    or (a.subclassName == '검성제')
                    or (a.subclassKey == '검성제')
                  )
                  local isBagg = (
                    (a.subclass == '바그')
                    or (a.subclassName == '바그')
                    or (a.subclassKey == '바그')
                  )
                  local isPriest = (a.sym == 'M')
                      and (
                        (a.subclass == '대사제')
                        or (a.subclassName == '대사제')
                        or (a.subclassKey == '대사제')
                      )
                  local animName = 'attack'
                  if isBoneMage then animName = 'attack2' end
                  -- Healer now uses 'attack' for combat and 'attack2' for healing
                  if isBerserker then animName = 'attack2' end
                  if isBagg then animName = 'attack2' end
                  if isPriest then animName = 'throw' end
                  if isSwordEmperor then
                    if a._lastAttackAnim == 'attack2' then
                      animName = 'attack'
                    else
                      animName = 'attack2'
                    end
                    a._lastAttackAnim = animName
                  end
                  a.anim.name = animName
                  a.anim.t = (a.animAttackOffset or 0)
                  a.anim.frame = 1
                  if isHealer and animName == 'attack2' then
                    a.coolTicks = math.max(1, math.floor(60 + 0.5))
                  end
                  if isHealer and animName == 'attack2' then
                    a._healerHoldT = nil
                    a._healerHoldDone = nil
                    a._healerHealDone = nil
                  end
                  if a.sym == 'A' and animName == 'attack' then
                    a._archerShotSfxPlayed = nil
                  end
                end
              end
            end
          else
            local healerHoldPos = isHealer and a._healerHoldPos
            if not healerBusy and not healerHoldPos then
              -- When detection is unlocked, allow archers to move even if _casting (unless explicitly suppressing attack)
              if ((not a._casting) or (self.allyDetectUnlocked and a.role == 'archer' and not a._suppressAttack)) and (not haltForHowl) then
                local isPlayingAttackAnim = a.anim and
                    (a.anim.name == 'attack' or a.anim.name == 'attack2' or a.anim.name == 'attack3')
                if a._casting then
                  -- Skip
                elseif melee then
                  if not inContact and not isPlayingAttackAnim and (a.coolTicks or 0) == 0 then
                    -- advance toward the target until contact
                    local dx, dy = (t.x - a.x), (t.y - a.y)
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d > 1e-3 then
                      local moveSpeed = (a.speed or 30)
                      if a.chill and (a.chill.dur or 0) > 0 then
                        moveSpeed = moveSpeed * (1 - (a.chill.slowFrac or 0.30))
                      end
                      local step = (moveSpeed * rampMul) * curMdt
                      local nx, ny = dx / d, dy / d
                      a.x = a.x + nx * step
                      a.y = a.y + ny * step
                    end
                  end
                else
                  -- Archer: approach target if out of range; otherwise hold (no backpedal)
                  if not isPlayingAttackAnim and (self.allyDetectUnlocked or (a.spawnT or 0) >= (a.spawnGrace or 0)) then
                    local atkRange = (a.distance or 50)
                    local moveSpeed = (a.speed or 30)
                    if a.chill and (a.chill.dur or 0) > 0 then
                      moveSpeed = moveSpeed * (1 - (a.chill.slowFrac or 0.30))
                    end
                    local spd = moveSpeed * rampMul
                    local need = dxAbs > (atkRange + 1)
                    if need then
                      -- Move toward until within attack range
                      local dx, dy = (t.x - a.x), (t.y - a.y)
                      local d = math.sqrt(dx * dx + dy * dy)
                      if d > 1e-3 then
                        local nx, ny = dx / d, dy / d
                        a.x = a.x + nx * spd * curMdt
                        a.y = a.y + ny * spd * curMdt
                      end
                    end
                  end
                end
              end
            end
          end
          -- Choose anim between walk/idle if not attacking
          -- Preserve current anim while BlackRain is casting (attack3), and while shield is playing
          if (not combatLocked) and a.anim.name ~= 'attack' and a.anim.name ~= 'attack2' and a.anim.name ~= 'attack3' and a.anim.name ~= 'shield' and a.anim.name ~= 'jump' and a.anim.name ~= 'throw' and a.anim.name ~= 'drink' and a.anim.name ~= 'reload' then
            local keepCastAnim = (a.skill and a.skill.kind == 'BlackRain' and a.skill.state == 'casting' and a.anim and a.anim.name == 'attack3')
            if not keepCastAnim and not (timeStopActive and not isTimeless(a)) then
              local moved = (math.abs(a.x - oldX) > 0.1) or (math.abs(a.y - oldY) > 0.1)
              local isFleeing = (a.fearT and a.fearT > 0)
              a.anim.name = (moved or isFleeing) and 'walk' or 'idle'
            end
          end
        elseif (not combatLocked) then
          -- No target: idle if not attacking (but keep BlackRain casting anim)
          a._meleeLoop = false
          if a.anim and a.anim.name ~= 'attack' and a.anim.name ~= 'attack2' and a.anim.name ~= 'attack3' and a.anim.name ~= 'shield' and a.anim.name ~= 'jump' and a.anim.name ~= 'throw' and a.anim.name ~= 'drink' and a.anim.name ~= 'reload' then
            local keepCastAnim = (a.skill and a.skill.kind == 'BlackRain' and a.skill.state == 'casting' and a.anim and a.anim.name == 'attack3')
            if not keepCastAnim then a.anim.name = 'idle' end
          end
        end

        -- Clamp within battlefield boundaries (applies to normal movement and fear)
        local minY, maxY = bandTop + allyHalf, bandBot - allyHalf
        if a.y < minY then a.y = minY elseif a.y > maxY then a.y = maxY end
        local effectiveMinX, effectiveMaxX = battleMinX, battleMaxX
        if a.x > (spawnMaxX or 0) then
          effectiveMinX = battleMinX
        else
          effectiveMinX = spawnMinX
          effectiveMaxX = battleMaxX
        end
        if a.x < effectiveMinX then a.x = effectiveMinX elseif a.x > effectiveMaxX then a.x = effectiveMaxX end
      end
    end

    -- Enemies AI: seek nearest ally and attack when in range; otherwise approach target (both X and Y)
    local passed = 0
    -- If combat is locked, also prevent base damage accumulation by freezing enemy progress checks that depend on ally presence
    -- Update enemy colliders prior to AI
    for _, e in ipairs(self.enemies) do if e.alive and not e.dying then updateCollider(e, enemySize, true) end end

    -- Majesty global debuff parameters
    local mAtkDebuff, mHPDebuff = getMajestyParams(self)
    local mAtkMul = 1.0 - mAtkDebuff
    local mHPMul = 1.0 - mHPDebuff

    for _, e in ipairs(self.enemies) do
      if e.alive and not e.dying then
        local curDt = (timeStopActive and not isTimeless(e)) and 0 or dt
        local curMdt = (timeStopActive and not isTimeless(e)) and 0 or mdt
        -- Imprint: Majesty (위엄) global debuff application
        do
          e.dmg = math.floor((e._baseDmg or e.dmg or 0) * mAtkMul + 0.5)
          local targetMaxHP = math.floor((e._baseMaxHP or e.maxhp or 1) * mHPMul + 0.5)
          if (e.maxhp or 0) ~= targetMaxHP then
            local ratio = targetMaxHP / (e.maxhp or 1)
            e.maxhp = targetMaxHP
            e.hp = e.hp * ratio
          end
        end

        e.spawnT = (e.spawnT or 0) + curDt
        local rampDur = e.spawnRamp or 0.2
        local rampU = math.min(1, (e.spawnT or 0) / rampDur)
        local rampMul = rampU * rampU -- ease-in quad
        local oldX, oldY = e.x, e.y
        local isStunned = (e.stunT or 0) > 0

        -- Poison handling
        if e.poison and e.poison.dur > 0 then
          e.poison.dur = e.poison.dur - curDt
          e.poison.timer = e.poison.timer + curDt
          local tickInterval = 0.5
          if e.poison.timer >= tickInterval then
            e.poison.timer = e.poison.timer - tickInterval
            -- NEW LOGIC: % of MAX HP per tick (0.5s), minimum 3 damage
            local maxHP = e.maxhp or (e.hp or 100)
            local frac = e.poison.maxHPFrac or 0.012
            local totalTickDmg = math.max(3, math.floor(maxHP * frac + 0.5))

            if totalTickDmg > 0 then
              -- TRULY SELF-INFLECTED DAMAGE (No source)
              if (self.timeStopT or 0) > 0 then
                e._storedDamage = (e._storedDamage or 0) + totalTickDmg
                if totalTickDmg > 0 then
                  e.damagePopups = e.damagePopups or {}
                  table.insert(e.damagePopups, { amt = math.floor(totalTickDmg + 0.5), t = 0, dur = 0.7 })
                  if #e.damagePopups > 2 then table.remove(e.damagePopups, 1) end
                end
              else
                e.hp = e.hp - totalTickDmg
                if totalTickDmg > 0 then
                  e.damagePopups = e.damagePopups or {}
                  table.insert(e.damagePopups, { amt = math.floor(totalTickDmg + 0.5), t = 0, dur = 0.7 })
                  if #e.damagePopups > 2 then table.remove(e.damagePopups, 1) end
                end
              end

              -- Trigger SELF-HIT visual effects (Who hasn't hit me? I hit myself with poison!)
              e.hitFlash = { t = 0, dur = 0.18 }
              e.hitShake = { t = 0, dur = 0.18, amp = 2.4 }
              e.poisonHitFlash = { t = 0, dur = 0.32 }
              e.hpbarShowT = 2.0 -- Show HP bar when taking tick damage

              if _G.Render2 and _G.Render2.addPoisonTickEffect then
                local tx, ty = computePreciseMarkAnchor(e)
                _G.Render2.addPoisonTickEffect(tx, ty)
              end

              -- Check death from poison tick
              if e.hp <= 0 and not e.dying then
                if (self.timeStopT or 0) > 0 then
                  -- Don't call beginDeath yet
                else
                  beginDeath(e)
                end
              end
            end
          end
          if e.poison and e.poison.dur <= 0 then
            e.poison = nil
          end
        end

        -- Fear status update
        local fearEnded = false
        if e.fearT and e.fearT > 0 then
          e.fearT = e.fearT - curDt
          if e.fearT <= 0 then
            e.fearT = nil
            fearEnded = true
          end
        end

        -- Chill status update
        if e.chill and (e.chill.dur or 0) > 0 then
          e.chill.dur = e.chill.dur - curDt
          if e.chill.dur <= 0 then e.chill = nil end
        end

        -- Apply knockback impulse (if any)
        if e._kb then
          local k = e._kb
          k.t = (k.t or 0) + curDt
          local damp = math.exp(-6.0 * curDt)
          k.vx = (k.vx or 0) * damp
          k.vy = (k.vy or 0) * damp
          e.x = (e.x or 0) + (k.vx or 0) * curDt
          e.y = (e.y or 0) + (k.vy or 0) * curDt
          -- Clamp Y inside ground band
          local minY, maxY = bandTop + enemyHalf, bandBot - enemyHalf
          if e.y < minY then e.y = minY elseif e.y > maxY then e.y = maxY end
          if (k.t or 0) >= (k.dur or 0.30) or (math.abs(k.vx or 0) + math.abs(k.vy or 0)) < 5 then
            e._kb = nil
          end
        end

        local t, dist
        local isPassThrough = isPassThroughEnemy(e)
        if not combatLocked then
          if isPassThrough then
            t, dist = nil, math.huge
            e.target = nil
          elseif timeStopActive then
            t, dist = nil, math.huge
          else
            t, dist = findNearest(e, self.allies)
          end
          if not isPassThrough then
            e.target = t
          end
        else
          t, dist = nil, math.huge
          e.target = nil
        end
        -- If fear just ended, immediately face the current target
        if fearEnded and t and t.alive then
          e.facing = (t.x >= e.x) and 1 or -1
        end
        local atkRange = (e.distance or 50)
        local spd = (e.speed or 30)
        local spdM = spd * rampMul
        local isRaider = (e.kind == 'Orc Axe Raider' or e.kind == '오크 습격자')
        local isBerserker = (e.kind == 'Orc Berserker' or e.kind == '오크 광전사')
        -- Use horizontal distance for ranged check (vertical offset shouldn't block throws)
        local dxOnly = (t and (t.x - e.x)) or 1e9
        local inRanged = math.abs(dxOnly) <= atkRange
        local isGrimwolf = (e.kind == 'Grimwolf Orc' or e.kind == '그림울프 오크')
        local haltForSummon = isGrimwolf and (e._summonPending or (e.anim and e.anim.name == 'attack2'))
        -- Howl Orc: halt movement/attacks while special attack3 is playing
        local isHowl = (e.kind == 'Howl Orc' or e.kind == '하울 오크')
        local haltForHowl = isHowl and e.anim and (e.anim.name == 'attack3')
        -- Orc Berserker: halt while attack3 knockback swing is playing
        local haltForBerserk = isBerserker and e.anim and (e.anim.name == 'attack3')
        -- Wolf first-frame orientation gating: flip toward target before first attack
        local spawnOrientBlock = false
        if (e.kind == 'Wolf' or e.kind == '늑대') and e._spawnOrientPending then
          spawnOrientBlock = true
          if t and t.alive then
            e.facing = (t.x >= e.x) and 1 or -1
          end
          e._spawnOrientPending = false
        end

        local _eyCenterOk = t and (math.abs((e.y or 0) - (t.y or 0)) <= (enemyHalf + allyHalf) * 1.1)
        if (not isStunned) and (e.fearT and e.fearT > 0) then
          -- Fear handling: flee AWAY from player base (move Right)
          local fearSpd = spdM * 0.8
          e.x = e.x + fearSpd * curMdt
          e.facing = 1
          e._meleeLoop = false
          -- Interrupt current animation for walk
          if e.anim and e.anim.name ~= 'walk' then
            e.anim.name = 'walk'
          end
        elseif (not isStunned) and (not combatLocked) and isPassThrough then
          -- Eye Bat: never engage; march left through the formation
          e.target = nil
          e._meleeLoop = false
          e._pendingGoblinHit = nil
          e._pendingOrcHit = nil
          e._pendingHowlHit = nil
          e.shotPending = false
          e.pendingTarget = nil
          if e.anim and (e.anim.name == 'attack' or e.anim.name == 'attack2' or e.anim.name == 'attack3') then
            e.anim.name = 'walk'; e.anim.t = 0; e.anim.frame = 1
          end
          e.x = e.x - spdM * curMdt
          e.facing = -1
          if e.anim and e.anim.name ~= 'walk' then
            e.anim.name = 'walk'
          end
        elseif (not isStunned) and (not combatLocked) and (not haltForSummon) and (not haltForHowl) and (not haltForBerserk) and (not spawnOrientBlock) and t and t.alive and (
              ((isRaider or isBerserker) and inRanged) or (aabbOverlap(e, t, 1) and _eyCenterOk)
            ) then
          -- Mark melee loop state for seamless chaining (used by Howl Orc)
          e._meleeLoop = (not isRaider) and (aabbOverlap(e, t, 1) and _eyCenterOk) or false
          if (e.coolTicks or 0) == 0 then
            -- While Howl Orc is preparing/performing special, skip normal attacks
            if isHowl and (e._howlPending or (e.anim and e.anim.name == 'attack3')) then
              -- do nothing: special takes priority
            elseif isBerserker and e._berserkPending and aabbOverlap(e, t, 1) then
              -- Berserker special: attack3 knockback swing (melee only)
              e.coolTicks = (e.atkTicks or 60)
              if e.anim and e.anim.name ~= 'attack3' then
                e.anim.name = 'attack3'; e.anim.t = 0; e.anim.frame = 1
              end
            elseif isBerserker and aabbOverlap(e, t, 1) then
              -- Berserker melee priority
              e._pendingOrcHit = { target = t, dmg = (e.dmg or 5) }
              e.coolTicks = (e.atkTicks or 60)
              if e.anim and e.anim.name ~= 'attack' then
                if t then e.facing = (t.x >= e.x) and 1 or -1 end
                e.anim.name = 'attack'; e.anim.t = 0; e.anim.frame = 1
              end
            elseif (isRaider or isBerserker) and inRanged then
              -- Start ranged throw; spawn projectile on attack2 frame gate in anim advance
              if not e.shotPending then
                e.shotPending = true
                e.pendingTarget = t
                e.coolTicks = (e.atkTicks or 60)
                if e.anim and e.anim.name ~= 'attack2' then
                  if t then e.facing = (t.x >= e.x) and 1 or -1 end
                  e.anim.name = 'attack2'; e.anim.t = (e.animAttackOffset or 0); e.anim.frame = 1
                end
              end
            else
              -- Howl Orc (MiniOrcWerewolf): deal damage on frame 3 for both attack and attack2
              if (e.kind == 'Howl Orc' or e.kind == '하울 오크' or e.skin == 'Howl Orc') then
                -- Determine which anim will play for this swing (matches the alternation logic below)
                local cur = e.anim and e.anim.name or 'idle'
                local nextAnim = cur
                if cur ~= 'attack' and cur ~= 'attack2' then
                  nextAnim = (e._lastAttackAnim == 'attack') and 'attack2' or 'attack'
                end
                e._pendingHowlHit = { target = t, dmg = (e.dmg or 5), anim = nextAnim }

                -- MiniGoblin / Eye Crawler / Goblin Rider / Wolf: melee damage on attack frame 3 (not instant on attack start)
              elseif e.kind == 'Goblin'
                  or e.skin == 'MiniGoblin'
                  or e.kind == 'GoblinThief'
                  or e.kind == 'GoblinTheif'
                  or e.skin == 'MiniGoblinThief'
                  or e.kind == 'Goblin Rider'
                  or e.kind == '고블린 라이더'
                  or e.skin == 'Goblin Rider'
                  or e.skin == 'MiniWolfRider'
                  or e.kind == 'Wolf'
                  or e.kind == '늑대'
                  or e.skin == 'Wolf'
                  or e.kind == 'Eye Crawler'
                  or e.kind == '눈알벌레'
                  or e.kind == '눈알벌레 (Eye Crawler)'
                  or e.skin == 'Eye Crawler'
              then
                e._pendingGoblinHit = { target = t, dmg = (e.dmg or 5) }
              elseif e.kind == 'Orc'
                  or e.skin == 'MiniOrc'
                  or e.kind == 'Charge Orc'
                  or e.kind == '돌격 오크'
                  or e.skin == 'Charge Orc'
                  or e.kind == 'Orc Veteran'
                  or e.kind == '정예 오크'
                  or e.kind == '(정예 오크) Orc Veteran'
                  or e.skin == 'Orc Veteran'
                  or e.kind == 'Grimwolf Orc'
                  or e.kind == '그림울프 오크'
                  or e.skin == 'Grimwolf Orc'
                  or e.kind == 'Warg Orc'
                  or e.kind == '워그 오크'
                  or e.skin == 'Warg Orc'
                  or e.skin == 'Orc Berserker'
              then
                -- MiniOrc / Charge Orc(MiniOrcWarrior) / Grimwolf Orc / Berserker: apply melee damage on a specific attack frame (instead of instant on attack start)
                e._pendingOrcHit = { target = t, dmg = (e.dmg or 5) }
              elseif (e.kind == 'Orc War Chief' or e.kind == '오크 족장' or e.skin == 'Orc_War_Chief') then
                -- Orc War Chief: Brace (굳히기) logic
                -- normal(attack) -> 0.25s delay -> powered(attack2, +60% dmg) -> normal cooldown
                local nextAnim = 'attack'
                local currentDmg = (e.dmg or 5)
                if e._lastAttackAnim == 'attack' then
                  nextAnim = 'attack2'
                  currentDmg = math.floor(currentDmg * 1.6 + 0.5)
                  e._isBraceAttack = true
                  e._braceVFXVisible = true -- Keep glow during the powered swing
                else
                  nextAnim = 'attack'
                  e._isBraceAttack = false
                  e._braceVFXVisible = false
                end
                e._pendingOrcHit = { target = t, dmg = currentDmg, anim = nextAnim }
              else
                damageAlly(t, e.dmg or 5, e)
                -- Iron Formation: if target has active window, immediately counter-attack the attacker
                if t and t.alive and t.skill and t.skill.kind == 'IronFormation' then
                  local s = t.skill
                  local active = (s.active == true) or (s.state == 'active')
                  if active and e and e.alive and not e.dying then
                    local counter = math.max(0, math.floor(((t.dmg or 0) * (s.counterFrac or 0.50)) + 0.5))
                    if counter > 0 then damageEnemy(e, counter, t) end
                    -- VFX: diagonal single-line chop at enemy (silver)
                    do
                      self.vfx = self.vfx or {}
                      -- Center at enemy precise center
                      local tx, ty = computePreciseMarkAnchor(e)
                      -- Use a fixed diagonal angle (-45°) for a clear chop gesture
                      local ang = -math.pi * 0.25
                      local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                      local w = 3
                      table.insert(self.vfx,
                        { kind = 'riposte_chop', t = 0, dur = 0.14, x = tx, y = ty, ang = ang, len = len, w = w, col = { 0.78, 0.86, 1.0 } })
                    end
                  end
                end
              end
              e.coolTicks = (e.atkTicks or 60)
              -- Howl Orc: if already attacking, let seamless chain handle alternation; otherwise start from the opposite of last
              if (e.kind == 'Howl Orc' or e.kind == '하울 오크' or e.skin == 'Howl Orc') then
                local cur = e.anim and e.anim.name or 'idle'
                if cur ~= 'attack' and cur ~= 'attack2' then
                  local nextAnim = (e._lastAttackAnim == 'attack') and 'attack2' or 'attack'
                  e._lastAttackAnim = nextAnim
                  e.anim.name = nextAnim; e.anim.t = (e.animAttackOffset or 0); e.anim.frame = 1
                end
              elseif (e.kind == 'Orc War Chief' or e.kind == '오크 족장' or e.skin == 'Orc_War_Chief') then
                local cur = e.anim and e.anim.name or 'idle'
                if cur ~= 'attack' and cur ~= 'attack2' then
                  local nextAnim = (e._lastAttackAnim == 'attack') and 'attack2' or 'attack'
                  e._lastAttackAnim = nextAnim
                  e.anim.name = nextAnim; e.anim.t = (e.animAttackOffset or 0); e.anim.frame = 1
                  -- Override coolTicks for Brace (굳히기) effect:
                  -- after Hits 1 (attack), wait only 0.25s. After Hit 2 (attack2), use normal period.
                  if nextAnim == 'attack' then
                    e.coolTicks = 15
                    e._braceVFXVisible = true
                  end
                end
              else
                if e.anim and e.anim.name ~= 'attack' then
                  if t then e.facing = (t.x >= e.x) and 1 or -1 end
                  e.anim.name = 'attack'; e.anim.t = (e.animAttackOffset or 0); e.anim.frame = 1
                end
              end
            end
          end
        elseif (not isStunned) and not haltForSummon and not haltForHowl and not haltForBerserk then
          if (not combatLocked) and t and t.alive then
            -- Advance toward the target until contact (use collider overlap for attack)
            local isPlayingAttackAnimE = e.anim and
                (e.anim.name == 'attack' or e.anim.name == 'attack2' or e.anim.name == 'attack3')
            local dx, dy = (t.x - e.x), (t.y - e.y)
            local d = math.sqrt(dx * dx + dy * dy)
            if d > 1e-3 and not isPlayingAttackAnimE then
              local moveSpeed = spdM
              if e.chill and (e.chill.dur or 0) > 0 then
                moveSpeed = moveSpeed * (1 - (e.chill.slowFrac or 0.30))
              end
              local step = moveSpeed * curMdt
              local nx, ny = dx / d, dy / d
              e.x = e.x + nx * step
              e.y = e.y + ny * step
            end
            -- If Raider or Berserker is horizontally in range but vertical separation inflated Euclidean dist, force attack2 start
            if (isRaider or isBerserker) and inRanged and (e.coolTicks or 0) == 0 and not e.shotPending then
              e.shotPending = true
              e.pendingTarget = t
              e.coolTicks = (e.atkTicks or 60)
              if e.anim and e.anim.name ~= 'attack2' then
                if t then e.facing = (t.x >= e.x) and 1 or -1 end
                e.anim.name = 'attack2'; e.anim.t = (e.animAttackOffset or 0); e.anim.frame = 1
              end
            end
            -- Not in melee contact: clear melee loop flag
            if not (not (isRaider or isBerserker) and aabbOverlap(e, t, 1)) then
              e._meleeLoop = false
            end
          else
            -- No allies: drift toward base line horizontally only; keep current Y (no centering)
            e.x = e.x - spdM * curMdt
            e._meleeLoop = false
          end
        end

        -- Global X/Y clamping for enemies
        local minY, maxY = bandTop + enemyHalf, bandBot - enemyHalf
        if e.y < minY then e.y = minY elseif e.y > maxY then e.y = maxY end

        -- Enemy X-clamping:
        -- 1. Left side: Clamping removed so enemies can exit naturally to damage the base after winning.
        -- 2. Right side: Only block RIGHTWARD movement (like Fear/Knockback) if they are already inside the battlefield.
        -- This prevents "snapping" when they first walk in from the right.
        if oldX and (e.x > oldX) and (e.x > battleMaxX) and (oldX <= battleMaxX + 2) then
          e.x = battleMaxX
        end

        -- Set walk/idle anim and facing when not attacking based on actual movement
        -- Do not override special casts like Howl Orc's attack3
        if (not combatLocked) and (not haltForSummon) and e.anim and e.anim.name ~= 'attack' and e.anim.name ~= 'attack2' and e.anim.name ~= 'attack3' then
          local dx = (e.x or 0) - (oldX or 0)
          local moved = (math.abs(dx) > 0.1) or (math.abs((e.y or 0) - (oldY or 0)) > 0.1)
          if (moved or (e.fearT and e.fearT > 0)) and not isStunned then
            e.anim.name = 'walk'
            -- Only update facing if NOT being knocked back
            if not e._kb then
              if math.abs(dx) > 0.05 then e.facing = (dx >= 0) and 1 or -1 end
            end
          else
            e.anim.name = 'idle'
          end
        end
        -- Only count as passed (and damage base) when the entire sprite is outside the left edge
        do
          local unit = getUnitAssetForEnemy(e)
          local frameW = unit and unit.frameW or 32
          local frameH = unit and unit.frameH or 32
          local sx = enemySize / (frameW > 0 and frameW or 32)
          -- Full drawn sprite bounds (not the tight collider): centered origin
          local drawLeft = (e.x or 0) - (frameW * sx) * 0.5
          local drawRight = drawLeft + (frameW * sx)
          -- When the right edge goes past the battlefield's left edge, it's fully out
          if drawRight <= ar.x then
            e.alive = false
            -- Wolves summoned by Grimwolf Orc (flagged with noBaseDamage) should not reduce baseHP
            if not e.noBaseDamage then
              passed = passed + 1
            end
          end
        end
      end
    end

    -- Reset ally detect unlock when no enemies remain (new wave will relock until first detection)
    do
      local anyAlive = false
      for _, e in ipairs(self.enemies) do
        if e.alive and not e.dying then
          anyAlive = true; break
        end
      end
      if not anyAlive then
        self.allyDetectUnlocked = false
        self.globalAggroTarget = nil -- reset shared focus when wave clears
      end
    end

    -- AABB-based vertical separation: only activates when sprite boxes actually overlap
    -- Soft separation: center-distance based, frame-rate independent (Diablo/WC3 style)
    local function applyVerticalSeparation(units, halfSize, topY, botY)
      if not units or #units <= 1 then return end
      local sepR  = halfSize * 0.25      -- separation radius (matches roster separation)
      local xGate = halfSize * 0.90      -- fast-reject: skip pairs far apart in X
      local speed = 10                   -- px/s push speed
      local mdt   = math.min(dt, 1 / 30) -- match roster separation cap
      local minY  = topY + halfSize
      local maxY  = botY - halfSize
      for i = 1, #units - 1 do
        local a = units[i]
        if a and a.alive and not (self.absorbMode and a._held) then
          for j = i + 1, #units do
            local b = units[j]
            if b and b.alive and not (self.absorbMode and b._held) then
              local dx = (a.x or 0) - (b.x or 0)
              if math.abs(dx) < xGate then
                local dy   = (a.y or 0) - (b.y or 0)
                local dist = math.sqrt(dx * dx + dy * dy)
                local minD = sepR * 2
                if dist < minD then
                  local pen  = minD - dist
                  local step = math.min(pen * 0.5, speed * mdt)
                  local nx, ny
                  if dist > 0.5 then
                    nx = dx / dist; ny = dy / dist
                    if math.abs(nx) < 0.01 then nx = nx + (math.random() - 0.5) * 0.1 end
                    if math.abs(ny) < 0.01 then ny = ny + (math.random() - 0.5) * 0.1 end
                    local d2 = math.sqrt(nx * nx + ny * ny)
                    nx = nx / d2; ny = ny / d2
                  else
                    local angle = math.random() * math.pi * 2
                    nx = math.cos(angle); ny = math.sin(angle)
                  end

                  -- Transfer blocked separation logic
                  local minAX = battleMinX -- Assuming global or pass-in
                  local maxAX = battleMaxX
                  if a.isEnemy then
                    minAX = spawnMinX; maxAX = spawnMaxX
                  end -- Wait, applyVerticalSeparation doesn't pass minAX/maxAX

                  local ax = a.x; local bx = b.x
                  if not a._posLerp then ax = ax + nx * step end
                  if not b._posLerp then bx = bx - nx * step end

                  -- Try to help them separate horizontally if they hit walls by using actual bounds if known?
                  -- But this function applyVerticalSeparation does not clamp X!
                  -- If it doesn't clamp X, they will push each other left/right infinitely.
                  -- Wait, X clamp is probably done somewhere else?

                  if not a._posLerp then a.x = ax end
                  if not b._posLerp then b.x = bx end
                  a.y = a.y + ny * step
                  b.y = b.y - ny * step

                  -- Actually it is clamping Y here. Let's add Y transfer logic.
                  if a.y < minY then
                    b.y = b.y + (minY - a.y); a.y = minY
                  elseif a.y > maxY then
                    b.y = b.y + (maxY - a.y); a.y = maxY
                  end
                  if b.y < minY then
                    a.y = a.y + (minY - b.y); b.y = minY
                  elseif b.y > maxY then
                    a.y = a.y + (maxY - b.y); b.y = maxY
                  end

                  if a.y < minY then a.y = minY elseif a.y > maxY then a.y = maxY end
                  if b.y < minY then b.y = minY elseif b.y > maxY then b.y = maxY end
                end
              end
            end
          end
        end
      end
    end



    -- Advance ally animations (respect subclassKey/subclassName variants)
    for _, a in ipairs(self.allies) do
      if a.alive and a.anim and self.assets and self.assets.units then
        -- Handle forced animation timer
        if a._forceAnim then
          a._forceAnimT = (a._forceAnimT or 0) - dt
          if a._forceAnimT <= 0 then
            local wasHealForce = (a._forceAnim == 'attack2')
            a._forceAnim = nil
            if wasHealForce then
              local isHealer = (a.sym == 'M')
                  and (
                    (a.subclass == '치유술사')
                    or (a.subclassName == '치유술사')
                    or (a.subclassKey == '치유술사')
                  )
              if isHealer then
                a._healerHealCdT = 0.5
              end
            end
          end
        end
        -- Use the same resolution as collider/renderer to honor subclass variants
        local unit = getUnitAssetForAlly(a)
        if unit then
          local isHowl = (a.kind == 'Howl Orc' or a.kind == '하울 오크' or a.skin == 'Howl Orc' or a.skin == '하울 오크')
          local isHealer = (a.sym == 'M')
              and (
                (a.subclass == '치유술사')
                or (a.subclassName == '치유술사')
                or (a.subclassKey == '치유술사')
              )
          local isPriest = (a.sym == 'M')
              and (
                (a.subclass == '대사제')
                or (a.subclassName == '대사제')
                or (a.subclassKey == '대사제')
              )
          local isRangerAnim = (a.sym == 'A') and (
            (a.subclass == '레인저') or (a.subclassName == '레인저') or (a.subclassKey == '레인저')
          )

          -- Howl Orc (Shadow Minion Ally): periodic special attack3 every 3s (same cadence/behavior as enemy)
          if isHowl and (not a.dying) then
            local hasOpponents = false
            for _, e in ipairs(self.enemies) do
              if e.alive and not e.dying then
                hasOpponents = true; break
              end
            end
            if hasOpponents then
              a._howlCd = (a._howlCd or 0) + dt
              if (a._howlCd >= 3.0) and (not a._howlPending) then
                a._howlPending = true
                a._howlApplied = false
                a._howlCd = a._howlCd - 3.0
                if a.anim and a.anim.name ~= 'attack3' then
                  a.anim.name = 'attack3'; a.anim.t = 0; a.anim.frame = 1
                end
              end
            else
              a._howlCd = 0
              a._howlPending = false
              a._howlApplied = false
            end
          end

          local animDef = unit.animations[a.anim.name] or unit.animations.idle
          if (a.anim.name == 'attack' or a.anim.name == 'attack2' or a.anim.name == 'attack3') then
            -- 공격 애니메이션 중에는 _attackFacing이 있으면 그것 사용, 없으면 현재 facing 유지
            if a._attackFacing then
              a.facing = a._attackFacing
            end
            -- _attackFacing이 없어도 현재 facing 유지 (타겟 방향으로 바꾸지 않음)
          else
            a._attackFacing = nil
          end
          -- Per-ally desync: cache a small random multiplier once
          a.anim._rndMul = a.anim._rndMul or (0.95 + love.math.random() * 0.10)
          local spd = animDef.speed or 0.15
          if isHealer and a.anim.name == 'attack2' then
            spd = spd * 1.15
          end
          if not a.anim._desynced then
            local frames0 = animDef.frames or 1
            if frames0 > 1 then
              a.anim.frame = love.math.random(1, frames0)
            else
              a.anim.frame = 1
            end
            a.anim.t = love.math.random() * spd * 0.9
            a.anim._desynced = true
          end
          -- Speed up attack animation in proportion to ASPD so arrows can release faster
          local basePeriod = (a.sym == 'A' and 0.9) or (a.sym == 'M' and 0.9) or (a.sym == 'H' and 0.85) or
              (a.sym == 'S' and 0.8) or 0.6
          if isHowl then
            basePeriod = (a._baseAtkPeriod or a.atkPeriod or basePeriod)
          end
          local curPeriod = a.atkPeriod or basePeriod
          local aspdFactor = math.max(0.5, math.min(3.0, basePeriod / curPeriod))
          local speedMul = (a.anim._rndMul or 1)
          local _healingFieldActive = (isHealer and a.skill and a.skill.kind == 'HealingField' and a.skill.state == 'active')
              or (isPriest and a.skill and a.skill.kind == 'HealingSanctuary' and a.skill.state == 'active')
          if a.anim.name == 'attack' or a.anim.name == 'attack2' or a.anim.name == 'throw' then
            if not _healingFieldActive then
              speedMul = speedMul * aspdFactor
            end
            -- Precise Mark: speed up attack animation by +15% when firing at marked target
            if a.skill and a.skill.kind == 'PreciseMark' and a._attackTargetIsMarked then
              speedMul = speedMul * 1.15
            end
            if a._isVolleyShot then
              speedMul = speedMul * 3.0
            end
            -- BloodSurge: moderate attack animation speed
            if a._pendingBloodSurge then
              speedMul = speedMul * 3.5
            end
          end
          -- Apply Chill slowdown to animation speed
          if a.chill and (a.chill.dur or 0) > 0 then
            speedMul = speedMul * (1 - (a.chill.slowFrac or 0.30))
          end
          local curAnimDt = (timeStopActive and not isTimeless(a)) and 0 or animDt
          local isHealerAttack2 = isHealer and a.anim.name == 'attack2' and not _healingFieldActive
          local isShieldWallHold = a.skill and (a.skill.kind == 'ShieldWall' or a.skill.kind == 'CounterStance')
              and a.skill.state == 'active'
              and a.anim and a.anim.name == 'shield'
          if not isHealerAttack2 then
            a._healerHoldT = nil
            a._healerHealDone = nil
            a._healerHoldDone = nil
          end

          local holdFrame = isHealerAttack2 and (a.anim.frame == 5)
          local held = false
          if holdFrame and not a._healerHoldDone then
            a._healerHoldT = (a._healerHoldT or 0) + curAnimDt
            if not a._healerHealDone then
              local best, bestFrac = nil, 2
              local healRange = 100
              local r2 = healRange * healRange
              for _, ally in ipairs(self.allies or {}) do
                if ally and ally ~= a and ally.alive and not ally.dying then
                  local dx, dy = (ally.x - a.x), (ally.y - a.y)
                  if (dx * dx + dy * dy) <= r2 then
                    local maxhp = math.max(1, ally.maxhp or ally.hp or 1)
                    local frac = (ally.hp or maxhp) / maxhp
                    if frac < bestFrac then
                      best = ally; bestFrac = frac
                    end
                  end
                end
              end
              if best then
                local maxhp = math.max(1, best.maxhp or best.hp or 1)
                local heal = math.max(1, math.floor(maxhp * 0.08 + 0.5))
                best.hp = math.min(best.maxhp or best.hp or 0, (best.hp or 0) + heal)
                best.hpbarShowT = math.max(best.hpbarShowT or 0, 1.0)
                if self.vfxList then
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = 0,
                    dur = 0.8,
                    scale = 3.2,
                    color = { 0.2, 0.9, 0.4 },
                    drift = 18
                  })
                  table.insert(self.vfxList, {
                    kind = 'healing_aura_pop',
                    target = best,
                    t = -0.15,
                    dur = 0.7,
                    scale = 2.4,
                    color = { 0.3, 0.95, 0.5 },
                    drift = 12,
                    offsetY = 4,
                    offsetX = 8
                  })
                end
              end
              a._healerHealDone = true
            end
            if (a._healerHoldT or 0) < 0.4 then
              a.anim.t = 0
              held = true
            else
              a._healerHoldT = nil
              a._healerHoldDone = true
            end
          end

          if (not held) and isShieldWallHold then
            local shieldHoldFrame = 3
            if (a.anim.frame or 1) >= shieldHoldFrame then
              a.anim.frame = shieldHoldFrame
              a.anim.t = 0
              held = true
            end
          end

          -- PrecisionShot charge-up: when attack reaches frame 5, hold 5->6->7 (0.18s each) then release at 8
          -- Uses a monotonically-decreasing countdown so it can NEVER loop back
          if not held and a._pendingPrecisionShot and a.anim and a.anim.name == 'attack' then
            local info = a._pendingPrecisionShot
            local f = a.anim.frame or 1
            if f >= 5 then
              if info.countdown == nil then
                info.countdown = 0.54 -- 3 x 0.18s charge-up starting at frame 5
              end
              info.countdown = info.countdown - curAnimDt
              if info.countdown > 0.36 then
                a.anim.frame = 5; a.anim.t = 0; held = true; a._suppressAttack = true
              elseif info.countdown > 0.18 then
                a.anim.frame = 6; a.anim.t = 0; held = true; a._suppressAttack = true
              elseif info.countdown > 0 then
                a.anim.frame = 7; a.anim.t = 0; held = true; a._suppressAttack = true
              else
                -- Countdown finished: jump to frame 8, release hold and suppression
                -- spawn gate detects countdown <= 0 and fires the arrow
                a.anim.frame = 8; a.anim.t = 0; a._suppressAttack = false
              end
            end
          end

          -- Headshot aim-up: hold frames 1->2 (0.20s each) then release at 3
          -- Uses a monotonically-decreasing countdown so it can NEVER loop back
          if not held and a._pendingHeadshot and a.anim and a.anim.name == 'attack' then
            local info = a._pendingHeadshot
            local f = a.anim.frame or 1
            if f >= 1 then
              if info.countdown == nil then
                info.countdown = 0.40 -- 2 x 0.20s aim-up starting at frame 1
              end
              info.countdown = info.countdown - curAnimDt
              if info.countdown > 0.20 then
                a.anim.frame = 1; a.anim.t = 0; held = true; a._suppressAttack = true
              elseif info.countdown > 0 then
                a.anim.frame = 2; a.anim.t = 0; held = true; a._suppressAttack = true
              else
                -- Countdown finished: jump to frame 3, release hold and suppression
                -- spawn gate detects countdown <= 0 and fires the arrow
                a.anim.frame = 3; a.anim.t = 0; a._suppressAttack = false
              end
            end
          end

          if a._emperorsRoarFollowup and (not a.anim or a.anim.name ~= 'attack') then
            a._emperorsRoarFollowup = nil
          end

          if not held and a._emperorsRoarFollowup and a.anim and a.anim.name == 'attack' then
            local info = a._emperorsRoarFollowup
            local f = a.anim.frame or 1
            if not info.released and f >= 5 then
              info.holdT = (info.holdT or 0) + curAnimDt
              if (info.holdT or 0) < (info.holdDur or 0.10) then
                a.anim.frame = 5
                a.anim.t = 0
                held = true
              else
                info.released = true
                info.releaseT = 0
                a.anim.frame = 6
                a.anim.t = 0
              end
            elseif info.released then
              info.releaseT = (info.releaseT or 0) + curAnimDt
              if f >= 8 or (info.releaseT or 0) >= ((info.fallDur or 0.12) + 0.10) then
                a._emperorsRoarFollowup = nil
              end
            end
          end

          if not held then
            a.anim.t = a.anim.t + curAnimDt * speedMul
          end
          if (not held) and a.anim.t >= spd then
            a.anim.t = a.anim.t - spd
            if a.anim.reverse then
              a.anim.frame = a.anim.frame - 1
              if a.anim.frame < 1 then a.anim.frame = 1 end
            else
              a.anim.frame = a.anim.frame + 1
            end
            if not a.anim.reverse and a.anim.frame > animDef.frames then
              if a.anim.name == 'death' then
                -- finalize death: remove entity on next compact
                if not a.reviving and not a.undyingSoulRising then
                  a.anim.frame = animDef.frames
                  a.alive = false
                else
                  -- If reviving or rising as undying soul, keep it at the last frame of death until timer expires
                  a.anim.frame = animDef.frames
                end
              elseif animDef.loop then
                a.anim.frame = 1
              else
                -- Howl Orc: seamlessly chain attack/attack2 without idle gap while in melee
                if (a.anim.name == 'attack' or a.anim.name == 'attack2') and isHowl and a._meleeLoop then
                  local nextAnim = (a.anim.name == 'attack') and 'attack2' or 'attack'
                  a._lastAttackAnim = nextAnim
                  a.anim.name = nextAnim
                  a.anim.frame = 1
                  a.anim.t = 0

                  -- Howl Orc special finished
                elseif (a.anim.name == 'attack3') and isHowl then
                  a._howlPending = false
                  a._howlApplied = false
                  a.anim.name = 'idle'
                  a.anim.frame = 1
                  a.anim.t = 0
                elseif a._volleyFollowup then
                  a._volleyFollowup = false
                  a._isVolleyShot = true
                  a.anim.frame = 1
                  a.shotPending = true
                  a.anim.t = 0
                elseif isHealer and a.skill and a.skill.kind == 'HealingField' and a.skill.state == 'active' and a.anim.name == 'attack2' then
                  a.anim.name = 'idle'
                  a.anim.frame = 1
                  a.anim.t = 0
                  if a.skill then
                    a.skill._cycleState = 'pause'
                    a.skill._lastHealFrame = 0
                    a.skill._pauseT = a.skill.cyclePause or 0.45
                  end
                elseif isPriest and a.skill and a.skill.kind == 'HealingSanctuary' and a.skill.state == 'active' and a.anim.name == 'attack2' then
                  a.anim.name = 'idle'
                  a.anim.frame = 1
                  a.anim.t = 0
                  if a.skill then
                    a.skill._cycleState = 'pause'
                    a.skill._lastHealFrame = 0
                    a.skill._pauseT = a.skill.cyclePause or 0.45
                  end
                elseif isRangerAnim and a.anim.name == 'attack' then
                  -- Ranger: play reload animation after each attack (fits within cooldown window)
                  a.anim.name = 'reload'
                  a.anim.frame = 1
                  a.anim.t = 0
                else
                  a.anim.frame = animDef.frames
                  a.anim.name = 'idle'
                end
              end
            end

            -- Howl Orc: apply knockback and ASPD stack at attack3 frame 5 once per cast
            if isHowl and a._howlPending and (a.anim and a.anim.name == 'attack3') and (not a._howlApplied) then
              local triggerFrame = 5
              if (a.anim.frame or 1) >= triggerFrame then
                local r = 44
                local r2 = r * r
                local kickSpeed = 320
                local splashCount = 0
                for _, e in ipairs(self.enemies) do
                  if e.alive and not e.dying then
                    local ex, ey = e.x or 0, e.y or 0
                    local dx, dy = ex - (a.x or 0), ey - (a.y or 0)
                    local d2 = dx * dx + dy * dy
                    if d2 <= r2 and d2 > 0 then
                      local d = math.sqrt(d2)
                      local nx, ny = dx / d, dy / d
                      e._kb = e._kb or {}
                      e._kb.vx = (e._kb.vx or 0) + nx * kickSpeed
                      e._kb.vy = (e._kb.vy or 0) + ny * (kickSpeed * 0.35)
                      e._kb.t = 0.0
                      e._kb.dur = 0.30
                      if splashCount < 3 then
                        damageEnemy(e, (a.dmg or 5) * 2.0, a)
                        splashCount = splashCount + 1
                      end
                    end
                  end
                end

                -- Increase Howl Orc attack speed multiplicatively, with a cap (same as enemy)
                a._howlStacks = (a._howlStacks or 0) + 1
                local inc = 0.08
                local cap = 1.80
                a._baseAtkPeriod = a._baseAtkPeriod or a.atkPeriod or 0.90
                a._aspdMul = math.min(cap, (a._aspdMul or 1.0) * (1.0 + inc))
                a.atkPeriod = (a._baseAtkPeriod or a.atkPeriod or 0.90) / math.max(0.05, a._aspdMul)
                a.atkTicks = toTicks(a.atkPeriod)
                a._howlApplied = true
              end
            end
            -- Fire projectile for Archers and Mages when the release frame is reached
            local isBerserker = (a.kind == 'Orc Berserker' or a.kind == '오크 광전사' or a.skin == 'Orc Berserker')
            local isRaider = (a.kind == 'Orc Axe Raider' or a.kind == '오크 습격자' or a.skin == 'Orc Axe Raider')
            -- Convert natural attack to Multishot when TwinBolt is armed
            if a._twinBoltReady and a.shotPending then
              local ax2, ay2 = a.x or 0, a.y or 0
              local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
              local cdds = {}
              for _, e2 in ipairs(self.enemies) do
                if isNumericallyAlive(e2, a, self) then
                  local dx2 = (e2.x or 0) - ax2
                  local dy2 = (e2.y or 0) - ay2
                  local dist2 = dx2 * dx2 + dy2 * dy2
                  if dist2 <= (150 * 150) and (dx2 * faceSign) >= -8 then
                    local elen2 = math.sqrt(dist2)
                    local nx2 = (elen2 > 1e-5) and ((dx2 * faceSign) / elen2) or 1.0
                    local angc = math.acos(math.max(-1, math.min(1, nx2)))
                    if angc <= math.pi * 0.30 then
                      table.insert(cdds, { e = e2, dist2 = dist2 })
                    end
                  end
                end
              end
              if #cdds > 0 then
                table.sort(cdds, function(c1, c2) return c1.dist2 < c2.dist2 end)
                a._pendingTwinBolt = {
                  dmgMul  = a._twinBoltReady.dmgMul,
                  target1 = cdds[1].e,
                  target2 = cdds[2] and cdds[2].e or nil,
                }
                a._twinBoltReady = nil
                if a.skill and a.skill.kind == 'TwinBolt' then a.skill.cdT = 0.0 end
                a.shotPending = false  -- suppress normal arrow; twin bolts fire from spawn gate
              else
                a._twinBoltReady = nil -- no targets; discard and let cooldown refill
                if a.skill and a.skill.kind == 'TwinBolt' then a.skill.cdT = 0.0 end
              end
            end
            -- Suppress normal shot while Multishot arrows are staged for spawn
            if a._pendingTwinBolt then a.shotPending = false end
            -- Convert natural attack to TripleShot when armed
            if a._tripleShotReady and a.shotPending then
              local axTs, ayTs = a.x or 0, a.y or 0
              local faceSignTs = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
              local cddsTs = {}
              for _, eTs in ipairs(self.enemies) do
                if isNumericallyAlive(eTs, a, self) then
                  local dxTs = (eTs.x or 0) - axTs
                  local dyTs = (eTs.y or 0) - ayTs
                  local distTs = dxTs * dxTs + dyTs * dyTs
                  if distTs <= (150 * 150) and (dxTs * faceSignTs) >= -8 then
                    local elenTs = math.sqrt(distTs)
                    local nxTs = (elenTs > 1e-5) and ((dxTs * faceSignTs) / elenTs) or 1.0
                    local angcTs = math.acos(math.max(-1, math.min(1, nxTs)))
                    if angcTs <= math.pi * 0.30 then
                      table.insert(cddsTs, { e = eTs, distTs = distTs })
                    end
                  end
                end
              end
              if #cddsTs > 0 then
                table.sort(cddsTs, function(c1, c2) return c1.distTs < c2.distTs end)
                a._pendingTripleShot = {
                  dmgMul  = a._tripleShotReady.dmgMul,
                  target1 = cddsTs[1].e, -- nearest enemy; center arrow aims here
                }
                a._tripleShotReady = nil
                if a.skill and a.skill.kind == 'TripleShot' then a.skill.cdT = 0.0 end
                a.shotPending = false    -- suppress normal arrow; triple shot fires from spawn gate
              else
                a._tripleShotReady = nil -- no targets; discard and let cooldown refill
                if a.skill and a.skill.kind == 'TripleShot' then a.skill.cdT = 0.0 end
              end
            end
            -- Suppress normal shot while TripleShot arrows are staged for spawn
            if a._pendingTripleShot then a.shotPending = false end
            -- Convert to PrecisionShot at the START of attack cycle (frames 1-4) so holds happen in same cycle
            if a._precisionShotReady and not a._pendingPrecisionShot
                and a.anim and a.anim.name == 'attack' and (a.anim.frame or 1) <= 4 then
              local axPs, ayPs = a.x or 0, a.y or 0
              local faceSignPs = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
              local nearestPs, nearestDistPs
              for _, ePs in ipairs(self.enemies) do
                if isNumericallyAlive(ePs, a, self) then
                  local dxPs = (ePs.x or 0) - axPs
                  local dyPs = (ePs.y or 0) - ayPs
                  local distPs = dxPs * dxPs + dyPs * dyPs
                  if (dxPs * faceSignPs) >= -8 then
                    if not nearestDistPs or distPs < nearestDistPs then
                      nearestDistPs = distPs
                      nearestPs = ePs
                    end
                  end
                end
              end
              if nearestPs then
                a._pendingPrecisionShot = {
                  dmgMul = a._precisionShotReady.dmgMul,
                  target = nearestPs,
                }
              end
              a._precisionShotReady = nil
              if a.skill and a.skill.kind == 'PrecisionShot' then a.skill.cdT = 0.0 end
            end
            -- Suppress normal shot while PrecisionShot is staged for spawn
            if a._pendingPrecisionShot then a.shotPending = false end
            -- Convert to Headshot at the START of attack cycle (frames 1-2) so hold happens in same cycle
            if a._headshotReady and not a._pendingHeadshot
                and a.anim and a.anim.name == 'attack' and (a.anim.frame or 1) <= 2 then
              local axHs, ayHs = a.x or 0, a.y or 0
              local faceSignHs = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
              local nearestHs, nearestDistHs
              for _, eHs in ipairs(self.enemies) do
                if isNumericallyAlive(eHs, a, self) then
                  local dxHs = (eHs.x or 0) - axHs
                  local dyHs = (eHs.y or 0) - ayHs
                  local distHs = dxHs * dxHs + dyHs * dyHs
                  if (dxHs * faceSignHs) >= -8 then
                    if not nearestDistHs or distHs < nearestDistHs then
                      nearestDistHs = distHs
                      nearestHs = eHs
                    end
                  end
                end
              end
              if nearestHs then
                a._pendingHeadshot = {
                  dmgMul      = a._headshotReady.dmgMul,
                  bonusDmgMul = a._headshotReady.bonusDmgMul,
                  target      = nearestHs,
                }
              end
              a._headshotReady = nil
              if a.skill and a.skill.kind == 'Headshot' then a.skill.cdT = 0.0 end
            end
            -- Suppress normal shot while Headshot is staged for spawn
            if a._pendingHeadshot then a.shotPending = false end
            if (a.sym == 'A' or a.sym == 'M' or isBerserker or isRaider) and a.shotPending then -- 기병(H) currently melee, no projectile
              local isBoneMage = (a.sym == 'M')
                  and (
                    (a.subclass == '본메이지')
                    or (a.subclassName == '본메이지')
                    or (a.subclassKey == '본메이지')
                  )
              local isHealer = (a.sym == 'M')
                  and (
                    (a.subclass == '치유술사')
                    or (a.subclassName == '치유술사')
                    or (a.subclassKey == '치유술사')
                  )
              local isArchMage = (a.sym == 'M')
                  and (
                    (a.subclass == '대주술사')
                    or (a.subclassName == '대주술사')
                    or (a.subclassKey == '대주술사')
                  )
              local isElfSage = (a.sym == 'M')
                  and (
                    (a.subclass == '엘프 현자')
                    or (a.subclassName == '엘프 현자')
                    or (a.subclassKey == '엘프 현자')
                  )
              local isPrimitiveMage = (a.sym == 'M')
                  and (
                    (a.subclass == '원시법사')
                    or (a.subclassName == '원시법사')
                    or (a.subclassKey == '원시법사')
                  )
              local isLunaSage = (a.sym == 'M')
                  and (
                    (a.subclass == '루나 현자')
                    or (a.subclassName == '루나 현자')
                    or (a.subclassKey == '루나 현자')
                  )
              local isAntler = (a.sym == 'M')
                  and (
                    (a.subclass == '안틀러')
                    or (a.subclassName == '안틀러')
                    or (a.subclassKey == '안틀러')
                  )
              local isSkeletonMage = (a.sym == 'M')
                  and (
                    (a.subclass == '해골 마도사')
                    or (a.subclassName == '해골 마도사')
                    or (a.subclassKey == '해골 마도사')
                  )
              local isPriest = (a.sym == 'M')
                  and (
                    (a.subclass == '대사제')
                    or (a.subclassName == '대사제')
                    or (a.subclassKey == '대사제')
                  )
              local isMadosa = (a.sym == 'M')
                  and (
                    (a.subclass == '마도사')
                    or (a.subclassName == '마도사')
                    or (a.subclassKey == '마도사')
                  )
              local atkDef
              if isBoneMage and unit.animations.attack2 then
                atkDef = unit.animations.attack2
              elseif isHealer and unit.animations.attack2 then
                atkDef = unit.animations.attack2
              elseif isPriest and unit.animations.throw then
                atkDef = unit.animations.throw
              else
                atkDef = unit.animations.attack or { frames = 1 }
              end
              if a.anim.name == 'attack' or (isBoneMage and a.anim.name == 'attack2') or (isHealer and a.anim.name == 'attack2') or (isBerserker and a.anim.name == 'attack2') or (isRaider and a.anim.name == 'attack2') or (isPriest and a.anim.name == 'throw') then
                -- 명사수: release at frame 5; 암사수: release at frame 9; 기본 마법사: attack 8프레임; 본메이지: attack2 6프레임
                local frames = atkDef.frames or 1
                local isMyeong = (a.subclassKey == '명사수') or (a.subclassName == '명사수')
                local isAm = (a.subclassKey == '암사수') or (a.subclassName == '암사수')
                local isViolet = (a.subclassKey == '바이올') or (a.subclassName == '바이올') or (a.subclass == '바이올')
                local isVioletDoom = (a.subclassKey == '바이올렛 둠') or (a.subclassName == '바이올렛 둠') or
                    (a.subclass == '바이올렛 둠')
                local isElfArcher = (a.subclassKey == '엘프궁수') or (a.subclassName == '엘프궁수') or (a.subclass == '엘프궁수') or
                    (a.subclassKey == '엘프 궁수') or (a.subclassName == '엘프 궁수') or (a.subclass == '엘프 궁수')
                local isElfSharpshooter = (a.subclassKey == '엘프 사수') or (a.subclassName == '엘프 사수') or
                    (a.subclass == '엘프 사수')
                local isRanger = (a.subclassKey == '레인저') or (a.subclassName == '레인저') or (a.subclass == '레인저')
                local isHighElf = (a.subclassKey == '하이 엘프') or (a.subclassName == '하이 엘프') or (a.subclass == '하이 엘프')
                local isDeadeye = (a.subclassKey == '데드아이') or (a.subclassName == '데드아이') or (a.subclass == '데드아이')
                local isArcher02 = (a.sym == 'A')
                    and (self.assets and self.assets.units and self.assets.units.MiniArcherMan02)
                    and (unit == self.assets.units.MiniArcherMan02)
                local isLongbowman = (a.subclassKey == '장궁병') or (a.subclassName == '장궁병') or (a.subclass == '장궁병')
                    or
                    ((a.sym == 'A') and self.assets and self.assets.units and self.assets.units.MiniArcherMan03 and (unit == self.assets.units.MiniArcherMan03))
                local isScout = (a.subclassKey == '정찰병') or (a.subclassName == '정찰병') or (a.subclass == '정찰병')
                local desired = frames
                if isMyeong then
                  desired = 5
                elseif isAm then
                  desired = 9
                elseif isElfSharpshooter then
                  -- 엘프 사수: fire arrow on attack frame 11
                  desired = 11
                elseif isElfArcher then
                  -- 엘프궁수: fire arrow on attack frame 8
                  desired = 8
                elseif isArcher02 then
                  -- MiniArcherMan02: fire arrow on attack frame 3
                  desired = 3
                elseif isRanger then
                  -- 레인저: fire bullet on attack frame 3
                  desired = 3
                elseif isDeadeye then
                  -- 데드아이: fire bullet on attack frame 3
                  desired = 3
                elseif isBoneMage then
                  desired = 6
                elseif isHealer then
                  desired = 5 -- 치유술사: fire arrow on attack2 frame 5
                elseif isPriest then
                  desired = 5 -- 대사제: fire projectile on throw frame 5
                elseif isMadosa then
                  desired = 6 -- 마도사: elfmagic 발사체, attack 6프레임
                elseif isSkeletonMage then
                  desired = 4
                elseif a.sym == 'M' then
                  desired = 8
                elseif isBerserker then
                  desired = 3
                elseif isRaider then
                  desired = 3
                end -- H excluded (melee)
                local releaseFrame = math.min(desired, frames)
                if a.sym == 'A' and (a.anim.name == 'attack') and (not a._archerShotSfxPlayed) then
                  local sfxFrame = math.min(5, frames)
                  if (a.anim.frame or 1) >= sfxFrame then
                    local sfx = self.assets and self.assets.audio and self.assets.audio.slashAttackArcher1
                    if sfx then
                      local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
                      local baseGain = (self.assets and self.assets.audioBaseGain and self.assets.audioBaseGain.slashAttackArcher1) or
                          1.0
                      -- Pitch random: ±2% ~ ±4%
                      local mag = 0.02 + love.math.random() * 0.02
                      local sign = (love.math.random() < 0.5) and -1 or 1
                      local pitch = 1.0 + sign * mag
                      -- Volume random: ±1 dB
                      local db = (love.math.random() * 2.0 - 1.0)
                      local volMul = math.pow(10, db / 20)
                      if sfx.setVolume then sfx:setVolume(baseVol * baseGain * volMul) end
                      if sfx.setPitch then sfx:setPitch(pitch) end
                      if sfx.isPlaying and sfx:isPlaying() then sfx:stop() end
                      if sfx.play then sfx:play() end
                    end
                    a._archerShotSfxPlayed = true
                  end
                end
                if (a.anim.frame or 1) >= releaseFrame then
                  local target = a.pendingTarget
                  if not (target and isNumericallyAlive(target, a, self)) then
                    -- Fallback respects ally targeting preference
                    -- 재탐색도 감지 경계 적용
                    do
                      local detectX
                      if not self.allyDetectUnlocked then
                        do
                          local cfg = self.ui and self.ui.battle
                          if cfg then
                            local isBack = (a.role == 'archer')
                            local px = (isBack and cfg.enemyDetectXPxBack) or cfg.enemyDetectXPxFront
                            if px == nil then px = cfg.enemyDetectXPx end
                            if px ~= nil and type(px) == 'number' then
                              detectX = (self.area and self.area.x or 0) + px
                            else
                              local frac = (isBack and cfg.enemyDetectXFracBack) or cfg.enemyDetectXFracFront
                              if frac == nil then frac = cfg.enemyDetectXFrac end
                              if frac == nil then frac = 0.70 end
                              if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
                              detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * frac
                            end
                          else
                            detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * 0.70
                          end
                        end
                      end
                      local filtered = {}
                      local isTimelessA = isTimeless(a)
                      for _, e in ipairs(self.enemies) do
                        if e.alive and not e.dying then
                          local withinDetectGate
                          if self.allyDetectUnlocked then
                            withinDetectGate = true
                          else
                            local withinDetectGateValue = (e.x or 0) <= detectX
                            if withinDetectGateValue then self.allyDetectUnlocked = true end
                            withinDetectGate = self.allyDetectUnlocked or withinDetectGateValue
                          end

                          if isNumericallyAlive(e, a, self) then
                            local dx = (e.x or 0) - (a.x or 0)
                            local enemyRange = (e.distance or 50)
                            local allyRange = (a.distance or 50)
                            local extendedRange = math.max(allyRange, enemyRange, 140)
                            local horizClose = math.abs(dx) <= extendedRange
                            if withinDetectGate or horizClose or (timeStopActive and isTimelessA) then
                              filtered[#filtered + 1] = e
                            end
                          end
                        end
                      end
                      target = (#filtered > 0) and ({ pickTargetForAlly(a, filtered) })[1] or nil
                    end
                  end
                  if target and isNumericallyAlive(target, a, self) then
                    local startX, startY
                    -- Use rank-aware unit bounds for release position
                    if unit and unit.bounds and (unit.bounds.attack or unit.bounds.attack2) then
                      local animBounds = unit.bounds.attack
                      if a.anim and a.anim.name == 'attack2' and unit.bounds.attack2 then
                        animBounds = unit.bounds.attack2
                      end
                      local maxFrame = #animBounds
                      local idx = math.max(1, math.min(a.anim.frame or maxFrame, maxFrame))
                      local b = animBounds[idx] or animBounds[maxFrame]
                      local frameW = unit.frameW or 32
                      local frameH = unit.frameH or 32
                      local scale = allySize / (frameW > 0 and frameW or 32)
                      local baseX = (a.x or 0) - allySize / 2
                      local baseY = (a.y or 0) - allySize / 2
                      local facing = a._attackFacing or a.facing or 1
                      local localX
                      if b then
                        if facing < 0 then
                          localX = frameW - ((b.x or 0) + (b.w or frameW))
                        else
                          localX = (b.x or 0) + (b.w or frameW)
                        end
                      else
                        localX = frameW * ((facing < 0) and 0.25 or 0.75)
                      end
                      local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
                      startX = baseX + localX * scale
                      startY = baseY + localY * scale
                      -- Bone Mage: raise projectile origin slightly for visual clarity
                      if isBoneMage then
                        startY = startY - math.floor(allySize * 0.15 + 0.5)
                      end
                      -- Arch Mage: raise projectile origin slightly
                      if isArchMage then
                        startY = startY - math.floor(allySize * 0.08 + 0.5)
                      end
                      -- Luna Sage: raise projectile origin slightly (subtle)
                      if isLunaSage then
                        startY = startY - math.floor(allySize * 0.06 + 0.5)
                      end
                      -- Priest: lower projectile origin (throw animation releases lower)
                      if isPriest then
                        startY = startY + math.floor(allySize * 0.20 + 0.5)
                      end
                    else
                      -- Fallback geometric placement toward target
                      local dx, dy = (target.x - a.x), (target.y - a.y)
                      local d = math.sqrt(dx * dx + dy * dy)
                      local nx, ny = 1, 0
                      if d > 1e-5 then nx, ny = dx / d, dy / d end
                      startX = a.x + nx * (allyHalf * 0.35)
                      startY = a.y + ny * (allyHalf * 0.10)
                      if isBoneMage then
                        startY = startY - math.floor(allySize * 0.15 + 0.5)
                      end
                      if isArchMage then
                        startY = startY - math.floor(allySize * 0.08 + 0.5)
                      end
                      if isLunaSage then
                        startY = startY - math.floor(allySize * 0.06 + 0.5)
                      end
                      if isPriest then
                        startY = startY + math.floor(allySize * 0.20 + 0.5)
                      end
                    end
                    local targetX, targetY
                    if target.colX and target.colY and target.colW and target.colH then
                      targetX = target.colX + target.colW * 0.5
                      targetY = target.colY + target.colH * 0.5
                    else
                      targetX = target.x
                      targetY = target.y
                    end
                    -- Scale arrow sprite based on current unit frame size (usually 32)
                    local projScale = allySize / ((unit and unit.frameW) or 32)
                    -- Projectile asset resolution:
                    -- Mage 기본: HumanMagic
                    -- 본메이지: BoneMagic
                    -- Mage rank3+ (현자 엘프): ElfMagic
                    -- 암사수: AbyssArrow, 엘프궁수: ElfArrow, 기타 궁수: HumanArrow (H melee only)
                    local assetName
                    local projAnimFrames
                    if isBerserker or isRaider then
                      assetName = 'OrcAxe'
                    elseif a.sym == 'M' then
                      local r = tonumber(a.rank or 1) or 1
                      local isBoneMage = (a.subclass == '본메이지')
                          or (a.subclassName == '본메이지')
                          or (a.subclassKey == '본메이지')
                      local isElfMage = (a.subclass == '엘프 주술사')
                          or (a.subclassName == '엘프 주술사')
                          or (a.subclassKey == '엘프 주술사')
                          or (a.subclass == '엘프법사')
                          or (a.subclassName == '엘프법사')
                          or (a.subclassKey == '엘프법사')
                          or (a.subclass == '야생법사')
                          or (a.subclassName == '야생법사')
                          or (a.subclassKey == '야생법사')
                      local isShadowSorcerer = (a.subclass == '암흑술사')
                          or (a.subclassName == '암흑술사')
                          or (a.subclassKey == '암흑술사')
                          or (a.name == '암흑술사')
                          or (a.name == '암흑술사 (Shadow Sorcerer)')

                      if isArchMage then
                        assetName = 'HumanMagic'
                        projScale = projScale * 1.10
                      elseif isLunaSage then
                        assetName = '루나 현자 발사체'
                        projAnimFrames = 4
                      elseif isAntler then
                        assetName = '안틀러 발사체'
                        projAnimFrames = 5
                      elseif isMadosa and self.assets and self.assets.projectiles and self.assets.projectiles.ElfMagic then
                        assetName = 'ElfMagic'
                      elseif (isElfSage or isPrimitiveMage) and self.assets and self.assets.projectiles and self.assets.projectiles.ElfMagic then
                        assetName = 'ElfMagic'
                        projScale = projScale * 1.10
                      elseif isSkeletonMage and self.assets and self.assets.projectiles and self.assets.projectiles.BoneGreenSpell then
                        assetName = 'BoneGreenSpell'
                      elseif isBoneMage and self.assets and self.assets.projectiles and self.assets.projectiles.BoneMagic then
                        assetName = 'BoneMagic'
                      elseif isShadowSorcerer then
                        -- Check if Dark Bullet skill is ready
                        if a.skill and a.skill.kind == 'DarkBullet' and a.skill.ready then
                          assetName = 'ShadowSorcererAttack2'
                          a.skill.ready = false
                          a.skill.cdT = 0
                          -- Apply damage multiplier for this shot
                          a._dmgBuffMul = (a._dmgBuffMul or 1.0) * (a.skill.dmgMul or 1.70)
                          -- We need to reset this multiplier after spawnArrow call, but spawnArrow uses it immediately.
                          -- Actually, spawnArrow takes dmg as argument. We can modify the dmg passed to spawnArrow.
                        elseif self.assets and self.assets.projectiles and self.assets.projectiles.ShadowSorcererAttack then
                          assetName = 'ShadowSorcererAttack'
                        else
                          assetName = 'HumanMagic'
                        end
                      elseif isElfMage and self.assets and self.assets.projectiles and self.assets.projectiles.ElfMagic then
                        assetName = 'ElfMagic'
                      elseif isPriest and self.assets and self.assets.projectiles and self.assets.projectiles.HealerProjectile then
                        assetName = 'HealerProjectile'
                      elseif isHealer then
                        assetName = 'HumanMagic'
                      else
                        assetName = 'HumanMagic'
                      end
                    else
                      if isViolet or isVioletDoom then
                        assetName = 'AbyssArrow'
                      elseif isAm then
                        assetName = 'AbyssArrow'
                      elseif isElfSharpshooter then
                        assetName = 'ElfPurpleArrow'
                      elseif isHighElf and self.assets and self.assets.projectiles and self.assets.projectiles.ElfPurpleArrow then
                        assetName = 'ElfPurpleArrow'
                      elseif isRanger and self.assets and self.assets.projectiles and self.assets.projectiles.RangerBullet then
                        assetName = 'RangerBullet'
                      elseif isDeadeye and self.assets and self.assets.projectiles and self.assets.projectiles.RangerBullet then
                        assetName = 'RangerBullet'
                      elseif isElfArcher and self.assets and self.assets.projectiles and self.assets.projectiles.ElfArrow then
                        assetName = 'ElfArrow'
                      elseif isScout and self.assets and self.assets.projectiles and self.assets.projectiles.HumanArrow3 then
                        assetName = 'HumanArrow3'
                      elseif isLongbowman and self.assets and self.assets.projectiles and self.assets.projectiles.HumanArrow3 then
                        assetName = 'HumanArrow3'
                      else
                        assetName = 'HumanArrow'
                      end
                    end

                    -- Imprint: Overdrive (오버드라이브)
                    -- If active (from kill), boost damage by 75% and consume
                    local overdriveMul = 1.0
                    local overdriveChop = false
                    if a._overdriveActive then
                      local boost = 0.75
                      if a.imprints then
                        for _, imp in pairs(a.imprints) do
                          if imp.id == 'overdrive' and imp.stats and imp.stats.killDamageBoost then
                            boost = imp.stats.killDamageBoost
                            break
                          end
                        end
                      end
                      overdriveMul = 1.0 + boost
                      a._overdriveActive = false
                      -- Defer the Dark Swordsman-style diagonal slash until the projectile actually deals damage.
                      overdriveChop = true
                    end

                    local dmgMul = (a._dmgBuffMul or 1.0) * getItemAtkMul(self) * (a._forestDmgMul or 1.0) * overdriveMul
                    -- If using Dark Bullet, apply skill multiplier locally
                    if assetName == 'ShadowSorcererAttack2' and a.skill and a.skill.kind == 'DarkBullet' then
                      dmgMul = dmgMul * (a.skill.dmgMul or 1.70)
                      -- Revert the _dmgBuffMul modification if I did it above (I didn't apply it to 'a' permanently)
                    end
                    local projDmg = (a.dmg or 5) * dmgMul

                    -- Imprint: Volley (연사) — every Nth Archer attack, fire one extra hit at same target.
                    local hasVolley = false
                    local volleyEvery = 3
                    local volleyFrac = 0.40
                    if a.imprints then
                      for _, imp in pairs(a.imprints) do
                        if imp and imp.id == 'volley' then
                          hasVolley = true
                          if imp.stats then
                            volleyEvery = tonumber(imp.stats.every) or volleyEvery
                            volleyFrac = tonumber(imp.stats.extraHitFrac) or volleyFrac
                          end
                          break
                        end
                      end
                    end

                    if a._isVolleyShot then
                      projDmg = math.max(0, math.floor(projDmg * volleyFrac + 0.5))
                    end

                    local pierceProc = rollBasicPierceProc(a)

                    local isBrace = false
                    if a._braceShotBoosted then
                      local bMult = getBraceMult(a)
                      projDmg = projDmg * bMult
                      a._braceShotBoosted = nil
                      isBrace = true
                    end
                    if a._isBraceAttack then
                      a._braceNextHit = false    -- Clear damage boost
                      a._braceVFXVisible = false -- Clear VFX at release
                      a._isBraceAttack = false
                    end
                    if a._bracePendingPrime then
                      a._braceNextHit = true
                      a._braceVFXVisible = false
                      a._bracePendingPrime = nil
                    end
                    spawnArrow(startX, startY, targetX, targetY, projDmg, projScale, assetName, {
                      isBrace = isBrace,
                      owner = a,
                      overdriveChop = overdriveChop,
                      pierce = pierceProc,
                      knockback = a._knockbackNextShot,
                      animFrames = projAnimFrames
                    })
                    a._knockbackNextShot = nil

                    if a._isVolleyShot then
                      a._isVolleyShot = false
                    elseif hasVolley and volleyEvery and volleyEvery > 0 then
                      a._volleyShotCount = (a._volleyShotCount or 0) + 1
                      if (a._volleyShotCount % volleyEvery) == 0 then
                        a._volleyFollowup = true
                      end
                    end
                  end
                  a.shotPending = false
                  if not a._volleyFollowup then
                    a.pendingTarget = nil
                  end
                end
              elseif a.anim.name ~= 'attack' and a.anim.name ~= 'attack2' and a.anim.name ~= 'throw' then
                a.shotPending = false
                a.pendingTarget = nil
                a._attackTargetIsMarked = false
              end
            end
            -- Black Rain frame gate: when playing attack3 and reaching frame 12, spawn abyssarrow2 above targets
            if a.skill and a.skill.kind == 'BlackRain' and a.skill.state == 'casting' and a.anim.name == 'attack3' then
              local s = a.skill
              if not s.spawned then
                local unit = getUnitAssetForAlly(a)
                local atk3 = unit and unit.animations and unit.animations.attack3 or { frames = 14 }
                local triggerFrame = 12
                local cur = a.anim.frame or 1
                if cur >= triggerFrame then
                  -- Spawn a SINGLE projectile (sprite shows 3 arrows) above an anchor even if original target died
                  local projScale = allySize / (((unit and unit.frameW) or 32))
                  local dmg = math.max(0,
                    math.floor((a.dmg or 0) * (s.frac or 0.40) * getItemAtkMul(self) * (a._forestDmgMul or 1.0) + 0.5))
                  -- Choose anchor: first alive captured target -> nearest alive enemy -> fallback to ally lane
                  local anch = nil
                  if s.targets and #s.targets > 0 then
                    for i = 1, #s.targets do
                      if isNumericallyAlive(s.targets[i], a, self) then
                        anch = s.targets[i]; break
                      end
                    end
                  end
                  if not anch then
                    local detectX
                    if not self.allyDetectUnlocked then
                      do
                        local cfg = self.ui and self.ui.battle
                        if cfg then
                          local isBack = (a.role == 'archer')
                          local px = (isBack and cfg.enemyDetectXPxBack) or cfg.enemyDetectXPxFront
                          if px == nil then px = cfg.enemyDetectXPx end
                          if px ~= nil and type(px) == 'number' then
                            detectX = (self.area and self.area.x or 0) + px
                          else
                            local frac = (isBack and cfg.enemyDetectXFracBack) or cfg.enemyDetectXFracFront
                            if frac == nil then frac = cfg.enemyDetectXFrac end
                            if frac == nil then frac = 0.70 end
                            if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
                            detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * frac
                          end
                        else
                          detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * 0.70
                        end
                      end
                    end
                    local filtered = {}
                    local isTimelessA = isTimeless(a)
                    for _, e in ipairs(self.enemies) do
                      if e.alive and not e.dying then
                        local withinDetectGate
                        if self.allyDetectUnlocked then
                          withinDetectGate = true
                        else
                          local withinDetectGateValue = (e.x or 0) <= detectX
                          if withinDetectGateValue then self.allyDetectUnlocked = true end
                          withinDetectGate = self.allyDetectUnlocked or withinDetectGateValue
                        end

                        if isNumericallyAlive(e, a, self) then
                          local dx = (e.x or 0) - (a.x or 0)
                          local enemyRange = (e.distance or 50)
                          local allyRange = (a.distance or 50)
                          local extendedRange = math.max(allyRange, enemyRange, 140)
                          local horizClose = math.abs(dx) <= extendedRange
                          if withinDetectGate or horizClose or (timeStopActive and isTimelessA) then
                            filtered[#filtered + 1] = e
                          end
                        end
                      end
                    end
                    anch = (#filtered > 0) and ({ pickTargetForAlly(a, filtered) })[1] or nil
                  end
                  local tx, headY, feetY
                  if anch then
                    if anch.colX and anch.colY and anch.colW and anch.colH then
                      tx = anch.colX + anch.colW * 0.5
                      headY = anch.colY
                      feetY = anch.colY + anch.colH
                    else
                      tx = anch.x
                      headY = anch.y - enemyHalf
                      feetY = anch.y + enemyHalf
                    end
                  else
                    -- Fallback: no enemies alive; place in front of ally on the ground band
                    tx = a.x
                    feetY = bandBot - 1
                    headY = feetY - enemyHalf * 2
                  end
                  -- Spawn higher above the head for clearer telegraph (raise further)
                  local hoverY = headY - math.floor(48)
                  -- Pass the captured target list (may be nil); impact will use AoE around landing
                  spawnAbyssArrow2(tx, hoverY, feetY, dmg, projScale, s.targets)
                  -- End cast immediately after spawning
                  s.spawned = true
                  s.state = nil; s.castT = 0; s.cdT = 0
                  a._suppressAttack = false
                  a._casting = false
                end
              end
            end
          end
          -- Eldguard Sanctified Strike VFX gate: spawn white cross at enemy on attack frame 5
          if a.skill and a.skill.kind == 'SanctifiedStrike' and a._sanctFlash and a._sanctFlash.pending then
            if a.anim and a.anim.name == 'attack' then
              local triggerFrame = 5
              if (a.anim.frame or 1) >= triggerFrame then
                local tgt = a._sanctFlash.target
                if not (tgt and tgt.alive) then
                  do
                    local detectX
                    if not self.allyDetectUnlocked then
                      do
                        local cfg = self.ui and self.ui.battle
                        if cfg then
                          local isBack = (a.role == 'archer')
                          local px = (isBack and cfg.enemyDetectXPxBack) or cfg.enemyDetectXPxFront
                          if px == nil then px = cfg.enemyDetectXPx end
                          if px ~= nil and type(px) == 'number' then
                            detectX = (self.area and self.area.x or 0) + px
                          else
                            local frac = (isBack and cfg.enemyDetectXFracBack) or cfg.enemyDetectXFracFront
                            if frac == nil then frac = cfg.enemyDetectXFrac end
                            if frac == nil then frac = 0.70 end
                            if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
                            detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * frac
                          end
                        else
                          detectX = (self.area and self.area.x or 0) + (self.area and self.area.w or 0) * 0.70
                        end
                      end
                    end
                    local filtered = {}
                    local isTimelessA = isTimeless(a)
                    for _, e in ipairs(self.enemies) do
                      if e.alive and not e.dying then
                        local withinDetectGate
                        if self.allyDetectUnlocked then
                          withinDetectGate = true
                        else
                          local withinDetectGateValue = (e.x or 0) <= detectX
                          if withinDetectGateValue then self.allyDetectUnlocked = true end
                          withinDetectGate = self.allyDetectUnlocked or withinDetectGateValue
                        end

                        if isNumericallyAlive(e, a, self) then
                          local dx = (e.x or 0) - (a.x or 0)
                          local enemyRange = (e.distance or 50)
                          local allyRange = (a.distance or 50)
                          local extendedRange = math.max(allyRange, enemyRange, 140)
                          local horizClose = math.abs(dx) <= extendedRange
                          if withinDetectGate or horizClose or (timeStopActive and isTimelessA) then
                            filtered[#filtered + 1] = e
                          end
                        end
                      end
                    end
                    tgt = (#filtered > 0) and ({ pickTargetForAlly(a, filtered) })[1] or nil
                  end
                end
                if tgt then
                  local tx, ty, fixedS = computePreciseMarkAnchor(tgt)
                  -- Precompute constant geometry so shape never changes over time
                  local S              = math.max(16, math.floor((fixedS or 32) + 0.5))
                  -- Larger cross: increase arm half-length and thickness multipliers further
                  local len            = math.max(8, math.floor(S * 0.34 + 0.5))
                  local th             = math.max(3, math.floor(S * 0.14 + 0.5))
                  if th > len then th = math.max(2, len - 1) end
                  self.vfx = self.vfx or {}
                  table.insert(self.vfx,
                    {
                      kind = 'sanctified_flash',
                      t = 0,
                      dur = 0.40,
                      x = tx,
                      y = ty,
                      s = S,
                      len = len,
                      th =
                          th
                    })
                end
                a._sanctFlash.pending = false
                a._sanctFlash.done = true
              end
            else
              -- If animation changed before trigger, cancel pending to avoid desync
              a._sanctFlash.pending = false
              a._sanctFlash.done = true
            end
          end
        end
      end
    end

    -- Duelist delayed damage gate: apply stored hit at attack frame
    -- Rank 1 (결투사): frame 3
    -- Rank 2+ (황제): frame 6
    -- Ent / Victor (엔트·빅터): frame 3
    -- Ent Lord (엔트로드, attack 6f): frame 4
    -- Frankenstein (프랑켄슈타인, attack 8f): frame 5
    -- Pirate King (해적왕): frame 3
    -- Warlord (검황): frame 7
    -- Darklord (암흑장군): frame 3 (5 frames total)
    -- Wood Warden (우드워든 / 03MiniPrinceMan_hp03): frame 4
    for _, a in ipairs(self.allies) do
      local isSwordEmperor = a and (a.subclass == '검성제' or a.subclassName == '검성제' or a.subclassKey == '검성제')
      if a.alive and a.sym == 'D' and a._pendingDuelistHit and a.anim and (a.anim.name == 'attack' or (isSwordEmperor and a.anim.name == 'attack2')) then
        local frame = a.anim.frame or 1
        local trigger = 3
        local r = (a.rank or a.star or 1)
        if r >= 2 then trigger = 6 end
        if a.subclass == '엔트' or a.subclassName == '엔트' or a.subclassKey == '엔트'
            or a.subclass == '빅터' or a.subclassName == '빅터' or a.subclassKey == '빅터' then trigger = 3 end
        if a.subclass == '엔트로드' or a.subclassName == '엔트로드' or a.subclassKey == '엔트로드' then trigger = 4 end
        if a.subclass == '프랑켄슈타인' or a.subclassName == '프랑켄슈타인' or a.subclassKey == '프랑켄슈타인' then trigger = 5 end
        if a.subclass == '해적왕' or a.subclassName == '해적왕' or a.subclassKey == '해적왕' then trigger = 3 end
        if a.subclass == '검황' then trigger = 7 end
        if a.subclass == '암흑장군' then trigger = 3 end
        if a.subclass == '망령' or a.subclassName == '망령' or a.subclassKey == '망령' then trigger = 4 end
        if a.subclass == '성황' or a.subclassName == '성황' or a.subclassKey == '성황' then trigger = 3 end
        if a.subclass == '검성제' or a.subclassName == '검성제' or a.subclassKey == '검성제' then trigger = 3 end
        if a.subclass == '글로리' or a.subclassName == '글로리' or a.subclassKey == '글로리' or r == 4 then trigger = 3 end
        if a.subclass == '루시엘' or a.subclassName == '루시엘' or a.subclassKey == '루시엘' then trigger = 3 end
        if a.subclass == '글룸' or a.subclassName == '글룸' or a.subclassKey == '글룸' then trigger = 4 end
        if a.subclass == '베테랑' or a.subclassName == '베테랑' or a.subclassKey == '베테랑' then trigger = 4 end
        if a.subclass == '장군' or a.subclassName == '장군' or a.subclassKey == '장군' then trigger = 4 end
        local isWoodWarden = (a.subclass == '우드워든')
            or (a.subclassName == '우드워든')
            or (a.subclassKey == '우드워든')
            or (a.subclass == '우드워든 (Wood Warden)')
            or (a.subclassName == '우드워든 (Wood Warden)')
            or (a.subclassKey == '우드워든 (Wood Warden)')
        if isWoodWarden then trigger = 4 end
        if frame >= trigger then
          local info = a._pendingDuelistHit
          local target = info.target
          if not (target and target.alive) then
            target = ({ findNearest(a, self.enemies) })[1]
          end
          if target and target.alive then
            local isFrankenstein = a.subclass == '프랑켄슈타인' or a.subclassName == '프랑켄슈타인' or a.subclassKey == '프랑켄슈타인'
            local isVictor = a.subclass == '빅터' or a.subclassName == '빅터' or a.subclassKey == '빅터'
            local hitDmg = info.dmg or (a.dmg or 5)

            local function victorInCleaveRange(attacker, e)
              if not (e and isNumericallyAlive(e, attacker, self)) then return false end
              local face = attacker._attackFacing or attacker.facing or 1
              if face == 0 then face = 1 end
              local ax, ay = attacker.x or 0, attacker.y or 0
              local dx = (e.x or 0) - ax
              local dy = (e.y or 0) - ay
              local distStat = tonumber(attacker.distance or 60) or 60
              local maxR = math.min(88, distStat + 20)
              if dx * face < -12 then return false end
              if math.abs(dy) > 28 then return false end
              if dx * dx + dy * dy > maxR * maxR then return false end
              return true
            end

            local chopVfxTarget = target
            if isVictor then
              local seen = {}
              local hitList = {}
              if victorInCleaveRange(a, target) then
                hitList[#hitList + 1] = target
                seen[target] = true
              end
              local cand = {}
              for _, e in ipairs(self.enemies) do
                if not seen[e] and victorInCleaveRange(a, e) then
                  local dx = (e.x or 0) - (a.x or 0)
                  local dy = (e.y or 0) - (a.y or 0)
                  cand[#cand + 1] = { e = e, d2 = dx * dx + dy * dy }
                end
              end
              table.sort(cand, function(A, B) return A.d2 < B.d2 end)
              for i = 1, #cand do
                if #hitList >= 3 then break end
                hitList[#hitList + 1] = cand[i].e
                seen[cand[i].e] = true
              end
              chopVfxTarget = hitList[1] or target
              for _, ehit in ipairs(hitList) do
                damageEnemy(ehit, hitDmg, a)
              end
              if chopVfxTarget and victorInCleaveRange(a, chopVfxTarget) then
                spawnMeleePierceProjectile(a, chopVfxTarget, hitDmg)
              end
            elseif not isFrankenstein then
              damageEnemy(target, hitDmg, a)
              spawnMeleePierceProjectile(a, target, hitDmg)
            end
            if isFrankenstein then
              local frankPierce = nil
              if not a.isUndyingSoul and hasImprintId(a, 'pierce') then
                local n = getPierceParams(a)
                if n > 0 then frankPierce = { additionalHits = n } end
              end
              self.projectiles = self.projectiles or {}
              local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
              table.insert(self.projectiles, {
                kind       = 'projectile',
                asset      = 'BladeWaveFrankenstein',
                x          = (a.x or 0) + 14 * faceSign,
                y          = (a.y or 0) + 16,
                vx         = 90 * faceSign,
                vy         = 0,
                rot        = 0,
                scale      = 2,
                flipX      = faceSign < 0,
                frame      = 1,
                animT      = 0,
                alive      = true,
                side       = 'ally',
                owner      = a,
                dmg        = hitDmg,
                pierce     = frankPierce,
                maxTargets = 4,
                hitTargets = {},
                life       = 2.0,
              })
            end
            if info.overdriveChop and self.vfx and chopVfxTarget then
              local txc, tyc
              if chopVfxTarget.colX and chopVfxTarget.colY and chopVfxTarget.colW and chopVfxTarget.colH then
                txc = chopVfxTarget.colX + (chopVfxTarget.colW or 0) * 0.5
                tyc = chopVfxTarget.colY + (chopVfxTarget.colH or 0) * 0.5
              else
                txc, tyc = chopVfxTarget.x, chopVfxTarget.y
              end
              -- Stronger squash for Overdrive impact feel
              chopVfxTarget.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
              if txc and tyc then
                local ang = -math.pi * 0.25
                local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                local w = 3
                local col = { 1.00, 0.90, 0.60 }
                table.insert(self.vfx,
                  { kind = 'riposte_chop', t = 0, dur = 0.20, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
              end
            end
          end
          a._pendingDuelistHit = nil
          if a._isBraceAttack then
            a._braceNextHit = false
            a._braceVFXVisible = false
            a._isBraceAttack = false
          end
        end
      end
    end

    -- Warrior delayed damage gate: apply stored hit at attack frame (엘프기사/철퇴병/염투사/베일 use frame 4; 스펙터/라이스 use frame 5)
    for _, a in ipairs(self.allies) do
      if a.alive and a.sym == 'W' and a._pendingWarriorHit and a.anim and (a.anim.name == 'attack' or a.anim.name == 'attack2') then
        local frame = a.anim.frame or 1
        local frameGate = 3
        if a.subclass == '엘프기사' or a.subclassName == '엘프기사' or a.subclassKey == '엘프기사'
            or a.subclass == '철퇴병' or a.subclassName == '철퇴병' or a.subclassKey == '철퇴병'
            or a.subclass == '염투사' or a.subclassName == '염투사' or a.subclassKey == '염투사'
            or a.subclass == '베일' or a.subclassName == '베일' or a.subclassKey == '베일' then
          frameGate = 4
        end
        if a.subclass == '스펙터' or a.subclassName == '스펙터' or a.subclassKey == '스펙터'
            or a.subclass == '라이스' or a.subclassName == '라이스' or a.subclassKey == '라이스' then
          frameGate = 5
        end
        if frame >= frameGate then
          local info = a._pendingWarriorHit
          local target = info.target
          if not (target and target.alive) then
            target = ({ findNearest(a, self.enemies) })[1]
          end
          if target and target.alive then
            damageEnemy(target, info.dmg or (a.dmg or 5), a, info.knockback)
            spawnMeleePierceProjectile(a, target, info.dmg or (a.dmg or 5), info.knockback)

            if info.overdriveChop and self.vfx and target then
              local txc, tyc
              if target.colX and target.colY and target.colW and target.colH then
                txc = target.colX + (target.colW or 0) * 0.5
                tyc = target.colY + (target.colH or 0) * 0.5
              else
                txc, tyc = target.x, target.y
              end
              -- Stronger squash for Overdrive impact feel
              target.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
              if txc and tyc then
                local ang = -math.pi * 0.25
                local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                local w = 3
                local col = { 1.00, 0.90, 0.60 }
                table.insert(self.vfx,
                  { kind = 'riposte_chop', t = 0, dur = 0.20, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
              end
            end
          end
          a._pendingWarriorHit = nil
          if a._isBraceAttack then
            a._braceNextHit = false
            a._braceVFXVisible = false
            a._isBraceAttack = false
          end
        end
      end
    end

    -- Spearman delayed damage gate: apply stored hit at attack frame
    for _, a in ipairs(self.allies) do
      if a.alive and a.sym == 'S' and a._pendingSpearHit then
        if a.anim and a.anim.name == 'attack' then
          local frame = a.anim.frame or 1
          local frameGate = 4
          if a.subclass == '보병' or a.subclassName == '보병' or a.subclassKey == '보병' then
            frameGate = 5
          elseif a.subclass == '엘프 보병' or a.subclassName == '엘프 보병' or a.subclassKey == '엘프 보병' then
            frameGate = 5
          elseif a.subclass == '하이 엘프 보병' or a.subclassName == '하이 엘프 보병' or a.subclassKey == '하이 엘프 보병' then
            frameGate = 5
          elseif a.subclass == '엘프창병' or a.subclassName == '엘프창병' or a.subclassKey == '엘프창병' then
            frameGate = 5
          elseif a.subclass == '무법자' or a.subclassName == '무법자' or a.subclassKey == '무법자' then
            frameGate = 4
          elseif a.subclass == '약탈자' or a.subclassName == '약탈자' or a.subclassKey == '약탈자' then
            frameGate = 3
          elseif a.subclass == '소울 리퍼' or a.subclassName == '소울 리퍼' or a.subclassKey == '소울 리퍼' then
            frameGate = 5
          elseif a.subclass == '나이트메어' or a.subclassName == '나이트메어' or a.subclassKey == '나이트메어' then
            frameGate = 3
          end
          if frame >= frameGate then
            local info = a._pendingSpearHit
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a, info.knockback)
              spawnMeleePierceProjectile(a, target, info.dmg or (a.dmg or 5), info.knockback)

              if info.overdriveChop and self.vfx and target then
                local txc, tyc
                if target.colX and target.colY and target.colW and target.colH then
                  txc = target.colX + (target.colW or 0) * 0.5
                  tyc = target.colY + (target.colH or 0) * 0.5
                else
                  txc, tyc = target.x, target.y
                end
                -- Stronger squash for Overdrive impact feel
                target.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                if txc and tyc then
                  local ang = -math.pi * 0.25
                  local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                  local w = 3
                  local col = { 1.00, 0.90, 0.60 }
                  table.insert(self.vfx,
                    { kind = 'riposte_chop', t = 0, dur = 0.20, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
                end
              end
            end
            a._pendingSpearHit = nil
            if a._isBraceAttack then
              a._braceNextHit = false
              a._braceVFXVisible = false
              a._isBraceAttack = false
            end
          end
        else
          -- If animation changed before trigger, cancel pending to avoid desync
          a._pendingSpearHit = nil
        end
      end

      -- Panther delayed damage gate: apply stored hit at attack frame 3
      if a.alive and a.sym == '흑표범 (Black Panther)' and a._pendingPantherHit then
        if a.anim and a.anim.name == 'attack' then
          local frame = a.anim.frame or 1
          if frame >= 3 then
            local info = a._pendingPantherHit
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a)
            end
            a._pendingPantherHit = nil
          end
        else
          a._pendingPantherHit = nil
        end
      end

      -- Colossus delayed damage gate: apply stored hit at attack frame 5
      if a.alive and a.sym == '거신 (Colossus)' and a._pendingColossusHit then
        if a.anim and (a.anim.name == 'attack' or a.anim.name == 'attack2') then
          local frame = a.anim.frame or 1
          if frame >= 5 then
            local info = a._pendingColossusHit
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a)

              -- Earth Smash (Skill every 5 attacks)
              a._earthSmashCount = (a._earthSmashCount or 0) + 1
              if a._earthSmashCount >= 5 then
                a._earthSmashCount = 0

                -- Get master's imprint stats
                local skillDmgFrac = 1.0
                local stunDur = 0.0
                local kbDist = 24
                if a.master and a.master.imprints then
                  for _, imp in pairs(a.master.imprints) do
                    if imp.id == 'colossus_descent' and imp.stats then
                      skillDmgFrac = tonumber(imp.stats.skillDmg) or skillDmgFrac
                      stunDur = tonumber(imp.stats.stun) or stunDur
                      kbDist = tonumber(imp.stats.knockback) or kbDist
                      break
                    end
                  end
                end

                -- Earth Smash Effect: Find up to 5 enemies near the target
                local nearby = {}
                local range = 48
                for _, e in ipairs(self.enemies) do
                  if isNumericallyAlive(e, a, self) then
                    local dx = e.x - target.x
                    local dy = e.y - target.y
                    local distSq = dx * dx + dy * dy
                    if distSq <= range * range then
                      table.insert(nearby, { e = e, d2 = distSq })
                    end
                  end
                end
                table.sort(nearby, function(u, v) return u.d2 < v.d2 end)

                local count = 0
                for _, entry in ipairs(nearby) do
                  local e = entry.e
                  local edmg = math.max(1, math.floor(a.dmg * skillDmgFrac))
                  -- Ensure knockback occurs even if stun is applied (dist parameter)
                  damageEnemy(e, edmg, a, { dist = kbDist })
                  -- Applying stun after damage/knockback
                  if stunDur > 0 then
                    e.stunT = math.max(e.stunT or 0, stunDur)
                  end
                  count = count + 1
                  if count >= 5 then break end
                end

                -- VFX
                if self.vfx then
                  table.insert(self.vfx, {
                    kind = 'earth_smash',
                    x = target.x,
                    y = target.y,
                    t = 0,
                    dur = 0.5
                  })
                end
              end
            end
            a._pendingColossusHit = nil
          end
        else
          a._pendingColossusHit = nil
        end
      end

      -- Orc War Chief (Shadow) delayed damage gate: apply stored hit at frame 3
      if a.alive and (a.skin == 'Orc_War_Chief') and a._pendingOrcHit then
        local info = a._pendingOrcHit
        local expectedAnim = info.anim or 'attack'
        if a.anim and a.anim.name == expectedAnim then
          local frame = a.anim.frame or 1
          if frame >= 3 then
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a)

              if self.vfx and a._isBraceAttack then
                local tx, ty = computePreciseMarkAnchor(target)
                table.insert(self.vfx, { kind = 'brace_impact', t = 0, dur = 0.4, x = tx, y = ty })
              end
            end
            a._pendingOrcHit = nil
            if a._isBraceAttack then
              a._braceNextHit = false
              a._braceVFXVisible = false
              a._isBraceAttack = false
            end
          end
        else
          a._pendingOrcHit = nil
        end
      end

      -- Orc Veteran (Shadow Minion Ally) delayed damage gate: apply stored hit at frame 3
      if a.alive and not a.dying and a._pendingOrcHit and (a.skin == 'Orc Veteran' or a.kind == 'Orc Veteran' or a.kind == '정예 오크' or a.kind == '(정예 오크) Orc Veteran') then
        local info = a._pendingOrcHit
        local expectedAnim = info.anim or 'attack'
        if a.anim and a.anim.name == expectedAnim then
          local frame = a.anim.frame or 1
          if frame >= 3 then
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a)
            end
            a._pendingOrcHit = nil
          end
        else
          a._pendingOrcHit = nil
        end
      end

      -- Howl Orc (Shadow Minion Ally) delayed damage gate: apply stored hit at frame 3 for both attack and attack2
      if a.alive and not a.dying and a._pendingHowlHit and (a.kind == 'Howl Orc' or a.kind == '하울 오크' or a.skin == 'Howl Orc' or a.skin == '하울 오크') then
        local info = a._pendingHowlHit
        local expectedAnim = info.anim or 'attack'
        if a.anim and a.anim.name == expectedAnim then
          local frame = a.anim.frame or 1
          if frame >= 3 then
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(a, self.enemies) })[1]
            end
            if target and target.alive then
              damageEnemy(target, info.dmg or (a.dmg or 5), a, info.knockback)

              if info.overdriveChop and self.vfx and target then
                local txc, tyc
                if target.colX and target.colY and target.colW and target.colH then
                  txc = target.colX + (target.colW or 0) * 0.5
                  tyc = target.colY + (target.colH or 0) * 0.5
                else
                  txc, tyc = target.x, target.y
                end
                target.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                if txc and tyc then
                  local ang = -math.pi * 0.25
                  local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                  local w = 3
                  local col = { 1.00, 0.90, 0.60 }
                  table.insert(self.vfx,
                    { kind = 'riposte_chop', t = 0, dur = 0.20, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
                end
              end
            end
            a._pendingHowlHit = nil
          end
        else
          a._pendingHowlHit = nil
        end
      end

      -- Orc Berserker (Shadow Minion Ally) delayed damage gate
      if a.alive and not a.dying and a._pendingBerserkHit and (a.kind == 'Orc Berserker' or a.kind == '오크 광전사' or a.skin == 'Orc Berserker') then
        local info = a._pendingBerserkHit
        local expectedAnim = info.anim or 'attack'
        if a.anim and a.anim.name == expectedAnim then
          local frame = a.anim.frame or 1
          local trigger = 3
          if frame >= trigger then
            if expectedAnim == 'attack3' then
              -- Knockback Skill
              local r = 60
              local r2 = r * r
              local targets = {}
              for _, other in ipairs(self.enemies) do
                if other.alive and not other.dying then
                  local dx, dy = other.x - a.x, other.y - a.y
                  if dx * dx + dy * dy <= r2 then
                    table.insert(targets, other)
                  end
                end
              end
              table.sort(targets, function(u, v)
                return ((u.x - a.x) ^ 2 + (u.y - a.y) ^ 2) < ((v.x - a.x) ^ 2 + (v.y - a.y) ^ 2)
              end)
              local limit = 2
              local force = 480
              for i = 1, math.min(#targets, limit) do
                local t = targets[i]
                local dmg = math.floor((info.dmg or a.dmg or 5) * 0.8)
                damageEnemy(t, dmg, a) -- Apply damage without handling KB in damageEnemy

                -- Manual Knockback Application (Exactly matching enemy logic)
                local kx = (t.x - a.x)
                local ky = (t.y - a.y)
                local len = math.sqrt(kx * kx + ky * ky)
                if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = 1, 0 end
                t._kb = t._kb or {}
                t._kb.vx = (t._kb.vx or 0) + kx * force
                t._kb.vy = (t._kb.vy or 0) + ky * (force * 0.45)
                t._kb.t = 0.0
                t._kb.dur = 0.35
              end

              if self.vfx then
                table.insert(self.vfx, { kind = 'spin_slash', x = a.x, y = a.y, r = r, color = { 1.0, 0.4, 0.4 } })
              end
              a._berserkPending = false
            else
              -- Normal Melee
              local target = info.target
              if not (target and target.alive) then
                target = ({ findNearest(a, self.enemies) })[1]
              end
              if target and target.alive then
                damageEnemy(target, info.dmg or (a.dmg or 5), a, info.knockback)
              end
            end
            a._pendingBerserkHit = nil
          end
        else
          a._pendingBerserkHit = nil
        end
      end
    end

    -- MiniGoblin / Eye Crawler / etc. delayed damage gate: apply stored melee hit at attack frame 3
    for _, e in ipairs(self.enemies) do
      if e.alive and not e.dying and e._pendingGoblinHit then
        if e.anim and e.anim.name == 'attack' then
          local frame = e.anim.frame or 1
          if frame >= 3 then
            local info = e._pendingGoblinHit
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(e, self.allies) })[1]
            end
            if target and target.alive then
              damageAlly(target, info.dmg or (e.dmg or 5), e)
              -- Iron Formation: if target has active window, counter-attack the attacker (at hit frame)
              if target.skill and target.skill.kind == 'IronFormation' then
                local s = target.skill
                local active = (s.active == true) or (s.state == 'active')
                if active and e and e.alive and not e.dying then
                  local counter = math.max(0, math.floor(((target.dmg or 0) * (s.counterFrac or 0.50)) + 0.5))
                  if counter > 0 then damageEnemy(e, counter, target) end
                  -- VFX: diagonal single-line chop at enemy (silver)
                  do
                    self.vfx = self.vfx or {}
                    local tx, ty = computePreciseMarkAnchor(e)
                    local ang = -math.pi * 0.25
                    local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                    local w = 3
                    table.insert(self.vfx,
                      { kind = 'riposte_chop', t = 0, dur = 0.14, x = tx, y = ty, ang = ang, len = len, w = w, col = { 0.78, 0.86, 1.0 } })
                  end
                end
              end
            end
            e._pendingGoblinHit = nil
          end
        else
          -- If animation changed before trigger, cancel pending to avoid desync
          e._pendingGoblinHit = nil
        end
      end
    end

    -- Howl Orc (MiniOrcWerewolf) delayed damage gate: apply stored melee hit at frame 3 for both attack and attack2
    for _, e in ipairs(self.enemies) do
      if e.alive and not e.dying and e._pendingHowlHit then
        local info = e._pendingHowlHit
        local expectedAnim = info.anim or 'attack'
        if e.anim and e.anim.name == expectedAnim then
          local frame = e.anim.frame or 1
          if frame >= 3 then
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(e, self.allies) })[1]
            end
            if target and target.alive then
              damageAlly(target, info.dmg or (e.dmg or 5), e)
              -- Iron Formation: if target has active window, counter-attack the attacker (at hit frame)
              if target.skill and target.skill.kind == 'IronFormation' then
                local s = target.skill
                local active = (s.active == true) or (s.state == 'active')
                if active and e and e.alive and not e.dying then
                  local counter = math.max(0, math.floor(((target.dmg or 0) * (s.counterFrac or 0.50)) + 0.5))
                  if counter > 0 then damageEnemy(e, counter, target) end
                  do
                    self.vfx = self.vfx or {}
                    local tx, ty = computePreciseMarkAnchor(e)
                    local ang = -math.pi * 0.25
                    local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                    local w = 3
                    table.insert(self.vfx,
                      { kind = 'riposte_chop', t = 0, dur = 0.14, x = tx, y = ty, ang = ang, len = len, w = w, col = { 0.78, 0.86, 1.0 } })
                  end
                end
              end
            end
            e._pendingHowlHit = nil
          end
        else
          -- If animation changed before trigger, cancel pending to avoid desync
          e._pendingHowlHit = nil
        end
      end
    end

    -- Orc-family delayed damage gate: apply stored melee hit at a specific attack frame
    for _, e in ipairs(self.enemies) do
      if e.alive and not e.dying and e._pendingOrcHit then
        local info = e._pendingOrcHit
        local expectedAnim = info.anim or 'attack'
        if e.anim and e.anim.name == expectedAnim then
          local frame = e.anim.frame or 1
          local trigger = 3
          if e.kind == 'Grimwolf Orc' or e.kind == '그림울프 오크' or e.skin == 'Grimwolf Orc' then
            trigger = 5
          end
          if frame >= trigger then
            local target = info.target
            if not (target and target.alive) then
              target = ({ findNearest(e, self.allies) })[1]
            end
            if target and target.alive then
              damageAlly(target, info.dmg or (e.dmg or 5), e)

              -- Orc War Chief: Brace Impact VFX
              if (e.kind == 'Orc War Chief' or e.kind == '오크 족장' or e.skin == 'Orc_War_Chief') and e._isBraceAttack then
                self.vfx = self.vfx or {}
                local tx, ty = computePreciseMarkAnchor(target)
                table.insert(self.vfx, { kind = 'brace_impact', t = 0, dur = 0.4, x = tx, y = ty })
                e._isBraceAttack = false
                e._braceVFXVisible = false
              end

              -- Iron Formation: if target has active window, counter-attack the attacker (at hit frame)
              if target.skill and target.skill.kind == 'IronFormation' then
                local s = target.skill
                local active = (s.active == true) or (s.state == 'active')
                if active and e and e.alive and not e.dying then
                  local counter = math.max(0, math.floor(((target.dmg or 0) * (s.counterFrac or 0.50)) + 0.5))
                  if counter > 0 then damageEnemy(e, counter, target) end
                  -- VFX: diagonal single-line chop at enemy (silver)
                  do
                    self.vfx = self.vfx or {}
                    local tx, ty = computePreciseMarkAnchor(e)
                    local ang = -math.pi * 0.25
                    local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                    local w = 3
                    table.insert(self.vfx,
                      { kind = 'riposte_chop', t = 0, dur = 0.14, x = tx, y = ty, ang = ang, len = len, w = w, col = { 0.78, 0.86, 1.0 } })
                  end
                end
              end
            end
            e._pendingOrcHit = nil
          end
        else
          -- If animation changed before trigger, cancel pending to avoid desync
          e._pendingOrcHit = nil
        end
      end
    end

    -- Warlord Cleave Burst delayed hit gate (frame 7 for Warlord, 3 for Darklord)
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingCleaveBurst and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        local trigger = 7
        if a.subclass == '암흑장군' then trigger = 3 end
        if frame >= trigger then
          local info = a._pendingCleaveBurst
          local targets = info.targets or {}
          local dmgMul = info.dmgMul or 1.80
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))

          -- Spawn Warlord Attack Effect
          if self.assets and self.assets.projectiles and self.assets.projectiles.WarlordAttackEffect then
            local tx, ty
            if targets and #targets > 0 then
              local t = targets[1]
              tx, ty = t.x, t.y
            else
              tx, ty = a.x + 32, a.y
            end

            local p = {
              kind = 'projectile',
              asset = 'WarlordAttackEffect',
              x = tx,
              y = ty,
              vx = 0,
              vy = 0,
              alive = true,
              frame = 1,
              animT = 0,
              side = a.side,
              dmg = 0,
              visualOnly = true,
              life = 0.32, -- 4 frames * 0.08 speed
            }
            table.insert(self.projectiles, p)
          end

          local count = 0
          local maxTargets = info.maxTargets or 3

          -- Sort targets by distance again to ensure we hit closest ones if list is large
          table.sort(targets, function(x, y)
            local d1 = (x.x - a.x) ^ 2 + (x.y - a.y) ^ 2
            local d2 = (y.x - a.x) ^ 2 + (y.y - a.y) ^ 2
            return d1 < d2
          end)

          for i, t in ipairs(targets) do
            if t and t.alive and not t.dying then
              damageEnemy(t, dmg)

              -- VFX: Slash effect
              self.vfx = self.vfx or {}
              table.insert(self.vfx, {
                kind = 'slash',
                t = 0,
                dur = 0.25,
                x = t.x,
                y = t.y,
                scale = 1.2
              })

              -- Knockback (Slight)
              local kx = (t.x - a.x)
              local ky = (t.y - a.y)
              local len = math.sqrt(kx * kx + ky * ky)
              if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = 1, 0 end

              t._kb = t._kb or {}
              local force = 150 -- Slower than HolyHornBash (300)
              t._kb.vx = (t._kb.vx or 0) + kx * force
              t._kb.vy = (t._kb.vy or 0) + ky * (force * 0.5)
              t._kb.t = 0.0
              t._kb.dur = 0.25 -- Shorter duration

              count = count + 1
              if count >= maxTargets then break end
            end
          end
          a._pendingCleaveBurst = nil
        end
      end
    end

    -- Pirate King Storm Blade delayed hit gate (attack frame 3): spawn sprite projectile
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingStormBlade and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingStormBlade
          local dmgMul = info.dmgMul or 1.80
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))

          self.projectiles = self.projectiles or {}
          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'StormBlade',
            x          = (a.x or 0) + 14,
            y          = (a.y or 0) + 16,
            vx         = 110,
            vy         = 0,
            rot        = 0,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = info.maxTargets or 3,
            hitTargets = {},
            life       = 2.0,
          })
          a._pendingStormBlade = nil
        end
      end
    end

    -- Crossbowman Multishot delayed spawn gate (attack frame 3, same as normal arrow): spawn 2 spread arrows
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingTwinBolt and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingTwinBolt
          local dmgMul = info.dmgMul or 1.10
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local spd = 240
          local t1 = info.target1
          local t2 = info.target2
          self.projectiles = self.projectiles or {}

          -- Origin: use same unit-bounds calculation as normal attack arrow
          local unit = getUnitAssetForAlly(a)
          local ox, oy
          if unit and unit.bounds and unit.bounds.attack then
            local animBounds = unit.bounds.attack
            local maxFrame = #animBounds
            local idx = math.max(1, math.min(frame, maxFrame))
            local b = animBounds[idx] or animBounds[maxFrame]
            local frameW = unit.frameW or 32
            local frameH = unit.frameH or 32
            local scale = allySize / (frameW > 0 and frameW or 32)
            local baseX = (a.x or 0) - allySize / 2
            local baseY = (a.y or 0) - allySize / 2
            local facing = a._attackFacing or a.facing or 1
            local localX
            if b then
              if facing < 0 then
                localX = frameW - ((b.x or 0) + (b.w or frameW))
              else
                localX = (b.x or 0) + (b.w or frameW)
              end
            else
              localX = frameW * ((facing < 0) and 0.25 or 0.75)
            end
            local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
            ox = baseX + localX * scale
            oy = baseY + localY * scale
          else
            local facing = a._attackFacing or a.facing or 1
            local dir = (facing < 0) and -1 or 1
            ox = (a.x or 0) + dir * allyHalf * 0.35
            oy = (a.y or 0) + allyHalf * 0.10
          end

          -- Base direction: straight toward nearest target
          local baseRef = t1 or t2
          local faceSignForFallback = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local baseDx = baseRef and ((baseRef.x or 0) - ox) or (spd * faceSignForFallback)
          local baseDy = baseRef and ((baseRef.y or 0) - oy) or 0
          local baseLen = math.sqrt(baseDx * baseDx + baseDy * baseDy)
          local baseAngle = (baseLen > 1e-5) and math.atan2(baseDy / baseLen, baseDx / baseLen) or 0

          -- Spread: upper arrow -1°, lower arrow +16°
          local ang1 = baseAngle - math.pi / 180   -- upper bolt: -1°
          local ang2 = baseAngle + math.pi / 11.25 -- lower bolt: +16°

          local vx1 = math.cos(ang1) * spd
          local vy1 = math.sin(ang1) * spd
          local vx2 = math.cos(ang2) * spd
          local vy2 = math.sin(ang2) * spd

          -- Arrow 1 (upper spread)
          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'TwinBolt',
            x          = ox,
            y          = oy,
            vx         = vx1,
            vy         = vy1,
            rot        = ang1,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = 1,
            hitTargets = {},
            life       = 2.0,
          })

          -- Arrow 2 (lower spread)
          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'TwinBolt',
            x          = ox,
            y          = oy,
            vx         = vx2,
            vy         = vy2,
            rot        = ang2,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = 1,
            hitTargets = {},
            life       = 2.0,
          })
          a._pendingTwinBolt = nil
          -- Reset skill cooldown now that multishot has fired
          if a.skill and a.skill.kind == 'TwinBolt' then
            a.skill.cdT = 0.0
          end
        end
      end
    end

    -- Longbowman TripleShot delayed spawn gate (attack frame 11): spawn 3 spread arrows
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingTripleShot and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 11 then
          local info = a._pendingTripleShot
          local dmgMul = info.dmgMul or 1.20
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local spd = 240
          local t1 = info.target1
          self.projectiles = self.projectiles or {}

          -- Origin: use same unit-bounds calculation as normal attack arrow
          local unit = getUnitAssetForAlly(a)
          local ox, oy
          if unit and unit.bounds and unit.bounds.attack then
            local animBounds = unit.bounds.attack
            local maxFrame = #animBounds
            local idx = math.max(1, math.min(frame, maxFrame))
            local b = animBounds[idx] or animBounds[maxFrame]
            local frameW = unit.frameW or 32
            local frameH = unit.frameH or 32
            local scale = allySize / (frameW > 0 and frameW or 32)
            local baseX = (a.x or 0) - allySize / 2
            local baseY = (a.y or 0) - allySize / 2
            local facing = a._attackFacing or a.facing or 1
            local localX
            if b then
              if facing < 0 then
                localX = frameW - ((b.x or 0) + (b.w or frameW))
              else
                localX = (b.x or 0) + (b.w or frameW)
              end
            else
              localX = frameW * ((facing < 0) and 0.25 or 0.75)
            end
            local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
            ox = baseX + localX * scale
            oy = baseY + localY * scale
          else
            local facing = a._attackFacing or a.facing or 1
            local dir = (facing < 0) and -1 or 1
            ox = (a.x or 0) + dir * allyHalf * 0.35
            oy = (a.y or 0) + allyHalf * 0.10
          end

          -- Base direction: center arrow aimed at enemy collision-box center for accurate hit
          local faceSignForFallback = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local targetX = t1 and (t1.x or 0) or (ox + spd * faceSignForFallback)
          local targetY
          if t1 then
            if t1.colY and t1.colH then
              targetY = t1.colY + t1.colH * 0.5
            else
              targetY = t1.y or oy
            end
          else
            targetY = oy
          end
          local baseDx = targetX - ox
          local baseDy = targetY - oy
          local baseLen = math.sqrt(baseDx * baseDx + baseDy * baseDy)
          local baseAngle = (baseLen > 1e-5) and math.atan2(baseDy, baseDx) or 0

          -- Spread: upper -8°, center (toward nearest enemy), lower +8°
          local spread = 8 * math.pi / 180
          local angles = {
            baseAngle - spread, -- upper: fixed spread, no specific target
            baseAngle,          -- center: aimed at nearest enemy
            baseAngle + spread, -- lower: fixed spread, no specific target
          }
          for _, ang in ipairs(angles) do
            table.insert(self.projectiles, {
              kind       = 'projectile',
              asset      = 'TripleShot',
              x          = ox,
              y          = oy,
              vx         = math.cos(ang) * spd,
              vy         = math.sin(ang) * spd,
              rot        = ang,
              scale      = 2,
              frame      = 1,
              animT      = 0,
              alive      = true,
              side       = 'ally',
              owner      = a,
              dmg        = dmg,
              maxTargets = 1,
              hitTargets = {},
              life       = 2.0,
            })
          end
          a._pendingTripleShot = nil
          -- Reset skill cooldown now that tripleshot has fired
          if a.skill and a.skill.kind == 'TripleShot' then
            a.skill.cdT = 0.0
          end
        end
      end
    end

    -- Patroller PrecisionShot delayed spawn gate (attack frame 8, after charge-up hold): single aimed arrow
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingPrecisionShot and a.anim and a.anim.name == 'attack' then
        local info = a._pendingPrecisionShot
        -- Fire only when countdown has finished (<= 0); countdown is nil until frame 5 is reached
        if info.countdown and info.countdown <= 0 then
          local frame = a.anim.frame or 1 -- should be 8 at this point
          local dmgMul = info.dmgMul or 1.80
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local spd = 260
          local t1 = info.target
          self.projectiles = self.projectiles or {}

          -- Origin: use same unit-bounds calculation as normal attack arrow
          local unit = getUnitAssetForAlly(a)
          local ox, oy
          if unit and unit.bounds and unit.bounds.attack then
            local animBounds = unit.bounds.attack
            local maxFrame = #animBounds
            local idx = math.max(1, math.min(frame, maxFrame))
            local b = animBounds[idx] or animBounds[maxFrame]
            local frameW = unit.frameW or 32
            local frameH = unit.frameH or 32
            local scale = allySize / (frameW > 0 and frameW or 32)
            local baseX = (a.x or 0) - allySize / 2
            local baseY = (a.y or 0) - allySize / 2
            local facing = a._attackFacing or a.facing or 1
            local localX
            if b then
              if facing < 0 then
                localX = frameW - ((b.x or 0) + (b.w or frameW))
              else
                localX = (b.x or 0) + (b.w or frameW)
              end
            else
              localX = frameW * ((facing < 0) and 0.25 or 0.75)
            end
            local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
            ox = baseX + localX * scale
            oy = baseY + localY * scale
          else
            local facing = a._attackFacing or a.facing or 1
            local dir = (facing < 0) and -1 or 1
            ox = (a.x or 0) + dir * allyHalf * 0.35
            oy = (a.y or 0) + allyHalf * 0.10
          end

          -- Aim directly at target collision-box center
          local faceSignForFallback = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local targetX = t1 and (t1.x or 0) or (ox + spd * faceSignForFallback)
          local targetY
          if t1 then
            if t1.colY and t1.colH then
              targetY = t1.colY + t1.colH * 0.5
            else
              targetY = t1.y or oy
            end
          else
            targetY = oy
          end
          local dx = targetX - ox
          local dy = targetY - oy
          local len = math.sqrt(dx * dx + dy * dy)
          local ang = (len > 1e-5) and math.atan2(dy, dx) or 0

          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'PrecisionShot',
            x          = ox,
            y          = oy,
            vx         = math.cos(ang) * spd,
            vy         = math.sin(ang) * spd,
            rot        = ang,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = 1,
            hitTargets = {},
            life       = 2.0,
          })
          a._pendingPrecisionShot = nil
          a._suppressAttack = false
          -- Restore coolTicks so the next normal attack starts after a natural interval
          a.coolTicks = math.max(a.coolTicks or 0, a.atkTicks or 48)
          -- Reset skill cooldown now that precision shot has fired
          if a.skill and a.skill.kind == 'PrecisionShot' then
            a.skill.cdT = 0.0
          end
        end
      end
    end

    -- Marksman Headshot delayed spawn gate (after aim-up hold, countdown <= 0): single aimed arrow with bonus damage vs low-HP targets
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingHeadshot and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        local info = a._pendingHeadshot
        if info.countdown and info.countdown <= 0 then
          local info = a._pendingHeadshot
          local dmgMul = info.dmgMul or 2.00
          local bonusDmgMul = info.bonusDmgMul or 0.50
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local t1 = info.target
          -- Bonus damage: +50% ATK when target HP is at or below 50%
          if t1 and (t1.hp or 0) > 0 and (t1.maxhp or 0) > 0 and t1.hp <= t1.maxhp * 0.5 then
            dmg = dmg + math.max(0, math.floor(baseATK * bonusDmgMul + 0.5))
          end
          local spd = 280
          self.projectiles = self.projectiles or {}

          -- Origin: use same unit-bounds calculation as normal attack arrow
          local unit = getUnitAssetForAlly(a)
          local ox, oy
          if unit and unit.bounds and unit.bounds.attack then
            local animBounds = unit.bounds.attack
            local maxFrame = #animBounds
            local idx = math.max(1, math.min(frame, maxFrame))
            local b = animBounds[idx] or animBounds[maxFrame]
            local frameW = unit.frameW or 32
            local frameH = unit.frameH or 32
            local scale = allySize / (frameW > 0 and frameW or 32)
            local baseX = (a.x or 0) - allySize / 2
            local baseY = (a.y or 0) - allySize / 2
            local facing = a._attackFacing or a.facing or 1
            local localX
            if b then
              if facing < 0 then
                localX = frameW - ((b.x or 0) + (b.w or frameW))
              else
                localX = (b.x or 0) + (b.w or frameW)
              end
            else
              localX = frameW * ((facing < 0) and 0.25 or 0.75)
            end
            local localY = (b and b.y or 0) + (b and b.h or frameH) * 0.60
            ox = baseX + localX * scale
            oy = baseY + localY * scale
          else
            local facing = a._attackFacing or a.facing or 1
            local dir = (facing < 0) and -1 or 1
            ox = (a.x or 0) + dir * allyHalf * 0.35
            oy = (a.y or 0) + allyHalf * 0.10
          end

          -- Aim directly at target collision-box center
          local faceSignForFallback = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local targetX = t1 and (t1.x or 0) or (ox + spd * faceSignForFallback)
          local targetY
          if t1 then
            if t1.colY and t1.colH then
              targetY = t1.colY + t1.colH * 0.5
            else
              targetY = t1.y or oy
            end
          else
            targetY = oy
          end
          local dx = targetX - ox
          local dy = targetY - oy
          local len = math.sqrt(dx * dx + dy * dy)
          local ang = (len > 1e-5) and math.atan2(dy, dx) or 0

          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'Headshot',
            x          = ox,
            y          = oy,
            vx         = math.cos(ang) * spd,
            vy         = math.sin(ang) * spd,
            rot        = ang,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = 1,
            hitTargets = {},
            life       = 2.0,
          })
          a._pendingHeadshot = nil
          a._suppressAttack = false
          -- Restore coolTicks so the next normal attack starts after a natural interval
          a.coolTicks = math.max(a.coolTicks or 0, a.atkTicks or 48)
          -- Reset skill cooldown now that headshot has fired
          if a.skill and a.skill.kind == 'Headshot' then
            a.skill.cdT = 0.0
          end
        end
      end
    end

    -- Spear Guard DownStrike delayed gate (attack frame 3): deal damage + spawn ground sprite VFX
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingDownStrike and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingDownStrike
          local dmgMul = info.dmgMul or 1.40
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local dir = a._attackFacing or a.facing or 1
          local faceSign = (dir >= 0) and 1 or -1
          local skillRange = a.distance or 50
          -- Hit enemies in range and collect their positions for VFX centering
          local hit = 0
          local sumX, sumY, hitCount = 0, 0, 0
          local hitEnemies = {}
          for _, e in ipairs(self.enemies) do
            if hit >= (info.maxTargets or 1) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (skillRange * skillRange) then
                damageEnemy(e, dmg, a)
                hit = hit + 1
                sumX = sumX + (e.x or 0)
                sumY = sumY + (e.y or 0)
                hitCount = hitCount + 1
                table.insert(hitEnemies, e)
              end
            end
          end
          -- Spawn DownStrikeGround sprite VFX centered horizontally on hit enemies at their feet
          if hitCount > 0 then
            local cx = sumX / hitCount
            local cy = sumY / hitCount
            self.vfx = self.vfx or {}
            table.insert(self.vfx, {
              kind         = 'down_strike_ground',
              sprite       = 'DownStrikeGround',
              x            = cx,
              y            = cy + 1, -- slightly below enemy center y
              anim         = { frame = 1, t = 0, speed = 0.065, frames = 3, loop = false },
              _pingpong    = true,
              _pingpongDir = 1,
              scale        = 2,
              facing       = faceSign,
              _targets     = hitEnemies,
            })
          end
          a._pendingDownStrike = nil
        end
      end
    end

    -- Spear Guard ImpactStrike delayed gate (attack frame 3): deal damage + knockback + VFX
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingImpactStrike and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingImpactStrike
          local dmgMul = info.dmgMul or 1.70
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local dir = a._attackFacing or a.facing or 1
          local faceSign = (dir >= 0) and 1 or -1
          local skillRange = a.distance or 55
          local hit = 0
          local sumX, sumY, hitCount = 0, 0, 0
          local hitEnemies = {}
          for _, e in ipairs(self.enemies) do
            if hit >= (info.maxTargets or 1) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (skillRange * skillRange) then
                damageEnemy(e, dmg, a)
                -- Apply knockback
                local kx = (e.x or 0) - (a.x or 0)
                local ky = (e.y or 0) - (a.y or 0)
                local len = math.sqrt(kx * kx + ky * ky)
                if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = faceSign, 0 end
                e._kb = e._kb or {}
                local force = 300
                e._kb.vx = (e._kb.vx or 0) + kx * force
                e._kb.vy = (e._kb.vy or 0) + ky * (force * 0.5)
                e._kb.t = 0.0
                e._kb.dur = 0.4
                if _G.Render2 and _G.Render2.addKnockbackEffect then
                  local tx, ty = computePreciseMarkAnchor(e)
                  _G.Render2.addKnockbackEffect(tx, ty)
                end
                hit = hit + 1
                sumX = sumX + (e.x or 0)
                sumY = sumY + (e.y or 0)
                hitCount = hitCount + 1
                table.insert(hitEnemies, e)
              end
            end
          end
          -- Spawn DownStrikeGround sprite VFX
          if hitCount > 0 then
            local cx = sumX / hitCount
            local cy = sumY / hitCount
            self.vfx = self.vfx or {}
            table.insert(self.vfx, {
              kind         = 'down_strike_ground',
              sprite       = 'DownStrikeGround',
              x            = cx,
              y            = cy + 1,
              anim         = { frame = 1, t = 0, speed = 0.065, frames = 3, loop = false },
              _pingpong    = true,
              _pingpongDir = 1,
              scale        = 2,
              facing       = faceSign,
              _targets     = hitEnemies,
            })
          end
          a._pendingImpactStrike = nil
        end
      end
    end

    -- Raider BleedingStrike delayed gate (attack frame 3): initial hit + apply bleed DoT
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingBleedingStrike and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingBleedingStrike
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local hitDmg = math.max(0, math.floor(baseATK * (info.hitDmgMul or 0.50) + 0.5))
          local dir = a._attackFacing or a.facing or 1
          local faceSign = (dir >= 0) and 1 or -1
          local skillRange = a.distance or 55
          local hit = 0
          for _, e in ipairs(self.enemies) do
            if hit >= (info.maxTargets or 1) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (skillRange * skillRange) then
                -- Initial hit
                if hitDmg > 0 then
                  damageEnemy(e, hitDmg, a)
                  if _G.Render2 and _G.Render2.addBleedSlashEffect then
                    local tx, ty = computePreciseMarkAnchor(e)
                    _G.Render2.addBleedSlashEffect(tx, ty)
                  end
                end
                -- Apply / refresh bleed DoT on the target (0.10 per 0.5s = 20% per sec)
                local bleedDmg = math.max(1, math.floor(baseATK * (info.bleedDmgMulPerTick or 0.10) + 0.5))
                e._bleed = {
                  dmg          = bleedDmg,
                  t            = 0.0,
                  dur          = info.bleedDur or 3.0,
                  tickInterval = info.bleedTickInterval or 0.5,
                  nextTick     = info.bleedTickInterval or 0.5,
                  source       = a,
                }
                hit = hit + 1
              end
            end
          end
          a._pendingBleedingStrike = nil
        end
      end
    end

    -- Outlaw SavageSlash delayed gate (attack frame 3): initial hit (bonus dmg if bleeding) + stronger bleed
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingSavageSlash and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingSavageSlash
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dir = a._attackFacing or a.facing or 1
          local faceSign = (dir >= 0) and 1 or -1
          local skillRange = a.distance or 55
          local hit = 0
          for _, e in ipairs(self.enemies) do
            if hit >= (info.maxTargets or 1) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (skillRange * skillRange) then
                -- Determine initial hit damage based on bleed state
                local isBleeding = e._bleed and (e._bleed.t < e._bleed.dur)
                local mul = isBleeding and (info.hitDmgMulBleeding or 1.70) or (info.hitDmgMul or 1.30)
                local hitDmg = math.max(0, math.floor(baseATK * mul + 0.5))

                -- Initial hit
                if hitDmg > 0 then
                  damageEnemy(e, hitDmg, a)
                  if _G.Render2 and _G.Render2.addBleedSlashEffect then
                    local tx, ty = computePreciseMarkAnchor(e)
                    _G.Render2.addBleedSlashEffect(tx, ty)
                  end
                end

                -- Apply / refresh stronger bleed DoT
                local bleedDmg = math.max(1, math.floor(baseATK * (info.bleedDmgMulPerTick or 0.15) + 0.5))
                e._bleed = {
                  dmg          = bleedDmg,
                  t            = 0.0,
                  dur          = info.bleedDur or 3.0,
                  tickInterval = info.bleedTickInterval or 0.5,
                  nextTick     = info.bleedTickInterval or 0.5,
                  source       = a,
                }
                hit = hit + 1
              end
            end
          end
          a._pendingSavageSlash = nil
        end
      end
    end

    -- Emperor BloodSurge rapid hit processing (fires on attack frame 6 each cycle, 3 hits)
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingBloodSurge then
        local info = a._pendingBloodSurge
        info.totalT = (info.totalT or 0) + dt
        -- keep attack animation looping
        if a.anim and a.anim.name ~= 'attack' then
          a.anim.name = 'attack'; a.anim.frame = 1; a.anim.t = 0
        end
        -- detect frame 6 entry: fires once per animation cycle
        local curFrame      = (a.anim and a.anim.frame) or 0
        local lastFrame     = info._lastFrame or 0
        local isFiringFrame = curFrame >= 6 and lastFrame < 6
        info._lastFrame     = curFrame
        if isFiringFrame and (info.hitsLeft or 0) > 0 then
          info.hitsLeft = info.hitsLeft - 1
          -- find nearest alive enemy
          local ax, ay = a.x or 0, a.y or 0
          local nearest, nearestD2 = nil, math.huge
          for _, e in ipairs(self.enemies) do
            if isNumericallyAlive(e, a, self) then
              local dx = (e.x or 0) - ax
              local dy = (e.y or 0) - ay
              local d2 = dx * dx + dy * dy
              if d2 < nearestD2 then
                nearestD2 = d2; nearest = e
              end
            end
          end
          if nearest then
            local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
            local dmg = math.max(0, math.floor(baseATK * (info.dmgMul or 0.80) + 0.5))
            damageEnemy(nearest, dmg, a)
            if _G.Render2 and _G.Render2.addBloodSurgeHitEffect then
              _G.Render2.addBloodSurgeHitEffect(nearest)
            end
          end
        end
        -- end condition: all hits delivered or safety timeout
        if (info.hitsLeft or 0) <= 0 or info.totalT >= (info.dur or 2.0) then
          a._pendingBloodSurge = nil
          a._bloodSurgeActive = false
        end
      end
    end

    -- Axe Cavalry BloodPrice: extracted to helper to keep this function under Lua limits
    updateBloodPrice(self, dt, damageEnemy, isNumericallyAlive, computePreciseMarkAnchor)

    -- Warlord EmperorsRoar delayed gate (attack frame 7): deal 300% ATK to nearest enemy
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingEmperorsRoar and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 7 then
          local info = a._pendingEmperorsRoar
          a._pendingEmperorsRoar = nil
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * (info.dmgMul or 3.0) + 0.5))
          local nearest, nearestD2 = nil, math.huge
          for _, e in ipairs(self.enemies) do
            if isNumericallyAlive(e, a, self) then
              local dx = (e.x or 0) - (a.x or 0)
              local dy = (e.y or 0) - (a.y or 0)
              local d2 = dx * dx + dy * dy
              if d2 < nearestD2 then
                nearestD2 = d2; nearest = e
              end
            end
          end
          if nearest then
            damageEnemy(nearest, dmg, a)
            nearest._impactSquash = {
              t = 0,
              dur = 0.20,
              squashX = 0.16,
              squashY = 0.24,
              recoilX = 3,
              dir = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1,
            }
          end
        end
      end
    end

    -- Veteran PiercingThrust delayed gate (attack frame 3): deal 120% ATK to first enemy, spawn projectile behind them
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingPiercingThrust and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingPiercingThrust
          a._pendingPiercingThrust = nil
          local dmgMul = info.dmgMul or 1.20
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))
          local dir = a._attackFacing or a.facing or 1
          local faceSign = (dir >= 0) and 1 or -1
          local skillRange = (a.distance or 50) + 10
          -- Find the single nearest enemy in range (first hit target)
          local firstEnemy = nil
          local firstDist2 = math.huge
          for _, e in ipairs(self.enemies) do
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              local d2 = dx * dx + dy * dy
              if dx >= -8 and d2 <= (skillRange * skillRange) and d2 < firstDist2 then
                firstDist2 = d2
                firstEnemy = e
              end
            end
          end
          if firstEnemy then
            -- Deal melee 120% ATK damage to the first enemy
            damageEnemy(firstEnemy, dmg, a)
            -- Spawn PiercingThrustProjectile from behind the first hit enemy, traveling forward
            self.projectiles = self.projectiles or {}
            local spawnX = (firstEnemy.x or 0) +
                faceSign * math.max(8, math.floor(((firstEnemy.colW or enemySize or 32) * 0.5) + 0.5))
            -- Use collision-box center for Y (visual body center); fall back to unit center
            local spawnY = (firstEnemy.colY and firstEnemy.colH)
                and (firstEnemy.colY + firstEnemy.colH * 0.5)
                or (firstEnemy.y or 0)
            local hitSet = {}
            hitSet[firstEnemy] = true -- projectile skips the first (already hit) enemy
            table.insert(self.projectiles, {
              kind       = 'projectile',
              asset      = 'PiercingThrustProjectile',
              x          = spawnX,
              y          = spawnY,
              vx         = faceSign * 80,
              vy         = 0,
              rot        = (faceSign < 0) and math.pi or 0,
              scale      = 2,
              frame      = 1,
              animT      = 0,
              alive      = true,
              side       = 'ally',
              owner      = a,
              dmg        = dmg,
              maxTargets = 1,
              hitTargets = hitSet,
              life       = 0.4,
            })
          end
        end
      end
    end

    -- Shaman ArcaneOrb Standard Projectile Setup
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingArcaneOrb then
        local info = a._pendingArcaneOrb
        info.t = (info.t or 0) + dt
        local isFiringFrame = a.anim and a.anim.name == 'attack3' and a.anim.frame >= 6

        if info.status == 'queued' and isFiringFrame then
          info.status = 'firing'
          local tX = info.target.colX and (info.target.colX + (info.target.colW or 0) * 0.5) or info.target.x
          local tY = info.target.colY and (info.target.colY + (info.target.colH or 0) * 0.5) or info.target.y

          spawnArrow(a.x, a.y - 5, tX, tY, math.floor((a.dmg or 5) * 1.10 + 0.5), 2.0, 'ArcaneOrb', {
            owner = a,
            animFrames = 7, -- standard asset frame loop count
            maxTargets = 3,
            _type = 'arcane_orb',
            speed = 130
          })
          a._pendingArcaneOrb = nil -- Handled by standard projectile updates
        end
      end
    end

    -- Arch Shaman ArcaneCore trigger
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingArcaneCore then
        local info = a._pendingArcaneCore
        info.t = (info.t or 0) + dt
        local isFiringFrame = a.anim and a.anim.name == 'attack2' and a.anim.frame >= 7

        if info.status == 'queued' and isFiringFrame then
          info.status = 'firing'
          local tX = info.target.colX
              and (info.target.colX + (info.target.colW or 0) * 0.5)
              or (info.target.x or 0)
          local tY = info.target.colY
              and (info.target.colY + (info.target.colH or 0) * 0.5 - 6)
              or ((info.target.y or 0) - 6)

          table.insert(self.vfx, {
            sprite = 'ArcaneCore',
            x = tX - 16, -- Offset centering since drawing without origin
            y = tY,
            alive = true,
            dur = 3.2,
            t = 0,
            mc = { frame = 1, t = 0, state = 'spawn' },
            scale = 2,
            opaqueBottomAnchor = true,
            maxTargets = 3,
            dmg = math.floor((a.dmg or 5) * 0.40 + 0.5),
            owner = a,
            side = 'ally',
            _targets = { info.target }
          })
          a._pendingArcaneCore = nil -- Handled by standard VFX updates
        end
      end
    end


    -- Charger GroundSlam delayed hit gate (standalone timer: 0.2s and 0.35s)
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingGroundSlam then
        local info = a._pendingGroundSlam
        info.t = (info.t or 0) + dt

        local isLanding = (a.anim and a.anim.name == 'jump' and a.anim.frame >= 3)
        if isLanding and info.status == 'queued' then
          info.t = 0
          info.status = 'hit1'
          local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local hitDmg = math.max(0, math.floor(baseATK * (info.dmgMul or 0.60) + 0.5))
          local hitCount = 0
          for _, e in ipairs(self.enemies) do
            if hitCount >= (info.maxTargets or 2) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (info.range * info.range) then
                if hitDmg > 0 then damageEnemy(e, hitDmg, a) end
                hitCount = hitCount + 1
              end
            end
          end
          if _G.Render2 and _G.Render2.addSlamHitEffect then
            _G.Render2.addSlamHitEffect(math.floor(a.x + 0.5), math.floor(a.y + 35))
          end
        elseif info.t >= 0.50 and info.status == 'hit1' then
          info.status = 'done'
          local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local hitDmg = math.max(0, math.floor(baseATK * (info.dmgMul or 0.60) + 0.5))
          local hitCount = 0
          local extendedRange = info.range + 30
          for _, e in ipairs(self.enemies) do
            if hitCount >= (info.maxTargets or 2) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (extendedRange * extendedRange) then
                if hitDmg > 0 then damageEnemy(e, hitDmg, a) end
                hitCount = hitCount + 1
              end
            end
          end
          if _G.Render2 and _G.Render2.addShockwaveEffect then
            _G.Render2.addShockwaveEffect(math.floor(a.x + 0.5), math.floor(a.y + 35))
          end
          a._pendingGroundSlam = nil
        end

        -- Clean up if the skill is taking too long
        if info.t >= 0.65 then
          a._pendingGroundSlam = nil
        end
      end
    end

    -- Heavy Cavalry CrushingSlam delayed hit gate
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingCrushingSlam then
        local info = a._pendingCrushingSlam
        info.t = (info.t or 0) + dt

        local isLanding = (a.anim and a.anim.name == 'jump' and a.anim.frame >= 3)
        if isLanding and info.status == 'queued' then
          info.t = 0
          info.status = 'hit1'
          local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local hitDmg = math.max(0, math.floor(baseATK * (info.dmgMul or 0.70) + 0.5))
          local hitCount = 0
          for _, e in ipairs(self.enemies) do
            if hitCount >= (info.maxTargets or 2) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (info.range * info.range) then
                if hitDmg > 0 then damageEnemy(e, hitDmg, a) end
                hitCount = hitCount + 1
              end
            end
          end
          if _G.Render2 and _G.Render2.addCrushingSlamHitEffect then
            _G.Render2.addCrushingSlamHitEffect(math.floor(a.x + 0.5), math.floor(a.y + 35))
          end
        elseif info.t >= 0.50 and info.status == 'hit1' then
          info.status = 'done'
          local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local hitDmg = math.max(0, math.floor(baseATK * (info.dmgMul or 0.70) + 0.5))
          local hitCount = 0
          local extendedRange = info.range + 30
          for _, e in ipairs(self.enemies) do
            if hitCount >= (info.maxTargets or 2) then break end
            if isNumericallyAlive(e, a, self) then
              local dx = ((e.x or 0) - (a.x or 0)) * faceSign
              local dy = (e.y or 0) - (a.y or 0)
              if dx >= -8 and (dx * dx + dy * dy) <= (extendedRange * extendedRange) then
                if hitDmg > 0 then damageEnemy(e, hitDmg, a) end
                hitCount = hitCount + 1
                e.stunT = math.max(e.stunT or 0, info.stunDur or 0.5)
              end
            end
          end
          if _G.Render2 and _G.Render2.addCrushingShockwaveEffect then
            _G.Render2.addCrushingShockwaveEffect(math.floor(a.x + 0.5), math.floor(a.y + 35))
          end
          a._pendingCrushingSlam = nil
        end

        if info.t >= 0.65 then
          a._pendingCrushingSlam = nil
        end
      end
    end

    -- General EarthCrush delayed hit gate (attack2 frame 6): spawn single ground VFX in front of caster
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingEarthCrush and a.anim and a.anim.name == 'attack2' then
        local frame = a.anim.frame or 1
        if frame >= 6 then
          local info = a._pendingEarthCrush
          if info.status == 'queued' then
            info.status = 'done'
            local faceSign = ((a._attackFacing or a.facing or 1) >= 0) and 1 or -1
            local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
            local hitDmg = math.max(0, math.floor(baseATK * (info.dmgMul or 1.60) + 0.5))
            local hitTargets = {}
            for _, e in ipairs(self.enemies) do
              if #hitTargets >= (info.maxTargets or 2) then break end
              if isNumericallyAlive(e, a, self) then
                local dx = ((e.x or 0) - (a.x or 0)) * faceSign
                local dy = (e.y or 0) - (a.y or 0)
                if dx >= -8 and (dx * dx + dy * dy) <= (info.range * info.range) then
                  table.insert(hitTargets, e)
                end
              end
            end
            -- Spawn one VFX slightly behind the first target (in the direction caster is facing)
            if #hitTargets > 0 then
              local primary = hitTargets[1]
              self.vfx = self.vfx or {}
              table.insert(self.vfx, {
                kind           = 'earth_crush_ground',
                sprite         = 'EarthCrushProjectile',
                x              = (primary.x or 0) + (-(primary.facing or -1)) * 16,
                y              = (primary.y or 0) + 2,
                anim           = { frame = 1, t = 0, speed = 0.08, frames = 6, loop = false },
                scale          = 2,
                facing         = faceSign,
                _damageSource  = a,
                _damageMul     = info.dmgMul or 1.60,
                _hitDmg        = hitDmg,
                _maxTargets    = info.maxTargets or 2,
                _damagePending = true,
                _damageFrame   = 2,
                _damageDealt   = false,
              })
            end
          end
          a._pendingEarthCrush = nil
        end
      end
    end

    -- Bleed DoT tick: damage enemies with active _bleed state
    for _, e in ipairs(self.enemies) do
      if e.alive and not e.dying and e._bleed then
        local b = e._bleed
        b.t = (b.t or 0) + dt
        b.nextTick = (b.nextTick or b.tickInterval or 0.5) - dt
        if b.nextTick <= 0 then
          damageEnemy(e, b.dmg or 1, b.source)
          b.nextTick = b.nextTick + (b.tickInterval or 0.5)

          if _G.Render2 and _G.Render2.addBleedTickEffect then
            local tx, ty = computePreciseMarkAnchor(e)
            _G.Render2.addBleedTickEffect(tx, ty)
          end
          e.bleedHitFlash = { t = 0, dur = 0.32 }
          e.hpbarShowT = 2.0
        end
        if b.t >= (b.dur or 3.0) then
          e._bleed = nil
        end
      end
    end

    -- Pirate Blade Wave delayed hit gate (attack frame 3): spawn sprite projectile
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingBladeWave and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        if frame >= 3 then
          local info = a._pendingBladeWave
          local dmgMul = info.dmgMul or 1.20
          local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
          local dmg = math.max(0, math.floor(baseATK * dmgMul + 0.5))

          -- Spawn BladeWave as a real projectile (sprite-based, travels rightward)
          self.projectiles = self.projectiles or {}
          table.insert(self.projectiles, {
            kind       = 'projectile',
            asset      = 'BladeWave',
            x          = (a.x or 0) + 14,
            y          = (a.y or 0) + 16,
            vx         = 90, -- travel speed px/s
            vy         = 0,
            rot        = 0,
            scale      = 2,
            frame      = 1,
            animT      = 0,
            alive      = true,
            side       = 'ally',
            owner      = a,
            dmg        = dmg,
            maxTargets = info.maxTargets or 2,
            hitTargets = {},
            life       = 2.0,
          })
          a._pendingBladeWave = nil
        end
      end
    end

    -- Darklord Spell delayed projectile spawn gate (attack2 frame 6)
    for _, a in ipairs(self.allies) do
      if a.alive and a._pendingDarkOrbCrash and a.anim and a.anim.name == 'attack2' then
        local frame = a.anim.frame or 1
        local trigger = 6
        if frame >= trigger then
          local info = a._pendingDarkOrbCrash
          local tgt = info.target
          if not (tgt and tgt.alive) then
            tgt = ({ findNearest(a, self.enemies) })[1]
          end
          if tgt and tgt.alive and self.assets and self.assets.projectiles and self.assets.projectiles.DarkOrbCrash then
            local projDef = self.assets.projectiles.DarkOrbCrash
            local baseATK = (a.dmg or 5) * getItemAtkMul(self) * (a._forestDmgMul or 1.0)
            local dmg = math.max(0, math.floor(baseATK * (info.dmgMul or 1.20) + 0.5))
            local sx = (a.x or 0) + 16 -- start near ally center
            local sy = (a.y or 0) + 20 -- adjusted down for visual alignment
            local tx = tgt.x or sx + 32
            local ty = tgt.y or sy
            local dx, dy = (tx - sx), (ty - sy)
            local dist = math.sqrt(dx * dx + dy * dy)
            local spd = projDef.travelSpeed or 240
            local vx, vy = 0, 0
            if dist > 1e-3 then vx, vy = dx / dist * spd, dy / dist * spd end
            local travelTime = (dist > 1e-3) and (dist / spd) or 0
            local animTime = (projDef.speed or 0.08) * (projDef.frames or 4)
            local life = travelTime + animTime + 1.0 -- extra life
            local p = {
              kind = 'projectile',
              asset = 'DarkOrbCrash',
              x = sx,
              y = sy,
              vx = vx,
              vy = vy,
              alive = true,
              frame = 1,
              animT = 0,
              side = a.side,
              dmg = dmg,
              life = life,
              targetRef = tgt,
              maxTargets = info.maxTargets or 3,
              stunDur = info.stunDur or 1.0,
              hitTargets = {}, -- track hit targets to avoid multi-hit on same target if piercing
              isAOE = true,    -- custom flag for AOE handling
            }
            table.insert(self.projectiles, p)
          end
          a._pendingDarkOrbCrash = nil
        end
      end
    end

    -- Grimwolf Orc ally: summon two Wolves at attack2 frame 6
    for _, a in ipairs(self.allies) do
      if a.alive and a._grimwolfSummonPending and a.anim and a.anim.name == 'attack2' and (not a._grimwolfSummonFired) then
        local frame = a.anim.frame or 1
        if frame >= 6 then
          local off = 24
          local x1 = (a.x or 0) + off
          local x2 = (a.x or 0) + off * 2
          local ybase = a.y or 0
          local vj = math.floor((love.math.random() - 0.5) * 10)
          local bandTop = self.groundTopY or ((self.area and self.area.y) or (ybase - 20))
          local bandBot = self.groundBotY or ((self.area and (self.area.y + self.area.h)) or (ybase + 20))
          local half = 16
          local y1 = math.max(bandTop + half, math.min(bandBot - half, ybase + vj))
          local y2 = math.max(bandTop + half, math.min(bandBot - half, ybase - vj))

          local w1 = makeAlly('ENEMY_Wolf', x1, y1)
          local w2 = makeAlly('ENEMY_Wolf', x2, y2)
          local wp = enemyPresets and (enemyPresets.Wolf or enemyPresets['늑대']) or nil
          local function applyWolfStats(w)
            if not w then return end
            w.isSummon = true
            w.master = a
            -- Summons must have a lifetime or they are culled immediately by the update loop
            w.life = 15.0
            w.kind = 'Wolf'
            w.skin = 'Wolf'
            w.role = 'warrior'
            if wp then
              w.maxhp = wp.hp
              w.hp = w.maxhp
              w.dmg = wp.dmg
              w.distance = wp.distance
              w.atkPeriod = wp.atkPeriod
              w.atkTicks = toTicks(w.atkPeriod)
            end
            w.displayName = (wp and wp.nameKo) or '늑대'

            -- Shadow Grimwolf Orc summons use Wolf_S.png (flipped)
            if a.isShadowMinion then
              self._shadowVariantCache = self._shadowVariantCache or {}
              local key = 'Wolf'
              local img = self._shadowVariantCache[key]
              if img == nil then
                img = false
                if Assets and Assets.unitsMeta and Assets.unitsMeta[key] and Assets.unitsMeta[key].used then
                  local path = Assets.unitsMeta[key].used
                  local sPath = path:gsub("(%.[^%.]+)$", "_S%1")
                  if sPath ~= path and love.filesystem.getInfo(sPath) then
                    local ok, im = pcall(love.graphics.newImage, sPath)
                    if ok and im then
                      im:setFilter('nearest', 'nearest')
                      img = im
                    end
                  end
                end
                self._shadowVariantCache[key] = img
              end
              if img ~= false then
                w.customImage = img
              end
              w.facing = -1
            end

            local rnd = (love and love.math and love.math.random) or math.random
            local d1, d2, d3 = 0.20, 0.35, 0.25
            local n1 = 2 + (rnd(0, 1) or 0)
            local p1dots = {}
            local rad = 14
            for j = 1, n1 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
              p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
            end
            w.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = { 0.95, 0.45, 0.45 } }
            table.insert(self.allies, w)
          end

          applyWolfStats(w1)
          applyWolfStats(w2)

          a._grimwolfSummonFired = true
          a._grimwolfSummonPending = false
          a._casting = false
          a._suppressAttack = false
          a._forceAnim = nil
          a._forceAnimT = 0
        end
      end
    end

    -- Cavalry delayed damage gate: apply stored hit and pending heals at attack frame
    -- Default: frame 4
    -- Holy Cavalier (성기병 / MiniHorseMan03_hp02): frame 2
    for _, a in ipairs(self.allies) do
      if a.alive and a.sym == 'H' and a._pendingCavalryHit and a.anim and a.anim.name == 'attack' then
        local frame = a.anim.frame or 1
        local isHolyCavalier = (a.subclass == '성기병')
            or (a.subclassName == '성기병')
            or (a.subclassKey == 'MiniHorseMan03_hp02')
            or (a.subclass == 'MiniHorseMan03_hp02')
        local isUrgan = (a.subclass == '우르간')
            or (a.subclassName == '우르간')
            or (a.subclassKey == '우르간')
            or (a.subclass == 'Urgan')
            or (a.subclassName == 'Urgan')
            or (a.subclassKey == 'Urgan')
        local isWarbear = (a.subclass == '워베어')
            or (a.subclassName == '워베어')
            or (a.subclassKey == '워베어')
        local isSkullHeavyCavalry = (a.subclass == '해골 중기병')
            or (a.subclassName == '해골 중기병')
            or (a.subclassKey == '해골 중기병')
        local isDeathKnight = (a.subclass == '데스 나이트')
            or (a.subclassName == '데스 나이트')
            or (a.subclassKey == '데스 나이트')
            or (a.subclass == 'Death Knight')
        local isDeathLord = (a.subclass == '데스 로드')
            or (a.subclassName == '데스 로드')
            or (a.subclassKey == '데스 로드')
            or (a.subclass == 'Death Lord')
            or (a.subclassKey == 'Death Lord')
        local isGrizzle = (a.subclass == '그리즐')
            or (a.subclassName == '그리즐')
            or (a.subclassKey == '그리즐')
        local trigger = (isSkullHeavyCavalry or isDeathKnight or isDeathLord) and 5 or
            ((isHolyCavalier or isUrgan or isWarbear or isGrizzle) and 2 or 4)
        if frame >= trigger then
          local info = a._pendingCavalryHit
          local target = info and info.target
          if not (target and target.alive) then
            target = ({ findNearest(a, self.enemies) })[1]
          end
          if target and target.alive then
            -- Compute actual damage pre-reduction for heals based on current HP snapshot
            local actual = math.max(0, math.min(info.dmg or (a.dmg or 5), target.hp or (info.dmg or 5)))
            damageEnemy(target, info.dmg or (a.dmg or 5), a)
            spawnMeleePierceProjectile(a, target, info.dmg or (a.dmg or 5))
            if info.overdriveChop and self.vfx and target then
              local txc, tyc
              if target.colX and target.colY and target.colW and target.colH then
                txc = target.colX + (target.colW or 0) * 0.5
                tyc = target.colY + (target.colH or 0) * 0.5
              else
                txc, tyc = target.x, target.y
              end
              -- Stronger squash for Overdrive impact feel
              target.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
              if txc and tyc then
                local ang = -math.pi * 0.25
                local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                local w = 3
                local col = { 1.00, 0.90, 0.60 }
                table.insert(self.vfx,
                  { kind = 'riposte_chop', t = 0, dur = 0.20, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
              end
            end
            if info.isIronclad and self.vfx then
              -- Use Sanctified Strike VFX (Eldguard style)
              local tx, ty, fixedS = computePreciseMarkAnchor(target)
              local S              = math.max(16, math.floor((fixedS or 32) + 0.5))
              local len            = math.max(8, math.floor(S * 0.34 + 0.5))
              local th             = math.max(3, math.floor(S * 0.14 + 0.5))
              if th > len then th = math.max(2, len - 1) end
              table.insert(self.vfx,
                {
                  kind = 'sanctified_flash',
                  t = 0,
                  dur = 0.40,
                  x = tx,
                  y = ty,
                  s = S,
                  len = len,
                  th =
                      th
                })
            end
            -- Abyss Thrust pending heal
            if a._pendingCavalryAbyss and a.skill and a.skill.kind == 'AbyssThrust' then
              local frac = a._pendingCavalryAbyss.healFrac or 0.25
              local heal = math.max(0, math.floor(actual * frac + 0.5))
              a.hp = math.min(a.maxhp or a.hp or 0, (a.hp or 0) + heal)
              a.skill.ready = false; a.skill.cdT = 0.0
              -- Lifesteal VFX (reuse Dark Knight visuals)
              local col = (self.ui and self.ui.battle and self.ui.battle.darkHarvestColor) or { 0.12, 0.08, 0.13 }
              if target and target.alive then
                local txc, tyc
                if target.colX and target.colY and target.colW and target.colH then
                  txc = target.colX + (target.colW or 0) * 0.5
                  tyc = target.colY + (target.colH or 0) * 0.5
                else
                  txc, tyc = target.x, target.y
                end
                local ang = -math.pi * 0.25
                local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                local w = 3
                table.insert(self.vfx,
                  { kind = 'riposte_chop', t = 0, dur = 0.14, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
              end
              a.dhGlow = { t = 0, dur = 0.12, color = col }
              if target then
                local pxs = {}
                local n = 8 +
                    (((love and love.math and love.math.random) and love.math.random(0, 6)) or math.random(0, 6))
                local tx, ty
                if target.colX and target.colY and target.colW and target.colH then
                  tx = target.colX + (target.colW or 0) * 0.5
                  ty = target.colY + (target.colH or 0) * 0.5
                else
                  tx = target.x; ty = target.y
                end
                for i = 1, n do
                  local px, py
                  if target.colX and target.colY and target.colW and target.colH then
                    local rx = (love and love.math and love.math.random) and love.math.random() or math.random()
                    local ry = (love and love.math and love.math.random) and love.math.random() or math.random()
                    px = target.colX + (target.colW or 0) * rx
                    py = target.colY + (target.colH or 0) * ry
                  else
                    px = target.x; py = target.y
                  end
                  local ang = ((love and love.math and love.math.random) and love.math.random() or math.random()) * 2 *
                      math.pi
                  local spd = 40 +
                      (((love and love.math and love.math.random) and love.math.random(0, 40)) or math.random(0, 40))
                  table.insert(pxs,
                    { x = px, y = py, vx = math.cos(ang) * spd, vy = math.sin(ang) * spd, age = 0, life = 0.6, size = 1 })
                end
                table.insert(self.vfx,
                  {
                    kind = 'darkharvest',
                    t = 0,
                    dur = 0.75,
                    tint = col,
                    ax = a.x,
                    ay = a.y,
                    tx = tx,
                    ty = ty,
                    particles =
                        pxs
                  })
              end
            end
            -- Dark Harvest pending heal
            if a._pendingCavalryDH and a.skill and a.skill.kind == 'DarkHarvest' and a.skill.ready then
              local frac = a.skill.healFrac or 0.25
              local heal = math.max(0, math.floor(actual * frac + 0.5))
              a.hp = math.min(a.maxhp or a.hp or 0, (a.hp or 0) + heal)
              a.skill.ready = false; a.skill.cdT = 0.0
              local col = (self.ui and self.ui.battle and self.ui.battle.darkHarvestColor) or { 0.12, 0.08, 0.13 }
              if target and target.alive then
                local txc, tyc
                if target.colX and target.colY and target.colW and target.colH then
                  txc = target.colX + (target.colW or 0) * 0.5
                  tyc = target.colY + (target.colH or 0) * 0.5
                else
                  txc, tyc = target.x, target.y
                end
                local ang = -math.pi * 0.25
                local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                local w = 3
                table.insert(self.vfx,
                  { kind = 'riposte_chop', t = 0, dur = 0.14, x = txc, y = tyc, ang = ang, len = len, w = w, col = col })
              end
              a.dhGlow = { t = 0, dur = 0.12, color = col }
              if target then
                local pxs = {}
                local n = 8 + ((love and love.math and love.math.random(0, 6)) or math.random(0, 6))
                local tx, ty
                if target.colX and target.colY and target.colW and target.colH then
                  tx = target.colX + (target.colW or 0) * 0.5
                  ty = target.colY + (target.colH or 0) * 0.5
                else
                  tx = target.x; ty = target.y
                end
                for i = 1, n do
                  local px, py
                  if target.colX and target.colY and target.colW and target.colH then
                    local rx = (love and love.math and love.math.random) and love.math.random() or math.random()
                    local ry = (love and love.math and love.math.random) and love.math.random() or math.random()
                    px = target.colX + (target.colW or 0) * rx
                    py = target.colY + (target.colH or 0) * ry
                  else
                    px = target.x; py = target.y
                  end
                  local ang = ((love and love.math and love.math.random) and love.math.random() or math.random()) * 2 *
                      math.pi
                  local spd = 40 +
                      (((love and love.math and love.math.random) and love.math.random(0, 40)) or math.random(0, 40))
                  table.insert(pxs,
                    { x = px, y = py, vx = math.cos(ang) * spd, vy = math.sin(ang) * spd, age = 0, life = 0.6, size = 1 })
                end
                table.insert(self.vfx,
                  {
                    kind = 'darkharvest',
                    t = 0,
                    dur = 0.75,
                    tint = col,
                    ax = a.x,
                    ay = a.y,
                    tx = tx,
                    ty = ty,
                    particles =
                        pxs
                  })
              end
            end
          end
          a._pendingCavalryHit = nil
          a._pendingCavalryAbyss = nil
          a._pendingCavalryDH = nil
          if a._isBraceAttack then
            a._braceNextHit = false
            a._braceVFXVisible = false
            a._isBraceAttack = false
          end
        end
      elseif a.sym == 'H' and a._pendingCavalryHit then
        a._pendingCavalryHit = nil
      end
    end

    -- Apply gentle vertical separation after movement (affects visual stacking only)
    applyVerticalSeparation(self.allies, allyHalf, bandTop, bandBot)
    applyVerticalSeparation(self.enemies, enemyHalf, bandTop, bandBot)

    -- Advance enemy animations (generic by enemy skin)
    for _, e in ipairs(self.enemies) do
      if e.alive and e.anim and self.assets and self.assets.units then
        local unit = e.skin and self.assets.units[e.skin] or nil
        if unit then
          local currentIsRaider = (e.kind == 'Orc Axe Raider' or e.kind == '오크 습격자')
          local currentIsBerserker = (e.kind == 'Orc Berserker' or e.kind == '오크 광전사')
          -- Summoner Orc: periodic special attack2 every 3s with frame-5 summon
          if (e.kind == 'Summoner Orc' or e.kind == '서머너 오크') and (not e.dying) then
            local hasOpponents = false
            for _, a in ipairs(self.allies) do
              if a.alive and not a.dying then
                hasOpponents = true; break
              end
            end
            if hasOpponents then
              e._summonCd = (e._summonCd or 0) + dt
              if (e._summonCd >= 3.0) and (not e._summonPending) then
                e._summonPending = true
                e._summonFired = false
                -- consume exactly 3s; preserve any surplus to keep cadence steady
                e._summonCd = e._summonCd - 3.0
                -- force attack2 animation to play as the summoning animation
                if e.anim and e.anim.name ~= 'attack2' then
                  e.anim.name = 'attack2'; e.anim.t = 0; e.anim.frame = 1
                end
              end
            else
              -- No opponents: cancel/hold summon
              e._summonCd = 0
              e._summonPending = false
              e._summonFired = false
            end
          end

          -- Howl Orc: periodic special attack3 every 3s with frame-5 knockback and ASPD stacking
          if (e.kind == 'Howl Orc' or e.kind == '하울 오크') and (not e.dying) then
            local hasOpponents = false
            for _, a in ipairs(self.allies) do
              if a.alive and not a.dying then
                hasOpponents = true; break
              end
            end
            if hasOpponents then
              e._howlCd = (e._howlCd or 0) + dt
              if (e._howlCd >= 3.0) and (not e._howlPending) then
                e._howlPending = true
                e._howlApplied = false
                -- preserve surplus to keep cadence steady
                e._howlCd = e._howlCd - 3.0
                -- Start special animation immediately
                if e.anim and e.anim.name ~= 'attack3' then
                  e.anim.name = 'attack3'; e.anim.t = 0; e.anim.frame = 1
                end
              end
            else
              -- No opponents: reset timers/state
              e._howlCd = 0
              e._howlPending = false
              e._howlApplied = false
            end
          end

          -- Orc Berserker: periodic special attack3 every 5s (melee knockback swing)
          if (e.kind == 'Orc Berserker' or e.kind == '오크 광전사') and (not e.dying) then
            e._berserkCd = (e._berserkCd or 0) + dt
            if (e._berserkCd >= 5.0) and (not e._berserkPending) then
              e._berserkPending = true
              e._berserkApplied = false
              -- preserve surplus to keep cadence steady
              e._berserkCd = e._berserkCd - 5.0
            end
          end

          -- Grimwolf Orc (boss): periodic summon via attack2 (wolves spawn on frame gate below)
          if (e.kind == 'Grimwolf Orc' or e.kind == '그림울프 오크') and (not e.dying) then
            local interval = 4.0
            e._summonCd = (e._summonCd or 0) + dt
            if (e._summonCd >= interval) and (not e._summonPending) then
              e._summonPending = true
              e._summonFired = false
              e._summonCd = e._summonCd - interval
              -- Force attack2 animation to play as the summoning animation
              if e.anim then
                e.anim.name = 'attack2'
                e.anim.t = 0
                e.anim.frame = 1
              end
            end
          end

          local animName = e.anim.name or 'walk'
          local animDef = unit.animations[animName] or unit.animations.walk or unit.animations.idle
          -- Per-enemy desync: slight speed variance and initial phase/frame once
          e.anim._speedMul = e.anim._speedMul or (0.9 + love.math.random() * 0.2)
          local spd = animDef.speed or 0.12
          if not e.anim._desynced then
            local frames0 = animDef.frames or 1
            if frames0 > 1 then
              e.anim.frame = love.math.random(1, frames0)
            else
              e.anim.frame = 1
            end
            e.anim.t = love.math.random() * spd * 0.9
            e.anim._desynced = true
          end
          -- Speed up enemy attack animations proportional to current ASPD (visual sync to faster attacks)
          local speedMul = (e.anim._speedMul or 1)
          if e.anim and (e.anim.name == 'attack' or e.anim.name == 'attack2') then
            local basePeriod = (e._baseAtkPeriod or e.atkPeriod or 1.0)
            local curPeriod = (e.atkPeriod or basePeriod)
            if basePeriod and basePeriod > 1e-6 and curPeriod and curPeriod > 1e-6 then
              local aspdFactor = basePeriod / curPeriod
              if aspdFactor < 0.5 then aspdFactor = 0.5 elseif aspdFactor > 3.0 then aspdFactor = 3.0 end
              speedMul = speedMul * aspdFactor
            end
          end
          -- Apply Chill slowdown to animation speed
          if e.chill and (e.chill.dur or 0) > 0 then
            speedMul = speedMul * (1 - (e.chill.slowFrac or 0.30))
          end
          local curAnimDt = (timeStopActive and not isTimeless(e)) and 0 or animDt
          e.anim.t = (e.anim.t or 0) + curAnimDt * speedMul
          if e.anim.t >= spd then
            e.anim.t = e.anim.t - spd
            e.anim.frame = (e.anim.frame or 1) + 1
            if e.anim.frame > (animDef.frames or 1) then
              if e.anim.name == 'death' then
                -- finalize death
                e.anim.frame = animDef.frames or 1
                if not e._shadowConsumed and not e._shadowConsumedPending then
                  e.alive = false
                end
              elseif animDef.loop then
                e.anim.frame = 1
              else
                -- Non-loop end: for attacks, immediately return to idle so next attack can restart anim
                if (e.anim.name == 'attack' or e.anim.name == 'attack2') then
                  -- Howl Orc: seamlessly chain attack/attack2 without idle gap while in melee
                  if (e.kind == 'Howl Orc' or e.kind == '하울 오크') and e._meleeLoop then
                    local nextAnim = (e.anim.name == 'attack') and 'attack2' or 'attack'
                    e._lastAttackAnim = nextAnim
                    e.anim.name = nextAnim
                    e.anim.frame = 1
                    e.anim.t = 0
                  else
                    e.anim.name = 'idle'
                    e.anim.frame = 1
                    e.anim.t = 0
                  end
                  -- Grimwolf Orc: clear summon pending state after attack2 finishes
                  if (e.kind == 'Grimwolf Orc' or e.kind == '그림울프 오크') then
                    e._summonPending = false
                    e._summonFired = false
                  end
                elseif (e.anim.name == 'attack3') then
                  -- Special finished (Howl Orc / Orc Berserker)
                  if (e.kind == 'Howl Orc' or e.kind == '하울 오크') then
                    e._howlPending = false
                    e._howlApplied = false
                  elseif (e.kind == 'Orc Berserker' or e.kind == '오크 광전사') then
                    e._berserkPending = false
                    e._berserkApplied = false
                  end
                  e.anim.name = 'idle'
                  e.anim.frame = 1
                  e.anim.t = 0
                else
                  -- For other non-loop (e.g., hit), clamp to last frame
                  e.anim.frame = animDef.frames or 1
                end
              end
            end


            -- Howl Orc: apply knockback and ASPD stack at attack3 frame 5 once per cast
            if (e.kind == 'Howl Orc' or e.kind == '하울 오크') and e._howlPending then
              if e.anim and e.anim.name == 'attack3' and (not e._howlApplied) then
                local triggerFrame = 5
                if (e.anim.frame or 1) >= triggerFrame then
                  -- Knockback nearby allies away from Howl Orc using an impulse for smooth push
                  local r = 44
                  local r2 = r * r
                  local kickSpeed = 320 -- px/sec initial impulse
                  local splashCount = 0
                  for _, a in ipairs(self.allies) do
                    if a.alive and not a.dying then
                      local ax, ay = a.x or 0, a.y or 0
                      local dx, dy = ax - (e.x or 0), ay - (e.y or 0)
                      local d2 = dx * dx + dy * dy
                      if d2 <= r2 and d2 > 0 then
                        local d = math.sqrt(d2)
                        local nx, ny = dx / d, dy / d
                        a._kb = a._kb or {}
                        a._kb.vx = (a._kb.vx or 0) + nx * kickSpeed
                        a._kb.vy = (a._kb.vy or 0) + ny * (kickSpeed * 0.35)
                        a._kb.t = 0.0
                        a._kb.dur = 0.30
                        -- 200% attack power splash damage to max 3 units
                        if splashCount < 3 then
                          damageAlly(a, (e.dmg or 5) * 2.0, e)
                          splashCount = splashCount + 1
                        end
                      end
                    end
                  end
                  -- Increase Howl Orc attack speed multiplicatively, with a reasonable cap
                  e._howlStacks = (e._howlStacks or 0) + 1
                  local inc = 0.08 -- +8% ASPD per use
                  local cap = 1.80 -- cap total ASPD multiplier at 1.8x
                  e._aspdMul = math.min(cap, (e._aspdMul or 1.0) * (1.0 + inc))
                  e.atkPeriod = (e._baseAtkPeriod or e.atkPeriod or 0.90) / math.max(0.05, e._aspdMul)
                  e.atkTicks = toTicks(e.atkPeriod)
                  e._howlApplied = true
                end
              elseif e.anim and e.anim.name ~= 'attack3' then
                -- Interrupted (e.g. stunned)
                e._howlPending = false
                e._howlApplied = false
              end
            end

            -- Orc Berserker: attack3 knockback swing (80% ATK, max 2 nearby allies)
            if (e.kind == 'Orc Berserker' or e.kind == '오크 광전사') and e._berserkPending then
              if e.anim and e.anim.name == 'attack3' and (not e._berserkApplied) then
                local triggerFrame = 3
                if (e.anim.frame or 1) >= triggerFrame then
                  local r = 60
                  local r2 = r * r
                  local targets = {}
                  for _, a in ipairs(self.allies) do
                    if a.alive and not a.dying then
                      local dx, dy = (a.x or 0) - (e.x or 0), (a.y or 0) - (e.y or 0)
                      local d2 = dx * dx + dy * dy
                      if d2 <= r2 and d2 > 0 then
                        table.insert(targets, a)
                      end
                    end
                  end
                  table.sort(targets, function(x, y)
                    local d1 = (x.x - e.x) ^ 2 + (x.y - e.y) ^ 2
                    local d2 = (y.x - e.x) ^ 2 + (y.y - e.y) ^ 2
                    return d1 < d2
                  end)

                  local maxTargets = 2
                  local baseATK = (e.dmg or 5)
                  local dmg = math.max(0, math.floor(baseATK * 0.80 + 0.5))
                  local force = 480
                  for i = 1, math.min(#targets, maxTargets) do
                    local a = targets[i]
                    damageAlly(a, dmg, e)
                    local kx = (a.x - e.x)
                    local ky = (a.y - e.y)
                    local len = math.sqrt(kx * kx + ky * ky)
                    if len > 0.001 then kx, ky = kx / len, ky / len else kx, ky = 1, 0 end
                    a._kb = a._kb or {}
                    a._kb.vx = (a._kb.vx or 0) + kx * force
                    a._kb.vy = (a._kb.vy or 0) + ky * (force * 0.45)
                    a._kb.t = 0.0
                    a._kb.dur = 0.35
                  end
                  e._berserkApplied = true
                end
              elseif e.anim and e.anim.name ~= 'attack3' then
                -- Interrupted (e.g. stunned)
                e._berserkPending = false
                e._berserkApplied = false
              end
            end
            -- Orc Axe Raider or Orc Berserker: spawn throwing axe on attack2 frame 3
            if (currentIsRaider or currentIsBerserker) and e.shotPending then
              if e.anim and e.anim.name == 'attack2' then
                local skipBerserkerAxe = false
                -- Interrupt check for Berserker: if target is now in melee range, switch to melee attack
                if currentIsBerserker then
                  local t = e.pendingTarget or ({ findNearest(e, self.allies) })[1]
                  if t and t.alive and aabbOverlap(e, t, 1) then
                    e.shotPending = false
                    e.pendingTarget = nil
                    e.anim.name = 'attack'
                    e.anim.frame = 1
                    e.anim.t = 0
                    e._pendingOrcHit = { target = t, dmg = (e.dmg or 5) }
                    skipBerserkerAxe = true
                  end
                end

                local triggerFrame = 3
                if (not skipBerserkerAxe) and (e.anim.frame or 1) >= triggerFrame then
                  -- Pick target: pending if alive else reacquire nearest ally
                  local target = e.pendingTarget
                  if not (target and target.alive and not target.dying) then
                    target = ({ findNearest(e, self.allies) })[1]
                  end
                  if target then
                    -- Compute start point from current frame bounds, accounting for facing mirror
                    local b = unit and unit.bounds and unit.bounds.attack2 and
                        unit.bounds.attack2
                        [math.min(e.anim.frame or 1, (unit.animations.attack2 and unit.animations.attack2.frames) or 1)]
                    local frameW = unit.frameW or 32
                    local frameH = unit.frameH or 32
                    local sx = enemySize / (frameW > 0 and frameW or 32)
                    local sy = enemySize / (frameH > 0 and frameH or 32)
                    local baseX = (e.x or 0) - (frameW * sx) * 0.5
                    local baseY = (e.y or 0) - (frameH * sy) * 0.5
                    local facing = (e.facing or -1)
                    local localX, localY
                    if b then
                      if facing < 0 then
                        -- mirrored left-facing: front side corresponds to mirrored left edge
                        localX = (frameW - ((b.x or 0) + (b.w or frameW)))
                      else
                        localX = (b.x or 0) + (b.w or frameW)
                      end
                      localY = (b.y or 0) + (b.h or frameH) * 0.60
                    else
                      -- Fallback to center
                      localX = frameW * ((facing < 0) and 0.25 or 0.75)
                      localY = frameH * 0.55
                    end
                    local startX = baseX + localX * sx
                    local startY = baseY + localY * sy
                    -- Target center (use tight collider center if available)
                    local targetX, targetY
                    if target.colX and target.colY and target.colW and target.colH then
                      targetX = target.colX + target.colW * 0.5
                      targetY = target.colY + target.colH * 0.5
                    else
                      targetX = target.x
                      targetY = target.y
                    end
                    local projScale = enemySize / (frameW > 0 and frameW or 32)
                    local projDmg = (e.dmg or 5)
                    if currentIsBerserker then projDmg = projDmg * 0.6 end
                    spawnArrow(startX, startY, targetX, targetY, projDmg, projScale, 'ThrowingAxe', { side = 'enemy' })
                  end
                  e.shotPending = false
                  e.pendingTarget = nil
                end
              else
                -- If animation changed before trigger (e.g. knocked back or stunned), cancel to avoid stuck state
                e.shotPending = false
                e.pendingTarget = nil
              end
            end

            -- Grimwolf Orc: summon two Wolves at attack2 frame 6
            if (e.kind == 'Grimwolf Orc' or e.kind == '그림울프 오크') and e._summonPending then
              if (e.anim and e.anim.name == 'attack2') then
                if not e._summonFired then
                  local triggerFrame = 6
                  if (e.anim.frame or 1) >= triggerFrame then
                    -- Fixed spawn positions: always to the RIGHT side of Grimwolf Orc regardless of facing
                    -- 사용자 요청: 늑대는 항상 그림울프 오크 x 위치의 오른쪽에 소환
                    local x1 = (e.x or 0) + (enemySize * 0.8)
                    local x2 = (e.x or 0) + (enemySize * 1.6)
                    -- Clamp Y within ground band and add slight variance
                    local ybase = e.y or 0
                    local vj = math.floor((love.math.random() - 0.5) * enemyHalf * 0.6)
                    local y1 = math.max(bandTop + enemyHalf, math.min(bandBot - enemyHalf, ybase + vj))
                    local y2 = math.max(bandTop + enemyHalf, math.min(bandBot - enemyHalf, ybase - vj))
                    -- Spawn wolves (base stats, unscaled)
                    local w1 = makeEnemy('Wolf', x1, y1, 1.0, 1.0)
                    local w2 = makeEnemy('Wolf', x2, y2, 1.0, 1.0)
                    if w1 then
                      w1.skin = 'Wolf'; w1._spawnOrientPending = true
                      -- Grimwolf Orc summoned wolf: should NOT reduce baseHP when exiting battlefield
                      w1.noBaseDamage = true
                      -- Initialize spawn VFX same as roster units (MiniSwordMan spawn effect)
                      do
                        local rnd = (love and love.math and love.math.random) or math.random
                        local d1, d2, d3 = 0.20, 0.35, 0.25
                        local n1 = 2 + (rnd(0, 1) or 0)
                        local p1dots = {}
                        local rad = math.max(2, math.floor(enemySize * 0.22 + 0.5))
                        for j = 1, n1 do
                          local ang = (rnd() or 0.0) * (2 * math.pi)
                          local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
                          p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
                        end
                        -- Tint matches Warrior ('W') slot spawn for visual parity
                        local tint = { 0.95, 0.45, 0.45 }
                        w1.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = tint }
                      end
                      table.insert(self.enemies, w1)
                    end
                    if w2 then
                      w2.skin = 'Wolf'; w2._spawnOrientPending = true
                      -- Grimwolf Orc summoned wolf: should NOT reduce baseHP when exiting battlefield
                      w2.noBaseDamage = true
                      do
                        local rnd = (love and love.math and love.math.random) or math.random
                        local d1, d2, d3 = 0.20, 0.35, 0.25
                        local n1 = 2 + (rnd(0, 1) or 0)
                        local p1dots = {}
                        local rad = math.max(2, math.floor(enemySize * 0.22 + 0.5))
                        for j = 1, n1 do
                          local ang = (rnd() or 0.0) * (2 * math.pi)
                          local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
                          p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
                        end
                        local tint = { 0.95, 0.45, 0.45 }
                        w2.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = tint }
                      end
                      table.insert(self.enemies, w2)
                    end
                    -- Flag fired for this animation instance
                    e._summonFired = true
                    e._summonPending = false
                  end
                end
              else
                -- Animation changed (interrupted), clear summon pending
                e._summonPending = false
                e._summonFired = false
              end
            end
          end
        end
      end
    end

    -- Death safety: ensure dying enemies finalize even if an animation asset is missing or loops
    local function getEnemyDeathDuration(e)
      local unit = getUnitAssetForEnemy(e)
      local anim = unit and unit.animations and unit.animations.death
      local frames = (anim and anim.frames) or 1
      local spd = (anim and anim.speed) or 0.12
      return math.max(0.18, frames * spd)
    end
    for _, e in ipairs(self.enemies) do
      if e.alive and e.dying then
        -- Skip normal death logic if self destructing (handled in main update loop)
        if e.selfDestructing then
          -- Maintain idle animation
          if e.anim and e.anim.name ~= 'idle' then
            e.anim.name = 'idle'; e.anim.t = 0; e.anim.frame = 1
          end
        else
          -- Reassert death anim in case any code changed it while dying
          if e.anim and e.anim.name ~= 'death' then
            e.anim.name = 'death'; e.anim.t = 0; e.anim.frame = 1
          end
          e.deathT = (e.deathT or 0.0) + dt
          local dur = getEnemyDeathDuration(e)
          -- Small grace to show the last frame briefly
          if (e.deathT or 0) >= (dur + 0.10) then
            if e._shadowConsumedPending then
              -- Trigger the actual suction effect now that death anim is done
              e._shadowConsumed = true
              e._shadowConsumedT = 0
              if _G.Render2 and _G.Render2.addShadowSuckEffect then
                local tx, ty = computePreciseMarkAnchor(e)
                local src = e._shadowConsumedPending.source
                local sx, sy = tx, ty -- Default to origin if no source
                if src then
                  sx, sy = computePreciseMarkAnchor(src)
                end
                _G.Render2.addShadowSuckEffect(tx, ty, sx, sy)
              end
              e._shadowConsumedPending = nil
            end

            if e._shadowConsumed then
              e._shadowConsumedT = (e._shadowConsumedT or 0) + dt
              -- Hold in "consumed" state until suction ends (1.2s to match render2 VFX)
              if (e._shadowConsumedT or 0) >= 1.2 then
                e.alive = false
                e._shadowConsumed = false
              end
            else
              e.alive = false
            end
          end
        end
      end
    end

    -- Revival management for allies
    for _, a in ipairs(self.allies) do
      if a.alive and a.reviving then
        a.reviveT = (a.reviveT or 0) + dt

        -- Determine durations dynamically
        local unit = getUnitAssetForAlly(a)
        local animDef = unit and unit.animations and unit.animations.death
        local deathDur = 0.6
        if animDef then deathDur = (animDef.frames or 1) * (animDef.speed or 0.15) end
        local riseStartTime = deathDur + 0.4
        local totalReviveDur = riseStartTime + deathDur

        -- Update promotion visual effect if active
        if a.promoteVis then
          a.promoteVis.t = (a.promoteVis.t or 0) + dt
          if a.promoteVis.t >= a.promoteVis.dur then
            -- We don't clear it here yet if it's synced with the rising animation,
            -- but let's keep it ticking. Actually, it will be cleared at totalReviveDur.
          end
        end

        -- Start rising (reverse death animation) after lying down for a bit
        if a.reviveT >= riseStartTime then
          if a.anim and a.anim.name == 'death' and not a.anim.reverse then
            a.anim.reverse = true
            if animDef then
              a.anim.frame = animDef.frames
              a.anim.t = 0
            end
            -- Visual feedback: flashing effect like promotion/level up
            -- promoteVis provides the rising aura beam and ramp-up/fade-out glow
            a.promoteVis = { t = 0, dur = deathDur, seed = math.random(1, 1000000) }

            -- SFX: Unit Class Up (Revival)
            if self.assets and self.assets.audio and self.assets.audio.unitClassUp then
              local s = self.assets.audio.unitClassUp
              local baseVol = (self.ui and self.ui.menuSettings and self.ui.menuSettings.sfxVolume) or 1.0
              local baseGain = (self.assets.audioBaseGain and self.assets.audioBaseGain.unitClassUp) or 1.0
              if s.isPlaying and s:isPlaying() then s:stop() end
              if s.setVolume then s:setVolume(baseVol * baseGain * 0.6) end -- 볼륨 60%로 감소
              s:play()
            end

            -- Add a satisfying unit-shake
            a.hitShake = { t = 0, dur = 0.4, amp = 3 }
          end
        end

        -- Update visual timers while reviving
        if a.hitFlash then
          a.hitFlash.t = (a.hitFlash.t or 0) + dt
          if a.hitFlash.t >= a.hitFlash.dur then a.hitFlash = nil end
        end
        if a.promoteVis then
          a.promoteVis.t = (a.promoteVis.t or 0) + dt
        end
        if a.hitShake then
          a.hitShake.t = (a.hitShake.t or 0) + dt
          if a.hitShake.t >= a.hitShake.dur then a.hitShake = nil end
        end

        if a.reviveT >= totalReviveDur then
          a.reviving = nil
          a.reviveT = nil
          a.reviveDur = nil
          a.dying = false
          a.promoteVis = nil -- Clear aura
          a.hitFlash = nil
          local boost = a._reviveHpFrac or 0.4
          a.hp = math.floor(a.maxhp * boost)

          -- Apply ATK buff
          local atkBoost = a._reviveAtkBoost or 0.2
          local dur = a._reviveBuffDur or 4
          a._reviveBuffT = dur
          a._reviveAtkAdd = math.floor(a.dmg * atkBoost)
          a.dmg = a.dmg + a._reviveAtkAdd

          -- Reset AI and animation
          a.coolTicks = 0
          a.shotPending = false
          a._forceAnim = nil
          a._forceAnimT = nil
          if a.anim then
            a.anim.name = 'idle'
            a.anim.t = 0
            a.anim.frame = 1
            a.anim.reverse = nil -- Clear reverse flag
          end
          -- Visual feedback
          a.hitShake = nil
          -- Post-revive invulnerability (연출용)
          a._invulnT = 0.5
          a.invuln = true
        end
      end
    end

    -- Undying Soul Rising management
    for _, a in ipairs(self.allies) do
      if a.alive and a.undyingSoulRising then
        a.reviveT = (a.reviveT or 0) + dt

        local unit = getUnitAssetForAlly(a)
        local animDef = unit and unit.animations and unit.animations.death
        local deathDur = 0.6
        if animDef then deathDur = (animDef.frames or 1) * (animDef.speed or 0.15) end
        local riseStartTime = deathDur + 0.4
        local totalRiseDur = riseStartTime + deathDur

        -- Start rising (reverse death animation)
        if a.reviveT >= riseStartTime then
          if a.anim and a.anim.name == 'death' and not a.anim.reverse then
            -- BECOME SOUL AT THIS MOMENT
            a.isUndyingSoul = true
            a.color = { 0.4, 0.7, 1.0, 0.6 }
            local atkFrac = a._undyingSoulAtkFrac or 0.4
            a.dmg = math.floor(a.dmg * atkFrac)

            a.anim.reverse = true
            if animDef then
              a.anim.frame = animDef.frames
              a.anim.t = 0
            end
            a.hitShake = { t = 0, dur = 0.4, amp = 3 }
          end
        end

        if a.reviveT >= totalRiseDur then
          a.undyingSoulRising = nil
          a.reviveT = nil
          a.dying = false
          a.hp = a.maxhp
          a.coolTicks = 0
          a.shotPending = false
          if a.anim then
            a.anim.name = 'idle'
            a.anim.t = 0
            a.anim.frame = 1
            a.anim.reverse = nil
          end
        end
      end
    end

    if passed > 0 then
      -- On sudden-death waves (judgement or boss), any pass is an instant loss regardless of hearts
      if self.suddenDeathWave then
        self.baseHP = 0
      else
        -- Buffer damage and reset aggregate timer (0.5s delay)
        self.baseDamageBuffer = (self.baseDamageBuffer or 0) + passed
        self.baseDamageTimer = 0.5
      end

      if self.baseHP < 0 then self.baseHP = 0 end

      self._waveEnemyBreached = true
    end

    -- Cleanup dead
    local function compact(list)
      local out = {}
      for _, e in ipairs(list) do if e.alive then table.insert(out, e) end end
      return out
    end
    self.allies = compact(self.allies)

    -- Undying Soul Wipeout: If all non-soul allies are gone (and none are reviving), souls also die.
    local nonSoulCount = 0
    for _, a in ipairs(self.allies) do
      if a.alive and not a.isUndyingSoul then
        -- A unit counts as "remaining" if they are not dying, or if they are currently in the process of reviving.
        if (not a.dying) or a.reviving then
          nonSoulCount = nonSoulCount + 1
        end
      end
    end

    if nonSoulCount == 0 then
      for _, a in ipairs(self.allies) do
        if a.isUndyingSoul and not a.dying then
          -- Mark for death so they don't stay alone on the field
          a.invuln = false -- Remove invulnerability so death can proceed normally if checked
          beginDeath(a)
        end
      end
    end

    -- Shadow Clone Management
    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying and not a.isClone and hasImprintId(a, 'shadow_clone') then
        local hpFrac, atkFrac, dur, respawn = getShadowCloneParams(a)

        -- If no clone is active and not on respawn cooldown, spawn one
        if not (a._cloneRef and a._cloneRef.alive and not a._cloneRef.dying) then
          a._cloneRespawnT = (a._cloneRespawnT or 0) + dt
          if a._cloneRespawnT >= respawn then
            local cx = a.x + (a.facing == 1 and -32 or 32)
            local cy = a.y + (love.math.random(-10, 10))
            local clone = makeAlly(a.sym, cx, cy)
            clone.isClone = true
            clone.master = a
            clone.grade = a.grade           -- Copy grade from master for correct color swap
            clone.jackpot5th = a.jackpot5th -- Copy prism status
            clone.maxhp = math.floor(a.maxhp * hpFrac)
            clone.hp = clone.maxhp
            clone.dmg = math.floor(a.dmg * atkFrac)
            clone.color = { 0.3, 0.3, 0.3, 0.85 } -- Increased opacity for better visibility
            clone.life = dur

            -- Inherit all imprints except shadow_clone
            if a.imprints then
              for _, imp in pairs(a.imprints) do
                if imp and imp.id ~= 'shadow_clone' then
                  table.insert(clone.imprints, imp)
                end
              end
            end

            -- Add spawn visual
            local rnd = (love and love.math and love.math.random) or math.random
            local d1, d2, d3 = 0.20, 0.35, 0.25
            local n1 = 2 + (rnd(0, 1) or 0)
            local p1dots = {}
            for j = 1, n1 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local r = math.floor(16 * (0.6 + (rnd() or 0.4)) + 0.5)
              p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
            end
            clone.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = { 0.2, 0.2, 0.2 } }

            table.insert(self.allies, clone)
            a._cloneRef = clone
            a._cloneRespawnT = 0
          end
        end
      end
    end
    -- Update existing clones' lifetimes
    for i = #self.allies, 1, -1 do
      local a = self.allies[i]
      if a.isClone and a.alive and not a.dying then
        a.life = (a.life or 0) - dt
        if a.life <= 0 then
          a.dying = true
          a.alive = false
          -- Clones disappear without normal death anim if they just expire
          if a.master then a.master._cloneRespawnT = 0 end
        end
      end
    end

    -- Panther Fury Management
    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying and not a.isClone and hasImprintId(a, 'panther_fury') then
        -- Get stats from imprint
        local hpFrac, atkFrac, dur, cooldown = 0.8, 1.0, 10, 5
        if a.imprints then
          for _, imp in pairs(a.imprints) do
            if imp.id == 'panther_fury' and imp.stats then
              hpFrac = tonumber(imp.stats.hpFrac) or hpFrac
              atkFrac = tonumber(imp.stats.atkFrac) or atkFrac
              dur = tonumber(imp.stats.dur) or dur
              cooldown = tonumber(imp.stats.cooldown) or cooldown
              break
            end
          end
        end

        -- Check if a panther already exists globally (including those currently dying)
        local pantherExists = false
        for _, al in ipairs(self.allies) do
          if al.alive and (al.sym == '흑표범 (Black Panther)' or al.sym == '흑표범') then
            pantherExists = true
            break
          end
        end

        if pantherExists then
          -- While panther exists, the cooldown timer stays at 0.
          a._pantherSpawnT = 0
        else
          -- Only count up once the previous panther is gone (or at the start of the wave)
          -- Use 'cooldown' as fallback for the first frame to trigger immediate spawn
          a._pantherSpawnT = (a._pantherSpawnT or cooldown) + dt
          if a._pantherSpawnT >= cooldown then
            local cx = a.x + (a.facing == 1 and -20 or 20)
            local cy = a.y + love.math.random(-5, 5)
            local panther = makeAlly('흑표범 (Black Panther)', cx, cy)
            panther.isSummon = true
            panther.master = a
            panther.maxhp = math.floor(a.maxhp * hpFrac)
            panther.hp = panther.maxhp
            panther.dmg = math.floor(a.dmg * atkFrac)
            panther.life = dur

            -- Add spawn visual (exactly like Wolf summon)
            local rnd = (love and love.math and love.math.random) or math.random
            local d1, d2, d3 = 0.20, 0.35, 0.25
            local n1 = 2 + (rnd(0, 1) or 0)
            local p1dots = {}
            local rad = 14
            for j = 1, n1 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
              p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
            end
            panther.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = { 0.95, 0.45, 0.45 } }

            table.insert(self.allies, panther)
            a._pantherSpawnT = 0
          end
        end
      end
    end

    -- Colossus Descent Management
    for _, a in ipairs(self.allies) do
      if a.alive and not a.dying and not a.isClone and hasImprintId(a, 'colossus_descent') then
        -- Get stats from imprint
        local hpFrac, atkFrac = 1.0, 0.4
        if a.imprints then
          for _, imp in pairs(a.imprints) do
            if imp.id == 'colossus_descent' and imp.stats then
              hpFrac = tonumber(imp.stats.hpFrac) or hpFrac
              atkFrac = tonumber(imp.stats.atkFrac) or atkFrac
              break
            end
          end
        end

        local colossusExists = false
        for _, al in ipairs(self.allies) do
          -- Important: match by symbol and master to allow multiple Prism Mages to have their own Colossus
          if al.alive and al.sym == '거신 (Colossus)' and al.master == a then
            colossusExists = true
            break
          end
        end

        if colossusExists then
          a._colossusSpawnT = 0
        else
          a._colossusSpawnT = (a._colossusSpawnT or 3.0) + dt
          if a._colossusSpawnT >= 3.0 then
            local offset = 24
            local cx = a.x + (a.facing == 1 and -offset or offset)
            local cy = a.y - 12 -- Slightly above the master
            local colossus = makeAlly('거신 (Colossus)', cx, cy)
            colossus.isSummon = true
            colossus.isColossus = true
            colossus.master = a
            colossus.maxhp = math.floor(a.maxhp * hpFrac)
            colossus.hp = colossus.maxhp
            colossus.dmg = math.floor(a.dmg * atkFrac)
            colossus.life = 9999 -- Persistent

            -- Stronger spawn VFX for Colossus
            local rnd = (love and love.math and love.math.random) or math.random
            local d1, d2, d3 = 0.30, 0.50, 0.30
            local n1 = 4 + (rnd(0, 2) or 0)
            local p1dots = {}
            local rad = 20
            for j = 1, n1 do
              local ang = (rnd() or 0.0) * (2 * math.pi)
              local r = math.floor(rad * (0.6 + (rnd() or 0.4)) + 0.5)
              p1dots[j] = { dx = r * math.cos(ang), dy = r * math.sin(ang), seed = rnd(1, 1000000) }
            end
            colossus.spawnVFX = { t = 0.0, phase = 1, dur = { d1, d2, d3 }, p1dots = p1dots, tint = { 0.8, 0.6, 0.4 } }

            table.insert(self.allies, colossus)
            a._colossusSpawnT = 0
          end
        end
      end
    end

    -- Grimwolf Orc ally summon (shadow minion): periodic wolf summon every cooldown (attack2 gate)
    for _, a in ipairs(self.allies) do
      local isGrimwolf = (a.kind == 'Grimwolf Orc' or a.kind == '그림울프 오크' or a.skin == 'Grimwolf Orc'
        or a.sym == 'ENEMY_Grimwolf Orc' or a.sym == 'ENEMY_그림울프 오크')
      if a.alive and not a.dying and isGrimwolf then
        local interval = 4.0
        a._grimwolfSummonCd = (a._grimwolfSummonCd or 0) + dt
        if (a._grimwolfSummonCd >= interval) and not a._grimwolfSummonPending then
          a._grimwolfSummonCd = a._grimwolfSummonCd - interval
          a._grimwolfSummonPending = true
          a._grimwolfSummonFired = false
          a._casting = true
          a._suppressAttack = true
          a._forceAnim = 'attack2'
          a._forceAnimT = 0.6
          if a.anim then
            a.anim.name = 'attack2'
            a.anim.frame = 1
            a.anim.t = 0
          end
        end
      end
    end

    -- Update summon lifetimes
    for i = #self.allies, 1, -1 do
      local a = self.allies[i]
      if a.isSummon and a.alive and not a.dying then
        a.life = (a.life or 0) - dt
        if a.life <= 0 then
          beginDeath(a)
        end
      end
    end

    self.enemies = compact(self.enemies)
    -- After enemy movement, refresh colliders so projectile tests use up-to-date AABBs
    for _, e in ipairs(self.enemies) do if e.alive and not e.dying then updateCollider(e, enemySize, true) end end
    -- Update Meteors (Delayed Area Damage)
    do
      local pending = {}
      for _, met in ipairs(self.meteors or {}) do
        local metIsTimeless = met.source and isTimeless(met.source)
        local curDt = (timeStopActive and not metIsTimeless) and 0 or dt
        met.t = (met.t or 0) + curDt
        if met.t >= (met.fallDur or 1.3) then
          -- IMPACT: Area Damage (Radius-based collision with sprite bounds equivalent)
          local radius = 75 -- Covers most of the 192x192 sprite area
          local r2 = radius * radius
          local targets = (met.side == 'ally') and (self.enemies or {}) or (self.allies or {})
          for _, e in ipairs(targets) do
            if e.alive and not e.dying then
              local dx = e.x - met.x
              local dy = e.y - met.y
              if dx * dx + dy * dy <= r2 then
                if (self.timeStopT or 0) > 0 then
                  e._storedDamage = (e._storedDamage or 0) + (met.dmg or 0)
                  e.hpbarShowT = 2.0
                  e.hitFlash = { t = 0, dur = 0.16 }
                else
                  e.hp = (e.hp or 0) - (met.dmg or 0)
                  if e.hp <= 0 then beginDeath(e) end
                end
                e.hitShake = { t = 0, dur = 0.4, amp = 7 }
              end
            end
          end
        else
          table.insert(pending, met)
        end
      end
      self.meteors = pending
    end

    -- Update projectiles: movement, hit detection against enemies, cull
    do
      local projs = {}
      for _, p in ipairs(self.projectiles) do
        if p.alive then
          local pOwner = p.owner
          local pIsTimeless = pOwner and isTimeless(pOwner)
          local canAct = (not timeStopActive) or pIsTimeless
          local curDt = canAct and dt or 0
          p.life = (p.life or 0) - curDt
          p.x = p.x + (p.vx or 0) * curDt
          p.y = p.y + (p.vy or 0) * curDt
          if p.maxTravel and p.startX and p.startY then
            local traveledX = (p.x or 0) - p.startX
            local traveledY = (p.y or 0) - p.startY
            local traveled = math.sqrt(traveledX * traveledX + traveledY * traveledY)
            if traveled >= p.maxTravel then
              p.alive = false
            end
          end
          -- Determine projectile asset per projectile for anim/collider
          local projAssets = self.assets and self.assets.projectiles
          local arr = (projAssets and ((p.asset and projAssets[p.asset]) or projAssets.HumanArrow)) or nil
          -- Animate using projectile's own speed/frames
          do
            local animSpeed = (arr and arr.speed) or 0.10
            local totalFrames = (p.animFrames) or (arr and arr.frames) or 1
            local prevFrame = p.frame or 1
            if p.asset ~= 'ArcaneCore' then
              p.animT = (p.animT or 0) + curDt
              if p.animT >= animSpeed and canAct then
                p.animT = p.animT - animSpeed
                p.frame = (p.frame or 1) + 1
                if p.frame > totalFrames then p.frame = 1 end
              end
            end

            -- Shadow Sorcerer Attack Logic (Shared for both variants)


            if p.asset == 'ArcaneOrb' then
              if p.state == 'dying' then
                -- do nothing but let die cleanup
              else
                if (p.frame or 1) > 5 then p.frame = 3 end -- Loop flight frames 3 to 5
              end
            end

            if p.asset == 'ShadowSorcererAttack' or p.asset == 'ShadowSorcererAttack2' then
              if p.state == 'dying' then
                -- If frame wrapped to 1 (finished 5), die.
                if p.frame == 1 then
                  p.alive = false
                elseif p.frame < 4 then
                  p.frame = 4
                end
              else
                -- Loop frames 1, 2, 3 (Row 1)
                if (p.frame or 1) > 3 then p.frame = 1 end
              end
            end

            -- StormBlade: hold frame 1 while traveling; play all 4 frames once on hit then die
            if p.asset == 'StormBlade' then
              if p.state == 'dying' then
                if (p.frame or 1) > 1 then
                  p._dyingLooped = true
                end
                if p._dyingLooped and (p.frame or 1) == 1 then
                  p.alive = false
                end
              else
                -- Freeze on frame 1 while in flight
                p.frame = 1
                p.animT = 0
              end
            end

            -- BladeWave / BladeWaveFrankenstein: hold frame 1 while traveling; play all 4 frames once on hit then die
            if p.asset == 'BladeWave' or p.asset == 'BladeWaveFrankenstein' then
              if p.state == 'dying' then
                -- Override animT with a slower impact speed (0.14s per frame)
                local impactSpeed = 0.14
                p.animT = (p.animT or 0) -- already being advanced above; we just recheck
                -- Mark that we've left frame 1 at least once
                if (p.frame or 1) > 1 then
                  p._dyingLooped = true
                end
                -- Kill only after completing the full loop back to frame 1
                if p._dyingLooped and (p.frame or 1) == 1 then
                  p.alive = false
                end
              else
                -- Freeze on frame 1 while in flight
                p.frame = 1
                p.animT = 0
              end
            end

            -- PiercingThrustProjectile: freeze on frame 1 while traveling (frame 1 = collision sprite);
            -- play frames 2-4 once on hit then die
            if p.asset == 'PiercingThrustProjectile' then
              if p.state == 'dying' then
                if (p.frame or 1) > 1 then p._ptDyingStarted = true end
                -- After playing frames 2-4, wrap back → die
                if p._ptDyingStarted and (p.frame or 1) == 1 then
                  p.alive = false
                end
              else
                -- Freeze on frame 1 while traveling
                p.frame = 1
                p.animT = 0
              end
            end

            -- DarklordSpell: traveling projectile; damage only allowed via collision on frame 2 (handled later)

            -- HealerProjectile: frame 1 -> 2 transition, then hold frame 2 while flying; frames 3-5 on hit then die
            if p.asset == 'HealerProjectile' then
              if p.state == 'dying' then
                -- Frames play 3->4->5 once; the general anim code wraps frame back to 1 after 5.
                -- When frame drops below 3 (wrap occurred), the cycle is complete — die.
                if (p.frame or 1) < 3 then
                  p.alive = false
                end
              else
                -- After the initial frame 1, lock on frame 2 while traveling
                if (p.frame or 1) >= 2 then
                  p.frame = 2
                  p.animT = 0
                end
              end
            end

            -- Special behavior for AbyssArrow2 (Black Rain)
            if p.asset == 'AbyssArrow2' then
              p.rot = 0
              p.phase = p.phase or 'hover'
              if p.phase == 'hover' then
                -- First two frames: hover in air, no movement
                if (p.frame or 1) <= 2 then
                  p.vx, p.vy = 0, 0
                end
                if (p.frame or 1) >= 3 then
                  -- Begin falling on frame 3
                  p.phase = 'fall'
                  p.frame = 3
                  p.vx = 0
                  local dy = math.max(0, (p.groundY or p.y) - (p.y or 0))
                  local fallTime = 0.25
                  local vy = (fallTime > 0) and (dy / fallTime) or 260
                  p.vy = math.max(120, vy)
                end
              elseif p.phase == 'fall' then
                -- Move straight down until ground
                if (p.y or 0) >= (p.groundY or 0) then
                  p.y = p.groundY or p.y
                  p.phase = 'impact'
                  p.vx, p.vy = 0, 0
                  p.frame = 4
                  p.animT = 0
                  p._impactT = 0 -- track how long we show frames 4..6
                  if not p.didDamage then
                    -- Apply damage once to up to 3 enemies around impact point (AoE). If no one nearby, no damage.
                    local applied = 0
                    local maxHits = 3
                    local r = 28 -- AoE radius in px
                    local r2 = r * r
                    -- Build list sorted by distance to impact
                    local list = {}
                    for _, e in ipairs(self.enemies) do
                      if isNumericallyAlive(e, p.owner, self) then
                        local ex, ey
                        if e.colX and e.colY and e.colW and e.colH then
                          ex = e.colX + e.colW * 0.5
                          ey = e.colY + e.colH
                        else
                          ex = e.x
                          ey = e.y + enemyHalf
                        end
                        local dx, dy = (ex - (p.x or 0)), (ey - (p.y or 0))
                        local d2 = dx * dx + dy * dy
                        table.insert(list, { ent = e, d2 = d2 })
                      end
                    end
                    table.sort(list, function(a, b) return a.d2 < b.d2 end)
                    for _, it in ipairs(list) do
                      if it.d2 <= r2 then
                        if p.overdriveChop and self.vfx and it.ent then
                          local txc, tyc
                          if it.ent.colX and it.ent.colY and it.ent.colW and it.ent.colH then
                            txc = it.ent.colX + (it.ent.colW or 0) * 0.5
                            tyc = it.ent.colY + (it.ent.colH or 0) * 0.5
                          else
                            txc, tyc = it.ent.x, it.ent.y
                          end
                          -- Stronger squash for Overdrive impact feel
                          it.ent.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                          if txc and tyc then
                            local ang = -math.pi * 0.25
                            local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                            local w = 3
                            local col = { 1.00, 0.90, 0.60 }
                            table.insert(self.vfx,
                              {
                                kind = 'riposte_chop',
                                t = 0,
                                dur = 0.20,
                                x = txc,
                                y = tyc,
                                ang = ang,
                                len = len,
                                w = w,
                                col =
                                    col
                              })
                          end
                          p.overdriveChop = false
                        end
                        damageEnemy(it.ent, p.dmg or 5, p.owner)
                        applied = applied + 1
                        if applied >= maxHits then break end
                      else
                        break
                      end
                    end
                    p.didDamage = true
                  end
                else
                  -- Keep the falling frame locked visually
                  p.frame = 3
                end
              elseif p.phase == 'impact' then
                -- Clamp frames to 4..6 and show exactly once
                if (p.frame or 1) < 4 then p.frame = 4 end
                -- Accumulate impact time and despawn after showing 3 frames worth of time
                p._impactT = (p._impactT or 0) + dt
                local spd = (arr and arr.speed) or 0.08
                if (p._impactT or 0) >= (spd * 3) then
                  p.alive = false
                else
                  -- Prevent looping to frame 1 visually during impact
                  if (p.frame or 1) > 6 then p.frame = 6 end
                end
              end
            end
          end
          -- Compute projectile collider using tight per-frame bounds
          if arr then
            local b = arr.bounds and arr.bounds[p.frame or 1]
            local scale = p.scale or arrowScale
            local cw = (b and b.w or arr.frameW or 16) * scale
            local ch = (b and b.h or arr.frameH or 16) * scale
            if p.asset == 'ElfKnightSword' then
              local rot = p.rot or 0
              local cosR = math.abs(math.cos(rot))
              local sinR = math.abs(math.sin(rot))
              local rw = cw * cosR + ch * sinR
              local rh = cw * sinR + ch * cosR
              cw, ch = rw, rh
            end
            p.colW = cw; p.colH = ch
            p.colX = (p.x or 0) - cw / 2
            p.colY = (p.y or 0) - ch / 2
          else
            p.colW = 8; p.colH = 8
            p.colX = (p.x or 0) - 4
            p.colY = (p.y or 0) - 4
          end
          -- Bounds check (outside battlefield area)
          local ar = self.area
          if not ar or p.life <= 0 or p.x < ar.x or p.x > (ar.x + ar.w) or p.y < ar.y or p.y > (ar.y + ar.h) then
            if p.asset == 'PiercingThrustProjectile' and p.state ~= 'dying' then
              -- Enter dying animation instead of instant removal when life expires
              p.state = 'dying'; p.frame = 2; p.animT = 0
              p._ptDyingStarted = false; p.vx = 0; p.vy = 0
              p.life = 1.0 -- give the anim time to complete
            elseif (p.asset == 'BladeWave' or p.asset == 'BladeWaveFrankenstein') and p.state == 'dying' then
              if (p.life or 0) <= 0 then p.life = 0.6 end
            else
              p.alive = false
            end
          elseif canAct then
            -- Collision vs enemies: skip for AbyssArrow2 (damage applies on ground impact only)
            if p.asset == 'AbyssArrow2' then
              -- During fall (frame 3), deal damage on contact with enemies (up to 3), not on landing
              if p.phase == 'fall' and not p.didDamage then
                local hits = {}
                for _, e in ipairs(self.enemies) do
                  if isNumericallyAlive(e, p.owner, self) then
                    if e.colX and e.colY and e.colW and e.colH and p.colX and p.colY and p.colW and p.colH then
                      local ax1, ay1 = p.colX, p.colY
                      local ax2, ay2 = ax1 + p.colW, ay1 + p.colH
                      local bx1, by1 = e.colX, e.colY
                      local bx2, by2 = bx1 + e.colW, by1 + e.colH
                      if not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1) then
                        table.insert(hits, e)
                      end
                    end
                  end
                end
                if #hits > 0 then
                  local applied = 0
                  for i = 1, math.min(3, #hits) do
                    if p.overdriveChop and self.vfx and hits[i] then
                      local txc, tyc
                      if hits[i].colX and hits[i].colY and hits[i].colW and hits[i].colH then
                        txc = hits[i].colX + (hits[i].colW or 0) * 0.5
                        tyc = hits[i].colY + (hits[i].colH or 0) * 0.5
                      else
                        txc, tyc = hits[i].x, hits[i].y
                      end
                      -- Stronger squash for Overdrive impact feel
                      hits[i].braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                      if txc and tyc then
                        local ang = -math.pi * 0.25
                        local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                        local w = 3
                        local col = { 1.00, 0.90, 0.60 }
                        table.insert(self.vfx,
                          {
                            kind = 'riposte_chop',
                            t = 0,
                            dur = 0.20,
                            x = txc,
                            y = tyc,
                            ang = ang,
                            len = len,
                            w = w,
                            col =
                                col
                          })
                      end
                      p.overdriveChop = false
                    end
                    damageEnemy(hits[i], p.dmg or 5, p.owner)
                    applied = applied + 1
                  end
                  p.didDamage = true
                end
              end
            elseif p.visualOnly then
              -- Skip collision entirely for visual-only projectiles
            else
              if p.state ~= 'dying' then
                local hit
                local candidates = (p.side == 'enemy') and self.allies or self.enemies
                for _, e in ipairs(candidates) do
                  if isNumericallyAlive(e, p.owner, self) then
                    if not (p.hitTargets and p.hitTargets[e]) then
                      if e.colX and e.colY and e.colW and e.colH and p.colX and p.colY and p.colW and p.colH then
                        local ax1, ay1 = p.colX, p.colY
                        local ax2, ay2 = ax1 + p.colW, ay1 + p.colH
                        local bx1, by1 = e.colX, e.colY
                        local bx2, by2 = bx1 + e.colW, by1 + e.colH
                        if not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1) then
                          -- Tight AABB overlap detected; require opaque projectile pixels to overlap opaque unit pixels.
                          local okPixel = doesProjectileHitOpaqueUnitPixel(p, arr, e)
                          if okPixel then
                            hit = e
                            break
                          end
                        end
                      end
                    end
                  end
                end
                if hit then
                  -- Special gating for DarklordSpell: damage only if frame == 2
                  if p.asset == 'DarklordSpell' and (p.frame or 1) ~= 2 then
                    hit = nil -- skip this collision until damage frame
                  end
                  -- HealerProjectile: damage only on frame 2 (flight frame)
                  if p.asset == 'HealerProjectile' and (p.frame or 1) ~= 2 then
                    hit = nil -- skip collision when not in flight frame
                  end
                  if hit then
                    local projectilePierce = false
                    if p.side == 'enemy' then
                      damageAlly(hit, p.dmg or 5, p.owner)
                    else
                      projectilePierce = p.pierce and ((tonumber(p.pierce.additionalHits) or 0) > 0)
                      if p.overdriveChop and self.vfx and hit then
                        local txc, tyc
                        if hit.colX and hit.colY and hit.colW and hit.colH then
                          txc = hit.colX + (hit.colW or 0) * 0.5
                          tyc = hit.colY + (hit.colH or 0) * 0.5
                        else
                          txc, tyc = hit.x, hit.y
                        end
                        -- Stronger squash for Overdrive impact feel
                        hit.braceSquash = { t = 0, dur = 0.22, amt = 0.32 }
                        if txc and tyc then
                          local ang = -math.pi * 0.25
                          local len = math.max(8, math.floor((enemySize or 32) * 0.55 + 0.5))
                          local w = 3
                          local col = { 1.00, 0.90, 0.60 }
                          table.insert(self.vfx,
                            {
                              kind = 'riposte_chop',
                              t = 0,
                              dur = 0.20,
                              x = txc,
                              y = tyc,
                              ang = ang,
                              len = len,
                              w = w,
                              col =
                                  col
                            })
                        end
                        p.overdriveChop = false
                      end
                      if not p.cosmeticBladeWave then
                        if projectilePierce then
                          damageEnemy(hit, p.dmg or 5, p.owner, p.knockback)
                        else
                          damageEnemy(hit, p.dmg or 5, p.owner, p.knockback)
                        end
                      end
                      if p.hitTargets then p.hitTargets[hit] = true end
                      -- Brace impact VFX for ranged
                      if p.isBrace and self.vfxList then
                        table.insert(self.vfxList, {
                          kind = 'brace_impact',
                          x = hit.x,
                          y = hit.y,
                          t = 0,
                          dur = 0.4,
                          target = hit
                        })
                        -- Enhanced squash for Brace hit impact feel
                        hit.braceSquash = { t = 0, dur = 0.18 }
                      end
                      p.isBrace = false
                    end
                    if projectilePierce then
                      if p.pierce._primaryHitDone then
                        p.pierce.additionalHits = math.max(0, (tonumber(p.pierce.additionalHits) or 0) - 1)
                      else
                        p.pierce._primaryHitDone = true
                      end

                      if (tonumber(p.pierce.additionalHits) or 0) > 0 then
                        local speed = math.sqrt(((p.vx or 0) * (p.vx or 0)) + ((p.vy or 0) * (p.vy or 0)))
                        if speed > 1e-5 then
                          local nx = (p.vx or 0) / speed
                          local ny = (p.vy or 0) / speed
                          local push = math.max(8, math.floor(((hit.colW or enemySize or 32) * 0.7) + 0.5))
                          p.x = (p.x or 0) + nx * push
                          p.y = (p.y or 0) + ny * push
                        end
                      else
                        if p.asset == 'BladeWaveFrankenstein' then
                          p.pierce = nil
                          p._frankPierceVisualOnlyDying = true
                          p.state = 'dying'
                          p.frame = 2
                          p.animT = 0
                          p._dyingLooped = false
                          p.life = math.max(p.life or 0, 0.85)
                        else
                          p.alive = false
                        end
                      end
                    elseif p.asset == 'ArcaneOrb' then
                      local mH = p.maxTargets or 3
                      local list = (p.side == 'enemy') and self.allies or self.enemies
                      local cnt = 1 -- 'hit' is already damaged above
                      local r = 20

                      for _, c in ipairs(list) do
                        if c ~= hit and isNumericallyAlive(c, p.owner, self) then
                          local dx = (c.x or 0) - (hit and hit.x or p.x)
                          local dy = (c.y or 0) - (hit and hit.y or p.y)
                          if (dx * dx + dy * dy) <= (r * r) then
                            if p.side == 'enemy' then
                              damageAlly(c, p.dmg or 5, p.owner)
                            else
                              damageEnemy(c, p.dmg or 5,
                                p.owner)
                            end
                            cnt = cnt + 1
                            if cnt >= mH then break end
                          end
                        end
                      end

                      if _G.Render2 and _G.Render2.addArcaneExplodeEffect then
                        _G.Render2.addArcaneExplodeEffect(math.floor(p.x), math.floor(p.y))
                      end
                      p.alive = false
                    elseif p.asset == 'ShadowSorcererAttack' or p.asset == 'ShadowSorcererAttack2' then
                      p.state = 'dying'
                      p.frame = 4 -- Start of Row 2 (frames 4, 5)
                      p.animT = 0
                      p.vx, p.vy = 0, 0
                    elseif p.asset == 'HealerProjectile' then
                      -- Stop movement and play impact frames 3-5 once, then die
                      p.state = 'dying'
                      p.frame = 3
                      p.animT = 0
                      p.vx, p.vy = 0, 0
                    elseif p.asset == 'DarklordSpell' then
                      -- Keep showing remaining frames; stop movement
                      p.vx, p.vy = 0, 0
                      p.didDamage = true
                      -- Let life timeout handle despawn
                    elseif p.asset == 'DarkOrbCrash' then
                      -- Apply stun to primary target
                      hit.stunT = (hit.stunT or 0) + (p.stunDur or 1.0)

                      -- Find up to 2 more targets
                      local candidates = (p.side == 'enemy') and self.allies or self.enemies
                      local count = 1
                      local range = 20 -- Reduced splash range (was 100) to require closer hit
                      for _, c in ipairs(candidates) do
                        if c ~= hit and c.alive and not c.dying then
                          local dx = c.x - hit.x
                          local dy = c.y - hit.y
                          if dx * dx + dy * dy <= range * range then
                            if p.side == 'enemy' then
                              damageAlly(c, p.dmg or 5, p.owner)
                            else
                              damageEnemy(c, p.dmg or 5, p.owner, p.knockback)
                            end
                            c.stunT = (c.stunT or 0) + (p.stunDur or 1.0)
                            count = count + 1
                            if count >= (p.maxTargets or 3) then break end
                          end
                        end
                      end
                      p.alive = false
                    elseif p.asset == 'StormBlade' then
                      -- Hit first enemy; switch to dying state (plays 4-frame impact anim)
                      damageEnemy(hit, p.dmg or 5, p.owner)
                      if p.hitTargets then p.hitTargets[hit] = true end
                      p.state = 'dying'
                      p.frame = 2
                      p.animT = 0
                      p._dyingLooped = false
                      -- keep moving so it can hit up to maxTargets while dying
                    elseif p.asset == 'BladeWave' or p.asset == 'BladeWaveFrankenstein' then
                      -- Hit first enemy; switch to dying state (plays 4-frame impact anim)
                      -- BladeWaveFrankenstein: damage already applied in generic collision above (픽셀 판정)
                      if not p.cosmeticBladeWave and p.asset == 'BladeWave' then
                        damageEnemy(hit, p.dmg or 5, p.owner)
                      end
                      if p.hitTargets then p.hitTargets[hit] = true end
                      -- Stop movement and start impact animation (slow, one-shot)
                      -- Further hits during dying state are handled by the dying-state block below
                      p.state = 'dying'
                      p.frame = 2 -- jump straight to frame 2 so _dyingLooped logic starts correctly
                      p.animT = 0
                      p._dyingLooped = false
                      -- keep p.vx / p.vy unchanged so projectile continues moving
                    elseif p.asset == 'PiercingThrustProjectile' then
                      -- Frame 1 collision: deal 120% ATK to this enemy, play death frames 2-4, stop
                      damageEnemy(hit, p.dmg or 5, p.owner)
                      if p.hitTargets then p.hitTargets[hit] = true end
                      p.state = 'dying'
                      p.frame = 2
                      p.animT = 0
                      p._ptDyingStarted = false
                      p.vx, p.vy = 0, 0
                    else
                      p.alive = false
                    end
                  end
                end
              end
            end
            -- BladeWave dying-state: continue hitting new enemies up to maxTargets
            if (p.asset == 'BladeWave' or p.asset == 'BladeWaveFrankenstein') and p.state == 'dying' and not p._frankPierceVisualOnlyDying then
              local maxT = p.maxTargets or 2
              local hitCount = 0
              for _ in pairs(p.hitTargets or {}) do hitCount = hitCount + 1 end
              if hitCount < maxT then
                for _, e in ipairs(self.enemies) do
                  if hitCount >= maxT then break end
                  if isNumericallyAlive(e, p.owner, self) and not (p.hitTargets and p.hitTargets[e]) then
                    if e.colX and e.colY and e.colW and e.colH and p.colX and p.colY and p.colW and p.colH then
                      local ax1, ay1 = p.colX, p.colY
                      local ax2, ay2 = ax1 + p.colW, ay1 + p.colH
                      local bx1, by1 = e.colX, e.colY
                      local bx2, by2 = bx1 + e.colW, by1 + e.colH
                      if not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1) then
                        local okExtra = true
                        if p.asset == 'BladeWaveFrankenstein' then
                          okExtra = doesProjectileHitOpaqueUnitPixel(p, arr, e)
                        end
                        if okExtra then
                          if not p.cosmeticBladeWave then
                            damageEnemy(e, p.dmg or 5, p.owner)
                          end
                          p.hitTargets[e] = true
                          hitCount = hitCount + 1
                        end
                      end
                    end
                  end
                end
              end
            end
            -- StormBlade dying-state: continue hitting new enemies up to maxTargets
            if p.asset == 'StormBlade' and p.state == 'dying' then
              local maxT = p.maxTargets or 3
              local hitCount = 0
              for _ in pairs(p.hitTargets or {}) do hitCount = hitCount + 1 end
              if hitCount < maxT then
                for _, e in ipairs(self.enemies) do
                  if hitCount >= maxT then break end
                  if isNumericallyAlive(e, p.owner, self) and not (p.hitTargets and p.hitTargets[e]) then
                    if e.colX and e.colY and e.colW and e.colH and p.colX and p.colY and p.colW and p.colH then
                      local ax1, ay1 = p.colX, p.colY
                      local ax2, ay2 = ax1 + p.colW, ay1 + p.colH
                      local bx1, by1 = e.colX, e.colY
                      local bx2, by2 = bx1 + e.colW, by1 + e.colH
                      if not (ax2 < bx1 or bx2 < ax1 or ay2 < by1 or by2 < ay1) then
                        damageEnemy(e, p.dmg or 5, p.owner)
                        p.hitTargets[e] = true
                        hitCount = hitCount + 1
                      end
                    end
                  end
                end
              end
            end
          end
        end
        if p.alive then table.insert(projs, p) end
      end
      self.projectiles = projs
    end

    -- Update VFX in battle/spin: particles and timers (battle branch)
    do
      local keep = {}
      -- Merge vfxList into vfx for processing if separate
      if self.vfxList then
        for _, v in ipairs(self.vfxList) do table.insert(self.vfx, v) end
        self.vfxList = {}
      end

      for _, eff in ipairs(self.vfx or {}) do
        eff.t = (eff.t or 0) + dt
        if eff.sprite == 'ArcaneCore' and eff.mc then
          local mc = eff.mc
          mc.t = (mc.t or 0) + dt
          if mc.state == 'spawn' then
            mc.frame = 1 + math.floor(mc.t / 0.12)
            if mc.frame > 5 then
              mc.state = 'idle'; mc.t = 0; mc.frame = 11; eff._tickT = 0.38
            end
          elseif mc.state == 'idle' then
            mc.frame = 11 + (math.floor(mc.t / 0.12) % 3)
            eff._tickT = (eff._tickT or 0) + dt
            if eff._tickT >= 0.4 then
              eff._tickT = eff._tickT - 0.4
              local r = 35
              local list = (eff.side == 'enemy') and self.allies or self.enemies
              local cnt = 0
              local hitThisTick = {}
              if eff._targets then
                for _, target in ipairs(eff._targets) do
                  if cnt >= (eff.maxTargets or 3) then break end
                  if isNumericallyAlive(target, eff.owner, self) then
                    if eff.side == 'enemy' then damageAlly(target, eff.dmg, eff.owner) else damageEnemy(target, eff.dmg, eff.owner) end
                    hitThisTick[target] = true
                    cnt = cnt + 1
                  end
                end
              end
              for _, c in ipairs(list) do
                if (not hitThisTick[c]) and isNumericallyAlive(c, eff.owner, self) then
                  local dx = c.x - (eff.x + 16)
                  local dy = c.y - (eff.y + 6)
                  if (dx * dx + dy * dy) <= (r * r) then
                    if eff.side == 'enemy' then damageAlly(c, eff.dmg, eff.owner) else damageEnemy(c, eff.dmg, eff.owner) end
                    cnt = cnt + 1
                    if cnt >= (eff.maxTargets or 3) then break end
                  end
                end
              end
            end
            if (mc.t or 0) >= 2.0 then
              mc.state = 'explode'; mc.t = 0; mc.frame = 6
            end
          elseif mc.state == 'explode' then
            mc.frame = 6 + math.floor(mc.t / 0.08)
            if mc.frame > 7 then
              eff.alive = false
              eff.finished = true
            end
          end
        end

        -- Sprite animation handling for VFX
        if eff.anim then
          eff.anim.t = (eff.anim.t or 0) + dt
          if eff.anim.t >= (eff.anim.speed or 0.1) then
            eff.anim.t = eff.anim.t - (eff.anim.speed or 0.1)
            if eff._pingpong then
              -- Ping-pong: play forward then reverse (appear then disappear)
              local dir = eff._pingpongDir or 1
              eff.anim.frame = (eff.anim.frame or 1) + dir
              if eff.anim.frame > (eff.anim.frames or 1) then
                eff.anim.frame = eff.anim.frames or 1
                eff._pingpongDir = -1
              elseif eff.anim.frame < 1 then
                eff.finished = true
              end
            else
              eff.anim.frame = (eff.anim.frame or 1) + 1
              if eff.anim.frame > (eff.anim.frames or 1) then
                if eff.anim.loop then
                  eff.anim.frame = 1
                else
                  eff.anim.frame = eff.anim.frames
                  eff.finished = true
                end
              end
            end
          end
        end

        -- General EarthCrush ground VFX: deal damage at animation frame 2 using per-frame tight alpha bounds
        if eff.sprite == 'EarthCrushProjectile' and eff._damagePending and eff.anim then
          if eff.anim.frame >= (eff._damageFrame or 2) and not eff._damageDealt then
            eff._damageDealt = true
            local src = eff._damageSource
            local dmg = eff._hitDmg or math.max(0, math.floor(((src and src.dmg) or 5) * (eff._damageMul or 1.60) + 0.5))
            local scale = eff.scale or 2
            -- Use per-frame tight bounds (alpha-aware) if available, else fall back to full frame
            local projAsset = self.assets and self.assets.projectiles and self.assets.projectiles
                ['EarthCrushProjectile']
            local frameIdx = eff.anim.frame or 2
            local b = projAsset and projAsset.bounds and projAsset.bounds[frameIdx]
            local frameW = (projAsset and projAsset.frameW) or 48
            local frameH = (projAsset and projAsset.frameH) or 32
            -- pivot is center of frame (ox = frameW/2, oy = frameH/2)
            -- tight bound world rect: eff.x - frameW/2*scale + b.x*scale, etc.
            local pivotX = (frameW / 2) * scale
            local pivotY = (frameH / 2) * scale
            local rx1, rx2, ry1, ry2
            if b then
              rx1 = (eff.x or 0) - pivotX + b.x * scale
              ry1 = (eff.y or 0) - pivotY + b.y * scale
              rx2 = rx1 + b.w * scale
              ry2 = ry1 + b.h * scale
            else
              rx1 = (eff.x or 0) - pivotX
              ry1 = (eff.y or 0) - pivotY
              rx2 = (eff.x or 0) + pivotX
              ry2 = (eff.y or 0) + pivotY
            end
            local hitCount = 0
            local maxT = eff._maxTargets or 2
            for _, t in ipairs(self.enemies) do
              if hitCount >= maxT then break end
              if isNumericallyAlive(t, src, self) then
                -- Enemy body AABB: wider to better match visual hit feel
                local tx1, tx2 = (t.x or 0) - 16, (t.x or 0) + 16
                local ty1, ty2 = (t.y or 0) - 24, (t.y or 0) + 24
                if (rx1 < tx2) and (rx2 > tx1) and (ry1 < ty2) and (ry2 > ty1) then
                  if dmg > 0 then damageEnemy(t, dmg, src) end
                  hitCount = hitCount + 1
                end
              end
            end
          end
        end

        -- Wood Warden Root Strike delayed damage
        if eff.sprite == 'WoodWardenAttack' and eff._damagePending and eff.anim then
          if eff.anim.frame == triggerFrame and not eff._damageDealt then
            eff._damageDealt = true
            local t = eff._damageTarget
            local src = eff._damageSource
            if t and t.alive and not t.dying then
              -- Collision check: Root (Bottom-Center) vs Target (Center)
              -- Root Hitbox (Frame 4): Approx 14px width, 40px height (relative to scale)
              local scale = eff.scale or 1
              local hitW = 14 * scale
              local hitH = 40 * scale

              -- Root Box: [x - w/2, x + w/2] x [y - h, y]
              local rx1 = eff.x - hitW / 2
              local rx2 = eff.x + hitW / 2
              local ry1 = eff.y - hitH
              local ry2 = eff.y

              -- Target Box: [x - 10, x + 10] x [y - 16, y + 16] (Approx 20x32 body)
              local tx1 = t.x - 10
              local tx2 = t.x + 10
              local ty1 = t.y - 16
              local ty2 = t.y + 16

              -- AABB Overlap
              local overlapX = (rx1 < tx2) and (rx2 > tx1)
              local overlapY = (ry1 < ty2) and (ry2 > ty1)

              if overlapX and overlapY then
                local dmg = math.floor((src.dmg or 10) * (eff._damageMul or 1.4))
                damageEnemy(t, dmg)
              end
            end
          end
        end

        -- Precise Mark travel: when finishes, apply mark and let UI overlay handle drawing
        if eff.kind == 'precisemark_travel' then
          if eff.target and eff.target.alive and not eff.target.dying then
            if eff.offsetX and eff.offsetY then
              eff.tx = (eff.target.x or 0) + eff.offsetX
              eff.ty = (eff.target.y or 0) + eff.offsetY
            end
          end
          local u = math.max(0, math.min(1, (eff.t or 0) / (eff.dur or 0.22)))
          if u >= 1.0 then
            local tgt = eff.target
            if tgt and tgt.alive and not tgt.dying then
              local cx, cy, fixedS, offsetX, offsetY = computePreciseMarkAnchor(tgt)
              -- Update cached target center to avoid teleport when mark spawns
              eff.tx, eff.ty = cx, cy
              tgt.preciseMark = {
                t = 0.0,
                dur = eff.markDur or 2.0,
                by = eff.by,
                active = true,
                fixedSize = fixedS,
                offsetX = offsetX,
                offsetY = offsetY,
              }
            end
          end
        end
        if eff.particles then
          local hasTarget = (eff.ax and eff.ay)
          local aStrength = 80
          for _, p in ipairs(eff.particles) do
            if p.age < (p.life or 0.6) then
              p.age = p.age + dt
              if hasTarget then
                local dx, dy = (eff.ax - p.x), (eff.ay - p.y)
                local d = math.sqrt(dx * dx + dy * dy)
                local nx, ny = 0, 0
                if d > 1e-3 then nx, ny = dx / d, dy / d end
                local accel = aStrength * (0.5 + math.min(1, (eff.t or 0) / (eff.dur or 0.75)))
                p.vx = (p.vx or 0) + nx * accel * dt
                p.vy = (p.vy or 0) + ny * accel * dt
              end
              p.x = p.x + (p.vx or 0) * dt
              p.y = p.y + (p.vy or 0) * dt
            end
          end
        end
        local dur = eff.dur or 0.75
        -- Keep if not finished (for anims) or time not up (for particles/timers)
        local keepIt = true
        if eff.finished then keepIt = false end
        if not eff.anim and (eff.t or 0) >= dur + 0.25 then keepIt = false end

        if keepIt then table.insert(keep, eff) end
      end
      self.vfx = keep
    end

    -- Victory / Defeat detection only after the wave is completely finished
    local stillWorking = false
    for _, e in ipairs(self.enemies) do
      if e.alive or e._shadowConsumed or e._shadowConsumedPending then
        stillWorking = true; break
      end
    end
    -- Also check if any relevant VFX are still playing (Dark Harvest souls)
    if not stillWorking and self.vfx then
      for _, v in ipairs(self.vfx) do
        if (v.kind == 'darkharvest') and (v.t or 0) < (v.dur or 0.75) then
          stillWorking = true; break
        end
      end
    end

    local waveFinished = false
    if not stillWorking and (self._enemySpawned or not self._enemySpawnQueue) then
      waveFinished = true
    end

    if waveFinished then
      self.victoryPending = self.victoryPending or { active = false, t = 0, delay = 1.0 }
      if not self.victoryPending.active then
        self.victoryPending.active = true
        self.victoryPending.t = 0
        self.victoryPending.delay = 0.2 -- Tightened: end quickly after the last effect finishes

        -- Evaluate victory or defeat at wave end
        local anyAllyAlive = false
        if self.allies then
          for _, ally in ipairs(self.allies) do
            if ally and ally.alive and not ally.dying then
              anyAllyAlive = true
              break
            end
          end
        end

        local isVictory = false
        if (self.baseHP or 0) > 0 and anyAllyAlive and not self._waveEnemyBreached then
          isVictory = true
        end

        if isVictory then
          if self.ui then
            local dur = (self.ui.victorySprite and self.ui.victorySprite.dur) or 2.0
            self.ui._victorySprite = { active = true, t = 0, dur = dur }
            if self.assets and self.assets.audio and self.assets.audio.battleVictory then
              self.assets.audio.battleVictory:stop()
              self.assets.audio.battleVictory:play()
            end
          end
        else
          if self.ui then
            local dur = (self.ui.defeatSprite and self.ui.defeatSprite.dur) or 2.0
            self.ui._defeatSprite = { active = true, t = 0, dur = dur }
            if self.assets and self.assets.audio and self.assets.audio.battleDefeat then
              self.assets.audio.battleDefeat:stop()
              self.assets.audio.battleDefeat:play()
            end
          end
        end
      end
    else
      -- If enemies appear or are still being processed, ensure victory is not pending
      if self.victoryPending and self.victoryPending.active then
        self.victoryPending.active = false
        self.victoryPending.t = 0
      end
    end

    if self.victoryPending and self.victoryPending.active then
      self.victoryPending.t = (self.victoryPending.t or 0) + dt
      if self.victoryPending.t >= (self.victoryPending.delay or 1.0) then
        self.victoryPending.active = false
        self:endBattle()
      end
    end
end
