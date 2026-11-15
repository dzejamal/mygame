-- TÜM EŞYALAR VE BLOKLAR BURADA. Yeni şey eklemek = ilgili kategorinin altına bir satır yazmak.
--
-- ID KURALI: id = sıra * 100 + kategori kodu.  wood = 101 (1. sıra, kategori 01), herbs = 1001 (10. sıra).
-- Kurucu id'nin son iki hanesini kontrol eder; yanlış yazarsan oyun açılırken hangi satır olduğunu söyler.
-- Aynı id iki kez kullanılırsa da hata verir. Bir id'yi verdikten sonra başka şeye verme.
--
-- Her kategorinin parametreleri (sıralı yazım):
--   directresource(id, isim, renk, etiket [, stack])          01  odun, taş, kömür ...
--   rawore(id, isim, renk, etiket [, stack])                  02  işlenmemiş maden
--   refinedmetal(id, isim, renk, etiket [, stack])            03  işlenmiş maden
--   craftedmaterial(id, isim, renk, etiket [, stack])         04  üretilmiş malzeme
--   axe / pickaxe / shovel / hammer / scissors
--        (id, isim, güç, dayanıklılık, renk, etiket)          05 06 07 08 09  hep tek yığın
--   wateringcan / bucket (id, isim, dayanıklılık, hacim, renk, etiket)   10 11
--   fishingrod(id, isim, dayanıklılık, şans, renk, etiket)    12
--   meleeweapon(id, isim, güç, dayanıklılık, renk, etiket [, {range=, cooldown=, wear=}])   13
--        güç = vuruş başına hasar. range piksel, cooldown saniye, wear = vuruş başına yıpranma
--   seed(id, isim, gün, renk, etiket [, stack])               14  gün = tam büyüme süresi
--   plant(id, isim, renk, etiket [, stack])                   15
--   wall(id, isim, renk, can, alet [, düşen, etiket, stack])  16  elevation katmanı, katı
--   ground(id, isim, katman, renk [, can, alet, düşen, etiket, stack])   17  base/ground, katı değil
--   natural(id, isim, renk, can, alet, düşen [, etiket])      18  ağaç, damar gibi; eşyası olmaz
--
-- İsimli yazım da olur:  pickaxe{ id = 106, name = "stone_pickaxe", strength = 10, ... }
-- Genel (kategorisiz) blok:  block{ id=, name=, layer=, color=, solid=, health=, tool=, drop= }
-- Blok kurucuları (wall, ground) kırılabilir ve kendi eşyasını düşüren bloklar için
-- aynı isimde yerleştirilebilir eşyayı OTOMATİK oluşturur (can yazmazsan blok kırılamaz: dirt).
-- 'alet' = blokları kıracak aletin tipi (pickaxe, axe, shovel, hammer ...), bu tipte alet olmalı.
-- renk: {r, g, b}, her biri 0 ile 1 arasında.
local R = require "registry"
local directresource, rawore, refinedmetal, craftedmaterial = R.directresource, R.rawore, R.refinedmetal, R.craftedmaterial
local axe, pickaxe, shovel, hammer, scissors = R.axe, R.pickaxe, R.shovel, R.hammer, R.scissors
local wateringcan, bucket, fishingrod, meleeweapon = R.wateringcan, R.bucket, R.fishingrod, R.meleeweapon
local seed, plant = R.seed, R.plant
local wall, ground, natural, kit = R.wall, R.ground, R.natural, R.kit

-- ---- 01 doğrudan kaynaklar ---------------------------------------------------------
directresource(101,  "wood",    { 0.35, 0.2, 0.08 },  "wood")
directresource(201,  "stone",   { 0.5, 0.5, 0.5 },    "ston")
directresource(301,  "coal",    { 0.12, 0.12, 0.14 }, "coal")
directresource(401,  "sulfur",  { 0.9, 0.85, 0.15 },  "slfr")
directresource(501,  "lead",    { 0.35, 0.4, 0.5 },   "lead")
directresource(601,  "leather", { 0.6, 0.4, 0.25 },   "lthr")
directresource(701,  "bone",    { 0.93, 0.9, 0.8 },   "bone")
directresource(801,  "feather", { 0.95, 0.95, 0.97 }, "fthr")
directresource(901,  "fiber",   { 0.8, 0.75, 0.5 },   "fibr")
directresource(1001, "herbs",   { 0.3, 0.7, 0.3 },    "herb")

-- ---- 02 işlenmemiş madenler --------------------------------------------------------
rawore(102, "rawiron",      { 0.6, 0.4, 0.35 },   "riro")
rawore(202, "rawcopper",    { 0.8, 0.5, 0.3 },    "rcop")
rawore(302, "rawzinc",      { 0.6, 0.65, 0.7 },   "rzin")
rawore(402, "rawgold",      { 0.85, 0.7, 0.2 },   "rgld")
rawore(502, "rawtitanium",  { 0.55, 0.55, 0.62 }, "rtit")
rawore(602, "rawaluminium", { 0.7, 0.75, 0.8 },   "ralu")

-- ---- 03 işlenmiş madenler ----------------------------------------------------------
refinedmetal(103, "iron",      { 0.75, 0.75, 0.78 }, "iron")
refinedmetal(203, "copper",    { 0.9, 0.55, 0.35 },  "copp")
refinedmetal(303, "zinc",      { 0.7, 0.75, 0.8 },   "zinc")
refinedmetal(403, "gold",      { 1.0, 0.85, 0.2 },   "gold")
refinedmetal(503, "titanium",  { 0.6, 0.62, 0.7 },   "tita")
refinedmetal(603, "aluminium", { 0.85, 0.88, 0.92 }, "alum")
refinedmetal(703, "steel",     { 0.5, 0.55, 0.62 },  "stee")

-- ---- 04 üretilmiş malzemeler -------------------------------------------------------
craftedmaterial(104,  "stick",        { 0.5, 0.35, 0.15 },  "stck")
craftedmaterial(204,  "gunpowder",    { 0.25, 0.25, 0.25 }, "gpwd")
craftedmaterial(304,  "plastic",      { 0.8, 0.85, 0.95 },  "plst")
craftedmaterial(404,  "rubber",       { 0.15, 0.15, 0.15 }, "rubb")
craftedmaterial(504,  "brass",        { 0.8, 0.65, 0.25 },  "bras")
craftedmaterial(604,  "glass",        { 0.75, 0.9, 0.95 },  "glss")
craftedmaterial(704,  "screws",       { 0.6, 0.6, 0.6 },    "scrw")
craftedmaterial(804,  "circuitboard", { 0.1, 0.5, 0.25 },   "crcb")
craftedmaterial(904,  "battery",      { 0.25, 0.35, 0.7 },  "batt")
craftedmaterial(1004, "alcohol",      { 0.85, 0.9, 0.95 },  "alco")
craftedmaterial(1104, "sugar",        { 0.97, 0.97, 0.92 }, "suga")

-- ---- 05-09 kazma aletleri ----------------------------------------------------------
--     id   isim          güç  dayan. renk                 etiket
axe(     105, "stone_axe",     10, 200, { 0.85, 0.5, 0.2 },  "axe")
pickaxe( 106, "stone_pickaxe", 10, 200, { 0.6, 0.7, 0.85 },  "pick")
shovel(  107, "stone_shovel",  10, 200, { 0.9, 0.8, 0.3 },   "shov")

-- ---- 13 yakın dövüş silahları ------------------------------------------------------
--           id   isim          güç(hasar) dayan. renk                  etiket  (range 64, cooldown 0.5, wear 5)
meleeweapon( 113, "stone_sword", 20,        200,   { 0.85, 0.85, 0.95 }, "swrd")

-- ---- 16 duvarlar -------------------------------------------------------------------
--    id   isim          renk              can  alet       düşen  etiket
wall( 116, "stone_wall", { 0.5, 0.5, 0.5 }, 50,  "pickaxe", nil,   "wall")

-- ---- 17 zeminler -------------------------------------------------------------------
--      id   isim     katman    renk                  can  alet      düşen etiket
ground( 117, "grass", "ground", { 0.25, 0.65, 0.25 }, 50,  "shovel", nil,  "gras")
ground( 217, "dirt",  "base",   { 0.55, 0.4, 0.25 })    -- can yok = kırılamaz

-- ---- 18 doğal bloklar --------------------------------------------------------------
--       id   isim    renk                can  alet   düşen
natural( 118, "tree", { 0.35, 0.2, 0.08 }, 50,  "axe", "wood")

-- ---- başlangıç eşyaları (slot 1'den başlayarak) ------------------------------------
kit("stone_pickaxe")
kit("stone_axe")
kit("stone_sword")
kit("stone_shovel")
kit("stone_wall", 16)

R.finish()
