extends Node
## Enemy Beyond - the campaign: time on the globe, money, trust of the
## sponsors, research, the base and the missions the radar finds.
## Kept in user://campaign.cfg. In co-op the host's campaign is the one that counts.

signal changed
signal mission_found(m: Dictionary)
signal flight_found(f: Dictionary)
signal research_done(id: String)
signal report(text: String)
signal craft_arrived(c: Dictionary)
signal craft_ambushed(c: Dictionary)

const START_YEAR := 1990      # (Konečný soud: 23. dubna 1990 - the next day Projekt X goes to war)
const BASE_LAT := 49.6      # the base: somewhere in the Bohemian-Moravian highlands
const BASE_LON := 15.6

# ---- where the base is (0.69: the host picks the place of the first base) --------------------------------
## The political blocs of 1990 on the globe: name, what being there gives (shown when picking the place)
## and the effect (multipliers; missing = 1). Only campaign-level bonuses - nothing about the aliens.
const BLOCS := {
	"na": {"name": "Severní Amerika", "who": "USA a Kanada", "bonus": "Bohatí spojenci: o 25 % víc peněz na začátku.", "fx": {"credits": 1.25},
		"color": Color(0.30, 0.55, 0.95)},
	"latam": {"name": "Latinská Amerika", "who": "Mexiko, Střední a Jižní Amerika", "bonus": "Levný provoz: údržba základny o 25 % levnější.", "fx": {"upkeep": 0.75},
		"color": Color(0.35, 0.80, 0.40)},
	"west": {"name": "Západní Evropa", "who": "státy NATO a neutrální Západ", "bonus": "Univerzity a laboratoře: výzkum o 15 % rychlejší.", "fx": {"research": 1.15},
		"color": Color(0.40, 0.75, 1.00)},
	"east": {"name": "Východní blok", "who": "Varšavská smlouva v rozpadu (ČSSR, Polsko, NDR…)", "bonus": "Armádní sklady: navíc 6 zásobníků do pušky, 4 granáty, 2 kouřové granáty a 2 vesty.",
		"armory": {"rifle_clip": 6, "grenade": 4, "smoke_grenade": 2, "vesta": 2}, "fx": {}, "color": Color(0.95, 0.75, 0.30)},
	"ussr": {"name": "Sovětský svaz", "who": "SSSR od Pobaltí po Kamčatku", "bonus": "Těžký průmysl: dílna vyrábí o 20 % rychleji.", "fx": {"workshop": 1.2},
		"color": Color(0.90, 0.30, 0.25)},
	"me": {"name": "Blízký východ", "who": "Turecko, Egypt, Arábie, Írán", "bonus": "Ropné peníze: státy posílají měsíčně o 15 % víc.", "fx": {"funding": 1.15},
		"color": Color(0.85, 0.60, 0.85)},
	"africa": {"name": "Afrika", "who": "Afrika od Maghrebu po Kapsko", "bonus": "Levná výstavba: budovy o 25 % levnější.", "fx": {"build_cost": 0.75},
		"color": Color(0.80, 0.55, 0.30)},
	"asia": {"name": "Čína a jižní Asie", "who": "Čína, Mongolsko, Indie, jihovýchodní Asie", "bonus": "Spousta rukou: budovy se staví o 25 % rychleji.", "fx": {"build_time": 0.75},
		"color": Color(0.95, 0.45, 0.55)},
	"pacific": {"name": "Japonsko a Oceánie", "who": "Japonsko, Austrálie, Nový Zéland", "bonus": "Elektronika: radar o 40 % levnější, UFO a hlášení vydrží na radaru o 15 % déle.",
		"fx": {"radar_cost": 0.6, "radar": 1.15}, "color": Color(0.40, 0.90, 0.85)},
}
const BLOC_ORDER := ["na", "latam", "west", "east", "ussr", "me", "africa", "asia", "pacific"]

func base_lat() -> float:
	return float(data.get("base_lat", BASE_LAT))

func base_lon() -> float:
	return float(data.get("base_lon", BASE_LON))

## Old saves (and the quick missions) keep the base in the Vysočina = the Eastern bloc.
func base_bloc() -> String:
	return String(data.get("bloc", "east"))

func base_place() -> String:
	return String(data.get("base_place", "Vysočina"))

## A bonus of the bloc the base stands in (1.0 = none).
func bloc_k(key: String) -> float:
	return float(BLOCS.get(base_bloc(), {}).get("fx", {}).get(key, 1.0))

## Is the host still to pick the place of the first base?
func base_picking() -> bool:
	return bool(data.get("base_pick", false))

static func _lat_at(pts: Array, lon: float) -> float:
	# a border given as [lon, lat] points (lon rising): the lat on it at this lon
	for i in pts.size() - 1:
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		if lon >= float(a[0]) and lon <= float(b[0]):
			return lerpf(float(a[1]), float(b[1]), (lon - float(a[0])) / maxf(0.001, float(b[0]) - float(a[0])))
	return float(pts[-1][1]) if lon > float(pts[-1][0]) else float(pts[0][1])

## The USSR's southern border in Asia (south of it: Iran, Afghanistan, China, Mongolia).
const USSR_SOUTH := [[46.0, 38.8], [53.0, 37.3], [57.0, 38.0], [61.0, 36.0], [62.5, 35.3], [66.0, 37.3], [70.0, 37.1], [73.0, 37.2],
	[74.5, 38.5], [75.0, 40.5], [80.0, 42.5], [82.0, 45.0], [87.0, 49.2], [90.0, 50.5], [95.0, 50.0], [100.0, 51.5], [105.0, 50.5],
	[110.0, 49.7], [115.0, 49.8], [117.0, 49.6], [120.0, 52.5], [125.0, 53.3], [128.0, 49.5], [131.0, 47.8], [131.5, 43.0], [134.0, 42.0]]

## Which bloc of 1990 this place on the globe belongs to ("" = sea or nobody's).
## (0.7x Radarová stanice) a station saved: reports in that bloc last longer for 30 days; lost or
## left alone: a blind spot - they vanish sooner. Only the mission's expiry (what the radar sees).
const RADAR_AREA_DAYS := 30.0
func _radar_area(lat: float, lon: float, good: bool) -> void:
	var b := bloc_at(lat, lon)
	var areas: Dictionary = data.get("radar_areas", {})
	areas[b] = {"good": good, "until": float(data["day"]) + RADAR_AREA_DAYS}
	data["radar_areas"] = areas
	var nm: String = String(BLOCS.get(b, {}).get("name", b))
	_log(("Radarová stanice (%s) znovu běží: hlášení z oblasti %s vydrží 30 dní déle." if good else "Radarová stanice (%s) je slepá: v oblasti %s bude 30 dní slepá skvrna.") % [nearest_place(lat, lon), nm])

func radar_cover(lat: float, lon: float) -> float:
	var a: Dictionary = data.get("radar_areas", {}).get(bloc_at(lat, lon), {})
	if a.is_empty() or float(a["until"]) < float(data.get("day", 0.0)):
		return 1.0
	return 1.3 if a["good"] else 0.6

static func bloc_at(lat: float, lon: float) -> String:
	lon = fposmod(lon + 180.0, 360.0) - 180.0
	# islands and corners first
	if lat >= 63.0 and lat <= 67.0 and lon >= -25.0 and lon <= -13.0:
		return "west"                       # Iceland
	if lat >= 18.0 and lat <= 23.0 and lon >= -161.0 and lon <= -154.0:
		return "na"                         # Hawaii
	if (lat > 55.0 and lon > 168.0) or (lat > 60.0 and lon < -168.5):
		return "ussr"                       # Chukotka
	if lat >= 24.0 and lat <= 45.6 and lon >= 122.9 and lon <= 146.0 and not (lat > 33.0 and lon < 129.5):
		return "pacific"                    # Japan (not Korea)
	if lat >= 46.0 and lon >= 141.0 and lon <= 160.0 and lat <= 62.0:
		return "ussr"                       # Sakhalin, the Kurils, Kamchatka
	# the Americas
	if lon >= -170.0 and lon <= -25.0:
		if lat > 58.0 and lon > -75.0 and lon < -10.0:
			return "na"                     # Greenland
		if lat >= 32.0 and lon < -50.0:
			return "na"
		if lat >= 25.0 and lon > -106.0 and lon < -79.0 and not (lon < -97.0 and lat < 29.5):
			return "na"                     # Texas, the Gulf coast, Florida
		return "latam" if lon < -30.0 else ""
	# Europe, the Middle East, Africa
	if lon >= -25.0 and lon < 46.0:
		if lat >= 35.0 and lat <= 36.0 and lon >= 32.0 and lon <= 35.0:
			return "me"                     # Cyprus
		if lat >= 34.8 and lat <= 35.8 and lon >= 23.0 and lon <= 26.5:
			return "west"                   # Crete
		if lat >= 36.0:
			# the Soviet Union: the Baltics, Belarus, Ukraine, Moldova, the Caucasus
			if lat >= 60.0 and lon > 30.0:
				return "ussr"
			if lat >= 54.3 and lat < 60.0 and lon > 20.5:
				return "ussr"
			if lat >= 48.3 and lat < 54.3 and lon > 23.8:
				return "ussr"
			if lat >= 45.2 and lat < 48.3 and lon > 28.2:
				return "ussr"
			if lat > 46.0 and lon > 33.0:
				return "ussr"               # (Crimea, the Don)
			if lat > 41.3 and lon >= 40.0:
				return "ussr"               # Georgia, Armenia, Azerbaijan, the Caspian
			# Turkey (and the Middle East) south of the Black Sea
			if lat <= 42.0 and lon > 26.0:
				return "me"
			# the Iron Curtain
			if lat >= 50.3 and lat < 54.8 and lon > 10.8 and lon <= 23.8:
				return "east"               # GDR, Poland
			if lat >= 48.6 and lat < 50.3 and lon > 12.5 + (50.3 - lat) * 0.8:
				return "east"               # ČSSR
			if lat >= 45.5 and lat < 48.6 and lon > 16.8:
				return "east"               # Hungary, Romania
			if lat >= 45.5 and lat < 46.4 and lon > 13.6:
				return "east"               # Slovenia
			if lat < 45.5 and lat >= 41.7 and lon > 13.6 + (45.5 - lat) * 1.55:
				return "east"               # Yugoslavia, Bulgaria, Romania's south
			if lat >= 39.6 and lat < 41.7 and lon >= 19.3 and lon < 21.0:
				return "east"               # Albania
			return "west"
		# south of 36: North Africa, Egypt, the Levant, Arabia
		if lat >= 22.0 and lon > 25.0:
			return "me"                     # Egypt, the Levant, Iraq
		if lat >= 12.0 and lat < 30.0 and lon > 35.0 + (29.0 - lat) * 0.5:
			return "me"                     # Arabia (east of the Red Sea)
		return "africa"
	# Asia
	if lon >= 46.0:
		if lat >= _lat_at(USSR_SOUTH, lon) and (lon < 134.0 or lat > 42.0):
			return "ussr"
		if lon <= 63.0 and lat >= 12.0:
			return "me"                     # Iran, the Gulf
		if lon < 60.0 and lat < 12.0:
			return "africa"                 # (Madagascar, the Horn's islands)
		if lat < -9.0 or (lon > 141.0 and lat < 0.0) or lon > 150.0:
			return "pacific"                # Australia, New Guinea, the Pacific
		return "asia"
	if lon <= -170.0:
		return "pacific"
	return ""

## The host puts the first base here (only on land). Returns false when the place is not allowed.
func found_base(lat: float, lon: float) -> bool:
	if not is_land(lat, lon):
		return false
	var bloc := bloc_at(lat, lon)
	if bloc == "":
		return false
	data["base_lat"] = lat
	data["base_lon"] = lon
	data["bloc"] = bloc
	data["base_place"] = nearest_place(lat, lon)
	data["base_pick"] = false
	var b: Dictionary = BLOCS[bloc]
	data["credits"] = int(round(float(data["credits"]) * float(b.get("fx", {}).get("credits", 1.0)) / 10.0) * 10)
	for it in b.get("armory", {}):
		data["armory"][it] = int(data["armory"].get(it, 0)) + int(b["armory"][it])
	_log("Základna v oblasti %s (%s) je v provozu. %s" % [base_place(), b["name"], b["bonus"]])
	save()
	changed.emit()
	return true

# ---- mission types -----------------------------------------------------------------------
const MTYPES := {
	"crash": {"name": "Havárie UFO", "reward": 450, "aliens": 0, "expire": 1.2, "trust": 4,
		"text": "Radar ztratil malé UFO. Spadlo do neobydlené krajiny. Posádka může být živá."},
	"landed": {"name": "Přistání UFO", "reward": 650, "aliens": 2, "expire": 0.6, "trust": 5,
		"text": "Neporušené UFO přistálo a posádka je venku. Neví, že o nich víme."},
	"abduction": {"name": "Únos", "reward": 550, "aliens": 1, "expire": 0.5, "trust": 6,
		"text": "Hlášení o světlech nad samotou a zmizelých lidech. Možná ještě není pozdě."},
	"mars": {"name": "Velín na Marsu", "reward": 0, "aliens": 4, "expire": 9999.0, "trust": 0,
		"text": "Pelikán je připravený. Odlet na Mars, do srdce jejich velení - k Velkému mozku. Zpátky se letí jen s vítězstvím."},
	"terror": {"name": "Teror", "reward": 900, "aliens": 3, "expire": 0.35, "trust": 10,
		"text": "Vetřelci vtrhli do městečka. Spojení s místní policií bylo přerušeno."},
	"rescue": {"name": "Záchrana", "reward": 750, "aliens": 1, "expire": 0.4, "trust": 8,
		"text": "Nouzový maják. Někdo, kdo o vetřelcích ví víc, než by měl, se schovává před jejich hlídkou. Najít, chránit, dostat do Kondoru."},
	"sabotage": {"name": "Sabotáž", "reward": 800, "aliens": 2, "expire": 0.5, "trust": 6,
		"text": "Vetřelci rozmístili v krajině tři majáky. Volají jimi posily. Položit nálože, zničit všechny tři a zmizet."},
	"convoy": {"name": "Uvízlý konvoj", "reward": 600, "aliens": 1, "expire": 0.35, "trust": 6,
		"text": "Vojenský konvoj s nákladem pro Projekt X stojí na silnici, vetřelci ho zastavili. Udržet náklaďáky, než pro náklad přiletí vrtulník."},
	"radar": {"name": "Radarová stanice", "reward": 700, "aliens": 2, "expire": 0.45, "trust": 6,
		"text": "Spojenecká radarová stanice zmlkla. U areálu přistálo UFO a vyřadilo proud. Obnovit rozvodny a znovu zapnout radar - jinak je nebe nad oblastí slepé."},
	"quarantine": {"name": "Karanténa", "reward": 650, "aliens": 1, "expire": 0.4, "trust": 8,
		"text": "Armáda uzavřela městečko kvůli nákaze neznámého původu, která se šíří odněkud zevnitř. Najít zdroj a zničit ho. Zdravé lidi vzít s sebou - jen ty zdravé."},
	"bug": {"name": "Štěnice na lodi", "reward": 500, "aliens": 1, "expire": 0.25, "trust": 4,
		"text": "UFO přistálo a nikdo ho nezastavil. Technici mají štěnici, která se přichytí na trup. Kdyby s ní loď odletěla, radar by nás dovedl k jejich základně. Jen si vás nesmí všimnout."},
	"pilot": {"name": "Sestřelený pilot", "reward": 400, "aliens": 0, "expire": 0.5, "trust": 5,
		"text": "Náš Sokol spadl. Pilot se katapultoval a od té doby se nehlásí. Vetřelci ho hledají taky. Najít ho a dostat domů."},
	"alienbase": {"name": "Základna vetřelců", "reward": 1400, "aliens": 5, "expire": 9999.0, "trust": 14,
		"text": "Výslech prozradil, kde mají základnu. Jeskyně pod zemí, velitelské centrum s řídicím jádrem, v líhni zajatí lidé. Zničit jádro."},
	"recovery": {"name": "Vyzvednout padlé", "reward": 0, "aliens": 0, "expire": 2.5, "trust": 0,
		"text": "Tým padl a jeho těla leží tam, kde boj skončil - i s výstrojí. Vetřelci, kteří přežili, tam pořád jsou. Kdo výstroj padlých donese domů, vrátí ji do skladu."},
	"base": {"name": "Útok na základnu", "reward": 600, "aliens": 3, "expire": 0.2, "trust": 6,
		"text": "Radar hlásí loď nad roklí. Míří na NÁS. Bránit základnu do posledního vetřelce. Když základna padne, Projekt X končí."},
}

# ---- research: a tree - each project needs what came before it ---------------------------------
## needs: research (id or list), corpse (race: a body brought home), live (race, or "officer"),
## loot (alien item brought home), seen (race met), kills, captures.
## branch: the row band in the tree; icon: picture in the tree (assets/icons).
const BRANCHES := {"bio": "Biologie", "psi": "Výslechy a psionika", "zbrane": "Zbraně", "material": "Materiály a výbava", "lode": "Lodě a technika"}
const RESEARCH := {
	# biology: autopsies - each race on the table teaches where to hit it
	"pitva": {"name": "Pitva šediváka", "cost": 150, "days": 3.0, "needs": {"corpse": "grey"}, "branch": "bio", "icon": "race_grey",
		"desc": "První tělo na stole. Co jsou zač, jak jsou stavění a kde jsou slabí - zápis v encyklopedii."},
	"medicina": {"name": "Polní medicína", "cost": 250, "days": 4.0, "needs": {"research": "pitva"}, "branch": "bio", "icon": "medkit",
		"desc": "Co jsme se naučili na stole, pomůže i našim: lékárnička na 4 použití, padlý voják vykrvácí o 20 s později."},
	"pitva_levit": {"name": "Pitva Levita", "cost": 200, "days": 3.0, "needs": {"research": "pitva", "corpse": "levit"}, "branch": "bio", "icon": "race_levit",
		"desc": "Z čeho je ten létající tvor složený - a z koho. Zápis v encyklopedii."},
	"pitva_ohar": {"name": "Pitva Ohaře", "cost": 200, "days": 3.0, "needs": {"research": "pitva", "corpse": "ohar"}, "branch": "bio", "icon": "race_ohar",
		"desc": "Co se skrývá pod jeho pláty. Zápis v encyklopedii."},
	"pitva_jestetan": {"name": "Pitva Ještěřana", "cost": 250, "days": 4.0, "needs": {"research": "pitva", "corpse": "jestetan"}, "branch": "bio", "icon": "race_jestetan",
		"desc": "Šupiny, oči a krev Ještěřana. Zápis v encyklopedii."},
	"pitva_lihnoun": {"name": "Pitva Líhavce", "cost": 300, "days": 4.0, "needs": {"research": "pitva_jestetan", "corpse": "lihnoun"}, "branch": "bio", "icon": "race_lihnoun",
		"desc": "Jak se líhne a jak se množí. Zápis v encyklopedii - a zárodek z nakaženého kamaráda vyřízneme rychleji."},
	"pitva_bijec": {"name": "Pitva Bijce", "cost": 300, "days": 4.0, "needs": {"research": "pitva", "corpse": "bijec"}, "branch": "bio", "icon": "race_bijec",
		"desc": "Kdo je Bijec doopravdy. Zápis v encyklopedii."},
	"pitva_nador": {"name": "Pitva Nádoru", "cost": 250, "days": 3.0, "needs": {"research": "pitva_bijec", "corpse": "nador"}, "branch": "bio", "icon": "race_nador",
		"desc": "Proč vstává z mrtvých. Zápis v encyklopedii."},
	"pitva_ohnivec": {"name": "Rozbor Ohnivce", "cost": 300, "days": 4.0, "needs": {"research": "pitva_bijec", "corpse": "ohnivec"}, "branch": "bio", "icon": "race_ohnivec",
		"desc": "Skála, která žije. Zápis v encyklopedii."},
	"pitva_myslodej": {"name": "Pitva Mysloděje", "cost": 400, "days": 5.0, "needs": {"research": "pitva", "corpse": "myslodej"}, "branch": "bio", "icon": "race_myslodej",
		"desc": "Skoro jen mozek. Zápis v encyklopedii - a psionický útok od té doby bolí méně. Vede k psionické cloně a ke zprávě z Marsu."},
	# 0.57: the last research - only when every alien has been on the table
	"kdo_invaze": {"name": "Kdo stojí za invazí?", "cost": 1000, "days": 8.0, "branch": "psi", "icon": "race_myslodej",
		"needs": {"research": ["pitva", "pitva_levit", "pitva_jestetan", "pitva_bijec", "pitva_myslodej", "rozbor_kolos"]},
		"desc": "Jejich hlavní rasy a stroje prošly laboratoří. Teď je čas složit to dohromady: kdo jim velí? Zápis v encyklopedii."},
	# 0.57: the final research - it finds the central mind under the Martian surface and opens the last mission
	"ruda_planeta": {"name": "Rudá planeta", "cost": 1500, "days": 8.0, "branch": "psi", "icon": "mars",
		"needs": {"research": ["kdo_invaze", "orel"]},
		"desc": "Signál centrální mysli vychází z hloubky pod povrchem Marsu. Pelikán tam doletí. Operace POSLEDNÍ ÚSVIT - odemkne poslední misi."},
	# interrogations and the mind
	"vyslech": {"name": "Výslech zajatce", "cost": 400, "days": 6.0, "needs": {"live": "grey"}, "branch": "psi", "icon": "race_grey",
		"desc": "Živý Šedivák v cele. Co ví obyčejný voják? Zápis v encyklopedii; vede k výslechu velitele (a ke stopě k jejich základně)."},
	"psi_clona": {"name": "Psionická clona", "cost": 700, "days": 8.0, "needs": {"research": ["vyslech_velitel", "pitva_myslodej"]}, "branch": "psi", "icon": "race_grey_velitel",
		"desc": "X-PSI-001, Projekt Nulový šum. Z toho, co jsme vyčetli z velitele šediváků a z nervů Mysloděje: aktivní pole, které ruší jejich působení na mysl. Ne úplně - ale poprvé vůbec. Stacionární generátor jde postavit na základně, clony do helem vyrobí dílna."},
	"vyslech_velitel": {"name": "Výslech velitele", "cost": 600, "days": 7.0, "needs": {"research": "vyslech", "live": "grey_velitel"}, "branch": "psi", "icon": "race_grey_velitel",
		"desc": "Živý Šedivák velitel v cele. Zápis v encyklopedii; spolu s pitvou Mysloděje vede k psionické cloně a k signálu z Marsu."},
	"signal": {"name": "Signál z Marsu", "cost": 600, "days": 6.0, "needs": {"research": ["vyslech_velitel", "pitva_myslodej"]}, "branch": "psi", "icon": "mars",
		"desc": "X-INT-009, Zpráva z Marsu. Nervová tkáň Mysloděje přijímá jejich rozkazy - a my je teď slyšíme taky. Přicházejí z Marsu. Tam je jejich velení a v něm to, co je všechny řídí."},
	"psi_ochrana": {"name": "Psionická ochrana posádky", "cost": 1000, "days": 9.0, "needs": {"research": ["psi_clona", "signal", "orel"]}, "branch": "psi", "icon": "race_myslodej",
		"desc": "X-PSI-002, Projekt Tichá mysl. Lodní ochranné pole CPS-01 pro Pelikán: Mars je obehnaný psionickou obranou, kterou žádná posádka bez ochrany nepřeletí."},
	# weapons
	"zenijni": {"name": "Ženijní výbava", "cost": 150, "days": 2.0, "needs": {}, "branch": "zbrane", "icon": "mine",
		"desc": "X-EXP-001. Směrová mina MC-18 typu Claymore: postaví se na nožičky čelem k nepříteli a před ni se natáhne nástražný drát. Kdo o něj zakopne, dostane plný klín střepin. Odemkne ji ve zbrojnici."},
	# (0.80 Ari) strážní věž: nasazení jako Claymore, zbraň na ní lepší s výzkumem
	"strazni_vez": {"name": "Strážní věž", "cost": 400, "days": 5.0, "needs": {"research": ["zenijni"]}, "branch": "zbrane", "icon": "sentry",
		"desc": "X-EXP-002. Trojnožka s puškou a čidlem pohybu: postaví se na zem, hlídá výseč před sebou a sama střílí na vetřelce. Naše vojáky pozná podle odpovídače v helmě. Odemkne ji ve zbrojnici."},
	"vez_laser": {"name": "Laserová věž", "cost": 350, "days": 4.0, "needs": {"research": ["strazni_vez", "laser"]}, "branch": "zbrane", "icon": "sentry",
		"desc": "X-EXP-003. Na věž patří laser z našich nových zbraní: střílí pomaleji, ale nepotřebuje náboje - článek se po každé ráně sám nabije."},
	"vez_plazma": {"name": "Plazmová věž", "cost": 500, "days": 5.0, "needs": {"research": ["vez_laser", "plazma"]}, "branch": "zbrane", "icon": "sentry",
		"desc": "X-EXP-004. Plazmový emitor na věži: pomalé, ale ničivé rány, náboje nepotřebuje. Silnější protivníky zastaví i jediná věž."},
	"tezke": {"name": "Těžké zbraně", "cost": 300, "days": 4.0, "needs": {}, "branch": "zbrane", "icon": "autocannon",
		"desc": "Odemkne těžký kanón, minigun, odstřelovací pušku a průbojné a zápalné rakety."},
	"rozbor_plazma": {"name": "Zbraně vetřelců", "cost": 250, "days": 3.0, "needs": {"loot": ["a_pistol", "a_rifle", "a_heavy"]}, "branch": "zbrane", "icon": "a_pistol",
		"desc": "X-WEP-000. První rozbor ukořistěných zbraní vetřelců: pistole, pušky, těžká děla, granáty. Vyrobit ani bezpečně používat je zatím neumíme, ale otevírá se cesta k laseru a plazmě."},
	# 0.57: X-WEP-001 - our guns, their energy. No magazines, but after a shot the cell has to charge.
	"laser": {"name": "Laserové zbraně", "cost": 400, "days": 5.0, "needs": {"research": "rozbor_plazma"}, "branch": "zbrane", "icon": "laser_rifle",
		"desc": "X-WEP-001. Naše zbraň, jejich energetika: žádné náboje ani zásobníky, článek se po výstřelu sám nabije - a do té doby zbraň nevystřelí. Otevře výzkum jednotlivých laserových zbraní. Laserem jde konečně řezat i jejich slitinu: dílna z ní udělá štít BSH-02."},
	"energo_nuz": {"name": "Energo nůž", "cost": 250, "days": 3.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "energo_nuz",
		"desc": "X-WEP-002. EN-01: bojový nůž, jehož ostří rozžhaví laserové emitory. Pár silných zásahů, pak se článek několik vteřin nabíjí."},
	# 0.80 (Ari): between the laser and the plasma - the laser cuts their alloy into a blade
	"savle": {"name": "Šavle RZ-94", "cost": 350, "days": 4.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "savle",
		"desc": "X-WEP-013. RZ-94: laserem vyříznutá šavle z jejich slitiny. Delší dosah než nůž, prořízne i část jejich pancíře a drží se jednou rukou - štít zůstane v levé. Vyrábí ji dílna ze slitin z vraků."},
	"laser_pistole": {"name": "Laserová pistole", "cost": 300, "days": 4.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "laser_pistol",
		"desc": "X-WEP-003. Lehká laserová zbraň do jedné ruky. Krátký dobíjecí cyklus."},
	"laser_puska": {"name": "Laserová puška", "cost": 400, "days": 5.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "laser_rifle",
		"desc": "X-WEP-004. LR-01: lehká laserová zbraň do obou rukou. Silný a přesný výboj, po každém výstřelu delší nabíjení."},
	"laser_tezky": {"name": "Laserový kanón", "cost": 600, "mk": 15, "days": 6.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "laser_cannon",
		"desc": "X-WEP-005. LC-01: přenosný laserový kanón. Jeden mimořádně silný výboj, pak velmi dlouhé nabíjení. Chce oporu a krytí družstva."},
	"laser_minigun": {"name": "Laserový minigun", "cost": 700, "mk": 10, "days": 6.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "laser_minigun",
		"desc": "X-WEP-006. LM-01: šest rotujících emitorů, rychlé série pulzů ze společné energetické rezervy. Vystřílenou rezervu musí dlouho nabíjet."},
	# 0.57: X-WEP-007 - their plasma, our frames; one universal magazine (PL-MAG-01) for every plasma gun
	"plazma": {"name": "Plazmové zbraně", "cost": 700, "mk": 30, "days": 8.0, "needs": {"research": ["laser", "vyslech", "moskovium"], "loot": "a_rifle"}, "branch": "zbrane", "icon": "plasma_cell",
		"desc": "X-WEP-007. Jejich plazma v lidských zbraních. Žádné dobíjení jako u laseru, ale skutečná munice: univerzální plazmový zásobník PL-MAG-01. Otevře výzkum jednotlivých plazmových zbraní."},
	"plazma_pistole": {"name": "Plazmová pistole PP-01", "cost": 500, "mk": 10, "days": 5.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_pistol",
		"desc": "X-WEP-008. UAI PP-01, lidský rám kolem jejich plazmového emitoru. Bez čekání na článek, 60 ran na zásobník PL-MAG-01. Při rychlé palbě se přehřívá."},
	"plazma_puska": {"name": "Plazmová puška PR-01", "cost": 700, "mk": 20, "days": 6.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_rifle",
		"desc": "X-WEP-009. UAI PR-01, hlavní plazmová puška pěchoty. Nejsilnější rána pušky, další bez čekání na článek, 30 ran na zásobník PL-MAG-01. Při rychlé palbě se přehřívá."},
	"plazma_granat": {"name": "Plazmový granát PG-01", "cost": 500, "mk": 15, "days": 5.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_grenade",
		"desc": "X-WEP-010. UAI PG-01: celý zásobník PL-MAG-01 uvolněný naráz. Výroba každého granátu spotřebuje jeden zásobník ze skladu. Ve středu ničivý, k okraji rychle slábne, kryt chrání. Spálí i kořist."},
	"plazma_kanon": {"name": "Plazmový kanón PC-01", "cost": 1000, "mk": 40, "days": 8.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_cannon",
		"desc": "X-WEP-011. UAI PC-01, těžký přenosný plazmový kanón. Dvanáctina zásobníku PL-MAG-01 na ránu - dvanáct ničivých výstřelů. Velmi těžký."},
	"plazma_minigun": {"name": "Plazmový minigun PM-01", "cost": 1100, "mk": 40, "days": 8.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_minigun",
		"desc": "X-WEP-012. UAI PM-01, šest rotujících plazmových emitorů. 150 pulzů na zásobník PL-MAG-01, krátká, prodloužená nebo úplná dávka. Velmi těžký, při přehřátí se rotor zastaví."},
	# materials and gear
	"vesta": {"name": "Keramické vložky", "cost": 200, "days": 3.0, "needs": {}, "branch": "material", "icon": "vesta",
		"desc": "Tvrdé keramické pláty do vest ARM-01. Vesta pak zastaví víc ran a střepin."},
	"batohy": {"name": "Výsadkové batohy", "cost": 250, "days": 4.0, "needs": {}, "branch": "material", "icon": "a_pack",
		"desc": "Větší batoh s rámem podle vzoru výsadkářů: místo šesti míst devět. Víc nábojů, víc lékárniček - jen to pořád váží."},
	"vysilacky": {"name": "Helmové vysílačky", "cost": 200, "days": 3.0, "needs": {}, "branch": "material", "icon": "radio",
		"desc": "Vysílačka zabudovaná do helmy: mluvíš do éteru bez ruky na vysílačce. Odolnější proti rušení."},
	# 0.72 (Ari): the detector's picture on the helmet - the detector itself can stay on the belt
	"detektor_opasek": {"name": "Displej detektoru v helmě", "cost": 200, "days": 3.0, "needs": {}, "branch": "material", "icon": "scanner",
		"desc": "Malý zelený displej na rameni helmy, kabelem k detektoru pohybu MD-01. Detektor pak stačí mít na opasku: obraz je vidět pořád a ruce zůstanou na zbrani. Detektory týmu se navzájem spárují a pohyb vlastních lidí odfiltrují - na displeji zůstane jen to ostatní. Pípá dál."},
	"slitiny": {"name": "Vetřelecké slitiny", "cost": 300, "mk": 20, "days": 5.0, "needs": {"loot": "slitiny"}, "branch": "material", "icon": "a_pack",
		"desc": "Rozbor jejich kovu z trupů a zbrojí. Sami ho zatím vyrobit neumíme - co se dá použít, přivezeme z vraků. Otevře cestu k experimentální vestě, pancéřování letadel a hybridní technice."},
	"pancir_letadel": {"name": "Pancéřování letadel", "cost": 450, "days": 5.0, "needs": {"research": "slitiny"}, "branch": "lode", "icon": "dropship",
		"desc": "X-AIR-001. Pláty z jejich slitin do trupů stíhaček a transportérů: vydrží o třetinu víc zásahů."},
	"pancir": {"name": "Experimentální pancéřová vesta", "cost": 500, "days": 6.0, "needs": {"research": "slitiny"}, "branch": "material", "icon": "pancir",
		"desc": "UAI ARM-02. Nosič s deskami z jejich slitin: zastaví víc ran a střepin a trochu i žáru. Dílna ji skládá ze slitin z vraků - každý kus stojí kořist."},
	"oblek": {"name": "Bojový oblek ze slitin", "cost": 900, "days": 8.0, "needs": {"research": ["pancir", "laser"]}, "branch": "material", "icon": "oblek",
		"desc": "UAI ARM-03. Až laser umí řezat jejich slitinu, dá se z ní poskládat celý oblek: pláty na hrudi, zádech, ramenou, pažích a nohou přes maskáče. Kryje víc než vesta a lépe snáší plazmu a žár, je ale těžší. Dílna ho skládá ze slitin z vraků."},
	"moskovium": {"name": "Moskovium 115", "cost": 350, "days": 5.0, "needs": {"research": "slitiny", "loot": "moskovium"}, "branch": "material", "icon": "plasma_cell",
		"desc": "X-MAT-002. Materiál M-115, supertěžký prvek 115 ze zařízení jejich lodí. Neumíme ho vyrobit ani plně vysvětlit - jen získat z jejich techniky."},
	# craft and machines
	"rozbor_diskoll": {"name": "Rozbor Diskollu", "cost": 250, "days": 4.0, "needs": {"corpse": "diskoll"}, "branch": "lode", "icon": "race_diskoll",
		"desc": "Vrak létajícího disku. Zápis v encyklopedii."},
	"detektor": {"name": "Citlivější detektor", "cost": 200, "days": 3.0, "needs": {"research": "rozbor_diskoll"}, "branch": "lode", "icon": "scanner",
		"desc": "Podle čidel Diskollu: detektor pohybu vidí na 35 m místo 25 m a méně se plete."},
	"rozbor_kolos": {"name": "Rozbor Kolosu", "cost": 450, "days": 5.0, "needs": {"research": "rozbor_diskoll", "corpse": "kolos"}, "branch": "lode", "icon": "race_kolos",
		"desc": "Trosky chodícího stroje. Zápis v encyklopedii."},
	"kondor": {"name": "Transportér Kondor", "cost": 600, "days": 6.0, "needs": {}, "branch": "lode", "icon": "dropship",
		"desc": "Vrchol lidského letectví bez cizí techniky: konvertoplán s kompozitním trupem a dvěma motory, startuje svisle. Na misi doletí asi třikrát rychleji než Čáp. Po výzkumu ho postaví dílna."},
	# 0.57: Project X's hybrid craft (Ari's designs) and the guns for our fighters
	"jestrab": {"name": "Stíhačka Jestřáb", "cost": 1200, "mk": 40, "days": 8.0, "needs": {"research": ["laser", "slitiny", "rozbor_diskoll"]}, "branch": "lode", "icon": "jestrab",
		"desc": "UAI XF-01. Hybridní stíhačka: oválný trup, gravitační pohon z jejich motorů, dva laserové kanóny pod trupem. Rychlejší, obratnější a odolnější než Sokol. Staví ho dílna ze slitin z vraků."},
	"vzduch_laser": {"name": "Laserový kulomet stíhaček", "cost": 600, "days": 5.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "jet_laser_mg",
		"desc": "X-AIR-003. Místo kanónu na stíhačky: rychlé paprsky z energetické rezervy, žádná munice. Vystřílená rezerva se musí nabít doplna."},
	"vzduch_laser_delo": {"name": "Laserové dělo stíhaček", "cost": 900, "mk": 15, "days": 6.0, "needs": {"research": "laser"}, "branch": "zbrane", "icon": "jet_laser_cannon",
		"desc": "X-AIR-002. Místo raket: chvíli se nabíjí, pak vystřelí silný paprsek. Nepotřebuje zaměření ani munici."},
	"vzduch_plazma": {"name": "Plazmový kulomet stíhaček", "cost": 1000, "mk": 30, "days": 7.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_rifle",
		"desc": "Zelené dávky plazmy. Silnější než laser, ale má omezenou zásobu."},
	"vzduch_plazma_delo": {"name": "Plazmové dělo stíhaček", "cost": 1600, "mk": 60, "days": 9.0, "needs": {"research": "plazma"}, "branch": "zbrane", "icon": "plasma_cell",
		"desc": "Nejsilnější dělo ve hře. Zelené rány, které roztrhnou i bitevní loď - jen jich je málo."},
	# 0.57: the base defends itself - against their raids, and against the Bitevní loď
	"pvo_silo": {"name": "Raketové silo", "cost": 450, "days": 5.0, "needs": {"research": "tezke"}, "branch": "material", "icon": "rocket",
		"desc": "Šachta s protiletadlovými raketami u základny. Odemkne stavbu sila."},
	"pvo_laser": {"name": "Laserové věže", "cost": 700, "days": 6.0, "needs": {"research": ["laser", "pvo_silo"]}, "branch": "material", "icon": "laser_cannon",
		"desc": "Věže s laserovými kanóny kolem vstupu. Odemkne stavbu věží."},
	"pvo_plazma": {"name": "Plazmové PVO věže", "cost": 1200, "mk": 40, "days": 8.0, "needs": {"research": ["plazma", "pvo_laser"]}, "branch": "material", "icon": "plasma_cell",
		"desc": "Protiletadlové věže s plazmovými děly. Odemkne stavbu věží."},
	"maskovani": {"name": "Maskující jádro", "cost": 2000, "mk": 120, "days": 12.0, "needs": {"research": "moskovium", "loot": "vrak_battleship"}, "branch": "material", "icon": "mars",
		"desc": "Z emitorů ochranného pole Bitevní lodě. Jádro, které základnu skryje před jejich senzory. Odemkne stavbu jádra."},
	"orel": {"name": "Transportér Pelikán", "cost": 2500, "mk": 120, "days": 10.0, "needs": {"research": ["signal", "moskovium", "pancir", "kondor"]}, "branch": "lode", "icon": "pelikan",
		"desc": "UAI XT-87. Meziplanetární transportér s hybridním pohonem, nákladovými moduly a automatickou věží. Jediná naše loď, která doletí na Mars a zpátky."},
}

## Research that makes a race take more damage (an autopsy / a wreck taken apart).
const AUTOPSY_BONUS := {"levit": "pitva_levit", "ohar": "pitva_ohar", "jestetan": "pitva_jestetan", "bijec": "pitva_bijec",
	"nador": "pitva_nador", "ohnivec": "pitva_ohnivec", "myslodej": "pitva_myslodej", "diskoll": "rozbor_diskoll", "kolos": "rozbor_kolos"}

## The archive: what the mercenaries have learned about each kind (own texts).
const RACE_INFO := {
	"grey": ["Šedivák", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: ŠEDIVÁK. Klasifikace: mimozemská biologická jednotka. Stupeň ohrožení: KRITICKÝ. Status: nepřátelský - předvoj invazních sil.\n\nPOPIS HROZBY: První potvrzené jednotky mimozemského původu na území Země. Skutečné záměry neznámé; zpravodajské analýzy naznačují průzkumný předvoj rozsáhlé invaze, jejímž cílem je podrobení planety a zotročení lidí.\n\nFYZIOLOGIE A VÝBAVA: Mimořádná inteligence a rychlé vyhodnocování situací. Tělo je křehké, svalstvo nedostatečně vyvinuté - nahrazuje je biomechanická kombinéza, která několikanásobně zesiluje svaly i nervové reakce: nepřirozená rychlost, obratnost a reflexy. Hrudník chrání plát z neidentifikované slitiny.\n\nTAKTICKÉ HODNOCENÍ: Silné stránky - extrémní rychlost, inteligence, nadlidské reflexy, pokročilá technologie. Slabiny - křehká anatomie, závislost na kombinéze. Doporučení: vyřadit biomechanickou podporu (těžce zraněnému kombinéza vypoví - zpomalí a hůř míří). Vyhnout se boji na krátkou vzdálenost.\n\nZ BOJE: Laserová pistole (plazmu nosí jen velitel). Do očí se nestřílí: obejde tě a pálí do zad. Diskolly mu hlásí, kde stojíš. Padlé vojáky odtahuje do tmy.\n\n\"Pokud jsou tyto bytosti skutečně jen průzkumníci, nechceme vědět, co přijde po nich.\" - Velitelství pozemních obranných sil, utajovaná zpráva"],
	"grey_velitel": ["Šedivák velitel", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: ŠEDIVÁK VELITEL. Klasifikace: mimozemská velitelská biologická jednotka. Stupeň ohrožení: KRITICKÝ+. Status: nepřátelský - velitelský článek invazních sil.\n\nPOPIS HROZBY: Vyšší vývojový nebo hodnostní stupeň Šediváků - taktický koordinátor, polní velitel a psionický operátor. Řídí pohyb podřízených, určuje cíle útoku a vyhodnocuje slabiny obrany. Pokud se běžní Šediváci jeví jako průzkumníci, Velitelé představují mozek celé operace.\n\nFYZIOLOGIE A VÝBAVA: Vyšší mentální kapacita, chladná inteligence, vypočítavost a schopnost manipulace. Tělo křehké jako u ostatních; velitelská kombinéza je robustnější, rychlejší a napojená i na nervový systém. Červená barva obleku označuje hodnost a vyšší energetickou kapacitu. Hrudník chrání zesílený plát z neidentifikované slitiny. Psionická čelenka zesiluje mentální schopnosti: narušuje vnímání, oslabuje morálku, možná přímo ovlivňuje nervovou soustavu.\n\nTAKTICKÉ HODNOCENÍ: Silné stránky - inteligence, velení, psionické útoky, extrémní rychlost, nadlidské reflexy. Slabiny - křehká anatomie, závislost na kombinéze a čelence, vysoká hodnota cíle: po jeho vyřazení podřízené jednotky ztrácejí koordinaci (hůř míří, nikdo je nežene vpřed). Doporučení: prioritní eliminace. Těžce zraněnému vypoví kombinéza i s čelenkou - zpomalí a psionika utichne. Vyhnout se přímému vizuálnímu kontaktu a boji zblízka bez psychické ochrany.\n\nZ BOJE: Vidí-li tě kterýkoli vetřelec, může ti vnutit paniku - nebo ti vnutí, že tvůj kamarád je jeden z nich. Když se ti obraz zbarví do fialova, nevěř ničemu, co vidíš. Živý zajatec je pro výzkum velká kořist.\n\n\"Běžný Šedivák je lovec. Šedivák Velitel je mysl, která lov řídí. Kde se objeví on, tam invaze nezačíná - tam už běží podle plánu.\" - Velitelství pozemních obranných sil, utajovaná zpráva"],
	"diskoll": ["Diskoll", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: DISKOLL. Klasifikace: mimozemská autonomní průzkumná jednotka. Stupeň ohrožení: VYSOKÝ. Status: nepřátelský - robotický zvěd invazních sil.\n\nPOPIS HROZBY: Pokročilá průzkumná jednotka, která doprovází Šediváky. Přes malé rozměry má mimořádně výkonné senzory: identifikuje cíle na velkou vzdálenost a okamžitě předává jejich přesnou polohu. Často ji přímo ovládá Šedivák Velitel, data ale dokáže rozeslat každé jednotce s kompatibilním přijímačem. Zásadní prvek jejich bojové koordinace.\n\nFYZIOLOGIE A VÝBAVA: Plně mechanická jednotka diskovitého tvaru, velikostí srovnatelná s pozemskými drony. Pohon umožňuje vysokou rychlost, prudké změny směru a stabilní vznášení bez viditelných pohyblivých částí. Centrální optický senzor identifikuje a sleduje cíle, komunikační anténa přenáší taktická data. Výzbroj: dvojice předních plazmových blasterů se zelenými projektily. Vnitřní systémy jsou mimořádně citlivé na energetické poškození.\n\nTAKTICKÉ HODNOCENÍ: Silné stránky - rychlost, okamžitá identifikace nepřítele, přesné zaměřování, přenos taktických informací, plazmová výzbroj, manévrovatelnost. Slabiny - nízká odolnost proti energetickým útokům (plazma a výbuchy ho trhají na kusy, kulky odráží), omezené pancéřování, zranitelná komunikace: když padne, Šediváci v okolí na chvíli ztratí obraz o bojišti. Doporučení: prioritně narušit komunikaci a vyřadit senzory; pokud to jde, zajistit nepoškozený exemplář.\n\nZ BOJE: Koho zaměří (zelený paprsek a pípnutí), o tom vědí všichni Šediváci v okolí. Nedá se omráčit.\n\n\"Největším nebezpečím Diskollu nejsou jeho zbraně. Je to skutečnost, že jakmile vás spatří, ví o vás celá nepřátelská armáda. Získání jediného funkčního exempláře by nám mohlo konečně odhalit, jak spolu ty zatracené věci komunikují.\" - Velitelství pozemních obranných sil, utajovaná zpráva"],
	"levit_velitel": ["Levit Mírotvůrce", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: LEVIT MÍROTVŮRCE. Klasifikace: Mimozemská biologicky modifikovaná velitelská jednotka. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - velitel teroristických jednotek invazních sil.\n\nPOPIS HROZBY: Levit Mírotvůrce představuje výrazně pokročilejší a nebezpečnější variantu standardních Levitů. Tato groteskně modifikovaná bytost zastává funkci velitele mimozemských teroristických jednotek, jejichž hlavním úkolem je šíření strachu, likvidace odporu a systematické zastrašování lidské populace.\nNa rozdíl od běžných Levitů vykazuje Mírotvůrce známky samostatného taktického uvažování, schopnosti vyhodnocovat nebezpečí a omezeného pudu sebezáchovy. Není proto neobvyklé, že se při vážném poškození stáhne z boje, aby se následně vrátil v částečně regenerovaném stavu.\nJeho přítomnost má navíc zásadní vliv na ostatní Levity. Dosud neobjasněným biologickým nebo neurologickým mechanismem dokáže stimulovat jejich agresivitu, potlačovat zbytky sebezáchovných instinktů a přivádět je do stavu nekontrolovatelného vražedného běsnění.\n\nFYZIOLOGIE A VÝBAVA: Tělo Mírotvůrce vykazuje známky rozsáhlých chirurgických zásahů, genetických úprav a implantace pokročilých biomechanických systémů. Obličej je násilně deformován kovovými háky a fixačními implantáty, zatímco vnitřní orgány jsou propojeny soustavou hadic, energetických vodičů a podpůrných zařízení.\nSpodní část těla tvoří mohutný zesílený antigravitační orgán, obklopený množstvím organických chapadel. Na rozdíl od běžných Levitů je tento orgán stabilizován dodatečnými mechanickými systémy a vyzařuje intenzivní fialovou záři.\nNejvýznamnější biologickou odlišností je schopnost částečné regenerace. Poškozené tkáně se dokážou postupně obnovovat, pokud má jednotka dostatek času a není vystavena dalším útokům. Regenerace pravděpodobně využívá energetické rezervy uložené v antigravitačním orgánu.\nJeho tělesná konstrukce je výrazně odolnější než u standardních Levitů a snese značné poškození.\nHlavní výzbroj tvoří těžká plazmová puška, schopná vypouštět vysoce energetické fialové projektily. Zbraň představuje vážné nebezpečí pro pěchotu i lehce obrněné cíle.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Vysoká odolnost, částečná regenerace, schopnost letu, taktická inteligence, těžká plazmová výzbroj, zesilování agresivity spojeneckých Levitů, psychologické zastrašování.\n- Slabiny: Regenerace vyžaduje čas, závislost na podpůrných biomechanických systémech, pravděpodobná zranitelnost energetických rozvodů a antigravitačního orgánu.\n- Doporučený postup: Absolutní priorita při střetu se skupinou Levitů. Eliminovat Mírotvůrce před zahájením boje s ostatními jednotkami. Nedovolit mu stáhnout se a regenerovat. Soustředit palbu na podpůrné systémy a antigravitační orgán. Vyhnout se dlouhotrvajícím střetům.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Mysleli jsme, že už jsme viděli všechno. Pak přišla ta větší věc. Fialová, obalená hadicemi, s obličejem roztrhaným železem. Ostatní Leviti začali vydávat příšerné zvuky a vrhli se na nás jako vzteklá zvířata. Ale ten velký jen visel ve vzduchu a díval se. Přísahám, že nás pozoroval. Když jsme ho konečně zasáhli, ustoupil. O deset minut později se vrátil. Rány, které jsme mu způsobili, byly pryč. Bože, co to s nimi udělali?\" - Poslední zaznamenané hlášení velitele 4. obranné čety, utajovaná zpráva Velitelství pozemních obranných sil"],
	"levit": ["Levit", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: LEVIT. Klasifikace: mimozemská biologicko-technologická jednotka. Stupeň ohrožení: VYSOKÝ. Status: nepřátelský - útočná a únosová jednotka invazních sil.\n\nPOPIS HROZBY: Létající mutant. Horní polovina připomíná člověka - lebeční tvář bez rtů plná zubů, rudé oči, kovové implantáty a hadice vedoucí do zádové nádrže. Spodní polovinu tvoří pulzující antigravitační orgán, ze kterého vyrůstají chapadla. Vyletí na střechu nebo do okna v patře, vystřelí a je jinde.\n\nFYZIOLOGIE A VÝBAVA: Antigravitační orgán drží tělo ve vzduchu a nese ho na tryskách. Laserová puška střílí rudé paprsky. Chapadly dokáže strhnout osamoceného vojáka ze země a odnést ho pryč - unesení se už nevracejí.\n\nTAKTICKÉ HODNOCENÍ: Silné stránky - pohyb ve třech rozměrech, rychlé přesuny, únosy. Slabiny - zranitelný antigravitační orgán a organická spodní část těla: zásah do spodní poloviny bolí víc. Plazma, lasery a výbuchy ho trhají. Doporučení: nechodit sám, dívat se nahoru. Když chapadla někoho zvednou, okamžitě střílet do Levita - jinak kamaráda odnese.\n\n\"Miller byl dva kroky za mnou. Pak zasyčely trysky, chapadla ho zvedla ze země a za vteřinu byl nad střechami. Ještě jsem slyšel, jak volá. Nikdy jsme ho nenašli.\" - přeživší voják, výpověď po misi"],
	"ohar": ["Ohař", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: OHAŘ. Klasifikace: Mimozemská biologicky modifikovaná lovecká jednotka. Stupeň ohrožení: VYSOKÝ. Status: Nepřátelský - doprovodná predátorská jednotka teroristických sil.\n\nPOPIS HROZBY: Ohař je specializovaná lovecká a pronásledovací jednotka nasazovaná především jako doprovod Levitů během jejich operací. Na první pohled vzdáleně připomíná šelmu, avšak jeho anatomie je zjevně výsledkem brutálních chirurgických zásahů, biomechanických úprav a neznámých experimentů.\nPrimární funkcí Ohaře je vyhledání, pronásledování a fyzická likvidace živých cílů v náročném terénu. Jednotka dává přednost přepadení ze zálohy, útoku ze stínu a brutálnímu boji na krátkou vzdálenost. Její bojový styl je založen na zastrašení, prudkém výpadu a co nejrychlejším roztrhání oběti.\nOhař není pouze útočná jednotka, ale i prostředek psychologického nátlaku. Jeho náhlý výpad a děsivý řev byly opakovaně popsány jako moment, při kterém dochází k panice, dezorientaci a dočasnému ochromení méně zkušeného personálu.\n\nFYZIOLOGIE A VÝBAVA: Tělo Ohaře nese výrazné známky chirurgických úprav. Kůže a svalovina jsou na mnoha místech narušeny, vyztuženy kovovými prvky, svorkami a implantáty. Navzdory těmto deformacím se pohybuje překvapivě tiše, rychle a koordinovaně.\nJeho protáhlý čenich je zakončen ostrou kostěnou nebo implantovanou čepelí, kterou používá k bodání, rozpárání měkkých cílů a prorážení ochranných prvků výstroje. Čelisti jsou uzpůsobeny k trhání tkání a spolu s drápy na končetinách z něj činí mimořádně nebezpečného predátora.\nPředpokládá se, že smyslové orgány Ohaře jsou přizpůsobeny lovu v šeru, mlze a zalesněném prostředí. Je schopen efektivně využívat terén, skrývat se, obcházet cíl a vyčkávat na ideální okamžik k útoku.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Vysoká rychlost, tichý pohyb, efektivní využití terénu, silný psychologický efekt, prudký útok ze zálohy, smrtící boj na krátkou vzdálenost, ostrá čepel na čenichu.\n- Slabiny: Omezené pancéřování, nutnost přiblížit se k cíli, pravděpodobná nižší efektivita na otevřeném prostranství bez krytu.\n- Doporučený postup: Vyvarovat se izolace jednotlivců a zajistit vzájemné krytí. Při kontaktu udržovat odstup a nenechat jednotku přiblížit se na dosah výpadu. Ve zalesněném a členitém terénu zvýšit ostražitost a kontrolovat slepé úhly.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Nejdřív jsme slyšeli jen šustění. Pak ticho. A potom ten řev. Nebyl to zvuk zvířete, byl to zvuk něčeho, co už dávno nemělo žít. Voják vedle mě se ani nestihl otočit. Ta věc na něj vyletěla ze tmy a během pár vteřin z něj zbyla jen krev a kusy výstroje. Jestli někdy uslyšíte Ohaře dřív, než ho uvidíte, už je téměř pozdě.\" - Záznam přeživšího člena lesní hlídky, utajovaná zpráva Velitelství pozemních obranných sil"],
	"jestetan": ["Ještěřan", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: JEŠTĚŘAN. Klasifikace: Mimozemská reptiloidní těžká pěchota. Stupeň ohrožení: KRITICKÝ. Status: Nepřátelský - těžká útočná jednotka invazních sil.\n\nPOPIS HROZBY: Ještěřan představuje jednu z nejodolnějších dosud identifikovaných biologických jednotek mimozemských invazních sil. Tito mohutní reptiloidní tvorové dosahují výšky přes dva a půl metru a disponují mimořádnou fyzickou silou, přirozeným pancéřováním a překvapivě vysokou přesností střelby.\nPrimárním úkolem Ještěřanů je přímý útok na opevněné pozice, likvidace nepřátelské pěchoty a prorážení obranných linií. Jejich pomalý pohyb kompenzuje extrémní odolnost, která jim umožňuje pokračovat v boji i po zásazích, jež by běžného člověka okamžitě vyřadily.\nZvláštní pozornost zasluhuje jejich schopnost operovat v nočních podmínkách. Pozorování z bojových střetů naznačují, že právě ve tmě dosahují nejvyšší bojové efektivity.\n\nFYZIOLOGIE A VÝBAVA: Ještěřani disponují mohutnou svalovou strukturou, silnými končetinami a pokožkou tvořenou mimořádně odolnými šupinami. Jejich přirozená ochrana je natolik účinná, že používají pouze lehké hrudní pancéřování, které chrání nejzranitelnější orgány.\nProtáhlá lebka je vybavena obrovskými čelistmi, jejichž stisk dokáže způsobit devastující poranění. Dlouhé drápy a masivní ocas představují další nebezpečí při boji na krátkou vzdálenost.\nHlavní výzbroj tvoří plazmové pušky mimozemské konstrukce, které Ještěřani ovládají s nečekanou přesností. Navzdory jejich těžkopádnému vzhledu vykazují mimořádně stabilní zaměřování, zejména v prostředí se sníženou viditelností.\nDosud není známo, zda jejich mimořádná odolnost vychází výhradně z přirozené anatomie, nebo zda byla dodatečně posílena neznámými biologickými úpravami.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní fyzická odolnost, přirozené pancéřování, vysoká síla, ničivé čelisti a drápy, přesná střelba, mimořádná efektivita při nočních operacích.\n- Slabiny: Nízká rychlost pohybu, omezená schopnost rychle měnit pozice. Další fyziologické slabiny zatím nebyly potvrzeny.\n- Doporučený postup: Vyvarovat se přímého střetu na krátkou vzdálenost. Využívat pohyblivé jednotky, krytí a koordinovanou palbu. Při nočních operacích počítat s vysokou přesností nepřátelské střelby. Vzhledem k jejich odolnosti se nedoporučuje podceňovat ani jednotlivé izolované exempláře.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Vypálili jsme do něj snad celý zásobník. Ani se nezastavil. Jen pomalu otočil tu svou zatracenou hlavu a zamířil. První ranou dostal našeho kulometčíka, druhou prostřelil kryt. Když jsme se pokusili ustoupit, prostě šel dál. Pomalu, beze spěchu, jako by přesně věděl, že mu nemáme čím ublížit. Nevím, co jsou zač, ale jestli jich sem pošlou stovky, máme zatraceně velký problém.\" - Výpověď přeživšího desátníka 12. mechanizované roty, utajovaná zpráva Velitelství pozemních obranných sil"],
	"jestetan_velitel": ["Ještěřan velitel", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: JEŠTĚŘAN VELITEL. Klasifikace: Mimozemská reptiloidní elitní pěchota / specializovaný lovec. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - velitelská a infiltrační jednotka invazních sil.\n\nPOPIS HROZBY: Ještěřan Velitel představuje výrazně nebezpečnější variantu standardní reptiloidní pěchoty. Kromě mimořádné fyzické odolnosti a síly disponuje pokročilou technologií maskování, která mu umožňuje stát se prakticky neviditelným pro lidské oko.\nNa rozdíl od běžných Ještěřanů vykazuje tento jedinec značnou inteligenci, trpělivost a schopnost samostatného taktického rozhodování. Jeho způsob boje připomíná spíše chování zkušeného predátora než standardního vojáka.\nNamísto přímého útoku se snaží nepřátelské jednotky rozdělovat, izolovat jednotlivce a následně je zneškodnit. Zvláštní pozornost zasluhuje skutečnost, že své oběti často neusmrcuje okamžitě, ale pokouší se je omráčit, znehybnit a odvléct z bojiště.\nÚčel těchto únosů zůstává neznámý. Dosud nebyl potvrzen návrat žádného z takto zajatých vojáků.\n\nFYZIOLOGIE A VÝBAVA: Ještěřan Velitel disponuje mohutným tělem pokrytým silnými šupinami, které poskytují značnou přirozenou ochranu. Na rozdíl od běžných příslušníků svého druhu používá kompletní bojovou zbroj z neidentifikované slitiny, která výrazně zvyšuje jeho odolnost vůči konvenčním zbraním.\nJeho výstroj zahrnuje pokročilý optický systém integrovaný do ochranných brýlí. Jejich přesná funkce není známa, ale velitelské jednotky byly pozorovány při efektivním vedení boje i za plného denního světla.\nNejnebezpečnějším prvkem jeho vybavení je aktivní maskovací zařízení, které dokáže téměř dokonale skrýt jeho tělo před vizuálním pozorováním. Zda technologie ovlivňuje také tepelné a radarové systémy, nebylo dosud potvrzeno.\nHlavní výzbroj tvoří pokročilá plazmová puška. Kromě střelných zbraní využívá své obrovské čelisti, drápy a fyzickou sílu k přemožení protivníků.\nJeho vysoká inteligence naznačuje, že se nejedná pouze o silnějšího vojáka, ale o specializovaného lovce schopného plánovat přepadení, využívat slabiny protivníka a koordinovat ostatní jednotky.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní fyzická odolnost, zesílené pancéřování, aktivní neviditelnost, vysoká inteligence, přesná střelba, schopnost přepadení, efektivní boj za denního světla, schopnost zneškodňovat a unášet živé cíle.\n- Slabiny: Nižší přirozená rychlost pohybu, závislost na maskovacím zařízení, možné krátkodobé narušení maskování při útoku nebo fyzickém kontaktu. Další slabiny nebyly potvrzeny.\n- Doporučený postup: Za žádných okolností nedovolit rozdělení družstva. Udržovat nepřetržitý vizuální kontakt mezi vojáky a pravidelně kontrolovat okolní prostor. Při podezření na přítomnost maskované jednotky využívat pohybové senzory a plošné průzkumné prostředky. Zmizení jediného člena družstva považovat za bezprostřední ohrožení celé jednotky.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Viděli jsme ho stát na kopci. Obrovský ještěr v pancíři. Pak prostě zmizel. Mysleli jsme, že se stáhl, jenže o pár minut později jsme ztratili spojení s naším zadním střelcem. Našli jsme jen jeho pušku. Potom zmizel další. Nikdo nic neslyšel. Teprve když jsme se stáhli na otevřené prostranství, zahlédl jsem v dálce, jak něco obrovského táhne našeho seržanta do lesa. Byl pořád naživu. Snažil se křičet, ale nemohl. Ta věc ho odnesla, jako by nic nevážil. A víte, co je nejhorší? Mám pocit, že nás ten parchant celou dobu jen zkoušel.\" - Výpověď jediného přeživšího člena průzkumného družstva Bravo-6, utajovaná zpráva Velitelství pozemních obranných sil"],
	"lihnoun": ["Líhavec", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: LÍHAVEC. Klasifikace: Mimozemská parazitická biologická útočná jednotka. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - teroristická a reprodukční jednotka invazních sil.\n\nPOPIS HROZBY: Líhavec představuje jednu z nejděsivějších forem mimozemské biologické agrese zaznamenané na území Země. Nejde pouze o útočnou jednotku, ale o živý nástroj šíření dalších nepřátelských organismů.\nPrimární funkcí Líhavce je napadnout živý cíl, znehybnit jej a implantovat do jeho těla vejce. Z nich se následně vyvíjí nové organismy, které se rodí přímo z útrob hostitele. Proces je extrémně brutální a ve všech známých případech končí smrtí napadeného jedince.\nLíhavec je zjevně stvořen k vyvolávání paniky a psychického zhroucení. Jeho samotná přítomnost na bojišti představuje nejen fyzické, ale i morální ohrožení. Vojáci, kteří vědí, co tato bytost dokáže, často reagují známkami silného stresu ještě před přímým kontaktem.\n\nFYZIOLOGIE A VÝBAVA: Tělo Líhavce je tvořeno odolnou, tmavou a slizkou tkání, která je na mnoha místech chráněna tvrdým chitinovým povrchem. Ten poskytuje vysokou ochranu proti běžným střelným zbraním a zároveň zachovává tvorovi značnou pohyblivost.\nJednotka je rychlá, obratná a navzdory své velikosti se pohybuje překvapivě plynule. Dlouhé končetiny zakončené drápy jí umožňují prudké výpady, uchopení kořisti a její následné znehybnění.\nNa zádech nese soustavu chapadlovitých orgánů, které pravděpodobně slouží jak k manipulaci s obětí, tak k procesu implantace. Tyto orgány jsou propojeny s vakovitými strukturami nesoucími reprodukční materiál.\nHlava je vybavena mohutnými čelistmi plnými ostrých zubů, které slouží k trhání tkání i k zastrašování. Celková anatomie naznačuje, že Líhavec není určen pro dlouhé přestřelky, ale pro rychlý útok, fyzické přemožení a biologickou kontaminaci cíle.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Vysoká odolnost, chitinová ochrana, značná rychlost, silný psychologický účinek, schopnost znehybnit cíl, parazitická reprodukce prostřednictvím hostitele.\n- Slabiny: Nutnost přímého kontaktu s cílem při implantaci, závislost na fyzickém přemožení oběti, pravděpodobná zranitelnost měkčích slizkých částí mezi chitinovými pláty.\n- Doporučený postup: Za žádných okolností nedovolit jednotce přiblížit se na dosah. Napadeného vojáka okamžitě izolovat a zabezpečit. V případě ztráty člena družstva předpokládat možnost implantace. Při střetu využívat soustředěnou palbu a nepodceňovat ani jednotlivý exemplář.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Nejdřív jsme si mysleli, že je to jen další bestie. Pak jsme našli Nováka. Ještě žil. Nemohl mluvit, jen se zmítal a snažil se něco dostat ze sebe ven. Když jsme rozřízli vestu, jeho břicho se pohnulo. Už jsme mu nemohli pomoct. Jestli někde uvidíte Líhavce, nestřílíte jen kvůli sobě. Střílíte kvůli všemu, co by mohlo přijít po něm.\" - Výpověď polního medika 3. obranného oddílu, utajovaná zpráva Velitelství pozemních obranných sil"],
	"zombie": ["Nakažený", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: NAKAŽENÝ. Klasifikace: Infikovaný lidský hostitel / přechodná biologická fáze. Stupeň ohrožení: VYSOKÝ. Status: Nepřátelský - biologicky kompromitovaný nosič mimozemského organismu.\n\nPOPIS HROZBY: Nakažený je lidský hostitel infikovaný reprodukčním zárodkem Líhavce. Nejde ještě o plně přeměněnou mimozemskou jednotku, ale o přechodné stádium mezi živým člověkem a biologickým inkubátorem.\nV této fázi hostitel postupně ztrácí kontrolu nad vlastním tělem i myslí. Ve většině zaznamenaných případů vykazuje známky extrémní bolesti, dezorientace, omezené komunikace a narůstající agresivity. Výsledné chování často připomíná primitivní \"živou mrtvolu\" - jedinec se pohybuje nekoordinovaně, působí otupěle, ale může být nečekaně nebezpečný při přiblížení.\nKonečné stadium infekce končí protržením těla hostitele a zrozením nového organismu. Tento proces je vždy smrtelný.\n\nFYZIOLOGIE A VÝBAVA: Tělo Nakaženého nese jasné známky postupující vnitřní invaze. V oblasti břicha se vytváří výrazná deformace způsobená růstem mimozemských vajec nebo zárodků. Hostitel bývá shrbený, pohybuje se trhavě a často si instinktivně chrání zasaženou oblast.\nPleť má nezdravý, zašedlý nebo našedle bledý odstín. Obličej bývá zkřivený bolestí, oči skelné nebo nepřítomné. V pozdějších fázích může dojít k výraznému úpadku motoriky i psychických funkcí.\nNakažený obvykle nenosí žádnou zvláštní výzbroj. Nebezpečí nepředstavuje jen fyzickým kontaktem, ale především tím, co v sobě ukrývá. Každý takový jedinec je v podstatě chodící inkubační schránkou pro vznik další nepřátelské entity.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Psychologický dopad na personál, nepředvídatelné chování, možnost napadnout nepřítele v zoufalém stavu, představuje biologickou hrozbu i po zneškodnění.\n- Slabiny: Omezená koordinace, výrazně snížená bojová efektivita, pomalejší reakce, vysoká fyzická zátěž způsobená infekcí.\n- Doporučený postup: Každého podezřelého jedince okamžitě izolovat. Zabránit přímému kontaktu bez ochranných prostředků. Pokud je potvrzena pokročilá fáze infekce, považovat hostitele za kritické biologické riziko. Manipulaci s tělem provádět pouze ve specializovaném režimu biologického ohrožení.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Pořád to byl člověk. Aspoň na chvíli. Dýchal, díval se na nás a pokoušel se něco říct. Ale v očích už nebyl on. Jen bolest. Břicho se mu hýbalo, jako by pod kůží něco žilo. Když jsme pochopili, co se děje, bylo pozdě. Jestli někdo vypadá jako přeživší, ještě to neznamená, že ho můžeme zachránit.\" - Záznam polního zdravotníka, biologicky kontaminovaná zóna, utajovaná zpráva Velitelství pozemních obranných sil"],
	"bijec": ["Bijec", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: BIJEC. Klasifikace: Mimozemská geneticky modifikovaná těžká útočná jednotka. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - elitní bojová jednotka invazních sil.\n\nPOPIS HROZBY: Bijec představuje jednu z nejnebezpečnějších dosud zaznamenaných pozemních jednotek mimozemských invazních sil. Na rozdíl od ostatních nepřátelských organismů, které často zastávají specializované role, byl Bijec zjevně vytvořen za jediným účelem - vyhledat nepřítele, překonat jeho obranu a zlikvidovat jej.\nTato geneticky modifikovaná bytost vzdáleně připomíná člověka, avšak její anatomie vykazuje extrémní svalový rozvoj, abnormální tělesné proporce a známky rozsáhlých biologických úprav.\nPřes svou mohutnou postavu vykazuje Bijec překvapivě vysokou inteligenci a schopnost taktického rozhodování. Dokáže vyhodnocovat bojovou situaci, využívat krytí, identifikovat prioritní cíle a přizpůsobovat své chování nepřátelskému odporu.\nNení to bezmyšlenkovité monstrum. Je to dokonale vycvičená a pravděpodobně geneticky naprogramovaná válečná mašina.\n\nFYZIOLOGIE A VÝBAVA: Bijec disponuje mimořádně vyvinutou svalovou strukturou, extrémní fyzickou silou a organismem schopným snášet značné poškození. Jeho tělo vykazuje výrazně vyšší odolnost než běžná lidská anatomie.\nCelý organismus je chráněn těžkou syntetickou zbrojí z dosud neidentifikovaného materiálu, která přesně kopíruje anatomii svého nositele. Zbroj pravděpodobně poskytuje nejen balistickou ochranu, ale také podporuje pohyb a fyzický výkon jednotky.\nNavzdory své mohutnosti se Bijec pohybuje překvapivě koordinovaně. Je schopen rychlých reakcí, přesného zaměřování a účinného boje na krátkou i střední vzdálenost.\nHlavní výzbroj tvoří výkonná energetická puška, která v kombinaci s jeho fyzickou silou představuje vážné nebezpečí pro pěchotu i opevněné pozice.\nPozorování naznačují, že Bijec nevykazuje strach ani běžné reakce na bolest. Přesto si zachovává dostatečnou inteligenci k tomu, aby se vyhnul zbytečnému riziku a pokračoval v boji s maximální efektivitou.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní fyzická odolnost, vysoká síla, těžké syntetické pancéřování, taktická inteligence, přesná střelba, vysoká bojová efektivita, schopnost samostatného rozhodování, minimální reakce na bolest.\n- Slabiny: Velká tělesná silueta, omezená pohyblivost ve stísněných prostorách, pravděpodobná závislost některých obranných systémů na funkčnosti syntetické zbroje. Další slabiny zatím nebyly potvrzeny.\n- Doporučený postup: Vyhnout se přímému střetu jednotlivých vojáků. Nasazovat koordinovanou palbu více jednotek a těžší výzbroj. Nepodceňovat schopnost Bijce takticky reagovat na změny situace. Prioritně zabránit jeho proniknutí do obranných pozic. V případě ztráty palebné převahy doporučen okamžitý organizovaný ústup.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Když se objevil, mysleli jsme, že je to nějaký jejich obrněný robot. Vypálili jsme na něj všechno, co jsme měli. Kulky se odrážely od pancíře a on šel dál. Pak se zastavil. Ne proto, že bychom ho zranili. Zastavil se, protože pochopil, odkud střílíme. Obešel naše postavení, dostal se nám do boku a během minuty zlikvidoval celé kulometné družstvo. Ten parchant přemýšlel. A co bylo horší, přemýšlel rychleji než my. Jestli tohle není jejich nejsilnější pěchota, tak nás Bůh ochraňuj.\" - Výpověď přeživšího poručíka 9. obranného praporu, utajovaná zpráva Velitelství pozemních obranných sil"],
	"drtic": ["Drtič", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: DRTIČ. Klasifikace: Mimozemská těžká úderná jednotka pro boj zblízka, pravděpodobně příslušník druhu Bijců. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - útočná jednotka invazních sil.\n\nPOPIS HROZBY: Drtič byl poprvé zaznamenán v posádkách lodí, které přepravují Bijce. Na první pohled je k nerozeznání od běžného Bijce, liší se však tmavým, téměř černým pancířem a rudě žhnoucími spoji zbroje.\nNa rozdíl od svých druhů nenosí žádnou střelnou zbraň. Jeho jedinou zbraní je vlastní tělo.\nDrtič nevyhledává kryt a neopětuje palbu. Jakmile zjistí polohu nepřítele, vydá ohlušující řev a vyrazí přímo proti němu. Neuhýbá, nezastavuje se a nereaguje na zásahy, které by srazily jakéhokoliv jiného tvora.\nPřeživší popisují jeho útok jako srážku s vozidlem. Rány pěstí a hlavou prorážejí ochranné vesty a lámou kosti i přes plnou bojovou výstroj.\n\nFYZIOLOGIE A VÝBAVA: Tělesná stavba odpovídá Bijcům, svalová hmota je však ještě mohutnější, zejména v oblasti ramen, paží a šíje. Pancíř je těžší a hustší než u běžných Bijců a pokrývá i místa, která bývají u střelců volná.\nPozorování naznačují, že Drtiči nejsou samostatným druhem. Může se jednat o zvláštní bojovou kastu, specializovaný výcvik nebo cílenou genetickou úpravu příslušníků stejného národa.\nPřes svou hmotnost se v rozběhu pohybuje znepokojivě rychle. V úzkých chodbách a místnostech je jeho útok téměř nemožné zastavit.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní fyzická síla, těžké pancéřování, prudký rozběh, minimální reakce na bolest a zásahy, ničivé údery zblízka.\n- Slabiny: Nemá střelnou zbraň a musí se k cíli dostat. Na otevřeném prostranství je vystaven soustředěné palbě po celou dobu rozběhu. Velká silueta. Další slabiny zatím nebyly potvrzeny.\n- Doporučený postup: Nenechat ho přiblížit. Zahájit palbu na co největší vzdálenost a soustředit ji. Neustupovat do slepých místností a chodeb. Při rozběhu se rozestoupit, aby nezasáhl více vojáků najednou.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Ten druhý neměl pušku. Říkal jsem si, že máme štěstí. Pak zařval a rozběhl se. Měl v sobě půl zásobníku, když doběhl k Novákovi. Jedna rána. Novák letěl přes celou místnost a už nevstal. My ostatní jsme střílet nepřestali, dokud nepadl. Nikdy jsem neviděl nic, co by se nebálo. Tohle se nebálo vůbec.\" - Výpověď desátníka 4. zásahové čety, utajovaná zpráva Velitelství pozemních obranných sil"],
	"bijec_velitel": ["Bijec velitel", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: BIJEC VELITEL. Klasifikace: Mimozemská geneticky modifikovaná elitní těžká útočná jednotka. Stupeň ohrožení: KATASTROFICKÝ. Status: Nepřátelský - velitelská bojová jednotka invazních sil.\n\nPOPIS HROZBY: Bijec Velitel představuje pokročilejší, silnější a výrazně nebezpečnější variantu standardního Bijce. Pokud je běžný Bijec považován za dokonalý nástroj přímé likvidace, tato velitelská verze je jeho ještě brutálnější evolucí - bojovým organismem navrženým nejen k ničení nepřítele, ale i k vedení ostatních útočných jednotek.\nNa bojišti působí jako živé beranidlo, morální opora invazních sil a mobilní centrum taktické koordinace. Zatímco běžný Bijec je schopen samostatného rozhodování, Bijec Velitel navíc vykazuje velitelské instinkty a schopnost ovlivňovat průběh střetu ve větším měřítku.\nJeho přítomnost výrazně zvyšuje agresivitu a bojovou výkonnost spojeneckých jednotek. Při střetu byl opakovaně zaznamenán jeho mohutný řev, který zjevně neslouží pouze k zastrašení nepřítele, ale zároveň funguje jako signál povzbuzující spojence k vyššímu nasazení.\nPokud není zlikvidován dostatečně rychle, dokáže navázat spojení s dalšími invazními silami a přivolat posily, čímž může původně zvládnutelný střet přerůst v katastrofální situaci.\n\nFYZIOLOGIE A VÝBAVA: Bijec Velitel má ještě robustnější tělesnou konstrukci než běžné varianty. Jeho svalová hmota, hustota kosterní struktury a celková odolnost byly zjevně dále posíleny genetickými i biomechanickými úpravami.\nJe chráněn zesílenou syntetickou zbrojí z neznámého materiálu, která poskytuje vyšší ochranu proti střelným i energetickým zbraním. Pancíř je silnější, lépe členěný a pravděpodobně vybaven pokročilejšími vnitřními podpůrnými systémy.\nNa předloktí nese integrovaný velitelský ovládací přístroj, jehož účel není zcela objasněn. Předpokládá se, že zařízení slouží ke koordinaci jednotek, přenosu taktických dat a vyvolání posil.\nHlavní výzbroj tvoří těžká energetická zbraň vysokého výkonu, vhodná k ničení pěchoty, krytých pozic i lehce obrněných cílů. V boji zblízka spoléhá na obrovskou sílu, pancéřovanou tělesnou konstrukci a bezohlednou brutalitu.\nNa rozdíl od běžných Bijců vykazuje nejen taktickou inteligenci, ale i schopnost vědomě řídit tempo boje a využívat psychologický tlak proti nepříteli.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní odolnost, zesílená syntetická zbroj, vysoká síla, velitelská inteligence, schopnost povzbuzovat spojence, těžká energetická výzbroj, vysoká bojová efektivita, možnost přivolání posil.\n- Slabiny: Velká silueta, omezená obratnost v úzkém prostoru, vysoká priorita cíle - po jeho eliminaci může dojít k poklesu koordinace nepřátelských sil, pravděpodobná závislost velitelských funkcí na integrovaném ovládacím zařízení.\n- Doporučený postup: Eliminace Bijce Velitele musí být absolutní prioritou. Nedovolit mu prodlužovat střet, vydávat velitelské povely ani přivolat podporu. Zaměřit palbu na ovládací modul na předloktí a spoje pancéřování. Při jeho přítomnosti počítat se zvýšenou agresivitou všech okolních nepřátelských jednotek.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Mysleli jsme, že už horší verze toho monstra neexistuje. Pak jsme uslyšeli ten řev. Nebyl to jen zvuk - bylo to jako rozkaz. Všechno kolem něj se dalo do pohybu, jako by najednou dostali novou sílu. Ten obrněný parchant šel přímo proti nám, zatímco ostatní nás obcházeli ze stran. Když jsme ho nedokázali složit hned, aktivoval něco na ruce. O sedm minut později se z lesa začaly valit další jednotky. V tu chvíli nám došlo, že jestli toho prevíta nezabiješ včas, nezabíjíš už jen jeho. Podepisuješ rozsudek smrti celé své jednotce.\" - Záznam přeživšího seržanta 14. obranné skupiny, utajovaná zpráva Velitelství pozemních obranných sil"],
	"nador": ["Nádor", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: NÁDOR. Klasifikace: Mimozemský autonomní biologický orgán. Stupeň ohrožení: KRITICKÝ. Status: Nepřátelský - regenerativní biologická útočná jednotka invazních sil.\n\nPOPIS HROZBY: Nádor představuje jednu z nejpodivnějších a nejnebezpečnějších biologických jednotek mimozemských invazních sil. Na rozdíl od ostatních známých organismů se nejedná o plnohodnotného živočicha v běžném slova smyslu, ale o samostatně fungující, levitující orgán, schopný aktivního pohybu, vyhledávání nepřátel a přímého útoku.\nJeho původ zůstává neznámý. Předpokládá se, že jde o uměle vypěstovanou biologickou zbraň, která ke svému fungování nepotřebuje žádné další tělesné orgány.\nNejznepokojivější vlastností Nádoru je jeho mimořádná schopnost obnovy. Zaznamenané případy naznačují, že i po zdánlivém usmrcení dokáže po určité době znovu obnovit životní funkce a pokračovat v útoku.\nStandardní střelné zbraně proto představují pouze dočasné řešení. Jednotka, která byla jednou zneškodněna, se může znovu objevit v nejméně očekávaném okamžiku.\n\nFYZIOLOGIE A VÝBAVA: Tělo Nádoru tvoří nepravidelná masa organické tkáně pokrytá množstvím vystouplých cév, pulzujících výrůstků a slizkých membrán. Jeho povrch neustále vykazuje drobné kontrakce, jako by celý organismus tvořil jediný obrovský sval.\nZe spodní části vyrůstají dlouhá chapadla, která pravděpodobně slouží k udržování rovnováhy a manipulaci s okolními předměty. Samotný mechanismus levitace zůstává neobjasněn.\nPrimární útočnou schopností je vystřikování vysoce koncentrované kyseliny, kterou organismus dokáže pod značným tlakem vypudit přímo na nepřátelský cíl.\nTato agresivní biologická sloučenina vykazuje mimořádné korozivní vlastnosti. Dokáže během krátké doby narušovat ochranné materiály, kovové konstrukce i organickou tkáň. Běžná pěchotní výstroj proti ní neposkytuje spolehlivou ochranu.\nNejvětší hrozbou je však regenerativní mechanismus, který umožňuje organismu obnovit životní funkce i po rozsáhlém poškození.\nDosavadní bojová pozorování naznačují, že definitivní likvidace je možná pouze úplným roztrháním biologické struktury prostřednictvím výbušnin nebo jiné explozivní zbraně.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Schopnost levitace, vysoce korozivní kyselinový útok, mimořádná regenerace, schopnost opětovného oživení po zdánlivé smrti, nezávislé biologické fungování.\n- Slabiny: Omezená pohyblivost ve stísněném prostředí, měkká organická struktura, kritická zranitelnost explozivním poškozením, které způsobí úplné roztrhání těla.\n- Doporučený postup: Udržovat dostatečnou vzdálenost a zabránit přímému zásahu kyselinou. Konvenční palbu považovat pouze za prostředek dočasného zneškodnění. Pro trvalou eliminaci používat výhradně výbušné nebo explozivní zbraně schopné roztrhat organismus na kusy. Zneškodněné exempláře nepovažovat za definitivně mrtvé, dokud nebyla jejich biologická struktura zcela zničena.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Zasáhli jsme tu věc snad dvacetkrát. Spadla na zem a přestala se hýbat. Mysleli jsme, že je po všem. Pak začala znovu pulzovat. Nejdřív pomalu, potom rychleji. Než jsme stačili zareagovat, vznesla se a vystříkla na nás tu svou kyselinu. Prožrala se pancířem našeho transportéru jako papírem. Nakonec ji dostal granátometčík. Roztrhal ji na kusy. Teprve potom zůstala ležet. Jestli mám něco říct těm, co půjdou po nás, tak jedině tohle: Dokud z té věci něco zbývá, pořád ještě žije.\" - Výpověď přeživšího člena 6. mechanizované hlídky, utajovaná zpráva Velitelství pozemních obranných sil"],
	"ohnivec": ["Ohnivec", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: OHNIVEC. Klasifikace: Mimozemská termobiologická destrukční jednotka. Stupeň ohrožení: EXTRÉMNÍ. Status: Nepřátelský - specializovaná demoliční a vyhledávací jednotka invazních sil.\n\nPOPIS HROZBY: Ohnivec představuje mimořádně nebezpečný biologický organismus, jehož primární funkcí je systematická likvidace opevněných pozic, obranných struktur a podzemních zařízení.\nNavzdory relativně malým rozměrům a extrémně pomalému pohybu disponuje ničivým potenciálem, který výrazně převyšuje většinu dosud zaznamenaných mimozemských pozemních jednotek.\nOhnivec není určen k pronásledování nepřítele ani k přímým střetům s pohyblivými cíli. Jeho účelem je postupovat vpřed a zničit vše, co mu stojí v cestě. Nezastaví jej beton, pancéřové dveře ani nejodolnější slitiny používané lidskou armádou.\nZvláštní pozornost zasluhuje jeho schopnost vyhledávat skryté podzemní objekty. Ohnivec je vybaven neznámým seismickým smyslem, díky němuž dokáže zaznamenávat vibrace hluboko pod zemským povrchem.\nPředpokládá se, že mimozemské síly tyto organismy využívají k odhalování utajených vojenských základen, bunkrů a dalších obranných zařízení, jejichž polohu nelze snadno zjistit běžným průzkumem.\n\nFYZIOLOGIE A VÝBAVA: Tělo Ohnivce tvoří kompaktní masa šedivé organické tkáně pokrytá silnými, tepelně odolnými membránami. Pod jejich povrchem je patrný intenzivní oranžovožlutý žár, který prostupuje celým organismem.\nVnitřní struktury pravděpodobně fungují jako biologická pec, v níž dochází k vytváření a udržování extrémních teplot. Ohnivec dokáže tuto energii soustředit a následně uvolnit v podobě vysoce koncentrovaného tepelného výboje, schopného propalovat i nejsilnější ochranné materiály.\nPovrch organismu je na několika místech vybaven tvrdými výrůstky, jejichž přesná funkce zůstává neznámá. Mohou sloužit k odvádění přebytečné energie nebo ke stabilizaci vnitřního žáru.\nOhnivec se pohybuje mimořádně pomalu a nevykazuje téměř žádnou snahu vyhýbat se překážkám. Namísto jejich obcházení je jednoduše ničí.\nNejzajímavější vlastností organismu je seismické vnímání. Dokáže zachytit a rozlišovat vibrace procházející horninami, půdou a pravděpodobně i rozsáhlými podzemními konstrukcemi. Tato schopnost z něj činí mimořádně nebezpečný nástroj při vyhledávání skrytých lidských základen.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní tepelný výkon, schopnost propalovat nejodolnější materiály, vysoká tepelná odolnost, seismické vyhledávání podzemních objektů, mimořádná účinnost proti opevněním, schopnost systematické destrukce infrastruktury.\n- Slabiny: Extrémně nízká rychlost pohybu, omezená schopnost pronásledovat pohyblivé cíle, výrazná tepelná stopa usnadňující detekci. Další fyziologické slabiny zatím nebyly potvrzeny.\n- Doporučený postup: Při identifikaci Ohnivce v blízkosti vojenského zařízení vyhlásit nejvyšší stupeň ohrožení. Zabránit jeho přiblížení k obranným strukturám a podzemním komplexům. Nepokoušet se jej zastavit pomocí běžných fyzických překážek. Prioritně využívat útoky z bezpečné vzdálenosti a vyhnout se přímému vystavení tepelnému výboji.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Byla to jen malá hromada masa. Sotva se to hýbalo. Smáli jsme se, že jim snad došli pořádní vojáci. Pak se ta věc zastavila nad naším bunkrem. Začala zářit. Nejdřív červeně, potom žlutě, až se na ni nedalo dívat. Beton pod ní se začal tavit. Ocelové výztuhy tekly jako vosk. Za necelou minutu se propálila stropem do podzemního skladu. Celý komplex zachvátil požár. Víte, co mě děsí nejvíc? Ta věc se vůbec nepokoušela hledat vchod. Prostě věděla, že jsme pod ní. A věděla přesně, kde má začít.\" - Výpověď přeživšího technika podzemního obranného komplexu Delta-9, utajovaná zpráva Velitelství pozemních obranných sil"],
	"myslodej": ["Mysloděj", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: MYSLODĚJ. Klasifikace: Mimozemská elitní psionická velitelská jednotka. Stupeň ohrožení: KATASTROFICKÝ. Status: Nepřátelský - vrchní koordinátor a strategický velitel invazních sil.\n\nPOPIS HROZBY: Mysloděj představuje dosud nejvyšší identifikovanou úroveň mimozemské velitelské hierarchie. Tyto záhadné, neustále levitující bytosti disponují psychickými schopnostmi, které dalece přesahují vše, s čím se lidské ozbrojené síly dosud setkaly.\nNa rozdíl od ostatních invazních jednotek, které se spoléhají na fyzickou sílu, technologickou převahu nebo početní výhodu, Mysloděj představuje absolutní nadvládu nad myslí protivníka.\nJeho hlavní funkcí je koordinace rozsáhlých mimozemských formací, řízení bojových operací a ovlivňování chování nepřátelských sil. Předpokládá se, že jediný Mysloděj dokáže současně ovládat nebo koordinovat stovky podřízených organismů.\nZvláště znepokojivá je jeho schopnost zasahovat přímo do lidského vědomí. Dokáže manipulovat s myšlenkami, vytvářet přesvědčivé iluze a přimět jednotlivce jednat proti vlastní vůli.\nPřítomnost Mysloděje na bojišti může znamenat, že mimozemská invaze přešla od lokálních útoků k rozsáhlé strategicky koordinované operaci.\n\nFYZIOLOGIE A VÝBAVA: Mysloděj má humanoidní postavu zahalenou v dlouhém tmavě fialovém rouchu, které zcela zakrývá jeho skutečnou anatomii. Pod kapucí není možné běžným pozorováním rozeznat obličej. Z temnoty vystupují pouze nepravidelné projevy fialové psionické energie.\nJeho ruce jsou neúměrně krátké, nedostatečně vyvinuté a téměř dokonale černé. Celková fyzická konstrukce působí křehce a nevhodně pro jakýkoliv přímý boj.\nTento nedostatek však zcela kompenzuje mimořádně rozvinutými psionickými schopnostmi.\nMysloděj dokáže pronikat do vědomí živých organismů, ovlivňovat jejich rozhodování, narušovat smyslové vnímání a vytvářet iluze, které oběť nedokáže snadno odlišit od reality.\nMezi jeho nejnebezpečnější schopnosti patří přímé mentální ovládnutí protivníka, při kterém může dočasně převzít kontrolu nad jeho jednáním. Takto ovlivnění vojáci mohou představovat bezprostřední nebezpečí pro vlastní jednotku.\nMysloděj rovněž disponuje schopností teleportace, která mu umožňuje okamžitě měnit pozici, uniknout z nebezpečí nebo se objevit na strategicky výhodném místě.\nJeho levitace a manipulace s okolními předměty naznačují rozsáhlé možnosti psychokinetického působení.\nNení známo, zda Mysloděj používá nějakou technologii zesilující jeho schopnosti, nebo zda všechny tyto jevy vycházejí přímo z jeho biologické podstaty.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní psionická síla, ovládání mysli, vytváření iluzí, narušování smyslového vnímání, teleportace, levitace, strategická inteligence, koordinace rozsáhlých invazních sil.\n- Slabiny: Křehká fyzická anatomie, pravděpodobně nízká odolnost vůči přímému fyzickému poškození. Další slabiny nebyly potvrzeny.\n- Doporučený postup: Přítomnost Mysloděje okamžitě hlásit vrchnímu velení. Nepovažovat vizuální ani zvukové informace za spolehlivé. Při podezření na mentální ovlivnění ověřovat identitu a rozkazy prostřednictvím nezávislých komunikačních kanálů. Zamezit přímému kontaktu a upřednostnit eliminaci z bezpečné vzdálenosti. Počítat s možností okamžité teleportace cíle.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Nikdy na nás nevystřelil. Ani jednou. Jen se vznášel nad zemí a díval se naším směrem. A pak začaly hlasy. Nejdřív jsem slyšel svou matku. Byla mrtvá už patnáct let. Volala mě domů. Vedle mě začal Harris plakat, protože prý viděl svou dceru. Náš kapitán najednou vytáhl pistoli a namířil na nás. Říkal, že jsme nepřátelé. Pak jsem toho tvora uviděl přímo před sebou. Byl tak blízko, že bych se ho mohl dotknout. Ale nemohl jsem se pohnout. A v hlavě se mi ozval hlas. Nebyl můj. Řekl jen: 'Vaše planeta už není vaše.' Potom zmizel. Když jsem se probral, všichni ostatní byli mrtví. Nevím, jestli je zabil on, nebo jsme se zabili navzájem.\" - Výpověď jediného přeživšího důstojníka operace Tiché nebe, přísně tajná zpráva Velitelství pozemních obranných sil"],
	"kolos": ["Kolos", "VOJENSKÁ DATABÁZE - NEZNÁMÉ ENTITY\nKrycí označení: KOLOS. Klasifikace: Mimozemská autonomní těžká mechanizovaná jednotka. Stupeň ohrožení: KATASTROFICKÝ. Status: Nepřátelský - těžký bojový stroj invazních sil.\n\nPOPIS HROZBY: Kolos představuje jeden z nejnebezpečnějších mechanických bojových prostředků mimozemských invazních sil. Jedná se o mohutnou, pavoukovitě konstruovanou válečnou mašinerii, jejíž jedinou známou funkcí je vyhledávání a likvidace nepřátelských jednotek.\nNa rozdíl od biologických organismů není Kolos řízen živou posádkou. Disponuje autonomní strojovou inteligencí, která mu umožňuje samostatně vyhodnocovat situaci, vybírat prioritní cíle a koordinovat vlastní pohyb i palbu.\nNavzdory obrovským rozměrům vykazuje překvapivou rychlost a obratnost. Nejznepokojivější vlastností je však téměř neslyšitelný pohyb. Kolos dokáže překonávat rozsáhlé vzdálenosti bez výrazných mechanických zvuků, což značně komplikuje jeho včasnou identifikaci.\nZaznamenány byly také případy, kdy se tyto stroje pohybovaly po svislých stěnách budov a jiných konstrukcích. Tato schopnost jim umožňuje obcházet obranné linie a útočit ze směrů, které lidské jednotky běžně nepovažují za přístupné těžké technice.\n\nFYZIOLOGIE A VÝBAVA: Kolos je tvořen rozsáhlou soustavou mechanických částí chráněných těžkým pancéřováním z dosud neidentifikované mimozemské slitiny.\nJeho konstrukce vzdáleně připomíná obrovského pavouka. Osm dlouhých mechanických končetin umožňuje rychlý pohyb v členitém terénu, překonávání překážek a stabilní vedení palby i na téměř svislých plochách.\nMechanismus, který umožňuje tak mohutnému stroji pohybovat se prakticky bezhlučně, zůstává neznámý. Předpokládá se využití pokročilých tlumicích systémů nebo technologie, která výrazně omezuje mechanické vibrace.\nHlavní výzbroj tvoří těžký plazmový kanón umístěný na horní části trupu, schopný zasahovat obrněná vozidla, opevněné pozice a rozsáhlejší cíle.\nSekundární výzbroj představuje dvojice rychlopalných plazmových kulometů, které slouží především k likvidaci pěchoty a potlačování nepřátelské palby.\nCentrální optický systém umožňuje nepřetržité sledování okolí a přesné zaměřování několika cílů současně.\nPřestože je Kolos plně mechanický, vykazuje mimořádně pokročilé taktické chování. Dokáže využívat terén, měnit útočné pozice a přizpůsobovat způsob boje aktuální situaci.\n\nTAKTICKÉ HODNOCENÍ:\n- Silné stránky: Extrémní pancéřování, vysoká rychlost, téměř neslyšitelný pohyb, schopnost šplhat po svislých plochách, autonomní strojová inteligence, těžký plazmový kanón, dvojice rychlopalných plazmových kulometů, vysoká přesnost střelby, schopnost útočit z nečekaných směrů.\n- Slabiny: Velká silueta, závislost na funkčnosti mechanických končetin a senzorových systémů, pravděpodobná zranitelnost pohyblivých spojů. Další konstrukční slabiny zatím nebyly potvrzeny.\n- Doporučený postup: Při identifikaci Kolosu okamžitě vyhlásit nejvyšší stupeň bojové pohotovosti. Nepovažovat výškové budovy ani vertikální překážky za bezpečné krytí. Využívat těžké protitankové zbraně a koordinovanou palbu. Prioritně se zaměřit na pohybové mechanismy a senzorové systémy. V případě nedostatečné palebné síly doporučen okamžitý ústup.\n\nZÁVĚREČNÉ UPOZORNĚNÍ: \"Slyšel jsem jen prasknutí betonu. Nic víc. Žádný motor, žádné kovové kroky, žádné hydraulické syčení. Prostě nic. Pak se nad námi něco pohnulo. Podíval jsem se nahoru a uviděl tu věc, jak visí na stěně osmipatrové budovy. Obrovský kovový pavouk. Ani nevím, jak se tam dostal. Jeho červené oko se otočilo přímo na nás. V tu chvíli jsem věděl, že nás má. Dvě spodní zbraně začaly střílet a naše obranná linie se během několika vteřin rozpadla. Když přijel tank, Kolos se prostě přesunul po fasádě, jako by gravitace vůbec neexistovala. Pak vypálil z horního kanónu. Tank zmizel v záblesku fialového světla. Nejhorší ale bylo, když střelba skončila. Ta věc se zase začala pohybovat. A znovu bylo úplné ticho.\" - Výpověď přeživšího velitele obranného stanoviště Echo-4, přísně tajná zpráva Velitelství pozemních obranných sil"],
}

# ---- base facilities ---------------------------------------------------------------------------
const FACILITIES := {
	"velin": {"name": "Velín", "cost": 0, "days": 0, "desc": "Srdce základny."},
	"hangar": {"name": "Hangár", "cost": 0, "days": 0, "desc": "Domov transportéru a stíhaček."},
	"ubikace": {"name": "Ubikace", "cost": 0, "days": 0, "desc": "Kde vojáci spí (pokud vůbec)."},
	"laborator": {"name": "Laboratoř", "cost": 500, "days": 6.0, "desc": "Každá laboratoř zrychlí výzkum o polovinu."},
	"dilna": {"name": "Dílna", "cost": 400, "days": 5.0, "desc": "Vyrábí, co jsme vyzkoumali: zbraně, pancíře, vylepšení, stroje. Každá další dílna zrychlí výrobu o polovinu."},
	"osetrovna": {"name": "Ošetřovna", "cost": 400, "days": 5.0, "desc": "Zranění se hojí dvakrát rychleji."},
	"radar": {"name": "Radar", "cost": 600, "days": 7.0, "desc": "Mise se objevují častěji a déle vydrží."},
	"cela": {"name": "Cela pro vetřelce", "cost": 450, "days": 5.0, "desc": "Prosklené kóje s poutacími křesly. Bez ní omráčený vetřelec cestu na základnu nepřežije - živé zajatce (a výslechy) jde mít jen s celou."},
	"strelnice": {"name": "Střelnice", "cost": 300, "days": 3.0, "desc": "Čtyři stanoviště, terče, bedna s municí. Na zkoušení zbraní mezi misemi."},
	"sklad": {"name": "Sklad", "cost": 250, "days": 3.0, "desc": "Regály a sudy. Každý sklad zlevní munici a granáty o 10 %."},
	# 0.57: the defences (each needs its research first)
	"silo": {"name": "Raketové silo", "cost": 700, "days": 7.0, "desc": "Šachta s protiletadlovými raketami. Brání základnu před nálety a srazí část výsadku, než dosedne."},
	"laser_vez": {"name": "Laserové věže", "cost": 900, "days": 7.0, "desc": "Velín laserových věží nad vstupem. Brání základnu před nálety a oslabí výsadek."},
	"plazma_vez": {"name": "Plazmové PVO věže", "short": "Plazmové věže", "cost": 1400, "days": 9.0, "desc": "Velín plazmových protiletadlových děl. Nejsilnější obrana proti náletům."},
	"maskovani": {"name": "Maskující jádro", "cost": 2000, "days": 12.0, "desc": "Zelené jádro z jejich technologie. Skrývá základnu před jejich senzory."},
	"psi_gen": {"name": "Psionická clona PSF-01", "short": "Psionická clona", "cost": 1600, "days": 9.0, "desc": "Stacionární generátor ochranného pole. Kdo je na základně, tomu se vetřelci do hlavy dostanou mnohem hůř - i zajatý velitel v cele."},
}
## Which research opens which facility for building.
const FACILITY_RES := {"silo": "pvo_silo", "laser_vez": "pvo_laser", "plazma_vez": "pvo_plazma", "maskovani": "maskovani", "psi_gen": "psi_clona"}
func facility_open(ft: String) -> bool:
	return not FACILITY_RES.has(ft) or researched(FACILITY_RES[ft])
const GRID_W := 6
const GRID_H := 4

# ---- shop: permanent extra allotment for every mission ------------------------------------
## (0.50: everything costs about twice as much - credits are meant to matter)
const SHOP := {
	"rifle_clip": 80, "pistol_clip": 50, "shells": 60, "slugs": 80, "beanbag": 90, "magnum_rounds": 70, "ac_clip": 160, "minigun_belt": 240,
	"rocket": 300, "rocket_ap": 380, "rocket_inc": 340, "grenade": 120, "smoke_grenade": 100, "mine": 180, "flare": 40, "medkit": 320,
	"laser_pistol": 600, "laser_rifle": 1200, "laser_cannon": 1800, "laser_minigun": 2200, "energo_nuz": 450, "savle": 900,
	"rifle": 500, "sniper": 900, "sniper_clip": 70, "shotgun": 500, "magnum": 440, "autocannon": 1200, "minigun": 1500, "rocket_launcher": 1300,
	"knife": 120, "stun_baton": 360, "scanner": 600, "nvg": 700, "plasma_rifle": 1800, "plasma_cell": 180, "plasma_pistol": 1200, "plasma_cannon": 3000, "plasma_minigun": 3200, "plasma_grenade": 400,
	"vesta": 600, "stit": 700, "stit_x": 1400, "pancir": 1300, "oblek": 2400, "sentry": 900,
}
const LOCKED_BY := {"mine": "zenijni", "sentry": "strazni_vez", "autocannon": "tezke", "ac_clip": "tezke",
	"minigun": "tezke", "minigun_belt": "tezke", "rocket_ap": "tezke", "rocket_inc": "tezke",
	"sniper": "tezke", "sniper_clip": "tezke",
	"plasma_rifle": "plazma_puska", "plasma_cell": "plazma", "plasma_pistol": "plazma_pistole", "plasma_grenade": "plazma_granat",
	"plasma_cannon": "plazma_kanon", "plasma_minigun": "plazma_minigun",
	"laser_pistol": "laser_pistole", "laser_rifle": "laser_puska", "laser_cannon": "laser_tezky",
	"laser_minigun": "laser_minigun", "energo_nuz": "energo_nuz", "savle": "savle",
	"pancir": "pancir", "stit_x": "laser", "oblek": "oblek"}
## Alien-tech items also cost Moskovium 115 (the element that powers their ships).
const SHOP_MK := {"plasma_rifle": 25, "plasma_cell": 3, "laser_cannon": 6, "laser_minigun": 6, "plasma_pistol": 12, "plasma_cannon": 40, "plasma_minigun": 40, "plasma_grenade": 4}
## ...and alloys from the wrecks (we cannot make them yet - Vetřelecké slitiny, X-MAT-001).
const SHOP_AL := {"pancir": 6, "oblek": 10, "stit_x": 4, "savle": 3, "laser_cannon": 4, "plasma_rifle": 4, "plasma_cannon": 6, "plasma_minigun": 6}
## What the team brings home from a won mission (collected automatically).
## Machines that blow up when they fall: what is left are scraps. After this many won missions
## with one shot down the workshop puts a whole one together (that counts as the body for research).
const WRECKS := {"diskoll": 2, "kolos": 2}      # (0.80: was 3 each)

const LOOT_NAMES := {"a_pistol": "Plazmová pistole vetřelců", "a_rifle": "Plazmová puška vetřelců", "a_heavy": "Těžká plazma vetřelců",
	"a_minigun": "Plazmový minigun vetřelců", "a_cannon": "Plazmové dělo vetřelců", "a_rocket": "Raketomet vetřelců", "a_mg": "Plazmový kulomet vetřelců",
	"slitiny": "Vetřelecké slitiny", "moskovium": "Moskovium 115"}
const RACE_WEAPON := {"grey": "a_pistol", "grey_velitel": "a_pistol", "levit": "a_rifle", "levit_velitel": "a_rifle", "jestetan": "a_rifle", "jestetan_velitel": "a_rifle",
	"bijec": "a_heavy", "bijec_velitel": "a_heavy", "myslodej": "a_heavy"}

# ---- places (approximate, for mission names) --------------------------------------------------
const PLACES := [
	["Vysočina", 49.5, 15.6], ["Šumava", 49.0, 13.6], ["Krkonoše", 50.7, 15.6], ["Beskydy", 49.5, 18.4],
	["Bavorsko", 48.8, 11.5], ["Sasko", 51.0, 13.5], ["Polsko", 52.2, 19.0], ["Slovensko", 48.7, 19.7],
	["Rakousko", 47.5, 14.5], ["Maďarsko", 47.2, 19.4], ["Normandie", 49.0, 0.0], ["Bretaň", 48.2, -3.0],
	["Skotsko", 57.0, -4.2], ["Irsko", 53.2, -8.0], ["Skandinávie", 61.0, 10.0], ["Finsko", 63.0, 26.0],
	["Pobaltí", 56.8, 24.0], ["Ukrajina", 49.0, 31.0], ["Rumunsko", 45.8, 24.8], ["Balkán", 43.8, 20.5],
	["Itálie", 43.0, 12.5], ["Španělsko", 40.2, -3.7], ["Maroko", 32.0, -6.0], ["Egypt", 27.0, 30.0],
	["Sahara", 23.0, 10.0], ["Kongo", -2.0, 23.0], ["Keňa", 0.5, 37.5], ["Jižní Afrika", -29.0, 25.0],
	["Turecko", 39.0, 34.0], ["Írán", 32.5, 54.0], ["Ural", 58.0, 60.0], ["Sibiř", 61.0, 95.0],
	["Kazachstán", 48.0, 67.0], ["Mongolsko", 47.0, 103.0], ["Čína", 34.0, 108.0], ["Japonsko", 36.5, 138.5],
	["Indie", 22.0, 79.0], ["Indočína", 15.0, 103.0], ["Indonésie", -2.0, 115.0], ["Austrálie", -25.0, 134.0],
	["Nový Zéland", -42.0, 172.0], ["Aljaška", 64.0, -150.0], ["Kanada", 55.0, -100.0], ["Quebec", 50.0, -72.0],
	["Nová Anglie", 43.5, -71.5], ["Texas", 31.0, -99.0], ["Nevada", 38.5, -116.5], ["Kalifornie", 37.0, -120.0],
	["Velká jezera", 44.0, -85.0], ["Mexiko", 22.0, -102.0], ["Amazonie", -5.0, -62.0], ["Andy", -15.0, -72.0],
	["Pampa", -36.0, -63.0], ["Patagonie", -46.0, -69.0], ["Brazílie", -15.0, -48.0], ["Grónsko", 72.0, -40.0],
]

var data := {}
var active := false
var viewer := false        # a co-op client looking at the host's campaign (read-only copy)
var _land: Image
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.randomize()

func _land_img() -> Image:
	if _land == null:
		_land = (load("res://assets/textures/earth_land.png") as Texture2D).get_image()
	return _land

# ---- the world of 1990 (2026-11-27, Ari: „místo na glóbu u Egypta nesedí“, „Sahara a trávník“) ----------
# earth_country.png / earth_climate.png and GeoData come from tools/geo/build_geo.py (GeoNames places,
# the 1990 states). The place of a mission is its real country (and the region of a big one), the
# ground of the mission is the climate of that place: desert, steppe/savanna, tropics, ice.
const GeoData = preload("res://scripts/geo_data.gd")
var _geo_imgs := {}
var _iso_name := {}
const REGION_MAX := 9.0          # degrees: further from every region of the country = just the country
const CLIMATES := ["", "temperate", "dry", "desert", "tropic", "ice"]

func _geo_img(which: String) -> Image:
	if not _geo_imgs.has(which):
		var t := load("res://assets/textures/earth_%s.png" % which) as Texture2D
		_geo_imgs[which] = t.get_image() if t else null
	return _geo_imgs[which]

func _geo_px(img: Image, lat: float, lon: float) -> int:
	var x := int(fposmod(lon + 180.0, 360.0) / 360.0 * img.get_width()) % img.get_width()
	var y := clampi(int((90.0 - lat) / 180.0 * img.get_height()), 0, img.get_height() - 1)
	return int(round(img.get_pixel(x, y).r * 255.0))

## Index into GeoData.COUNTRIES (-1 = open sea / nobody's ice).
func country_at(lat: float, lon: float) -> int:
	var img := _geo_img("country")
	return _geo_px(img, lat, lon) - 1 if img else -1

func country_name(lat: float, lon: float) -> String:
	var i := country_at(lat, lon)
	return String(GeoData.COUNTRIES[i][0]) if i >= 0 and i < GeoData.COUNTRIES.size() else ""

## temperate / dry (steppe, savanna) / desert / tropic / ice ("" at sea).
func climate_at(lat: float, lon: float) -> String:
	var img := _geo_img("climate")
	if img == null:
		return "temperate"
	var v := _geo_px(img, lat, lon)
	return CLIMATES[v] if v >= 0 and v < CLIMATES.size() else ""

func _country_of_iso(iso: String) -> String:
	if _iso_name.is_empty():
		for c in GeoData.COUNTRIES:
			_iso_name[String(c[1])] = String(c[0])
	return String(_iso_name.get(iso, ""))

func is_land(lat: float, lon: float) -> bool:
	var img := _land_img()
	var x := int((lon + 180.0) / 360.0 * img.get_width()) % img.get_width()
	var y := clampi(int((90.0 - lat) / 180.0 * img.get_height()), 0, img.get_height() - 1)
	return img.get_pixel(x, y).r > 0.5

## The nearest land to (lat, lon), searched in rings 0,5° apart; at the same distance the way
## `heading` points (degrees, 0 = north, as the flights fly) wins. Within the band where the missions
## are (not the poles). Returns Vector2(lat, lon); the place itself if it is land already.
func nearest_land(lat: float, lon: float, heading := 0.0) -> Vector2:
	lat = clampf(lat, -58.0, 72.0)
	if is_land(lat, lon):
		return Vector2(lat, lon)
	for ring in range(1, 160):
		var r := ring * 0.5
		var steps := clampi(ring * 6, 12, 180)
		for k in steps:
			# 0, +1, -1, +2, -2 … steps away from the heading
			var j := int((k + 1) / 2.0) * (1 if k % 2 == 1 else -1)
			var a := deg_to_rad(heading) + TAU * float(j) / float(steps)
			var la := lat + cos(a) * r
			if la < -58.0 or la > 72.0:
				continue
			var lo := fposmod(lon + sin(a) * r / maxf(0.2, cos(deg_to_rad(la))) + 180.0, 360.0) - 180.0
			if is_land(la, lo):
				return Vector2(la, lo)
	return Vector2(base_lat(), base_lon())

# ---- save / load ----------------------------------------------------------------------------------
func has_save() -> bool:
	return FileAccess.file_exists("user://campaign.cfg")

## The campaign's difficulty: chosen when it is founded, fixed until it ends.
func difficulty() -> String:
	return String(data.get("difficulty", Game.difficulty))

## How dear things are: prices of research, buildings, weapons, the Sokol (by difficulty).
func econ() -> float:
	return float({"easy": 1.0, "normal": 1.3, "veteran": 1.6}.get(difficulty(), 1.3))

## How long things take: research and construction (by difficulty).
func time_k() -> float:
	return float({"easy": 1.0, "normal": 1.25, "veteran": 1.5}.get(difficulty(), 1.25))

## (Ari 2026-11-26) "Všechno trvá věčnost": the shop is cheaper and the workshop quicker for
## everyone, and on easy research and the workshop go another 25 % faster (normal / veteran as before).
const SHOP_K := 0.8          # shop and workshop prices (credits), all difficulties
const MAKE_K := 0.67         # workshop time per piece, all difficulties
const EASY_FAST := 0.75      # research and workshop time on easy

## Research and workshop time (construction keeps time_k).
func work_k() -> float:
	return time_k() * (EASY_FAST if difficulty() == "easy" else 1.0)

## Workshop time of one piece / upgrade / craft (days at one workshop).
func make_k() -> float:
	return work_k() * MAKE_K

func research_cost(id: String) -> int:
	return int(round(float(RESEARCH[id]["cost"]) * econ() / 10.0) * 10)

func research_days(id: String) -> float:
	return float(RESEARCH[id]["days"]) * work_k()

func facility_cost(ft: String) -> int:
	return int(round(float(FACILITIES[ft]["cost"]) * econ() * bloc_k("build_cost") * (bloc_k("radar_cost") if ft == "radar" else 1.0) / 10.0) * 10)

func facility_days(ft: String) -> float:
	return ceilf(float(FACILITIES[ft]["days"]) * time_k() * bloc_k("build_time"))

func jet_price() -> int:
	return int(round(JET_PRICE * econ() / 10.0) * 10)

func new_campaign(diff := "") -> void:
	if diff == "":
		diff = Game.difficulty
	Game.difficulty = diff
	closed = false
	data = {
		"difficulty": diff, "mercs": {},
		"day": 0.0, "credits": {"easy": 1500, "normal": 1200, "veteran": 1000}.get(diff, 1200), "trust": 60, "month": 0,
		"research": {"done": [], "current": "", "progress": 0.0}, "bodies_v34": true,
		"armory": START_ARMORY.duplicate(), "orders": [], "missions": [], "next_mission": 0.15, "next_id": 1,
		"stats": {"kills": 0, "captures": 0, "missions": 0, "won": 0},
		"base": [], "log": ["Kampaň začala."], "base_pick": true,
		"flights": [], "sokol_ready": 0.0,
		"lost": false, "cid": str(randi()), "transport": "heli", "crafts": [], "built": [],
	}
	var b := []
	for i in GRID_W * GRID_H:
		b.append({"type": "", "days": 0.0})
	b[0] = {"type": "velin", "days": 0.0}
	b[1] = {"type": "hangar", "days": 0.0}
	b[GRID_W] = {"type": "ubikace", "days": 0.0}
	b[GRID_W + 1] = {"type": "laborator", "days": 0.0}
	b[2] = {"type": "dilna", "days": 0.0}
	data["base"] = b
	active = true
	save()
	_claim_mercs()

func load_campaign() -> bool:
	var cf := ConfigFile.new()
	if cf.load("user://campaign.cfg") != OK:
		return false
	data = cf.get_value("campaign", "data", {})
	closed = false
	if not data.is_empty() and not data.has("cid"):
		data["cid"] = str(randi())
	if not data.is_empty() and not data.has("bodies_v34"):
		# older saves did not keep bodies: count every race met (with kills) as one brought home
		data["bodies_v34"] = true
		data["legacy_caps"] = int(data.get("stats", {}).get("captures", 0)) > 0
		var found: Dictionary = data.get("found", {})
		if int(data.get("stats", {}).get("kills", 0)) > 0:
			for r in data.get("seen_races", []):
				found["corpse_" + String(r)] = maxi(1, int(found.get("corpse_" + String(r), 0)))
		data["found"] = found
	if not data.is_empty():
		if not data.has("difficulty"):
			data["difficulty"] = Game.difficulty     # older saves: what was set when it was loaded
		if not data.has("mercs"):
			data["mercs"] = {}
		Game.difficulty = String(data["difficulty"])
		# 0.57: "Laserové zbraně" became the base research - the pistol and rifle researched with it stay ours
		var done: Array = data.get("research", {}).get("done", [])
		if not data.has("built"):
			data["built"] = done.filter(func(r): return UPGRADES.has(String(r)))
			if "orel" in done:
				data["pelikan"] = true
		if "plazma" in done and not "plazma_puska" in done:
			done.append("plazma_puska")      # (older saves: the plasma rifle came with the plasma research)
		if "laser" in done:
			for rid in ["laser_pistole", "laser_puska"]:
				if not rid in done:
					done.append(rid)
		_merge_orders()          # (2026-11-22) the same item on several workshop lines -> one line
		_radios_out()            # (2026-12-10) radios are on the belt now, not in the armoury
		_workshop_eta()
	active = not data.is_empty()
	# (0.57) the game went down in the middle of a mission (Alt+F4, a crash): it is not waiting on
	# the globe to be tried again - it counts as lost, like walking out of it from the menu
	if active and data.has("in_mission"):
		var mid := int(data["in_mission"])
		data.erase("in_mission")
		_log("Spojení s výsadkem se přerušilo uprostřed mise. Mise se počítá jako neúspěch.")
		mission_done(mid, false, 0, 0, 0)
	if active:
		_claim_mercs()
		_final_check()
	return active

## (2026-11-27) Rudá planeta is researched and the Pelikán stands ready, but the Mars mission is not on
## the globe (the debug "all research" used to skip _add_final) - put it there. Not after the win.
func _final_check() -> void:
	if viewer or bool(data.get("won", false)) or bool(data.get("lost", false)):
		return
	if researched("ruda_planeta") and pelikan():
		_add_final()

## (0.57) Host: a mission has begun - remembered in the save until mission_done closes it.
func mission_begun(id: int) -> void:
	if not active or id < 0 or Game.autotest() != "":
		return
	data["in_mission"] = id
	save()

## The host keeps every campaign mercenary (his own and the players'): uid -> record.
## Returns the record to play with: the kept one when it is further along, else the given one
## (stored), with his own locker of THIS campaign (Game.gear_to) and the player's purse.
## (0.7x) Keyed by the soldier's id (Game.new_uid), not by his name; a fallen soldier's record is
## marked "gone" (merc_gone) and never handed out again.
func keep_merc(m: Dictionary) -> Dictionary:
	if data.is_empty():
		return m
	var nm := str(m.get("name", ""))
	var key := str(m.get("uid", ""))
	if key == "":
		key = nm
	if key == "":
		return m
	var mercs: Dictionary = data.get("mercs", {})
	var old: Dictionary = mercs.get(key, {})
	if old.is_empty() and key != nm and mercs.has(nm):
		# a record from before the ids (kept by the name): the same soldier, unless that one fell
		var legacy: Dictionary = mercs[nm]
		if not legacy.has("uid") and not legacy.get("gone", false):
			old = legacy
			mercs.erase(nm)
	if old.get("gone", false):
		old = {}
	var further := not old.is_empty() and (int(old.get("missions", 0)) > int(m.get("missions", 0)) or (int(old.get("missions", 0)) == int(m.get("missions", 0)) and int(old.get("xp", 0)) > int(m.get("xp", 0))))
	var out: Dictionary = (old if further else m).duplicate(true)
	out["uid"] = str(m.get("uid", out.get("uid", "")))
	if m.has("money"):
		out["money"] = m["money"]      # (the purse is the player's, not the record's)
	Game.gear_to(out, str(data.get("cid", "")))
	out.erase("gone")
	mercs[key] = out.duplicate(true)
	data["mercs"] = mercs
	save()
	return out

## (0.7x) Host, end of a campaign mission: who stayed there (fallen, missing) is gone from the record.
func merc_gone(m: Dictionary) -> void:
	if data.is_empty():
		return
	var key := str(m.get("uid", ""))
	if key == "":
		key = str(m.get("name", ""))
	if key == "":
		return
	var mercs: Dictionary = data.get("mercs", {})
	var rec: Dictionary = mercs.get(key, m.duplicate(true))
	rec["gone"] = true
	mercs[key] = rec
	data["mercs"] = mercs

## (0.7x) The campaign has just been loaded or founded: our soldiers' lockers of this campaign,
## and in co-op the friends' soldiers checked against the record (Net.recheck_mercs).
func _claim_mercs() -> void:
	var cid := str(data.get("cid", ""))
	var changed := false
	for m in Game.mercs:
		if Game.gear_to(m, cid):
			changed = true
	if changed:
		Game.merc = Game.mercs[Game.active]
		Game.save_merc()
	if Net.is_online() and multiplayer.is_server():
		Net.recheck_mercs()

func save() -> void:
	if closed:
		return          # (the campaign is over and its save deleted - nothing brings it back)
	var cf := ConfigFile.new()
	cf.set_value("campaign", "data", data)
	cf.save("user://campaign.cfg")

# ---- time -----------------------------------------------------------------------------------------
func date_text() -> String:
	var d := int(data["day"])
	var months := ["dubna", "května", "června", "července", "srpna", "září", "října", "listopadu", "prosince", "ledna", "února", "března"]
	var mdays := [30, 31, 30, 31, 31, 30, 31, 30, 31, 31, 28, 31]
	var m := 0
	var dd := d + 23          # (day 0 = 24. dubna 1990)
	while dd >= mdays[m % 12]:
		dd -= mdays[m % 12]
		m += 1
	var year := START_YEAR + int((m + 3) / 12)
	var h := fmod(float(data["day"]) * 24.0, 24.0)
	return "%d. %s %d  %02d:%02d UTC" % [dd + 1, months[m % 12], year, int(h), int(fmod(h, 1.0) * 60)]

## (0.70) The wall of the fallen in the velín: who did not come back - name, flag, the day, where, how.
## The host writes it at the end of a campaign mission (mission._end), the base draws it (base_gen._memorial).
func add_fallen(list: Array) -> void:
	if list.is_empty():
		return
	var day := date_text().split("  ")[0]
	var all: Array = data.get_or_add("fallen", [])
	for f in list:
		var e: Dictionary = f.duplicate()
		e["d"] = day
		all.append(e)

func utc_hours(ahead_h := 0.0) -> float:
	return fposmod(float(data["day"]) * 24.0 + ahead_h, 24.0)

func local_hour(lon: float, ahead_h := 0.0) -> float:
	return fposmod(utc_hours(ahead_h) + lon / 15.0, 24.0)

## (0.62, Ari: "na misi je noc, ale svítí jako slunce, a obráceně") Den a noc podle skutečné výšky
## slunce nad místem mise - stejně jako stín na glóbu (geoscape: slunce nad sun_lat()). Dřív se den
## a noc počítaly jen z hodiny (bez zeměpisné šířky): v listopadu v Evropě byla na glóbu v 17:00 tma
## a na misi plné slunce, na jižní polokouli v 19:00 na glóbu světlo a na misi noc.
## (2026-11-27) Slunce stálo napevno nad 18° j. š. (listopad), i když kampaň začíná 24. dubna -
## v dubnu a v létě bylo v Evropě večer o 3-4 hodiny dřív tma. Teď sklon slunce podle data kampaně.
const SUN_NIGHT := -6.0      # below this the mission is night (the globe is dark there too)
const SUN_DAY := 10.0        # above this full daylight; in between dawn or dusk
const START_DOY := 113       # day 0 of the campaign = 24 April (day of the year from 1 January, 0-based)

## Where the sun stands over the globe (its latitude = the declination) on the campaign day,
## ahead_h hours from now: +23.4 in June, -23.4 in December, 0 at the equinoxes.
func sun_lat(ahead_h := 0.0) -> float:
	var doy := START_DOY + float(data.get("day", 0.0)) + ahead_h / 24.0
	return -23.44 * cos(TAU / 365.0 * (doy + 10.0))

## The point on the globe the sun stands over: Vector2(lat, lon).
func subsolar(ahead_h := 0.0) -> Vector2:
	return Vector2(sun_lat(ahead_h), -(utc_hours(ahead_h) - 12.0) * 15.0)

## The sun as seen from (lat, lon) ahead_h hours from now: Vector2(elevation, azimuth) in degrees
## (azimuth 0 north, 90 east).
func sun_at(lat: float, lon: float, ahead_h := 0.0) -> Vector2:
	var ss := subsolar(ahead_h)
	var sl := deg_to_rad(ss.x)
	var so := deg_to_rad(ss.y)
	var s := Vector3(cos(sl) * sin(so), sin(sl), cos(sl) * cos(so))
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	var up := Vector3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))
	var east := Vector3(cos(lo), 0.0, -sin(lo))
	var north := Vector3(-sin(la) * sin(lo), cos(la), -sin(la) * cos(lo))
	var el := rad_to_deg(asin(clampf(s.dot(up), -1.0, 1.0)))
	var az := fposmod(rad_to_deg(atan2(s.dot(east), s.dot(north))), 360.0)
	return Vector2(el, az)

## "noc", "svitani", "den" or "soumrak" from the sun's height (and the hour: morning or evening).
static func phase_of(elev: float, hour: float) -> String:
	if elev < SUN_NIGHT:
		return "noc"
	if elev < SUN_DAY:
		return "svitani" if hour < 12.0 else "soumrak"
	return "den"

func day_phase(lon: float, lat := BASE_LAT, ahead_h := 0.0) -> String:
	return phase_of(sun_at(lat, lon, ahead_h).x, local_hour(lon, ahead_h))

## For the scenes that only know day or night (interception, escort): the sun below the horizon.
func is_night(lon: float, lat := BASE_LAT) -> bool:
	return sun_at(lat, lon).x < 0.0

## (2026-11-27, Ari: "hra ukazovala den, ale ve hře byla noc") The globe showed the time of day at the
## mission NOW, but the transport flies there for hours (Čáp up to a day): in 4 of 10 missions the team
## landed into the other half of the day. What the team will find when it lands: "HH:MM - noc".
func arrival_text(m: Dictionary, kind := "") -> String:
	var lat := float(m.get("lat", base_lat()))
	var lon := float(m["lon"])
	var eta := eta_hours(kind if kind != "" else transport(), lat, lon)
	# the transport already on its way there (or waiting on the spot): from where it is now
	for c in crafts():
		if String(c.get("ttype", "")) == "mission" and int(c.get("target", -1)) == int(m.get("id", -2)):
			if String(c["state"]) == "out":
				eta = arc_deg(float(c["lat"]), float(c["lon"]), lat, lon) / float(CRAFT_SPEED[c["kind"]]) * 24.0
			elif String(c["state"]) != "back":
				eta = 0.0
	var lh := local_hour(lon, eta)
	return "%02d:%02d - %s" % [int(lh), int(fmod(lh, 1.0) * 60), PHASE_TEXT.get(day_phase(lon, lat, eta), "den")]

const PHASE_TEXT := {"noc": "NOC", "svitani": "svítání", "den": "den", "soumrak": "soumrak"}

## Moves time forward (days). Returns true if something happened that should
## stop the clock (new mission, research done, monthly report).
func advance(days: float) -> bool:
	if data["lost"]:
		return true
	var stop := false
	data["day"] = float(data["day"]) + days
	_deliveries()
	if _workshop_tick(days):
		stop = true          # (0.7x: "Výroba dokončena" stops the clock too, like research)
	# research
	var r: Dictionary = data["research"]
	if r["current"] != "":
		r["progress"] = float(r["progress"]) + days * (1.0 + 0.5 * (count("laborator") - 1)) * bloc_k("research") * crew_k()
		if float(r["progress"]) >= research_days(r["current"]):
			var done: String = r["current"]
			r["done"].append(done)
			r["current"] = ""
			r["progress"] = 0.0
			r["paid"] = 0.0
			_log("Výzkum dokončen: " + RESEARCH[done]["name"])
			if done == "ruda_planeta":
				if pelikan():
					_add_final()
				else:
					_log("Na Mars nás doveze jen Pelikán. Dílna ho musí postavit (hangár).")
			if UPGRADES.has(done):
				_log("%s: návrh je hotový, teď to musí vyrobit dílna." % String(UPGRADES[done]["name"]))
			if done == "orel":
				_log("Pelikán jde postavit v dílně (hangár).")
			if done == "vyslech":
				_grey_talks()
			if done == "kondor":
				_log("Kondor jde postavit v dílně (hangár).")
			research_done.emit(done)
			stop = true
	# a live grey officer in the cell does not sit still: now and then it reaches for the staff
	if int((data.get("found", {}) as Dictionary).get("live_grey_velitel", 0)) > 0 and count("cela") > 0:
		var p_inc := days * (0.004 if count("psi_gen") > 0 else (0.012 if built("psi_clona") else 0.035))
		if randf() < p_inc:
			_cell_incident()
			stop = true
	# construction
	for cell in data["base"]:
		if float(cell["days"]) > 0:
			cell["days"] = max(0.0, float(cell["days"]) - days)
			if float(cell["days"]) <= 0:
				_log("Dostavěno: " + FACILITIES[cell["type"]]["name"])
				stop = true
	# missions expire
	for m in data["missions"].duplicate():
		if float(m["expires"]) < float(data["day"]):
			data["missions"].erase(m)
			if m["type"] == "base":
				# (Ari 2026-11-13) nobody came down to defend it: the base falls and the project ends
				report.emit(_base_fell("Nikdo základnu nebránil."))
				stop = true
				continue
			if m["type"] == "radar":
				_radar_area(float(m["lat"]), float(m["lon"]), false)
			if m["type"] == "recovery":
				# (Ari 2026-11-26) the second chance went by: what the fallen carried is gone for good
				_log("Výstroj padlých (%s) už nikdo nevyzvedne - vetřelci místo vyčistili." % m["place"])
				stop = true
				continue
			var lost_trust := int(round((15 if m["type"] == "terror" else 5) * (1.0 + war_stage())))     # (the later, the less patience)
			data["trust"] = int(data["trust"]) - lost_trust
			_log("%s (%s) zůstala bez odpovědi. Důvěra −%d." % [MTYPES[m["type"]]["name"], m["place"], lost_trust])
			stop = true
	# UFOs in flight move; some land, some leave
	if not data.has("flights"):
		data["flights"] = []
		data["sokol_ready"] = 0.0
	for f in data["flights"].duplicate():
		if f.get("strike", false):
			continue          # (a battleship on its way to us: _strike_tick flies it)
		var hd := deg_to_rad(float(f["heading"]))
		f["lat"] = clampf(float(f["lat"]) + cos(hd) * float(f["speed"]) * days, -70.0, 75.0)
		f["lon"] = fposmod(float(f["lon"]) + sin(hd) * float(f["speed"]) * days / max(0.2, cos(deg_to_rad(float(f["lat"])))) + 180.0, 360.0) - 180.0
		if float(f["until"]) < float(data["day"]):
			data["flights"].erase(f)
			if rng.randf() < 0.5 and is_land(float(f["lat"]), float(f["lon"])):
				var m := generate_mission(Vector2(float(f["lat"]), float(f["lon"])), "landed")
				m["type"] = "landed"
				# (0.7x zkušební) now and then a chance to follow it home instead
				if _bug_ok(String(f["kind"])) and rng.randf() < BUG_CHANCE:
					m["type"] = "bug"
					m["expires"] = float(data["day"]) + float(MTYPES["bug"]["expire"])
					m["size"] = "large" if String(f["kind"]) == "harvester" else m.get("size", "medium")
					if m["size"] == "colossal":
						m["size"] = "large"
				m["reward"] = MTYPES[m["type"]]["reward"]
				m["extra_aliens"] = UFO_ALIENS[f["kind"]] + 1
				m["crew_of"] = f["kind"]           # (0.63: the crew is the ship's - mission.SHIP_CREW)
				if String(f["kind"]) in ["supply", "battleship", "harvester"] or m["type"] == "bug":
					m["ufo"] = f["kind"]           # it lands as what flew
					m["size"] = UFO_SIZES[f["kind"]]
				data["missions"].append(m)
				_log(("UFO, které nikdo nezastavil, přistálo: " if m["type"] == "landed" else "UFO přistálo a technici mají připravenou štěnici: ") + m["place"])
				mission_found.emit(m)
			else:
				_log("UFO opustilo dosah radaru.")
			stop = true
	if _strike_tick(days):
		stop = true
	if _move_crafts(days):
		stop = true
	# the radar finds something
	data["next_mission"] = float(data["next_mission"]) - days
	if float(data["next_mission"]) <= 0:
		var radars := count("radar")
		# (0.80 Ari: "je toho hodně, člověk pak toho nestihne tolik vyzkoumat") half as often as before 0.80
		data["next_mission"] = rng.randf_range(RADAR_EVERY[0], RADAR_EVERY[1]) / (1.0 + 0.4 * radars)
		if rng.randf() < 0.5:
			var f := generate_flight()
			data["flights"].append(f)
			_log("Radar: UFO v letu nad oblastí " + nearest_place(float(f["lat"]), float(f["lon"])))
			flight_found.emit(f)
		else:
			var m := generate_mission()
			data["missions"].append(m)
			_log("Radar: %s - %s" % [MTYPES[m["type"]]["name"], m["place"]])
			mission_found.emit(m)
		stop = true
	if float(data.get("vrak_signal", -1.0)) > 0.0 and float(data["day"]) >= float(data["vrak_signal"]):
		data["vrak_signal"] = -1.0       # (once a campaign)
		_log("Incident v hangáru: ve 2:43 se ve vraku Průzkumníka rozsvítil senzor. Tři sekundy vysílal, pak zhasl.")
		# it told them where it lies: they come sooner
		data["next_raid"] = minf(float(data.get("next_raid", 999.0)), float(data["day"]) + randf_range(2.0, 5.0))
		stop = true
	if float(data.get("vrak_raider_t", -1.0)) > 0.0 and float(data["day"]) >= float(data["vrak_raider_t"]):
		data["vrak_raider_t"] = -1.0
		_log("Incident v hangáru: ve 1:26 se vrak Nájezdníka sám zavřel - dva technici uvnitř. Vyprostili je, výzkum stál.")
		var rr: Dictionary = data["research"]
		if rr["current"] != "":
			rr["progress"] = maxf(0.0, float(rr["progress"]) - 1.0)
		stop = true
	if float(data.get("vrak_supply_t", -1.0)) > 0.0 and float(data["day"]) >= float(data["vrak_supply_t"]):
		data["vrak_supply_t"] = -1.0
		_log("Incident v hangáru: ve 4:18 přijal velín vraku Zásobovací lodě data. Na obrazovce byla mapa okolí naší základny - aktuální. Systém odpojen.")
		data["next_raid"] = minf(float(data.get("next_raid", 999.0)), float(data["day"]) + randf_range(1.0, 4.0))
		stop = true
	if float(data.get("vrak_battleship_t", -1.0)) > 0.0 and float(data["day"]) >= float(data["vrak_battleship_t"]):
		data["vrak_battleship_t"] = -1.0
		_log("Incident v hangáru: ve 2:11 se ve vraku Bitevní lodě rozsvítila navigace. Mezi označenými místy byla naše základna. Krátký přenos, pak odpojeno.")
		if count("maskovani") == 0:
			data["next_strike"] = minf(float(data.get("next_strike", 999.0)), float(data["day"]) + randf_range(3.0, 6.0))
		stop = true
	if float(data.get("vrak_harvester_t", -1.0)) > 0.0 and float(data["day"]) >= float(data["vrak_harvester_t"]):
		data["vrak_harvester_t"] = -1.0
		_log("Incident v laboratoři: ve 14:32 se ve vraku Sklízeče sama rozběhla zpracovatelská jednotka. Technika vyprostili, výzkum stál dva dny.")
		var rh: Dictionary = data["research"]
		if rh["current"] != "":
			rh["progress"] = maxf(0.0, float(rh["progress"]) - 2.0)
		stop = true
	# (Ari 2026-11-13: rare, but a lost defence ends the campaign) from the second month on they
	# know where we are (sooner if a wreck gave us away): now and then they come for the base -
	# first raid 8-16 days later, then every 3-5 weeks early in the war, 2-3 weeks late in it
	# (0.80 Ari: "stačí blbá náhoda a hráč to projede") not before the middle of the war, at most
	# RAIDS_MAX a campaign, and with towers over the entrance (a good defence) just the one
	if float(data["day"]) > BASE_RAID_FROM and not data.get("won", false) and int(data.get("raids", 0)) < raids_max():
		data["next_raid"] = maxf(float(data.get("next_raid", float(data["day"]) + rng.randf_range(4.0, 14.0))), BASE_RAID_FROM)
		if float(data["day"]) >= float(data["next_raid"]):
			data["raids"] = int(data.get("raids", 0)) + 1
			data["next_raid"] = float(data["day"]) + rng.randf_range(35.0, 50.0) * (1.6 if count("maskovani") > 0 else 1.0)
			var already := false
			for mm in data["missions"]:
				if mm["type"] == "base":
					already = true
			# the defences open up on the incoming ship: sometimes it never lands
			if not already and rng.randf() < defence_shootdown():
				already = true
				_log("Nálet na základnu odražen: obrana sestřelila UFO nad oblastí %s. Výsadek nedosedl." % base_place())
				data["trust"] = clampi(int(data["trust"]) + 2, 0, 100)
				stop = true
			if not already:
				var bm := generate_mission(Vector2(base_lat(), base_lon()), "crash")
				bm["type"] = "base"
				bm["lat"] = base_lat(); bm["lon"] = base_lon()
				bm["place"] = "Základna - " + base_place()
				bm["biome"] = "base"
				bm["terrain"] = terrain_at(base_lat(), base_lon())
				bm["size"] = "medium"
				bm["reward"] = MTYPES["base"]["reward"]
				# (Ari 2026-11-13: was 3 + day/15 on top of the waves - brutal) +1 a month of the war, at most +3
				bm["extra_aliens"] = clampi(int(float(data["day"]) / 30.0) - 1 - defence_hits(), 0, 3)
				bm["base_def"] = count("plazma_vez") + count("laser_vez")       # (they drop fewer waves under fire)
				bm["expires"] = float(data["day"]) + float(MTYPES["base"]["expire"])
				data["missions"].append(bm)
				_log("POPLACH: vetřelci míří na základnu!")
				mission_found.emit(bm)
				stop = true
	# monthly report
	var month := int(float(data["day"]) / 30.0)
	if month > int(data["month"]):
		data["month"] = month
		# the countries we protect pay by how much they trust us; the base costs money to run
		var trust := int(data["trust"])
		var funding := int((300 + trust * 10 + trust * trust * 0.08) * bloc_k("funding"))
		var built := 0
		for c in data["base"]:
			if float(c.get("days", 0)) <= 0 and c.get("type", "") != "":
				built += 1
		var upkeep := int((150 + built * 50 + jets() * 80 + (250 if trust < 30 else 0)) * bloc_k("upkeep"))
		data["credits"] = int(data["credits"]) + funding - upkeep
		var txt := "MĚSÍČNÍ HLÁŠENÍ\nStáty posílají %d kr (důvěra %d %%). Údržba základny %d kr. Rozpočet: %d kr." % [funding, trust, upkeep, int(data["credits"])]
		if trust < 30:
			txt += "\nNízká důvěra: státy ubírají peníze a provoz se prodražuje."
		if int(data["credits"]) < 0:
			data["debt_months"] = int(data.get("debt_months", 0)) + 1
			txt += "\nROZPOČET JE V MÍNUSU (%d. měsíc). Dva měsíce v mínusu = projekt zkrachuje. Přispějte z vlastních peněz!" % int(data["debt_months"])
			if int(data["debt_months"]) >= 2:
				_game_over("debt")
				txt = "KONEC\nProjekt zkrachoval. Základna se zavírá, vojáci jdou domů."
		else:
			data["debt_months"] = 0
		_log(txt.replace("\n", " "))
		report.emit(txt)
		stop = true
	if int(data["trust"]) <= 0:
		_game_over("trust")
		report.emit("KONEC\nSponzoři stáhli peníze. Základna se zavírá.")
		stop = true
	changed.emit()
	return stop

## The base defences: the chance a raid is shot down before it lands, and how many of the
## landing party they take out on the way down.
func defence_shootdown() -> float:
	return minf(0.75, 0.15 * count("silo") + 0.2 * count("laser_vez") + 0.3 * count("plazma_vez"))
func defence_hits() -> int:
	return count("silo") + count("laser_vez") + 2 * count("plazma_vez")

## Analýza UFO - Bitevní loď: late in the war a battleship comes for the base itself. It flies in
## for some hours (the jets can meet it), hangs over the hills and fires once - the base is gone.
## Only the masking core hides us from it; the towers may bring it down before it fires.
const STRIKE_FROM := 120.0      # (0.80: was the 4th month, every 25-40 days)
const STRIKES_MAX := 2
func _strike_tick(days: float) -> bool:
	var stop := false
	# (0.80 Ari: "musí to začínat pozvolna a sílit postupně") not before STRIKE_FROM, at most
	# STRIKES_MAX a campaign, never with the masking core up
	if float(data["day"]) >= STRIKE_FROM and not data.get("won", false) and int(data.get("strikes", 0)) < STRIKES_MAX:
		data["next_strike"] = maxf(float(data.get("next_strike", float(data["day"]) + rng.randf_range(4.0, 12.0))), STRIKE_FROM)
		if float(data["day"]) >= float(data["next_strike"]):
			data["next_strike"] = float(data["day"]) + rng.randf_range(35.0, 50.0)
			if count("maskovani") > 0:
				_log("Radar: Bitevní loď prošla nad střední Evropou a zmizela. Základnu nenašla.")
			else:
				data["strikes"] = int(data.get("strikes", 0)) + 1
				var a := rng.randf_range(0.0, TAU)
				var id := int(data["next_id"])
				data["next_id"] = id + 1
				var hours := rng.randf_range(6.0, 10.0)
				var f := {"id": id, "kind": "battleship", "strike": true, "lat": base_lat() + cos(a) * 14.0, "lon": base_lon() + sin(a) * 20.0,
					"heading": 0.0, "speed": 0.0, "until": float(data["day"]) + hours / 24.0}
				data["flights"].append(f)
				_log("POPLACH: Bitevní loď míří přímo k základně! Přílet za %d h." % int(hours))
				flight_found.emit(f)
			stop = true
	for f in data["flights"].duplicate():
		if not f.get("strike", false):
			continue
		# straight for us, arriving on time
		var left := maxf(0.001, float(f["until"]) - float(data["day"]))
		var k := clampf(days / left, 0.0, 1.0)
		f["lat"] = lerpf(float(f["lat"]), base_lat(), k)
		f["lon"] = lerpf(float(f["lon"]), base_lon(), k)
		if float(data["day"]) >= float(f["until"]):
			data["flights"].erase(f)
			stop = true
			if count("maskovani") > 0:
				_log("Bitevní loď visela nad oblastí %s a odletěla. Maskující jádro nás skrylo." % base_place())
			elif rng.randf() < minf(0.8, 0.12 * count("silo") + 0.2 * count("laser_vez") + 0.35 * count("plazma_vez")):
				_log("Bitevní loď nad základnou nabíjela hlavní kanón - věže ji sestřelily dřív, než vystřelila!")
				var m := generate_mission(Vector2(base_lat() + rng.randf_range(-0.6, 0.6), base_lon() + rng.randf_range(-0.8, 0.8)), "crash")
				m["type"] = "crash"
				m["size"] = UFO_SIZES["battleship"]
				m["ufo"] = "battleship"
				m["extra_aliens"] = UFO_ALIENS["battleship"]
				m["crew_of"] = "battleship"
				m["reward"] = MTYPES["crash"]["reward"] + 1100
				m["expires"] = float(data["day"]) + 1.0
				data["missions"].append(m)
				mission_found.emit(m)
			else:
				_game_over("battleship")
				_log("Bitevní loď vystřelila. Základna zničena.")
				report.emit("KONEC\nBitevní loď se zastavila nad základnou (" + base_place() + "). Spodek trupu se rozsvítil - a pak už nic. Z podzemní základny zbyl kráter. Projekt X skončil.")
	return stop

## Výslech velitele: "Subjekt je schopen představovat přímé nebezpečí pro provoz základny
## i bez fyzického opuštění zadržovací cely."
const CELL_INCIDENTS := [
	"Ve 3:17 slyšel technik u cely rozkaz otevřít vstup. Nikdo ho nevyslal. Výzkum stál.",
	"Tři vědci z laboratoře mají silné bolesti hlavy a nemohou se soustředit. Výzkum stál.",
	"Strážný u cely tvrdí, že ho volala jeho mrtvá matka. Odvolali ho, výzkum stál.",
	"Někdo v noci zkoušel kódy k přístupovému panelu cely. Nepamatuje si to. Výzkum stál."]
func _cell_incident() -> void:
	var r: Dictionary = data["research"]
	if r["current"] != "":
		r["progress"] = maxf(0.0, float(r["progress"]) - 1.0)
	_log("Incident u cely: " + CELL_INCIDENTS[randi() % CELL_INCIDENTS.size()])

func _log(s: String) -> void:
	data["log"].append("[%s] %s" % [date_text().split("  ")[0], s])
	data["log_n"] = int(data.get("log_n", 0)) + 1      # (0.7x: how many ever - the globe's events count new ones)
	if data["log"].size() > 40:
		data["log"].pop_front()

# ---- our craft on the globe: jets and the transport fly to the target in game time ---------------
## degrees of arc per game day (1 degree is about 111 km)
const CRAFT_SPEED := {"jet": 300.0, "heli": 60.0, "kondor": 160.0}
const CRAFT_NAMES := {"jet": "stíhač", "heli": "vrtulník Čáp", "kondor": "Kondor"}

## Older saves had the Kondor from the start.
func transport() -> String:
	return String(data.get("transport", "kondor"))

func crafts() -> Array:
	if not data.has("crafts"):
		data["crafts"] = []
	return data["crafts"]

static func unit(lat: float, lon: float) -> Vector3:
	var la := deg_to_rad(lat)
	var lo := deg_to_rad(lon)
	return Vector3(cos(la) * cos(lo), sin(la), cos(la) * sin(lo))

static func arc_deg(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	return rad_to_deg(unit(lat1, lon1).angle_to(unit(lat2, lon2)))

## hours a craft needs from the base to a place
func eta_hours(kind: String, lat: float, lon: float) -> float:
	return arc_deg(base_lat(), base_lon(), lat, lon) / float(CRAFT_SPEED[kind]) * 24.0

func transport_out() -> bool:
	for c in crafts():
		if c["kind"] != "jet":
			return true
	return false

func jets_out() -> int:
	var n := 0
	for c in crafts():
		if c["kind"] == "jet":
			n += int(c.get("n", 1))
		elif c.get("state", "") == "out":
			n += int(c.get("escort", 0))
	return n

func _target_of(c: Dictionary) -> Dictionary:
	var lst: Array = data.get("flights", []) if c["ttype"] == "flight" else data["missions"]
	for x in lst:
		if int(x["id"]) == int(c["target"]):
			return x
	return {}

## Sends a craft from the base. Returns it.
func launch_craft(kind: String, target: Dictionary, ttype: String, extra := {}) -> Dictionary:
	var c := {"id": int(data["next_id"]), "kind": kind, "lat": base_lat(), "lon": base_lon(), "target": int(target["id"]),
		"ttype": ttype, "state": "out", "start": float(data["day"])}
	data["next_id"] = int(data["next_id"]) + 1
	for k in extra:
		c[k] = extra[k]
	# the way to a mission can be dangerous: once in a while small UFOs jump the transport
	if kind != "jet" and float(data["day"]) > 3.0 and rng.randf() < 0.22:
		c["ambush_at"] = rng.randf_range(0.3, 0.7)
		c["dist0"] = arc_deg(base_lat(), base_lon(), float(target["lat"]), float(target["lon"]))
	crafts().append(c)
	_log("%s vzlétl k cíli: %s (asi %d h letu)." % [CRAFT_NAMES[kind].capitalize() if kind != "jet" else ("%d× stíhačka" % int(extra.get("n", 1))), target.get("place", nearest_place(float(target["lat"]), float(target["lon"]))), maxi(1, roundi(eta_hours(kind, float(target["lat"]), float(target["lon"]))))])
	changed.emit()
	return c

## A craft comes home (after the fight, or when the target is gone).
func recall_craft(c: Dictionary, why := "") -> void:
	c["state"] = "back"
	c.erase("ambush_at")
	if why != "":
		_log(why)

## After the fight around the transport on the way. Returns the text for the globe.
## (2026-11-29) Who jumps a transport on the way: not always only scouts. A raider takes one
## scout's place, a Sklízeč two. There is always at least one bigger ship; the later in the war
## and the harder the difficulty, the more raiders, and with an escort from a third into the war
## a Sklízeč can come along. Alone without escort (the pilot just has to get away) only raiders.
const SWARM_NAMES := {"scout": "průzkumník", "raider": "nájezdník", "harvester": "Sklízeč"}

func escort_swarm(esc: int, rng: RandomNumberGenerator = null) -> Array:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var s := war_stage()
	var dk: float = {"easy": 0.6, "normal": 1.0, "veteran": 1.3}.get(difficulty(), 1.0)
	var n := 3 + (1 if float(data.get("day", 0.0)) > 20 else 0) + (1 if esc >= 2 else 0)
	var out: Array = []
	if esc > 0 and s >= 0.3 and rng.randf() < clampf((s - 0.2) * 0.9 * dk, 0.0, 0.75):
		out.append("harvester")
		n -= 2
	var p_raid := clampf((0.25 + s * 0.45) * dk, 0.1, 0.8)
	var raid_max := 1 if esc == 0 else n - 1          # at least one scout stays
	var raids := 0
	for i in n:
		if raids < raid_max and rng.randf() < p_raid:
			out.append("raider")
			raids += 1
		else:
			out.append("scout")
	if not "raider" in out and not "harvester" in out:
		out[0] = "raider"
	return out

## "Sklízeč, 2× nájezdník a průzkumník"
func swarm_text(kinds: Array) -> String:
	var cnt := {}
	for k in kinds:
		cnt[k] = int(cnt.get(k, 0)) + 1
	var parts := []
	for k in ["harvester", "raider", "scout"]:
		if cnt.has(k):
			var nm: String = SWARM_NAMES[k]
			parts.append(nm if int(cnt[k]) == 1 else "%d× %s" % [int(cnt[k]), nm])
	if parts.is_empty():
		return "UFO"
	if parts.size() == 1:
		return parts[0]
	return ", ".join(parts.slice(0, parts.size() - 1)) + " a " + parts[-1]

func escort_done(craft_id: int, outcome: String, tr_hp: float, lost_jets: int) -> String:
	var c := craft_by_id(craft_id)
	var txt := ""
	for i in lost_jets:
		_repair_jet(5.0)
	if not c.is_empty():
		c["escort"] = maxi(0, int(c.get("escort", 0)) - lost_jets)
		c.erase("swarm")
	if outcome == "transport_down":
		if not c.is_empty():
			crafts().erase(c)
		data["kondor_ready"] = float(data["day"]) + 1.0
		txt = "%s byl sestřelen cestou k cíli. Posádka nouzově přistála a tým se vrátil po zemi. Mise propadla, nový stroj bude v hangáru za 24 h." % CRAFT_NAMES.get(String(c.get("kind", transport())), "Transport").capitalize()
		data["trust"] = clampi(int(data["trust"]) - 2, 0, 100)
	else:
		if not c.is_empty():
			c["state"] = "out"
		txt = ("Útok na transport odražen." if outcome == "repelled" else "UFO útok vzdala.") + " Let k cíli pokračuje."
		if outcome == "repelled":
			data["credits"] = int(data["credits"]) + 100
			txt += " Za sestřelená UFO 100 kr."
		if tr_hp < 50.0:
			txt += " Transport je poškozený, ale letí."
	if lost_jets > 0:
		txt += " Ztraceno stíhaček: %d." % lost_jets
	_log(txt)
	save()
	changed.emit()
	return txt

## (2026-11-29) The last fight before Mars (space_battle.gd): the Pelikán gets through and the
## landing goes on, or it is shot up and turns back for the Earth (repairs 24 h, the mission stays).
func space_done(outcome: String, lost_jets: int) -> String:
	for i in lost_jets:
		_repair_jet(5.0)
	var txt := ""
	if outcome == "transport_down":
		data["mars_retry"] = float(data["day"]) + 1.0
		txt = "Pelikán byl cestou k Marsu těžce zasažen a otočil se zpátky k Zemi. Opravy potrvají 24 h, pak může letět znovu."
	elif outcome == "repelled":
		txt = "Pelikán prolomil poslední blokádu UFO před Marsem a míří k velínu."
	else:
		txt = "UFO před Marsem se stáhla. Pelikán proletěl a míří k velínu."
	if lost_jets > 0:
		txt += " Ztraceno stíhaček: %d." % lost_jets
	_log(txt)
	save()
	changed.emit()
	return txt

## hours until the Pelikán is mended after a lost space battle (0 = ready)
func mars_retry_hours() -> float:
	return maxf(0.0, (float(data.get("mars_retry", 0.0)) - float(data["day"])) * 24.0)

func craft_by_id(id: int) -> Dictionary:
	for c in crafts():
		if int(c["id"]) == id:
			return c
	return {}

func _move_crafts(days: float) -> bool:
	var stop := false
	for c in crafts().duplicate():
		var tl: float = base_lat()
		var tn: float = base_lon()
		if c["state"] == "out":
			var tg := _target_of(c)
			if tg.is_empty():
				recall_craft(c, "%s nedorazil včas - cíl zmizel. Vrací se na základnu." % CRAFT_NAMES[c["kind"]].capitalize())
				stop = true
				continue
			tl = float(tg["lat"])
			tn = float(tg["lon"])
		elif c["state"] != "back":
			continue        # waiting at the target (a fight or a mission is on)
		var a := unit(float(c["lat"]), float(c["lon"]))
		var b := unit(tl, tn)
		var ang := a.angle_to(b)
		var step := deg_to_rad(float(CRAFT_SPEED[c["kind"]]) * days)
		var p := b if step >= ang else a.slerp(b, step / maxf(ang, 0.0001)).normalized()
		c["lat"] = rad_to_deg(asin(clampf(p.y, -1.0, 1.0)))
		c["lon"] = rad_to_deg(atan2(p.z, p.x))
		var left := rad_to_deg(p.angle_to(b))
		if c["state"] == "back":
			if left < 0.3:
				crafts().erase(c)
				_log("%s je zpátky v hangáru." % CRAFT_NAMES[c["kind"]].capitalize())
			continue
		if c.has("ambush_at") and float(c.get("dist0", 0.0)) > 0.0 and 1.0 - left / float(c["dist0"]) >= float(c["ambush_at"]):
			c.erase("ambush_at")
			c["state"] = "ambush"
			craft_ambushed.emit(c)
			return true
		if left < 0.6:
			c["state"] = "arrived"
			craft_arrived.emit(c)
			return true
	return stop

# ---- UFOs in the air ---------------------------------------------------------------------------------
const UFO_NAMES := {"scout": "Průzkumník (malé)", "raider": "Nájezdník (střední)", "harvester": "Sklízeč (velké)",
	"supply": "Zásobovací loď (obří)", "battleship": "Bitevní loď (obří)"}
const UFO_ALIENS := {"scout": 0, "raider": 1, "harvester": 3, "supply": 4, "battleship": 6}
const UFO_SIZES := {"scout": "small", "raider": "medium", "harvester": "large", "supply": "huge", "battleship": "huge"}

func generate_flight() -> Dictionary:
	var lat := base_lat() + rng.randf_range(-12, 12)
	var lon := base_lon() + rng.randf_range(-22, 22)
	if rng.randf() < 0.35:
		lat = rad_to_deg(asin(rng.randf_range(-0.8, 0.9)))
		lon = rng.randf_range(-180, 180)
	var kinds := ["scout", "scout", "raider", "raider", "raider", "harvester"]     # (the Nájezdník: their workhorse)
	if float(data["day"]) < 4.0:
		kinds = ["scout", "scout", "raider"]
	elif int(data.get("month", 0)) >= 3:
		# late in the war the giants cross the sky too (0.56)
		kinds = ["scout", "raider", "raider", "harvester", "harvester", "supply", "battleship"]
	var id := int(data["next_id"])
	data["next_id"] = id + 1
	return {"id": id, "kind": kinds[rng.randi() % kinds.size()], "lat": lat, "lon": lon,
		"heading": rng.randf_range(0, 360), "speed": rng.randf_range(15, 35),
		"until": float(data["day"]) + rng.randf_range(0.25, 0.5) * (1.0 + 0.3 * count("radar")) * bloc_k("radar")}

func sokol_ready() -> bool:
	return jets_ready() > 0

## Interceptors: the base starts with one Sokol, more can be bought (one per pilot in co-op).
const JET_PRICE := 1500
const MAX_JETS := 4
func jets() -> int:
	return int(data.get("jets", 1))

func jets_ready() -> int:
	var busy := 0
	for d in data.get("jet_repair", []):
		if float(d) > float(data["day"]):
			busy += 1
	if float(data.get("sokol_ready", 0.0)) > float(data["day"]):
		busy += 1        # older saves
	return maxi(0, jets() - busy - jets_out())

## A Sokol is an ordinary fighter: bought, it is in the hangar the next day.
func buy_jet() -> bool:
	if jets() + hulls_coming() >= MAX_JETS or int(data["credits"]) < jet_price():
		return false
	data["credits"] = int(data["credits"]) - jet_price()
	order_jet("")
	return true

## (Ari 2026-11-29) Why a Sokol can't be bought from this purse ("" = it can): the same rules
## and the same price for one's own money and for the base budget - only the purse differs.
func jet_why(purse: int) -> String:
	if not active:
		return "Kampaň neběží."
	if not jet_room():
		return "Hangár je plný."
	if purse < jet_price():
		return "Chybí %d kr." % (jet_price() - purse)
	return ""

## (0.7x) Room for one more Sokol in the hangar (bought or on the way)?
func jet_room() -> bool:
	return jets() + hulls_coming() < MAX_JETS

## The Sokol on order, paid already (from the base budget, or by a player from his own money).
func order_jet(by: String) -> void:
	if not data.has("orders"):
		data["orders"] = []
	data["orders"].append({"item": "craft_sokol", "at": float(data["day"]) + 1.0})
	_log(("Z rozpočtu základny objednána stíhačka Sokol - v hangáru bude zítra." if by == "" else "%s koupil ze svých peněz stíhačku Sokol - v hangáru bude zítra." % by))
	save()
	changed.emit()

## 0.57: the Jestřáb - a new one into a free place in the hangar, or a Sokol rebuilt into one.
const HAWK_PRICE := 4000
const HAWK_REBUILD := 3000
func hawks() -> int:
	return mini(int(data.get("hawks", 0)), jets())

func hawk_new() -> bool:
	return jets() + hulls_coming() < MAX_JETS

func hawk_price() -> int:
	return int(round((HAWK_PRICE if hawk_new() else HAWK_REBUILD) * econ() / 10.0) * 10)

func can_buy_hawk() -> bool:
	return researched("jestrab") and hawks() + crafts_coming("jestrab") < MAX_JETS

## The Jestřáb is built in the workshop (credits, alloys, Moskovium, days on a line).
func can_make_hawk() -> bool:
	return can_buy_hawk() and workshop_lines() > 0 and int(data["credits"]) >= hawk_price() \
		and alloys() >= int(CRAFT_MAKE["jestrab"]["al"]) and moskovium() >= int(CRAFT_MAKE["jestrab"]["mk"])

func buy_hawk() -> bool:
	if not can_make_hawk():
		return false
	var fresh := hawk_new()
	var price_paid := hawk_price()
	data["credits"] = int(data["credits"]) - price_paid
	_pay(int(CRAFT_MAKE["jestrab"]["al"]), int(CRAFT_MAKE["jestrab"]["mk"]))
	_queue("craft_jestrab", float(CRAFT_MAKE["jestrab"]["days"]) * make_k(), {"new": fresh},
		{"cr": price_paid, "al": int(CRAFT_MAKE["jestrab"]["al"]), "mk": int(CRAFT_MAKE["jestrab"]["mk"])})
	_log("Dílna začala stavět Jestřába." if fresh else "Dílna začala přestavovat Sokol na Jestřába.")
	save()
	changed.emit()
	return true

## What the fighters carry (all of them): the gun (fire) and the heavy weapon (right button).
const JET_GUNS := {"cannon": ["Kanón", ""], "laser": ["Laserový kulomet", "vzduch_laser"], "plasma": ["Plazmový kulomet", "vzduch_plazma"]}
const JET_HEAVY := {"missiles": ["Rakety", ""], "laser_cannon": ["Laserové dělo", "vzduch_laser_delo"], "plasma_cannon": ["Plazmové dělo", "vzduch_plazma_delo"]}
func jet_gun() -> String:
	var g := String(data.get("jet_gun", "cannon"))
	return g if JET_GUNS.has(g) and (JET_GUNS[g][1] == "" or built(JET_GUNS[g][1])) else "cannon"

func jet_heavy() -> String:
	var h := String(data.get("jet_heavy", "missiles"))
	return h if JET_HEAVY.has(h) and (JET_HEAVY[h][1] == "" or built(JET_HEAVY[h][1])) else "missiles"

## (0.72.8) What the slot flies with when the plasma weapon has no PL-MAG-01 in the armory:
## the best fitted non-plasma one (the laser if made, else the factory cannon / missiles).
func jet_fallback(heavy: bool) -> String:
	if heavy:
		return "laser_cannon" if built("vzduch_laser_delo") else "missiles"
	return "laser" if built("vzduch_laser") else "cannon"

func plasma_mags() -> int:
	return int(data["armory"].get("plasma_cell", 0))

## The next weapon of that slot we have researched (the button in the hangar cycles through them).
func cycle_jet_weapon(heavy: bool) -> void:
	var table: Dictionary = JET_HEAVY if heavy else JET_GUNS
	var keys := table.keys()
	var cur := jet_heavy() if heavy else jet_gun()
	var i := keys.find(cur)
	for k in keys.size():
		var nk: String = keys[(i + 1 + k) % keys.size()]
		if table[nk][1] == "" or built(table[nk][1]):
			data["jet_heavy" if heavy else "jet_gun"] = nk
			break
	save()
	changed.emit()

func _repair_jet(days: float) -> void:
	var r: Array = data.get("jet_repair", [])
	var now := float(data["day"])
	r = r.filter(func(d): return float(d) > now)
	r.append(now + days)
	data["jet_repair"] = r

func intercept_params(f: Dictionary) -> Dictionary:
	return {"intercept": true, "id": f["id"], "ufo": f["kind"], "lat": f["lat"], "lon": f["lon"],
		"hawks": hawks(), "gun": jet_gun(), "heavy": jet_heavy(), "night": is_night(float(f["lon"]), float(f["lat"])), "jet_armor": built("pancir_letadel"),
		"plasma_mags": plasma_mags(), "plasma_pool": plasma_pool(), "gun_alt": jet_fallback(false), "heavy_alt": jet_fallback(true)}

## (0.72.8) What the fighters may load: whole PL-MAG-01 in the armory + the rest of the opened one
## (`data["plasma_open"]`, 0..1 of a magazine, kept in the fighters' supply modules).
func plasma_pool() -> float:
	return float(plasma_mags()) + clampf(float(data.get("plasma_open", 0.0)), 0.0, 0.999)

## (0.72.8) The fighters burnt `used` magazines' worth (the whole wing, from the host): first the
## opened magazine, then whole ones; what is left of the last one stays open for the next flight.
## (Before every flight rounded up per weapon and per pilot, so a few shots cost whole magazines.)
func spend_plasma(used: float) -> void:
	if used <= 0.0001 or not active:
		return
	var open := clampf(float(data.get("plasma_open", 0.0)), 0.0, 0.999)
	var need := used
	var from_open := minf(open, need)
	open -= from_open
	need -= from_open
	var have := plasma_mags()
	var whole := mini(have, ceili(need - 0.0001))
	if whole > 0:
		data["armory"]["plasma_cell"] = have - whole
		if int(data["armory"]["plasma_cell"]) <= 0:
			data["armory"].erase("plasma_cell")
		open = clampf(float(whole) - need, 0.0, 0.999)
	data["plasma_open"] = open
	_log("Stíhačky vypálily plazmu za %.1f zásobníku (otevřeno %d nových, v načatém zbývá %d %%)." % [used, whole, int(round(open * 100.0))])

## The fighters' plasma guns burn the base's PL-MAG-01 magazines (from the armory).
func spend_plasma_mags(n: int) -> void:
	if n <= 0 or not active:
		return
	var have := int(data["armory"].get("plasma_cell", 0))
	data["armory"]["plasma_cell"] = maxi(0, have - n)
	if int(data["armory"]["plasma_cell"]) <= 0:
		data["armory"].erase("plasma_cell")
	_log("Stíhačky spotřebovaly plazmové zásobníky: %d ks." % mini(n, have))

## After the air fight. Returns the text for the globe.
func intercept_done(id: int, outcome: String, kind: String, jet_hp: float, lost := -1, damaged := 0) -> String:
	var f := {}
	for ff in data["flights"]:
		if int(ff["id"]) == id:
			f = ff
	if not f.is_empty():
		data["flights"].erase(f)
	var lat: float = float(f.get("lat", base_lat()))
	var lon: float = float(f.get("lon", base_lon()))
	var txt := ""
	data["day"] = float(data["day"]) + 0.05
	for c in crafts():
		if c["kind"] == "jet" and int(c["target"]) == id:
			c["state"] = "back"
			c["lat"] = lat
			c["lon"] = lon
	match outcome:
		"crashed":
			# where it fell: we have no missions at sea - a ship hit over the water limps on to the
			# nearest shore (the way it flew first) and comes down there
			var at := nearest_land(lat, lon, float(f.get("heading", 0.0)))
			var at_sea := not is_land(lat, lon)
			lat = at.x; lon = at.y
			var m := generate_mission(at, "crash")
			m["type"] = "crash"
			m["size"] = UFO_SIZES[kind]
			m["ufo"] = kind            # the wreck is the ship you shot down
			m["extra_aliens"] = UFO_ALIENS[kind]
			m["crew_of"] = kind
			m["reward"] = MTYPES["crash"]["reward"] + {"scout": 0, "raider": 200, "harvester": 450, "supply": 800, "battleship": 1100}[kind]
			m["expires"] = float(data["day"]) + 1.0
			data["missions"].append(m)
			data["trust"] = clampi(int(data["trust"]) + 3, 0, 100)
			txt = "%s sestřelen nad oblastí %s. Trosky s posádkou čekají na pozemní tým." % [UFO_NAMES[kind], m["place"]]
			if at_sea:
				txt = "Zasažené UFO (%s) se nad mořem dotáhlo k pevnině a zřítilo se v oblasti %s. Trosky s posádkou čekají na pozemní tým." % [UFO_NAMES[kind], m["place"]]
		"destroyed":
			data["credits"] = int(data["credits"]) + 150
			data["trust"] = clampi(int(data["trust"]) + 2, 0, 100)
			txt = "%s rozprášen ve vzduchu. Odměna 150 kr, žádná kořist." % UFO_NAMES[kind]
		"shot_down":
			data["trust"] = clampi(int(data["trust"]) - 2, 0, 100)
			txt = "Stíhačky sestřeleny, piloti se katapultovali."
			# (0.7x) over land one of them does not come back on his own: a mission to fetch him
			if is_land(lat, lon) and Game.autotest() == "":
				var pm := generate_mission(Vector2(lat, lon), "pilot")
				pm["expires"] = float(data["day"]) + float(MTYPES["pilot"]["expire"])
				data["missions"].append(pm)
				txt += " Jeden se nehlásí - spadl v oblasti %s. Vetřelci ho hledají taky." % pm["place"]
				mission_found.emit(pm)
		"escaped", "fuel":
			txt = "UFO uniklo."
	# the battleship coming for the base does not turn back because the jets failed
	if f.get("strike", false) and not outcome in ["crashed", "destroyed"]:
		data["flights"].append(f)
		txt += " Bitevní loď letí dál k základně."
	# lost / damaged jets go to the workshop
	if lost < 0:
		lost = 1 if outcome == "shot_down" else 0
		damaged = 1 if jet_hp < 60 and outcome != "shot_down" else 0
	for c in crafts().duplicate():
		if c["kind"] == "jet" and int(c["target"]) == id:
			c["n"] = int(c.get("n", 1)) - lost
			if int(c["n"]) <= 0:
				crafts().erase(c)
	for i in lost:
		_repair_jet(5.0)
	for i in damaged:
		_repair_jet(1.5)
	var ast: Dictionary = data.get_or_add("stats", {})
	ast["jets_lost"] = int(ast.get("jets_lost", 0)) + lost
	ast["air_fights"] = int(ast.get("air_fights", 0)) + 1
	if outcome in ["crashed", "destroyed"]:
		ast["ufo_down"] = int(ast.get("ufo_down", 0)) + 1
	if lost > 0:
		txt += " Ztraceno stíhaček: %d (nová za 5 dní)." % lost
	if damaged > 0:
		txt += " Poškozeno: %d (oprava 1,5 dne)." % damaged
	_log(txt)
	save()
	changed.emit()
	return txt

# ---- missions ---------------------------------------------------------------------------------------
## `at` (lat, lon): where it has to be (a crashed or landed UFO); otherwise a random place on land.
func generate_mission(at := Vector2.INF, force := "") -> Dictionary:
	var types := ["crash", "crash", "landed", "abduction", "terror", "rescue", "sabotage", "convoy", "radar"]
	if float(data["day"]) < 4.0:
		types = ["crash", "crash", "landed", "abduction", "rescue"]
	elif int(data.get("month", 0)) >= QUARANTINE_FROM:
		types.append("quarantine")      # (Ari) late only: every fallen carrier lets a Líhavec out
	var t: String = types[rng.randi() % types.size()]
	if force != "":
		t = force
	var lat := 0.0
	var lon := 0.0
	var city := []
	if at != Vector2.INF:
		lat = at.x; lon = at.y
	elif t in ["terror", "quarantine"]:
		# (2026-11-27) terror hits a real city: the place on the globe is the city itself
		city = pick_city()
		lat = float(city[2]) + rng.randf_range(-0.06, 0.06)
		lon = float(city[3]) + rng.randf_range(-0.06, 0.06)
	else:
		for tries in 200:
			# more often closer to home (the radar network is European)
			if rng.randf() < 0.55:
				lat = base_lat() + rng.randf_range(-14, 14)
				lon = base_lon() + rng.randf_range(-25, 25)
			else:
				lat = rad_to_deg(asin(rng.randf_range(-0.85, 0.95)))
				lon = rng.randf_range(-180, 180)
			if is_land(lat, lon):
				break
	var info: Dictionary = MTYPES[t]
	var clim := climate_at(lat, lon)
	var terr := terrain_at(lat, lon)
	var biome := "farm"
	var roll := rng.randf()
	if t == "terror":
		biome = "town" if roll < 0.75 else "industrial"
	elif t == "quarantine":
		biome = "town"
	elif abs(lat) > 63 or clim == "ice":
		biome = "polar"
	elif terr == "snow" or abs(lat) > 55:
		biome = "mountain" if roll < 0.5 else "forest"
	else:
		var fp := 0.34 if terr == "tropic" else 0.22       # (in the tropics more of the jungle)
		if roll < fp:
			biome = "forest"
		elif roll < fp + 0.14:
			biome = "industrial"
		elif roll < fp + 0.24:
			biome = "town"
		elif roll < fp + 0.32:
			biome = "mountain"
	# map size: terror = the whole town (huge), a big landed ship = large
	var size := "medium"
	match t:
		"terror": size = "colossal" if float(data["day"]) > 30 and rng.randf() < 0.6 else "huge"
		"landed": size = "colossal" if float(data["day"]) > 45 and rng.randf() < 0.3 else ("large" if rng.randf() < 0.5 else "medium")
		"crash": size = "small" if rng.randf() < 0.4 else "medium"
		"abduction": size = "small" if rng.randf() < 0.5 else "medium"
		"rescue", "sabotage": size = "large" if rng.randf() < 0.6 else "medium"
		"convoy": size = "medium" if rng.randf() < 0.6 else "large"
		"pilot": size = "medium" if rng.randf() < 0.5 else "large"
		"radar": size = "large"
		"bug": size = "medium" if rng.randf() < 0.6 else "large"
		"quarantine": size = "large"
	if biome == "polar":
		terr = "snow"
	if terr == "desert" and biome in ["farm", "forest", "mountain", "polar"]:
		biome = "desert"       # sand, rocks, ruins - not fields and cows
	if t == "pilot" and biome in ["town", "industrial", "farm"]:
		biome = "forest" if rng.randf() < 0.6 else "mountain"     # (he came down in the woods)
	if t == "pilot" and terr == "desert":
		biome = "desert"
	if t == "radar":
		biome = "base"         # the station: hangars, barracks, the tower (desert sand stays on the ground)
	if t == "convoy" and biome in ["town", "industrial", "polar"]:
		biome = "forest" if rng.randf() < 0.5 else "farm"     # (a convoy on a country road)
		if terr == "desert":
			biome = "desert"
	var id := int(data["next_id"])
	data["next_id"] = id + 1
	var exp_days: float = float(info["expire"]) * (1.0 + 0.4 * count("radar")) * bloc_k("radar") * radar_cover(lat, lon) * rng.randf_range(0.8, 1.3)
	var place := "%s, %s" % [city[0], city[1]] if not city.is_empty() else nearest_place(lat, lon)
	return {
		"id": id, "type": t, "lat": lat, "lon": lon, "place": place,
		"expires": float(data["day"]) + exp_days, "biome": biome, "race": "grey", "size": size, "terrain": terr,
		"extra_aliens": int(info["aliens"]) + int(float(data["day"]) / 20.0),
		"reward": int(info["reward"]), "seed": rng.randi() % 1000000,
	}

## Ground by place and season (the campaign starts at the end of April): snow in the north and
## the mountains, sand in the great deserts, otherwise the usual fields and woods.
func terrain_at(lat: float, lon: float) -> String:
	# (2026-11-27) the real climate of the place (earth_climate.png), no more boxes round the deserts
	var clim := climate_at(lat, lon)
	match clim:
		"desert": return "desert"
		"tropic": return "tropic"
		"ice": return "snow"
	var month := int((float(data.get("day", 0)) + 23.0) / 30.5) % 12      # 0 = April
	var north_winter := month >= 7          # (November - March)
	var south_winter := month >= 2 and month <= 4
	if absf(lat) > 62 or (north_winter and lat > 50) or (south_winter and lat < -50):
		return "snow"
	return "dry" if clim == "dry" else "temperate"

## The last mission appears on the globe at the base: the Orel takes off from there.
# ---- the aliens learn: what each mercenary keeps bringing, they learn to answer -------------------
const HABIT_GEAR := ["sniper", "shotgun", "magnum", "rocket_launcher", "autocannon", "minigun", "stun_baton", "stit",
	"pancir", "flare", "smoke_grenade", "mine", "grenade", "laser_rifle", "laser_cannon", "plasma_rifle"]
const HABIT_TEXT := {"sniper": "odstřelovačku - budou se k němu stahovat zblízka, krytem", "shotgun": "brokovnici - budou držet odstup",
	"magnum": "revolver - budou držet odstup", "rocket_launcher": "raketomet - nebudou se shlukovat", "autocannon": "kanón - budou se víc krýt",
	"minigun": "minigun - budou se skrývat a chodit zezadu", "stun_baton": "obušek - nepustí ho k sobě", "stit": "štít - budou střílet z boku a zezadu",
	"pancir": "pancéřové vesty - přinesou těžké zbraně a granáty", "flare": "světlice - budou se držet mimo světlo",
	"smoke_grenade": "kouř - budou čekat, až se rozplyne", "mine": "Claymore - budou chodit jinudy", "grenade": "granáty - nebudou se shlukovat",
	"laser_rifle": "laser - budou se víc krýt", "laser_cannon": "laserový kanón - nebudou se shlukovat", "plasma_rifle": "plazmu - budou se víc krýt"}

func _learn_habits(kits: Dictionary) -> void:
	var h: Dictionary = data.get("habits", {})
	for who in h:
		for it in h[who]:
			h[who][it] = float(h[who][it]) * 0.8          # they forget slowly
	for peer in kits:
		var who := String(Net.roster.get(peer, {}).get("name", "")) if Net.roster.has(peer) else String(Game.merc.get("name", ""))
		if who == "":
			continue
		if not h.has(who):
			h[who] = {}
		for it0 in kits[peer]:
			var it := "stit" if String(it0) == "stit_x" else String(it0)      # (a shield is a shield to them)
			if it in HABIT_GEAR:
				h[who][it] = float(h[who].get(it, 0.0)) + 1.0
	data["habits"] = h

## (0.64, the AI plan step 5) How each man fights, as the aliens lived it (ai_director.style_out):
## {merc name: [far | close | dug_in | loner]}. Forgotten slowly; known after about two missions.
## Never shown to the players (hardcore). Also the losses per mission, per difficulty (for the
## autotune to aim at: tools/autotune.sh).
func learn_styles(styles: Dictionary, lost := 0, men := 1) -> void:
	var h: Dictionary = data.get("styles", {})
	for who in h:
		for tg in h[who]:
			h[who][tg] = float(h[who][tg]) * 0.7
	for who in styles:
		if not h.has(who):
			h[who] = {}
		for tg in styles[who]:
			h[who][tg] = float(h[who].get(tg, 0.0)) + 1.0
	data["styles"] = h
	var stt: Dictionary = data.get("ai_stats", {})
	var d := difficulty()
	var e: Dictionary = stt.get(d, {"missions": 0, "men": 0, "lost": 0})
	e["missions"] = int(e["missions"]) + 1
	e["men"] = int(e["men"]) + men
	e["lost"] = int(e["lost"]) + lost
	stt[d] = e
	data["ai_stats"] = stt

func known_styles() -> Dictionary:
	var out := {}
	var h: Dictionary = data.get("styles", {})
	for who in h:
		var l := []
		for tg in h[who]:
			if float(h[who][tg]) >= 1.5:
				l.append(tg)
		if not l.is_empty():
			out[who] = l
	return out

## Who carries what so often that the aliens have learned it: {merc name: [items]}.
func known_habits() -> Dictionary:
	var out := {}
	var h: Dictionary = data.get("habits", {})
	for who in h:
		var l := []
		for it in h[who]:
			if float(h[who][it]) >= 2.2:
				l.append(it)
		if not l.is_empty():
			out[who] = l
	return out

## 0.7x Karanténa: from this month of the war (0 = the first)
const QUARANTINE_FROM := 3

## 0.7x Štěnice na lodi (zkušební mise): an unstopped ship that lands is now and then a chance to
## follow it home - only while we do not know where their base is, and not the giants (they land as
## maps of their own).
const BUG_CHANCE := 0.3
const BUG_FROM_DAY := 5.0
func _bug_ok(kind: String) -> bool:
	if float(data["day"]) < BUG_FROM_DAY or not kind in ["scout", "raider", "harvester"]:
		return false
	for mm in data["missions"]:
		if mm["type"] in ["alienbase", "bug"]:
			return false
	return true

## The tracker flew with them: the radar follows it to their base.
func _bug_tracked(_m: Dictionary) -> String:
	for mm in data["missions"]:
		if mm["type"] == "alienbase":
			return " Štěnice potvrdila, co už víme: letěla k jejich základně."
	_add_alien_base("Štěnice na trupu UFO dovedla radar až k základně vetřelců: %s. Mise čeká na globu.")
	return " Radar vede štěnici k jejich základně."

## No tracker: the ship is in the air - one more chance, for the interceptors.
func _bug_escaped(m: Dictionary) -> String:
	if not data.has("flights"):
		data["flights"] = []
	var id := int(data["next_id"])
	data["next_id"] = id + 1
	var f := {"id": id, "kind": String(m.get("crew_of", m.get("ufo", "raider"))), "lat": float(m.get("lat", base_lat())), "lon": float(m.get("lon", base_lon())),
		"heading": rng.randf_range(0, 360), "speed": rng.randf_range(15, 25), "until": float(data["day"]) + 0.12 + rng.randf_range(0.3, 0.45)}
	if not f["kind"] in ["scout", "raider", "harvester"]:
		f["kind"] = "raider"
	data["flights"].append(f)
	flight_found.emit(f)
	return " Loď odstartovala bez štěnice - radar ji drží, stíhačka ji ještě může dostat."

## The interrogation told us where they hide on Earth: a base underground (stays until destroyed).
## A captured Šedivák mostly knows only its own task - only now and then does it let slip
## where their base on Earth is (Výslech zajatce).
const GREY_TELLS := 0.15
func _grey_talks() -> void:
	for mm in data["missions"]:
		if mm["type"] == "alienbase":
			return
	if rng.randf() < GREY_TELLS:
		_add_alien_base()

func _add_alien_base(why := "") -> void:
	for mm in data["missions"]:
		if mm["type"] == "alienbase":
			return
	var m := generate_mission(Vector2.INF, "alienbase")
	m["type"] = "alienbase"
	m["size"] = "large"
	m["extra_aliens"] = int(MTYPES["alienbase"]["aliens"]) + int(float(data["day"]) / 15.0)
	m["reward"] = int(MTYPES["alienbase"]["reward"])
	m["expires"] = float(data["day"]) + 9999.0
	data["missions"].append(m)
	_log((why if why != "" else "Zajatý Šedivák při výslechu prozradil polohu jejich základny: %s. Mise čeká na globu.") % m["place"])

func _add_final() -> void:
	for mm in data["missions"]:
		if mm["type"] == "mars":
			return
	var id := int(data["next_id"])
	data["next_id"] = id + 1
	data["missions"].append({"id": id, "type": "mars", "lat": base_lat(), "lon": base_lon(), "place": "Mars - rudá pláň",
		"expires": float(data["day"]) + 9999.0, "biome": "mars", "terrain": "mars", "size": "large", "race": "myslodej",
		"group": "myslodejove", "extra_aliens": 4, "reward": 0, "seed": rng.randi() % 1000000})
	_log("Operace POSLEDNÍ ÚSVIT schválena. Pelikán čeká na startovací rampě. Poslední mise: Mars.")

func won() -> bool:
	return bool(data.get("won", false))

## The name of the place: the country (as in 1990), in a big country with its region
## ("Texas, USA", "Sibiř, SSSR"; at home in Czechoslovakia just the region: "Vysočina").
func nearest_place(lat: float, lon: float) -> String:
	var cn := country_name(lat, lon)
	if cn == "":
		return _old_place(lat, lon)
	var best := ""
	var bd := REGION_MAX
	for r in GeoData.REGIONS:
		if _country_of_iso(String(r[1])) != cn:
			continue
		var d := arc_deg(lat, lon, float(r[2]), float(r[3]))
		if d < bd:
			bd = d
			best = String(r[0])
	if best == "":
		return cn
	return best if cn == "Československo" else "%s, %s" % [best, cn]

## (before 2026-11-27, still the fallback at sea) the nearest of the few PLACES.
func _old_place(lat: float, lon: float) -> String:
	var best := ""
	var bd := 1e9
	for p in PLACES:
		var d := arc_deg(lat, lon, float(p[1]), float(p[2]))
		if d < bd:
			bd = d
			best = p[0]
	return best

## A real city for a terror mission: near home more often (the radar network is European).
func pick_city() -> Array:
	var near := []
	for c in GeoData.CITIES:
		if absf(float(c[2]) - base_lat()) < 14.0 and absf(wrapf(float(c[3]) - base_lon(), -180.0, 180.0)) < 25.0:
			near.append(c)
	var pool: Array = near if not near.is_empty() and rng.randf() < 0.55 else GeoData.CITIES
	return pool[rng.randi() % pool.size()]

## Parameters handed to the mission scene (and to every client).
func mission_params(m: Dictionary) -> Dictionary:
	var p := m.duplicate()
	p["night"] = is_night(float(m["lon"]), float(m.get("lat", base_lat())))
	p["hour"] = local_hour(float(m["lon"]))
	# (0.62) the sun over the place itself: the mission's light matches the globe
	var sun := sun_at(float(m.get("lat", base_lat())), float(m["lon"]))
	p["sun"] = sun.x
	p["sun_az"] = sun.y
	p["type_name"] = MTYPES[m["type"]]["name"]
	p["stash"] = stash()
	p["allot"] = allot()
	p["nemesis"] = (data.get("nemesis", {}) as Dictionary).keys()
	p["armory"] = data["armory"].duplicate()
	p["research"] = active_research()
	p["cid"] = str(data.get("cid", ""))
	p["day"] = float(data["day"])
	p["osetrovna"] = count("osetrovna") > 0
	p["transport"] = transport()
	p["late"] = int(data.get("month", 0)) >= 3
	p["habits"] = known_habits()
	p["styles"] = known_styles()
	p["fallen"] = (data.get("fallen", []) as Array).duplicate(true)
	if String(m.get("type", "")) == "base":
		# the defence happens inside our own base
		p["base"] = data["base"].duplicate(true)
		p["grid_w"] = GRID_W
		p["grid_h"] = GRID_H
		p["attack"] = true
	return p

## The base fell to a raid (lost defence, the team fled, or nobody went): the campaign is over
## (Ari 2026-11-13: "pokud to hráči nedají, konec hry"). Returns the KONEC text for the report.
const BASE_RAID_FROM := 70.0      # (0.80: was 30) about halfway to Mars
const RAIDS_MAX := 2               # (0.80) raids a campaign at most (shot down or not)...
func raids_max() -> int:           # ...and only one when towers guard the entrance
	return 1 if count("laser_vez") + count("plazma_vez") > 0 and int(data.get("raids", 0)) >= 1 else RAIDS_MAX
## (0.80 Ari) how often the radar finds something, in days (was 0.6-1.6), and the base's share of a
## mission's reward (was 1.0: the budget had 15-35 thousand from the 3rd month on)
const RADAR_EVERY := [1.2, 3.2]
const BASE_PAY := 0.67
func _base_fell(why: String) -> String:
	_game_over("base")
	_log("Základna (%s) padla. %s Projekt X skončil." % [base_place(), why])
	return "KONEC\nVetřelci obsadili základnu (%s). %s Velín mlčí, hangár hoří, ze sklepů se ozývají jen jejich hlasy.\nProjekt X skončil." % [base_place(), why]

## After the team comes back.
## True while the replacement Kondor is still on its way (after a lost team).
func kondor_ready() -> bool:
	return float(data["day"]) >= float(data.get("kondor_ready", 0.0))

func kondor_hours() -> int:
	return maxi(1, ceili((float(data.get("kondor_ready", 0.0)) - float(data["day"])) * 24.0))

## The whole team fell: the Kondor stays out there with everything in its hold.
## What the team carried beyond the free base allotment is gone from the armory;
## a replacement Kondor comes to the hangar a day later, so the war goes on.
func _kondor_lost(kits: Dictionary) -> String:
	var carried := {}
	for peer in kits:
		for it in kits[peer]:
			carried[it] = int(carried.get(it, 0)) + 1
	var base: Dictionary = allot()
	var crew := maxi(1, kits.size())
	var lost := []
	for it in carried:
		var have := int(data["armory"].get(it, 0))
		var gone := mini(have, maxi(0, int(carried[it]) - int(base.get(it, 0)) * crew))
		if gone > 0:
			data["armory"][it] = have - gone
			if int(data["armory"][it]) <= 0:
				data["armory"].erase(it)
			lost.append("%s %dx" % [Game.ITEMS[it]["short"] if Game.ITEMS.has(it) else it, gone])
	data["kondor_ready"] = float(data["day"]) + 1.0
	var txt := " Kondor se nevrátil - jeho náklad je ztracen"
	txt += (": " + ", ".join(lost) + ".") if not lost.is_empty() else "."
	txt += " Náhradní Kondor dorazí do hangáru za 24 hodin."
	return txt

## Of what one merc lost, the pieces that were his own (the locker): the free allotment covers
## the first ones, his locker the next, the base's armory the rest.
func locker_part(kit: Array, lost: Dictionary, from_locker: Dictionary) -> Dictionary:
	var out := {}
	for it in lost:
		var n := int(lost[it])
		var had := kit.count(it)
		var free := mini(had, int(allot().get(it, 0)))
		var paid_lost := maxi(0, n - free)      # (what is lost counts against the free allotment first)
		var mine := mini(paid_lost, int(from_locker.get(it, 0)))
		if mine > 0:
			out[it] = mine
	return out

## The armory loses what the team took from it and did not bring back.
func _gear_lost(kits: Dictionary, lost: Dictionary, lockers: Dictionary) -> String:
	var gone := {}
	for peer in lost:
		var kit: Array = kits.get(peer, [])
		var mine := locker_part(kit, lost[peer], lockers.get(peer, {}))
		for it in lost[peer]:
			var n := int(lost[peer][it])
			var had := kit.count(it)
			var free := mini(had, int(allot().get(it, 0)))
			var paid_lost := maxi(0, n - free)
			var from_armory := paid_lost - int(mine.get(it, 0))
			if from_armory > 0:
				gone[it] = int(gone.get(it, 0)) + from_armory
	var l := []
	for it in gone:
		var have := int(data["armory"].get(it, 0))
		var g := mini(have, int(gone[it]))
		if g <= 0:
			continue
		data["armory"][it] = have - g
		if int(data["armory"][it]) <= 0:
			data["armory"].erase(it)
		l.append("%s %dx" % [Game.ITEMS[it]["short"] if Game.ITEMS.has(it) else it, g])
	return (" Ze skladu ubylo (spotřebováno nebo zůstalo venku): " + ", ".join(l) + ".") if not l.is_empty() else ""

## (2026-11-27) Things of ours the team carried home over what it took (picked up from the ground
## after a won mission, a friend's piece found out there...): back into the armory.
func gear_brought(items: Dictionary) -> String:
	var l := []
	for it in items:
		var n := int(items[it])
		if n <= 0 or not Game.ITEMS.has(it):
			continue
		data["armory"][it] = int(data["armory"].get(it, 0)) + n
		l.append("%s %dx" % [Game.ITEMS[it].get("short", it), n])
	if l.is_empty():
		return ""
	var t := "Tým přivezl navíc do skladu: " + ", ".join(l) + "."
	_log(t)
	save()
	changed.emit()
	return " " + t

func mission_done(id: int, success: bool, kills: int, captures: int, lost_mercs: int, civ_saved := 0, civ_dead := 0, races := [], loot := {}, wiped := false, kits := {}, q := 1.0, lost_gear := {}, lockers := {}, fallen_site := {}) -> String:
	# (0.7x Štěnice) not loot: the tracker on their hull
	var tagged := int(loot.get("bug_tag", 0)) > 0
	loot.erase("bug_tag")
	# what the team brought home: research needs it, Moskovium pays for alien tech
	var found: Dictionary = data.get("found", {})
	var got := []
	if count("cela") == 0:
		# nowhere to keep them: the captives do not survive the trip
		for k in loot.keys():
			if String(k).begins_with("live_") and int(loot[k]) > 0:
				var ck := "corpse_" + String(k).substr(5)
				loot[ck] = int(loot.get(ck, 0)) + int(loot[k])
				loot[k] = 0
				_log("Zajatec cestu nepřežil - základna nemá celu pro vetřelce.")
	# every further live Šedivák in the cell is another chance it gives away where their base is
	if researched("vyslech"):
		for gk in ["live_grey", "live_grey_velitel"]:
			for gi in int(loot.get(gk, 0)):
				_grey_talks()
	for k in loot:
		if int(loot[k]) <= 0:
			continue
		found[k] = int(found.get(k, 0)) + int(loot[k])
		if String(k).begins_with("vrak_") and not k in data.get("wrecks_seen", []):
			data["wrecks_seen"] = data.get("wrecks_seen", []) + [k]      # (the encyclopedia's ship notes open)
		if k == "moskovium":
			data["moskovium"] = moskovium() + int(loot[k])
		got.append("%s %d%s" % [loot_name(k), int(loot[k]), " g" if k == "moskovium" else "x"])
	for r in WRECKS:
		var need := int(WRECKS[r])
		if int(found.get("trosky_" + r, 0)) >= need:
			found["trosky_" + r] = int(found["trosky_" + r]) - need
			found["corpse_" + r] = int(found.get("corpse_" + r, 0)) + 1
			got.append("%s 1x (seskládán z trosek)" % race_name(r))
			_log("Dílna seskládala z trosek celý kus: %s. Laboratoř ho může rozebrat." % race_name(r))
	data["found"] = found
	# Analýza UFO - Průzkumník: the first wreck in the hangar is not as dead as it looks
	if int(found.get("vrak_scout", 0)) > 0 and not data.has("vrak_signal"):
		data["vrak_signal"] = float(data["day"]) + randf_range(4.0, 7.0)
	# Analýza UFO - Nájezdník: its controls keep a reserve of their own
	if int(found.get("vrak_raider", 0)) > 0 and not data.has("vrak_raider_t"):
		data["vrak_raider_t"] = float(data["day"]) + randf_range(6.0, 10.0)
	# Analýza UFO - Zásobovací loď: its command set still takes their updates
	if int(found.get("vrak_supply", 0)) > 0 and not data.has("vrak_supply_t"):
		data["vrak_supply_t"] = float(data["day"]) + randf_range(10.0, 14.0)
	# Analýza UFO - Bitevní loď: its strategic set compares where it lies with where we are
	if int(found.get("vrak_battleship", 0)) > 0 and not data.has("vrak_battleship_t"):
		data["vrak_battleship_t"] = float(data["day"]) + randf_range(12.0, 17.0)
	# Analýza UFO - Sklízeč: the converter wakes up on its own
	if int(found.get("vrak_harvester", 0)) > 0 and not data.has("vrak_harvester_t"):
		data["vrak_harvester_t"] = float(data["day"]) + randf_range(8.0, 12.0)
	var gear_txt := _gear_lost(kits, lost_gear, lockers)
	_nemesis_tick()
	_learn_habits(kits)
	# the archive learns what the team has met
	var seen: Array = data.get("seen_races", [])
	for r in races:
		if not r in seen:
			seen.append(r)
	data["seen_races"] = seen
	var m := {}
	for mm in data["missions"]:
		if int(mm["id"]) == id:
			m = mm
	if m.is_empty():
		return ""
	data["missions"].erase(m)
	data.erase("in_mission")
	# the transport (and its escort) fly home - unless the whole team fell and it is lost out there
	for c in crafts().duplicate():
		if c["kind"] != "jet" and int(c["target"]) == id:
			if wiped and not success and m["type"] != "base":
				crafts().erase(c)
			else:
				c["state"] = "back"
	if m["type"] == "radar":
		_radar_area(float(m.get("lat", base_lat())), float(m.get("lon", base_lon())), success)
	var bug_txt := ""
	if m["type"] == "bug":
		bug_txt = _bug_tracked(m) if tagged and success else _bug_escaped(m)
	if m["type"] == "mars":
		if success:
			data["won"] = true
			data["end_day"] = float(data["day"])
			_log("VÍTĚZSTVÍ. Velký mozek je mrtvý, velín na Marsu zničen.")
		else:
			data["missions"].append(m)       # the Orel can fly again
	var info: Dictionary = MTYPES[m["type"]]
	# the mercenaries take their share of the reward (paid to them after the mission)
	# the base's part of the reward (the mercenaries' pay goes to them, see the mission's end)
	var money := int(((int(int(m["reward"]) * 0.6) if success else 0) + kills * 40 + captures * 160 + civ_saved * 60) * q * BASE_PAY)
	data["credits"] = int(data["credits"]) + money
	var dt: int = (int(info["trust"]) if success else (-2 if m["type"] == "bug" else -6)) + civ_saved * 2 - civ_dead
	data["trust"] = clampi(int(data["trust"]) + dt, 0, 100)
	var st: Dictionary = data["stats"]
	st["kills"] = int(st["kills"]) + kills
	st["captures"] = int(st["captures"]) + captures
	st["missions"] = int(st["missions"]) + 1
	if success:
		st["won"] = int(st["won"]) + 1
	# (0.7x) for the end-of-campaign screen
	st["civ_saved"] = int(st.get("civ_saved", 0)) + civ_saved
	st["civ_dead"] = int(st.get("civ_dead", 0)) + civ_dead
	st["mercs_lost"] = int(st.get("mercs_lost", 0)) + lost_mercs
	st["earned"] = int(st.get("earned", 0)) + money
	data["day"] = float(data["day"]) + 0.12   # flight home
	var txt := "%s (%s): %s. Do rozpočtu základny +%d kr, důvěra %+d." % [info["name"], m["place"], "úspěch" if success else "neúspěch", money, dt]
	if lost_mercs > 0:
		txt += " Padlí: %d." % lost_mercs
	if civ_saved + civ_dead > 0:
		txt += " Civilisté: zachráněno %d, mrtvých %d." % [civ_saved, civ_dead]
	if not got.is_empty():
		txt += " Kořist: " + ", ".join(got) + "."
	var fell := ""
	if m["type"] == "base" and not success:
		pass       # (the base fell: see below, after the mission's own line in the log)
	elif wiped and not success:
		var kl := _kondor_lost({})
		txt += kl if transport() != "heli" else kl.replace("Kondoru", "Čápa").replace("Kondor", "Čáp")
	var rec_txt := ""
	if m["type"] == "recovery":
		rec_txt = _recovered(fallen_site.get("brought", []), success)
	elif not success and not fallen_site.is_empty():
		# (Ari 2026-11-30: „funguje ta záchranná mise? Nějak se neukazuje") not only when the whole
		# team fell: whoever was left out there on a failed mission can be fetched with his kit
		rec_txt = _add_recovery(m, fallen_site)
	elif success and not (fallen_site.get("brought", []) as Array).is_empty():
		# (Ari 2026-11-26) a man fell, the rest won: his kit comes home with the team, no carrying
		rec_txt = _recovered(fallen_site["brought"], true)
	txt += gear_txt + bug_txt + rec_txt
	_log(txt)
	if m["type"] == "base" and not success:
		fell = _base_fell("Obrana selhala.")
	save()
	changed.emit()
	return (fell + "\n\n" + txt) if fell != "" else txt

# ---- (Ari 2026-11-26) the whole team fell: a second chance to fetch what they carried --------------
## The site stays on the globe for a few days ("Vyzvednout padlé"): the same place and map, the bodies
## where they fell with what they carried, the aliens who survived still around. Who brings a fallen
## man's kit home gives the base back its armory pieces, the player his own locker pieces and the parts
## on his guns (Game.claim_returns). A recovery that fails is the end of it - no third chance.
const RECOVERY_TYPES := ["crash", "landed", "abduction", "terror", "rescue", "sabotage", "convoy", "radar", "quarantine", "bug", "pilot"]
const RETURNS_KEPT := 30

## Of what one merc lost, the part that was the base's (not the free allotment, not his locker).
func armory_part(kit: Array, lost: Dictionary, from_locker: Dictionary) -> Dictionary:
	var mine := locker_part(kit, lost, from_locker)
	var out := {}
	for it in lost:
		var n := int(lost[it])
		var free := mini(kit.count(it), int(allot().get(it, 0)))
		var a := maxi(0, n - free) - int(mine.get(it, 0))
		if a > 0:
			out[it] = a
	return out

func _add_recovery(m: Dictionary, site: Dictionary) -> String:
	var bodies: Array = site.get("bodies", [])
	if not String(m["type"]) in RECOVERY_TYPES or bodies.is_empty() or data.get("lost", false):
		return ""
	var r := m.duplicate(true)
	r["of_type"] = String(m["type"])
	r["type"] = "recovery"
	r["id"] = int(data["next_id"])
	data["next_id"] = int(r["id"]) + 1
	r["expires"] = float(data["day"]) + float(MTYPES["recovery"]["expire"])
	r["reward"] = 0
	r["extra_aliens"] = 0
	r["bodies"] = bodies
	r["survivors"] = site.get("survivors", [])
	r.erase("crew_of")
	data["missions"].append(r)
	mission_found.emit(r)
	var names := []
	for b in bodies:
		names.append(String(b.get("name", "?")))
	return " Těla (%s) i s výstrojí leží v oblasti %s. Kdo je do %d hodin vyzvedne, vrátí výstroj domů." % [", ".join(names), m["place"], int(float(MTYPES["recovery"]["expire"]) * 24.0)]

## A recovery mission came home: @brought = the bodies whose kit somebody carried to the transport.
func _recovered(brought: Array, success: bool) -> String:
	if brought.is_empty():
		return " Výstroj padlých zůstala venku a je ztracena." if not success else ""
	var back := {}
	var rets: Array = data.get("returns", [])
	var names := []
	for b in brought:
		names.append(String(b.get("name", "?")))
		var ar: Dictionary = b.get("armory", {})
		for it in ar:
			data["armory"][it] = int(data["armory"].get(it, 0)) + int(ar[it])
			back[it] = int(back.get(it, 0)) + int(ar[it])
		if not (b.get("locker", {}) as Dictionary).is_empty() or not (b.get("mods", {}) as Dictionary).is_empty():
			rets.append({"rid": str(data.get("cid", "")) + ":" + str(randi()), "uid": String(b.get("uid", "")), "name": String(b.get("name", "")),
				"locker": b.get("locker", {}), "mods": b.get("mods", {}), "cid": str(data.get("cid", ""))})
	while rets.size() > RETURNS_KEPT:
		rets.remove_at(0)
	data["returns"] = rets
	var l := []
	for it in back:
		l.append("%s %dx" % [Game.ITEMS[it]["short"] if Game.ITEMS.has(it) else it, int(back[it])])
	return " Výstroj padlých (%s) je doma%s" % [", ".join(names), (": do skladu se vrátilo " + ", ".join(l) + ".") if not l.is_empty() else "."]

# ---- research, building, shop -----------------------------------------------------------------
## 0.57: what research gives Project X is a design - the workshop has to make it before anyone has it.
const UPGRADES := {
	"vesta": {"name": "Keramické vložky do vest", "cr": 600, "days": 3.0},
	"batohy": {"name": "Výsadkové batohy", "cr": 700, "days": 3.0},
	"vysilacky": {"name": "Helmové vysílačky", "cr": 500, "days": 3.0},
	"detektor": {"name": "Citlivější detektory", "cr": 500, "days": 2.0},
	"detektor_opasek": {"name": "Displeje detektoru do helem", "cr": 400, "days": 2.0},
	"psi_clona": {"name": "Psionické clony do helem", "cr": 1200, "al": 10, "days": 5.0},
	"psi_ochrana": {"name": "Lodní psionická ochrana CPS-01 (Pelikán)", "cr": 2500, "al": 40, "days": 6.0},
	"pancir_letadel": {"name": "Pancéřování letadel", "cr": 1200, "al": 20, "days": 4.0},
	"vzduch_laser": {"name": "Laserové kulomety stíhaček", "cr": 1200, "days": 4.0},
	"vzduch_laser_delo": {"name": "Laserová děla stíhaček", "cr": 1600, "mk": 10, "days": 5.0},
	"vzduch_plazma": {"name": "Plazmové kulomety stíhaček", "cr": 2000, "mk": 30, "days": 5.0},
	"vzduch_plazma_delo": {"name": "Plazmová děla stíhaček", "cr": 2600, "mk": 50, "days": 6.0},
}

## Researched and (if it is a thing) made.
func built(id: String) -> bool:
	return researched(id) and (not UPGRADES.has(id) or id in data.get("built", []))

func active_research() -> Array:
	return (data["research"]["done"] as Array).filter(func(r): return built(String(r)))

func upgrade_price(id: String) -> int:
	return int(round(float(UPGRADES[id]["cr"]) * econ() / 10.0) * 10)

func upgrade_coming(id: String) -> bool:
	return _made_orders().any(func(o): return o["item"] == "up_" + id)

func can_make_upgrade(id: String) -> bool:
	var u: Dictionary = UPGRADES.get(id, {})
	return not u.is_empty() and researched(id) and not built(id) and not upgrade_coming(id) and workshop_lines() > 0 \
		and int(data["credits"]) >= upgrade_price(id) and alloys() >= int(u.get("al", 0)) and moskovium() >= int(u.get("mk", 0))

func make_upgrade(id: String) -> bool:
	if not can_make_upgrade(id):
		return false
	var u: Dictionary = UPGRADES[id]
	var cr := upgrade_price(id)
	data["credits"] = int(data["credits"]) - cr
	_pay(int(u.get("al", 0)), int(u.get("mk", 0)))
	_queue("up_" + id, float(u["days"]) * make_k(), {}, {"cr": cr, "al": int(u.get("al", 0)), "mk": int(u.get("mk", 0))})
	_log("Dílna začala vyrábět: " + String(u["name"]) + ".")
	save()
	changed.emit()
	return true

func _upgrade_ready(id: String) -> void:
	if not data.has("built"):
		data["built"] = []
	if not id in data["built"]:
		data["built"].append(id)
	_log("Dílna dokončila: %s. Je to ve výzbroji." % String(UPGRADES.get(id, {}).get("name", id)))

func researched(id: String) -> bool:
	return (active or viewer) and id in data["research"]["done"]

func research_available(id: String) -> bool:
	if researched(id) or data["research"]["current"] == id:
		return false
	for c in needs_list(id):
		if not c[1]:
			return false
	return true

## Every condition of a project: [text, met].
func needs_list(id: String) -> Array:
	var n: Dictionary = RESEARCH[id]["needs"]
	var st: Dictionary = data.get("stats", {})
	var found: Dictionary = data.get("found", {})
	var out := []
	var reqs: Array = []
	if n.has("research"):
		reqs = n["research"] if n["research"] is Array else [n["research"]]
	for r in reqs:
		out.append(["výzkum: " + RESEARCH[r]["name"], researched(r)])
	if n.has("corpse"):
		var cr := String(n["corpse"])
		if WRECKS.has(cr):
			var have := int(found.get("corpse_" + cr, 0)) > 0
			out.append(["trosky: %s (%d/%d)" % [race_name(cr), int(WRECKS[cr]) if have else int(found.get("trosky_" + cr, 0)), int(WRECKS[cr])], have])
		else:
			out.append(["tělo: " + race_name(cr), int(found.get("corpse_" + cr, 0)) > 0])
	if n.has("live"):
		var lv := String(n["live"])
		var ok := false
		var what := "živý zajatec"
		if lv == "any":
			ok = int(st.get("captures", 0)) > 0 and data.get("legacy_caps", false)
			for k in found:
				if String(k).begins_with("live_") and int(found[k]) > 0:
					ok = true
		elif lv == "officer":
			what = "živý velitel (nebo Mysloděj)"
			for k in found:
				if String(k).begins_with("live_") and (String(k).ends_with("_velitel") or String(k) == "live_myslodej") and int(found[k]) > 0:
					ok = true
		else:
			what = "živý " + race_name(lv)
			ok = int(found.get("live_" + lv, 0)) > 0
		out.append([what, ok])
	if n.has("loot") and n["loot"] is Array:
		# any one of them will do (X-WEP-000: the first alien weapon of any kind)
		out.append(["kořist: zbraň vetřelců", (n["loot"] as Array).any(func(k): return int(found.get(k, 0)) > 0)])
	elif n.has("loot"):
		out.append(["kořist: " + loot_name(n["loot"]), int(found.get(n["loot"], 0)) > 0])
	if n.has("seen"):
		out.append(["setkání: " + race_name(n["seen"]), n["seen"] in data.get("seen_races", [])])
	if n.has("kills"):
		out.append(["zabitý vetřelec", int(st.get("kills", 0)) >= int(n["kills"])])
	if n.has("captures"):
		out.append(["živý zajatec", int(st.get("captures", 0)) >= int(n["captures"])])
	return out

func needs_text(id: String) -> String:
	var parts := []
	for c in needs_list(id):
		if not c[1]:
			parts.append(c[0])
	return "vyžaduje: " + ", ".join(parts) if not parts.is_empty() else ""

## What a project leads to (the ones that list it).
func leads_to(id: String) -> Array:
	var out := []
	for k in RESEARCH:
		var n: Dictionary = RESEARCH[k]["needs"]
		if n.has("research"):
			var reqs: Array = n["research"] if n["research"] is Array else [n["research"]]
			if id in reqs:
				out.append(k)
	return out

func race_name(r: String) -> String:
	return String(RACE_INFO[r][0]) if RACE_INFO.has(r) else r

func loot_name(k: String) -> String:
	if k.begins_with("corpse_"):
		return "tělo: " + race_name(k.substr(7))
	if k.begins_with("live_"):
		return "živý zajatec: " + race_name(k.substr(5))
	if k.begins_with("trosky_"):
		return "trosky: " + race_name(k.substr(7))
	if k.begins_with("vrak_"):
		return "vrak UFO: " + String(UFO_NAMES.get(k.substr(5), k.substr(5))).get_slice(" (", 0)
	return String(LOOT_NAMES.get(k, k))

func start_research(id: String) -> bool:
	if not research_available(id) or data["research"]["current"] != "":
		return false
	var cost: int = research_cost(id)
	var mk := int(RESEARCH[id].get("mk", 0))
	if int(data["credits"]) < cost or moskovium() < mk:
		return false
	data["credits"] = int(data["credits"]) - cost
	data["moskovium"] = moskovium() - mk
	data["research"]["current"] = id
	data["research"]["progress"] = 0.0
	data["research"]["paid"] = 0.0
	_log("Zahájen výzkum: " + RESEARCH[id]["name"])
	save()
	changed.emit()
	return true

func count(ftype: String) -> int:
	var n := 0
	for c in data["base"]:
		if c["type"] == ftype and float(c["days"]) <= 0:
			n += 1
	return n

## A facility can only go next to a finished one (the corridor has to lead somewhere).
func can_build_at(index: int) -> bool:
	var b: Array = data["base"]
	if String(b[index]["type"]) != "":
		return true
	var x := index % GRID_W
	var z := index / GRID_W
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + d.x
		var nz: int = z + d.y
		if nx >= 0 and nz >= 0 and nx < GRID_W and nz < GRID_H and String(b[nz * GRID_W + nx]["type"]) != "":
			return true
	return false

func build(index: int, ftype: String) -> bool:
	var cell: Dictionary = data["base"][index]
	var f: Dictionary = FACILITIES[ftype]
	if cell["type"] != "" or int(data["credits"]) < facility_cost(ftype) or not can_build_at(index) or not facility_open(ftype):
		return false
	data["credits"] = int(data["credits"]) - facility_cost(ftype)
	data["base"][index] = {"type": ftype, "days": facility_days(ftype), "paid": facility_cost(ftype)}
	_log("Stavba zahájena: " + f["name"])
	save()
	changed.emit()
	return true

# ---- (Ari 2026-11-22) tearing a room down, building another one in its place ----------------------
## The rooms the base was dug around: the lift (velín), the hangar and the quarters stay.
const FIXED_ROOMS := ["velin", "hangar", "ubikace"]
## Of what the room cost: a finished one gives back a little (the fittings), a dig cut short more.
const REFUND_DONE := 0.3
const REFUND_BUILDING := 0.75
## Only one of these on the base.
const UNIQUE_ROOMS := ["cela", "maskovani", "psi_gen"]

## What tearing this room down gives back (credits).
func refund_of(index: int) -> int:
	var c: Dictionary = data["base"][index]
	var ty := String(c["type"])
	if ty == "":
		return 0
	var paid := int(c.get("paid", facility_cost(ty)))
	var k := REFUND_BUILDING if float(c["days"]) > 0.0 else REFUND_DONE
	return int(round(float(paid) * k / 10.0) * 10)

## Would the other rooms still reach the lift without this one? (the corridors run room to room)
func _still_linked(without: int) -> bool:
	var b: Array = data["base"]
	if String(b[0]["type"]) == "" or without == 0:
		return false
	var seen := {0: true}
	var todo := [0]
	while not todo.is_empty():
		var i: int = todo.pop_back()
		var x := i % GRID_W
		var z := i / GRID_W
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + d.x
			var nz: int = z + d.y
			if nx < 0 or nz < 0 or nx >= GRID_W or nz >= GRID_H:
				continue
			var n := nz * GRID_W + nx
			if n == without or seen.has(n) or String(b[n]["type"]) == "":
				continue
			seen[n] = true
			todo.append(n)
	for i in b.size():
		if i != without and String(b[i]["type"]) != "" and not seen.has(i):
			return false
	return true

func _base_under_attack() -> bool:
	return (data.get("missions", []) as Array).any(func(m): return String(m.get("type", "")) == "base")

## Why this room cannot go away now ("" = it can). keep_slot: the room is replaced, not dug out,
## so the corridors stay (a rebuild never cuts a room off).
func demolish_why(index: int, keep_slot := false) -> String:
	if viewer:
		return "O základně rozhoduje hostitel - je to jeho základna."
	if index < 0 or index >= data["base"].size():
		return "Tady nic není."
	var c: Dictionary = data["base"][index]
	var ty := String(c["type"])
	if ty == "":
		return "Tady je jen hlína a skála."
	if ty in FIXED_ROOMS:
		return {"velin": "Velín se vstupním výtahem drží celou základnu.",
			"hangar": "Hangár je domov transportéru a stíhaček.",
			"ubikace": "V ubikacích spí vojáci."}[ty]
	if _base_under_attack():
		return "Základna je pod útokem - teď se nebourá."
	var done := float(c["days"]) <= 0.0
	if done and count(ty) == 1:
		match ty:
			"laborator":
				return "Je to poslední laboratoř - bez ní by výzkum stál."
			"dilna":
				if not _made_orders().is_empty():
					return "V dílně se vyrábí - nejdřív výrobu dokončit nebo zrušit."
			"cela":
				for k in (data.get("found", {}) as Dictionary):
					if String(k).begins_with("live_") and int(data["found"][k]) > 0:
						return "V cele sedí živý zajatec."
	if not keep_slot and not _still_linked(index):
		return "Na tuhle místnost navazují další - bez ní by k nim nevedla chodba."
	return ""

## Tears the room down (or calls off the dig); some of the money comes back.
func demolish(index: int) -> bool:
	if demolish_why(index) != "":
		return false
	var c: Dictionary = data["base"][index]
	var ty := String(c["type"])
	var back := refund_of(index)
	var was_done := float(c["days"]) <= 0.0
	data["credits"] = int(data["credits"]) + back
	data["base"][index] = {"type": "", "days": 0.0}
	_log(("Zbouráno: %s (vráceno %d kr)" if was_done else "Stavba zrušena: %s (vráceno %d kr)") % [FACILITIES[ty]["name"], back])
	save()
	changed.emit()
	return true

## What a rebuild costs on top of what the old room gives back (can be below 0 = money comes back).
func rebuild_cost(index: int, ftype: String) -> int:
	return facility_cost(ftype) - refund_of(index)

## Why this room cannot become ftype now ("" = it can).
func rebuild_why(index: int, ftype: String) -> String:
	var why := demolish_why(index, true)
	if why != "":
		return why
	var ty := String(data["base"][index]["type"])
	if ftype == ty:
		return "Tahle místnost už tu je."
	if not FACILITIES.has(ftype) or ftype in FIXED_ROOMS:
		return "Tohle se postavit nedá."
	if not facility_open(ftype):
		return "Nejdřív je potřeba výzkum."
	if ftype in UNIQUE_ROOMS and data["base"].any(func(c): return String(c["type"]) == ftype):
		return "Základna ji už má - stačí jedna."
	if int(data["credits"]) < rebuild_cost(index, ftype):
		return "Na tohle teď nemáme peníze."
	return ""

## Tears the room down and digs another one in its place (the old fittings pay for part of it).
func rebuild(index: int, ftype: String) -> bool:
	if rebuild_why(index, ftype) != "":
		return false
	var old := String(data["base"][index]["type"])
	var back := refund_of(index)
	data["credits"] = int(data["credits"]) - rebuild_cost(index, ftype)
	data["base"][index] = {"type": ftype, "days": facility_days(ftype), "paid": facility_cost(ftype)}
	_log("Přestavba: %s → %s (vráceno %d kr)" % [FACILITIES[old]["name"], FACILITIES[ftype]["name"], back])
	save()
	changed.emit()
	return true

func unlocked(item: String) -> bool:
	return not LOCKED_BY.has(item) or researched(LOCKED_BY[item])

## (2026-12-10, Ari) every soldier has the radio clipped to the vest: old saves had radios in the
## armoury - they go back to the supplier (the price paid, 64 kr each).
const RADIO_REFUND := 64
func _radios_out() -> void:
	var arm: Dictionary = data.get("armory", {})
	var n := int(arm.get("radio", 0))
	if n <= 0:
		arm.erase("radio")
		return
	arm.erase("radio")
	data["credits"] = int(data.get("credits", 0)) + n * RADIO_REFUND
	_log("Vysílačky jsou teď napevno u pasu vojáků. %d× vysílačka ze skladu vrácena dodavateli (+%d kr)." % [n, n * RADIO_REFUND])

func price(item: String) -> int:
	if not SHOP.has(item):
		return 0
	var p: float = float(SHOP[item]) * econ() * SHOP_K
	if String(Game.ITEMS.get(item, {}).get("type", "")) in ["ammo", "grenade", "flare", "medkit"]:
		p *= pow(0.9, count("sklad"))
	return int(p)

func moskovium() -> int:
	return int(data.get("moskovium", 0))

## Ordinary things for the base: bought outside, here the next day.
func buy(item: String) -> bool:
	if workshop_item(item) or not unlocked(item) or int(data["credits"]) < price(item):
		return false
	data["credits"] = int(data["credits"]) - price(item)
	order(item)
	save()
	changed.emit()
	return true

## (0.7x) The armory basket: buys {item: count} for the base in one go, as far as the budget goes
## (in the basket's order). Returns what was bought.
func buy_many(cart: Dictionary) -> Dictionary:
	var got := {}
	for item in cart:
		for i in int(cart[item]):
			if workshop_item(item) or not unlocked(item) or int(data["credits"]) < price(item):
				break
			data["credits"] = int(data["credits"]) - price(item)
			order(item)
			got[item] = int(got.get(item, 0)) + 1
	if not got.is_empty():
		save()
		changed.emit()
	return got

# ---- the workshop: what research opened is not bought, it is made here ----------------------------
## Everything a research unlocks (our own heavy guns too) - nobody sells it, the workshop makes it.
func workshop_item(item: String) -> bool:
	return LOCKED_BY.has(item)

func alloys() -> int:
	return int((data.get("found", {}) as Dictionary).get("slitiny", 0))

## Days one piece takes on one line.
func make_days(item: String) -> float:
	return clampf(float(SHOP.get(item, 400)) / 400.0, 0.5, 6.0) * make_k()

func workshop_lines() -> int:
	return count("dilna")

## Like the laboratories and research: one queue, and every further workshop makes it go half as fast again.
func workshop_rate() -> float:
	return 0.0 if workshop_lines() <= 0 else (1.0 + 0.5 * float(workshop_lines() - 1)) * bloc_k("workshop") * crew_k()

## (Ari 2026-11-30: „základna je malá a nedá se tam dát tolik laboratoří… možnost investice vojáků
## ze své kapsy pro zrychlení výzkumu, to samé pro dílny") the mercenaries pay overtime out of their
## own pay: every step buys half a day of work at one laboratory / workshop. At most half of the
## project (or of the piece in the workshop) can be bought, so the rooms still matter.
const INVEST_STEP := 0.5         # days of work per payment
const INVEST_MAX := 0.5          # share of the project / piece that money can buy
const INVEST_WS_DAY := 260       # workshop: credits per day of work (x econ)

func invest_price(kind: String) -> int:
	if kind == "research":
		var cur := String(data["research"]["current"])
		if cur == "":
			return 0
		var per_day := maxf(120.0, 2.0 * float(research_cost(cur)) / maxf(research_days(cur), 0.5))
		return int(round(per_day * INVEST_STEP / 10.0) * 10)
	return int(round(INVEST_WS_DAY * econ() * INVEST_STEP / 10.0) * 10)

## How many more steps the money can buy now (0 = nothing running, or the half is bought already).
func invest_left(kind: String) -> int:
	if kind == "research":
		var cur := String(data["research"]["current"])
		if cur == "":
			return 0
		var room := minf(research_days(cur) * INVEST_MAX - float(data["research"].get("paid", 0.0)),
			research_days(cur) - float(data["research"]["progress"]))
		return maxi(0, int(floor(room / INVEST_STEP + 0.001)))
	var made := _made_orders()
	if made.is_empty():
		return 0
	var o: Dictionary = made[0]
	var room2 := minf(_order_each(o) * INVEST_MAX - float(o.get("rush", 0.0)), float(o.get("work", 0.0)))
	return maxi(0, int(ceil(room2 / INVEST_STEP - 0.001)))

## Host / solo: spends `steps` paid steps (the money is already taken by Net.invest). Returns the text
## for the log, "" when nothing ran.
func invest(kind: String, steps: int, who: String) -> String:
	steps = mini(steps, invest_left(kind))
	if steps <= 0:
		return ""
	var d := INVEST_STEP * steps
	var txt := ""
	if kind == "research":
		var r: Dictionary = data["research"]
		r["paid"] = float(r.get("paid", 0.0)) + d
		r["progress"] = minf(float(r["progress"]) + d, research_days(String(r["current"])))
		txt = "%s zaplatil vědcům přesčasy (%s): +%s dne práce." % [who, RESEARCH[String(r["current"])]["name"], ("%.1f" % d).replace(".", ",")]
	else:
		var o: Dictionary = _made_orders()[0]
		o["rush"] = float(o.get("rush", 0.0)) + d
		txt = "%s zaplatil dílně přesčasy (%s): +%s dne práce." % [who, queue_name(String(o["item"])), ("%.1f" % d).replace(".", ",")]
		_workshop_tick(0.0, d)
	_log(txt)
	save()
	changed.emit()
	return txt

## (Ari 2026-11-30: „minihry v laboratoři nebo dílně… aby se měli jak zabavit a nemuseli jen čekat
## na hostitele") a mercenary on the base helps the scientists (analysis of a sample) or the technicians
## (calibration). A round gives work into the SAME half of the project as the paid overtime (so money
## and minigames together still can't do more than half), and each player only so much per game day.
const MINI_ROUND := 0.1          # days of work for a perfect round
const MINI_DAY := 0.75           # one player's minigame work per game day (Pracant x1.5)
const MINI_SKILL := 1.25         # Laborant in the lab / Mechanik in the workshop: more per round
const MINI_FIND := 0.15          # Vynálezce: a perfect round finds alloys / Moskovium this often

## Days of work still open in the shared half (overtime + minigames).
func overtime_room(kind: String) -> float:
	if kind == "research":
		var cur := String(data["research"]["current"])
		if cur == "":
			return 0.0
		return maxf(0.0, minf(research_days(cur) * INVEST_MAX - float(data["research"].get("paid", 0.0)),
			research_days(cur) - float(data["research"]["progress"])))
	var made := _made_orders()
	if made.is_empty():
		return 0.0
	var o: Dictionary = made[0]
	return maxf(0.0, minf(_order_each(o) * INVEST_MAX - float(o.get("rush", 0.0)), float(o.get("work", 0.0))))

func _mini_key(m: Dictionary) -> String:
	var k := str(m.get("uid", ""))
	return k if k != "" else str(m.get("name", "?"))

## What a player may still do today (days of work).
func mini_today(m: Dictionary) -> float:
	var cap := MINI_DAY * (1.5 if Game.has_talent(m, "pracant") else 1.0)
	var rec: Array = data.get("mini", {}).get(_mini_key(m), [])
	if rec.size() == 2 and int(rec[0]) == int(floor(float(data["day"]))):
		return maxf(0.0, cap - float(rec[1]))
	return cap

## The project a round would go to ("" = none): the research in hand / the first made order.
func mini_project(kind: String) -> String:
	if kind == "research":
		var cur := String(data["research"]["current"])
		return String(RESEARCH[cur]["name"]) if cur != "" and RESEARCH.has(cur) else ""
	var made: Array = _made_orders()
	return queue_name(String(made[0]["item"])) if not made.is_empty() else ""

## (Ari 2026-12-06) Why a round would give no work ("" = it would): the players got one vague line
## for three different reasons.
func mini_why(kind: String, m: Dictionary) -> String:
	var what := mini_project(kind)
	if what == "":
		return "Vědci teď na ničem nepracují." if kind == "research" else "Dílna teď nic nevyrábí."
	if overtime_room(kind) <= 0.005:
		return "%s: polovina projektu je už hotová navíc (přesčasy a pomoc týmu). Zbytek musí udělat %s." \
			% [what, "laboratoře" if kind == "research" else "dílna"]
	if mini_today(m) <= 0.005:
		return "Dnes už jsi pomohl dost - další pomoc až zítra (herní čas)."
	return ""

## Host / solo: one finished round. quality 0..1. Returns {"days", "txt", "find"} ("txt" "" = nothing ran).
func mini_work(kind: String, quality: float, m: Dictionary) -> Dictionary:
	var out := {"days": 0.0, "txt": "", "find": ""}
	if not kind in ["research", "workshop"]:
		return out
	var skill := "laborant" if kind == "research" else "mechanik"
	var d := MINI_ROUND * clampf(quality, 0.0, 1.0) * (MINI_SKILL if Game.has_talent(m, skill) else 1.0)
	d = minf(d, minf(overtime_room(kind), mini_today(m)))
	if d < 0.005:
		return out
	var who := str(m.get("name", "?"))
	var day := int(floor(float(data["day"])))
	var book: Dictionary = data.get("mini", {})
	var key := _mini_key(m)
	var rec: Array = book.get(key, [])
	var done := float(rec[1]) if rec.size() == 2 and int(rec[0]) == day else 0.0
	book[key] = [day, done + d]
	data["mini"] = book
	var what := ""
	if kind == "research":
		var r: Dictionary = data["research"]
		r["paid"] = float(r.get("paid", 0.0)) + d
		r["progress"] = minf(float(r["progress"]) + d, research_days(String(r["current"])))
		what = RESEARCH[String(r["current"])]["name"]
	else:
		var o: Dictionary = _made_orders()[0]
		o["rush"] = float(o.get("rush", 0.0)) + d
		what = queue_name(String(o["item"]))
		_workshop_tick(0.0, d)
	out["days"] = d
	out["txt"] = "+%d h práce (%s)" % [int(round(d * 24.0)), what]
	if quality >= 0.8 and Game.has_talent(m, "vynalezce") and "slitiny" in data["research"]["done"] and randf() < MINI_FIND:
		if kind == "research" and "moskovium" in data["research"]["done"]:
			data["moskovium"] = moskovium() + 5
			out["find"] = "Vynálezce: z vzorku jsi vytáhl 5 g Moskovia."
		else:
			var found: Dictionary = data.get("found", {})
			found["slitiny"] = int(found.get("slitiny", 0)) + 1
			data["found"] = found
			out["find"] = "Vynálezce: z odpadu jsi slil kus vetřelecké slitiny."
		_log("%s - %s" % [who, out["find"]])
	save()
	changed.emit()
	return out

## Vedoucí směny: every mercenary of the campaign with it (not fallen) +10 % to the laboratories and
## the workshop, at most +20 %.
func crew_k() -> float:
	var n := 0
	var seen := {}
	for k in data.get("mercs", {}):
		var m: Dictionary = data["mercs"][k]
		if m.get("gone", false):
			continue
		seen[str(m.get("uid", k))] = true
		if Game.has_talent(m, "vedouci_smeny"):
			n += 1
	if not Game.merc.is_empty() and not seen.has(str(Game.merc.get("uid", "?"))) and Game.has_talent(Game.merc, "vedouci_smeny"):
		n += 1
	return 1.0 + 0.1 * float(mini(n, 2))

## Workshop pieces that are built around a stock item (X-WEP-010: every PG-01 takes one PL-MAG-01).
const MAKE_EATS := {"plasma_grenade": {"plasma_cell": 1}}

func can_make(item: String) -> bool:
	for it in MAKE_EATS.get(item, {}):
		if int(data["armory"].get(it, 0)) < int(MAKE_EATS[item][it]):
			return false
	return workshop_item(item) and unlocked(item) and workshop_lines() > 0 and int(data["credits"]) >= price(item) \
		and moskovium() >= int(SHOP_MK.get(item, 0)) and alloys() >= int(SHOP_AL.get(item, 0))

## Puts one piece at the end of the workshop queue.
func make(item: String) -> bool:
	if not can_make(item):
		return false
	var cr := price(item)
	data["credits"] = int(data["credits"]) - cr
	_pay(int(SHOP_AL.get(item, 0)), int(SHOP_MK.get(item, 0)))
	for it in MAKE_EATS.get(item, {}):
		data["armory"][it] = int(data["armory"].get(it, 0)) - int(MAKE_EATS[item][it])
		if int(data["armory"][it]) <= 0:
			data["armory"].erase(it)
	_queue(item, make_days(item), {}, {"cr": cr, "al": int(SHOP_AL.get(item, 0)), "mk": int(SHOP_MK.get(item, 0)),
		"eats": (MAKE_EATS.get(item, {}) as Dictionary).duplicate()})
	save()
	changed.emit()
	return true

func _pay(al: int, mk: int) -> void:
	data["moskovium"] = moskovium() - mk
	var found: Dictionary = data.get("found", {})
	found["slitiny"] = alloys() - al
	data["found"] = found

## Into the workshop queue (the work in days at one workshop's pace).
## (Ari 2026-11-22) The same thing ordered again is not a new line: the order already in the queue
## gets one more piece ("n" pieces, "each" = days per piece, "work" = what is left of the one in hand).
## pay = what this piece cost (credits, alloys, Moskovium, stock eaten) - given back when it is cancelled.
func _queue(item: String, days: float, extra := {}, pay := {}) -> void:
	if not data.has("orders"):
		data["orders"] = []
	if extra.is_empty() and _stackable(item):
		for q in _made_orders():
			if String(q["item"]) == item and q.has("work"):
				if not pay.is_empty():
					_pays_of(q).append(pay)
				q["n"] = order_n(q) + 1
				if not q.has("each"):
					q["each"] = maxf(float(q.get("total", days)), 0.01)
				_workshop_eta()
				return
	var o := {"item": item, "work": days, "total": days, "each": maxf(days, 0.01), "n": 1, "at": 0.0, "made": true}
	if not pay.is_empty():
		o["pays"] = [pay]
	o.merge(extra)
	data["orders"].append(o)
	_workshop_eta()

func _pays_of(o: Dictionary) -> Array:
	if not o.has("pays"):
		o["pays"] = []
	return o["pays"]

## What one piece of this line gave back if cancelled: what was paid for it, or (older saves that
## did not keep it) what it costs today.
func _refund_of(o: Dictionary) -> Dictionary:
	var pays: Array = o.get("pays", [])
	if pays.size() >= order_n(o) and not pays.is_empty():
		return pays.pop_back()
	var it := String(o["item"])
	if it.begins_with("up_"):
		var u: Dictionary = UPGRADES.get(it.substr(3), {})
		return {"cr": upgrade_price(it.substr(3)) if not u.is_empty() else 0, "al": int(u.get("al", 0)), "mk": int(u.get("mk", 0))}
	match it:
		"craft_kondor":
			return {"cr": kondor_price()}
		"craft_orel":
			return {"cr": pelikan_price(), "al": int(CRAFT_MAKE["orel"]["al"]), "mk": int(CRAFT_MAKE["orel"]["mk"])}
		"craft_jestrab":
			var cr := int(round((HAWK_PRICE if o.get("new", false) else HAWK_REBUILD) * econ() / 10.0) * 10)
			return {"cr": cr, "al": int(CRAFT_MAKE["jestrab"]["al"]), "mk": int(CRAFT_MAKE["jestrab"]["mk"])}
	return {"cr": price(it), "al": int(SHOP_AL.get(it, 0)), "mk": int(SHOP_MK.get(it, 0)),
		"eats": (MAKE_EATS.get(it, {}) as Dictionary).duplicate()}

## (Ari 2026-11-22) Takes a workshop order back: one piece of the line (all = the whole line).
## Everything paid for it comes back - credits, alloys, Moskovium and what it ate from the stock;
## a part-made piece too (nothing is made of it yet). Only who runs the base (host / solo).
func cancel_order(o: Dictionary, all := false) -> bool:
	var orders: Array = data.get("orders", [])
	var i := -1
	for k in orders.size():
		if is_same(orders[k], o):
			i = k
			break
	if viewer or i < 0 or not o.get("made", false):
		return false
	var n := order_n(o)
	var take := n if all else 1
	var got := {"cr": 0, "al": 0, "mk": 0, "eats": {}}
	for _k in take:
		var r := _refund_of(o)
		got["cr"] += int(r.get("cr", 0))
		got["al"] += int(r.get("al", 0))
		got["mk"] += int(r.get("mk", 0))
		var e: Dictionary = r.get("eats", {})
		for it in e:
			got["eats"][it] = int(got["eats"].get(it, 0)) + int(e[it])
	data["credits"] = int(data["credits"]) + int(got["cr"])
	_pay(-int(got["al"]), -int(got["mk"]))
	for it in got["eats"]:
		data["armory"][it] = int(data["armory"].get(it, 0)) + int(got["eats"][it])
	if take >= n:
		orders.remove_at(i)
	else:
		o["n"] = n - take      # (a piece not yet started goes; the one in hand keeps its progress)
	var back := ["%d kr" % int(got["cr"])]
	if int(got["al"]) > 0: back.append("%d slitin" % int(got["al"]))
	if int(got["mk"]) > 0: back.append("%d g moskovia" % int(got["mk"]))
	_log("Dílna zrušila zakázku: %s%s. Vráceno %s." % [queue_name(String(o["item"])), (" %dx" % take) if take > 1 else "", ", ".join(back)])
	_workshop_eta()
	save()
	changed.emit()
	return true

## Ordinary pieces stack in one queue line; crafts and unit upgrades are one of a kind.
func _stackable(item: String) -> bool:
	return not item.begins_with("craft_") and not item.begins_with("up_")

## How many pieces one queue line stands for (older saves: one).
func order_n(o: Dictionary) -> int:
	return maxi(1, int(o.get("n", 1)))

## Days one more piece of this line takes at one workshop's pace.
func _order_each(o: Dictionary) -> float:
	return maxf(float(o.get("each", o.get("total", o.get("work", 0.5)))), 0.01)

## Older saves (and anyone who ordered before 2026-11-22): the same item on several queue lines
## goes together into the first of them. Only the head of the queue is ever part-made, and that is
## the first line of its item, so the lines folded into it add whole pieces.
func _merge_orders() -> void:
	var orders: Array = data.get("orders", [])
	var first := {}
	var out := []
	for o in orders:
		if o.get("made", false) and _stackable(String(o["item"])) and o.has("work"):
			var it := String(o["item"])
			if first.has(it):
				var f: Dictionary = first[it]
				f["n"] = order_n(f) + order_n(o)
				_pays_of(f).append_array(o.get("pays", []))
				if not f.has("each"):
					f["each"] = _order_each(o)
				continue
			first[it] = o
		out.append(o)
	data["orders"] = out

## What a workshop order is called in the queue.
func queue_name(it: String) -> String:
	if Game.ITEMS.has(it):
		return String(Game.ITEMS[it]["short"])
	if it.begins_with("up_"):
		return String(UPGRADES.get(it.substr(3), {}).get("name", it))
	return {"craft_jestrab": "Jestřáb", "craft_kondor": "Kondor", "craft_orel": "Pelikán"}.get(it, it)

func _made_orders() -> Array:
	return (data.get("orders", []) as Array).filter(func(o): return o.get("made", false))

## Work on the queue: the first piece, then the next one (a line of n pieces makes them one by one).
func _workshop_tick(days: float, extra := 0.0) -> bool:
	var rate := workshop_rate()
	var now := float(data["day"])
	var done := []        # one entry per finished piece (the order it came from)
	var gone := []        # lines with nothing left to make
	var left := days * rate + extra      # (extra: overtime paid by the mercenaries, `invest`)
	for o in _made_orders():
		if not o.has("work"):
			o["work"] = maxf(0.01, float(o.get("at", now)) - now + days)      # (older saves: what was left)
		while left > 0.0:
			var w := float(o["work"])
			if w > left:
				o["work"] = w - left
				left = 0.0
				break
			left -= w
			done.append(o)
			o.erase("rush")         # (the next piece may take overtime again)
			var pays: Array = o.get("pays", [])
			if pays.size() >= order_n(o):
				pays.pop_front()        # (the finished piece's price: kept, the rest stay refundable)
			var n := order_n(o) - 1
			if n <= 0:
				o["work"] = 0.0
				gone.append(o)
				break
			o["n"] = n
			o["work"] = _order_each(o)
			o["total"] = o["work"]
		if left <= 0.0:
			break
	for o in gone:
		data["orders"].erase(o)
	if not done.is_empty():
		var l := []
		var got := {}
		for o in done:
			var it := String(o["item"])
			if it.begins_with("craft_"):
				_craft_ready(o)
			elif it.begins_with("up_"):
				_upgrade_ready(it.substr(3))
			else:
				data["armory"][it] = int(data["armory"].get(it, 0)) + 1
				got[it] = int(got.get(it, 0)) + 1
		for k in got:
			l.append("%s %dx" % [Game.ITEMS[k]["short"] if Game.ITEMS.has(k) else k, got[k]])
		if not l.is_empty():
			_log("Dílna dokončila: " + ", ".join(l) + ".")
	_workshop_eta()
	return not done.is_empty()

## (0.7x) What the workshop works on now, for the globe: name, share done (0..1), hours left of this
## piece, how many more pieces wait behind it. Empty when it makes nothing.
func workshop_now() -> Dictionary:
	var made := _made_orders()
	if made.is_empty():
		return {}
	var o: Dictionary = made[0]
	var w := float(o.get("work", 0.0))
	if not o.has("total") or float(o["total"]) < w:
		o["total"] = maxf(w, 0.01)        # (older saves: counted from now)
	var rate := workshop_rate()
	var more := -1
	for m in made:
		more += order_n(m)
	return {"name": queue_name(String(o["item"])), "pct": clampf(1.0 - w / float(o["total"]), 0.0, 1.0),
		"hours": (w / rate * 24.0) if rate > 0.0 else -1.0, "more": more, "n": order_n(o)}

## When each piece will be done (game day), at today's pace.
func _workshop_eta() -> void:
	var rate := workshop_rate()
	var t := float(data["day"])
	for o in _made_orders():
		var w := float(o.get("work", 0.0)) + _order_each(o) * float(order_n(o) - 1)
		t += w / rate if rate > 0.0 else 9999.0
		o["at"] = t       # (a line of several pieces: when the last of them is done)

## Crafts ordered or in the workshop: how many of that kind (sokol / jestrab / kondor), and how many new hulls.
func crafts_coming(kind := "") -> int:
	var n := 0
	for o in data.get("orders", []):
		if String(o["item"]).begins_with("craft_") and (kind == "" or String(o["item"]) == "craft_" + kind):
			n += 1
	return n

func hulls_coming() -> int:
	var n := 0
	for o in data.get("orders", []):
		if o["item"] == "craft_sokol" or (o["item"] == "craft_jestrab" and o.get("new", false)):
			n += 1
	return n

## The Jestřáb and the Kondor are ours, not bought: the workshop builds them.
const CRAFT_MAKE := {"jestrab": {"days": 6.0, "al": 20, "mk": 10}, "kondor": {"days": 4.0, "al": 0, "mk": 0}, "orel": {"days": 10.0, "al": 60, "mk": 150}}
const KONDOR_PRICE := 1500
const PELIKAN_PRICE := 6000

func pelikan() -> bool:
	return bool(data.get("pelikan", false))

func pelikan_price() -> int:
	return int(round(PELIKAN_PRICE * econ() / 10.0) * 10)

func can_make_pelikan() -> bool:
	var c: Dictionary = CRAFT_MAKE["orel"]
	return researched("orel") and not pelikan() and crafts_coming("orel") == 0 and workshop_lines() > 0 \
		and int(data["credits"]) >= pelikan_price() and alloys() >= int(c["al"]) and moskovium() >= int(c["mk"])

func make_pelikan() -> bool:
	if not can_make_pelikan():
		return false
	var c: Dictionary = CRAFT_MAKE["orel"]
	var cr := pelikan_price()
	data["credits"] = int(data["credits"]) - cr
	_pay(int(c["al"]), int(c["mk"]))
	_queue("craft_orel", float(c["days"]) * make_k(), {}, {"cr": cr, "al": int(c["al"]), "mk": int(c["mk"])})
	_log("Dílna začala stavět Pelikán.")
	save()
	changed.emit()
	return true

func kondor_price() -> int:
	return int(round(KONDOR_PRICE * econ() / 10.0) * 10)

func can_make_kondor() -> bool:
	return researched("kondor") and transport() != "kondor" and crafts_coming("kondor") == 0 and workshop_lines() > 0 \
		and int(data["credits"]) >= kondor_price()

func make_kondor() -> bool:
	if not can_make_kondor():
		return false
	var cr := kondor_price()
	data["credits"] = int(data["credits"]) - cr
	_queue("craft_kondor", float(CRAFT_MAKE["kondor"]["days"]) * make_k(), {}, {"cr": cr})
	_log("Dílna začala stavět Kondor.")
	save()
	changed.emit()
	return true

func _craft_ready(o: Dictionary) -> void:
	match String(o["item"]):
		"craft_sokol":
			data["jets"] = jets() + 1
			_log("Do hangáru přibyla stíhačka Sokol (%d celkem)." % jets())
		"craft_jestrab":
			if o.get("new", false):
				data["jets"] = jets() + 1
				_log("Dílna dokončila Jestřába. Je v hangáru.")
			else:
				_log("Dílna přestavěla jeden Sokol na Jestřába.")
			data["hawks"] = mini(int(data.get("hawks", 0)) + 1, jets())
		"craft_kondor":
			data["transport"] = "kondor"
			_log("Dílna dokončila Kondor. Čáp jde do zálohy.")
		"craft_orel":
			data["pelikan"] = true
			_log("Dílna dokončila Pelikán. Stojí na startovací rampě.")
			if researched("ruda_planeta"):
				_add_final()

## When the last piece of this kind now in the workshop is done (game day), or -1.
func made_at(item: String) -> float:
	var t := -1.0
	for o in data.get("orders", []):
		if o.get("made", false) and o["item"] == item:
			t = maxf(t, float(o["at"]))
	return t

## What every mercenary gets from the base for nothing (0.50: only the basics; the rest is bought,
## takes days to arrive, and whatever is not brought back from a mission is gone).
const ALLOT := {"pistol": 1, "pistol_clip": 2, "rifle": 1, "rifle_clip": 2, "knife": 1, "flare": 2, "medkit": 1}
const ALLOT_VETERAN := {"pistol": 1, "pistol_clip": 1, "rifle": 1, "rifle_clip": 1, "knife": 1, "flare": 1}
## The armory a new campaign starts with (bought by the council - lose it and it is gone).
const START_ARMORY := {"rifle_clip": 6, "pistol_clip": 4, "grenade": 4, "smoke_grenade": 2, "medkit": 2, "vesta": 2, "shotgun": 1, "shells": 3, "scanner": 1, "rocket_launcher": 1, "rocket": 2, "nvg": 1, "stit": 1}
## What the black market pays for alien things (credits, before difficulty).
const LOOT_SELL := {"a_pistol": 500, "a_rifle": 800, "a_heavy": 1100, "a_minigun": 1400, "a_cannon": 1300, "a_rocket": 1200, "a_mg": 950, "slitiny": 30}

## 0 at the start of the war, 1 by about day 105 (the aliens grow bolder, the countries less patient).
func war_stage() -> float:
	return clampf((float(data.get("day", 0.0)) - 15.0) / 90.0, 0.0, 1.0)

## A merc who killed one of their commanders is marked: for the next missions they hunt him.
func mark_nemesis(names: Array) -> void:
	var nm: Dictionary = data.get("nemesis", {})
	for n in names:
		nm[n] = 4      # (this mission's end counts one off: three missions after it)
		_log("Vetřelci si zapamatovali jméno %s. Půjdou po něm." % n)
	data["nemesis"] = nm

func _nemesis_tick() -> void:
	var nm: Dictionary = data.get("nemesis", {})
	for k in nm.keys():
		nm[k] = int(nm[k]) - 1
		if int(nm[k]) <= 0:
			nm.erase(k)
	data["nemesis"] = nm

func allot() -> Dictionary:
	var base: Dictionary = ALLOT_VETERAN if difficulty() == "veteran" else ALLOT
	var out := {}
	for k in base:
		if unlocked(k):
			out[k] = int(base[k])
	return out

## Bought things are ordered, not conjured: they arrive after a while (alien tech is made in the workshop).
func delivery_days(_item: String) -> float:
	return 1.0

func order(item: String) -> void:
	if not data.has("orders"):
		data["orders"] = []
	data["orders"].append({"item": item, "at": float(data["day"]) + delivery_days(item)})

func on_order(item: String) -> int:
	var n := 0
	for o in data.get("orders", []):
		if o["item"] == item:
			n += order_n(o)
	return n

func _deliveries() -> void:
	var left := []
	var got := {}
	var made := {}
	for o in data.get("orders", []):
		if o.get("made", false):
			left.append(o)      # (the workshop finishes those itself: _workshop_tick)
		elif float(o["at"]) <= float(data["day"]):
			if String(o["item"]).begins_with("craft_"):
				_craft_ready(o)
				continue
			data["armory"][o["item"]] = int(data["armory"].get(o["item"], 0)) + 1
			var into: Dictionary = made if o.get("made", false) else got
			into[o["item"]] = int(into.get(o["item"], 0)) + 1
		else:
			left.append(o)
	data["orders"] = left
	for pair in [[got, "Dodávka do skladu: "], [made, "Dílna dokončila: "]]:
		if not (pair[0] as Dictionary).is_empty():
			var l := []
			for k in pair[0]:
				l.append("%s %dx" % [Game.ITEMS[k]["short"] if Game.ITEMS.has(k) else k, pair[0][k]])
			_log(String(pair[1]) + ", ".join(l) + ".")

func sell_price(item: String) -> int:
	return int(price(item) * 0.4)

## Sells one piece from the armory (40 % of the price).
func sell(item: String) -> bool:
	if int(data["armory"].get(item, 0)) <= 0:
		return false
	data["armory"][item] = int(data["armory"][item]) - 1
	if int(data["armory"][item]) <= 0:
		data["armory"].erase(item)
	data["credits"] = int(data["credits"]) + sell_price(item)
	save()
	changed.emit()
	return true

## (0.80 Ari) the black market was a money press (40-200 thousand by the end): early on, when a lost
## mission hurts, it pays in full; by the late war half (war_stage), and every piece of the same kind
## sold in the last week pays 15 % less (the market fills up), never under 40 %.
const MARKET_LATE := 0.5
const MARKET_FILL := 0.85
const MARKET_DAYS := 7.0
func _sold_recently(k: String) -> int:
	var n := 0
	for e in data.get("sold", []):
		if String(e[1]) == k and float(data["day"]) - float(e[0]) < MARKET_DAYS:
			n += 1
	return n

func loot_sell_price(k: String) -> int:
	var late := lerpf(1.0, MARKET_LATE, war_stage())
	var fill := maxf(0.4, pow(MARKET_FILL, _sold_recently(k)))
	return int(float(LOOT_SELL.get(k, 0)) * econ() * late * fill)

## Sells one piece of the loot (alien weapons, alloys) on the black market.
func sell_loot(k: String) -> bool:
	var found: Dictionary = data.get("found", {})
	if not LOOT_SELL.has(k) or int(found.get(k, 0)) <= 0:
		return false
	found[k] = int(found[k]) - 1
	data["credits"] = int(data["credits"]) + loot_sell_price(k)
	var sold: Array = (data.get("sold", []) as Array).filter(func(e): return float(data["day"]) - float(e[0]) < MARKET_DAYS)
	sold.append([float(data["day"]), k])
	data["sold"] = sold
	save()
	changed.emit()
	return true

## What one mercenary may take on a mission: the free allotment (minus what
## research has not unlocked yet) plus everything in the armory.
func stash() -> Dictionary:
	var base: Dictionary = allot()
	var out := {}
	for k in base:
		if unlocked(k):
			out[k] = int(base[k])
	for k in data.get("armory", {}):
		if unlocked(k):
			out[k] = int(out.get(k, 0)) + int(data["armory"][k])
	return out

# ---- the end of the campaign (0.7x, Ari: "Game over obrazovka chybí se statistikou") --------------
## How a campaign ends: the base falls (lost or unanswered defence), bankruptcy (two months in the
## red), the states lose all trust, the battleship over the base - or the win on Mars. A lost campaign
## is over for good (hardcore, Ari 2026-11-15: "smazat pozici, i pro co-op hráče"): the host's screen
## shows the summary, the save is deleted and the co-op mates (they only ever had a copy of the host's
## campaign) see the same screen. What is left is a line in the record of ended campaigns (END_FILE).
const END_WHY := {
	"base": "Vetřelci obsadili základnu.",
	"debt": "Projekt zkrachoval - dva měsíce v mínusu.",
	"trust": "Státy ztratily důvěru a stáhly peníze.",
	"battleship": "Bitevní loď zničila základnu.",
	"won": "Velký mozek je mrtvý, velín na Marsu zničen.",
}
const END_FILE := "user://konec_kampani.cfg"
const END_KEEP := 20
var closed := false       # the campaign ended and its save is gone: save() writes nothing again

func _game_over(why: String) -> void:
	data["lost"] = true
	if not data.has("end_why"):
		data["end_why"] = why
		data["end_day"] = float(data["day"])

## Host, end of a mission: the aliens put down, by race (only races the team has fought - the
## names are those the archive already gives them, no hidden numbers).
func count_kills(by: Dictionary) -> void:
	if by.is_empty():
		return
	var st: Dictionary = data.get_or_add("stats", {})
	var kb: Dictionary = st.get_or_add("kills_by", {})
	for r in by:
		kb[r] = int(kb.get(r, 0)) + int(by[r])

func is_over() -> bool:
	return bool(data.get("lost", false)) or bool(data.get("closed", false))

## Everything the end screen shows. A number the campaign did not keep yet (saves older than 0.7x)
## is -1 (the screen writes a dash).
func summary() -> Dictionary:
	var st: Dictionary = data.get("stats", {})
	var fallen: Array = data.get("fallen", [])
	var mia := 0
	var names := []
	for i in range(fallen.size() - 1, -1, -1):
		var f: Dictionary = fallen[i]
		if f.get("mia", false):
			mia += 1
		if names.size() < 12:
			names.append([String(f.get("n", "?")), String(f.get("m", "")), int(f.get("k", 0)), bool(f.get("mia", false)), String(f.get("d", "")), int(f.get("c", 0))])
	var races := []
	var kb: Dictionary = st.get("kills_by", {})
	for r in kb:
		races.append([race_name(String(r)), int(kb[r])])
	races.sort_custom(func(a, b): return a[1] > b[1])
	var dead_names := {}
	for f in fallen:
		dead_names[String(f.get("n", ""))] = true
	var best := []
	var ms: Dictionary = data.get("mercs", {})
	for k in ms:
		var m: Dictionary = ms[k]
		best.append([String(m.get("name", k)), int(m.get("kills", 0)), int(m.get("missions", 0)), dead_names.has(String(m.get("name", k))), int(m.get("captures", 0))])
	best.sort_custom(func(a, b): return a[1] > b[1] or (a[1] == b[1] and a[2] > b[2]))
	best = best.slice(0, 5)
	var day := float(data.get("end_day", data.get("day", 0.0)))
	var keep := float(data.get("day", 0.0))
	data["day"] = day
	var end := date_text().split("  ")[0]
	data["day"] = keep
	var done: Array = data.get("research", {}).get("done", [])
	var why := String(data.get("end_why", "won" if won() else ""))
	var n := func(k: String) -> int: return int(st.get(k, -1))
	return {
		"won": won() and not bool(data.get("lost", false)),
		"why": String(END_WHY.get(why, "Projekt X skončil.")),
		"diff": difficulty(), "place": base_place(), "bloc": String(BLOCS.get(base_bloc(), {}).get("name", "")),
		"start": "24. dubna 1990", "end": end, "days": int(day),
		"missions": int(st.get("missions", 0)), "won_missions": int(st.get("won", 0)),
		"kills": int(st.get("kills", 0)), "captures": int(st.get("captures", 0)),
		"civ_saved": n.call("civ_saved"), "civ_dead": n.call("civ_dead"),
		"ufo_down": n.call("ufo_down"), "air_fights": n.call("air_fights"), "jets_lost": n.call("jets_lost"),
		"earned": n.call("earned"),
		"fallen": fallen.size(), "mia": mia, "fallen_list": names,
		"research": done.size(), "credits": int(data.get("credits", 0)), "trust": int(data.get("trust", 0)),
		"moskovium": moskovium(), "races": races, "best": best,
		"cid": str(data.get("cid", "")),
	}

## Host / solo, when the end screen comes up: the summary goes into the record of ended campaigns.
## A lost campaign is closed for good: the co-op mates get its last state (they show the same screen),
## then the save file is deleted. The win only goes into the record (the campaign can go on).
func close_campaign() -> Dictionary:
	var s := summary()
	if viewer or not active:
		return s
	_archive(s)
	if s["won"] or closed:
		return s
	data["closed"] = true
	_log("Kampaň skončila, uložená pozice smazána.")
	Net.broadcast_team()
	closed = true
	# (the other autotests never delete a save; only the end-screen tests do)
	if FileAccess.file_exists("user://campaign.cfg") and (Game.autotest() == "" or Game.autotest() in ["gameover", "gohost"]):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://campaign.cfg"))
	return s

func _archive(s: Dictionary) -> void:
	if Game.autotest() != "" and not Game.autotest() in ["gameover", "gohost"]:
		return
	var cf := ConfigFile.new()
	cf.load(END_FILE)
	var list: Array = cf.get_value("konec", "list", [])
	for i in range(list.size() - 1, -1, -1):
		if String(list[i].get("cid", "")) == String(s["cid"]):
			list.remove_at(i)         # (the win shown again later: one line per campaign)
	list.append(s)
	while list.size() > END_KEEP:
		list.pop_front()
	cf.set_value("konec", "list", list)
	cf.save(END_FILE)

## The record of ended campaigns, newest first (the main menu shows it).
func past_campaigns() -> Array:
	var cf := ConfigFile.new()
	if cf.load(END_FILE) != OK:
		return []
	var l: Array = cf.get_value("konec", "list", [])
	l.reverse()
	return l
