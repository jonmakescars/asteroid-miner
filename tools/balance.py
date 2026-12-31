#!/usr/bin/env python3
"""Balance check for Asteroid Miner (0.5.10). Reads the same data files as the game and prints pay-back times.
Run from the project folder:  python3 tools/balance.py
It does not change anything. Change a number in data/*.json and run it again to see the effect."""
import json, os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
def load(name):
    with open(os.path.join(ROOT, "data", name)) as f:
        return json.load(f)

bodies = {b["id"]: b for b in load("bodies.json")["bodies"]}
facilities = {t["id"]: t for t in load("facilities.json")["types"]}
recipes = {r["id"]: r for r in load("recipes.json")["recipes"]}
resources = {r["id"]: r for r in load("resources.json")["resources"]}
prices = load("prices.json")
settings = load("settings.json")
engine_data = load("engines.json")
engines = {e["id"]: e for e in engine_data["engines"]}
rules = engine_data["design_rules"]
design = load("default_design.json")
G0 = 9.80665
AU_KM = 149597870.7
LAUNCH = prices["launch_eur_per_kg"]
PROPELLANT_ORBIT = settings["propellant_price_eur_per_kg"]
PROPELLANT_GROUND = facilities["ground_shipyard"].get("propellant_price_eur_per_kg", PROPELLANT_ORBIT)


def sun_distance_au(body_id):
    # same rule as GameState.sun_distance_au: a moon counts as its planet
    b = bodies[body_id]
    while b["parent"] not in (None, "sun"):
        b = bodies[b["parent"]]
    return b["orbit_segments"][0]["semi_major_axis_km"] / AU_KM


def power_share(type_def, recipe, body_id):
    d = max(sun_distance_au(body_id), 0.05)
    supply = type_def.get("power_supply_mw_at_1au", recipe["power_mw"]) / (d * d)
    return min(1.0, supply / recipe["power_mw"])


def ship_price(design):
    engine_kg = tank_kg = aid_kg = 0.0
    for st in design["stages"]:
        e = engines[st["engine_id"]]
        frac = rules["tank_structure_fraction_base"] + rules["tank_structure_fraction_per_durability"] * st["durability"]
        tank_kg += st["propellant_kg"] * frac
        engine_kg += st["thrust_kn"] * 1000.0 / (e["thrust_to_weight"] * G0)
        aid_kg += st.get("aid_mass_kg", 0.0)
    shield = design.get("shield_mass_kg", 0.0)
    eur = engine_kg * prices["engine_eur_per_kg"] + (tank_kg + aid_kg) * prices["tank_eur_per_kg"] + shield * settings["shield_cost_eur_per_kg"]
    launch = (engine_kg + tank_kg + aid_kg + shield) * LAUNCH
    return eur + launch, engine_kg + tank_kg + aid_kg + shield


def money(x):
    return "%.1f million EUR" % (x / 1e6) if abs(x) < 1e9 else "%.2f billion EUR" % (x / 1e9)


print("=== 1. Propellant plant: pay-back time per body ===")
plant = facilities["propellant_plant"]
recipe = recipes[plant["recipe"]]
kit_eur = plant["kit"]["cost_eur"] + plant["kit"]["mass_kg"] * LAUNCH   # the kit at an orbital yard (cost) plus the launch of its mass
print("Kit: %s (%.0f kg kit, launch included at %.0f EUR/kg). Output valued at the orbit propellant price %.0f EUR/kg (what the same propellant costs at the Earth shipyard)." % (money(kit_eur), plant["kit"]["mass_kg"], LAUNCH, PROPELLANT_ORBIT))
print("%-8s %6s %8s %9s %11s %14s" % ("body", "AU", "power", "water", "kg/day", "pay-back days"))
for bid in ("earth", "moon", "mars", "phobos", "deimos", "ceres"):
    b = bodies[bid]
    water = b["resources"].get("water", {}).get("availability", 0.0)
    share = power_share(plant, recipe, bid)
    out = recipe["peak_output_kg_per_day"] * recipe["conversion"] * share   # (0.5.21) a refinery: the water comes from a mine, the body's own water does not scale the output
    days = kit_eur / (out * PROPELLANT_ORBIT) if out > 0 else float("inf")
    print("%-8s %6.2f %7.0f%% %9.2f %11.1f %14s" % (bid, sun_distance_au(bid), 100 * share, water, out, "%.0f" % days if out > 0 else "never"))
print("(0.5.21: the plant only refines; the table assumes its feed stock is never empty. The water must be mined (see 1b: a mine makes %.0f kg/day at full power, a plant uses at most %.0f kg/day) and delivered by a ship, so the real pay-back is longer by the mine kit and the hauling.)" % (recipes["mine_water"]["peak_output_kg_per_day"], recipe["peak_output_kg_per_day"]))
print("(A value of a few hundred days means a plant is a good first investment; years means the kit or the output needs a look.)")

print()
print("=== 1b. Mine (0.5.14): output and the price a good needs to pay the kit back in a year ===")
mine = facilities["mine"]
mine_kit_eur = mine["kit"]["cost_eur"] + mine["kit"]["mass_kg"] * LAUNCH
print("Kit: %s. Peak %.0f kg/day, array %.0f MW at 1 AU. Goods have no market price yet (E8), so the table gives the EUR/kg that pays the kit back in 365 days." % (money(mine_kit_eur), recipes["mine_rock"]["peak_output_kg_per_day"], mine["power_supply_mw_at_1au"]))
print("%-8s %-12s %7s %11s %20s" % ("body", "resource", "power", "kg/day", "EUR/kg for 365 days"))
for bid in ("moon", "mars", "phobos", "ceres"):
    for res in mine["mine_resources"]:
        a = bodies[bid]["resources"].get(res, {}).get("availability", 0.0)
        if a <= 0:
            continue
        r = recipes["mine_" + res]
        share = power_share(mine, r, bid)
        out = r["peak_output_kg_per_day"] * a * r["conversion"] * share
        print("%-8s %-12s %6.0f%% %11.1f %20.0f" % (bid, res, 100 * share, out, mine_kit_eur / (365 * out)))
print()
print("=== 1c. Smelter and factory (0.5.22): output per day and the chain from mined ore ===")
for tid in ("smelter", "factory"):
    t = facilities[tid]
    r = recipes[t["recipe"]]
    kit = t["kit"]["cost_eur"] + t["kit"]["mass_kg"] * LAUNCH
    print("%s: kit %s, %.0f kg/day of %s at full power, uses %.0f kg/day of %s (%.2f kg out per kg in), array %.0f MW at 1 AU." % (t["name"], money(kit), r["peak_output_kg_per_day"], r["output"],
          r["peak_output_kg_per_day"] / r["conversion"], r["input"], r["conversion"], t["supply"] if "supply" in t else t["power_supply_mw_at_1au"]))
sm, fa = recipes["smelt_metal_ore"], recipes["make_structural_parts"]
need_ore = fa["peak_output_kg_per_day"] / fa["conversion"] / sm["conversion"]
print("A factory at full power (%.0f kg/day of structural parts) needs %.0f kg/day of base metals, which a smelter makes from %.0f kg/day of ore; one mine (%.0f kg/day at full power on ore) feeds %.1f of such chains." % (
    fa["peak_output_kg_per_day"], fa["peak_output_kg_per_day"] / fa["conversion"], need_ore, recipes["mine_metal_ore"]["peak_output_kg_per_day"], recipes["mine_metal_ore"]["peak_output_kg_per_day"] / need_ore))
sp = resources["structural_parts"]["price_eur_per_kg"]
chain_kits = facilities["mine"]["kit"]["cost_eur"] + facilities["smelter"]["kit"]["cost_eur"] + facilities["factory"]["kit"]["cost_eur"] + (facilities["mine"]["kit"]["mass_kg"] + facilities["smelter"]["kit"]["mass_kg"] + facilities["factory"]["kit"]["mass_kg"]) * LAUNCH
print("Structural parts are worth %.0f EUR/kg at an orbital yard (the yard buys them back at that price); the chain of mine, smelter and factory costs %s in kits and makes %.0f kg/day = %s/day at Earth-like power: pay-back %.0f days before hauling." % (
    sp, money(chain_kits), fa["peak_output_kg_per_day"], money(fa["peak_output_kg_per_day"] * sp), chain_kits / (fa["peak_output_kg_per_day"] * sp)))
print()
print("=== 2. Default ship: price and pay-back by cargo ===")
price, dry_kg = ship_price(design)
prop_kg = sum(s["propellant_kg"] for s in design["stages"])
fill = prop_kg * PROPELLANT_ORBIT
payload = design["payload_kg"]
print("Ship price (without propellant): %s (design file says %s); structure %.0f kg; propellant %.0f kg = %s per fill-up in orbit (%s on the ground)." % (
    money(price), money(design.get("price_eur", 0)), dry_kg, prop_kg, money(fill), money(prop_kg * PROPELLANT_GROUND)))
print("Payload %.0f kg. One full one-way trip costs the fill-up; the ship pays itself back after N trips of payload value V:" % payload)
print("%-18s %12s %14s %12s" % ("cargo", "EUR/kg", "value/trip", "trips to pay ship"))
for rid in ("electronics", "structural_parts"):
    v = resources[rid]["price_eur_per_kg"]
    gain = payload * v - fill
    print("%-18s %12.0f %14s %12s" % (rid, v, money(payload * v), ("%.1f" % ((price) / gain)) if gain > 0 else "never (fill-up costs more than the cargo)"))
print("Goods without a market price (water, rock, ore, carbon, volatiles, base metals) have value 0 until E8 (selling) exists: that is why a price from delta-v is needed.")

print()
print("=== 3. Reading the numbers ===")
print("- The plant pays back in months at Earth-like power and in years at Mars and Ceres (low power and low water). Before E7 adds mines, check that this order (Earth quick, far bodies slow) is what you want.")
print("- A one-way trip that uses the whole tank of the default ship (the most it can burn) costs %s of propellant; the best cargo it carries is worth %s. Transport at orbit prices does not pay for itself: propellant made on site (cheap at a plant, 200 EUR/kg on the ground) and a price from delta-v are what make hauling worth doing." % (money(fill), money(payload * max(r["price_eur_per_kg"] or 0 for r in resources.values()))))
