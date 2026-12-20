class_name Palettes
extends RefCounted
## Per-world colour palettes. Every world shares the same art language (warm ivory
## stone, midnight shadows, a luminous gold accent) but shifts its sky, fog and trim.

const WORLDS := {
	"foundations": {
		"name": "The Quiet Foundations",
		"sky_top": Color("0b1230"), "sky_mid": Color("17284a"), "sky_bottom": Color("2c5163"),
		"fog": Color("1b3048"), "ambient": Color("7686a8"), "ambient_energy": 0.6,
		"light": Color("fff1d6"), "light_energy": 0.88, "light_vec": Vector3(0.3, 0.88, 0.52),
		"shadow": Color("1c2742"),
		"stone": Color("e9dfc8"), "trim": Color("5fa8a0"), "deep": Color("56658f"),
		"accent": Color("d9733f"), "glow": Color("f2c46b"), "leaf": Color("6fae8a"),
		"water": Color("3f7f8f"), "dust": Color("f2c46b"),
	},
	"hollow_sky": {
		"name": "The Hollow Sky",
		"sky_top": Color("5d5a92"), "sky_mid": Color("9a88b8"), "sky_bottom": Color("ecc0ad"),
		"fog": Color("c7aec8"), "ambient": Color("9c8fc0"), "ambient_energy": 0.62,
		"light": Color("fff3e2"), "light_energy": 0.85, "light_vec": Vector3(0.34, 0.86, 0.5),
		"shadow": Color("4b4775"),
		"stone": Color("f1e6d6"), "trim": Color("9c8fc4"), "deep": Color("5e5994"),
		"accent": Color("e99a86"), "glow": Color("f6cf7a"), "leaf": Color("8fb8a8"),
		"water": Color("8fa7d0"), "dust": Color("fff6e8"),
	},
	"gardens": {
		"name": "The Fractured Gardens",
		"sky_top": Color("0e3238"), "sky_mid": Color("1f5a5a"), "sky_bottom": Color("6aa595"),
		"fog": Color("2c6764"), "ambient": Color("6fa8a0"), "ambient_energy": 0.6,
		"light": Color("fff2d8"), "light_energy": 0.88, "light_vec": Vector3(0.28, 0.88, 0.55),
		"shadow": Color("173e42"),
		"stone": Color("dfe4d0"), "trim": Color("4e9c93"), "deep": Color("3d7c7c"),
		"accent": Color("e07a68"), "glow": Color("f2c46b"), "leaf": Color("6fae8a"),
		"water": Color("62b3b0"), "dust": Color("f7e7b5"),
	},
	"horizon": {
		"name": "The Last Horizon",
		"sky_top": Color("0a0f2a"), "sky_mid": Color("3b2f63"), "sky_bottom": Color("d9733f"),
		"fog": Color("3a2e55"), "ambient": Color("8474b8"), "ambient_energy": 0.6,
		"light": Color("ffe2b8"), "light_energy": 0.9, "light_vec": Vector3(0.4, 0.82, 0.55),
		"shadow": Color("201a3d"),
		"stone": Color("ede3cf"), "trim": Color("d7a94b"), "deep": Color("5a4f92"),
		"accent": Color("a592d0"), "glow": Color("ffd27a"), "leaf": Color("8f7fc0"),
		"water": Color("6f6fb8"), "dust": Color("ffd27a"),
	},
}

const WORLD_KEYS := ["foundations", "hollow_sky", "gardens", "horizon"]

const NERA := {
	"cloak_top": Color("8e3a26"), "cloak_bottom": Color("ee8a6a"), "hood": Color("b4482b"),
	"mask": Color("141a33"), "eyes": Color("fff4dc"), "seam": Color("f2c46b"),
	"feet": Color("1a1f38"),
}


static func get_palette(key: String) -> Dictionary:
	return WORLDS.get(key, WORLDS["foundations"])


static func for_world(world: int) -> Dictionary:
	return WORLDS[WORLD_KEYS[clampi(world - 1, 0, 3)]]


static func material_color(pal: Dictionary, mat: String) -> Color:
	return pal.get(mat, pal["stone"])


static func is_emissive(mat: String) -> bool:
	return mat == "glow"
