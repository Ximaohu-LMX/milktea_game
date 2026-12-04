extends RefCounted
## Pure calculations: environment affects fruit, never inherited genes.

const CONFIG_PATH = "res://data/demo_rules.json"


static func load_config() -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	assert(parsed is Dictionary, "Invalid demo_rules.json")
	return parsed


static func strength(genes: Dictionary, trait: String) -> int:
	return int(genes[trait][0]) + int(genes[trait][1])


static func express(genes: Dictionary, environment: Dictionary) -> Dictionary:
	var sun = float(environment.sun)
	var gap = float(environment.temperature_gap)
	var fertility = float(environment.fertility)
	var dry = maxf(0.0, float(environment.dry) - strength(genes, "drought"))
	var wet = maxf(0.0, float(environment.wet) - strength(genes, "flood"))
	var wind = maxf(0.0, float(environment.wind) - strength(genes, "wind"))
	var cold = maxf(0.0, float(environment.cold) - strength(genes, "cold"))
	var heat = maxf(0.0, float(environment.heat) - strength(genes, "heat"))
	var aroma_scale = clampf(1.0 + .01 * (sun + gap - wet) - .02 * heat, .5, 1.5)
	var weight_scale = clampf(1.0 + .02 * fertility - .04 * dry - .02 * (wet + heat), .5, 1.5)
	var count_scale = clampf(
		(
			1.0
			+ .01 * sun
			+ .03 * fertility
			- .02 * dry
			- .03 * (wet + heat)
			- .05 * wind
			- .04 * cold
		),
		.5,
		1.5
	)
	var fruiting = strength(genes, "fruiting")
	return {
		"acid": roundi(clampf(strength(genes, "acid") * 10.0 + .5 * gap - heat, 0, 100)),
		"sweet": roundi(clampf(strength(genes, "sweet") * 10.0 + sun + gap - wet - heat, 0, 100)),
		"bitter": strength(genes, "bitter") * 10,
		"aroma": snappedf(strength(genes, "aroma") * 10.0 * aroma_scale, .1),
		"weight": roundi((60.0 + 12.0 * strength(genes, "size")) * weight_scale),
		"count": floori((3.0 + fruiting) * count_scale),
		"seed_count": 1 + floori(fruiting / 4.0)
	}


static func inherit_genes(
	mother: Dictionary, father: Dictionary, rng: RandomNumberGenerator, chance: float
) -> Dictionary:
	var genes: Dictionary = {}
	for trait in mother:
		var pair = [
			int(mother[trait][rng.randi_range(0, 1)]), int(father[trait][rng.randi_range(0, 1)])
		]
		pair.sort()
		genes[trait] = pair
	var mutation: Dictionary = {}
	if rng.randf() < chance:
		var traits = genes.keys()
		var trait: String = traits[rng.randi_range(0, traits.size() - 1)]
		var allele = rng.randi_range(0, 1)
		var before = int(genes[trait][allele])
		var direction = -1 if rng.randf() < .5 else 1
		if before == 0:
			direction = 1
		elif before == 5:
			direction = -1
		genes[trait][allele] = before + direction
		genes[trait].sort()
		mutation = {"trait": trait, "before": before, "after": before + direction}
	return {"genes": genes, "mutation": mutation}


static func valid_genes(value: Variant, traits: Dictionary) -> bool:
	if not value is Dictionary or value.size() != traits.size():
		return false
	for trait in traits:
		var pair = value.get(trait)
		if not pair is Array or pair.size() != 2:
			return false
		for allele in pair:
			if not (allele is int or allele is float):
				return false
			if not is_finite(float(allele)) or allele != int(allele) or allele < 0 or allele > 5:
				return false
	return true
