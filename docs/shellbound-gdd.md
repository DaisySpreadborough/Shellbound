# Shellbound: Game Design Document

> Converted from `shellbound-gdd.docx` (the original). Edit the original if they disagree.

*Game Design Document \| Working concept and two-week prototype brief*

A lonely, meditative first-person driving game about keeping one car
alive across an abandoned shell world, finding the tower that can reach
beyond its roof, and getting back to the people waiting for you.

# 1. Game at a glance

| **Element**           | **Current direction**                                                                                                           |
|-----------------------|---------------------------------------------------------------------------------------------------------------------------------|
| Genre                 | Atmospheric driving survival and exploration                                                                                    |
| Player fantasy        | Be alone on a vast, strange world, relying on a practical car to make one more leg of the journey home.                         |
| Primary objective     | Reach the one ascendable tower, climb its exterior spiral, and use the car's transponder to call an off-world pickup.           |
| Moment-to-moment play | Real-time first-person driving, route choice, off-road detours, remote scavenging, and vehicle maintenance.                     |
| Tone                  | Lonely, patient, uncanny, and quietly hopeful.                                                                                  |
| Production target     | A game concept intended for a couple of weeks of development on the creator's computer; prototype scope is intentionally small. |

# 2. High concept and premise

The player is stranded beneath the roof of a sealed shell world. Outside
communication is blocked. Their only working vehicle carries a
transponder capable of calling an off-world ship, but the signal can
only escape from a tower that reaches through the roof. The player must
travel between oxygen-safe shelter buildings, keep the car running,
identify a tower that can be climbed, and reach its summit.

The player's personal reason to leave is simple and emotional: they want
to return to their loved ones. The world's original purpose is more
banal. The planet was a warehouse for a shipping company, the roof
concealed the goods, and the towers were vacuum chambers that moved
ships to and from the surface without atmospheric resistance. The game
should let players infer this through physical evidence rather than
explain it through intact electronic logs.

# 3. Design pillars

- **The car is home and lifeline.** The player has one vehicle. Its
  cabin protects them; its fuel, tires, and condition determine how far
  they can go.

- **Travel invites looking.** Long quiet drives and clear vistas give
  the player time to observe. The world should reward attention without
  constantly demanding action.

- **Exploration has a cost.** Useful fuel, food, and parts sit away from
  the road. Detours are tempting, legible choices with real vehicle and
  fuel costs.

- **The world is strange before it is understood.** Scale, roof
  phenomena, empty roads, and industrial remains create mystery.
  Environmental clues gradually reveal the warehouse and vacuum-tower
  purpose.

- **Failure comes from the journey.** Road damage, terrain, fuel, and
  wear are the main pressures. Hostile threats are rare; the mostly safe
  road is also mostly lifeless.

# 4. Core gameplay loop

1.  At a shelter, review the map, car condition, available supplies, and
    known route options.

2.  Choose a road branch and decide which parts and provisions to carry
    or install.

3.  Drive in first person, reading terrain and weather. Use the drone
    view when a short third-person look is worth its fuel cost.

4.  Leave the road where necessary to cross damaged sections or reach
    useful sites. The player stays inside the sealed vehicle and uses
    the robot arm through the airlock to collect goods and make repairs.

5.  Manage fuel and wear. Use the robot arm to recover the car from
    difficult terrain when needed, accepting a substantial fuel cost.

6.  Reach a shelter, eat, repair, swap parts, and plan the next
    expedition toward a viable tower.

7.  On the final leg, drive the tower's exterior spiral and handle its
    hazards. Reach the top and transmit the pickup call.

Fuel should make the player plan and pay attention, while leaving a
usable margin for exploration. The intended rule is: the known critical
route is feasible in a reasonably maintained car; optional detours spend
that safety margin. Running completely out of fuel is game over, so
route readability and fair fuel estimates are essential.

# 5. Player interaction and controls

## Driving

Driving is normally first person from inside the cabin. Handling should
feel grounded and weighty without aiming for full simulation. The player
reads the road, chooses speed and line, and responds to traction changes
from ice, heat, rough terrain, and damaged surfaces. The drone can
provide a limited third-person view at a small fuel cost, primarily for
scouting or judging tight maneuvers.

## Outside interaction

The player cannot freely exit the vehicle in the wilderness. They can
leave only in shelter rooms with safe oxygen levels. Outside, the car's
robot arm reaches the vehicle for repairs and manipulates salvage
through an airlock. This keeps the player physically protected while
preserving hands-on decisions about what to retrieve, repair, or carry.

## Scavenging and repair

The player finds fuel, food, and spare parts at sites off the road.
Vehicle tools are carried onboard; repair actions are performed by the
robot arm. Keep the prototype interaction direct and readable: identify
a damaged component, select an available repair or replacement, and see
the car's status change.

# 6. Vehicle and survival systems

| **System**              | **Role in play**                                                                                                                | **Design intent**                                                                                      |
|-------------------------|---------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------|
| Fuel                    | Primary expedition constraint; powers driving, drone charging, and costly arm recovery.                                         | A large concern, with enough route margin that exploration remains appealing. Empty tank ends the run. |
| Vehicle wear and damage | Accumulates through rough roads, bad traction, hazards, and recovery.                                                           | Visible, understandable consequences. Avoid hidden degradation that makes failure feel arbitrary.      |
| Tires                   | Important swappable part affecting grip and rough-terrain capability.                                                           | Make tire choice matter across ice, heat, and off-road detours.                                        |
| Food                    | A modest survival resource consumed over time or at shelter stops.                                                              | Adds expedition planning without competing with fuel as the main pressure.                             |
| Water and temperature   | Handled by the sealed vehicle. Environmental heat and ice affect driving and machinery rather than personal hydration/exposure. | Keep the survival layer vehicle-centered.                                                              |
| Cargo                   | Stores collected resources and parts.                                                                                           | Capacity matters relatively little; do not make inventory packing the main challenge.                  |
| Parts                   | Found upgrades are swapped onto the single vehicle.                                                                             | Favor a small set of consequential choices over a large crafting tree.                                 |

Candidate part categories for the prototype: tires, fuel-efficiency
component, and a durability or recovery component. These are suggestions
to keep the initial build focused, not a fixed final list.

# 7. World, map, and expedition structure

The long-term vision is a procedurally generated small planet, described
as roughly Mercury-sized. The map is spherical and planetary in scale.
Nearby terrain and roads are generated at driving detail; distant
regions are represented coarsely so the player can see a vast horizon
without simulating the entire planet at full resolution.

The player progresses through branching roads between shelter buildings
and landmarks. The intended travel time between relevant buildings is
roughly five to six minutes, giving each leg room for observation, a
route decision, and potentially a detour. The road network offers
multiple paths toward several towers, but only one tower provides the
finish. Near enough to a tower, its exterior spiral should be visible so
the player can make an informed judgment about whether it appears
ascendable.

For the two-week build, treat the planetary scale as a world-generation
and presentation goal, not a requirement to author a complete planet of
bespoke content. A small playable region can demonstrate the generated
horizon, branching route, shelter rhythm, one detour site, and one tower
approach.

## Shelters

Shelters are oxygen-safe buildings where the player can exit the car.
They serve as rest and service points: eat, repair, change parts,
inspect maps, and absorb environmental clues. Shelters should feel quiet
and temporary, not like a bustling hub.

## Roads and detours

The road is mostly safe but sparse. Missing or damaged sections
sometimes force a detour. Other detours lead to resources just far
enough off-road to make exploration necessary. Terrain should
communicate likely cost through shape, surface, and sightlines before
the player commits.

# 8. Towers and ending

Towers are landmarks and possible routes out. Their scale and roof
interaction should make them feel oppressive and mysterious. The player
can approach multiple towers, but only one is climbable enough to reach
the pickup signal point. The final ascent is a driving challenge: a
large spiral road around the tower's exterior with hazards that test
preparation, tire choice, traction, and vehicle condition.

At the summit, the car's transponder can finally transmit beyond the
shell. The emotional endpoint is a chance to return to loved ones. The
exact final scene and whether the pickup is shown directly remain open
choices.

# 9. Story and environmental clues

The player should piece together the shell world almost entirely through
environmental clues. Electronic systems and records have decayed.
Storytelling therefore lives in architecture, labels, cargo markings,
roads, loading infrastructure, tower machinery, abandoned goods, and the
way facilities connect.

| **Early impression**                               | **Possible physical clue**                                                                  | **Later inference**                                                                   |
|----------------------------------------------------|---------------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------|
| The roof is a cosmic barrier or prison.            | Repeated structural ribs, seams, maintenance access, and sections that resemble a covering. | The roof was built infrastructure, intended to conceal what lay below.                |
| The towers may be religious or planetary supports. | Docking geometry, vacuum-rated doors, cargo lift mechanisms, ship-scale clearances.         | They are ship transfer chambers, not symbolic monuments.                              |
| The world seems built for a lost civilization.     | Standardized containers, repetitive warehouse bays, company marks, inventory codes.         | The planet functioned as a commercial storage site.                                   |
| The player is alone in a dead world.               | Roads and facilities designed for traffic far larger than the player's car.                 | The world was abandoned after its purpose ended; the emptiness is industrial residue. |

# 10. Art and sound direction

Guiding art style: surreal and atmospheric. Keep the car, gauges, tires,
supplies, and damage tactile and readable. Let the surrounding world
become uncanny through scale, perspective, weather, light, and the
roof's presence.

- Distant towers emerge through haze and seem too large for the
  landscape around them.

- The shell roof is glimpsed rather than constantly explained: a curved
  dark arc, faint grid, reflected glow, or moving shadow.

- Use broad empty spaces, sparse road signs, abandoned cargo facilities,
  and long sightlines to support quiet observation.

- Weather such as ice, heat shimmer, fog, and unusual precipitation
  changes visibility and handling. Surreal phenomena should remain
  legible enough for the player to make driving decisions.

- Sound stays restrained: engine, tires, wind, rain, creaks, mechanical
  arm movements, and occasional transponder noise. Avoid filling quiet
  travel with constant music or chatter.

# 11. Threats and tension

Threats should be few and far between. The baseline road is safe and
mostly lifeless. Tension comes from the player's uncertainty about fuel,
the state of the vehicle, whether a detour is worth it, and how to cross
broken terrain. Rare hazards can punctuate the journey, but should not
turn the experience into combat or constant pursuit.

# 12. Two-week prototype recommendation

The prototype should prove the feel of driving, route choice, and fuel
tension before attempting a complete planetary generator or full
campaign.

- One compact procedurally assembled region with a visible distant
  horizon and coarse landmarks.

- Two or three branching road legs, one oxygen-safe shelter, and one
  resource detour.

- One drivable car with first-person view, basic grounded handling,
  fuel, damage, tire condition, and a drone camera that consumes fuel.

- A robot arm interaction for one repair and one salvage pickup;
  implement recovery as a clear high-cost action if time allows.

- One environmental clue chain that implies warehouse logistics and
  tower function without written exposition.

- One tower approach and a short exterior spiral segment to test the
  finale's driving hazards.

- A simple game-over state for empty fuel and a clear shelter-to-shelter
  completion loop.

Defer a complete Mercury-scale traversal, many unique regions, extensive
part inventories, complex survival meters, combat, large cast, and
detailed authored lore. These are outside the smallest build that can
validate the concept.

# 13. Open decisions for later

- Exact camera and vehicle control scheme, including how often the drone
  view is available.

- How fuel is measured, how much reserve typical routes provide, and how
  the game communicates route estimates.

- Whether empty fuel always ends the run or a rare rescue/recovery
  option exists. Current direction: game over.

- How much food affects the player and whether it is consumed by time,
  distance, or shelter interval.

- How towers are revealed and how players distinguish the viable finish
  tower from others at a distance.

- Whether the ending shows the ship and reunion or ends at the
  successful signal.

- Final game length, planet traversal rules, and how procedural layouts
  preserve fair routes and authored pacing.

# 14. One-sentence pitch

Cross a silent, roofed-over planet in the only car you have, scavenging
just far enough off the road to keep it running, and climb the one tower
that can call you home.
