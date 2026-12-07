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
--   ammo(id, isim, renk, etiket [, stack])                    19  mermi, ok
--   rangedweapon(id, isim, hasar, menzil, bekleme, dayanıklılık, mermi, renk, etiket)   20  menzil HÜCRE cinsinden
--   station(id, isim, başlık, renk, can, alet [, etiket])     21  craft istasyonu (blok, E ile açılır)
--   armor(id, isim, canBonusu, renk, etiket)                  22  giyince maksimum can artar
--   food / medical(id, isim, can, renk, etiket [, stack])     23 24
--   electronic / attachment / light / misc(id, isim, renk, etiket [, stack])   25 26 27 28
--
-- TARİF:  recipe(çıkanEşya, istasyon, "malzeme sayı, malzeme sayı" [, verim, süre])
--   istasyon "hand" = envanterden (Tab), ya da bir istasyonun ismi (crafttable, furnace ...); "hand crafttable" = ikisinde de.
--   Tarifler dosyanın sonundaki 'TARİFLER' bölümünde, listede bu sırayla görünür.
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
local ammo, rangedweapon, station, armor = R.ammo, R.rangedweapon, R.station, R.armor
local food, medical = R.food, R.medical
local electronic, attachment, light, misc = R.electronic, R.attachment, R.light, R.misc
local recipe, vein, veinspawn = R.recipe, R.vein, R.veinspawn
local door, chest, campfire, lamp, crop = R.door, R.chest, R.campfire, R.lamp, R.crop
local bed, regrow, block, processor = R.bed, R.regrow, R.block, R.processor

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
directresource(1101, "sand",    { 0.9, 0.82, 0.55 },  "sand")
directresource(1201, "oil",     { 0.1, 0.08, 0.12 },  "oil")
directresource(1301, "wool",    { 0.95, 0.93, 0.88 }, "wool")
directresource(1401, "water",   { 0.3, 0.5, 0.9 },    "watr")
directresource(1501, "rawmeat", { 0.85, 0.35, 0.35 }, "meat")
directresource(1601, "rawfish", { 0.5, 0.65, 0.8 },   "fish")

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
craftedmaterial(1204, "wire",         { 0.85, 0.5, 0.3 },   "wire")
craftedmaterial(1304, "rope",         { 0.75, 0.65, 0.4 },  "rope")
craftedmaterial(1404, "cloth",        { 0.9, 0.9, 0.95 },   "clth")
craftedmaterial(1504, "powercable",   { 0.2, 0.2, 0.25 },   "cabl")

-- ---- 05-09 kazma aletleri ----------------------------------------------------------
--     id   isim          güç  dayan. renk                 etiket
axe(     105, "stone_axe",       10, 200, { 0.85, 0.5, 0.2 },  "axe")
axe(     205, "iron_axe",        15, 200, { 0.85, 0.6, 0.2 },  "axe")
axe(     305, "steel_axe",       22, 350, { 0.7, 0.75, 0.85 }, "axe")
axe(     405, "titanium_axe",    30, 600, { 0.65, 0.7, 0.9 },  "axe")

pickaxe( 106, "stone_pickaxe",   10, 200, { 0.6, 0.7, 0.85 },  "pick")
pickaxe( 206, "iron_pickaxe",    15, 200, { 0.6, 0.8, 0.85 },  "pick")
pickaxe( 306, "steel_pickaxe",   22, 350, { 0.55, 0.7, 0.9 },  "pick")
pickaxe( 406, "titanium_pickaxe", 30, 600, { 0.5, 0.65, 0.95 }, "pick")

shovel(  107, "stone_shovel",    10, 200, { 0.9, 0.8, 0.3 },   "shov")
shovel(  207, "iron_shovel",     15, 200, { 0.9, 0.9, 0.3 },   "shov")
shovel(  307, "steel_shovel",    22, 350, { 0.8, 0.9, 0.5 },   "shov")
shovel(  407, "titanium_shovel", 30, 600, { 0.7, 0.9, 0.6 },   "shov")

hammer(  108, "stone_hammer",    10, 200, { 0.55, 0.55, 0.6 }, "hamr")
hammer(  208, "iron_hammer",     15, 200, { 0.7, 0.7, 0.75 },  "hamr")
hammer(  308, "steel_hammer",    22, 350, { 0.6, 0.65, 0.8 },  "hamr")
hammer(  408, "titanium_hammer", 30, 600, { 0.55, 0.6, 0.85 }, "hamr")

scissors(109, "scissors",        10, 150, { 0.8, 0.8, 0.85 },  "scis")

-- ---- 10-12 sulama kabı, kova, olta ---------------------------------------------------
--           id   isim                   dayan. hacim  renk                  etiket
wateringcan( 110, "simple_wateringcan",   10,   10,  { 0.5, 0.6, 0.75 },   "wcan")
wateringcan( 210, "advanced_wateringcan", 25,   25,  { 0.45, 0.6, 0.85 },  "wcan")
bucket(      111, "bucket",               200,  8,   { 0.6, 0.62, 0.68 },  "bckt")
bucket(      211, "waterbucket",          200,  8,   { 0.3, 0.5, 0.9 },    "wbkt")   -- dolu kova: sağ tıkla yere su koyar
--           id   isim                   dayan. şans(%) renk               etiket
fishingrod(  112, "simple_fishingrod",    100,  30,  { 0.6, 0.45, 0.25 },  "rod")
fishingrod(  212, "advanced_fishingrod",  200,  50,  { 0.5, 0.5, 0.55 },   "rod")

-- ---- 13 yakın dövüş silahları ------------------------------------------------------
--           id   isim            güç(hasar) dayan. renk                  etiket  { range px, cooldown sn, wear }  (varsayılan 64, 0.5, 5)
meleeweapon( 113, "stone_sword",    20,       200,   { 0.85, 0.85, 0.95 }, "swrd")
meleeweapon( 213, "iron_sword",     25,       200,   { 0.85, 0.6, 0.2 },   "swrd")
meleeweapon( 313, "steel_sword",    35,       350,   { 0.7, 0.75, 0.9 },   "swrd")
meleeweapon( 413, "titanium_sword", 50,       600,   { 0.65, 0.7, 0.95 },  "swrd", { cooldown = 0.45, wear = 4 })
meleeweapon( 513, "wood_spear",     16,       150,   { 0.6, 0.45, 0.25 },  "sper", { range = 96, cooldown = 0.7 })
meleeweapon( 613, "iron_spear",     24,       250,   { 0.75, 0.75, 0.8 },  "sper", { range = 96, cooldown = 0.7 })
meleeweapon( 713, "knife",          12,       150,   { 0.8, 0.8, 0.85 },   "knif", { range = 48, cooldown = 0.3, wear = 3 })
meleeweapon( 813, "baseball_bat",   18,       150,   { 0.7, 0.5, 0.3 },    "bat",  { cooldown = 0.6, wear = 4 })

-- ---- 14 tohumlar, 15 bitkiler (ekim sistemi sonra; şimdilik eşya olarak var) ---------
--    id   isim             gün renk                 etiket
seed( 114, "wheat_seed",     3, { 0.85, 0.8, 0.4 },  "wsed")
seed( 214, "carrot_seed",    4, { 0.9, 0.5, 0.2 },   "csed")
seed( 314, "potato_seed",    3, { 0.7, 0.6, 0.35 },  "psed")
seed( 414, "herb_seed",      2, { 0.3, 0.6, 0.3 },   "hsed")
seed( 514, "sugarcane_seed", 2, { 0.7, 0.85, 0.5 },  "ssed")
plant(115, "wheat",     { 0.9, 0.8, 0.3 },  "whet")
plant(215, "carrot",    { 0.95, 0.5, 0.15 }, "crot")
plant(315, "potato",    { 0.75, 0.6, 0.35 }, "ptat")
plant(415, "sugarcane", { 0.6, 0.85, 0.45 }, "scan")

-- EKİM: crop(tohum, bitki, enAz, enÇok). Büyüme süresi tohumun 'gün' değeri = kaç GECE geçmesi gerektiği.
-- Kürekle toprağa sağ tık = farmland olur; elinde tohumla farmland'e sağ tık = ekilir; olgunken sol tık = hasat.
crop("wheat_seed",     "wheat",     2, 4)
crop("carrot_seed",    "carrot",    2, 3)
-- ekim resmi: soldan sağa 4 adet 16x16 büyüme aşaması (1 = yeni ekilmiş, 4 = olgun)
R.cropSprite("carrot_seed", "Assets/Sprites/Carrot.png")
crop("potato_seed",    "potato",    2, 4)
crop("herb_seed",      "herbs",     1, 3)
crop("sugarcane_seed", "sugarcane", 2, 3)

-- ---- 19 mermi ----------------------------------------------------------------------
ammo(119, "arrow_wood",   { 0.6, 0.45, 0.25 }, "awod")
ammo(219, "arrow_iron",   { 0.75, 0.75, 0.8 }, "airn")
ammo(319, "ammo_9mm",     { 0.8, 0.65, 0.25 }, "9mm")
ammo(419, "ammo_magnum",  { 0.85, 0.6, 0.2 },  "mgnm")
ammo(519, "ammo_12mm",    { 0.75, 0.6, 0.25 }, "12mm")
ammo(619, "ammo_shell",   { 0.8, 0.25, 0.2 },  "shel")
ammo(719, "ammo_762",     { 0.7, 0.55, 0.2 },  "762")
ammo(819, "ammo_sniper",  { 0.9, 0.75, 0.3 },  "snpa")

-- ---- 20 yay ve ateşli silahlar (atış sistemi sonra; şimdilik üretilebilir eşya) --------
-- hasar = silahın kendisi, menzil hücre. Mermi hasar vermez.
--            id   isim             hasar menzil bekleme dayan. mermi                          renk                 etiket
rangedweapon(120, "wood_bow",        20,   8,   0.9,  150,  "arrow_wood",                   { 0.6, 0.45, 0.25 }, "wbow")
rangedweapon(220, "reinforced_bow",  30,   10,  0.8,  250,  { "arrow_wood", "arrow_iron" }, { 0.7, 0.55, 0.3 },  "rbow")
rangedweapon(320, "pistol",          30,   10,  0.45, 400,  "ammo_9mm",                     { 0.4, 0.4, 0.45 },  "pist")
rangedweapon(420, "revolver",        40,   11,  0.6,  400,  "ammo_magnum",                  { 0.45, 0.4, 0.4 },  "revl")
rangedweapon(520, "deagle",          50,   12,  0.7,  400,  "ammo_magnum",                  { 0.55, 0.55, 0.6 }, "deag")
rangedweapon(620, "uzi",             10,   8,   0.12, 500,  "ammo_9mm",                     { 0.3, 0.3, 0.35 },  "uzi")
rangedweapon(720, "smg",             12,   9,   0.14, 500,  "ammo_9mm",                     { 0.35, 0.35, 0.4 }, "smg")
rangedweapon(820, "p74",             70,   6,   1.0,  450,  "ammo_shell",                   { 0.45, 0.35, 0.25 }, "p74")
rangedweapon(920, "dkb",             90,   4,   1.0,  450,  "ammo_shell",                   { 0.4, 0.3, 0.2 },   "dkb")
rangedweapon(1020, "m4",             16,   18,  0.1,  600,  "ammo_12mm",                    { 0.25, 0.3, 0.25 }, "m4")
rangedweapon(1120, "akm",            22,   20,  0.13, 600,  "ammo_762",                     { 0.4, 0.3, 0.2 },   "akm")
rangedweapon(1220, "marksmanrifle",  60,   25,  0.8,  600,  "ammo_762",                     { 0.3, 0.35, 0.3 },  "mrk")
rangedweapon(1320, "sniper",         90,   30,  1.5,  700,  "ammo_sniper",                  { 0.2, 0.25, 0.3 },  "snpr")

-- ---- 21 craft istasyonları (blok olarak yere konur, E ile açılır) ----------------------
--       id   isim                başlık                renk                    can alet       etiket
station(121, "crafttable",         "Craft Table",        { 0.6, 0.4, 0.2 },      40, "axe",     "ctbl")
station(221, "furnace",            "Furnace",            { 0.45, 0.45, 0.5 },    80, "pickaxe", "furn")
station(321, "cookingstove",       "Cooking Stove",      { 0.75, 0.3, 0.2 },     60, "pickaxe", "stov")
station(421, "fermentationbarrel", "Fermentation Barrel", { 0.5, 0.3, 0.45 },    40, "axe",     "barl")
station(521, "gunsmithtable",      "Gunsmith Table",     { 0.3, 0.3, 0.38 },     80, "pickaxe", "gnsm")
station(621, "ammosmithtable",     "Ammosmith Table",    { 0.7, 0.55, 0.15 },    80, "pickaxe", "amsm")
station(721, "attachmentbench",    "Attachment Bench",   { 0.25, 0.45, 0.55 },   80, "pickaxe", "atch")
station(821, "electronicsbench",   "Electronics Bench",  { 0.2, 0.55, 0.35 },    80, "pickaxe", "elec")
station(921, "tailoringtable",     "Tailoring Table",    { 0.7, 0.35, 0.6 },     40, "axe",     "tlr")
R.tallSprite("crafttable", "Assets/Sprites/CraftTable.png")   -- 16x32: alt 16 piksel hücreye oturur, üstü yukarı taşar
R.tallSprite("furnace", "Assets/Sprites/Furnace.png")   -- craft table ile aynı mantık (alt 16 hücreye oturur, üstü yukarı taşar, gölgesi var)
R.tallSprite("gunsmithtable", "Assets/Sprites/GunSmithingTable.png")         -- craft table ile aynı mantık (16x32)
R.tallSprite("ammosmithtable", "Assets/Sprites/AmmoSmithingTable.png")       -- craft table ile aynı mantık (16x32)
R.tallSprite("electronicsbench", "Assets/Sprites/ElectronicsBench.png")      -- craft table ile aynı mantık (16x32)
R.tallSprite("attachmentbench", "Assets/Sprites/GunAttachmentBench.png")     -- craft table ile aynı mantık (16x32)

-- İŞLEM İSTASYONLARI: kendi slotları vardır (giriş / yakıt / çıkış), sen uzaktayken de çalışır.
-- processor(istasyon, yakıtEşyası)  yakıt yazmazsan yakıt gerekmez.
-- Tarif kuralı: giriş tek eşya (istediğin sayıda) + istasyonun yakıtı kadar yakıt.
processor("furnace", "coal")
processor("cookingstove", "wood")
processor("fermentationbarrel")

-- ---- 22 zırh setleri (giyme sistemi sonra; canBonusu = maksimum can artışı) -------------
armor(122, "cloth_armor",    10, { 0.85, 0.85, 0.9 },  "cltA")
armor(222, "leather_armor",  25, { 0.6, 0.4, 0.25 },   "lthA")
armor(322, "steel_armor",    45, { 0.5, 0.55, 0.65 },  "steA")
armor(422, "titanium_armor", 60, { 0.6, 0.62, 0.8 },   "titA")

-- ---- 23 yemek, 24 ilaç (yeme/kullanma sistemi sonra; can = yenince dolan can) ----------
--    id   isim          can renk                   etiket
food(123, "cookedmeat",   25, { 0.65, 0.3, 0.15 },   "cmet")
food(223, "bakedpotato",  15, { 0.8, 0.65, 0.3 },    "bpot")
food(323, "stew",         40, { 0.7, 0.4, 0.2 },     "stew")
food(423, "bread",        20, { 0.85, 0.7, 0.4 },    "brd")
food(523, "cookedfish",   20, { 0.75, 0.55, 0.4 },   "cfsh")
food(623, "carrotsoup",   30, { 0.9, 0.55, 0.2 },    "csup")
medical(124, "bandage",   15, { 0.95, 0.95, 0.95 },  "band")
medical(224, "medkit",    50, { 0.9, 0.2, 0.2 },     "mdkt", 8)
medical(324, "herbaltonic", 35, { 0.4, 0.7, 0.4 },   "tonc")

-- ---- 25 elektronik, 26 eklenti, 27 ışık, 28 çeşitli -----------------------------------
electronic(125, "generator",  { 0.35, 0.4, 0.35 }, "gen", 1)
electronic(225, "solarpanel", { 0.15, 0.2, 0.45 }, "sola", 1)
electronic(325, "radio",      { 0.4, 0.35, 0.3 },  "radi", 1)

attachment(126, "lasersight",  { 0.9, 0.2, 0.2 },   "lasr", 4)
attachment(226, "scope",       { 0.3, 0.35, 0.4 },  "scop", 4)
attachment(326, "silencer",    { 0.25, 0.25, 0.3 }, "slnc", 4)
attachment(426, "extendedmag", { 0.45, 0.45, 0.5 }, "xmag", 4)
attachment(526, "grip",        { 0.2, 0.2, 0.2 },   "grip", 4)

light(227, "flashlight",   { 0.95, 0.9, 0.5 },  "flsh", 1)

misc(128, "compass",    { 0.8, 0.3, 0.3 },   "comp", 1)
misc(228, "binoculars", { 0.25, 0.25, 0.3 }, "bino", 1)
misc(328, "lockpick",   { 0.7, 0.7, 0.75 },  "lckp", 8)
misc(428, "backpack",   { 0.5, 0.35, 0.2 },  "bpck", 1)
misc(528, "lock",       { 0.7, 0.6, 0.2 },   "lock", 8)

-- ---- 16 duvarlar -------------------------------------------------------------------
--    id   isim          renk              can  alet       düşen  etiket
wall( 116, "stone_wall", { 0.5, 0.5, 0.5 }, 50,  "pickaxe", nil,   "wall")
wall( 216, "wood_wall",  { 0.5, 0.33, 0.15 }, 40,  "axe",     nil,   "wwal")
wall( 316, "iron_wall",  { 0.72, 0.72, 0.76 }, 160, "pickaxe", nil,   "iwal")
wall( 416, "steel_wall", { 0.48, 0.52, 0.6 }, 300, "pickaxe", nil,   "swal")
wall( 516, "glass_block", { 0.75, 0.9, 0.95 }, 20,  "pickaxe", nil,   "glas")
R.wallSprite("stone_wall", "Assets/Sprites/StoneWall.png")   -- duvar resmi: 4 parça yan yana (tek | sol uç | orta | sağ uç); alt kare hücreye oturur, üst kısım üstteki tile'a taşar ve karakterin üstüne çizilir
-- ---- 17 zeminler -------------------------------------------------------------------
--      id   isim     katman    renk                  can  alet      düşen etiket
ground( 117, "grass", "ground", { 0.25, 0.65, 0.25 }, 50,  "shovel", nil,  "gras")
ground( 217, "dirt",  "base",   { 0.55, 0.4, 0.25 })    -- can yok = kırılamaz
R.tileset("dirt", "Assets/Sprites/Dirt.png")   -- toprak artık resimle çizilir (Grass ile aynı 4x4 düzen); suya komşu olanlar Dirt-Water.png ile çizilir
R.tileset("grass", "Assets/Sprites/Grass.png")   -- grass artık resimle çizilir (komşulara göre köşe/kenar seçilir)
ground( 417, "farmland", "ground", { 0.38, 0.25, 0.14 })   -- kürekle sürülmüş toprak (tohum buraya ekilir)
R.tileset("farmland", "Assets/Sprites/FarmingGround.png")   -- Grass ile aynı 4x4 düzen: komşulara göre köşe/kenar seçilir
ground( 517, "wooden_floor", "floor", { 0.55, 0.42, 0.25 }, 30, "axe", nil, "wflr")   -- ahşap zemin: floor katmanı (çimenin ÜSTÜNDE, duvarın ALTINDA); sağ tıkla serilir, balta ile kırılır; altındaki çimen bozulmaz
R.tileset("wooden_floor", "Assets/Sprites/WoodenFloor.png")   -- Grass ile aynı 4x4 düzen (16 tile): komşulara göre köşe/kenar seçilir
ground( 317, "sand_ground", "ground", { 0.9, 0.82, 0.55 }, 30, "shovel", "sand", "sand")   -- kırılınca sand düşer

-- ---- 18 doğal bloklar --------------------------------------------------------------
--       id   isim    renk                can  alet   düşen
natural{ id = 118, name = "tree", color = { 0.35, 0.2, 0.08 }, health = 50, tool = "axe", drop = "wood", placeable = true }   -- tree eşyası da var, yere konabilir
R.sprite("tree", "Assets/Sprites/TreeBottom.png", "Assets/Sprites/TreeTop.png", "Assets/Sprites/TreeTopFall.png")
R.shadow("tree", 2.4, 1.2, 0.45, 0.2)   -- gövdeyi ortalar, yanlara taşar; (genişlik, yükseklik: tile, koyuluk, aşağı kayma: tile)

-- İŞLEVLİ BLOKLAR: door/chest(id, isim, renk, can, alet, etiket [, stack]); campfire/lamp(... , stack, ışıkYarıçapı)
door(628,     "door",         { 0.55, 0.38, 0.2 },  40, "axe", "door", 16)
chest(728,    "chest",        { 0.6, 0.4, 0.15 },   50, "axe", "chst", 16)
R.tallSprite("chest", "Assets/Sprites/Chest.png")   -- 16x32: alt 16 piksel hücreye oturur, üstü yukarı taşar (craft table ile aynı mantık)
campfire(828, "campfire",     { 0.9, 0.5, 0.15 },   20, "shovel", "camp", 16, 170)
bed(928,      "bed",          { 0.75, 0.3, 0.3 },   30, "axe", "bed", 4)   -- sağ tık: yeniden doğma noktası; gece uyuyunca sabah olur
-- göl: suya sağ tık = su iç, elinde kova varsa su doldurur. Üstünden geçilir (solid değil), kırılamaz.
-- mezar: oyuncu ölünce eşyaları burada kalır. Kırılamaz, üstünden geçilir. Sahibi sol tıklayınca eşyalar aynı slotlara döner.
block { id = 90002, name = "grave", layer = "elevation", color = { 0.5, 0.5, 0.55 }, solid = false }
-- su (zemin katmanı, dirtin üstünde): Water.png, Grass ile aynı 4x4 düzen. Üstünden geçilir.
-- Boş kovayla sağ tık = suyu alır (yerdeki su gider), dolu kovayla sağ tık = yere su koyar.
block { id = 90003, name = "waterpool", layer = "ground", color = { 0.2, 0.4, 0.8 }, solid = false }
R.tileset("waterpool", "Assets/Sprites/Water.png")
block { id = 90001, name = "lake", layer = "elevation", color = { 0.2, 0.4, 0.8 }, solid = false }
lamp(127,     "electriclamp", { 1.0, 0.95, 0.6 },   30, "pickaxe", "lamp", 8, 230)
lamp(327,     "lantern",      { 0.95, 0.75, 0.3 },  20, "pickaxe", "lntr", 4, 150)
lamp(427,     "streetlamp",   { 0.8, 0.8, 0.5 },    40, "pickaxe", "stlp", 4, 280)
R.tallSprite("streetlamp", "Assets/Sprites/StreetLamp.png")   -- 16x48: alt 16 piksel hücreye oturur, üst 32 yukarı taşar (chest ile aynı mantık: karakter üst kısım içinden geçer, yaprak arkası gibi çizilir)

-- YENİDEN DOĞMA: regrow(blok, saniye)   kırılınca o kadar sonra aynı yerde tekrar çıkar
regrow("tree", 600)

-- MADEN DAMARLARI: vein(id, isim, renk, can, alet, düşen, kademe, enAz, enÇok, etiket)
-- kademe: 1 taş alet, 2 demir, 3 çelik, 4 titanyum. Yetersiz/yanlış alet hiç hasar vermez.
vein( 218, "coal_vein",      { 0.15, 0.15, 0.17 }, 60,  "pickaxe", "coal",         1, 2, 3, "KOM")
vein( 318, "iron_vein",      { 0.62, 0.45, 0.38 }, 80,  "pickaxe", "rawiron",      1, 1, 2, "DMR")
vein( 418, "copper_vein",    { 0.80, 0.45, 0.20 }, 80,  "pickaxe", "rawcopper",    1, 1, 2, "BKR")
vein( 518, "zinc_vein",      { 0.60, 0.68, 0.75 }, 80,  "pickaxe", "rawzinc",      1, 1, 2, "CNK")
vein( 618, "sulfur_vein",    { 0.85, 0.80, 0.20 }, 70,  "pickaxe", "sulfur",       1, 1, 2, "KKT")
vein( 718, "lead_vein",      { 0.35, 0.38, 0.50 }, 90,  "pickaxe", "lead",         1, 1, 2, "KRG")
vein( 818, "gold_vein",      { 0.95, 0.80, 0.15 }, 110, "pickaxe", "rawgold",      2, 1, 1, "ALT")
vein( 918, "aluminium_vein", { 0.78, 0.82, 0.86 }, 110, "pickaxe", "rawaluminium", 2, 1, 2, "ALM")
vein(1018, "titanium_vein",  { 0.55, 0.60, 0.70 }, 160, "pickaxe", "rawtitanium",  3, 1, 1, "TTN")
vein(1118, "oil_seep",       { 0.08, 0.08, 0.10 }, 70,  "shovel",  "oil",          1, 1, 2, "PTR")
vein(1218, "rock",           { 0.58, 0.58, 0.6 },  40,  "pickaxe", "stone",        1, 2, 3, "rock")
vein(1318, "bush",           { 0.25, 0.5, 0.2 },   15,  "axe",     "fiber",        1, 2, 3, "bush")

-- DAĞILIM: veinspawn(damar, enAzMesafe, enÇokMesafe, küme, enAzBoyut, enÇokBoyut)  (mesafe: doğma noktasından hücre)
regrow("coal_vein", 900)
regrow("iron_vein", 900)
regrow("copper_vein", 900)
regrow("zinc_vein", 900)
regrow("sulfur_vein", 900)
regrow("lead_vein", 900)
regrow("gold_vein", 1500)
regrow("aluminium_vein", 1500)
regrow("titanium_vein", 1800)
regrow("oil_seep", 1200)
regrow("rock", 600)
regrow("bush", 300)
veinspawn("coal_vein",      6, 60, 30, 3, 6)
veinspawn("iron_vein",     10, 60, 22, 3, 6)
veinspawn("copper_vein",   15, 60, 14, 3, 5)
veinspawn("zinc_vein",     15, 60, 12, 3, 5)
veinspawn("sulfur_vein",   18, 60, 12, 3, 5)
veinspawn("lead_vein",     18, 60, 12, 3, 5)
veinspawn("gold_vein",     28, 70, 10, 2, 4)
veinspawn("aluminium_vein",28, 70, 10, 2, 4)
veinspawn("titanium_vein", 38, 90,  8, 2, 3)
veinspawn("oil_seep",      32, 90,  6, 2, 4)
veinspawn("rock",           3, 90, 45, 2, 4)
veinspawn("bush",           3, 90, 55, 2, 5)

-- ---- başlangıç eşyaları (slot 1'den başlayarak) ------------------------------------
kit("titanium_pickaxe")
kit("titanium_axe")
kit("titanium_sword")
kit("titanium_shovel")
kit("titanium_hammer")
kit("carrot_seed", 16, 6)
kit("stone_wall", 16)
kit("grass", 64, 8)
kit("tree", 16, 7)          -- ağaç koyma denemesi için

-- ====================================================================================
-- TARİFLER
--   recipe(çıkanEşya, istasyon, "malzeme sayı, malzeme sayı" [, verim, süre(sn)])
-- ====================================================================================

-- ---- envanterden (Tab) yapılanlar ----------------------------------------------------
recipe("crafttable",   "hand",           "wood 6",   1, 3)
recipe("stick",        "hand crafttable", "wood 1",  4, 1)
recipe("rope",         "hand crafttable", "fiber 3", 1, 1)
recipe("wooden_floor", "hand crafttable", "wood 2",  2, 1)   -- 2 tahta -> 2 ahşap zemin

-- ---- Craft Table: parçalar ----------------------------------------------------------
recipe("gunpowder",    "crafttable", "sulfur 2, coal 1",     1, 2)
recipe("plastic",      "crafttable", "oil 1",                1, 2)
recipe("rubber",       "crafttable", "oil 2",                1, 2)
recipe("screws",       "crafttable", "iron 1",               4, 1.5)
recipe("wire",         "crafttable", "copper 1",             2, 1.5)
recipe("circuitboard", "crafttable", "copper 2, plastic 1",  1, 3)
recipe("battery",      "crafttable", "copper 2, zinc 1",     1, 3)
recipe("sugar",        "crafttable", "sugarcane 1",          2, 1.5)
recipe("brass",        "crafttable", "copper 1, zinc 1",     1, 3)   -- iki giriş gerektirdiği için furnace'ta değil
recipe("cloth",        "crafttable", "wool 2",               1, 2)
recipe("powercable",   "crafttable", "wire 2, rubber 1",     4, 2)

-- ---- Craft Table: aletler (stick 2 + malzeme 3) --------------------------------------
recipe("stone_axe",        "crafttable", "stick 2, stone 3",    1, 3)
recipe("stone_pickaxe",    "crafttable", "stick 2, stone 3",    1, 3)
recipe("stone_shovel",     "crafttable", "stick 2, stone 3",    1, 3)
recipe("stone_hammer",     "crafttable", "stick 2, stone 3",    1, 3)
recipe("iron_axe",         "crafttable", "stick 2, iron 3",     1, 3)
recipe("iron_pickaxe",     "crafttable", "stick 2, iron 3",     1, 3)
recipe("iron_shovel",      "crafttable", "stick 2, iron 3",     1, 3)
recipe("iron_hammer",      "crafttable", "stick 2, iron 3",     1, 3)
recipe("steel_axe",        "crafttable", "stick 2, steel 3",    1, 4)
recipe("steel_pickaxe",    "crafttable", "stick 2, steel 3",    1, 4)
recipe("steel_shovel",     "crafttable", "stick 2, steel 3",    1, 4)
recipe("steel_hammer",     "crafttable", "stick 2, steel 3",    1, 4)
recipe("titanium_axe",     "crafttable", "stick 2, titanium 3", 1, 5)
recipe("titanium_pickaxe", "crafttable", "stick 2, titanium 3", 1, 5)
recipe("titanium_shovel",  "crafttable", "stick 2, titanium 3", 1, 5)
recipe("titanium_hammer",  "crafttable", "stick 2, titanium 3", 1, 5)
recipe("scissors",         "crafttable", "iron 2",              1, 3)
recipe("bucket",           "crafttable", "iron 3",              1, 3)
recipe("simple_wateringcan",   "crafttable", "iron 3",          1, 3)
recipe("advanced_wateringcan", "crafttable", "steel 3",         1, 4)
recipe("simple_fishingrod",    "crafttable", "wood 3, fiber 2", 1, 3)
recipe("advanced_fishingrod",  "crafttable", "wood 3, iron 2",  1, 4)
recipe("lockpick",         "crafttable", "iron 1, screws 1",    1, 2)

-- ---- Craft Table: yakın dövüş ------------------------------------------------------
recipe("baseball_bat",   "crafttable", "wood 4",             1, 2)
recipe("knife",          "crafttable", "iron 2",             1, 2)
recipe("wood_spear",     "crafttable", "wood 3, stick 2",    1, 3)
recipe("iron_spear",     "crafttable", "wood 2, iron 3",     1, 3)
recipe("stone_sword",    "crafttable", "stick 2, stone 3",   1, 3)
recipe("iron_sword",     "crafttable", "stick 2, iron 3",    1, 3)
recipe("steel_sword",    "crafttable", "stick 2, steel 3",   1, 4)
recipe("titanium_sword", "crafttable", "stick 2, titanium 3", 1, 5)

-- ---- Craft Table: blok ve yapı ------------------------------------------------------
recipe("wood_wall",   "crafttable", "wood 2",   1, 1.5)
recipe("stone_wall",  "crafttable", "stone 2",  1, 1.5)
recipe("iron_wall",   "crafttable", "iron 3",   1, 2)
recipe("steel_wall",  "crafttable", "steel 3",  1, 3)
recipe("glass_block", "crafttable", "glass 2",  1, 2)
recipe("door",        "crafttable", "wood 3, screws 2", 1, 2)
recipe("bed",         "crafttable", "wood 4, cloth 3", 1, 3)
recipe("chest",       "crafttable", "wood 6, screws 2", 1, 3)
recipe("lock",        "crafttable", "iron 2, screws 2", 1, 2)
recipe("campfire",    "crafttable", "wood 4, stone 3",  1, 2)

-- ---- Craft Table: ışık, ilaç ---------------------------------------------------------
recipe("lantern",     "crafttable", "glass 1, iron 1, oil 1",  1, 2)
recipe("streetlamp",  "crafttable", "iron 3, glass 2, wire 1", 1, 3)
recipe("compass",     "crafttable", "iron 1, glass 1",         1, 2)
recipe("bandage",     "crafttable", "cloth 1, herbs 1",        1, 1.5)
recipe("medkit",      "crafttable", "bandage 2, alcohol 1, plastic 1", 1, 3)

-- ---- Craft Table: istasyonların kendisi ------------------------------------------------
recipe("furnace",             "crafttable", "stone 10, coal 2",           1, 5)
recipe("cookingstove",        "crafttable", "stone 6, iron 2",            1, 5)
recipe("fermentationbarrel",  "crafttable", "wood 6, iron 2",             1, 5)
recipe("gunsmithtable",       "crafttable", "steel 8, wood 4, screws 4",  1, 6)
recipe("ammosmithtable",      "crafttable", "steel 4, wood 4, screws 4",  1, 6)
recipe("attachmentbench",     "crafttable", "steel 5, aluminium 3, circuitboard 1", 1, 6)
recipe("electronicsbench",    "crafttable", "steel 6, copper 4, circuitboard 2",    1, 6)
recipe("tailoringtable",      "crafttable", "wood 5, cloth 4, screws 3",  1, 5)

-- ---- Furnace: eritme. Tarif = tek giriş + kömür; furnace'ın KENDİ giriş / yakıt / çıkış slotlarında pişer ----
recipe("iron",      "furnace", "rawiron 1, coal 1",       1, 4)
recipe("copper",    "furnace", "rawcopper 1, coal 1",     1, 4)
recipe("zinc",      "furnace", "rawzinc 1, coal 1",       1, 4)
recipe("gold",      "furnace", "rawgold 1, coal 1",       1, 5)
recipe("aluminium", "furnace", "rawaluminium 1, coal 1",  1, 5)
recipe("titanium",  "furnace", "rawtitanium 1, coal 2",   1, 8)
recipe("steel",     "furnace", "iron 1, coal 1",          1, 8)
recipe("glass",     "furnace", "sand 1, coal 1",          1, 3)

-- ---- Cooking Stove: yemek. Yakıt = odun (wood). Tek giriş eşyası, sayısı istediğin kadar ----------------
recipe("cookedmeat",    "cookingstove", "rawmeat 1, wood 1",     1, 6)
recipe("cookedfish",    "cookingstove", "rawfish 1, wood 1",     1, 6)
recipe("bakedpotato",   "cookingstove", "potato 1, wood 1",      1, 5)
recipe("bread",         "cookingstove", "wheat 3, wood 1",       1, 8)
recipe("carrotsoup",    "cookingstove", "carrot 3, wood 1",      1, 10)
recipe("stew",          "cookingstove", "cookedmeat 2, wood 2",  1, 12)   -- et güveç: önce eti pişir

-- ---- Fermentation Barrel: yakıt gerekmez, yavaş çalışır ---------------------------------------------
recipe("alcohol",    "fermentationbarrel", "sugar 2",     1, 20)
recipe("herbaltonic", "fermentationbarrel", "herbs 3",    1, 25)

-- ---- Gunsmith Table: silahlar ---------------------------------------------------------------
recipe("wood_bow",       "gunsmithtable", "wood 5, fiber 4",                            1, 4)
recipe("reinforced_bow", "gunsmithtable", "wood 4, steel 4, fiber 4",                   1, 5)
recipe("pistol",         "gunsmithtable", "aluminium 6, steel 5, rubber 3, screws 4",   1, 6)
recipe("revolver",       "gunsmithtable", "steel 10, aluminium 5, rubber 3, screws 4",  1, 6)
recipe("deagle",         "gunsmithtable", "aluminium 8, steel 8, rubber 3, screws 5",   1, 7)
recipe("uzi",            "gunsmithtable", "aluminium 8, steel 6, plastic 5, rubber 4, screws 6",  1, 7)
recipe("smg",            "gunsmithtable", "aluminium 10, steel 6, plastic 5, rubber 4, screws 6", 1, 7)
recipe("p74",            "gunsmithtable", "steel 12, wood 6, rubber 3, screws 5",       1, 7)
recipe("dkb",            "gunsmithtable", "steel 8, wood 4, rubber 2, screws 4",        1, 6)
recipe("m4",             "gunsmithtable", "aluminium 12, steel 12, plastic 6, rubber 4, screws 8", 1, 8)
recipe("akm",            "gunsmithtable", "steel 15, aluminium 8, wood 4, rubber 3, screws 8",     1, 8)
recipe("marksmanrifle",  "gunsmithtable", "steel 14, titanium 4, aluminium 10, wood 4, screws 8",  1, 8)
recipe("sniper",         "gunsmithtable", "steel 18, titanium 6, aluminium 8, rubber 3, screws 10, gold 2", 1, 8)

-- ---- Ammosmith Table: mermiler (bir tarif birkaç mermi verir) -----------------------------
recipe("arrow_wood",  "ammosmithtable", "stick 2, feather 1",                         5, 2)
recipe("arrow_iron",  "ammosmithtable", "stick 1, iron 1, feather 1",                 5, 2)
recipe("ammo_9mm",    "ammosmithtable", "brass 1, gunpowder 1, lead 1",               5, 2)
recipe("ammo_magnum", "ammosmithtable", "brass 1, gunpowder 2, lead 1",               3, 2)
recipe("ammo_12mm",   "ammosmithtable", "brass 1, gunpowder 1, lead 2",               5, 2)
recipe("ammo_shell",  "ammosmithtable", "brass 1, gunpowder 2, lead 2",               3, 2)
recipe("ammo_762",    "ammosmithtable", "brass 1, gunpowder 2, lead 1, iron 1",       5, 3)
recipe("ammo_sniper", "ammosmithtable", "brass 1, gunpowder 3, lead 2, steel 1",      3, 3)

-- ---- Attachment Bench: silah eklentileri -----------------------------------------------------
recipe("lasersight",  "attachmentbench", "aluminium 1, battery 1, circuitboard 1", 1, 3)
recipe("scope",       "attachmentbench", "glass 2, aluminium 2, screws 2",         1, 3)
recipe("silencer",    "attachmentbench", "steel 2, rubber 2",                      1, 3)
recipe("extendedmag", "attachmentbench", "steel 3, screws 3",                      1, 3)
recipe("grip",        "attachmentbench", "rubber 3, screws 2",                     1, 3)

-- ---- Electronics Bench -------------------------------------------------------------------------
recipe("generator",    "electronicsbench", "steel 5, copper 4, oil 3",              1, 6)
recipe("solarpanel",   "electronicsbench", "glass 3, copper 3, circuitboard 1",     1, 5)
recipe("radio",        "electronicsbench", "circuitboard 2, battery 1, aluminium 2", 1, 5)
recipe("electriclamp", "electronicsbench", "aluminium 2, glass 1, wire 1, battery 1", 1, 4)
recipe("flashlight",   "electronicsbench", "aluminium 1, battery 1, glass 1",       1, 3)
recipe("binoculars",   "electronicsbench", "plastic 2, glass 2, aluminium 1",       1, 4)

-- ---- Tailoring Table: zırh, çanta ----------------------------------------------------------------
recipe("cloth_armor",    "tailoringtable", "cloth 4, rope 1",                1, 4)
recipe("leather_armor",  "tailoringtable", "leather 5, rope 2",              1, 5)
recipe("steel_armor",    "tailoringtable", "steel 6, leather 3, screws 2",   1, 6)
recipe("titanium_armor", "tailoringtable", "titanium 5, leather 3, screws 2", 1, 7)
recipe("backpack",       "tailoringtable", "leather 4, rope 2",              1, 4)

R.finish()
