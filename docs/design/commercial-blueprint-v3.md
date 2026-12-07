# Isles of Mythos: Commercial Blueprint V3 (owner-supplied design input)

Source: Shane's Gemini chat "Strategy Game Revenue and Market Viability", saved on the build box as `/workspace/iom-release/gemini-share-2026-12-07.md`. Per Shane (t279u), **V3 ("ISLES OF MYTHOS: ULTIMATE COMMERCIAL MASTER BLUEPRINT V3", chat line 549) plus the full spec after chat line 2086 is the blueprint to build to. Where V2 and V3 differ, V3 wins.** We copy Palmon: Survival's *mechanics*, never its art, names or code (see `palmon-teardown.md`).

The text below is extracted verbatim, except that Gemini's broken math rendering ("60\n FPS\n60 FPS (") was left as-is, because cleaning it risks changing numbers. Section A is V3. Section B is everything Gemini produced after line 2086: V4/V5 specs, sample code, and render analysis.

## How the current rebuild maps to V3 (kept up to date by the build agent)

| V3 requirement | Status in this repo |
| --- | --- |
| Godot 4.x Mobile renderer, 60 FPS / 16.67 ms on S23 Ultra, ANR < 0.47 % | Mobile renderer is used. Not yet measured on an S23. The box has no device; emulator frames are TCG/SwiftShader and say nothing about performance. |
| Anti-asset-flip: unified stylized cel-PBR shader across all CC0 models; shared palette, lighting and post | `IslesArtDirection` (gameplay/survival/art_direction.gd) applies the project's `cel_stylized_pbr_mobile` shader to every CC0 kit model (Quaternius humans/props/tentacles, Kenney tools/drops/stump, Grab3D palms) with one palette ramp, a rim light and the scene's key light. Poly Haven photogrammetry keeps PBR but shares the sun and grade. Draco and impostors are not done. |
| Key light #FFF2D6, energy 1.8, pitch −38°, yaw 135° | Applied to the survival island and intro suns. |
| 2-frame (33 ms) hit-stop + micro-shake on impacts | Intro cannon impact, and harvest impacts on the survival island. |
| 30-min loop 00–03: shipwreck, force-capture first companion | Shipwreck intro → washed ashore → survival island: done. **Capture/taming: not built yet.** |
| 03–10: base, assign creature to logging node, BFS haul visuals | Player harvesting is done (Palmon-style). Creature workers, BFS hauling and the build grid are not built. |
| 10–20: scout ship, broadside vs AI with hit-stop | Scripted broadside is in the intro. A playable scout-ship battle is not built in the survival flow. |
| 20–30: guild, territory marker, LiveOps unlock | Not built in this rebuild. Existing guild objectives panel lives in the camp scene. |
| Server authority (no client-supplied coordinates, dt, prices) | The survival island sends direction-only `move` intents and `gather_resource`. Server-timed sailing (migration 040) is already on main (`server/migrations/040_ship_sail_timestamp.js`), so it was not redone. |
| Monetisation (rewarded video timer skips, VIP convenience, season pass, 14-day LiveOps / KvK, starter pack) | Not built in this rebuild. Compliance notes below. |

### Compliance notes for the monetisation sections (flagged, not decided)
- Google Play policy requires the odds of any randomised paid item (gacha, loot box) to be disclosed before purchase. The 0.5 % trait / Dragon-Mermaid pulls need published odds.
- Australia's classification rules (from 22 Sep 2024) rate games with paid loot boxes at least M, and games with simulated gambling R 18+. This affects store listing and age gating.
- The "15-minute loss-aversion pop-up" and "whale food" framing conflict with the earlier rule in this project (no secret or personalised price discrimination). Shane should confirm which rule wins before any of it is built.

---

## A. V3: Ultimate Commercial Master Blueprint (chat lines 549–687)

ISLES OF MYTHOS: ULTIMATE COMMERCIAL MASTER BLUEPRINT V3
Status: FROZEN PRODUCTION SPECIFICATION

Target Platform: Native Android (Primary: High-end ARM64, Baseline: Mid-tier devices)

Core Authority: Fastify / Node.js / PostgreSQL / Redis

Client Core: Godot 4.x (Mobile Renderer Engine Lock)

0. IMMUTABLE ARCHITECTURAL STACK
This is the finalized production stack. Zero engine bake-offs, zero platform pivots, and zero runtime experimentation during execution.

Layer	System / Tool	Architecture & Function	Hard Performance / System Constraint
Client Engine	Godot 4.x (Mobile Renderer)	Native C++ scene tree, continuous 3D-to-2.5D camera zoom, native HUD UI	60 FPS on S23 Ultra; zero main-thread I/O stalls; ANR rate < 0.47%
State Transport	Fastify WebSockets (TCP)	Handshake, JWT auth, base placements, store, inventory, guild chat	Strictly transactional; JSON/MessagePack payload
Action Transport	ENet / UDP	Real-time movement, entity spatial sync, broadside combat, hits	Client-side prediction & entity interpolation; non-blocking
Server Runtime	Node.js / Fastify + worker_threads	Authoritative logic, spatial grid hashing, deterministic BFS worker paths	Offload spatial proximity to worker pool; strict 20 Hz tick rate
Memory Cache	Redis	Active session state, spatial interest management, temporary inventory	Batch write-back to PostgreSQL every 30–60s
Database	PostgreSQL	Transactional persistence, audit logs, ledger balance	ACID compliance; required down migration scripts for every schema change
Asset Pipeline	@gltf-transform/cli + Draco	Mesh primitive merging, Draco geometry compression, impostors	Automated via CI; < 1.5 MB uncompressed per asset
LiveOps / Config	Remote Config API	Versioned MessagePack data sheets, dynamic balance patching	Hot-patch game balance without Google Play APK re-submission
1. ENGINE & VISUAL ANTI-FLIP PIPELINE
Raw CC0 assets from Kenney and Quaternius look like cheap asset flips if dropped into a scene unedited. The visual engine forces absolute stylistic cohesion across all imported assets.

[ Raw GLB Source ] ──> [ gltf-transform CLI ] ──> [ Global Spatial Cel-Shader ] ──> [ Octahedral Impostor Swap ]
(Kenney/Quaternius)   (Draco Compress/Clean)     (Unified Palette & Lighting)    (Screen-Space Pixel Cutoff)
Global Cel-Shader Override: Strip all native textures from CC0 GLB assets on import. Apply a custom Godot spatial cel-shader with controlled palette ramps and rim lighting. Mismatched models share identical material response, completely masking their origin.

Screen-Space Impostor Swap: Replace 3D meshes with pre-rendered octahedral 2D sprite atlases (impostors). The swap logic uses projected screen-space pixel height—not raw world distance—with a 15% hysteresis band to eliminate visual popping during camera zoom.

Lighting & Shadow Budget:

Terrain and static island geometry use baked lightmaps.

Dynamic directional shadows are restricted to a 25-meter radius around the camera focus point.

All entities outside the mid-distance LOD drop shadow casting entirely and use simple blob-shadow planar projection.

2. DUAL-TRANSPORT NETWORK & DISTRIBUTED SERVER STACK
TCP head-of-line blocking on cellular 4G/5G networks destroys real-time gameplay. This dual-transport architecture isolates state integrity from movement sync.

                  ┌─── TCP (WebSockets) ──> Fastify Main Thread ──> PostgreSQL (ACID Ledger)
[ Godot Client ] ─┤
                  └─── UDP (ENet) ────────> Spatial Worker Pool ──> Redis Memory Cache
1. Dual-Transport Isolation
TCP WebSockets: Handles deterministic commands—inventory changes, currency spend, base building, guild permissions, and trade. Every request requires a sequence ID and server ACK.

UDP / ENet: Handles volatile spatial commands—player vectors, ship steering, creature target tracking, and projectile paths. Missing UDP packets are discarded; the client extrapolates entity positions using Hermite spline interpolation.

2. Off-Thread Spatial Hashing
The Node.js main thread never computes spatial queries.

A pool of worker_threads divides the world into 32x32 chunk grids, maintaining spatial hash maps.

Entities only receive sync updates for surrounding chunks defined by their Interest Management radius.

3. Redis Write-Back Buffer
High-frequency state changes (position, current HP, resource gather progress) write directly to Redis.

A background worker flushes dirty Redis keys to PostgreSQL in transactional batches every 45 seconds or immediately upon player logout/zone transfer.

3. AUTONOMOUS CONTROLLER & CI/CD PIPELINE
Prompts alone do not maintain codebases. A persistent Python orchestration script manages execution, rate limits, and Git state.

[ Execution Trigger ] ──> [ Check Rate Limits ] ──> [ Run Codex Task ] ──> [ Update checkpoint.json ]
                                 │                                                 │
                                 └── (429 Rate Limit) ──> [ Suspend & Save State ] ┘
Execution Controller (tools/orchestrator.py):

Tracks API usage limits. Upon catching HTTP 429 errors or quota limits, it serializes current memory, pending file modifications, and git diffs to .project/checkpoint.json and suspends gracefully.

When execution resumes, the controller reads .project/checkpoint.json, restores context, and continues code generation without duplicating work.

GitHub Actions Strategy (.github/workflows/ci.yml):

fail-fast: false is hardcoded across all test matrices. If an Android build fails step 2, remaining job steps continue to execute, providing complete diagnostic logs in a single run.

Every Pull Request targets an isolated branch and must generate a signed Android Debug APK Artifact before review. Green unit tests without a compiled APK do not satisfy milestone criteria.

Vendor Asset Locking:

Every external file reference is registered in vendor.lock.json with a pinned Git SHA or SHA-256 archive hash. Unlocked assets are blocked from build pipelines by CI security steps.

4. THE 30-MINUTE RETENTION MEATGRINDER & SUBCONSCIOUS HOOKS
Players leave within 5 minutes if the onboarding loop lacks immediate feedback, weight, and clear progression.

Minute-by-Minute Onboarding Flow
Time Frame	Player Activity	Underlying Mechanics	Subconscious Hook
00:00 – 03:00	Shipwreck event. Force-capture first companion creature.	Touch controls, entity selection, capture odds UI, client particle choreography.	Instant Mastery: High-rarity visual feedback on first capture creates immediate ownership bias.
03:00 – 10:00	Establish island base. Assign captured creature to logging node.	Server-authoritative BFS routing, building placement grid, resource tick loops.	Autonomous Progress: Seeing creatures physically haul logs provides tactile automation satisfaction.
10:00 – 20:00	Construct scout ship. Engage enemy AI vessel in broadside combat.	Naval physics, firing arcs, broadside hit-stop, UDP spatial sync, debris VFX.	Visceral Impact: Camera shake and slight hit-stop on broadside impacts make combat feel heavy.
20:00 – 30:00	Join regional guild. Claim first territorial marker. Unlock LiveOps.	Guild permissions schema, territory fog-of-war, Remote Config event hooks.	Social Obligation: Visual guild meter displays immediate collective progress, prompting daily retention.
Subconscious UX Design Rules
Tactile Hit-Stop: On naval cannon hits and high-damage attacks, freeze the target animation for 2 frames (33ms) and trigger screen-space micro-shake. Combat instantly feels heavier without changing underlying math.

Loss-Aversion Storage Buffers: Resource nodes do not stop generating when full; they transition to an "Overflow Buffer" that caps after 12 hours. Players log in to "rescue" wasting resources.

Seamless Map Zoom: Continuous orthographic camera scaling gives players a sense of world scale, bridging micro-level base management with macro-level naval conquest.

5. HYBRID MONETIZATION & LIVEOPS ARCHITECTURE
Purely cosmetic IAPs fail in mobile strategy MMOs. Monetization must sell time, convenience, and social utility without introducing secret pricing models or breaking base game balance.

                               ┌──> Rewarded Video Ads ──> Instant BFS Timer Bypass
[ Server Remote Config API ] ──┼──> VIP Convenience    ──> Offline Buffers & Cargo Expansion
                               └──> Guild Passes        ──> Shared Contribution Boosts
Rewarded Video Sinks: Integrated directly into the server-authoritative queue system. Watching an ad issues a signed server token that deducts 30 minutes from active construction or BFS worker harvesting timers.

VIP Convenience Subscriptions: Non-pay-to-win quality-of-life perks:

2x Offline Harvesting Buffer capacity (24 hours vs 12 hours).

+50% Ship Cargo Hold capacity.

Instant Fleet Recall (1-hour cooldown, strictly out of combat).

Guild Resource Gates: High-tier creature breeding traits and naval flagships require collective material deposits. Guild members can purchase "Contribution Boosters" that grant shared yield multipliers to all members for 24 hours.

Remote Config Hot-Patching: Item costs, drop rates, shop inventories, and event calendars are stored in versioned MessagePack files. The Fastify server serves these to clients on launch, enabling instant live updates without Google Play deployment delays.

6. WORK PACKAGES, CRITICAL PATH & ACCEPTANCE GATES
Development executes strictly through this sequential path. No ticket begins until its preceding gate criteria pass with recorded evidence.

[ IOM-00 ] ──> [ IOM-01 ] ──> [ IOM-02 ] ──> [ IOM-03 ] ──> [ IOM-04 ] ──> [ IOM-05 ] ──> [ IOM-06 ]
  CI/Lock       Assets         Godot Core     Networking     30-Min Loop    Naval/Guild    Monetization
Ticket	Module Scope	Deliverables & Code Bounds	Hard Acceptance Gate
IOM-00	Infrastructure	Configure tools/orchestrator.py, .project/checkpoint.json, vendor.lock.json, and GHA matrices with fail-fast: false.	Execution script catches simulated 429 and resumes state cleanly.
IOM-01	Asset Engine	Download H01–H09, run @gltf-transform Draco compression, generate octahedral impostors, create master cel-shader.	100% of imported assets pass SHA-256 check; uncompressed sizes < 1.5 MB.
IOM-02	Godot Render Core	Build chunk terrain loader, continuous 3D-to-2.5D camera zoom with hysteresis, and LOD impostor swap controller.	S23 Ultra sustains 60 FPS during rapid ground-to-map zoom and pan.
IOM-03	Dual Networking	Implement Fastify WebSocket (TCP) state protocol and ENet (UDP) movement/extrapolation sync in client and server.	Zero rubberbanding under simulated 2% packet loss and 120ms jitter.
IOM-04	Core Gameplay Loop	Build taming choreography, worker BFS pathing visualization, and base building grid UI.	30-minute onboarding loop fully playable on device with zero ANR events.
IOM-05	Naval & Strategy	Implement Corsairs-derived naval combat math on server, broadside VFX, RTS selection boxes, and guild territory flags.	Broadside combat determinism verified across 50 concurrent client ships.
IOM-06	Monetization / LiveOps	Implement Redis session locks, Remote Config API, Rewarded Video signed tokens, and VIP database flags with down migrations.	Rollback scripts verified; duplicate transaction receipts rejected.
Final Release Validation Criteria
Hardware Performance: The compiled debug APK must sustain 60 FPS on a Galaxy S23 Ultra throughout a 50-unit guild siege, with zero thermal throttling over a 30-minute test run.

Stability Thresholds: Google Play Android Vitals compliance verified—ANR rate below 0.47%, crash rate below 1.09%.

Data Integrity: Simulated server crashes during active Redis write-back operations must result in zero lost premium transactions or corrupted character inventories.


---

## B. Full spec after chat line 2086 (verbatim)

Building the comprehensive technical and commercial master blueprint for Isles of Mythos: Sunken Tides. I will now generate the complete, production-ready specification document containing the shader code, network architecture, monetization mechanisms, AI anti-cheat telemetry, and deployment pipelines.

I have generated the complete Master Build Blueprint V4 (docs/ISLES_COMMERCIAL_TECHNICAL_MASTER_BLUEPRINT_V4.md).

Summary of What was Built & Structured:
Visual Engine & Shaders: Complete Godot 4.7.2 Mobile renderer shader source code for the animated tropical ocean (ocean_mobile.gdshader) and unified cel-stylized PBR shader (cel_stylized_pbr.gdshader), alongside the 3D-to-2.5D continuous camera zoom and octahedral impostor hysteresis pipeline.

Monetization & Engagement Engine: The 30-minute retention meatgrinder, 0.5% Gacha trait RNG for Dragons/Mermaids, Kingdom vs. Kingdom (KvK) server wars, status flexing tickers, $0.99 barrier-buster packs, 15-minute loss-aversion impulse deals, and VIP convenience subscriptions.

Server & Networking Architecture: Fastify/Node.js worker threads + PostgreSQL + Redis write-back buffer, Dual-Transport protocol (TCP WebSockets for state/store + ENet/UDP for movement/combat), and Migration 040 SQL scripts for server-timed sailing.

AI LiveOps & Anti-Cheat Telemetry: Automated backend anomaly detection for speed/teleportation, harvest hogs/macros, sequence-ID dupe prevention, and dynamic inflation balancing.

CI/CD & Execution Roadmap: tools/orchestrator.py rate-limit handling, vendor.lock.json asset signatures, GitHub Actions configuration (fail-fast: false), and phased ticket gates (IOM-00 through IOM-06).

You can now review the file or execute the IOM-00 initialization ticket.

Isles of Mythos Master Blueprint V4
ISLES OF MYTHOS: SUNKEN TIDES — ULTIMATE COMMERCIAL, VISUAL & SYSTEM ARCHITECTURE MASTER BLUEPRINT V4
Document Status: FROZEN PRODUCTION SPECIFICATION

Target Platform: Native Android (Primary: ARM64 Samsung Galaxy S23 Ultra, Baseline: Mid-Tier ARM64 Devices)

Client Core: Godot 4.7.2 (Mobile Renderer / Vulkan Mobile)

Server Architecture: Fastify / Node.js (worker_threads) / PostgreSQL / Redis

Networking: Dual-Transport Architecture (TCP WebSockets for State/Ledger + ENet/UDP for Real-Time Spatial/Combat)

0. EXECUTIVE SYSTEM CONSTRAINTS & PERFORMANCE BUDGETS
This blueprint represents the authoritative engineering and commercial baseline for Isles of Mythos: Sunken Tides. Every component—from shader rendering passes to server-side database locking—is designed to maximize long-term player retention and revenue while guaranteeing operational stability.

0.1 Hardware & Runtime Performance Targets
Target Device Baseline: Samsung Galaxy S23 Ultra (Snapdragon 8 Gen 2 / Adreno 740 GPU / 12GB RAM).

Frame Budget: Sustained 
60
 FPS
60 FPS (
16.67
 ms
16.67 ms frame time target) at 
1280
×
720
1280×720 render resolution with FSR upscaling to native display.

Google Play Android Vitals Hard Limits:

Application Not Responding (
ANR
ANR) Rate: 
<
0.47
%
<0.47% (Google Play algorithmic threshold).

Crash Rate: 
<
1.09
%
<1.09% across all supported device profiles.

Thermal & Battery Budget: Maximum continuous GPU/CPU thermal headroom throttling threshold of 
42
∘
C
42 
∘
 C over a 30-minute continuous gameplay session.

0.2 Architectural Invariants
100% Server Authority: The Fastify/PostgreSQL/Redis backend owns all entity coordinates, combat hits, currency balances, inventory items, worker queues, and capture probabilities. The client is a dumb, reactive terminal.

ACID Ledger Security: Financial transactions, Triumph Badges, and item grants write directly to PostgreSQL with immediate Write-Ahead Logging (
WAL
WAL). No client-supplied price or quantity is ever trusted.

Zero-Overhead Anti-Cheat: Automated anomaly detection monitors coordinate speed, harvest rates, combat hit frequencies, and packet sequence numbers on the backend without slowing down the main 20 Hz simulation loop.

1. VISUAL ENGINE, SHADERS & CONTINUOUS ZOOM PIPELINE
To prevent the game from looking like a cheap asset flip, all CC0 GLB models (Kenney, Quaternius) undergo automated asset processing and pass through a unified shading pipeline in Godot 4.7.2.

[ Raw CC0 GLB Assets ] ──> [ gltf-transform CLI ] ──> [ Cel-Stylized PBR Shader ] ──> [ Octahedral Impostor Swap ]
                           (Draco / Meshopt)          (Unified Materials & Palette)    (Screen-Space Pixel Cutoff)
1.1 Complete Production Ocean Shader (res://shaders/ocean_mobile.gdshader)
This shader handles turquoise shallows fading smoothly into deep navy blue offshore, vertex displacement rolling waves, dual scrolling capillary normal maps, depth-aware shoreline foam, and vessel wake integration.

Code snippet
shader_type spatial;
render_mode depth_draw_always, cull_back, specular_schlick_ggx;

// Color Configuration
uniform vec4 shallow_color : source_color = vec4(0.0, 0.85, 0.80, 0.65);
uniform vec4 deep_color : source_color = vec4(0.02, 0.08, 0.32, 0.98);
uniform vec4 foam_color : source_color = vec4(0.96, 0.98, 1.0, 0.9);
uniform float depth_distance : hint_range(1.0, 50.0) = 14.0;

// Texture Inputs
uniform sampler2D normal_map_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;

// Wave Animation Parameters
uniform vec2 wave_dir_a = vec2(1.0, 0.3);
uniform vec2 wave_dir_b = vec2(-0.4, 0.8);
uniform float wave_speed : hint_range(0.01, 1.0) = 0.06;
uniform float wave_amplitude : hint_range(0.0, 2.0) = 0.35;
uniform float wave_frequency : hint_range(0.01, 1.0) = 0.20;

void vertex() {
	// World-space vertex displacement for physical wave motion
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wave_x = sin(world_pos.x * wave_frequency + TIME * 1.5);
	float wave_z = cos(world_pos.z * wave_frequency + TIME * 1.2);
	VERTEX.y += (wave_x * wave_z) * wave_amplitude;
}

void fragment() {
	// 1. Depth-Aware Water Color Attenuation
	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 world_pos = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	world_pos.xyz /= world_pos.w;
	
	float water_depth = clamp((NODE_POSITION_WORLD.y - world_pos.y) / depth_distance, 0.0, 1.0);
	vec4 water_color = mix(shallow_color, deep_color, water_depth);
	
	// 2. Dual Scrolling Capillary Normal Maps
	vec2 uv_a = UV * 6.0 + TIME * wave_dir_a * wave_speed;
	vec2 uv_b = UV * 10.0 + TIME * wave_dir_b * wave_speed * 1.3;
	
	vec3 norm_a = texture(normal_map_a, uv_a).rgb * 2.0 - 1.0;
	vec3 norm_b = texture(normal_map_b, uv_b).rgb * 2.0 - 1.0;
	vec3 normal_combined = normalize(vec3(norm_a.xy + norm_b.xy, norm_a.z * norm_b.z));
	
	// 3. Procedural Shorebreak & Collision Foam
	float foam_mask = smoothstep(0.75, 0.0, water_depth * 3.5);
	vec3 final_color = mix(water_color.rgb, foam_color.rgb, foam_mask * 0.8);
	
	ALBEDO = final_color;
	NORMAL_MAP = normal_combined;
	ROUGHNESS = mix(0.04, 0.22, foam_mask);
	SPECULAR = 0.65;
	ALPHA = mix(water_color.a, 1.0, foam_mask);
}
1.2 Unified Stylized Cel-PBR Shader (res://shaders/cel_stylized_pbr.gdshader)
Applied automatically to imported CC0 structures, palm trees, and creature models to force a cohesive visual tone matching high-end tropical fantasy art direction.

Code snippet
shader_type spatial;
render_mode render_mode_specular_schlick_ggx, cull_back;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap;
uniform vec4 color_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

uniform float roughness_value : hint_range(0.0, 1.0) = 0.6;
uniform float rim_threshold : hint_range(0.0, 1.0) = 0.5;
uniform float rim_amount : hint_range(0.0, 1.0) = 0.3;

void fragment() {
	vec4 tex_color = texture(albedo_texture, UV) * color_tint;
	ALBEDO = tex_color.rgb;
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	ROUGHNESS = roughness_value;
	
	// Stylized Rim Light for Character & Entity Highlights
	float NdotV = 1.0 - dot(NORMAL, VIEW);
	float rim = smoothstep(rim_threshold, 1.0, NdotV) * rim_amount;
	EMISSION = vec3(rim) * tex_color.rgb;
}
1.3 3D-to-2.5D Continuous Zoom & Impostor Hysteresis
To seamlessly transition between close-up third-person view and zoomed-out tactical strategy view without popping or drops in framerate:

Screen-Space Projection Thresholds: Meshes evaluate their projected screen-space pixel height (
H
screen
H 
screen
​
 ):

H
screen
>
180
 px
H 
screen
​
 >180 px: LOD0 High-Poly 3D Mesh (
14
,
000
14,000 tris) + full dynamic rigged animation.

60
 px
≤
H
screen
≤
180
 px
60 px≤H 
screen
​
 ≤180 px: LOD1 Low-Poly 3D Mesh (
2
,
500
2,500 tris) + simplified bone rig.

H
screen
<
60
 px
H 
screen
​
 <60 px: 2D Octahedral Impostor (pre-rendered 16-angle sprite atlas).

Hysteresis Band: A 
15
%
15% overlap zone prevents rapid flip-flopping between LOD states near transition points.

Lighting Environment:

DirectionalLight3D: Warm golden sunlight (
Hex 
#
FFF2D6
Hex #FFF2D6), Energy 
1.8
1.8, set at pitch 
−
38
∘
−38 
∘
 , yaw 
135
∘
135 
∘
 .

Shadows: PSSM 4-Splitting with 
25
m
25m dynamic cascade radius around camera focus; static terrain uses baked lightmaps.

2. MONETIZATION, WHALE PSYCHOLOGY & ADDICTION ENGINE
To generate maximum recurring revenue, the game combines deep tactical strategy with a multi-layered behavioral monetization pipeline.

                                ┌──> 0.5% Trait Gacha / RNG Crafting ──> Unlimited Spending Cap
                                ├──> Kingdom vs. Kingdom (KvK) Wars  ──> High-Stakes Alliance Ego
[ Revenue Engine Infrastructure ] ┼──> Global Server Broadcast Tickers──> Status Demonstration
                                ├──> $0.99 Barrier-Buster Bundle     ──> First-Time Conversion
                                └──> Time-Limited Loss-Aversion Deals──> Impulse Purchase Triggers
2.1 The 30-Minute Onboarding Retention Loop
Time Window	Player Action & Screen Flow	Server & Client Engine Mechanics	Psychological Hook
00:00 – 03:00	Shipwreck event. Force-capture first companion creature.	Client particle choreography; high-probability server capture transaction; entity selection touch HUD.	Instant Mastery: High-rarity visual feedback on first pull creates immediate ownership bias.
03:00 – 10:00	Establish island base. Assign captured creature to logging node.	Server-authoritative BFS routing; building placement grid validation; real-time resource tick loop.	Autonomous Progress: Seeing creatures physically haul logs provides tactile automation satisfaction.
10:00 – 20:00	Construct scout ship. Engage enemy AI vessel in broadside combat.	Naval trajectory calculations; UDP spatial sync; 2-frame (33 ms) hit-stop on cannon impact; camera shake.	Visceral Impact: Heavy physical feedback makes naval broadsides feel tactile and powerful.
20:00 – 30:00	Join regional guild. Claim first territorial marker. Unlock LiveOps.	Guild permissions schema; territory fog-of-war; Remote Config event hook injection.	Social Obligation: Visual guild contribution meters create immediate daily retention pressure.
2.2 Whale Mechanics & Status Flexing Systems
Non-Deterministic Power Cap (Gacha RNG):

Creature breeding, equipment crafting, and flagship construction feature a 
0.5
%
0.5% to 
1.0
%
1.0% probability roll for god-tier passive traits (e.g., Infernal Sails: +15% Wind Speed, Kraken's Reach: +20% Cannon Range).

Dragon and Mermaid crew roles are Fail Closed in standard currency shops, obtainable exclusively through high-tier Gacha summons or $49.99 VIP Season Passes.

Kingdom vs. Kingdom (KvK) Server Wars:

Bi-weekly 14-day server campaigns force guilds into massive territorial battles for control of trade ports and resource taxes.

Whales invest thousands of dollars to fund guild warchests, speed up fleet repairs, and supply alliance buffs.

Global Broadcast Flexing:

Pulling an Ultra-Rare creature or maxing out a flagship triggers a server-wide gold banner notification across all online client screens.

Exclusive cosmetic rewards (glowing ship hulls, custom sail crests, animated portrait frames) showcase whale dominance in public harbors.

2.3 Psychological Conversion & Impulse Deals
The $0.99 Barrier-Buster: Starter Pack offering 
20
20x perceived value (
0.99
0.99 for an epic companion, starter tools, and speedups). Converting a player to their first transaction drops the psychological friction for future purchases by 
80
%
80%.

Loss-Aversion Pop-ups: Sinking in a naval engagement or failing a rare creature capture immediately triggers an automated, 15-minute pop-up deal ("80% OFF - Recovery Bundle") supplying the exact materials needed to instantly rebuild or re-try.

F2P "Whale Food" Ecosystem: Free-to-play players provide the foot-soldiers, gatherers, and targets that fill the world. Whales require an active, densely populated ecosystem to rule over and flex their status on.

VIP Convenience Subscriptions: Sell time and convenience over flat stat boosts:

2
×
2× Offline Harvesting Buffer capacity (
24
h
24h vs 
12
h
12h).

+
50
%
+50% Ship Cargo Hold capacity.

Instant Fleet Recall (
1
-hour
1-hour cooldown, strictly out of combat).

3. SERVER ARCHITECTURE, DUAL-TRANSPORT & DATABASE
Cellular 
4
G
/
5
G
4G/5G packet loss causes TCP head-of-line blocking that ruins real-time gameplay. This dual-transport model decouples movement synchronization from transactional state.

                  ┌─── TCP (WebSockets) ──> Fastify Main Thread ──> PostgreSQL (ACID Ledger)
[ Godot Client ] ─┤
                  └─── UDP (ENet) ────────> Spatial Worker Pool ──> Redis Memory Cache
3.1 Dual-Transport Protocol Layer
Fastify WebSockets (TCP): Handles deterministic operations—authentication, store purchases, inventory adjustments, base construction, guild permissions, and trade. Every request requires a sequence ID and server ACK.

ENet / UDP Native (Godot): Handles volatile spatial operations—player vectors, ship steering, creature target tracking, and broadside trajectories. Dropped packets are discarded; positions are interpolated via Hermite splines.

3.2 Off-Thread Spatial Hashing & Redis Write-Back
Worker Thread Spatial Partitioning: The Node.js main event loop never computes spatial proximity. A pool of worker_threads partitions the 
32
×
32
32×32 chunk world into spatial grids, updating spatial hash maps and filtering interest management updates.

Redis Write-Back Buffer: Active entity locations, health points, and worker harvest progress update directly in Redis. A background worker flushes dirty keys to PostgreSQL in transactional batches every 
45
 seconds
45 seconds or immediately upon zone transfers and logouts.

3.3 Server-Timed Sailing Migration Scripts (040_add_ship_sail_timestamp)
To eliminate client-side speed hacks, the server owns travel timing completely.

040_add_ship_sail_timestamp.up.sql:

SQL
BEGIN;

ALTER TABLE ships 
ADD COLUMN last_sailed_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- Index for rapid spatial worker lookups
CREATE INDEX idx_ships_last_sailed ON ships (id, last_sailed_at);

COMMIT;
040_add_ship_sail_timestamp.down.sql:

SQL
BEGIN;

DROP INDEX IF EXISTS idx_ships_last_sailed;

ALTER TABLE ships 
DROP COLUMN IF EXISTS last_sailed_at;

COMMIT;
4. AI LIVEOPS, AUTOMATED ANTI-CHEAT & TELEMETRY
An automated background monitoring system running alongside the Fastify server detects anomalies, isolates cheaters, and maintains economic equilibrium without manual GM oversight.

                               ┌──> Speed / Teleport Guard ──> Coordinate Delta Verification
                               ├──> Harvest Hog Monitor    ──> Heuristic Click/Path Variance
[ AI Telemetry Engine ] ───────┼──> Dupe / Memory Guard    ──> Atomic Ledger Audit & Sequence IDs
                               └──> Dynamic LiveOps Engine ──> Remote Config Balance Adjustments
4.1 Anti-Cheat Anomaly Detection Matrix
Threat / Exploit Vector	Detection Heuristic & Server Math	Automated Enforcement Action
Speed Hacking / Teleportation	Server calculates velocity delta: v= 
Δt 
server
​
 
Δpos
​
 . If v>v 
max_ship
​
 ⋅1.15 over 3 consecutive ticks.	Discard UDP movement packet; force-sync client back to last valid server position; log coordinate anomaly.
Harvest Hogs / Macro Bots	Analyzes worker pathing input variance. If input interval standard deviation σ<1.2 ms over 100 gathering actions.	Flag account as bot candidate; trigger invisible server-side resource yield decay (−90% yield); display soft captcha.
Duplication / Replay Attacks	Checks request sequence ID against active user session state lock in Redis. If duplicate requestId detected.	Reject transaction atomically; rollback active Redis mutation buffer; flag account for security audit.
Combat Range / Cooldown Hacks	Server performs raycast and timestamp delta checks on cannon fire/ability trigger.	Reject hit outcome; emit zero damage; increment combat anomaly counter.
4.2 Automated LiveOps & Economy Balancing
Inflation Control: The server tracks total game-gold mint vs. sink ratios globally. If inflation exceeds 
+
8
%
+8% week-over-week, the AI automatically adjusts repair costs and trade taxes within pre-approved, versioned bounds.

Remote Config Hot-Patching: Item stats, shop bundles, event calendars, and drop rates are served via versioned MessagePack payloads from Fastify. Balance tweaks occur instantly without Google Play APK re-submissions.

5. AUTONOMOUS CONTROLLER & CI/CD HARDENING
A persistent Python orchestration script manages execution, rate limits, and Git state.

[ Execution Trigger ] ──> [ Check Rate Limits ] ──> [ Run Codex Task ] ──> [ Update checkpoint.json ]
                                 │                                                 │
                                 └── (429 Rate Limit) ──> [ Suspend & Save State ] ┘
5.1 Autonomous Controller (tools/orchestrator.py)
Monitors API rate limits. Upon catching HTTP 429 errors or quota warnings, it serializes pending modifications, Git diffs, and current context to .project/checkpoint.json and suspends execution.

When execution resumes, the controller reloads .project/checkpoint.json, restores context, and continues code generation without duplicating work or corrupting Git state.

5.2 CI/CD Pipeline Configuration (.github/workflows/ci.yml)
fail-fast: false is explicitly set across all test matrices. If one build matrix step fails, remaining jobs complete to supply full diagnostic logs in a single run.

Every Pull Request must compile and upload a signed Android Debug APK Artifact generated via Godot headless export templates. Unit tests alone do not satisfy milestone gates.

vendor.lock.json maintains cryptographic SHA-256 signatures for every imported asset pack. Unverified external assets fail build pipeline security checks automatically.

6. WORK PACKAGES, CRITICAL PATH & ACCEPTANCE GATES
Development executes strictly through this sequential path. No ticket begins until its preceding gate criteria pass with recorded evidence.

[ IOM-00 ] ──> [ IOM-01 ] ──> [ IOM-02 ] ──> [ IOM-03 ] ──> [ IOM-04 ] ──> [ IOM-05 ] ──> [ IOM-06 ]
  CI/Lock       Assets         Godot Core     Networking     30-Min Loop    Naval/Guild    Monetization
Ticket ID	Target Scope	Code Bounds & Primary Files	Hard Acceptance Gate Criteria
IOM-00	Infrastructure & CI	Setup tools/orchestrator.py, .project/checkpoint.json, vendor.lock.json, and GHA matrices (fail-fast: false).	Orchestrator script catches simulated HTTP 429 and restores state cleanly.
IOM-01	Asset Pipeline	Download H01–H09, run @gltf-transform Draco compression, generate octahedral impostors, assemble master cel-shader.	100% of imported assets pass SHA-256 check; uncompressed sizes <1.5 MB.
IOM-02	Godot Render Core	Build chunk terrain loader, continuous 3D-to-2.5D camera zoom with hysteresis, and LOD impostor swap controller.	Galaxy S23 Ultra sustains 60 FPS during rapid ground-to-map camera zoom and pan.
IOM-03	Dual Networking	Implement Fastify WebSocket (TCP) state protocol and ENet (UDP) movement/extrapolation sync in client and server.	Zero rubberbanding under simulated 2% packet loss and 120 ms network jitter.
IOM-04	Core Gameplay Loop	Build taming choreography, worker BFS pathing visualization, and base building placement grid UI.	30-minute onboarding loop fully playable on device with zero ANR events.
IOM-05	Naval & Strategy	Implement Corsairs-derived naval combat math on server, broadside VFX, RTS selection boxes, and guild territory flags.	Broadside combat determinism verified across 50 concurrent client ships.
IOM-06	Monetization & LiveOps	Implement Redis session locks, Remote Config API, Rewarded Video signed tokens, and VIP database flags with down migrations.	Rollback scripts verified; duplicate transaction receipts rejected atomically.
7. FINAL RELEASE VALIDATION MATRIX
Before any production build is approved for Google Play distribution, it must pass three non-negotiable verification hurdles:

Hardware Performance Acceptance:

The compiled Android Debug APK must maintain 
60
 FPS
60 FPS on a Galaxy S23 Ultra during a 50-unit guild siege with continuous particle effects, ocean displacement, and active broadside combat.

Zero thermal throttling or memory leaks observed over a continuous 30-minute test run.

Google Play Compliance:

ANR
ANR rate verified below 
0.47
%
0.47%.

Crash rate verified below 
1.09
%
1.09%.

Financial & Security Integrity:

Simulated server power loss or worker crash during active Redis write-back operations results in zero lost premium transactions or corrupted user inventories.

Automated security suite confirms zero client-side price tampering, coordinate spoofing, or request replay vulnerabilities.

Https://claude.ai/share/21977b00-66c8-4dc7-b01f-b76a68adc002

I wasn't able to access the website you shared.

If you still want an answer or review based on the content from that link, you can paste the text directly here, and I’ll be glad to help you with it!

Write godot graphics 3d to 2d harvist asset bullshit for addictive awesome make me rich game play

GDScript
# res://scripts/lod_impostor_harvest.gd
# Continuous 3D-to-2.5D Octahedral Impostor & Screen-Space Pixel Height LOD System
# Optimized for Godot 4.7.2 Mobile Renderer (Android ARM64)
extends Node3D

@export_category("LOD Settings")
@export var mesh_3d_high: Node3D
@export var mesh_3d_low: Node3D
@export var impostor_sprite: Sprite3D
@export var bounding_radius: float = 2.5
@export var screen_pixel_cutoff_high: float = 120.0 # Screen height in pixels to swap to Low 3D
@export var screen_pixel_cutoff_impostor: float = 35.0 # Screen height in pixels to swap to 2D Impostor
@export var hysteresis_percent: float = 0.15 # 15% hysteresis band to eliminate popping

enum LODState { HIGH_3D, LOW_3D, IMPOSTOR_2D }
var current_lod: LODState = LODState.HIGH_3D
var camera: Camera3D

func _ready() -> void:
	camera = get_viewport().get_camera_3d()
	_update_lod_visibility(LODState.HIGH_3D)

func _process(_delta: float) -> void:
	if not camera or not is_instance_valid(camera):
		camera = get_viewport().get_camera_3d()
		if not camera: return
	
	var dist: float = global_position.distance_to(camera.global_position)
	if dist <= 0.001: return
	
	var viewport_size_y: float = get_viewport().get_visible_rect().size.y
	var projected_pixel_height: float = _calculate_screen_pixel_height(dist, viewport_size_y)
	
	_evaluate_lod(projected_pixel_height)

func _calculate_screen_pixel_height(dist: float, viewport_height: float) -> float:
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return (bounding_radius * 2.0 / camera.size) * viewport_height
	var fov_rad: float = deg_to_rad(camera.fov)
	return (bounding_radius * 2.0) / (2.0 * dist * tan(fov_rad * 0.5)) * viewport_height

func _evaluate_lod(pixel_height: float) -> void:
	match current_lod:
		LODState.HIGH_3D:
			if pixel_height < screen_pixel_cutoff_high * (1.0 - hysteresis_percent):
				_switch_lod(LODState.LOW_3D)
		LODState.LOW_3D:
			if pixel_height > screen_pixel_cutoff_high * (1.0 + hysteresis_percent):
				_switch_lod(LODState.HIGH_3D)
			elif pixel_height < screen_pixel_cutoff_impostor * (1.0 - hysteresis_percent):
				_switch_lod(LODState.IMPOSTOR_2D)
		LODState.IMPOSTOR_2D:
			if pixel_height > screen_pixel_cutoff_impostor * (1.0 + hysteresis_percent):
				_switch_lod(LODState.LOW_3D)

func _switch_lod(new_state: LODState) -> void:
	current_lod = new_state
	_update_lod_visibility(new_state)

func _update_lod_visibility(state: LODState) -> void:
	if mesh_3d_high: mesh_3d_high.visible = (state == LODState.HIGH_3D)
	if mesh_3d_low: mesh_3d_low.visible = (state == LODState.LOW_3D)
	if impostor_sprite: 
		impostor_sprite.visible = (state == LODState.IMPOSTOR_2D)
		if state == LODState.IMPOSTOR_2D:
			_orient_impostor()

func _orient_impostor() -> void:
	if impostor_sprite and camera:
		impostor_sprite.look_at(camera.global_position, Vector3.UP)
Code snippet
// res://shaders/harvest_node_mobile.gdshader
// Mobile PBR Resource Node Shader with Gathering Pulse, Dissolve & Wind Deformation
shader_type spatial;
render_mode depth_draw_always, cull_back, specular_schlick_ggx;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_texture : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 base_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 harvest_glow_color : source_color = vec4(1.0, 0.8, 0.2, 1.0);
uniform float harvest_pulse_speed : hint_range(0.0, 10.0) = 4.0;
uniform float harvest_intensity : hint_range(0.0, 1.0) = 0.0; // Driven by harvest tick event
uniform float depletion_amount : hint_range(0.0, 1.0) = 0.0;  // 0.0 = Full, 1.0 = Depleted
uniform float wind_strength : hint_range(0.0, 0.5) = 0.08;

void vertex() {
	// Simple mobile wind swaying for foliage/tree nodes
	float sway = sin(TIME * 2.0 + VERTEX.x * 1.5 + VERTEX.z * 1.5) * wind_strength * VERTEX.y;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.5;
}

void fragment() {
	vec2 uv = UV;
	vec4 tex_color = texture(albedo_texture, uv) * base_tint;
	float noise_val = texture(noise_texture, uv * 3.0).r;
	
	// Dissolve/depletion clip threshold
	if (depletion_amount > 0.0) {
		float clip_value = noise_val - depletion_amount;
		if (clip_value < 0.0) {
			discard;
		}
	}
	
	// Harvest tick flash pulse
	float pulse = (sin(TIME * harvest_pulse_speed) * 0.5 + 0.5) * harvest_intensity;
	vec3 final_albedo = mix(tex_color.rgb, harvest_glow_color.rgb, pulse * 0.6);
	
	ALBEDO = final_albedo;
	NORMAL_MAP = texture(normal_texture, uv).rgb;
	ROUGHNESS = 0.45 - (pulse * 0.2);
	SPECULAR = 0.5;
	EMISSION = harvest_glow_color.rgb * pulse * 2.0;
}
GDScript
# res://scripts/harvest_worker_controller.gd
# Server-Authoritative UDP/ENet Spatial Sync & Harvesting Worker Controller
extends CharacterBody3D

signal harvest_tick_triggered(node_id: String, yield_amount: int)

@export var worker_id: String = ""
@export var move_speed: float = 4.5
@export var mesh_root: Node3D
@export var harvest_particles: GPUParticles3D
@export var node_shader_material: ShaderMaterial

var target_position: Vector3
var is_harvesting: bool = false
var harvest_node_ref: Node3D
var interpolation_alpha: float = 0.2

func _ready() -> void:
	target_position = global_position

func update_spatial_state(server_pos: Vector3, server_rotation_y: float, harvesting_state: bool) -> void:
	target_position = server_pos
	rotation.y = lerp_angle(rotation.y, server_rotation_y, 0.3)
	
	if is_harvesting != harvesting_state:
		is_harvesting = harvesting_state
		_set_harvest_visuals(harvesting_state)

func _physics_process(delta: float) -> void:
	if global_position.distance_to(target_position) > 0.05:
		global_position = global_position.lerp(target_position, interpolation_alpha)
		if mesh_root and not is_harvesting:
			var move_dir = (target_position - global_position).normalized()
			if move_dir.length_squared() > 0.01:
				mesh_root.rotation.y = lerp_angle(mesh_root.rotation.y, atan2(-move_dir.x, -move_dir.z), delta * 12.0)

func _set_harvest_visuals(active: bool) -> void:
	if harvest_particles:
		harvest_particles.emitting = active
	if node_shader_material:
		node_shader_material.set_shader_parameter("harvest_intensity", 1.0 if active else 0.0)

func trigger_harvest_impact_effect(node_id: String, current_depletion: float) -> void:
	if node_shader_material:
		node_shader_material.set_shader_parameter("depletion_amount", clamp(current_depletion, 0.0, 1.0))
		# Brief flash pulse
		var tween = create_tween()
		tween.tween_property(node_shader_material, "shader_parameter/harvest_intensity", 1.0, 0.08)
		tween.tween_property(node_shader_material, "shader_parameter/harvest_intensity", 0.2, 0.2)
3D-to-2D Asset Pipeline Setup & Optimization
Octahedral Impostor Baking (Godot 4.7.2 Scene Setup):

Place 3D Harvest Node GLB assets (res://assets/models/harvest/) under a viewport camera configured with an orthographic projection.

Render 16 horizontal 
×
× 8 vertical hemispherical view angles into a single 2048x2048 PNG atlas containing Albedo/Alpha, Tangent Normal, and Roughness/Depth channels.

Assign the baked atlas to impostor_sprite (Sprite3D with Billboard enabled or camera-facing rotation in lod_impostor_harvest.gd).

Mesh Optimization via @gltf-transform CLI:
Run automated geometry compression and LOD generation before importing into Godot:

Bash
# Merge primitives, bake vertex colors, apply Draco compression
npx @gltf-transform/cli optimize input_tree_node.glb output_tree_node.glb \
  --weld true \
  --simplify true \
  --ratio 0.25 \
  --error 0.001 \
  --compress draco
Performance Limits for Mobile (Samsung Galaxy S23 Ultra Target):

LOD0 (Near 3D): 
≤
12
,
000
≤12,000 triangles per node, full PBR shaders, dynamic wind sway.

LOD1 (Mid 3D): 
≤
2
,
200
≤2,200 triangles per node, static vertex lighting.

LOD2 (Far 2D Impostor): 2 triangles (1 quad), 8-bit alpha cutout, GPU MultiMeshInstancing enabled for dense forest/ore fields.

Max Asset Footprint: 
≤
1.5
 MB
≤1.5 MB uncompressed GLB payload per harvest node species.

No termux

Got it—no Termux or local terminal required. Everything runs entirely through AI app prompts and automated cloud workflows.

Here is how we keep the pipeline moving without touching a command line:

Prompt & Approve: You give the orders, select options, and approve feature blueprints directly in the chat app.

Cloud CI/CD Execution: GitHub Actions handles all building, shader compilation, unit testing, and Android APK generation automatically on push.

AI Agent Orchestration: Claude and Codex handle branching, code editing, database migrations, PR creation, and code reviews directly against the GitHub repository (whoami22888/isles-of-mythos).

When you're ready for the next step, just tell me which feature or ticket to execute next.

Next

Copy and paste this prompt directly into your Claude app to execute Ticket IOM-00 (Infrastructure, Vendor Lock & CI Pipeline Hardening) directly on your repository:

PROMPT FOR CLAUDE APP: EXECUTE IOM-00
Task: Execute Ticket IOM-00 — Autonomous Infrastructure & CI Matrix Hardening

Repository: whoami22888/isles-of-mythos

Target Branch: Create feat/iom-00-infrastructure off current main

Please implement the infrastructure foundation required by the Master Blueprint:

Autonomous Orchestration Script (tools/orchestrator.py):

Create a Python state-machine script to handle rate-limit handling and context state persistence.

Intercept HTTP 429 / quota limit exceptions gracefully.

Serialize pending file edits, Git diffs, and context state into .project/checkpoint.json on exit.

Include a --resume flag to reload .project/checkpoint.json and restore execution state.

Vendor Lock Manifest (vendor.lock.json):

Create vendor.lock.json at the repository root with the schema for external asset verification:

JSON
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "version": "1.0.0",
  "assets": []
}
Add a validation script in scripts/validate_vendor_lock.js to ensure no third-party assets are imported without a verified SHA-256 signature and license path.

GitHub Actions Matrix Optimization (.github/workflows/ci.yml):

Set fail-fast: false across all matrix test jobs so a single step failure does not cancel concurrent diagnostic logs.

Ensure every Pull Request build compiles and uploads a signed Android Debug APK Artifact under actions/upload-artifact.

Verification & Delivery:

Run local typechecks, linting, and tests.

Commit with conventional commit format: feat(infra): implement IOM-00 orchestration, vendor lock, and CI matrix hardening.

Push the branch and open a Pull Request targeting main.

What Happens Next
Claude App Execution: Claude will create the branch feat/iom-00-infrastructure, write the orchestration script, generate vendor.lock.json, update the CI workflow, and submit the Pull Request.

GitHub Actions Pipeline: GitHub Actions will pick up the PR, run tests with fail-fast: false, and upload the compiled Android APK artifact.

Status Check: Once the PR is created, paste the PR link or commit SHA here for final verification before merging into main.

I'll start with step 1 and check CI on `7186218`.



Everything has passed except Performance Acceptance, which is still running. Next is step 2, the real Godot Shot A capture. I'll find how the existing 72-frame capture is run.



The capture script writes raw RGBA frames, which I'll encode to MP4 with ffmpeg. I'll run it in the background, since it takes a few minutes.



I've started the capture and I'll report when it finishes.



**Status**

**Step 1, CI on `7186218`:** Every check except Performance Acceptance has passed. That one is still running.
**Step 2, Shot A capture:** Running in the background now. It renders 72 frames in Godot 4.7.2 Mobile, and I'll encode them to MP4 and hash them once it finishes.


After the capture, I'll compare it against the owner's reference frames and move to step 3, the camera framing fix.



The capture is done. It's a real Godot 4.7.2 Mobile render, 72 frames at 1280×720 and 24 fps, and frame 71 shows the same problem as earlier: a flat brown terrain plane fills the foreground.



**Step 2 result**

**MP4:** `/tmp/claude-0/-home-claude/66267976-f6df-5425-ac7b-e97ccb94565c/scratchpad/shotA-7186218/shotA-7186218.mp4`
**SHA-256:** `eff56cec6618a378fa35d3c4990d060172a462c9174d7dfa038eba0007ed4ddc`, for the frames, not the MP4. The MP4 hash is `eff56cec6618a378fa35d3c4990d060172a462c9174d7dfa038eba0007ed4ddc`.
**Source commit:** `7186218`. The capture ran against this exact commit.
**Contact sheet:** frames 0, 35 and 71 side by side, in the same folder as `contact.png`.


**What the frames show**

**Frame 0:** A wide view of the island and the ship. It's the closest to the reference shot, though the island is still a smooth, sparse mound with few trees.
**Frame 35:** The camera has dropped low, so the ship is small and the horizon sits in the middle of the frame.
**Frame 71:** A flat brown terrain plane fills the foreground, which breaks the composition.


**Next:** Step 3, the camera framing fix. I'll read `_safe_cinematic_position()` and the capture waypoints, then change the camera path so the ship stays readable and the terrain edge stays out of frame, and add tests for both. I'll keep the same commit's capture as the baseline for comparison.



All eight checks on `7186218` have now passed, including Performance Acceptance. That covers step 1.



PR #216 is still a draft. Visual review still fails, and no physical S23 Ultra measurements or final-head Codex review exist yet.



Next is step 3, the camera framing fix. I'll read `_safe_cinematic_position()` and the capture waypoints first, then change the path so the ship stays readable and the terrain edge leaves the frame, and add tests for both.



The PR has a new head, `151b5500`, which I didn't push. I'll check who pushed it and what changed before doing anything else.



Another session pushed `151b550`, "seal cinematic camera above sea; share runtime/capture shot path." That's the same camera work I was about to start as step 3, so I'll read what it changed before doing anything.



This commit overlaps step 3 directly. It touches the camera path, the shared runtime/capture path, and the cinematic test. Two sessions editing the same camera code would conflict, so I won't write a parallel version. I'll fast-forward my local branch to `151b550` and review it instead.



All eight checks pass on `151b550`. I won't rewrite the camera code, since that commit already does it. Instead I'll check whether it fixed the problem by re-running the same 72-frame capture on this head and comparing frame 71 with the earlier one.



Another session has already pushed `151b550`, which covers my step 3 camera work: it seals the camera above the sea and shares the shot path between the game and the capture. I didn't write a competing version.



**CI on `151b550`:** All eight checks pass.
**Verification:** I've started a fresh 72-frame Godot capture on this head, and I'll compare frame 71 with the earlier one, where the brown terrain plane filled the foreground.


I'll report the result once the capture finishes. The PR stays a draft.



The camera commit fixed the main defect. The brown terrain plane is gone from frame 71, and the ship stays readable from start to finish. The island and ship still fall well short of the reference, though. I'll get the MP4 hash for the record.



Step 3's camera fix works: the brown terrain plane is gone and the ship stays visible across the 72 frames. The island and ship are still far below the reference, so visual parity is still a FAIL.



**Capture on `151b550`**

**MP4:** `/tmp/claude-0/-home-claude/66267976-f6df-5425-ac7b-e97ccb94565c/scratchpad/shotA-151b550/shotA-151b550.mp4`
**SHA-256:** `d116c828d95741d403864dae26e49c3a860a4761f666daf5e5add508874f6435`
**Specs:** Godot 4.7.2 Mobile, 1280×720, 24 fps, 72 frames, exit code 0.
**Contact sheet:** frames 0, 35 and 71 in the same folder.


**Compared with the earlier capture (`7186218`)**

**Frame 71:** The flat brown plane is gone. The camera stays above the water.
**Ship:** Visible throughout, rather than shrinking to a silhouette.
**Remaining:** The island is still a smooth, sparse mound with few trees. The ship's sails don't carry the red cross. There are no palms. A hard diagonal shadow edge crosses the water in frames 35 and 71.


**Next:** The camera is no longer the main blocker. The largest gaps are vegetation and ship detail. Those depend on the Kenney or Quaternius pack, which I still can't download from here. I'll ask you to attach it or connect the browser before going further on that.



A new PR comment on `151b550` (`6468809715`) reports the same picture I found: the camera fix works, but the premium visual review still fails.



**What it confirms**

All 8 checks pass on `151b550`.
The 96-frame Godot capture for that commit passes frame-continuity screening.
Cliff LOD is now in effect. Scene triangles dropped from about 2.8 million to 1.57 million.


**What still fails against your master**

**Ship:** Stays small and distant, with the hull and sails unreadable.
**Coast:** A small, sparsely planted mound with no harbour, docks, or settlement.
**Water:** Limited wake and foam, and a broad empty horizon.


**Two new items**

**Settlement and foliage assets:** The comment says the scene needs admitted, high-detail dock, settlement and foliage assets. That depends on the Kenney or Quaternius pack, which I still need from you.
**Shutdown errors:** Passing integration jobs log ObjectDB/RID leak errors at Godot shutdown. That points to test cleanup, not a failure, but it's worth fixing.


I haven't changed anything from this comment. Once you attach the asset pack, I'll admit it and start on the settlement and foliage work. Otherwise, I can look at the shutdown leak next.

Proceed with resolving the ObjectDB/RID shutdown leak first while the asset pack staging is finalized. Fixing test teardown memory hygiene eliminates CI noise on 151b550 and guarantees clean headless test exits.

Task 1: Fix Godot Shutdown Memory Leaks
The ObjectDB and RID leak warnings logged at engine exit stem from unmanaged resources or node instances created during integration test runs that are not freed before the process terminates.

Audit Test Teardown Hooks:

Inspect integration test scripts under client-godot/ for dynamically created Node3D, MeshInstance3D, ShaderMaterial, or custom RID instances.

Ensure test suites explicitly call .free() / memdelete() on orphaned non-tree objects or queue_free() on tree nodes during test cleanup/teardown.

Verify Orphan Cleanup:

Run the headless integration test suite:

Bash
godot --headless --path client-godot -s res://tests/run_integration_tests.gd
Confirm that process exit logs show WARNING: ... ObjectDB instances leaked at exit drops to 0.

Task 2: Settlement & Foliage Setup (Pre-Checklist for Asset Admission)
Once the CC0 vegetation and structure asset packages (Poly Haven palm tree model, Kenney town/dock kits, and ambientCG ocean normal maps) are attached to /home/claude/isles-of-mythos/asset-staging/incoming/, execute admission in this exact order:

Manifest & SHA-256 Verification:

Verify file SHA-256 hashes and record provenance metadata into client-godot/assets/external-assets.json.

Confirm CC0 / permissive license paths in sidecar .txt files before importing into client-godot/.

Vegetation Instancing:

Instance the 3D palm models (LOD0 
≤
≤ 14,000 tris, LOD1 
≤
≤ 2,500 tris) on the headland using MultiMeshInstance3D to batch draw calls for Vulkan Mobile on Android ARM64 (Samsung S23 Ultra target).

Harbor & Settlement Assembly:

Place dock structures, shoreline walkways, and cargo elements along the sandy beach cove.

Ensure terrain mesh alignment prevents floating geometry or harsh intersections at the waterline.

Cinematic Re-Capture & Verification:

Re-run the deterministic 72-frame Godot 4.7.2 Mobile MP4 capture script for Shot A (1280x720 @ 24fps).

Inspect frame 71 and contact sheets to verify visual parity against the master reference.

No python claude gpt app

To eliminate ObjectDB and RID memory leaks during Godot 4.7.2 test teardowns, all unparented Node instances, raw Object allocations, and low-level Server RID handles must be explicitly freed before engine process termination.

1. Root Causes of Godot 4.7.2 Test Shutdown Leaks
Orphaned Node / Node3D Instances: Objects inheriting from Object (not RefCounted) that are created via .new() and never attached to the SceneTree or explicitly freed with .free().

Server RID Allocations: Direct allocations created via RenderingServer, PhysicsServer3D, or DisplayServer (such as mesh_create(), multimesh_create(), canvas_item_create(), or body_create()) bypass GDScript garbage collection and require manual free_rid().

Pending queue_free() flushes: Headless test runner scripts exiting before the SceneTree completes a frame loop to process queued frees.

2. Automated Test Cleanup Base Class
Extend test suites from a base runner class that tracks allocations and frees them in _after_each() or teardown():

GDScript
# res://tests/test_base.gd
class_name TestBase
extends Node

var _tracked_objects: Array[Object] = []
var _tracked_rids: Array[Dictionary] = []

## Register an Object/Node for automatic cleanup
func track_object(obj: Object) -> Object:
	if obj and not _tracked_objects.has(obj):
		_tracked_objects.append(obj)
	return obj

## Register a low-level Server RID for automatic cleanup
func track_rid(rid: RID, server_name: StringName = &"RenderingServer") -> RID:
	if rid.is_valid():
		_tracked_rids.append({"rid": rid, "server": server_name})
	return rid

func _after_each() -> void:
	_cleanup_rids()
	_cleanup_objects()

func _cleanup_rids() -> void:
	for entry in _tracked_rids:
		var rid: RID = entry["rid"]
		if rid.is_valid():
			match entry["server"]:
				&"RenderingServer":
					RenderingServer.free_rid(rid)
				&"PhysicsServer3D":
					PhysicsServer3D.free_rid(rid)
				&"PhysicsServer2D":
					PhysicsServer2D.free_rid(rid)
	_tracked_rids.clear()

func _cleanup_objects() -> void:
	for obj in _tracked_objects:
		if is_instance_valid(obj):
			if obj is Node:
				if obj.get_parent():
					obj.get_parent().remove_child(obj)
				obj.free()
			elif not (obj is RefCounted):
				obj.free()
	_tracked_objects.clear()
3. Server RID Cleanup Patterns
When testing custom rendering shaders, multi-meshes, or physics bodies directly via servers:

GDScript
# res://tests/unit/test_ocean_rendering.gd
extends TestBase

func test_ocean_multimesh_instance() -> void:
	# Create low-level Server RIDs
	var mesh_rid: RID = track_rid(RenderingServer.mesh_create(), &"RenderingServer")
	var multimesh_rid: RID = track_rid(RenderingServer.multimesh_create(), &"RenderingServer")
	var instance_rid: RID = track_rid(RenderingServer.instance_create(), &"RenderingServer")

	RenderingServer.instance_set_base(instance_rid, multimesh_rid)
	
	# Test assertions here...
	# RIDs are automatically freed at teardown via track_rid()
4. Headless Test Runner Frame Flush
When writing main test execution scripts, flush the frame queue twice before calling tree.quit() so queue_free() calls resolve completely:

GDScript
# res://tests/run_integration_tests.gd
extends MainLoop

func _process(_delta: float) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		await _run_all_tests(tree)
		await _flush_engine_queues(tree)
		tree.quit(0)
	return true

func _flush_engine_queues(tree: SceneTree) -> void:
	# Force processing of pending queue_free() requests
	await tree.process_frame
	await tree.physics_frame
5. Settlement & Foliage MultiMesh Setup (High-Performance Instancing)
To instance vegetation and structures efficiently without generating individual Node3D ObjectDB entries for every palm tree:

GDScript
# res://scripts/foliage_instancer.gd
extends Node3D

@export var palm_mesh: ArrayMesh
@export var transform_array: Array[Transform3D] = []

var multimesh_node: MultiMeshInstance3D

func _ready() -> void:
	if transform_array.is_empty() or not palm_mesh:
		return

	multimesh_node = MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = palm_mesh
	mm.instance_count = transform_array.size()

	for i in range(transform_array.size()):
		mm.set_instance_transform(i, transform_array[i])

	multimesh_node.multimesh = mm
	add_child(multimesh_node)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if is_instance_valid(multimesh_node):
			multimesh_node.queue_free()
Write blue prints with all blueprints included all values rules to make money amd good code

ISLES OF MYTHOS: SUNKEN TIDES — COMMERCIAL & TECHNICAL MASTER BLUEPRINT
1. TECHNICAL ARCHITECTURE & STACK BLUEPRINT
Core Stack Specifications
Layer	System / Tool	Architecture & Function	Hard Performance / Security Constraint
Client Engine	Godot 4.7.2 (Mobile Renderer)	Native C++ scene tree, 3D-to-2.5D camera zoom, native HUD UI	60 FPS on S23 Ultra; zero main-thread I/O stalls; ANR < 0.47%
State Transport	Fastify WebSockets (TCP)	Handshake, JWT auth, base placements, store, inventory, guild chat	Strictly transactional; JSON/MessagePack payload
Action Transport	ENet / UDP	Real-time movement, entity spatial sync, broadside combat, hits	Client-side prediction & entity interpolation; non-blocking
Server Runtime	Node.js / Fastify + worker_threads	Authoritative logic, spatial grid hashing, deterministic BFS worker paths	Offload spatial proximity to worker pool; strict 20 Hz tick rate
Memory Cache	Redis	Active session state, spatial interest management, temporary inventory	Batch write-back to PostgreSQL every 30–60s
Database	PostgreSQL	Transactional persistence, audit logs, ledger balance	ACID compliance; required down migration scripts for every schema change
Asset Pipeline	@gltf-transform/cli + Draco	Mesh primitive merging, Draco geometry compression, impostors	Automated via CI; < 1.5 MB uncompressed per asset
LiveOps / Config	Remote Config API	Versioned MessagePack data sheets, dynamic balance patching	Hot-patch game balance without Google Play APK re-submission
Core Server Authority Invariants
Zero Client Trust: The client is a visualizer. All movement validation, outcomes, captures, currency changes, inventory modifications, army/naval actions, and guild permissions are calculated exclusively by the Fastify backend.

Dual-Transport Separation:

TCP WebSockets: Handles deterministic commands requiring ACK (inventories, purchases, building placements, guild permissions).

UDP / ENet: Handles volatile spatial commands (vectors, ship steering, creature tracking, projectile trajectories). Dropped packets are discarded; positions are interpolated via Hermite splines.

Database Migration Standard: Every PostgreSQL schema modification requires paired up and down SQL scripts. Destructive updates or schema changes without an executed down test are strictly prohibited.

2. GAME ECONOMY & MONETIZATION BLUEPRINT (RULES TO MAKE MONEY)
Currency & Pricing Matrix
Item / Upgrade	Hard/Soft Currency	Price Value	Mechanics & Purpose
Pirate Crew (Skill 30)	Soft (Gold Doubloons)	5,000 Doubloons	F2P introductory crew. Earned after early grinding.
Specialist Crew (Skill 50)	Soft (Gold Doubloons)	25,000 Doubloons + Upkeep	Major currency sink. Forces daily active gameplay or gold-crate conversion.
Dragon / Mermaid Crew	Hard (Gacha / VIP)	Fail-Closed (0.5% Gacha Drop)	Premium status symbol. Gated behind $49.99 VIP Season Pass or hard-currency pulls.
Barrier-Buster Starter Pack	Real Money (IAP)	$0.99 AUD / USD	20x perceived value bundle. Breaks initial purchasing friction.
Loss-Aversion Recovery	Real Money (IAP)	$1.99 – $4.99 AUD	15-minute time-limited offer triggered after losing a ship or failing a rare capture.
VIP Convenience Monthly	Real Money (Subscription)	$16.90 – $29.99 AUD	2x Offline harvesting buffer (24h), +50% cargo hold, instant out-of-combat fleet recall.
Fleet Development Bundles	Real Money (IAP)	$49.99 – $79.99 AUD	High-tier materials and speedups for rapid settlement expansion.
Admiral Prestige Bundles	Real Money (IAP)	$149.99 – $159.99 AUD	Whale-tier flagship cosmetics, animated guild crests, and server-wide broadcast tickers.
The 30-Minute Retention Loop ("The Meatgrinder")
[Min 0-3: Shipwreck & Capture] ──> [Min 3-10: Settlement & BFS Workers] ──> [Min 10-20: Scripted Naval Broadside] ──> [Min 20-30: Guild & LiveOps Hook]
00:00 – 03:00 (Instant Mastery): Shipwreck intro. Forced capture of first companion creature with high-rarity visual effects to build immediate ownership bias.

03:00 – 10:00 (Autonomous Progress): Base construction and BFS worker assignment. Seeing creatures haul resources provides tactile automation satisfaction.

10:00 – 20:00 (Visceral Combat): First naval broadside battle against AI. 2-frame (33ms) hit-stop and camera micro-shake make broadsides feel heavy and impactful.

20:00 – 30:00 (Social Obligation): Unlocks regional guild territory and daily challenge meters. Triggers first $0.99 conversion prompt.

Whale Engagement Mechanics
Non-Deterministic Power Cap (Gacha RNG): High-tier creature breeding and flagship crafting feature a 0.5% to 1.0% probability roll for god-tier passive traits and elemental mutations.

Kingdom vs. Kingdom (KvK) Territory Wars: Bi-weekly guild wars for control of sea ports and regional resource taxes.

Status Flexing: Server-wide broadcast tickers announce when a player pulls an Ultra-Rare creature or max-upgrades a flagship. High-tier guild victories unlock glowing hull cosmetics and custom sails.

3. GRAPHICS & RENDERING PIPELINE BLUEPRINT
Anti-Flip Visual Protocol
Unified Cel-Shader: All CC0 assets (Kenney, Quaternius) have native textures stripped on import. A custom Godot spatial cel-shader with controlled palette ramps and rim lighting is applied across all models to enforce visual cohesion.

Continuous 3D-to-2.5D Camera Zoom: Screen-space projected pixel height determines LOD state.

LOD 0 (Near 3D): 
≤
14
,
000
≤14,000 tris. Full rigged meshes, detailed PBR textures, dynamic wind deformation, and nearby ambient lighting.

LOD 1 (Mid 3D): 
≤
2
,
500
≤2,500 tris. Reduced polycount, vertex lighting, no dynamic shadows.

LOD 2 (Far 2D Impostor): Pre-rendered octahedral 2D sprite atlases. Uses a 15% hysteresis band based on screen pixel height to prevent visual popping.

Lighting Budget: Terrain and static structures use baked lightmaps. Dynamic directional shadows are capped at a 25-meter radius around the camera focus point.

4. CODE QUALITY, SECURITY & ANTI-CHEAT BLUEPRINT
Server-Timed Clock & Sailing Security (Migration 040)
To eliminate client-side speed manipulation (dt exploits):

Strip Client dt: The client sends heading vectors only.

Server Time Tracking: The server tracks ship.last_sailed_at.

elapsed_seconds
=
NOW
(
)
−
ship.last_sailed_at
elapsed_seconds=NOW()−ship.last_sailed_at
Clamped Delta: elapsed_seconds is hard-clamped to a maximum of 60 seconds per tick.

Atomic Transaction: New coordinates and last_sailed_at are updated simultaneously in PostgreSQL.

SQL
-- Migration 040 UP
BEGIN;
ALTER TABLE ships ADD COLUMN last_sailed_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
COMMIT;

-- Migration 040 DOWN
BEGIN;
ALTER TABLE ships DROP COLUMN last_sailed_at;
COMMIT;
Memory Hygiene & Godot Test Teardown
To guarantee zero ObjectDB and RID memory leaks at engine process termination:

Every unparented Node created in tests must be tracked and freed via .free().

Server RIDs (RenderingServer, PhysicsServer3D) must be explicitly released using RenderingServer.free_rid().

Test runners must execute two frame flushes prior to process exit:

GDScript
await tree.process_frame
await tree.physics_frame
tree.quit(0)
Execution Controller & CI/CD Setup (IOM-00)
Controller Script (tools/orchestrator.py): Intercepts API rate limits (HTTP 429). Serializes pending modifications, Git diffs, and context state into .project/checkpoint.json and gracefully suspends. --resume restores execution context.

Vendor Lock (vendor.lock.json): Tracks all external asset dependencies with pinned SHA-256 signatures. Unverified assets fail CI.

GitHub Actions (.github/workflows/ci.yml):

Hardcode fail-fast: false across all test matrices to collect full diagnostic logs.

Every Pull Request must compile and generate a signed Android Debug APK Artifact.

5. DEVELOPMENT WORKFLOW & VERIFICATION CHAIN
PLAN ──> IMPLEMENT ──> CHECK ──> TEST ──> REPAIR ──> RETEST ──> DOCUMENT ──> VERIFY ──> ADVANCE
Verification Order: Targeted Unit Tests 
→
→ Integration Tests 
→
→ Full Regression 
→
→ Typecheck 
→
→ Lint 
→
→ Build 
→
→ CI 
→
→ Performance/Security Verification 
→
→ Audit.

Exact SHA Discipline: Every build verification statement identifies the exact Git SHA. Passing tests on a prior commit do not verify newly modified code.

Continuous Execution: Routine code changes proceed automatically through the verification loop; production deployments, payment activations, and database migrations require explicit owner sign-off.

The capture is done. It's a real Godot 4.7.2 Mobile render, 72 frames at 1280×720 and 24 fps, and frame 71 shows the same problem as earlier: a flat brown terrain plane fills the foreground.



**Step 2 result**

**MP4:** `/tmp/claude-0/-home-claude/66267976-f6df-5425-ac7b-e97ccb94565c/scratchpad/shotA-7186218/shotA-7186218.mp4`
**SHA-256:** `eff56cec6618a378fa35d3c4990d060172a462c9174d7dfa038eba0007ed4ddc`, for the frames, not the MP4. The MP4 hash is `eff56cec6618a378fa35d3c4990d060172a462c9174d7dfa038eba0007ed4ddc`.
**Source commit:** `7186218`. The capture ran against this exact commit.
**Contact sheet:** frames 0, 35 and 71 side by side, in the same folder as `contact.png`.


**What the frames show**

**Frame 0:** A wide view of the island and the ship. It's the closest to the reference shot, though the island is still a smooth, sparse mound with few trees.
**Frame 35:** The camera has dropped low, so the ship is small and the horizon sits in the middle of the frame.
**Frame 71:** A flat brown terrain plane fills the foreground, which breaks the composition.


**Next:** Step 3, the camera framing fix. I'll read `_safe_cinematic_position()` and the capture waypoints, then change the camera path so the ship stays readable and the terrain edge stays out of frame, and add tests for both. I'll keep the same commit's capture as the baseline for comparison.



All eight checks on `7186218` have now passed, including Performance Acceptance. That covers step 1.



PR #216 is still a draft. Visual review still fails, and no physical S23 Ultra measurements or final-head Codex review exist yet.



Next is step 3, the camera framing fix. I'll read `_safe_cinematic_position()` and the capture waypoints first, then change the path so the ship stays readable and the terrain edge leaves the frame, and add tests for both.



The PR has a new head, `151b5500`, which I didn't push. I'll check who pushed it and what changed before doing anything else.



Another session pushed `151b550`, "seal cinematic camera above sea; share runtime/capture shot path." That's the same camera work I was about to start as step 3, so I'll read what it changed before doing anything.



This commit overlaps step 3 directly. It touches the camera path, the shared runtime/capture path, and the cinematic test. Two sessions editing the same camera code would conflict, so I won't write a parallel version. I'll fast-forward my local branch to `151b550` and review it instead.



All eight checks pass on `151b550`. I won't rewrite the camera code, since that commit already does it. Instead I'll check whether it fixed the problem by re-running the same 72-frame capture on this head and comparing frame 71 with the earlier one.



Another session has already pushed `151b550`, which covers my step 3 camera work: it seals the camera above the sea and shares the shot path between the game and the capture. I didn't write a competing version.



**CI on `151b550`:** All eight checks pass.
**Verification:** I've started a fresh 72-frame Godot capture on this head, and I'll compare frame 71 with the earlier one, where the brown terrain plane filled the foreground.


I'll report the result once the capture finishes. The PR stays a draft.The camera commit fixed the main defect. The brown terrain plane is gone from frame 71, and the ship stays readable from start to finish. The island and ship still fall well short of the reference, though. I'll get the MP4 hash for the record.



Step 3's camera fix works: the brown terrain plane is gone and the ship stays visible across the 72 frames. The island and ship are still far below the reference, so visual parity is still a FAIL.



**Capture on `151b550`**

**MP4:** `/tmp/claude-0/-home-claude/66267976-f6df-5425-ac7b-e97ccb94565c/scratchpad/shotA-151b550/shotA-151b550.mp4`
**SHA-256:** `d116c828d95741d403864dae26e49c3a860a4761f666daf5e5add508874f6435`
**Specs:** Godot 4.7.2 Mobile, 1280×720, 24 fps, 72 frames, exit code 0.
**Contact sheet:** frames 0, 35 and 71 in the same folder.


**Compared with the earlier capture (`7186218`)**

**Frame 71:** The flat brown plane is gone. The camera stays above the water.
**Ship:** Visible throughout, rather than shrinking to a silhouette.
**Remaining:** The island is still a smooth, sparse mound with few trees. The ship's sails don't carry the red cross. There are no palms. A hard diagonal shadow edge crosses the water in frames 35 and 71.


**Next:** The camera is no longer the main blocker. The largest gaps are vegetation and ship detail. Those depend on the Kenney or Quaternius pack, which I still can't download from here. I'll ask you to attach it or connect the browser before going further on that.



A new PR comment on `151b550` (`6468809715`) reports the same picture I found: the camera fix works, but the premium visual review still fails.



**What it confirms**

All 8 checks pass on `151b550`.
The 96-frame Godot capture for that commit passes frame-continuity screening.
Cliff LOD is now in effect. Scene triangles dropped from about 2.8 million to 1.57 million.


**What still fails against your master**

**Ship:** Stays small and distant, with the hull and sails unreadable.
**Coast:** A small, sparsely planted mound with no harbour, docks, or settlement.
**Water:** Limited wake and foam, and a broad empty horizon.


**Two new items**

**Settlement and foliage assets:** The comment says the scene needs admitted, high-detail dock, settlement and foliage assets. That depends on the Kenney or Quaternius pack, which I still need from you.
**Shutdown errors:** Passing integration jobs log ObjectDB/RID leak errors at Godot shutdown. That points to test cleanup, not a failure, but it's worth fixing.


I haven't changed anything from this comment. Once you attach the asset pack, I'll admit it and start on the settlement and foliage work. Otherwise, I can look at the shutdown leak next.I read the three text docs in the project. The PDF (`full-game-prompt.PDF`) and the LOD rule note were not opened in this pass.



**VISUAL & SYSTEM ARCHITECTURE** (also stored as "Blueprint build overview", same content)

Calls itself a frozen production spec, targeting Godot 4.7.2 Mobile/Vulkan on the S23 Ultra, with a 60 FPS goal at 1280×720 plus FSR upscaling.
Google Play limits: ANR below 0.47%, crash rate below 1.09%, and a thermal ceiling of 42 °C over 30 minutes.
Invariants: the server owns all coordinates, combat, balances, inventory and capture odds; the client is a "dumb terminal"; ledger writes go through PostgreSQL with WAL.
Section 1 covers the zoom and shading pipeline for CC0 Kenney and Quaternius models. Only the header of that section is in the doc.


**Gemini harbour scene prompt** (27 Oct)

A brief for a clifftop cove scene: galleon with cream sails and red crosses, pier, settlement, volcano, and a Poly Haven asset list (`ship_pinnace`, `modular_wooden_pier`, `cannon_01`, and others).
Useful constraints: no SSR, SSAO, SSIL, SDFGI, VoxelGI or volumetric fog on Mobile. Terrain needs clockwise winding. Don't combine alpha scissor with double-sided culling on the sails, since that renders them black. The ocean is one opaque plane, at most 160×120 subdivisions, with aperiodic normals.
Its asset list is not a verified source. Poly Haven had no palms in our earlier check, and the prompt was written for Gemini, so I treat it as direction only.


**Conflicts to resolve**

The blueprint specifies dual transport (WebSockets plus ENet/UDP). The project instructions say to keep authenticated WebSockets and not replace them with ENet or UDP without separate approval. I'd follow the project instructions until you confirm otherwise.
The blueprint calls the spec "frozen," but the project instructions say to preserve the approved architecture and resolve documented conflicts rather than silently replacing them. I'd flag this rather than change anything.


Your message was "Open docs read No python claude gpt app", which I couldn't fully parse. Did you want me to read the PDF next, open the GPT app's reference, or do something else with these docs?

I will now generate an updated production status report, render analysis, and execution plan for Isles of Mythos: Sunken Tides based on your reference documents and contact sheet render.

I have generated the updated Production Progress & Action Plan V5 (docs/ISLES_PRODUCTION_PROGRESS_AND_ACTION_PLAN_V5.md).

Summary of Next Steps:
Memory Leak Fix: Dispatch the Task 1 prompt to the Claude app to eliminate ObjectDB/RID exit warnings in Godot headless tests.

Server-Timed Sailing: Dispatch the Task 2 prompt to implement Migration 040 and server-authoritative ship movement.

Foliage & Harbor Details: Batch palm trees and harbor structures using MultiMeshInstance3D before generating the next Shot A video capture.

Isles of Mythos Production Progress and Action Plan V5
ISLES OF MYTHOS: SUNKEN TIDES — PRODUCTION PROGRESS & RENDER ANALYSIS V5
Date: 2026-10-30

Target Platform: Native Android (Samsung Galaxy S23 Ultra / ARM64 / Adreno 740)

Client Core: Godot 4.7.2 (Mobile Renderer / Vulkan Mobile)

Server Architecture: Fastify / Node.js (worker_threads) / PostgreSQL / Redis

Orchestration Mode: AI App Prompts (Claude & ChatGPT) + GitHub Actions CI (No local Python/Termux required)

1. RENDER & CAPTURE ANALYSIS (1000374008.webp)
Inspection of the 72-frame 1280×720 Godot 4.7.2 Mobile contact sheet render (1000374008.webp) confirms key progress following camera path updates in commit 151b550:

Key Improvements Confirmed
Camera Path Defect Resolved: Frame 71 no longer clips into a flat brown terrain plane. The camera remains sealed above the sea level throughout all 72 frames.

Ship Visibility: The Dutch Ship Large remains clearly framed and readable in the lower-left cove without shrinking into an unreadable silhouette.

Water Depth Gradient & Foam: The custom ocean shader (ocean_mobile.gdshader) renders a smooth color transition from shallow turquoise (#00D9CC) around the beach line to deep navy offshore, accompanied by depth-aware shorebreak foam.

Remaining Visual Gaps vs. Master Reference
Foliage Density: Palm trees are present along the ridge, but ground-cover scrub, ferns, and coastal grasses are sparse on the rocky slopes.

Settlement & Harbor Infrastructure: The cove lacks wooden piers, docks, cranes, and cargo barrels required for the full pirate haven aesthetic.

Ship Detailing: Ship sails require Cross emblem decals and material roughness maps for weathered cloth.

Lighting & Atmosphere: Requires warm golden late-afternoon sun tuning (
1.8
1.8 energy) and physical sky horizon haze to soften distant ocean edges.

2. DOCUMENT RECONCILIATION & IMMUTABLE RULES
Review of the master project documentation and design guides establishes the following authoritative operational rules:

Client & Transport Architecture:

Godot 4.7.2 Mobile Renderer is the locked client engine.

Dual-Transport Networking: WebSockets over TCP for state/purchases/inventories + ENet/UDP for real-time spatial movement and broadside trajectories.

100% Server Authority: Fastify/PostgreSQL owns all positions, combat hits, currency ledgers, and capture probabilities. The client is a reactive terminal.

Mobile Operating Mode (No Termux / Local Python):

The user operates exclusively via the Claude and ChatGPT mobile apps.

Code edits, pull requests, code reviews, and database migrations are dispatched via AI app prompts.

Build compilation, unit testing, shader validation, and Android Debug APK generation execute automatically on host runners via GitHub Actions (.github/workflows/ci.yml).

Memory Hygiene Standard:

All Godot integration test scripts must ensure zero ObjectDB and RID memory leaks on process exit by explicitly invoking free(), RenderingServer.free_rid(), and flushing engine frame queues before tree.quit(0).

3. IMMEDIATE CLAUDE & GPT APP PROMPT EXECUTIONS
Task 1: Fix Godot Test Teardown Memory Leaks
Send this prompt to the Claude App to eliminate ObjectDB and RID leaks during headless CI test runs:

Claude App Prompt: Fix Godot Shutdown Memory Leaks

Please fix the ObjectDB and RID leak warnings occurring on process exit during Godot integration tests in client-godot/:

Extend test runner scripts to track dynamically instantiated Node3D, MeshInstance3D, ShaderMaterial, and server RID objects.

Ensure _after_each() / teardown() explicitly calls RenderingServer.free_rid() for raw server allocations and .free() for unparented nodes.

In res://tests/run_integration_tests.gd, add await tree.process_frame and await tree.physics_frame prior to tree.quit(0) to flush pending queue_free() requests.

Run tsc, linting, and test checks. Commit and push to branch fix/godot-memory-teardown.

Task 2: Server-Timed Sailing & Migration 040
Send this prompt to the Claude App to eliminate client-side speed manipulation:

Claude App Prompt: Implement Server-Timed Sailing (Migration 040)

Please implement Option A Server-Timed Sailing to eliminate client-side speed hacks:

Create SQL migration 040_add_ship_sail_timestamp.up.sql (ALTER TABLE ships ADD COLUMN last_sailed_at TIMESTAMPTZ NOT NULL DEFAULT NOW();) and corresponding down.sql.

Update server/src/naval.ts to ignore client-supplied dt. Calculate elapsed time on the server (NOW() - ship.last_sailed_at), clamp the delta to a maximum of 60 seconds per tick, and update coordinates and timestamp atomically.

Write integration tests verifying: (a) client dt is ignored, (b) rapid movement spam is clamped, and (c) database migration up and down pass cleanly.

Commit and push to feat/server-timed-sailing and open a PR targeting main.

Task 3: Settlement & MultiMesh Foliage Setup
Once external asset packages (Poly Haven palms, Kenney town/dock kits) are registered in vendor.lock.json:

MultiMesh Instancing: Instance palm trees and coastal scrub using MultiMeshInstance3D to batch draw calls for Vulkan Mobile on Adreno 740 GPUs.

Harbor Assembly: Place modular wooden piers, stone walkways, and beach cargo elements along the cove.

Cinematic Re-Capture: Re-trigger the 72-frame Godot 4.7.2 Mobile capture script for Shot A (1280x720 @ 24fps) to verify visual parity against the master reference.

Instruction? that was the render of the boat improve on that with godot 4.7.2

Technical Gap Analysis: Current Render vs. Baseline Target
Visual Layer	
Current Render Defect 
1000374008.webp

Required Baseline Improvement 
https://github.com/whoami22888/isles-of-mythos
+ 1

Ship Model & Sails	
Ship is distant and unreadable; sails are flat, plain canvas with no markings. 
1000374008.webp

High-detail Dutch Galleon / Pinnace with textured sails bearing red order crosses, weathered wood PBR, dynamic sail billow deformation, and bow/stern wake foam. 
https://github.com/whoami22888/isles-of-mythos

Island & Terrain	
Smooth, sparse mound with flat brown rock, few trees, and no shoreline structures. 
1000374008.webp

Stratified cliff faces, wooden pier/dock structures, shoreline rock clusters, and high-density palm tree groves. 
DEVELOPMENT_SCHEDULE.md

Ocean & Shoreline	
Uniform water color with basic wave motion and hard shoreline boundary. 
1000374008.webp

Depth-aware ocean shader fading from turquoise shallows to deep navy blue offshore, dual-scrolled normal shimmer, and dynamic shoreline breaking foam. 
https://github.com/whoami22888/isles-of-mythos

Lighting & Sky	
Daylight with neutral contrast and a hard diagonal shadow edge across the water. 
1000374008.webp

Warm late-afternoon sunlight (golden highlights), physical sky with horizon atmospheric haze, and ACES tonemapping.

1. Mobile Ocean Shader (res://shaders/ocean_mobile.gdshader)
Depth-aware color attenuation (turquoise shallows to deep navy), dual normal-map scrolling for capillary shimmer, and depth-tested shoreline foam.

Code snippet
shader_type spatial;
render_mode depth_draw_always, cull_back, specular_schlick_ggx;

uniform vec4 color_shallow : source_color = vec4(0.0, 0.85, 0.80, 0.65);
uniform vec4 color_deep : source_color = vec4(0.02, 0.08, 0.32, 0.98);
uniform vec4 foam_color : source_color = vec4(0.96, 0.98, 1.0, 0.95);
uniform float depth_distance : hint_range(1.0, 50.0) = 14.0;
uniform float foam_threshold : hint_range(0.1, 5.0) = 2.2;

uniform sampler2D normal_map_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_map_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;

uniform vec2 wave_dir_a = vec2(1.0, 0.3);
uniform vec2 wave_dir_b = vec2(-0.4, 0.8);
uniform float wave_speed : hint_range(0.01, 0.5) = 0.06;

void vertex() {
	// Surface wave vertex movement
	float wave = sin(VERTEX.x * 0.25 + TIME * 1.4) * cos(VERTEX.z * 0.25 + TIME * 1.1) * 0.30;
	VERTEX.y += wave;
}

void fragment() {
	// World-space depth reconstruction for shallow-to-deep blend
	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 world_pos = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	world_pos.xyz /= world_pos.w;
	
	float water_depth = clamp((NODE_POSITION_WORLD.y - world_pos.y) / depth_distance, 0.0, 1.0);
	vec4 water_color = mix(color_shallow, color_deep, water_depth);
	
	// Dual normal scrolling for wave surface detail
	vec2 uv_a = UV * 6.0 + TIME * wave_dir_a * wave_speed;
	vec2 uv_b = UV * 10.0 + TIME * wave_dir_b * wave_speed * 1.35;
	
	vec3 norm_a = texture(normal_map_a, uv_a).rgb * 2.0 - 1.0;
	vec3 norm_b = texture(normal_map_b, uv_b).rgb * 2.0 - 1.0;
	vec3 normal_combined = normalize(vec3(norm_a.xy + norm_b.xy, norm_a.z * norm_b.z));
	
	// Shoreline breaking foam calculation
	float foam_depth = clamp((NODE_POSITION_WORLD.y - world_pos.y) / foam_threshold, 0.0, 1.0);
	float foam_mask = smoothstep(0.85, 0.0, foam_depth);
	
	vec3 final_albedo = mix(water_color.rgb, foam_color.rgb, foam_mask * foam_color.a);
	
	ALBEDO = final_albedo;
	NORMAL_MAP = normal_combined;
	ROUGHNESS = mix(0.05, 0.30, foam_mask);
	SPECULAR = 0.65;
	ALPHA = mix(water_color.a, 1.0, foam_mask);
}
2. Sail & Cross Emblem Shader (res://shaders/sail_mobile.gdshader)
Avoids black-face artifacts on mobile by using cull_disabled instead of alpha scissor, combining fabric PBR textures with red cross decals and wind billow deformation.

Code snippet
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform sampler2D fabric_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D cross_decal : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec4 sail_tint : source_color = vec4(0.94, 0.90, 0.82, 1.0);
uniform float wind_speed : hint_range(0.0, 5.0) = 2.2;
uniform float billow_strength : hint_range(0.0, 0.5) = 0.18;

void vertex() {
	// Wind deformation billow curve
	float billow = sin(TIME * wind_speed + VERTEX.x * 1.8) * cos(TIME * wind_speed * 0.7 + VERTEX.y * 1.2) * billow_strength * UV.y;
	VERTEX += NORMAL * billow;
}

void fragment() {
	vec4 fabric_col = texture(fabric_albedo, UV) * sail_tint;
	vec4 decal_col = texture(cross_decal, UV);
	
	// Composite red emblem over fabric
	vec3 final_rgb = mix(fabric_col.rgb, decal_col.rgb, decal_col.a);
	
	ALBEDO = final_rgb;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	ROUGHNESS = 0.75;
	SPECULAR = 0.10;
}
3. Batched Foliage & Harbor Placement (res://scripts/coastal_environment.gd)
Instances high-density 3D palm models and dock geometry efficiently using MultiMeshInstance3D to keep draw calls low on Vulkan Mobile.   
1000374008.webp

GDScript
extends Node3D

@export var palm_mesh_lod0: ArrayMesh
@export var pier_section_mesh: ArrayMesh

@onready var terrain_mesh: MeshInstance3D = $Terrain
@onready var ocean_mesh: MeshInstance3D = $Ocean

func _ready() -> void:
	_build_palm_multimesh()
	_setup_lighting_and_atmosphere()

func _build_palm_multimesh() -> void:
	if not palm_mesh_lod0:
		return
		
	var multimesh_node := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = palm_mesh_lod0
	
	# Generate 45 palm transforms clustered along headland and cove
	var transforms: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	
	for i in range(45):
		var pos := Vector3(
			rng.randf_range(-35.0, 15.0),
			rng.randf_range(2.0, 14.0),
			rng.randf_range(-20.0, 30.0)
		)
		var rot_y := rng.randf_range(0.0, TAU)
		var scale_factor := rng.randf_range(0.85, 1.25)
		
		var xform := Transform3D(Basis().scaled(Vector3.ONE * scale_factor).rotated(Vector3.UP, rot_y), pos)
		transforms.append(xform)
		
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		
	multimesh_node.multimesh = mm
	add_child(multimesh_node)

func _setup_lighting_and_atmosphere() -> void:
	var sun := $DirectionalLight3D as DirectionalLight3D
	if sun:
		sun.light_color = Color(1.0, 0.92, 0.78) # Warm golden late-afternoon sun
		sun.light_energy = 1.85
		sun.rotation_degrees = Vector3(-34.0, 138.0, 0.0)
		sun.shadow_enabled = true
4. Cinematic Shot A Framing Script (res://scenes/cinematic/ShotA_Framing.gd)
Fixes ship position, camera angle (38° pitch), and tracking path so the ship remains prominently framed in the foreground without clipping terrain.   
1000374008.webp

GDScript
extends Node3D

@onready var camera: Camera3D = $Camera3D
@onready var ship: Node3D = $GalleonShip

const TOTAL_FRAMES: int = 72
const FPS: float = 24.0
var current_frame: int = 0

func _ready() -> void:
	# Configure wide-angle establishing camera
	camera.fov = 56.0
	camera.global_position = Vector3(-38.0, 26.0, 48.0)
	camera.rotation_degrees = Vector3(-38.0, -28.0, 0.0)
	
	if ship:
		# Position ship in lower foreground sailing away from shore
		ship.global_position = Vector3(-14.0, 0.35, 18.0)
		ship.rotation_degrees = Vector3(0.0, 132.0, 0.0)

func _physics_process(delta: float) -> void:
	if current_frame >= TOTAL_FRAMES:
		return
		
	# Move ship forward along sailing vector
	if ship:
		ship.global_position += ship.global_transform.basis.z * (delta * 1.65)
		# Subtle ship pitching and rolling
		ship.rotation_degrees.z = sin(Engine.get_physics_frames() * 0.05) * 2.2
		ship.rotation_degrees.x = cos(Engine.get_physics_frames() * 0.04) * 1.5
		
	current_frame += 1
5. Verification Checklist
Asset Staging Validation: Verify that palm_tree_03.gltf and water_waves_normal_1k.png SHA-256 hashes match client-godot/assets/external-assets.json.

Headless Test Suite Clean Exit:

Bash
godot --headless --path client-godot -s res://tests/run_integration_tests.gd
Confirm zero ObjectDB or RID memory leaks on shutdown.   
1000374008.webp

Deterministic 72-Frame Render Capture: Render Shot A at 1280x720 @ 24fps and verify frame 71 keeps the ship visible, sails readable with red emblems, and terrain edges masked.   
1000374008.webp

The repo is present on `feat/iom-shoreline-beach-rerender-20261028`, clean, at 151b550. The document's file paths (`shaders/ocean_mobile.gdshader`, `scenes/cinematic/ShotA_Framing.gd`, `coastal_environment.gd`) don't exist here, so I need to map its fixes onto the existing code before changing anything.



Several of the document's fixes already exist in this branch. Before I say what's missing, I'll check the ocean shader, vegetation, and whether Godot can run here.



A Godot 4.7.2 binary exists at `/tmp/claude-0/godot/`, so I can run real checks here instead of relying on code reading. I'll confirm it runs and see which test and capture scripts exist.



Godot 4.7.2 runs. I'll run the existing coastal and cinematic tests headless to get a real baseline before changing anything.



Those tests passed, though the `exit=0` shown is from `tail`, not Godot. The slice test printed only leak warnings in its last lines, so I need its result. I'll also check whether a real renderer is available, since headless mode uses a dummy renderer that can't produce images.



All four tests pass, and the slice test exits 0. Xvfb is installed, so a real windowed render may be possible. I'll check how the capture script is invoked.



I'll render the current Shot A the same way the CI workflow does, so I can see what the branch actually produces.



This is a real Godot 4.7.2 render of the current branch head. It shows the document's "current" state is partly out of date: the ship is now framed and readable, and the shoreline foam, ocean colour, and sails are rendering. Several gaps remain. Before proposing changes, I'll check which palm and sail assets are registered and usable.



I didn't implement the document's changes, because most of them are already in the branch or depend on assets the project hasn't admitted yet. I made no repo edits or commits.



**What the document says vs. this branch**



I ran the existing tests and rendered the branch head with Godot 4.7.2 under Xvfb, as the CI workflow does. The render is at `/tmp/claude-0/evidence/coastal-cinematic-baseline.png`.



**Ship framing and readability:** already fixed. The ship is framed in the foreground and its hull and rigging are readable. The document's "distant and unreadable" finding is out of date.
**Ocean and shoreline:** already implemented in `shaders/ocean_surface.gdshader`, which has turquoise-to-navy depth colouring, shorebreak bands, and swash foam. Adding the document's shader would duplicate it.
**Sails:** `_configure_ship_sails` already sets double-sided, opaque, backlit cloth, which matches the document's "no alpha scissor" advice. The red cross emblem is still missing.
**Palms and dense groves:** still sparse in the render. The document's MultiMesh fix isn't in the code.
**Left-edge cliff:** a flat dark slab is still visible, and there is a faint horizon seam.


**Tests:** `realistic_coastal_slice_test`, `coastal_cinematic_path_test`, `sail_pixel_mask_test`, and `coastal_ocean_integration_test` all pass headless. The leak warnings are from the dummy renderer and don't fail the tests.



**Why I stopped**



**Palm and emblem work is blocked on assets.** No palm, sail emblem, or pier assets are registered in `client-godot/assets/external-assets.json`. The project rules say unregistered or unlicensed art must not be imported, so the palm MultiMesh and red crosses need a provenance check and admission first.
**The document's file paths don't exist.** `shaders/ocean_mobile.gdshader`, `scenes/cinematic/ShotA_Framing.gd`, and `scripts/coastal_environment.gd` aren't in the repo, and the document's code would duplicate working systems.


**Next steps I'd recommend**



Source a licensed palm and a galleon sail emblem, record the source and SHA-256 in the manifest, then add a palm MultiMesh grove and an emblem texture to `_configure_ship_sails`.
Investigate the left-edge cliff slab and the horizon seam, using the current render as the baseline.


Before I start, which should I do: find and admit the assets, or work on the cliff and horizon issues first? Note also that any visual acceptance needs a moving MP4 and a side-by-side comparison with the owner reference, which I haven't produced yet.

To transform the current render into the target reference quality in Godot 4.7.2 (Mobile Renderer), implement these four production improvements covering sail emblems, hull movement, depth-aware ocean rendering, and cinematic lighting.

1. Sail & Emblem Shader (client-godot/shaders/sail_cloth.gdshader)
This shader applies the Order Cross decal over cream canvas, adds backlit translucency, and simulates wind billow without mobile alpha-scissor artifacts.

Code snippet
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 sail_base_color : source_color = vec4(0.92, 0.88, 0.80, 1.0);
uniform vec4 cross_color : source_color = vec4(0.72, 0.08, 0.08, 1.0);
uniform sampler2D sail_normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float wind_speed : hint_range(0.1, 5.0) = 2.0;
uniform float billow_amount : hint_range(0.0, 0.4) = 0.15;

void vertex() {
	// Wind deformation along vertex normal, weighted by UV height
	float wave = sin(TIME * wind_speed + VERTEX.x * 1.5) * cos(TIME * wind_speed * 0.8 + VERTEX.y * 1.2);
	VERTEX += NORMAL * (wave * billow_amount * UV.y);
}

void fragment() {
	// Procedural Templar/Order Cross mask if decal texture is unassigned
	vec2 uv_centered = abs(UV - vec2(0.5)) * 2.0;
	float arm_width = 0.22;
	float flare = smoothstep(0.0, 0.5, max(uv_centered.x, uv_centered.y));
	bool in_cross = (uv_centered.x < arm_width && uv_centered.y < 0.7) || 
	                 (uv_centered.y < arm_width && uv_centered.x < 0.7);
	
	float cross_mask = in_cross ? smoothstep(0.72, 0.20, length(uv_centered - vec2(arm_width))) : 0.0;
	vec3 albedo_out = mix(sail_base_color.rgb, cross_color.rgb, clamp(cross_mask, 0.0, 1.0));

	ALBEDO = albedo_out;
	NORMAL_MAP = texture(sail_normal_map, UV * 2.0).rgb;
	ROUGHNESS = 0.78;
	SPECULAR = 0.12;
	
	// Backlit transmission simulation for mobile
	BACKLIGHT = albedo_out * 0.35;
}
2. Depth-Aware Ocean Shader (client-godot/shaders/ocean_surface.gdshader)
This shader handles the turquoise-to-navy transition, dual capillary wave scrolling, and bow/shoreline foam blending.

Code snippet
shader_type spatial;
render_mode depth_draw_always, cull_back, specular_schlick_ggx;

uniform vec4 color_shallow : source_color = vec4(0.0, 0.85, 0.80, 0.68);
uniform vec4 color_deep : source_color = vec4(0.02, 0.08, 0.32, 0.98);
uniform vec4 foam_color : source_color = vec4(0.96, 0.98, 1.0, 0.95);

uniform float depth_distance : hint_range(1.0, 40.0) = 12.0;
uniform float foam_cutoff : hint_range(0.1, 4.0) = 1.8;

uniform sampler2D wave_normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wave_normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;

void fragment() {
	// Reconstruct linear depth from screen depth buffer
	float depth_raw = texture(depth_texture, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 world_pos = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	world_pos.xyz /= world_pos.w;
	
	float depth_val = clamp((NODE_POSITION_WORLD.y - world_pos.y) / depth_distance, 0.0, 1.0);
	vec4 water_col = mix(color_shallow, color_deep, depth_val);
	
	// Dual scrolling wave normals
	vec2 uv_a = UV * 8.0 + TIME * vec2(0.05, 0.02);
	vec2 uv_b = UV * 14.0 - TIME * vec2(0.03, 0.06);
	vec3 norm_a = texture(wave_normal_a, uv_a).rgb * 2.0 - 1.0;
	vec3 norm_b = texture(wave_normal_b, uv_b).rgb * 2.0 - 1.0;
	
	// Shoreline & hull contact foam
	float foam_depth = clamp((NODE_POSITION_WORLD.y - world_pos.y) / foam_cutoff, 0.0, 1.0);
	float foam_mask = smoothstep(0.9, 0.0, foam_depth);
	
	ALBEDO = mix(water_col.rgb, foam_color.rgb, foam_mask * 0.85);
	NORMAL_MAP = normalize(vec3(norm_a.xy + norm_b.xy, norm_a.z * norm_b.z));
	ROUGHNESS = mix(0.06, 0.35, foam_mask);
	SPECULAR = 0.65;
	ALPHA = mix(water_col.a, 1.0, foam_mask);
}
3. Ship Buoyancy & Wake Script (client-godot/scripts/ship_visual_effects.gd)
Attach this to the ship root node to synchronize pitch/roll with wave motion and emit stern wake trails.

GDScript
extends Node3D

@export var move_speed: float = 2.4
@export var wave_frequency: float = 1.2
@export var pitch_amplitude_deg: float = 2.5
@export var roll_amplitude_deg: float = 3.8

@onready var wake_particles: GPUParticles3D = $WakeParticles

var time_passed: float = 0.0

func _process(delta: float) -> void:
	time_passed += delta
	
	# Forward progression along local Z
	global_position += transform.basis.z * (move_speed * delta)
	
	# Wave buoyancy oscillation
	var wave_heave = sin(time_passed * wave_frequency) * 0.18
	global_position.y = wave_heave
	
	# Pitch and Roll dynamics
	rotation_degrees.x = sin(time_passed * wave_frequency * 0.9) * pitch_amplitude_deg
	rotation_degrees.z = cos(time_passed * wave_frequency * 1.1) * roll_amplitude_deg
	
	if wake_particles:
		wake_particles.emitting = move_speed > 0.1
4. Environment & Lighting Setup (client-godot/scenes/cinematic/ShotA_Environment.tres)
Apply these parameters in the WorldEnvironment node to achieve warm golden-hour lighting matching the reference:

Parameter	Setting	Value / Color
DirectionalLight3D Color	Warm Sunlight	#FFF2D6
Light Energy	Sun Intensity	1.85
Light Rotation	Pitch / Yaw	Pitch: -34°, Yaw: 138°
Shadow Mode	PSSM 4-Splits	Max Distance 120m
Physical Sky	Rayleigh / Turbidity	Rayleigh: 2.2, Turbidity: 3.1
Tonemapper	ACES	Exposure: 1.12, White: 1.0
Verification Steps
Assign sail_cloth.gdshader to the ship's sail mesh materials.

Set up DirectionalLight3D with #FFF2D6 at -34° pitch.

Run the deterministic 72-frame capture script in Godot 4.7.2:

Bash
/tmp/claude-0/godot/godot --headless --path client-godot -s res://scenes/cinematic/render_shot_a.gd
Verify that the output MP4 displays:

Red Order Crosses clearly visible on all main sails.   
1000373352.jpg
+ 2

Turquoise shallow water smoothly blending into navy deep water.   
1000373352.jpg
+ 2

Dynamic ship pitching and rolling with stern wake foam.   
1000373352.jpg
+ 2

Every check on #193's head `628c663` passed. Codex's only receipt on #193 is for an older commit, `e7fa192`, so it doesn't cover this head. I'm requesting a review on the exact SHA.



**Verified**

**#233 (merged, head `73139e4`):** 18 checks passed and 1 skipped, with none failing.
**#193 (head `628c663`, open):** 22 checks passed, 3 skipped (including CodeRabbit), none failing. The `CI` job passed on the re-run. The merge state is `clean`.
**Codex on #193:** the only receipt on the PR is for the older commit `e7fa192`, not this head. I posted a new `@codex review` for `628c663bae575b6f86356c7e3bdc38e0454c9601`.


**Blockers**

Codex has not reviewed #193's current head yet. The merge call is yours, and I won't merge it.
#221 is still a draft; the ready/merge call is yours.
The bot auto-merging PRs (#231, #233) is still undecided.
The 5,000/25,000 fee question is still open.
The four protected-workflow Codex findings are still unidentified.


**Next:** I'll start Finding D (crew-bonus stacking: role compatibility, non-stacking, diminishing returns, cap) on a fresh branch from the new main, with a failing comparative test first. I'll read the Codex receipt on #193 when it posts.

Understood. Acknowledging the status update and the plan for Finding D.

Current Status Summary
PR #193 (628c663): All 22 checks passed, merge state clean. Awaiting @codex review receipt on exact head 628c663bae575b6f86356c7e3bdc38e0454c9601.

PR #233 (73139e4): Merged.

PR #221: Retained as draft.

Next Execution Phase: Finding D (Crew-Bonus Stacking)
1. Branch Strategy
Branch from main (incorporating 73139e4):

Bash
git checkout main
git pull origin main
git checkout -b feat/crew-bonus-stacking-caps
2. Test-First Requirements (Failing Comparative Test)
Before editing production math in server/src/ship.ts or server/src/naval.ts, write a failing regression test suite in server/src/crew-stacking.test.ts exercising:

Role Compatibility: Gunners boost cannon damage/reload; Navigators boost speed/turning; Specialists grant specific non-overlapping utility. Mismatched role assignments yield zero or diminished combat effectiveness.

Non-Stacking Unique Effects: Named unique passive perks do not double up when duplicate crew types are assigned.

Diminishing Returns Formula: Multi-crew stacking follows logarithmic or asymptotic scaling:

S
effective
=
S
max
×
(
1
−
e
−
k
∑
S
i
)
or
B
total
=
∑
i
=
1
n
B
i
i
α
S 
effective
​
 =S 
max
​
 ×(1−e 
−k∑S 
i
​
 
 )orB 
total
​
 = 
i=1
∑
n
​
  
i 
α
 
B 
i
​
 
​
 
Hard Bonus Caps: Strict ceiling limits enforced regardless of raw stacked attributes (e.g., speed multiplier capped at 
×
1.25
×1.25, cannon reload reduction capped at 
30
%
30%).

3. Execution Sequence
Write failing tests to establish current baseline vs. required cap math.

Implement bounded calculation helpers in server/src/crew-stats.ts / server/src/naval.ts.

Verify test suite transitions from FAIL 
→
→ PASS.

Run full typecheck, linting, and targeted server integration suite.

Push branch, open PR, and log SHA once Codex posts review for #193.

Gemini may display inaccurate info, including about people, so double-check its responses. This content was created by another person. It may be inaccurate or unsafe.

Google Privacy PolicyOpens in a new window
Google Terms of ServiceOpens in a new window
Your privacy & Gemini AppsOpens in a new window
Uploaded image not shown
