local lang = {}

local function jsonUnicodeToUtf8(hex)
  local cp = tonumber(hex, 16)
  if not cp then return '' end
  if cp < 0x80 then
    return string.char(cp)
  elseif cp < 0x800 then
    return string.char(
      0xC0 + math.floor(cp / 0x40),
      0x80 + (cp % 0x40)
    )
  elseif cp < 0x10000 then
    return string.char(
      0xE0 + math.floor(cp / 0x1000),
      0x80 + (math.floor(cp / 0x40) % 0x40),
      0x80 + (cp % 0x40)
    )
  end
  return ''
end

local function decodeJsonString(s)
  return (s or ''):gsub('\\(["\\/bfnrt])', {
    ['"'] = '"',
    ['\\'] = '\\',
    ['/'] = '/',
    b = '\b',
    f = '\f',
    n = '\n',
    r = '\r',
    t = '\t',
  }):gsub('\\u(%x%x%x%x)', jsonUnicodeToUtf8)
end

local function decodeFlatJsonObject(text)
  if type(text) ~= 'string' then return nil end
  text = text:gsub('^\239\187\191', '')
  local out = {}
  local i, n = 1, #text

  local function skipWs()
    while i <= n and text:sub(i, i):match('%s') do i = i + 1 end
  end

  local function parseString()
    if text:sub(i, i) ~= '"' then return nil end
    i = i + 1
    local buf = {}
    while i <= n do
      local ch = text:sub(i, i)
      if ch == '"' then
        i = i + 1
        return decodeJsonString(table.concat(buf))
      end
      if ch == '\\' then
        local nextCh = text:sub(i + 1, i + 1)
        if nextCh == 'u' then
          buf[#buf + 1] = text:sub(i, i + 5)
          i = i + 6
        else
          buf[#buf + 1] = text:sub(i, i + 1)
          i = i + 2
        end
      else
        buf[#buf + 1] = ch
        i = i + 1
      end
    end
    return nil
  end

  skipWs()
  if text:sub(i, i) ~= '{' then return nil end
  i = i + 1
  while i <= n do
    skipWs()
    if text:sub(i, i) == '}' then return out end
    local key = parseString()
    if not key then return nil end
    skipWs()
    if text:sub(i, i) ~= ':' then return nil end
    i = i + 1
    skipWs()
    local value = parseString()
    if value == nil then return nil end
    out[key] = value
    skipWs()
    local sep = text:sub(i, i)
    if sep == ',' then
      i = i + 1
    elseif sep == '}' then
      return out
    else
      return nil
    end
  end
  return nil
end

local function readLanguageJson(path)
  local content = nil
  if love and love.filesystem and love.filesystem.read then
    local ok, data = pcall(love.filesystem.read, path)
    if ok then content = data end
  end
  if not content then
    local f = io.open(path, 'rb')
    if f then
      content = f:read('*all')
      f:close()
    end
  end
  return decodeFlatJsonObject(content)
end

local function loadExternalLanguageTables()
  local ko = readLanguageJson('src/language/korean.json')
  local en = readLanguageJson('src/language/english.json')
  local ja = readLanguageJson('src/language/japanese.json')
  local zh = readLanguageJson('src/language/chinese.json')
  if ko then lang.ko = ko end
  if en then lang.en = en end
  if ja then lang.ja = ja end
  if zh then lang.zh = zh end
end

local containsKoreanText

local function getLanguageValue(key, currentLang, fallback)
  currentLang = currentLang or 'ko'
  if key and lang[currentLang] and lang[currentLang][key] then
    return lang[currentLang][key]
  end
  if currentLang ~= 'ko' and currentLang ~= 'en' then
    if key and lang.en and lang.en[key] then
      return lang.en[key]
    end
    if fallback ~= nil and not containsKoreanText(fallback) then
      return fallback
    end
    return key or fallback
  end
  if currentLang == 'en' then
    return fallback
  end
  if key and lang.ko and lang.ko[key] then
    return lang.ko[key]
  end
  return fallback
end

function containsKoreanText(value)
  if type(value) ~= 'string' then return false end
  for i = 1, math.max(0, #value - 2) do
    local b1, b2, b3 = value:byte(i, i + 2)
    if b1 and b2 and b3
        and b1 >= 0xEA and b1 <= 0xED
        and b2 >= 0x80 and b2 <= 0xBF
        and b3 >= 0x80 and b3 <= 0xBF then
      return true
    end
  end
  return false
end

local function englishNameFromParentheses(value)
  if type(value) ~= 'string' then return nil end
  local inner = value:match('%(([^()]*)%)%s*$')
  if not (inner and inner:match('[A-Za-z]')) then return nil end
  inner = inner:gsub('%.png$', '')
  inner = inner:gsub('^%s+', ''):gsub('%s+$', '')
  if inner == '' then return nil end
  return inner
end

local function englishSafeFallback(value, fallback)
  if value ~= nil and not containsKoreanText(value) then return value end
  if fallback ~= nil and not containsKoreanText(fallback) then return fallback end
  return nil
end

lang.ko = {
  -- Main Menu
  menu_start = "게임 시작",
  menu_play = "플레이",
  menu_settings = "설정",
  menu_exit = "종료",
  menu_collection = "도감",
  menu_achievement = "도전과제",
  menu_achievement_locked_hint = "풀 버전에서 이용할 수 있어요",
  menu_collection_locked_hint = "풀 버전에서 이용할 수 있어요",
  menu_full_version_locked_hint = "풀버전에서 이용할 수 있어요",
  menu_difficulty_locked_hint = "이전 난이도를 클리어하면 해금됩니다.",
  menu_pause = "일시정지",
  menu_stage = "스테이지",
  menu_stage_1_title = "열린 숲",
  menu_stage_name_1 = "열린 숲",
  menu_stage_name_2 = "깊은 동굴",
  menu_stage_name_3 = "메마른 황야",
  menu_exit_confirm = "정말 게임을 종료하시겠습니까?",
  menu_yes = "예",
  menu_no = "아니오",

  -- Settings Menu
  settings_title = "설정",
  settings_display_mode = "화면 모드",
  settings_windowed = "창모드",
  settings_borderless = "테두리 없는 창",
  settings_fullscreen = "전체화면",
  settings_master_volume = "마스터 볼륨",
  settings_bgm_volume = "배경음",
  settings_sfx_volume = "효과음",
  settings_language = "언어",
  settings_tutorial = "튜토리얼",
  settings_enabled = "활성화",
  settings_disabled = "비활성화",
  settings_korean = "한국어",
  settings_english = "English",
  settings_japanese = "日本語",
  settings_chinese = "简体中文",
  settings_back = "뒤로가기",

  -- Upgrades
  upgrade_title = "업그레이드",
  upgrade_maxhp_name = "여분의 목숨 I",
  upgrade_maxhp_desc = "최대 목숨이 1 증가합니다.",
  upgrade_maxhp2_name = "여분의 목숨 II",
  upgrade_maxhp2_desc = "최대 목숨이 1 증가합니다.",
  upgrade_maxhp2_stat = "6 -> 7",
  upgrade_slotnudge_name = "넛지 숙련",
  upgrade_slotnudge_desc = "넛지를 사용했지만 새 당첨이 없으면 다음 스핀 비용 {gold.png} -50.",
  upgrade_slotnudge_stat = "넛지 스핀 비용 절감",
  upgrade_preptime_name = "정비 시간 I",
  upgrade_preptime_desc = "준비 시간이 10초 증가합니다.",
  upgrade_preptime_stat = "60초 -> 70초",
  upgrade_interest_name = "전술적 이자",
  upgrade_interest_desc = "전투 시작 시 보유 {gold.png} 100 당 {gold.png} 10 을 획득합니다. 최대 {gold.png} 50 까지 획득합니다.",
  upgrade_interest_stat = "이자 {gold.png} 0 -> 50",
  upgrade_preptime2_name = "정비 시간 II",
  upgrade_preptime2_desc = "준비 시간이 추가로 10초 증가합니다.",
  upgrade_preptime2_stat = "70초 -> 80초",
  upgrade_preptimerdisabled_name = "정비 해방",
  upgrade_preptimerdisabled_desc = "준비 시간 제한이 사라집니다.",
  upgrade_preptimerdisabled_stat = "80초 -> {infinity}",
  upgrade_maxunit2_name = "지휘 한도 II",
  upgrade_maxunit2_desc = "최대 배치 유닛 수가 추가로 1 증가합니다.",
  upgrade_maxunit2_stat = "6 -> 7",
  upgrade_maxunit3_name = "지휘 한도 III",
  upgrade_maxunit3_desc = "최대 배치 유닛 수가 추가로 1 증가합니다.",
  upgrade_maxunit3_stat = "7 -> 8",
  upgrade_noviceshield_name = "첫걸음 보호",
  upgrade_noviceshield_desc = "1~4 웨이브에서 첫 목숨 감소를 1회 막습니다.",
  upgrade_noviceshield_stat = "첫 목숨 감소 0회 -> 1회",
  upgrade_startgold_name = "초기 보급",
  upgrade_startgold_desc = "{gold.png} 50 을 추가로 시작합니다.",
  upgrade_startgold_stat = "시작 {gold.png} 450 -> 500",
  upgrade_comebackspin_name = "반격의 레버",
  upgrade_comebackspin_desc = "목숨 감소 후 다음 첫 스핀 당첨 보장. 런당 1회.",
  upgrade_comebackspin_stat = "첫 스핀 당첨 보장",
  upgrade_gateheal_name = "관문 회복",
  upgrade_gateheal_desc = "심판/보스 웨이브 클리어 시 목숨을 1 회복합니다.",
  upgrade_gateheal_stat = "목숨 회복",
  upgrade_comebackgold_name = "재도전 보급",
  upgrade_comebackgold_desc = "전투 패배 후 런이 계속되면 {gold.png} 100 을 얻습니다.",
  upgrade_comebackgold_stat = "패배 후 {gold.png} 0 -> 100",
  upgrade_startgold2_name = "보급 창고",
  upgrade_startgold2_desc = "{gold.png} 50 을 추가로 시작합니다.",
  upgrade_startgold2_stat = "시작 {gold.png} 500 -> 550",
  upgrade_slotodds_name = "개방의 문장",
  upgrade_slotodds_desc = "업그레이드의 봉인이 풀립니다.",
  upgrade_slotodds_stat = "잠금 -> 해방",
  upgrade_slotadvanced_name = "고급 잠금해제",
  upgrade_slotadvanced_desc = "고급 유닛이 등장하기 시작합니다.",
  upgrade_slotadvanced_stat = "고급 0% -> 5%",
  upgrade_slotadvanced2_name = "고급 연구 I",
  upgrade_slotadvanced2_desc = "고급 유닛 등장 확률이 증가합니다.",
  upgrade_slotadvanced2_stat = "고급 5% -> 10%",
  upgrade_slotadvanced3_name = "고급 연구 II",
  upgrade_slotadvanced3_desc = "고급 유닛 등장 확률이 추가로 증가합니다.",
  upgrade_slotadvanced3_stat = "고급 10% -> 15%",
  upgrade_slotrare_name = "희귀 잠금해제",
  upgrade_slotrare_desc = "희귀 유닛이 등장하기 시작합니다.",
  upgrade_slotrare_stat = "희귀 0% -> 2%",
  upgrade_corereroll_name = "코어 리롤",
  upgrade_corereroll_desc = "코어 선택지를 런당 1회 무료 리롤할 수 있습니다.",
  upgrade_corereroll_stat = "무료 리롤 0회 -> 1회",
  upgrade_firstcorespin_name = "빠른 각성",
  upgrade_firstcorespin_desc = "첫 코어 선택에 필요한 스핀 수가 1 감소합니다.",
  upgrade_firstcorespin_stat = "첫 코어 요구 스핀 0 -> -1",
  upgrade_firstcoreuncommon_name = "빛나는 각성",
  upgrade_firstcoreuncommon_desc = "첫 코어 선택지에 고급 이상 코어가 1개 반드시 등장합니다.",
  upgrade_firstcoreuncommon_stat = "코어 고급 등장",
  upgrade_shopreroll_name = "상점 리롤",
  upgrade_shopreroll_desc = "상점 리롤 비용이 1 감소합니다.",
  upgrade_shopreroll_stat = "상점 리롤 비용 감소 0 -> 1",
  upgrade_iteminventory_name = "아이템 슬롯 확장 I",
  upgrade_iteminventory_desc = "아이템 슬롯이 1 증가합니다.",
  upgrade_iteminventory_stat = "아이템 슬롯 6 -> 7",
  upgrade_itemrefund_name = "재활용 장부",
  upgrade_itemrefund_desc = "아이템 삭제 시 환급률이 50%에서 80%로 증가합니다.",
  upgrade_itemrefund_stat = "환급률 50% -> 80%",
  upgrade_iteminventory2_name = "아이템 슬롯 확장 II",
  upgrade_iteminventory2_desc = "아이템 슬롯이 1 증가합니다.",
  upgrade_iteminventory2_stat = "아이템 슬롯 7 -> 8",
  upgrade_itemresearch_name = "전문 아이템 연구 I",
  upgrade_itemresearch_desc = "관통 교본과 비전 훈련이 상점에 등장할 수 있습니다.",
  upgrade_itemresearch_stat = "전문 아이템 2종 추가",
  upgrade_shoppin_name = "상품 고정",
  upgrade_shoppin_desc = "상점 아이템 1개를 다음 갱신 후에도 유지할 수 있습니다. 런당 1회.",
  upgrade_shoppin_stat = "상품 고정",
  upgrade_maxunit_name = "지휘 한도 I",
  upgrade_maxunit_desc = "최대 배치 유닛 수가 1 증가합니다.",
  upgrade_maxed = "최대",
  upgrade_action_upgrade = "업그레이드",
  upgrade_action_select_move = "선택 / 이동",
  upgrade_action_back = "뒤로가기",
  -- Class selection modal
  class_select_title = '클래스 선택',
  class_option_fallback = '옵션 ',
  -- Imprint panel
  imprint_gained_label   = '획득 각인',
  imprint_absorb_cancel  = '흡수 취소',
  imprint_convert_prefix = '흡수 LV로 전환 +',
  imprint_mode_replace   = '교체',
  imprint_mode_keep      = '유지',
  imprint_absorb_stat_fmt = '공격력 +%.1f%%  공격속도 +%.1f%%  체력 +%.1f%%',
  imprint_empty_slot = '빈 슬롯',
  imprint_locked     = '잠김',
  -- Wave / spawn display
  wave_label_fmt          = '웨이브 %d',
  wave_countdown_judge    = '심판',
  wave_countdown_boss     = '보스',
  wave_countdown_until    = ' 까지 ',
  wave_countdown_left     = ' 남음',
  wave_power_gap_label    = '전력차',
  duration_permanent   = '지속: 영구',
  duration_waves_fmt   = '지속: %d 웨이브',
  spawn_orc_raider     = '오크 습격자',
  -- Spawn banner
  spawn_jackpot_only   = '잭팟 전용',
  spawn_chance_fmt     = '확률 %s',
  -- Item shop UI
  cooldown_fmt         = '쿨타임 %d초',
  passive_label        = '패시브',
  item_type_battle     = '전투',
  item_type_training   = '훈련',
  delete_mode_name     = '삭제 모드',
  delete_mode_desc     = '보유한 아이템을 삭제합니다. 삭제 시 가격의 50%를 환급받습니다.',
  delete_mode_desc_upgraded = '보유한 아이템을 삭제합니다. 삭제 시 가격의 80%를 환급받습니다.',
  reroll_name          = '리롤',
  reroll_desc          = '상점 항목들을 리롤 합니다',
  btn_back             = '뒤로',
  btn_discard          = '버리기',
  btn_confirm          = '확인',
  btn_reroll           = '리롤',
  stone_panel_title    = '운명 스톤',
  -- Pause menu confirm dialogs
  pause_restart_confirm = '정말 게임을 다시 시작 하시겠습니까?',
  pause_mainmenu_confirm = '정말로 메인메뉴로 돌아가시겠습니까?',
  pause_yes             = '예',
  pause_no              = '아니오',
  -- Game-over / pause stats
  play_time_label       = '플레이 시간',
  defeat_title          = '패배',
  -- Class promotion banner
  class_promotion       = '클래스 승급',
  stat_tooltip_hp       = '체력',
  stat_tooltip_atk      = '공격력',
  stat_tooltip_aspd     = '공격속도',
  stat_tooltip_dist     = '공격사거리',
  stat_tooltip_pwr      = '전투력',
  slot_remaining_spins_tooltip = '남은 스핀 횟수',
  core_scroll_remaining_spins_tooltip = '다음 코어까지 남은 스핀',
}

lang.en = {
  -- Main Menu
  menu_start = "Start Game",
  menu_play = "Play",
  menu_settings = "Settings",
  menu_exit = "Exit",
  menu_collection = "COLLECTION",
  menu_achievement = "GOALS",
  menu_achievement_locked_hint = "Available in the full version",
  menu_collection_locked_hint = "Available in the full version",
  menu_full_version_locked_hint = "Available in the full version",
  menu_difficulty_locked_hint = "Clear the previous difficulty to unlock this.",
  menu_pause = "Pause",
  menu_stage = "Stage",
  menu_stage_1_title = "Open Forest",
  menu_stage_name_1 = "Open Forest",
  menu_stage_name_2 = "Deep Cave",
  menu_stage_name_3 = "Wasteland",
  menu_exit_confirm = "Are you sure you want to exit?",
  menu_yes = "Yes",
  menu_no = "No",

  -- Settings Menu
  settings_title = "Settings",
  settings_display_mode = "Display Mode",
  settings_windowed = "Windowed",
  settings_borderless = "Borderless",
  settings_fullscreen = "Fullscreen",
  settings_master_volume = "Master Volume",
  settings_bgm_volume = "BGM",
  settings_sfx_volume = "SFX",
  settings_language = "Language",
  settings_tutorial = "Tutorial",
  settings_enabled = "Enabled",
  settings_disabled = "Disabled",
  settings_korean = "한국어",
  settings_english = "English",
  settings_japanese = "日本語",
  settings_chinese = "简体中文",
  settings_back = "Back",

  -- Upgrades
  upgrade_title = "UPGRADE",
  upgrade_maxhp_name = "Extra Life I",
  upgrade_maxhp_desc = "Increases maximum lives by 1.",
  upgrade_maxhp2_name = "Extra Life II",
  upgrade_maxhp2_desc = "Increases maximum lives by 1.",
  upgrade_maxhp2_stat = "6 -> 7",
  upgrade_slotnudge_name = "Nudge Mastery",
  upgrade_slotnudge_desc = "If a nudge creates no new win, the next spin costs {gold.png} 50 less.",
  upgrade_slotnudge_stat = "Nudge spin cost reduction",
  upgrade_preptime_name = "Prep Time I",
  upgrade_preptime_desc = "Increases preparation time by 10 seconds.",
  upgrade_preptime_stat = "60s -> 70s",
  upgrade_interest_name = "Tactical Interest",
  upgrade_interest_desc = "At battle start, gain {gold.png} 10 per {gold.png} 100 held, up to {gold.png} 50.",
  upgrade_interest_stat = "Interest {gold.png} 0 -> 50",
  upgrade_preptime2_name = "Prep Time II",
  upgrade_preptime2_desc = "Increases preparation time by an additional 10 seconds.",
  upgrade_preptime2_stat = "70s -> 80s",
  upgrade_preptimerdisabled_name = "Unbound Preparation",
  upgrade_preptimerdisabled_desc = "Removes the preparation time limit.",
  upgrade_preptimerdisabled_stat = "80s -> {infinity}",
  upgrade_maxunit2_name = "Command Limit II",
  upgrade_maxunit2_desc = "Increases the maximum deployed unit count by 1 more.",
  upgrade_maxunit2_stat = "6 -> 7",
  upgrade_maxunit3_name = "Command Limit III",
  upgrade_maxunit3_desc = "Increases the maximum deployed unit count by 1 more.",
  upgrade_maxunit3_stat = "7 -> 8",
  upgrade_noviceshield_name = "Novice Shield",
  upgrade_noviceshield_desc = "Prevents the first life loss once during waves 1–4.",
  upgrade_noviceshield_stat = "First life loss 0 -> 1",
  upgrade_startgold_name = "Initial Supply",
  upgrade_startgold_desc = "Start with an additional {gold.png} 50.",
  upgrade_startgold_stat = "Starting {gold.png} 450 -> 500",
  upgrade_comebackspin_name = "Comeback Lever",
  upgrade_comebackspin_desc = "After losing life, guarantee the next spin wins. Once per run.",
  upgrade_comebackspin_stat = "First spin guaranteed win",
  upgrade_gateheal_name = "Gate Recovery",
  upgrade_gateheal_desc = "Recover 1 life after clearing a Judgement or Boss wave.",
  upgrade_gateheal_stat = "Life recovery",
  upgrade_comebackgold_name = "Retry Supply",
  upgrade_comebackgold_desc = "Gain {gold.png} 100 after a defeat if the run continues.",
  upgrade_comebackgold_stat = "After defeat {gold.png} 0 -> 100",
  upgrade_startgold2_name = "Supply Warehouse",
  upgrade_startgold2_desc = "Start with an additional {gold.png} 50.",
  upgrade_startgold2_stat = "Starting {gold.png} 500 -> 550",
  upgrade_slotodds_name = "Sigil of Unsealing",
  upgrade_slotodds_desc = "The seal on upgrades is broken.",
  upgrade_slotodds_stat = "Locked -> Unsealed",
  upgrade_slotadvanced_name = "Advanced Unlock",
  upgrade_slotadvanced_desc = "Advanced units begin to appear.",
  upgrade_slotadvanced_stat = "Advanced 0% -> 5%",
  upgrade_slotadvanced2_name = "Advanced Research I",
  upgrade_slotadvanced2_desc = "Increases the appearance chance of advanced units.",
  upgrade_slotadvanced2_stat = "Advanced 5% -> 10%",
  upgrade_slotadvanced3_name = "Advanced Research II",
  upgrade_slotadvanced3_desc = "Further increases the appearance chance of advanced units.",
  upgrade_slotadvanced3_stat = "Advanced 10% -> 15%",
  upgrade_slotrare_name = "Rare Unlock",
  upgrade_slotrare_desc = "Rare units begin to appear.",
  upgrade_slotrare_stat = "Rare 0% -> 2%",
  upgrade_corereroll_name = "Core Reroll",
  upgrade_corereroll_desc = "You can reroll core choices once per run for free.",
  upgrade_corereroll_stat = "Free reroll 0 -> 1",
  upgrade_firstcorespin_name = "Quick Awakening",
  upgrade_firstcorespin_desc = "Reduces the spins required for the first core choice by 1.",
  upgrade_firstcorespin_stat = "First core required spins 0 -> -1",
  upgrade_firstcoreuncommon_name = "Radiant Awakening",
  upgrade_firstcoreuncommon_desc = "Guarantees 1 uncommon-or-higher core in the first core choices.",
  upgrade_firstcoreuncommon_stat = "Uncommon core appears",
  upgrade_shopreroll_name = "Shop Reroll",
  upgrade_shopreroll_desc = "Shop reroll cost is reduced by 1.",
  upgrade_shopreroll_stat = "Shop reroll cost reduction 0 -> 1",
  upgrade_iteminventory_name = "Item Slot Expansion I",
  upgrade_iteminventory_desc = "Item slots increase by 1.",
  upgrade_iteminventory_stat = "Item slots 6 -> 7",
  upgrade_itemrefund_name = "Recycling Ledger",
  upgrade_itemrefund_desc = "Item deletion refund rate increases from 50% to 80%.",
  upgrade_itemrefund_stat = "Refund rate 50% -> 80%",
  upgrade_iteminventory2_name = "Item Slot Expansion II",
  upgrade_iteminventory2_desc = "Item slots increase by 1.",
  upgrade_iteminventory2_stat = "Item slots 7 -> 8",
  upgrade_itemresearch_name = "Specialist Item Research I",
  upgrade_itemresearch_desc = "Piercing Manual and Arcane Training can appear in the shop.",
  upgrade_itemresearch_stat = "2 specialist items added",
  upgrade_shoppin_name = "Product Pin",
  upgrade_shoppin_desc = "Keep 1 shop item through the next refresh. Once per run.",
  upgrade_shoppin_stat = "Pin product",
  upgrade_maxunit_name = "Command Limit I",
  upgrade_maxunit_desc = "Increases the maximum number of deployed units by 1.",
  upgrade_maxed = "MAX",
  upgrade_action_upgrade = "Upgrade",
  upgrade_action_select_move = "Select / Move",
  upgrade_action_back = "Back",
  -- Class selection modal
  class_select_title = 'Class Select',
  class_option_fallback = 'Option ',
  -- Imprint panel
  imprint_gained_label   = 'Imprint',
  imprint_absorb_cancel  = 'Cancel',
  imprint_convert_prefix = 'Convert to Absorb LV +',
  imprint_mode_replace   = 'Replace',
  imprint_mode_keep      = 'Keep',
  imprint_absorb_stat_fmt = 'ATK +%.1f%%  ASPD +%.1f%%  HP +%.1f%%',
  imprint_empty_slot = 'Empty',
  imprint_locked     = 'Locked',
  -- Wave / spawn display
  wave_label_fmt          = 'Wave %d',
  wave_countdown_judge    = 'Judgment',
  wave_countdown_boss     = 'Boss',
  wave_countdown_until    = ' until ',
  wave_countdown_left     = ' left',
  wave_power_gap_label    = 'Pwr Gap',
  duration_permanent   = 'Permanent',
  duration_waves_fmt   = '%d waves',
  spawn_orc_raider     = 'Orc Raider',
  -- Spawn banner
  spawn_jackpot_only   = 'Jackpot Only',
  spawn_chance_fmt     = 'Chance: %s',
  -- Item shop UI
  cooldown_fmt         = 'Cooldown: %ds',
  passive_label        = 'Passive',
  item_type_battle     = 'Battle',
  item_type_training   = 'Training',
  delete_mode_name     = 'Delete Mode',
  delete_mode_desc     = 'Delete a held item. Refunds 50% of its price.',
  delete_mode_desc_upgraded = 'Delete a held item. Refunds 80% of its price.',
  reroll_name          = 'Reroll',
  reroll_desc          = 'Rerolls all items in the shop.',
  btn_back             = 'Back',
  btn_discard          = 'Discard',
  btn_confirm          = 'Confirm',
  btn_reroll           = 'Reroll',
  stone_panel_title    = 'Fate Stone',
  -- Pause menu confirm dialogs
  pause_restart_confirm = 'Restart the game?',
  pause_mainmenu_confirm = 'Return to main menu?',
  pause_yes             = 'Yes',
  pause_no              = 'No',
  -- Game-over / pause stats
  play_time_label       = 'Play Time',
  defeat_title          = 'Defeat',
  -- Class promotion banner
  class_promotion       = 'Class Promotion',
  stat_tooltip_hp       = 'Health',
  stat_tooltip_atk      = 'Attack',
  stat_tooltip_aspd     = 'Attack Speed',
  stat_tooltip_dist     = 'Attack Range',
  stat_tooltip_pwr      = 'Power',
  slot_remaining_spins_tooltip = 'Spins Left',
  core_scroll_remaining_spins_tooltip = 'Spins Until Next Core',
}

-- Unit name translation: maps Korean in-game names → English display names.
-- Korean strings are kept as game-data keys; translation happens at render time.
lang.unitNameMap = {
  -- Base warrior class
  ['전사']        = 'Warrior',
  ['철퇴병']      = 'Mace Soldier',
  ['사수 병사']   = 'Marksman Soldier',
  ['병사']        = 'Soldier',
  ['해적']        = 'Pirate',
  ['기사']        = 'Knight',
  -- Warrior subclasses
  ['엘프 병사']   = 'Elf Soldier',
  ['성기사']      = 'Holy Knight',
  ['엘프 기사']   = 'Elf Knight',
  ['해골 투사']   = 'Skull Fighter',
  ['해골 기사']   = 'Skull Fighter',
  ['야수 기사']   = 'Beast Knight',
  ['암기사']      = 'Shadow Knight',
  ['공허 기사']   = 'Void Knight',
  ['화염 기사']   = 'Fire Knight',
  ['사신 기사']   = 'Reaper Knight',
  ['크루세이더']  = 'Crusader',
  ['스펙터']      = 'Specter',
  ['플레어']      = 'Flare',
  ['팔라딘']      = 'Paladin',
  ['레버넌트']    = 'Revenant',
  ['바그']        = 'Bagg',
  ['드루이드']    = 'Druid' ,
  ['엔트']       = 'Ent' ,
  ['빅터']       = 'Victor' ,
  ['엔트 로드']   = 'Ent Lord' ,
  ['프랑켄슈타인'] = 'Frankenstein' ,
  ['스카우트']    = 'Scout',
  ['정찰병']      = 'Scout',
  ['암검사']      = 'Dark Swordsman',
  ['마검사']      = 'Magic Swordsman',
  ['게이즈']      = 'Gaze',
  ['베일']        = 'Veil',
  ['마그누스']    = 'Magnus',
  ['투사']        = 'Fighter',
  ['오딘']        = 'Odin',
  ['염투사']      = 'Flame Fighter',
  -- Base archer class
  ['궁수']        = 'Archer',
  ['석궁수']      = 'Crossbowman',
  ['명궁']        = 'Sharpshooter',
  -- Archer subclasses
  ['엘프 궁수']   = 'Elf Archer',
  ['장궁병']      = 'Longbowman',
  ['순찰자']      = 'Patroller',
  ['엘프 사수']   = 'Elf Marksman',
  ['해골 사수']   = 'Skull Marksman',
  ['암사수']      = 'Dark Archer',
  ['로빈 후드']   = 'Robin Hood',
  ['바이올']      = 'Viol',
  ['그린 섀도우'] = 'Green Shadow',
  ['바이올렛 둠'] = 'Violet Doom',
  -- Base spear class
  ['창병']        = 'Spearman',
  ['보병']        = 'Infantry',
  ['창위병']      = 'Spearguard',
  ['근위병']      = 'Guard',
  -- Spear subclasses
  ['약탈자']      = 'Raider',
  ['엘프 창병']   = 'Elf Spearman',
  ['크러셔']      = 'Crusher',
  ['소울 리퍼']   = 'Soul Reaper',
  ['엘프 근위병'] = 'Elf Guard',
  ['해골 근위병'] = 'Skull Guard',
  ['허스칼']      = 'Huscarl',
  ['침묵병']      = 'Silencer',
  ['엘드가드']    = 'Eldguard',
  -- Base mage class
  ['마법사']      = 'Mage',
  ['주술사']      = 'Shaman',
  ['대마법사']    = 'Archmage',
  -- Mage subclasses
  ['엘프 주술사'] = 'Elf Shaman',
  ['엘프 법사']   = 'Elf Mage',
  ['야생 법사']   = 'Wild Mage',
  ['마도사']      = 'Sorcerer',
  ['대주술사']    = 'Arch-Shaman',
  ['치유술사']    = 'Healer',
  ['엘프 현자']   = 'Elf Sage',
  ['원시 법사']   = 'Primitive Mage',
  ['해골 마도사'] = 'Skull Mage',
  ['리치']        = 'Lich',
  ['루나 현자']   = 'Luna Sage',
  ['안틀러']      = 'Antler',
  ['네크로 로드'] = 'Necro Lord',
  ['현자 엘프']   = 'Sage Elf',
  ['암흑 술사']   = 'Dark Mage',
  ['본 메이지']   = 'Bone Mage',
  ['젠']          = 'Zen',
  ['라이스']      = 'Rice',
  ['나이트메어']  = 'Nightmare',
  -- Base cavalry class
  ['기병']        = 'Cavalry',
  ['철기병']      = 'Iron Cavalry',
  ['돌격병']      = 'Charger',
  ['중기병']      = 'Heavy Cavalry',
  -- Cavalry subclasses
  ['엘프 기병'] = 'Elf Cavalry',
  ['야만 기병'] = 'Barbarian Cavalry',
  ['광폭 기병'] = 'Rampage Cavalry',
  ['하이 엘프 기병'] = 'High Elf Cavalry',
  ['엘프 중기병'] = 'Elf Lancer',
  ['해골 중기병'] = 'Skull Lancer',
  ['성기병']      = 'Holy Cavalier',
  ['워베어']      = 'Warbear',
  ['그리즐']      = 'Grizzle',
  ['데스 나이트'] = 'Death Knight',
  ['데스 로드']   = 'Death Lord',
  ['우르간']      = 'Urgan',
  -- Base duelist class
  ['결투사']      = 'Duelist',
  ['황제']        = 'Emperor',
  -- Duelist subclasses
  ['해적왕']      = 'Pirate King',
  ['성황']        = 'Holy Emperor',
  ['검성제']      = 'Sword Emperor',
  ['검황']        = 'Sword Emperor',
  ['망령']        = 'Wraith',
  ['루시엘']      = 'Luciel',
  ['카오스']      = 'Chaos',
  ['글로리']      = 'Glory',
  ['글룸']        = 'Gloom',
  ['암흑 장군']   = 'Dark General',
  ['우드 워든']   = 'Wood Warden',
  ['흑표범']      = 'Black Panther',
  ['흑표범 (Black Panther)'] = 'Black Panther',
  ['거신']        = 'Colossus',
  ['거신 (Colossus)'] = 'Colossus',
  ['멧돼지']      = 'Boar',
  ['멧돼지 (Boar.png)'] = 'Boar',
  ['곰']          = 'Bear',
  ['곰 (Bear)']   = 'Bear',
  ['늑대']        = 'Wolf',
  ['MiniSwordMan'] = 'Warrior',
  ['MiniSwordMan02'] = 'Soldier',
  ['MiniSwordMan03'] = 'Knight',
  ['MiniArcherMan'] = 'Archer',
  ['MiniArcherMan02'] = 'Crossbowman',
  ['MiniArcherMan03'] = 'Longbowman',
  ['MiniSpearMan'] = 'Spearman',
  ['MiniSpearMan02'] = 'Spearguard',
  ['MiniSpearMan03'] = 'Guard',
  ['MiniMage'] = 'Mage',
  ['MiniHorseMan'] = 'Cavalry',
  ['MiniHorseMan03_hp02'] = 'Holy Cavalier',
  ['MiniPrinceMan'] = 'Duelist',
  -- Generic
  ['유닛']        = 'Unit',
  ['기본']        = 'Basic',
  -- Game-over header
  ['최고 유닛']   = 'Best Unit',
}

-- Legacy internal keys remain valid for saved games and combat logic.
-- Normalize only the player-facing name so composite class names stay consistent.
lang.unitNameDisplayMap = {
  ['엘프병사'] = '엘프 병사',
  ['엘프기사'] = '엘프 기사',
  ['해골기사'] = '해골 기사',
  ['야수기사'] = '야수 기사',
  ['공허기사'] = '공허 기사',
  ['화염기사'] = '화염 기사',
  ['사신기사'] = '사신 기사',
  ['엔트로드'] = '엔트 로드',
  ['엘프궁수'] = '엘프 궁수',
  ['엘프창병'] = '엘프 창병',
  ['엘프법사'] = '엘프 법사',
  ['야생법사'] = '야생 법사',
  ['원시법사'] = '원시 법사',
  ['암흑술사'] = '암흑 술사',
  ['본메이지'] = '본 메이지',
  ['엘프기병'] = '엘프 기병',
  ['암흑장군'] = '암흑 장군',
  ['우드워든'] = '우드 워든',
}

function lang.normalizeUnitName(name)
  return getLanguageValue('unit.display.' .. tostring(name or ''), 'ko', lang.unitNameDisplayMap[name] or name)
end

-- Class type label map (Korean → English)
lang.classTypeMap = {
  ['방어형'] = 'Defender',
  ['균형형'] = 'Balanced',
  ['치명형'] = 'Critical',
  ['증폭형'] = 'Amplifier',
  ['공격형'] = 'Striker',
  ['범위형'] = 'Area',
  ['철벽형'] = 'Tank',
  ['파쇄형'] = 'Breaker',
  ['암살형'] = 'Assassin',
  ['확산형'] = 'Diffusion',
  ['전면형'] = 'Frontline',
  ['공속형'] = 'Swift',
  ['회복형'] = 'Healer',
  ['소환형'] = 'Summoner',
}

-- Translate a class-type label string.
function lang.translateClassType(label, currentLang)
  currentLang = currentLang or 'ko'
  if not label then return label end
  local fallback = currentLang == 'en' and (lang.classTypeMap[label] or label) or label
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('class_type.' .. tostring(label), currentLang, fallback)
end

-- Translate a unit name. Falls back to the original name if no mapping exists.
function lang.translateUnitName(name, currentLang)
  currentLang = currentLang or 'ko'
  local originalName = name
  if currentLang == 'en' then
    local exact = getLanguageValue('unit.name.' .. tostring(originalName or ''), currentLang, nil)
    if exact then return exact end
    local parentheticalEnglish = englishNameFromParentheses(originalName)
    if parentheticalEnglish then return parentheticalEnglish end
  end
  name = lang.normalizeUnitName(name)
  if name then
    -- Handle "그림자 X" enemy pattern → "Shadow X"
    if type(name) == 'string' then
      local shadowSuffix = name:match('^그림자 (.+)$')
      if shadowSuffix and currentLang == 'en' then
        shadowSuffix = lang.normalizeUnitName(shadowSuffix)
        local translatedSuffix = getLanguageValue('unit.name.' .. tostring(shadowSuffix), currentLang,
          lang.unitNameMap[shadowSuffix])
        translatedSuffix = englishSafeFallback(translatedSuffix, tostring(shadowSuffix)) or 'Unknown'
        return 'Shadow ' .. translatedSuffix
      end
    end
    local fallback = currentLang == 'en' and (lang.unitNameMap[name] or lang.unitNameMap[originalName] or name) or name
    if currentLang == 'en' then
      fallback = englishSafeFallback(fallback, englishNameFromParentheses(originalName)
        or tostring(originalName or name or '')) or 'Unknown'
    end
    return getLanguageValue('unit.name.' .. tostring(name), currentLang, fallback)
  end
  return name
end

-- ============================================================
-- Imprint translation tables (keyed by imprint id)
-- ============================================================
lang.imprintNameMap = {
  -- Tier 1
  fortify        = 'Fortify',
  pierce         = 'Pierce',
  brace          = 'Buildup',
  volley         = 'Volley',
  -- Tier 2
  blind          = 'Blind',
  transfer       = 'Transfer',
  overdrive      = 'Overdrive',
  relentless     = 'Relentless',
  bash           = 'Bash',
  knockback      = 'Knockback',
  poison         = 'Poison',
  block          = 'Block',
  lifesteal      = 'Lifesteal',
  -- Tier 3
  self_destruct  = 'Self-Destruct',
  fear           = 'Fear',
  chain          = 'Chain',
  chill          = 'Chill',
  enlarge        = 'Enlarge',
  execute        = 'Execute',
  -- Tier 4
  earthquake     = 'Earthquake',
  annihilation   = 'Annihilation',
  meteor         = 'Meteor',
  shadow_clone   = 'Shadow Clone',
  panther_fury   = 'Panther Fury',
  revival        = 'Revival',
  -- Tier 5
  majesty           = 'Majesty',
  ruin              = 'Ruin',
  colossus_descent  = 'Colossus',
  overlord          = 'Overlord',
  undying_soul      = 'Undying Soul',
  timeless          = 'Timeless',
}

lang.imprintShortDescMap = {
  fortify        = 'DMG Reduce',
  pierce         = 'Piercing Hit',
  brace          = 'Strike Boost',
  volley         = 'Extra Strike',
  blind          = 'Blind',
  transfer       = 'Spread',
  overdrive      = 'Kill Boost',
  relentless     = 'Combo Speed',
  bash           = 'Stun',
  knockback      = 'Knockback',
  poison         = 'Poison',
  block          = 'Block',
  lifesteal      = 'Lifesteal',
  self_destruct  = 'Explosion',
  fear           = 'Panic',
  chain          = 'Chain Hit',
  chill          = 'Slow',
  enlarge        = 'Giant Form',
  execute        = 'Execute',
  earthquake     = 'AoE Stun',
  annihilation   = 'AoE Blast',
  meteor         = 'Meteor',
  shadow_clone   = 'Clone',
  panther_fury   = 'Panther',
  revival        = 'Revive',
  majesty        = 'Debuff Foes',
  ruin           = 'DoT Aura',
  colossus_descent = 'Colossus',
  overlord       = 'Shadow Lord',
  undying_soul   = 'Soul',
  timeless       = 'Time Stop',
}

-- Per-level description map: key = "id_level"
lang.imprintDescMap = {
  fortify_1='DMG taken -15%', fortify_2='DMG taken -22%', fortify_3='DMG taken -27%', fortify_4='DMG taken -31%', fortify_5='DMG taken -34%',
  pierce_1='Basic attacks pierce up to 1 additional target', pierce_2='Basic attacks pierce up to 2 additional targets', pierce_3='Basic attacks pierce up to 3 additional targets', pierce_4='Basic attacks pierce up to 4 additional targets', pierce_5='Basic attacks pierce up to 5 additional targets',
  brace_1='After attacking, empower next hit +25% dmg', brace_2='After attacking, empower next hit +35% dmg', brace_3='After attacking, empower next hit +50% dmg', brace_4='After attacking, empower next hit +65% dmg', brace_5='After attacking, empower next hit +80% dmg',
  volley_1='Every 3rd attack: strike same target again for 40% dmg', volley_2='Every 3rd attack: strike same target again for 60% dmg', volley_3='Every 3rd attack: strike same target again for 80% dmg', volley_4='Every 3rd attack: strike same target again for 100% dmg', volley_5='Every 3rd attack: strike same target again for 130% dmg',
  blind_1='16% chance on attack: blind target for 0.4s (attacks miss)', blind_2='16% chance on attack: blind target for 0.6s (attacks miss)', blind_3='16% chance on attack: blind target for 0.8s (attacks miss)', blind_4='16% chance on attack: blind target for 1.0s (attacks miss)', blind_5='16% chance on attack: blind target for 1.3s (attacks miss)',
  transfer_1='On attack: spread 40% dmg to 1 nearby enemy', transfer_2='On attack: spread 40% dmg to 1 nearby enemy', transfer_3='On attack: spread 40% dmg to 2 nearby enemies', transfer_4='On attack: spread 40% dmg to 2 nearby enemies', transfer_5='On attack: spread 40% dmg to 3 nearby enemies',
  overdrive_1='On kill: next attack +75% dmg', overdrive_2='On kill: next attack +100% dmg', overdrive_3='On kill: next attack +125% dmg', overdrive_4='On kill: next attack +150% dmg', overdrive_5='On kill: next attack +175% dmg',
  relentless_1='ASPD +4% per consecutive attack (max 4 stacks)', relentless_2='ASPD +5% per consecutive attack (max 4 stacks)', relentless_3='ASPD +5% per consecutive attack (max 5 stacks)', relentless_4='ASPD +6% per consecutive attack (max 5 stacks)', relentless_5='ASPD +6% per consecutive attack (max 6 stacks)',
  bash_1='18% chance on attack: stun target for 0.5s', bash_2='18% chance on attack: stun target for 0.7s', bash_3='18% chance on attack: stun target for 0.9s', bash_4='18% chance on attack: stun target for 1.1s', bash_5='18% chance on attack: stun target for 1.3s',
  knockback_1='22% chance on attack: slightly knock back target', knockback_2='22% chance on attack: firmly knock back target', knockback_3='22% chance on attack: push target back far', knockback_4='22% chance on attack: powerfully knock back target', knockback_5='22% chance on attack: launch target far away',
  poison_1='25% chance on attack: poison target (lasts 2s)', poison_2='25% chance on attack: poison target (lasts 2.5s)', poison_3='25% chance on attack: poison target (lasts 3s)', poison_4='25% chance on attack: poison target (lasts 4s)', poison_5='25% chance on attack: poison target (lasts 5s)',
  block_1='15% chance to block incoming attacks', block_2='18% chance to block incoming attacks', block_3='22% chance to block incoming attacks', block_4='26% chance to block incoming attacks', block_5='30% chance to block incoming attacks',
  lifesteal_1='Recover 6% of dmg dealt as HP', lifesteal_2='Recover 8% of dmg dealt as HP', lifesteal_3='Recover 10% of dmg dealt as HP', lifesteal_4='Recover 12% of dmg dealt as HP', lifesteal_5='Recover 15% of dmg dealt as HP',
  self_destruct_1='On death: explode dealing 200% ATK to nearby enemies', self_destruct_2='On death: explode dealing 220% ATK to nearby enemies', self_destruct_3='On death: explode dealing 250% ATK to nearby enemies', self_destruct_4='On death: explode dealing 290% ATK to nearby enemies', self_destruct_5='On death: explode dealing 340% ATK to nearby enemies',
  fear_1='12% chance on attack: frighten target to flee briefly', fear_2='14% chance on attack: frighten target to flee briefly', fear_3='16% chance on attack: frighten target to flee briefly', fear_4='18% chance on attack: frighten target to flee briefly', fear_5='20% chance on attack: frighten target to flee briefly',
  chain_1='On hit: chain to 1 nearest enemy', chain_2='On hit: chain to 2 nearest enemies', chain_3='On hit: chain to 3 nearest enemies', chain_4='On hit: chain to 4 nearest enemies', chain_5='On hit: chain to 5 nearest enemies',
  chill_1="On attack: slow target's move & ASPD by 30%", chill_2="On attack: slow target's move & ASPD by 35%", chill_3="On attack: slow target's move & ASPD by 40%", chill_4="On attack: slow target's move & ASPD by 45%", chill_5="On attack: slow target's move & ASPD by 50%",
  enlarge_1='15% chance when hit: become Giant for 4s', enlarge_2='15% chance when hit: become Giant for 5s', enlarge_3='15% chance when hit: become Giant for 6s', enlarge_4='15% chance when hit: become Giant for 8s', enlarge_5='15% chance when hit: become Giant for 10s',
  execute_1='On direct attack: instantly kill non-boss at <=12% HP', execute_2='On direct attack: instantly kill non-boss at <=14% HP', execute_3='On direct attack: instantly kill non-boss at <=16% HP', execute_4='On direct attack: instantly kill non-boss at <=18% HP', execute_5='On direct attack: instantly kill non-boss at <=20% HP',
  earthquake_1='8% chance on hit: 220% ATK to all enemies + stun', earthquake_2='8% chance on hit: 260% ATK to all enemies + stun', earthquake_3='8% chance on hit: 300% ATK to all enemies + stun', earthquake_4='8% chance on hit: 340% ATK to all enemies + stun', earthquake_5='8% chance on hit: 400% ATK to all enemies + stun',
  annihilation_1='35% chance: AoE 160% ATK to up to 5 nearby enemies', annihilation_2='35% chance: AoE 180% ATK to up to 5 nearby enemies', annihilation_3='35% chance: AoE 210% ATK to up to 5 nearby enemies', annihilation_4='35% chance: AoE 250% ATK to up to 5 nearby enemies', annihilation_5='35% chance: AoE 300% ATK to up to 5 nearby enemies',
  meteor_1='10% chance: drop a Meteor (280% dmg)', meteor_2='10% chance: drop a Meteor (320% dmg)', meteor_3='10% chance: drop a Meteor (360% dmg)', meteor_4='10% chance: drop a Meteor (420% dmg)', meteor_5='10% chance: drop a Meteor (500% dmg)',
  shadow_clone_1='Summon a clone to fight alongside you. Respawns after 2s', shadow_clone_2='Summon a stronger clone. Respawns after 2s', shadow_clone_3='Summon a powerful clone. Respawns after 2s', shadow_clone_4='Summon an even more powerful clone. Respawns after 2s', shadow_clone_5='Summon a near-equal clone. Respawns after 2s',
  panther_fury_1='Summon a Panther (HP 40%, ATK 55%)', panther_fury_2='Summon a Panther (HP 50%, ATK 65%)', panther_fury_3='Summon a Panther (HP 60%, ATK 75%)', panther_fury_4='Summon a Panther (HP 70%, ATK 85%)', panther_fury_5='Summon a Panther (HP 80%, ATK 100%)',
  revival_1='Revive once at 40% HP with +20% ATK for 4s', revival_2='Revive once at 50% HP with +25% ATK for 5s', revival_3='Revive once at 60% HP with +30% ATK for 6s', revival_4='Revive once at 70% HP with +35% ATK for 7s', revival_5='Revive once at 80% HP with +40% ATK for 8s',
  majesty_1='Presence: all enemies -12% ATK, -15% Max HP', majesty_2='Presence: all enemies -20% ATK, -23% Max HP', majesty_3='Presence: all enemies -27% ATK, -30% Max HP', majesty_4='Presence: all enemies -35% ATK, -38% Max HP', majesty_5='Presence: all enemies -42% ATK, -45% Max HP',
  ruin_1='Presence: all enemies take 6% ATK as DoT/sec', ruin_2='Presence: all enemies take 9% ATK as DoT/sec', ruin_3='Presence: all enemies take 12% ATK as DoT/sec', ruin_4='Presence: all enemies take 16% ATK as DoT/sec', ruin_5='Presence: all enemies take 20% ATK as DoT/sec',
  colossus_descent_1='Summon a Colossus (HP 200%, ATK 40%)', colossus_descent_2='Summon a Colossus (HP 240%, ATK 50%)', colossus_descent_3='Summon a Colossus (HP 300%, ATK 60%). Knockback stuns 0.4s', colossus_descent_4='Summon a Colossus (HP 340%, ATK 75%). Knockback stuns 0.6s', colossus_descent_5='Summon a Colossus (HP 400%, ATK 90%). Knockback stuns 0.8s',
  overlord_1='Turn up to 2 slain enemies into followers', overlord_2='Turn up to 3 slain enemies into followers', overlord_3='Turn up to 4 slain enemies into followers', overlord_4='Turn up to 4 slain enemies into stronger followers', overlord_5='Turn up to 4 slain enemies into powerful followers',
  undying_soul_1='On death: remain in battle as a Soul (40% ATK)', undying_soul_2='On death: remain in battle as a Soul (60% ATK)', undying_soul_3='On death: remain in battle as a Soul (80% ATK)', undying_soul_4='On death: remain in battle as a Soul (100% ATK)', undying_soul_5='On death: remain in battle as a Soul (120% ATK)',
  timeless_1='8% chance on attack: stop time for 3s', timeless_2='10% chance on attack: stop time for 3.5s', timeless_3='12% chance on attack: stop time for 4s', timeless_4='15% chance on attack: stop time for 5s', timeless_5='18% chance on attack: stop time for 6s',
}

-- Random-option imprint names (from randomoption.lua catalog, keyed by numeric id string)
lang.randomOptionNameMap = {
  ['01']='Battle Instinct',  ['02']='Survival Instinct', ['03']='Reflex',
  ['04']='Opening Strike',   ['05']='Finishing Blow',    ['06']='Last Stand',
  ['07']='Undying',          ['08']='Berserk',           ['09']='Blood Rage',
  ['10']='Essence Rush',     ['11']='Blood Pact',        ['12']='Packed Lunch',
  ['13']='Golden Egg',       ['14']='Leadership',        ['15']='VIP Pass',
  ['16']='Regular Customer', ['17']='Adaptability',      ['18']='Emergency Fund',
  ['19']='Damage Recovery',  ['20']='Reckoning Day',     ['21']='Boss Slayer',
  ['22']='Abundance',
}

-- Random-option effect translations (English), keyed by numeric id string
lang.randomOptionEffectMap = {
  ['01'] = '{atk.png} +6~10%',
  ['02'] = '{hp.png} +8~12%',
  ['03'] = '{aspd.png} +4~8%',
  ['04'] = 'First attack {atk.png} +25~45%',
  ['05'] = 'Last enemy {atk.png} +15~35%',
  ['06'] = 'Below 50% {hp.png}: {atk.png} +20~40%',
  ['07'] = 'On death: survive once at 1 {hp.png}',
  ['08'] = '{atk.png} +18~32% / Damage Taken +10~18%',
  ['09'] = 'Lost {hp.png} grants up to {atk.png} +30~62%',
  ['10'] = '{aspd.png} +0.4~0.8% per {essence.png} held',
  ['11'] = '{atk.png} +4~8% per fallen ally',
  ['12'] = 'On absorb: Absorb LV +1~5',
  ['13'] = 'On absorb: {essence.png} +1~5',
  ['14'] = "This unit doesn't count toward max units",
  ['15'] = 'First spin each round costs -20%',
  ['16'] = 'Survive a wave: next shop reroll is free',
  ['17'] = '{dist.png} / {spd.png} +15%',
  ['18'] = 'On absorb: {gold.png} +50~250',
  ['19'] = 'On wave defeat: recover 1 {hp.png} damage',
  ['20'] = '{atk.png} +30~50% in Judgment Wave',
  ['21'] = '{atk.png} +30~50% in Boss Wave',
  ['22'] = 'With 10+ {essence.png}: earn {gold.png} +30~50 per wave end',
}

-- Get a translated random option effect. Falls back to the original Korean string.
function lang.getRandomOptionEffect(id, effect, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(effect, '') or effect end
  local key = tostring(id)
  local fallback = currentLang == 'en' and (lang.randomOptionEffectMap[key] or effect) or effect
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('random_option.effect.' .. key, currentLang, fallback)
end

-- Unit grade label translations (used in slot-book probability tooltip)
lang.gradeLabelMap = {
  normal    = 'Normal',
  advanced  = 'Advanced',
  rare      = 'Rare',
  legendary = 'Legendary',
  prism     = 'Prism',
}

-- Translate a unit grade label by key.
function lang.getGradeLabel(gradeKey, fallback, currentLang)
  currentLang = currentLang or 'ko'
  if not gradeKey then return fallback end
  local default = currentLang == 'en' and (lang.gradeLabelMap[gradeKey] or fallback) or fallback
  if currentLang == 'en' then default = englishSafeFallback(default, tostring(gradeKey)) end
  return getLanguageValue('grade.label.' .. tostring(gradeKey), currentLang, default)
end

-- Translate an imprint name (works for both constants and random-option imprints).
function lang.getImprintName(id, name, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(name, '') or name end
  local key = tostring(id)
  local fallback = currentLang == 'en' and (lang.imprintNameMap[id] or lang.randomOptionNameMap[key] or name) or name
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, key) end
  return getLanguageValue('imprint.name.' .. key, currentLang,
    getLanguageValue('random_option.name.' .. key, currentLang, fallback))
end

-- Translate an imprint shortDesc.
function lang.getImprintShortDesc(id, shortDesc, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(shortDesc, '') or shortDesc end
  local key = tostring(id)
  local fallback = currentLang == 'en' and (lang.imprintShortDescMap[id] or shortDesc) or shortDesc
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('imprint.short.' .. key, currentLang, fallback)
end

-- Translate a per-level imprint description.
function lang.getImprintDesc(id, level, desc, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(desc, '') or desc end
  local key = tostring(id) .. '_' .. tostring(tonumber(level) or 1)
  local fallback = currentLang == 'en' and (lang.imprintDescMap[key] or desc) or desc
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('imprint.desc.' .. key, currentLang, fallback)
end

-- Helper function to get text based on current language
function lang.getText(key, currentLang)
  return getLanguageValue(key, currentLang or 'ko', key)
end

function lang.getSkillName(id, fallback, currentLang)
  currentLang = currentLang or 'ko'
  if not id then
    return (currentLang == 'en') and englishSafeFallback(fallback, '') or fallback
  end
  local safeFallback = (currentLang == 'en') and englishSafeFallback(fallback, tostring(id)) or fallback
  return getLanguageValue('skill.name.' .. tostring(id), currentLang, safeFallback)
end

function lang.getSkillDesc(id, fallback, currentLang)
  currentLang = currentLang or 'ko'
  if not id then
    return (currentLang == 'en') and englishSafeFallback(fallback, '') or fallback
  end
  local safeFallback = (currentLang == 'en') and englishSafeFallback(fallback, '') or fallback
  return getLanguageValue('skill.desc.' .. tostring(id), currentLang, safeFallback)
end

-- =========================================================
-- Quest (퀘스트) translations
-- =========================================================

-- Quest name translations, keyed by quest id string
lang.questNameMap = {
  -- 하 (Easy)
  spin_6_in_one_round        = 'Spin 6 Times in One Round',
  spin_20_total              = 'Spin the Slot Machine 20 Times',
  essence_15_total           = 'Reach 15 Essence',
  same_unit_4                = 'Own 4 of the Same Unit',
  unique_unit_4              = 'Own 4 Different Unit Types',
  absorb_5                   = 'Absorb 5 Times',
  ['3_units_absorbed_once']  = 'Absorb at Least Once into 3 Different Units',
  unit_with_3_imprints       = 'Own a Unit with 3+ Imprints',
  rank_up_to_2               = 'Promote a Unit to 2-Star',
  wave_death_limit_1         = 'Lose 1 or Fewer Units in a Wave',
  win_with_last_unit         = 'Win with Only 1 Unit Remaining',
  absorb_3_unique_symbols    = 'Absorb 3 Different Unit Types into One Unit',
  -- 중 (Normal)
  spin_35_total              = 'Spin the Slot Machine 35 Times',
  normal_units_only_5_waves  = 'Use Only Normal Units for 5 Waves',
  no_absorb_5_waves          = 'Survive 5 Waves Without Absorbing',
  no_nudge_5_waves           = 'Don\'t Use Nudge for 5 Waves',
  advanced_promotion         = 'Promote a Unit Using Only Advanced+ Units',
  no_shop_5_waves            = 'Don\'t Use the Shop for 5 Waves',
  no_item_5_waves            = 'Don\'t Use Items for 5 Waves',
  ranged_units_only          = 'Keep Only Ranged Units',
  win_with_5_or_fewer_units  = 'Win with 5 or Fewer Units',
  clutch_win                 = 'Win a Spin in the Last 2 Seconds Before Battle',
  reach_wave_10_no_3_star    = 'Reach Wave 10 Without Any 3-Star Units',
  -- 상 (Hard)
  spin_60_total              = 'Spin the Slot Machine 60 Times',
  win_with_1_hp              = 'Win a Wave with 1 HP',
  normal_units_only_judgement= 'Clear a Judgment Wave with Only Normal Units',
  win_with_one_4_star        = 'Win a Wave with a Single 4-Star+ Unit',
  win_with_3_or_fewer_units  = 'Win with 3 or Fewer Units',
}

-- Quest status text
lang.ko.quest_status_complete   = '수령'
lang.ko.quest_status_incomplete = '미완료'
lang.ko.quest_status_locked     = '닫힘'
lang.en.quest_status_complete   = 'Claim'
lang.en.quest_status_incomplete = 'Incomplete'
lang.en.quest_status_locked     = 'Locked'

-- Translate a quest name by id.
function lang.getQuestName(id, name, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(name, '') or name end
  local fallback = currentLang == 'en' and (lang.questNameMap[id] or name) or name
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, tostring(id)) end
  return getLanguageValue('quest.name.' .. tostring(id), currentLang, fallback)
end

-- =========================================================
-- Stone (스톤) translations
-- =========================================================

-- Stone English names, keyed by stone key string
lang.stoneNameMap = {
  OriginStone    = 'Origin Stone',
  MileStone      = 'MileStone',
  BlessingStone  = 'Blessing Stone',
}

-- Stone English descriptions, keyed by stone key string
lang.stoneDescMap = {
  OriginStone   = 'Changes unit spawn rates: Normal 60%, Advanced 30%, Rare 8.5%, Legendary 1%, Prism 0.5%',
  MileStone     = 'Changes unit spawn rates: Normal 50%, Advanced 35%, Rare 13.5%, Legendary 1%, Prism 0.5%',
  BlessingStone = 'Changes unit spawn rates: Normal 40%, Advanced 40%, Rare 16.5%, Legendary 3%, Prism 0.5%',
}

-- Translate a stone name by key.
function lang.getStoneName(key, name, currentLang)
  currentLang = currentLang or 'ko'
  if not key then return (currentLang == 'en') and englishSafeFallback(name, '') or name end
  local fallback = currentLang == 'en' and (lang.stoneNameMap[key] or name) or name
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, tostring(key)) end
  return getLanguageValue('stone.name.' .. tostring(key), currentLang, fallback)
end

-- Translate a stone description by key.
function lang.getStoneDesc(key, desc, currentLang)
  currentLang = currentLang or 'ko'
  if not key then return (currentLang == 'en') and englishSafeFallback(desc, '') or desc end
  local fallback = currentLang == 'en' and (lang.stoneDescMap[key] or desc) or desc
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('stone.desc.' .. tostring(key), currentLang, fallback)
end

-- =========================================================
-- Core (코어) translations
-- =========================================================

-- Core English names, keyed by core key string
lang.coreNameMap = {
  LuckyCharm      = 'Lucky Charm',
  Chainshroom     = 'Chainshroom',
  Calmcore        = 'Calmcore',
  Harmoncore      = 'Harmoncore',
  Firstflag       = 'Firstflag',
  Aetherforge     = 'Aetherforge',
  Rushtrail       = 'Rushtrail',
  Revoltail       = 'Revoltail',
  Triggerchest    = 'Triggerchest',
  Fatecore        = 'Fatecore',
  Wishlamp        = 'Wishlamp',
  EchoMirror      = 'Echo Mirror',
  Resonoscope     = 'Resonoscope',
  Prosperfang     = 'Prosperfang',
  MirageGoblet    = 'Mirage Goblet',
  PurusaVerdict   = "Purusa's Verdict",
  ReverseShell    = 'Reverse Shell',
  EntropySpoon    = 'Entropy Spoon',
  OracleSigil     = "Oracle's Sigil",
  StellarBlessing = 'Stellar Blessing',
}

-- Core English descriptions, keyed by core key string
lang.coreDescMap = {
  LuckyCharm      = 'On spin fail, next spin\'s win chance +8%. Max 3 stacks; resets on win.',
  Chainshroom     = 'On 2 consecutive wins, 1 unit from that spin is summoned once more.',
  Calmcore        = 'After 3 consecutive spin failures, the next spin\'s reward is doubled.',
  Harmoncore      = 'After 3 consecutive spin failures, next spin\'s win chance +30%.',
  Firstflag       = 'When the first spin of each round fails, next spin\'s win chance +25%.',
  Aetherforge     = 'All spins\' base win chance +5%.',
  Rushtrail       = 'Each consecutive win increases next spin\'s win chance by +6%. (Max +30%; resets on fail.)',
  Revoltail       = 'Each spin fail increases next spin\'s win chance by +5%. (Max +25%; resets on win.)',
  Triggerchest    = 'At the end of every wave, gain 1 free spin.',
  Fatecore        = 'After 3 consecutive fails, next spin\'s win chance +60%.',
  Wishlamp        = 'On jackpot, next spin has a 10% chance to trigger a chain jackpot.',
  EchoMirror      = 'On each spin, every unit has a 10% chance to be summoned once more.',
  Resonoscope     = 'When 3+ rows match the same symbol, next spin\'s jackpot chance +3%. (Once per wave.)',
  Prosperfang     = 'After 3 consecutive wins, units spawned on the next spin gain +10% stats.',
  MirageGoblet    = 'For 3 spins after a jackpot, the chance of the same symbol appearing consecutively +5%.',
  PurusaVerdict   = 'First spin of each round: win chance +15%, jackpot chance +0.4%.',
  ReverseShell    = 'After 3 consecutive spin failures, the next spin is guaranteed to win.',
  EntropySpoon    = 'On spin fail, 10% chance to automatically re-roll.',
  OracleSigil     = 'Every 6th spin has a jackpot chance of 1%.',
  StellarBlessing = 'On 2 consecutive wins, each unit on the next spin has a 2% chance to appear as a Prism unit.',
}

-- Translate a core name by key.
function lang.getCoreName(key, name, currentLang)
  currentLang = currentLang or 'ko'
  if not key then return (currentLang == 'en') and englishSafeFallback(englishNameFromParentheses(name) or name, 'Core') or name end
  local fallback = currentLang == 'en' and (lang.coreNameMap[key] or englishNameFromParentheses(name) or name) or name
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, tostring(key)) end
  return getLanguageValue('core.name.' .. tostring(key), currentLang, fallback)
end

-- Translate a core description by key.
function lang.getCoreDesc(key, desc, currentLang)
  currentLang = currentLang or 'ko'
  if not key then return (currentLang == 'en') and englishSafeFallback(desc, '') or desc end
  local fallback = currentLang == 'en' and (lang.coreDescMap[key] or desc) or desc
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, '') end
  return getLanguageValue('core.desc.' .. tostring(key), currentLang, fallback)
end

-- Translate the activation condition shown at the bottom of a core card.
function lang.getCoreTrigger(key, triggerText, currentLang)
  currentLang = currentLang or 'ko'
  if not key then return (currentLang == 'en') and englishSafeFallback(triggerText, '') or triggerText end
  local fallback = currentLang == 'en' and englishSafeFallback(triggerText, '') or triggerText
  return getLanguageValue('core.trigger.' .. tostring(key), currentLang, fallback)
end

-- =========================================================
-- Item (아이템) translations
-- =========================================================

-- Item English name table, keyed by item id string
lang.itemNameMap = {
  ['01'] = 'Sturdy Fist',
  ['02'] = 'Sturdy Shield',
  ['03'] = 'First Aid',
  ['04'] = 'Broken Shield',
  ['05'] = "Hunter's Mark",
  ['06'] = 'Frontline Armor',
  ['07'] = 'Dust Cloak',
  ['08'] = 'Cursed Mushroom',
  ['12'] = 'Gate Net',
  ['14'] = 'Oath Helm',
  ['15'] = 'Battle Cry',
  ['16'] = 'Solitary Oath',
  ['31'] = 'Warrior Manual',
  ['32'] = 'Archer Manual',
  ['33'] = 'Spearman Manual',
  ['34'] = 'Mage Manual',
  ['35'] = 'Cavalry Manual',
  ['36'] = 'Duelist Manual',
  ['37'] = 'Shield Manual',
  ['38'] = 'Volley Manual',
}

-- Item effect description functions (English), keyed by item id string.
-- Each function takes (level) and returns the English effect string.
lang.itemEffectFnMap = {
  ['01'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 5, 8, 12 })[level] or 12
    return string.format('All allies basic attack damage +%d%%. (Lv.%d)', pct, level)
  end,
  ['02'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 5, 8, 12 })[level] or 12
    return string.format('All allies max {hp.png} +%d%%. (Lv.%d)', pct, level)
  end,
  ['03'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 10, 16, 22 })[level] or 22
    return string.format('Once per battle, heals one ally at 30%% {hp.png} or less for %d%% max {hp.png}. (Lv.%d)', pct, level)
  end,
  ['04'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 10, 15, 20 })[level] or 20
    return string.format('Once per battle, the first ally hit takes %d%% less damage for 3s. (Lv.%d)', pct, level)
  end,
  ['05'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 8, 12, 16 })[level] or 16
    return string.format('Enemy with the highest max HP takes +%d%% damage. (Lv.%d)', pct, level)
  end,
  ['06'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 7, 10, 13 })[level] or 13
    return string.format('Frontmost ally takes %d%% less damage. (Lv.%d)', pct, level)
  end,
  ['07'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 8, 12, 16 })[level] or 16
    return string.format('Ranged allies take %d%% less damage from ranged enemies. (Lv.%d)', pct, level)
  end,
  ['08'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local pct = ({ 5, 7, 9 })[level] or 9
    return string.format('Once per battle, when there are 6+ enemies, all enemies take %d%% of current {hp.png}. (Lv.%d)', pct, level)
  end,
  ['12'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local count = ({ 1, 2, 3 })[level] or 3
    return string.format('Once per battle, binds %d enemy near the base for 1.5s. (Lv.%d)', count, level)
  end,
  ['14'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local duration = ({ 1.5, 2.0, 2.5 })[level] or 2.5
    return string.format('Once per battle, an ally taking lethal damage survives at 1 {hp.png} and cannot fall for %.1fs. (Lv.%d)',
      duration, level)
  end,
  ['15'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    return string.format('While 5 or more allies are alive, all allies {atk.png} +%d%%. (Lv.%d)',
      ({ 10, 15, 20 })[level], level)
  end,
  ['16'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    return string.format('While 3 or fewer allies are alive, all allies {atk.png} +%d%% and damage taken -%d%%. (Lv.%d)',
      ({ 12, 18, 24 })[level], ({ 6, 9, 12 })[level], level)
  end,
  ['31'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local extra = level >= 3 and ' After first engagement, damage taken -5% for 3s.' or ''
    return string.format('Warriors max {hp.png} +%d%%.%s (Lv.%d)', ({ 6, 12, 18 })[level], extra, level)
  end,
  ['32'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local extra = level >= 3 and ' First 3 basic attacks gain an additional 10% {aspd.png}.' or ''
    return string.format('Archers {aspd.png} +%d%%.%s (Lv.%d)', ({ 5, 10, 15 })[level], extra, level)
  end,
  ['33'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local extra = level >= 3 and ' First attack slows movement by 20% for 1.5s.' or ''
    return string.format('Spearmen {atk.png} +%d%%.%s (Lv.%d)', ({ 6, 12, 18 })[level], extra, level)
  end,
  ['34'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    return string.format('Mages {atk.png} +%d%% and {aspd.png} +%d%%. (Lv.%d)',
      ({ 5, 10, 15 })[level], ({ 4, 8, 12 })[level], level)
  end,
  ['35'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local extra = level >= 3 and ' First attack damage +10%.' or ''
    return string.format('Cavalry max {hp.png} and {atk.png} +%d%%.%s (Lv.%d)', ({ 4, 8, 12 })[level], extra, level)
  end,
  ['36'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 3))
    local extra = level >= 3 and ' Every 3rd consecutive basic attack against the same target deals an additional 40% {atk.png} damage.' or ''
    return string.format('Duelists {atk.png} +%d%%.%s (Lv.%d)', ({ 6, 12, 18 })[level], extra, level)
  end,
  ['37'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 2))
    return string.format('After their first engagement, warriors take %d%% less damage for 6s. (Lv.%d)',
      ({ 10, 18 })[level], level)
  end,
  ['38'] = function(level)
    level = math.max(1, math.min(tonumber(level or 1) or 1, 2))
    return string.format('Every 5th basic attack by each archer deals an additional %d%% {atk.png} damage. (Lv.%d)',
      ({ 45, 75 })[level], level)
  end,
}

-- Translate an item name by id.
function lang.getItemName(id, name, currentLang)
  currentLang = currentLang or 'ko'
  if not id then return (currentLang == 'en') and englishSafeFallback(englishNameFromParentheses(name) or name, '') or name end
  local key = tostring(id)
  local fallback = currentLang == 'en' and (lang.itemNameMap[key] or englishNameFromParentheses(name) or name) or name
  if currentLang == 'en' then fallback = englishSafeFallback(fallback, key) end
  return getLanguageValue('item.name.' .. key, currentLang, fallback)
end

-- Translate an item effect description by id, with level scaling.
function lang.getItemEffect(id, level, effect, currentLang)
  currentLang = currentLang or 'ko'
  if id then
    local key = tostring(id)
    local stoneKey = key:match('^stone_(.+)$')
    if stoneKey then
      return lang.getStoneDesc(stoneKey, effect, currentLang)
    end
    local lvl = math.max(1, tonumber(level or 1) or 1)
    local jsonEffect = getLanguageValue('item.effect.' .. key .. '.' .. tostring(lvl), currentLang, nil)
    if jsonEffect then return jsonEffect end
    local fn = currentLang == 'en' and lang.itemEffectFnMap[key] or nil
    if fn then
      return fn(level or 1)
    end
  end
  if currentLang == 'en' then
    return englishSafeFallback(effect, '')
  end
  return effect
end

-- =========================================================
-- Enemy name translations
-- =========================================================

-- Maps English kind key → clean English display name
lang.enemyNameMap = {
  ['Goblin']          = 'Goblin',
  ['GoblinTheif']     = 'Goblin Thief',   -- misspelling kept for back-compat
  ['GoblinThief']     = 'Goblin Thief',
  ['Orc']             = 'Orc',
  ['Orc Axe Raider']  = 'Orc Axe Raider',
  ['Orc Veteran']     = 'Orc Veteran',
  ['Charge Orc']      = 'Charge Orc',
  ['Orc War Chief']   = 'Orc War Chief',
  ['Wolf']            = 'Wolf',
  ['Goblin Rider']    = 'Goblin Rider',
  ['Warg Orc']        = 'Warg Orc',
  ['Grimwolf Orc']    = 'Grimwolf Orc',
  ['Howl Orc']        = 'Howl Orc',
  ['Orc Berserker']   = 'Orc Berserker',
}

-- Korean display names for enemies (used when language is Korean)
lang.enemyNameKoMap = {
  ['Goblin']          = '고블린',
  ['GoblinTheif']     = '고블린 도적',
  ['GoblinThief']     = '고블린 도적',
  ['Orc']             = '오크',
  ['Orc Axe Raider']  = '오크 습격자',
  ['Orc Veteran']     = '정예 오크',
  ['Charge Orc']      = '돌격 오크',
  ['Orc War Chief']   = '오크 족장',
  ['Wolf']            = '늑대',
  ['Goblin Rider']    = '고블린 라이더',
  ['Warg Orc']        = '워그 오크',
  ['Grimwolf Orc']    = '그림울프 오크',
  ['Howl Orc']        = '하울 오크',
  ['Orc Berserker']   = '오크 광전사',
}

--- Return the localised enemy display name.
--- @param kind   string  English kind key (e.g. 'Orc War Chief')
--- @param nameKo string  Korean name fallback (e.g. e.displayName)
--- @param currentLang string  'ko' or 'en'
function lang.getEnemyName(kind, nameKo, currentLang)
  currentLang = currentLang or 'ko'
  if currentLang == 'en' then
    if kind then
      local direct = getLanguageValue('enemy.name.' .. tostring(kind), currentLang, nil)
      if direct then return direct end
      if lang.enemyNameMap[kind] then return lang.enemyNameMap[kind] end
      local safeKind = englishSafeFallback(kind, nil)
      if safeKind then return safeKind end
    end
    if nameKo then
      local fromJson = getLanguageValue('enemy.name.' .. tostring(nameKo), currentLang, nil)
      if fromJson then return fromJson end
      local translated = lang.translateUnitName(nameKo, currentLang)
      translated = englishSafeFallback(translated, nil)
      if translated then return translated end
    end
    return 'Enemy'
  end
  -- Korean: prefer explicit map, then provided nameKo, then kind
  if kind then
    return getLanguageValue('enemy.name.' .. tostring(kind), currentLang, lang.enemyNameKoMap[kind] or nameKo or kind)
  end
  return nameKo or 'Enemy'
end

loadExternalLanguageTables()

return lang
