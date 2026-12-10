extends Node
const FitCollision := preload("res://scripts/fit_collision.gd")
## (2026-11-27, Ari: „zničitelné stromy, které začnou hořet po laseru nebo plazmě; kanónem přes kmen,
## že je to přepůlí a shodí na zem; auta, co začnou hořet a potom vybuchnou")
##
## Stromy a auta na mapě (MapGen._wrecks -> info["wrecks"], na všech počítačích stejné pořadí, takže
## index je všude stejný; každé tělo kolize modelu má meta "wreck" = index).
## Rozhoduje hostitel (zdraví, žár, kdy co vzplane/padne/vybuchne), stav rozešle rpc _state; každý
## počítač pak sám přehraje pád, plameny v koruně, kouř z kapoty, výbuch a výměnu za vrak.
##   strom: žár z laseru/plazmy/zápalné munice a od ohně vedle -> hoří (oheň Mission.ignite u paty +
##          plameny v koruně bez světla), po BURN_TIME zůstane ohořelý kmen (v_dead_tree);
##          kanón (autokanón, plazmový, laserový) nebo výbuch u kmene -> pád (směr od střelce, hostitel
##          hledá směr bez zdi), zůstane pařez, kmen leží (jde přelézt), kdo stojí pod ním, dostane ránu.
##   auto: kulky málo, plazma/laser víc, kanón a výbuchy nejvíc; pod CAR_SMOKE kouří, pod CAR_FIRE
##          hoří (oheň) a za 8-14 s vybuchne (Mission.explode) -> ohořelý vrak (v_car_burnt);
##          výbuch zasáhne i auta vedle (řetěz), oheň vedle auto pomalu dopaluje.
## (2026-12-06, Ari: „zapálit a nechat hořet balíky sena“; „zabíjetelnost kraviček, slib je slib“)
##   seno: balík (v_hay_bale) chytne od žáru - laser, plazma, zápalná munice, výbuch, oheň vedle
##          hned, kulky a kanón až po několika zásazích; hoří HAY_BURN s (oheň u paty drží hostitel
##          při životě), balík pomalu černá a sesedá, zůstane ohořelá hromádka. Oheň přeskočí na
##          sousední balíky, stromy i dřevo (ohně Mission).
##   kráva: jen živá (stojící) kráva farmy; kulky, laser, plazma, kanón, výbuch -> padne na bok jako
##          ty, které na farmě už leží (žádná krev ani kusy, jen tiché bučení), přestane bučet.
## (2026-12-10, Ari: „zničitelnost křoví, ideálně aby se vytvořily průstřely skrze křoví a po chvilce
## shořelo na rovinu")
##   keř: (v_bush, v_bush2, v_bush_jungle; kolizi nemá - nekryje, neblokuje cesty ani výhled, takže
##          se nic v navigaci ani v krytech vetřelců nemění) každá stopa střely, která keřem projde,
##          v něm nechá průstřel: tunel v listí s roztřepeným okrajem (shaders/bush.gdshader, keř
##          dostane vlastní materiál až při prvním zásahu), obláček listí a šelest. Počítá si to každý
##          počítač sám z rpc výstřelu (Player._shot_fx) a z letící střely vetřelců (Bolt), takže
##          průstřely jsou u všech stejné a po síti nic navíc. Laser a plazma mají okraj ohořelý.
##          Žár (laser, plazma, zápalná munice, výbuch, oheň vedle) -> keř hoří BUSH_BURN s: listí
##          černá, vypadává, žhne, keř sesedá a zůstane ohořelé strniště nízko u země a saze.
##          Kanón a výbuch ho rozervou (listí do vzduchu, keř na třetinu výšky). Rozhoduje hostitel.
## (2026-12-10, Ari: „myslel jsem i ty dlouhé živé ploty“)
##   živý plot: (MapGen._hedge, úseky 2-4 m na zahradách; blok s kolizí = kryt, zastaví střelu, výhled
##          i cestu) kulka, která se zastaví v plotu, v něm vyhloubí díru (HEDGE_POCKET), stopa
##          skrz větve nad ním nechá tunel. Žár a oheň vedle -> úsek hoří jako keř a zůstane strniště;
##          kanón a výbuch ho rozervou. Rozervaný i hořící úsek přestane bránit (kolize pryč,
##          cesty vetřelců se přepečou, jeho kryt v Mission.map["cover"] zmizí).
##   okraj mapy: (MapGen._borders, zelená stěna kolem mapy) jen průstřely - je to hranice mapy.
## Hardcore: žádné texty ani ukazatele. Nic se nepočítá každý snímek (jen hostitel 1× za s u ohňů).

const TREES := ["v_tree_spruce", "v_tree_spruce2", "v_tree_pine", "v_tree_oak", "v_tree_oak2", "v_tree_birch", "v_tree_fruit"]
const CARS := ["v_car_red", "v_car_blue", "v_car_beige", "v_car_red_open", "v_car_blue_open", "v_car_beige_open"]
const HAY := ["v_hay_bale"]
const BUSHES := ["v_bush", "v_bush2", "v_bush_jungle"]
const BUSH_SHADER := preload("res://shaders/bush.gdshader")
const BUSH_HP := 120.0            # kanón (autokanón 150) nebo granát do 2 m keř rozerve
const BUSH_MULT := {"bullet": 0.0, "laser": 0.0, "plasma": 0.0, "cannon": 1.0, "explosion": 1.6, "fire": 0.0}
const BUSH_IGNITE := 40.0         # laserová puška ~2 rány skrz keř, plazma 1, zápalná hned
const BUSH_HEAT := {"bullet": 0.0, "laser": 1.0, "plasma": 1.4, "cannon": 0.5, "explosion": 0.45, "fire": 1.0}
const BUSH_BURN := 16.0           # jak dlouho keř hoří (s)
const BUSH_BURN_MAX := 12
const BUSH_NEAR_HEAT := 22.0      # oheň do NEAR_FIRE zahřeje keř za ~2 s
const BUSH_LOW := 0.13            # dohořelý keř: výška vůči původní
const BUSH_TORN := 0.34           # rozervaný keř
const HOLES := 10                 # průstřelů na keř (pak se přepisují nejstarší)
const HEDGE_HP := 150.0           # úsek plotu: autokanón jedna rána, granát do ~1 m
const HEDGE_POCKET := 0.42        # kam doletí kulka zastavená v hustém plotu (m)
const HOLE_R := {"bullet": 0.1, "pellet": 0.075, "laser": 0.09, "plasma": 0.17}

const HAY_IGNITE := 45.0         # žár, při kterém balík chytne
const HAY_BURN := 75.0           # jak dlouho balík hoří (s)
const HAY_BURN_MAX := 8          # nejvíc naráz hořících balíků
## žár balíku podle druhu zásahu (× poškození): kulky ~5 ran z pušky, laser/plazma/výbuch hned
const HAY_HEAT := {"bullet": 0.3, "laser": 2.0, "plasma": 2.5, "cannon": 0.6, "explosion": 3.0, "fire": 1.0}
const COW_HP := 80.0
const COW_MULT := {"bullet": 1.0, "laser": 1.0, "plasma": 1.0, "cannon": 2.0, "explosion": 1.5, "fire": 0.0}
const COW_FALL := 1.1

const TREE_HP := 220.0           # kanón: autokanón 150 ×1,0 = dvě rány, plazmový/laserový kanón jedna
const CAR_HP := 300.0
const IGNITE_HEAT := 70.0        # žár, při kterém strom vzplane (laserová puška ~3 rány, plazmová 1-2)
const BURN_TIME := 45.0          # jak dlouho strom hoří, než z něj zbude ohořelý kmen
const BURN_MAX := 10             # nejvíc naráz hořících stromů (plameny v koruně; oheň má svůj strop)
const CAR_SMOKE := 0.55          # pod tímhle podílem zdraví auto kouří
const CAR_FIRE := 0.25           # pod tímhle hoří a pak vybuchne
const CAR_FUSE := [8.0, 14.0]
const CAR_BLAST := [6.5, 110.0]  # poloměr a síla výbuchu auta (granát 6,5 m / 100)
const FALL_TIME := 1.9
const FALL_HIT := 45.0           # komu spadne kmen na hlavu
const NEAR_FIRE := 4.0           # oheň do téhle vzdálenosti zahřívá strom / pálí auto

## zdraví -> násobek podle druhu zásahu
const TREE_MULT := {"bullet": 0.0, "laser": 0.15, "plasma": 0.25, "cannon": 1.0, "explosion": 2.4, "fire": 0.0}   # granát u kmene ho porazí
const CAR_MULT := {"bullet": 0.35, "laser": 0.8, "plasma": 1.0, "cannon": 1.4, "explosion": 1.5, "fire": 1.0}
## žár stromu podle druhu (jen horké zásahy)
const TREE_HEAT := {"laser": 1.0, "plasma": 1.3, "cannon": 1.0, "explosion": 0.6, "fire": 1.0}

enum {OK, SMOKE, BURN, DOWN, GONE}
const NO_DIR := -99.0            # strom nemá kam padnout (jen se zlomí)

var mission: Node
var nodes: Array = []            # model (Node3D) nebo null, když už je pryč
var kind: Array = []             # "tree" / "car"
var hp: PackedFloat32Array
var heat: PackedFloat32Array
var state: PackedInt32Array
var base: PackedVector3Array     # pata stromu / střed auta na zemi
var tall: PackedFloat32Array     # výška stromu (m) / auta
var _until := {}                 # i -> čas (hostitel: dohoření stromu, výbuch auta)
var _by := {}                    # i -> kdo ho zapálil (zabití výbuchem auta)
var _fx := {}                    # i -> uzel efektu (plameny, kouř)
var _grid := {}                  # Vector2i -> [i] (buňky 4 m)
var _t := 0.0
var _tick := 0.0
var _bushes := PackedInt32Array()     # (10. 12.) indexy keřů
var _bush_c := PackedVector3Array()   # střed koule keře (pro průstřely)
var _bush_rad := PackedFloat32Array()
var _hedges := PackedInt32Array()     # (10. 12.) úseky živého plotu a okraj mapy
var _hb_c := PackedVector3Array()     # střed kvádru plotu
var _hb_h := PackedVector3Array()     # polovina kvádru (s výstupky listí)
var _holes := {}                      # i -> [[Vector4 a, Vector4 b], ...]
var _bmats := {}                      # i -> [ShaderMaterial] keře s vlastním materiálem
var _puff_ms := {}                    # i -> kdy naposled obláček listí
var _rustle_ms := {}
var _puffs_sec := 0
var _puffs_at := 0
static var _rad_cache := {}
static var _tall_cache := {}

func setup(m: Node) -> void:
	mission = m
	name = "Wreck"
	var arr: Array = m.map.get("wrecks", [])
	var n := arr.size()
	hp.resize(n); heat.resize(n); state.resize(n); base.resize(n); tall.resize(n)
	for i in n:
		var w: Node3D = arr[i]
		nodes.append(w)
		var k := kind_node(w)
		kind.append(k)
		hp[i] = {"tree": TREE_HP, "car": CAR_HP, "cow": COW_HP, "bush": BUSH_HP, "hedge": HEDGE_HP, "edge": 1e9}.get(k, 1.0)
		heat[i] = 0.0
		state[i] = OK
		base[i] = w.global_position
		tall[i] = _height(w)
		var c := Vector2i(floori(w.global_position.x / 4.0), floori(w.global_position.z / 4.0))
		if not _grid.has(c): _grid[c] = []
		_grid[c].append(i)
		if k == "bush":
			_bushes.append(i)
			var r := _bush_r(w)
			_bush_c.append(base[i] + Vector3(0, r * 0.6, 0))
			_bush_rad.append(r)
		elif k == "hedge" or k == "edge":
			_hedges.append(i)
			var sz: Vector3 = w.get_meta("hedge" if k == "hedge" else "edge_hedge")
			# (plot: pata uzlu u země, okraj: tělo je ve středu stěny)
			_hb_c.append(base[i] + Vector3(0, sz.y / 2, 0) if k == "hedge" else base[i])
			_hb_h.append(sz / 2 + (Vector3(0.22, 0.25, 0.22) if k == "hedge" else Vector3(0.05, 0.05, 0.05)))
	if Game.autotest() != "": print("[WRECK] trees %d cars %d hay %d cows %d bushes %d hedges %d edges %d" % [kind.count("tree"), kind.count("car"), kind.count("hay"), kind.count("cow"), kind.count("bush"), kind.count("hedge"), kind.count("edge")])

static func kind_of(model: String) -> String:
	if model in TREES: return "tree"
	if model in CARS: return "car"
	if model in HAY: return "hay"
	if model in BUSHES: return "bush"
	return ""

## Druh uzlu mapy: model podle jména, živá kráva podle značky (MapGen._cow / piece_cow).
static func kind_node(n: Node) -> String:
	if n.has_meta("cow_alive"):
		return "cow"
	if n.has_meta("hedge"):
		return "hedge"
	if n.has_meta("edge_hedge"):
		return "edge"
	return kind_of(String(n.get_meta("model", "")))

## MapGen: každé tělo kolize stromu/auta dostane index (zásah ho pak najde).
static func tag(n: Node3D, i: int) -> void:
	if n is StaticBody3D:
		n.set_meta("wreck", i)      # (okraj mapy: tělo samo)
	for sb in n.find_children("*", "StaticBody3D", true, false):
		(sb as Node).set_meta("wreck", i)

func count() -> int:
	return nodes.size()

func _height(w: Node3D) -> float:
	var key := String(w.get_meta("model", ""))
	if not _tall_cache.has(key):
		var top := 1.5
		for mi in w.find_children("*", "MeshInstance3D", true, false):
			var m3 := mi as MeshInstance3D
			if m3.mesh == null: continue
			# výška vrchu sítě v souřadnicích modelu (bez měřítka modelu)
			var rel: Transform3D = w.global_transform.affine_inverse() * m3.global_transform
			var bb: AABB = rel * m3.mesh.get_aabb()
			top = maxf(top, bb.end.y)
		_tall_cache[key] = top
	return float(_tall_cache[key]) * w.scale.y

## Strom/auto se pohnulo (test, editor): nová buňka mřížky a pata.
func moved(i: int) -> void:
	for c in _grid:
		_grid[c].erase(i)
	base[i] = (nodes[i] as Node3D).global_position
	var c := Vector2i(floori(base[i].x / 4.0), floori(base[i].z / 4.0))
	if not _grid.has(c): _grid[c] = []
	_grid[c].append(i)

func near(p: Vector3, r: float) -> Array:
	var out := []
	var c0 := Vector2i(floori((p.x - r) / 4.0), floori((p.z - r) / 4.0))
	var c1 := Vector2i(floori((p.x + r) / 4.0), floori((p.z + r) / 4.0))
	for x in range(c0.x, c1.x + 1):
		for z in range(c0.y, c1.y + 1):
			for i in _grid.get(Vector2i(x, z), []):
				if state[i] != GONE and Vector2(base[i].x - p.x, base[i].z - p.z).length() < r:
					out.append(i)
	return out

# ---- zásahy (hostitel) ------------------------------------------------------------------------

## Hráč (rpc_id(1)): zásah do stromu/auta @a i. @a wkind bullet/laser/plasma/cannon/explosion,
## @a hot = laser, plazma, zápalná munice (strom se zahřívá), @a from = odkud střela letěla.
@rpc("any_peer", "call_local", "reliable")
func hit_rpc(i: int, dmg: float, wkind: String, hot: bool, from: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var by := "-"
	var sid := multiplayer.get_remote_sender_id()
	if sid == 0: sid = 1
	for p in mission.players():
		if p.get_multiplayer_authority() == sid:
			by = String(p.name)
	hit(i, dmg, wkind, hot, from, by)

func hit(i: int, dmg: float, wkind: String, hot: bool, from: Vector3, by := "-") -> void:
	if not multiplayer.is_server() or i < 0 or i >= nodes.size():
		return
	var st := state[i]
	if st == GONE or (st == DOWN and kind[i] != "bush" and kind[i] != "hedge") or kind[i] == "edge":
		return
	if kind[i] == "bush" or kind[i] == "hedge":
		hp[i] -= dmg * float(BUSH_MULT.get(wkind, 0.0))
		if hp[i] <= 0.0 and st == OK:
			_state.rpc(i, DOWN, atan2(base[i].x - from.x, base[i].z - from.z))     # rozervaný (pak může i hořet)
		if st != BURN:
			heat[i] += dmg * float(BUSH_HEAT.get(wkind, 0.0))
			if hot and wkind == "bullet":
				heat[i] = maxf(heat[i], BUSH_IGNITE)     # zápalná munice
			if heat[i] >= BUSH_IGNITE:
				_bush_burn(i, by)
		return
	if kind[i] == "hay":
		if st == OK:
			heat[i] += dmg * float(HAY_HEAT.get(wkind, 0.3))
			if hot and wkind == "bullet":
				heat[i] = maxf(heat[i], HAY_IGNITE)     # zápalná munice
			if heat[i] >= HAY_IGNITE:
				_hay_burn(i, by)
		return
	if kind[i] == "cow":
		hp[i] -= dmg * float(COW_MULT.get(wkind, 1.0))
		if hp[i] <= 0.0:
			_state.rpc(i, DOWN, atan2(base[i].x - from.x, base[i].z - from.z))
		return
	if kind[i] == "tree":
		if hot and st != BURN:
			heat[i] += dmg * float(TREE_HEAT.get(wkind, 1.0))
			if heat[i] >= IGNITE_HEAT:
				_tree_burn(i, by)
		hp[i] -= dmg * float(TREE_MULT.get(wkind, 0.0))
		if hp[i] <= 0.0:
			_tree_fall(i, from, by)
	else:
		hp[i] -= dmg * float(CAR_MULT.get(wkind, 0.35))
		_car_check(i, by)

## Výbuch (Mission.explode): stromy u kmene padají, kolem se zahřejí; auta dostanou ránu.
func blast(p: Vector3, radius: float, dmg: float, by := "-") -> void:
	if not multiplayer.is_server():
		return
	for i in near(p, radius + 3.0):
		var d := _dist(i, p)
		if d >= radius + 1.0:
			continue
		var k := clampf(1.15 - d / (radius + 1.0), 0.15, 1.0)
		if kind[i] == "edge":
			continue
		if kind[i] == "hay" or kind[i] == "cow" or kind[i] == "bush" or kind[i] == "hedge":
			hit(i, dmg * k, "explosion", true, p, by)
		elif kind[i] == "tree":
			# u kmene (do 1,8 m) plnou silou, dál jen ožehne
			hit(i, dmg * (k if d < 1.8 else k * 0.25), "explosion", true, p, by)
		else:
			hit(i, dmg * k, "explosion", true, p, by)

func _process(delta: float) -> void:
	_t += delta
	if not multiplayer.is_server() or nodes.is_empty():
		return
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	# ohně kolem: stromy se zahřívají (lesní požár jde pomalu), auta dohořívají
	for f in mission.fires.values():
		var fp: Vector3 = f["pos"]
		for i in near(fp, NEAR_FIRE + 2.5):
			if _dist(i, fp) >= NEAR_FIRE:
				continue
			if kind[i] == "tree":
				if state[i] == OK:
					heat[i] += 7.0 * randf_range(0.5, 1.5)
					if heat[i] >= IGNITE_HEAT:
						_tree_burn(i, "-")
			elif kind[i] == "bush" or kind[i] == "hedge":
				if state[i] == OK or state[i] == DOWN:
					heat[i] += BUSH_NEAR_HEAT * randf_range(0.5, 1.5)
					if heat[i] >= BUSH_IGNITE:
						_bush_burn(i, "-")
			elif kind[i] == "hay":
				if state[i] == OK:
					heat[i] += 14.0 * randf_range(0.5, 1.5)     # seno chytne za pár sekund
					if heat[i] >= HAY_IGNITE:
						_hay_burn(i, "-")
			elif kind[i] == "car" and state[i] != GONE:
				hp[i] -= 9.0
				_car_check(i, "-")
	for i in _until.keys():
		if _t < float(_until[i]):
			if kind[i] == "hay" and state[i] == BURN:
				mission.ignite(base[i], 0.8)      # oheň u balíku hoří, dokud hoří balík (u ohně vedle nic)
			continue
		_until.erase(i)
		if (kind[i] == "tree" or kind[i] == "hay" or kind[i] == "bush" or kind[i] == "hedge") and state[i] == BURN:
			_state.rpc(i, GONE, 0.0)          # ohořelý kmen / hromádka popela
		elif kind[i] == "car" and state[i] != GONE:
			var at := base[i] + Vector3(0, 0.6, 0)
			_state.rpc(i, GONE, 0.0)          # vrak (napřed, ať výbuch nezasáhne sám sebe)
			mission.explode(at, CAR_BLAST[0], CAR_BLAST[1], String(_by.get(i, "-")), true)
			mission.ignite(base[i], 1.1)

func _tree_burn(i: int, by: String) -> void:
	var burning := 0
	for j in state.size():
		if state[j] == BURN and kind[j] == "tree": burning += 1
	if burning >= BURN_MAX:
		heat[i] = IGNITE_HEAT * 0.8          # (počká, až některý dohoří)
		return
	_by[i] = by
	_until[i] = _t + BURN_TIME * randf_range(0.85, 1.15)
	_state.rpc(i, BURN, 0.0)
	mission.ignite(base[i], 1.0)

func _hay_burn(i: int, by: String) -> void:
	var burning := 0
	for j in state.size():
		if state[j] == BURN and kind[j] == "hay": burning += 1
	if burning >= HAY_BURN_MAX:
		heat[i] = HAY_IGNITE * 0.7          # (počká, až některý dohoří)
		return
	_by[i] = by
	var dur := HAY_BURN * randf_range(0.85, 1.2)
	_until[i] = _t + dur
	_state.rpc(i, BURN, dur)
	mission.ignite(base[i], 0.8)

func _bush_burn(i: int, by: String) -> void:
	var burning := 0
	for j in _bushes:
		if state[j] == BURN: burning += 1
	for j in _hedges:
		if state[j] == BURN: burning += 1
	if burning >= BUSH_BURN_MAX:
		heat[i] = BUSH_IGNITE * 0.7
		return
	_by[i] = by
	var dur := BUSH_BURN * randf_range(0.85, 1.2)
	_until[i] = _t + dur
	_state.rpc(i, BURN, dur)
	if kind[i] == "hedge":
		# (oheň u obou konců úseku: přeskočí na další úsek plotu)
		var hk := _hedges.find(i)
		var hh := _hb_h[hk]
		var ax := Vector3(hh.x - 0.6, 0, 0) if hh.x > hh.z else Vector3(0, 0, hh.z - 0.6)
		mission.ignite(base[i] + ax * 0.6, 0.8)
		mission.ignite(base[i] - ax * 0.6, 0.8)
		return
	mission.ignite(base[i], 0.7 * clampf(_bush_rad[_bushes.find(i)], 0.6, 1.4))

func _car_check(i: int, by: String) -> void:
	var f := hp[i] / CAR_HP
	if state[i] == OK and f < CAR_SMOKE:
		_state.rpc(i, SMOKE, 0.0)
	if state[i] != BURN and f < CAR_FIRE:
		_by[i] = by
		_state.rpc(i, BURN, 0.0)
		mission.ignite(base[i], 1.0)
		_until[i] = _t + randf_range(CAR_FUSE[0], CAR_FUSE[1])
	if f < -0.35 and state[i] == BURN:
		_until[i] = minf(float(_until.get(i, _t)), _t + 0.4)     # dostalo plnou ránu: hned

## Hostitel: kam strom padne. Napřed od střelce, pak do stran, nikdy do zdi (paprsek v půlce a
## u koruny). Když nikam, jen se zlomí (pařez, kmen zmizí v třískách).
func _tree_fall(i: int, from: Vector3, by: String) -> void:
	var w: Node3D = nodes[i]
	if not is_instance_valid(w):
		return
	var away := Vector3(base[i].x - from.x, 0, base[i].z - from.z)
	if away.length() < 0.1: away = Vector3(randf() - 0.5, 0, randf() - 0.5)
	away = away.normalized()
	var ex := []
	for sb in w.find_children("*", "StaticBody3D", true, false):
		ex.append((sb as CollisionObject3D).get_rid())
	var space := (w as Node3D).get_world_3d().direct_space_state
	var h := tall[i] * 0.9
	var pick := NO_DIR
	for a in [0.0, 0.6, -0.6, 1.2, -1.2, PI]:
		var d := away.rotated(Vector3.UP, a)
		var ok := true
		for y in [1.2, h * 0.55]:
			var q := PhysicsRayQueryParameters3D.create(base[i] + Vector3(0, y, 0) + d * 0.5, base[i] + Vector3(0, y, 0) + d * h, Game.WORLD | Game.GLASS)
			q.exclude = ex
			if not space.intersect_ray(q).is_empty():
				ok = false
				break
		if ok:
			pick = atan2(d.x, d.z)
			break
	_by[i] = by
	_until.erase(i)
	_state.rpc(i, DOWN, pick)
	if pick > NO_DIR + 1.0:
		get_tree().create_timer(FALL_TIME * 0.92).timeout.connect(_fall_hit.bind(i, pick))

## Hostitel: kdo stál pod padajícím kmenem.
func _fall_hit(i: int, yaw: float) -> void:
	if not is_instance_valid(mission) or yaw <= NO_DIR + 1.0:
		return
	var d := Vector3(sin(yaw), 0, cos(yaw))
	var a := base[i] + d * 1.0
	var b := base[i] + d * tall[i] * 0.95
	var by: Node = mission.actors.get_node_or_null(String(_by.get(i, "-")))
	for pl in mission.players():
		if not pl.dead and _seg_dist(pl.global_position, a, b) < 0.9:
			pl.hurt.rpc_id(pl.get_multiplayer_authority(), FALL_HIT, base[i], false, "blast")
	for al in mission.aliens():
		if not al.dead and _seg_dist(al.global_position, a, b) < 1.0:
			mission.hit_kind = "explosion"
			al.damage(FALL_HIT * 1.6, base[i], by)
			mission.hit_kind = ""
	mission.noise(base[i], 30.0)

static func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var p2 := Vector2(p.x, p.z); var a2 := Vector2(a.x, a.z); var b2 := Vector2(b.x, b.z)
	var ab := b2 - a2
	var t := clampf((p2 - a2).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	return (a2 + ab * t).distance_to(p2)

# ---- co vidí všichni ---------------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _state(i: int, st: int, a: float) -> void:
	if i < 0 or i >= nodes.size() or state[i] == GONE or state[i] == st:
		return
	var was := state[i]
	state[i] = st
	var w = nodes[i]
	if not is_instance_valid(w):
		return
	match st:
		SMOKE:
			_set_fx(i, _smoke(w as Node3D))
		BURN:
			if kind[i] == "hedge":
				_hedge_unblock(i, false)
				_set_fx(i, _hedge_fire(i, w as Node3D, a))
				Game.play_at(mission, "fire_ignite", base[i] + Vector3.UP * 0.6, -3)
			elif kind[i] == "bush":
				_set_fx(i, _bush_fire(i, w as Node3D, a))
				Game.play_at(mission, "fire_ignite", base[i] + Vector3.UP * 0.4, -4)
			elif kind[i] == "hay":
				_set_fx(i, _hay_fire(w as Node3D, a))
				Game.play_at(mission, "fire_ignite", base[i] + Vector3.UP * 0.5, -2)
			elif kind[i] == "tree":
				_set_fx(i, _crown_fire(w as Node3D, tall[i]))
			else:
				_set_fx(i, _car_fire(w as Node3D))
				Game.play_at(mission, "fire_ignite", base[i] + Vector3.UP, 0)
		DOWN:
			_clear_fx(i)
			if kind[i] == "cow":
				_cow_fall(i, w as Node3D, a)
			elif kind[i] == "hedge":
				_hedge_unblock(i, true)
				_hedge_tear(i, w as Node3D)
			elif kind[i] == "bush":
				_bush_tear(i, w as Node3D)
			else:
				_fall(i, w as Node3D, a)
		GONE:
			_clear_fx(i)
			if kind[i] == "hay":
				_hay_ash(w as Node3D)
			elif kind[i] == "hedge":
				_hedge_unblock(i, true)
				_hedge_ash(i, w as Node3D)
			elif kind[i] == "bush":
				_bush_ash(i, w as Node3D)
			elif kind[i] == "tree":
				if was == DOWN:
					return
				_swap(i, w as Node3D, "v_dead_tree", true)
			else:
				_swap(i, w as Node3D, "v_car_burnt", false)

func _set_fx(i: int, n: Node) -> void:
	_clear_fx(i)
	_fx[i] = n

func _clear_fx(i: int) -> void:
	if _fx.has(i):
		var n = _fx[i]
		_fx.erase(i)
		if is_instance_valid(n):
			for c in (n as Node).get_children():
				if c is CPUParticles3D: (c as CPUParticles3D).emitting = false
			get_tree().create_timer(4.0).timeout.connect(func(): if is_instance_valid(n): n.queue_free())

## Strom/auto nahradí jiný model (ohořelý kmen, vrak) na stejném místě.
func _swap(i: int, w: Node3D, model: String, charred: bool) -> void:
	var n := Game.model(model)
	var par := w.get_parent()
	par.add_child(n)
	FitCollision.fit(n)
	n.global_transform = w.global_transform
	preload("res://scripts/nav_outline.gd").add(n)      # (2026-12-10: the paths go round it, not over)
	if charred:
		var ov := StandardMaterial3D.new()
		ov.albedo_color = Color(0.03, 0.025, 0.02, 0.55)
		ov.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_overlay = ov
	if mission._nav_cache: mission._nav_cache.touch(n)
	nodes[i] = null
	w.queue_free()
	mission._nav_dirty = 2.0

## Pád: celý strom se překlopí kolem paty (zůstane pařez). @a yaw NO_DIR = zlomí se na místě.
func _fall(i: int, w: Node3D, yaw: float) -> void:
	var stump := Game.model("v_stump")
	w.get_parent().add_child(stump)
	FitCollision.fit(stump)
	stump.global_position = base[i]
	stump.rotation.y = w.rotation.y
	stump.scale = Vector3.ONE * clampf(w.scale.x, 0.6, 1.4)
	Game.play_at(mission, "wood_break", base[i] + Vector3.UP, 2)
	_chips(base[i] + Vector3(0, 0.8, 0))
	if yaw <= NO_DIR + 1.0:
		nodes[i] = null
		w.queue_free()
		mission._nav_dirty = 2.0
		return
	var d := Vector3(sin(yaw), 0, cos(yaw))
	var axis := Vector3.UP.cross(d).normalized()
	var b0 := w.transform.basis
	var tw := w.create_tween()
	tw.tween_method(func(k: float):
		if is_instance_valid(w):
			w.transform.basis = Basis(axis, k) * b0
			w.position = base[i] + d * sin(k) * 0.25 + Vector3(0, 0.55 * sin(k), 0),
		0.0, 1.5, FALL_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		Game.play_at(mission, "wood_collapse", base[i] + d * tall[i] * 0.5, 4)
		_dust(base[i] + d * tall[i] * 0.5, tall[i])
		if mission._nav_cache: mission._nav_cache.touch(w)
		mission._nav_dirty = 2.0)

# ---- seno a krávy --------------------------------------------------------------------------------

## Hořící balík: plameny po balíku (bez světla - světlo a stín má oheň u paty), balík za dobu
## hoření pomalu zčerná a sesedne na třetinu.
func _hay_fire(w: Node3D, dur: float) -> Node3D:
	var n := Node3D.new()
	mission.add_child(n)
	n.global_position = w.global_position + Vector3(0, 0.6, 0)
	n.add_child(_flames(22, Vector3(0.55, 0.3, 0.55), 0.9))
	var ov := _char_overlay(w)
	var s0 := w.scale
	var tw := w.create_tween()
	w.set_meta("hay_tw", tw)
	tw.set_parallel(true)
	tw.tween_property(ov, "albedo_color:a", 0.85, maxf(dur, 1.0))
	tw.tween_property(w, "scale:y", s0.y * 0.35, maxf(dur, 1.0)).set_ease(Tween.EASE_IN)
	tw.tween_property(n, "global_position:y", w.global_position.y + 0.3, maxf(dur, 1.0))
	return n

## Dohořelý balík: černá hromádka (i pro toho, kdo hoření neviděl celé).
func _hay_ash(w: Node3D) -> void:
	if w.has_meta("hay_tw"):
		var tw = w.get_meta("hay_tw")
		if tw is Tween and tw.is_valid():
			tw.kill()                         # dohořelo dřív, než došel pomalý tween
	var ov := _char_overlay(w)
	ov.albedo_color.a = 0.85
	w.scale.y = minf(w.scale.y, w.scale.x * 0.35)
	if mission._nav_cache: mission._nav_cache.touch(w)
	mission._nav_dirty = 2.0

func _char_overlay(w: Node3D) -> StandardMaterial3D:
	if w.has_meta("char_ov"):
		return w.get_meta("char_ov")
	var ov := StandardMaterial3D.new()
	ov.albedo_color = Color(0.04, 0.03, 0.02, 0.0)
	ov.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for mi in w.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_overlay = ov
	w.set_meta("char_ov", ov)
	return ov

## Kráva padne na bok (stejně jako krávy, které na farmě už leží), směrem od střelce, když jde.
## Bez krve a kusů - jen tiché bučení a dopad.
func _cow_fall(i: int, w: Node3D, away_yaw: float) -> void:
	var body := w
	if String(w.get_meta("model", "")) != "cow" and w.get_child_count() > 0 and w.get_child(0) is Node3D:
		body = w.get_child(0)          # MapGen._cow: držák s modelem uvnitř
	var b0 := body.transform.basis
	var p0 := body.position
	# na kterou stranu: bok krávy, který je blíž směru od střelce
	var side := 1.0
	var gx := body.global_transform.basis.x.normalized()
	if Vector2(gx.x, gx.z).dot(Vector2(sin(away_yaw), cos(away_yaw))) > 0.0:
		side = -1.0                    # osa x krávy míří od střelce: překlopit na druhou stranu
	var end_p := p0 + b0 * Vector3(0.98 * side, 0.31, 0)
	Game.play_at(mission, "cow", base[i] + Vector3.UP, -10.0, 0.8)
	_remove_moo(i)
	var tw := body.create_tween()
	tw.tween_method(func(k: float):
		if is_instance_valid(body):
			body.transform.basis = b0 * Basis(Vector3(0, 0, 1), side * PI / 2.0 * k)
			body.position = p0.lerp(end_p, k),
		0.0, 1.0, COW_FALL).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		if is_instance_valid(body):
			Game.play_at(mission, "body_drag", base[i] + Vector3.UP * 0.3, -6.0, 0.6)
			_dust(base[i] + Vector3(0, 0.2, 0), 0.8)
			if mission._nav_cache: mission._nav_cache.touch(body)
			mission._nav_dirty = 2.0)

## Mrtvá kráva už nebučí (Mission bučí jen ze živých krav v map["cows_alive"]).
func _remove_moo(i: int) -> void:
	var alive: Array = mission.map.get("cows_alive", [])
	for k in range(alive.size() - 1, -1, -1):
		var cp: Vector3 = alive[k]
		if Vector2(cp.x - base[i].x, cp.z - base[i].z).length() < 0.6:
			alive.remove_at(k)

# ---- efekty (lacné: žádné světlo, světlo a stín má oheň u paty) ------------------------------

static var _flame_mesh: QuadMesh
static var _smoke_mesh: QuadMesh

func _flames_mesh() -> QuadMesh:
	if _flame_mesh == null:
		_flame_mesh = QuadMesh.new()
		_flame_mesh.size = Vector2(0.7, 0.9)
		var fm := StandardMaterial3D.new()
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fm.vertex_color_use_as_albedo = true
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		if not mission._oldfx():
			fm.albedo_texture = mission.flame_tex()     # (2026-12-10) kulatý plamínek místo obdélníku
		_flame_mesh.material = fm
	return _flame_mesh

func _smokes_mesh() -> QuadMesh:
	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(1.2, 1.2)
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.3, 0.3, 0.3, 0.45)
		sm.vertex_color_use_as_albedo = true      # (2026-12-10) blednutí kouře – Mission._smoke_fade
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		if not mission._oldfx():
			sm.albedo_texture = mission.puff_tex()      # (2026-12-10) kulatý obláček místo čtverce
		_smoke_mesh.material = sm
	return _smoke_mesh

func _flames(amount: int, box: Vector3, life := 0.8) -> CPUParticles3D:
	var fl := CPUParticles3D.new()
	fl.amount = amount
	fl.lifetime = life
	fl.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fl.emission_box_extents = box
	fl.direction = Vector3.UP
	fl.spread = 15.0
	fl.gravity = Vector3(0, 2.5, 0) + mission.wind_now() * 0.9
	fl.initial_velocity_min = 0.5
	fl.initial_velocity_max = 1.4
	fl.scale_amount_min = 0.6
	fl.scale_amount_max = 1.5
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.3, 1.0))
	grad.set_color(1, Color(0.7, 0.1, 0.02, 0.0))
	grad.add_point(0.4, Color(1.0, 0.45, 0.08, 0.9))
	fl.color_ramp = grad
	fl.mesh = _flames_mesh()
	return fl

## Hořící koruna: plameny po celé výšce koruny (bez vlastního světla - to má oheň u paty).
## (živý test 27. 11.: první zapálení zaseklo kompilací shaderů) Plameny, kouř a třísky na pár snímků
## před kamerou za načítací obrazovkou, ať se shadery přeloží dopředu. Volá Player._warm_shot.
func warm(holder: Node3D) -> void:
	var fl := _flames(4, Vector3(0.1, 0.1, 0.1), 0.3)
	holder.add_child(fl)
	fl.emitting = true
	var sm := CPUParticles3D.new()
	sm.amount = 2
	sm.lifetime = 0.3
	sm.mesh = _smokes_mesh()
	mission._smoke_fade(sm)
	holder.add_child(sm)
	sm.emitting = true
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, 0.05)
	bm.material = Game.color_mat(Color(0.42, 0.3, 0.18))
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	holder.add_child(mi)
	# (10. 12.) průstřely a hoření keřů: jejich shader a obláček listí
	var bm2 := BoxMesh.new()
	bm2.size = Vector3(0.05, 0.05, 0.05)
	var sm2 := ShaderMaterial.new()
	sm2.shader = BUSH_SHADER
	sm2.set_shader_parameter("use_tex", false)
	sm2.set_shader_parameter("hole_n", 1)
	sm2.set_shader_parameter("burn", 0.3)
	bm2.material = sm2
	var mi2 := MeshInstance3D.new()
	mi2.mesh = bm2
	mi2.position = Vector3(0.06, 0, 0)
	holder.add_child(mi2)
	var lf := _leaf_parts(Color(0.2, 0.3, 0.1), 3, 0.3)
	holder.add_child(lf)
	lf.emitting = true

func _crown_fire(w: Node3D, h: float) -> Node3D:
	var n := Node3D.new()
	mission.add_child(n)
	n.global_position = w.global_position + Vector3(0, h * 0.6, 0)
	var fl := _flames(36, Vector3(1.0, h * 0.25, 1.0) * clampf(w.scale.x, 0.7, 1.3), 1.0)
	n.add_child(fl)
	n.set_meta("wreck_fx", "crown")
	return n

func _car_fire(w: Node3D) -> Node3D:
	var n := _smoke(w)
	var fl := _flames(28, Vector3(0.8, 0.15, 1.4))
	n.add_child(fl)
	fl.position = Vector3(0, 0.5, 0)
	return n

func _smoke(w: Node3D) -> Node3D:
	var n := Node3D.new()
	mission.add_child(n)
	n.global_position = w.global_position + Vector3(0, 0.9, 0)
	var sm := CPUParticles3D.new()
	sm.amount = 18
	sm.lifetime = 3.5
	sm.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sm.emission_sphere_radius = 0.4
	sm.direction = Vector3.UP
	sm.spread = 20.0
	sm.gravity = Vector3(0, 0.8, 0) + mission.wind_now() * 0.5
	sm.initial_velocity_min = 0.4
	sm.initial_velocity_max = 0.9
	sm.scale_amount_min = 0.8
	sm.scale_amount_max = 2.2
	sm.mesh = _smokes_mesh()
	mission._smoke_fade(sm)
	n.add_child(sm)
	return n

func _chips(p: Vector3) -> void:
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.amount = 30
	parts.lifetime = 1.4
	parts.explosiveness = 0.95
	parts.spread = 80.0
	parts.direction = Vector3.UP
	parts.initial_velocity_min = 2.0
	parts.initial_velocity_max = 5.0
	parts.gravity = Vector3(0, -12, 0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.12, 0.05, 0.08)
	bm.material = Game.color_mat(Color(0.42, 0.3, 0.18))
	parts.mesh = bm
	mission.add_child(parts)
	parts.global_position = p
	parts.emitting = true
	get_tree().create_timer(2.0).timeout.connect(parts.queue_free)

func _dust(p: Vector3, h: float) -> void:
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.amount = 26
	parts.lifetime = 2.0
	parts.explosiveness = 0.8
	parts.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	parts.emission_box_extents = Vector3(1.0, 0.2, h * 0.3)
	parts.direction = Vector3.UP
	parts.initial_velocity_min = 0.6
	parts.initial_velocity_max = 2.0
	parts.color = Color(0.35, 0.3, 0.25)
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 0.14, 0.14)
	parts.mesh = pm
	mission.add_child(parts)
	parts.global_position = p
	parts.emitting = true
	get_tree().create_timer(3.0).timeout.connect(parts.queue_free)

# ---- keře (10. 12.) ---------------------------------------------------------------------------------

func _bush_r(w: Node3D) -> float:
	var key := String(w.get_meta("model", ""))
	if not _rad_cache.has(key):
		var r := 0.6
		for mi in w.find_children("*", "MeshInstance3D", true, false):
			var m3 := mi as MeshInstance3D
			if m3.mesh == null: continue
			var rel: Transform3D = w.global_transform.affine_inverse() * m3.global_transform
			var bb: AABB = rel * m3.mesh.get_aabb()
			r = maxf(r, maxf(maxf(absf(bb.position.x), absf(bb.end.x)), maxf(absf(bb.position.z), absf(bb.end.z))) * 0.92)
			r = maxf(r, bb.end.y * 0.75)
		_rad_cache[key] = r
	return float(_rad_cache[key]) * w.scale.x

## Úsek a -> b proti keřům: [[index, vstup, výstup], ...] (body na úsečce uvnitř koule keře).
func bushes_on(a: Vector3, b: Vector3) -> Array:
	var out := []
	var d := b - a
	var L := d.length()
	if L < 0.01:
		return out
	var u := d / L
	for k in _bushes.size():
		var i := _bushes[k]
		if state[i] == GONE:
			continue
		var c := _bush_c[k]
		var r := _bush_rad[k]
		var t := clampf((c - a).dot(u), 0.0, L)
		var m := a + u * t
		var dd := m.distance_to(c)
		if dd >= r:
			continue
		var half := sqrt(r * r - dd * dd)
		var t0 := maxf(t - half, 0.0)
		var t1 := minf(t + half, L)
		if t1 - t0 < 0.05:
			continue
		out.append([i, a + u * t0, a + u * t1])
	for k in _hedges.size():
		var i := _hedges[k]
		if state[i] == GONE:
			continue
		var bc := _hb_c[k]
		var bh := _hb_h[k]
		if state[i] == DOWN and kind[i] == "hedge":
			# rozervaný: zbyla třetina výšky u země
			var top := (bh.y - 0.25) * 2.0 * BUSH_TORN + 0.15
			bc = Vector3(bc.x, base[i].y + top / 2.0, bc.z)
			bh = Vector3(bh.x, top / 2.0, bh.z)
		var tt := _ray_box(a, u, bc, bh)
		if tt.is_empty() or tt[0] > L + 0.08:
			continue
		var t0: float = maxf(tt[0], 0.0)
		var t1: float = minf(tt[1], L)
		if L < tt[1] - 0.05:
			t1 = minf(maxf(L, t0) + HEDGE_POCKET, tt[1])     # zastavená kulka: díra do hloubky
		if t1 - t0 < 0.05:
			continue
		out.append([i, a + u * t0, a + u * t1])
	return out

## Paprsek a + u·t proti kvádru (střed @a c, polovina @a h, osy světa): [vstup, výstup] nebo [].
static func _ray_box(a: Vector3, u: Vector3, c: Vector3, h: Vector3) -> Array:
	var t0 := -1e9
	var t1 := 1e9
	for ax in 3:
		var o := a[ax] - c[ax]
		if absf(u[ax]) < 1e-6:
			if absf(o) > h[ax]:
				return []
			continue
		var ta := (-h[ax] - o) / u[ax]
		var tb := (h[ax] - o) / u[ax]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if t1 < maxf(t0, 0.0):
		return []
	return [t0, t1]

## Vzdálenost bodu od věci po zemi (plot: od jeho kvádru, jinak od paty).
func _dist(i: int, p: Vector3) -> float:
	if kind[i] == "hedge" or kind[i] == "edge":
		var k := _hedges.find(i)
		var c := _hb_c[k]
		var h := _hb_h[k]
		return Vector2(maxf(absf(p.x - c.x) - h.x, 0.0), maxf(absf(p.z - c.z) - h.z, 0.0)).length()
	return Vector2(base[i].x - p.x, base[i].z - p.z).length()

## Každý počítač: stopa střely (Player._shot_fx) prošla keři -> průstřely, listí, šelest.
## @a wk "bullet" / "pellet" / "laser" / "plasma".
func bush_tracer(a: Vector3, b: Vector3, wk := "bullet") -> void:
	if _bushes.is_empty() and _hedges.is_empty():
		return
	for e in bushes_on(a, b):
		var i: int = e[0]
		_add_hole(i, e[1], e[2], float(HOLE_R.get(wk, 0.1)) * randf_range(0.85, 1.2), wk == "laser" or wk == "plasma")
		_puff(i, e[1], (b - a).normalized())

## Střelec: horká střela (laser, plazma, zápalná munice, kanón) skrz keř -> hostiteli žár / ránu.
func bush_hot(a: Vector3, b: Vector3, dmg: float, wk: String, hot: bool) -> void:
	if _bushes.is_empty() or not (hot or wk == "cannon"):
		return
	var n := 0
	for e in bushes_on(a, b):
		if kind[int(e[0])] != "bush":
			continue          # (plot má kolizi: zásah jde přes ni)
		hit_rpc.rpc_id(1, int(e[0]), dmg, wk, hot, a)
		n += 1
		if n >= 3:
			break

## Každý počítač: střela vetřelců (Bolt) letí keřem. Průstřel u všech, žár počítá hostitel.
func bolt_pass(a: Vector3, b: Vector3, red: bool, dmg: float, from: Vector3, done: Dictionary) -> void:
	if _bushes.is_empty() and _hedges.is_empty():
		return
	var near_ := bushes_on(a, b)
	if near_.is_empty():
		return
	var u := (b - a).normalized()
	for e in bushes_on(a, a + u * 5.0):          # celý průlet keřem najednou (jen co je za ním dál, to ne)
		var i: int = e[0]
		if done.has(i) or not near_.any(func(x): return int(x[0]) == i):
			continue
		done[i] = true
		_add_hole(i, e[1], e[2], HOLE_R["laser" if red else "plasma"] * randf_range(0.85, 1.15), true)
		_puff(i, e[1], u)
		if multiplayer.is_server() and kind[i] == "bush":
			hit(i, dmg * 0.5, "laser" if red else "plasma", true, from)

func _add_hole(i: int, a: Vector3, b: Vector3, r: float, burnt: bool) -> void:
	if state[i] == GONE or not is_instance_valid(nodes[i]):
		return
	var mats := _bush_mats(i)
	if mats.is_empty():
		return
	var hl: Array = _holes.get(i, [])
	hl.append([Vector4(a.x, a.y, a.z, r), Vector4(b.x, b.y, b.z, 1.0 if burnt else 0.0)])
	if hl.size() > HOLES:
		hl.remove_at(0)
	_holes[i] = hl
	var pa := PackedVector4Array()
	var pb := PackedVector4Array()
	for h in hl:
		pa.append(h[0]); pb.append(h[1])
	for _k in range(hl.size(), HOLES):
		pa.append(Vector4.ZERO); pb.append(Vector4.ZERO)
	for m in mats:
		(m as ShaderMaterial).set_shader_parameter("hole_a", pa)
		(m as ShaderMaterial).set_shader_parameter("hole_b", pb)
		(m as ShaderMaterial).set_shader_parameter("hole_n", hl.size())

## Keř dostane vlastní kopii materiálů (bush.gdshader) až při prvním zásahu - ostatní keře dál
## sdílí materiály světa (žádná cena navíc).
const COPY := ["tex", "use_tex", "albedo", "uv_scale", "emission_color", "emission_energy", "jitter", "snap_res", "wind", "wet", "storm", "wind_dir", "snow", "snow_map", "snow_rect", "z_clip"]
func _bush_mats(i: int) -> Array:
	if _bmats.has(i):
		return _bmats[i]
	var out := []
	var w = nodes[i]
	if not is_instance_valid(w):
		return out
	var made := {}
	for mi in (w as Node).find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		if m3.mesh == null: continue
		if m3.material_override is ShaderMaterial:
			# (živý plot: krabice z MapGen.box mají materiál přes material_override)
			var so := m3.material_override as ShaderMaterial
			if not made.has(so):
				var nm2 := ShaderMaterial.new()
				nm2.shader = BUSH_SHADER
				for key in COPY:
					var v2 = so.get_shader_parameter(key)
					if v2 != null:
						nm2.set_shader_parameter(key, v2)
				made[so] = nm2
				out.append(nm2)
			m3.material_override = made[so]
			continue
		for sidx in m3.mesh.get_surface_count():
			var src := m3.get_active_material(sidx)
			if not src is ShaderMaterial:
				continue
			if not made.has(src):
				var nm := ShaderMaterial.new()
				nm.shader = BUSH_SHADER
				for key in COPY:
					var v = (src as ShaderMaterial).get_shader_parameter(key)
					if v != null:
						nm.set_shader_parameter(key, v)
				made[src] = nm
				out.append(nm)
			m3.set_surface_override_material(sidx, made[src])
	_bmats[i] = out
	return out

func _bush_col(i: int) -> Color:
	var mats := _bush_mats(i)
	for m in mats:
		var v = (m as ShaderMaterial).get_shader_parameter("albedo")
		if v is Color and (v as Color).g > (v as Color).b:
			return v
	return Color(0.2, 0.28, 0.1)

## Obláček listí a šelest (s mírou: kulomet do keře nemá dělat sto obláčků za sekundu).
func _puff(i: int, p: Vector3, dir: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if now - _puffs_at > 1000:
		_puffs_at = now
		_puffs_sec = 0
	if now - int(_rustle_ms.get(i, -100000)) > 250:
		_rustle_ms[i] = now
		Game.play_at(mission, "rustle", p, -12.0, randf_range(1.1, 1.4))
	if now - int(_puff_ms.get(i, -100000)) < 70 or _puffs_sec >= 25:
		return
	_puff_ms[i] = now
	_puffs_sec += 1
	var lp := _leaf_parts(_bush_col(i), 10, 1.3)
	lp.direction = dir
	lp.spread = 40.0
	lp.initial_velocity_min = 0.6
	lp.initial_velocity_max = 2.0
	mission.add_child(lp)
	lp.global_position = p
	lp.emitting = true
	get_tree().create_timer(1.8).timeout.connect(lp.queue_free)

static var _leaf_mesh: BoxMesh
func _leaf_parts(col: Color, amount: int, life: float) -> CPUParticles3D:
	if _leaf_mesh == null:
		_leaf_mesh = BoxMesh.new()
		_leaf_mesh.size = Vector3(0.07, 0.008, 0.05)
		var lm := StandardMaterial3D.new()
		lm.vertex_color_use_as_albedo = true
		lm.roughness = 1.0
		_leaf_mesh.material = lm
	var lp := CPUParticles3D.new()
	lp.one_shot = true
	lp.amount = amount
	lp.lifetime = life
	lp.explosiveness = 0.9
	lp.mesh = _leaf_mesh
	lp.color = col
	lp.gravity = Vector3(0, -2.2, 0) + mission.wind_now() * 0.8
	lp.damping_min = 1.5
	lp.damping_max = 3.0
	lp.angular_velocity_min = -360.0
	lp.angular_velocity_max = 360.0
	lp.scale_amount_min = 0.7
	lp.scale_amount_max = 1.4
	lp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return lp

## Hořící keř: plameny po keři, listí za dobu hoření zčerná, vypadá a keř sesedne k zemi.
func _bush_fire(i: int, w: Node3D, dur: float) -> Node3D:
	var k := _bushes.find(i)
	var r := _bush_rad[k] if k >= 0 else 0.8
	var n := Node3D.new()
	mission.add_child(n)
	n.global_position = w.global_position + Vector3(0, r * 0.5, 0)
	n.add_child(_flames(int(clampf(14.0 * r, 8.0, 26.0)), Vector3(r * 0.6, r * 0.25, r * 0.6), 0.8))
	var mats := _bush_mats(i)
	var s0 := w.scale
	var tw := w.create_tween()
	w.set_meta("bush_tw", tw)
	tw.set_parallel(true)
	tw.tween_method(func(b: float):
		for m in mats:
			(m as ShaderMaterial).set_shader_parameter("burn", b), 0.0, 0.85, maxf(dur, 1.0))
	if not w.has_meta("torn"):           # (rozervaný keř je už nízko)
		tw.tween_property(w, "scale:y", s0.y * 0.45, maxf(dur * 0.7, 1.0)).set_ease(Tween.EASE_IN).set_delay(dur * 0.3)
	tw.tween_property(n, "global_position:y", w.global_position.y + r * 0.2, maxf(dur, 1.0))
	return n

## Kanón nebo výbuch keř rozerve: listí do vzduchu, keř na třetinu.
func _bush_tear(i: int, w: Node3D) -> void:
	var k := _bushes.find(i)
	var r := _bush_rad[k] if k >= 0 else 0.8
	var lp := _leaf_parts(_bush_col(i), 46, 2.2)
	lp.direction = Vector3.UP
	lp.spread = 80.0
	lp.initial_velocity_min = 2.0
	lp.initial_velocity_max = 5.0
	lp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	lp.emission_sphere_radius = r * 0.6
	mission.add_child(lp)
	lp.global_position = base[i] + Vector3(0, r * 0.5, 0)
	lp.emitting = true
	get_tree().create_timer(3.0).timeout.connect(lp.queue_free)
	Game.play_at(mission, "rustle", base[i] + Vector3.UP * 0.5, -2.0, 0.8)
	w.set_meta("torn", true)
	var y1 := w.scale.y * BUSH_TORN
	var tw := w.create_tween()
	tw.tween_property(w, "scale:y", y1, 0.25).set_ease(Tween.EASE_OUT)
	var mats := _bush_mats(i)
	for m in mats:
		(m as ShaderMaterial).set_shader_parameter("burn", 0.25)     # (polámané, víc mezer)

## Dohořelý keř: ohořelé strniště u země a saze (i pro toho, kdo hoření neviděl celé).
func _bush_ash(i: int, w: Node3D) -> void:
	if w.has_meta("bush_tw"):
		var tw = w.get_meta("bush_tw")
		if tw is Tween and tw.is_valid():
			tw.kill()
	for m in _bush_mats(i):
		(m as ShaderMaterial).set_shader_parameter("burn", 1.0)
	w.scale.y = minf(w.scale.y, w.scale.x * BUSH_LOW)
	var k := _bushes.find(i)
	var r := _bush_rad[k] if k >= 0 else 0.8
	if mission.has_method("scorch_at"):
		mission.scorch_at(base[i], r * 0.9)

# ---- živý plot (10. 12.) --------------------------------------------------------------------------

## Úsek plotu přestane bránit: hoří (@a gone false: kolize zůstane, ale tělo se odpojí od uzlu, který
## sesedá) / rozervaný nebo dohořelý (@a gone true: kolize pryč, cesty se přepečou, kryt zmizí).
func _hedge_unblock(i: int, gone: bool) -> void:
	var w = nodes[i]
	if not is_instance_valid(w):
		return
	var hold := w as Node3D
	for sb in hold.find_children("*", "StaticBody3D", true, false):
		for c in (sb as Node).get_children():
			if c is MeshInstance3D:
				(c as Node).reparent(hold)       # listí zůstane na uzlu plotu (ten sesedá)
		(sb as Node).reparent(hold.get_parent())   # tělo nesesedá s ním (měřítko těla)
		hold.set_meta("hedge_body", sb)
	if not gone:
		return
	var sb2 = hold.get_meta("hedge_body") if hold.has_meta("hedge_body") else null
	if sb2 != null and is_instance_valid(sb2):
		(sb2 as Node).queue_free()
		hold.remove_meta("hedge_body")
		mission._nav_dirty = 2.0
	var k := _hedges.find(i)
	var cov: Array = mission.map.get("cover", [])
	for j in range(cov.size() - 1, -1, -1):
		var p: Vector3 = cov[j]
		if _dist(i, p) < 1.25 and absf(p.y - base[i].y) < 1.0:
			cov.remove_at(j)

func _hedge_box(i: int) -> Array:
	var k := _hedges.find(i)
	return [_hb_c[k], _hb_h[k]]

## Hořící úsek: plameny po celé délce, listí černá a vypadává, plot sesedá.
func _hedge_fire(i: int, w: Node3D, dur: float) -> Node3D:
	var hb := _hedge_box(i)
	var h: Vector3 = hb[1]
	var n := Node3D.new()
	mission.add_child(n)
	n.global_position = base[i] + Vector3(0, h.y * 0.7, 0)
	n.add_child(_flames(int(clampf(9.0 * maxf(h.x, h.z), 12.0, 34.0)), Vector3(h.x * 0.85, h.y * 0.3, h.z * 0.85), 0.8))
	var mats := _bush_mats(i)
	var s0 := w.scale
	var tw := w.create_tween()
	w.set_meta("bush_tw", tw)
	tw.set_parallel(true)
	tw.tween_method(func(b: float):
		for m in mats:
			(m as ShaderMaterial).set_shader_parameter("burn", b), 0.0, 0.85, maxf(dur, 1.0))
	if not w.has_meta("torn"):
		tw.tween_property(w, "scale:y", s0.y * 0.45, maxf(dur * 0.7, 1.0)).set_ease(Tween.EASE_IN).set_delay(dur * 0.3)
	tw.tween_property(n, "global_position:y", base[i].y + h.y * 0.25, maxf(dur, 1.0))
	return n

## Kanón / výbuch: úsek rozervaný - listí do vzduchu, zbyde třetina výšky (dá se jím projít).
func _hedge_tear(i: int, w: Node3D) -> void:
	var hb := _hedge_box(i)
	var h: Vector3 = hb[1]
	var lp := _leaf_parts(_bush_col(i), int(clampf(16.0 * maxf(h.x, h.z), 30.0, 70.0)), 2.2)
	lp.direction = Vector3.UP
	lp.spread = 80.0
	lp.initial_velocity_min = 2.0
	lp.initial_velocity_max = 5.0
	lp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	lp.emission_box_extents = h * Vector3(0.9, 0.6, 0.9)
	mission.add_child(lp)
	lp.global_position = hb[0]
	lp.emitting = true
	get_tree().create_timer(3.0).timeout.connect(lp.queue_free)
	Game.play_at(mission, "rustle", hb[0], -2.0, 0.8)
	w.set_meta("torn", true)
	var tw := w.create_tween()
	tw.tween_property(w, "scale:y", w.scale.y * BUSH_TORN, 0.25).set_ease(Tween.EASE_OUT)
	for m in _bush_mats(i):
		(m as ShaderMaterial).set_shader_parameter("burn", 0.25)

## Dohořelý úsek: strniště u země a saze po celé délce.
func _hedge_ash(i: int, w: Node3D) -> void:
	if w.has_meta("bush_tw"):
		var tw = w.get_meta("bush_tw")
		if tw is Tween and tw.is_valid():
			tw.kill()
	for m in _bush_mats(i):
		(m as ShaderMaterial).set_shader_parameter("burn", 1.0)
	w.scale.y = minf(w.scale.y, BUSH_LOW)
	var h: Vector3 = _hedge_box(i)[1]
	var along := Vector3(1, 0, 0) if h.x > h.z else Vector3(0, 0, 1)
	var half := maxf(h.x, h.z) - 0.4
	if mission.has_method("scorch_at"):
		var steps := maxi(1, int(ceil(half * 2.0 / 1.4)))
		for k in steps + 1:
			mission.scorch_at(base[i] + along * lerpf(-half, half, float(k) / steps), 0.8)
