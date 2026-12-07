# Engine decision — stay on Godot 4.7 (decided 7 Dec 2026, Grok Bot / build lead)

**Decision: keep Godot 4.7.2 (Mobile renderer) for the client.** Close the asset gap by sourcing free
assets that are licensed for use in *any* engine (CC0 plus Fab "Standard" free assets), not by switching
engines. This will be revisited at one explicit gate (below).

Shane asked for a serious evaluation of Unity and Unreal against four constraints: AUD 0 cost, 60 FPS on
the Galaxy S23, reuse of the TypeScript server, and a buildable pipeline on a box that gets wiped.

## Facts checked (7 Dec 2026)
| | Godot 4.7 | Unity 6 Personal | Unreal 5 |
|---|---|---|---|
| Cost to Shane | AUD 0, MIT licence, no royalties ever | AUD 0 **only while revenue + funding ≤ USD 200k in the trailing 12 months**. Above that, Pro is mandatory (USD 2,310 per seat per year in 2026) and Personal may not be used at all (Unity Editor Software Terms, updated 16 Nov 2026) | AUD 0 until a title earns USD 1M lifetime; then 5 % of gross above USD 1M (IAP included). Release Form must be filed before revenue |
| Free assets | CC0 (Quaternius, Kenney, Poly Haven, KayKit), already integrated with sha256 provenance. **Fab "Standard" free assets may be used in any engine** (Fab EULA: "use the asset in any compatible tool, not limited to Unreal") except Epic's UE-only content | Biggest free catalogue (Asset Store). Licence terms per Asset Store EULA; downloads need Shane's Unity login | Fab free assets (monthly freebies, Quixel Megascans). Downloads need Shane's Epic login |
| S23 60 FPS | Mobile renderer, Vulkan. Achievable with our budgets (MultiMesh, LOD, cel shader); **not yet measured on a real S23** | Excellent mobile track record (URP) | UE5 mobile at 60 FPS is hard: Lumen/Nanite are off on mobile, the forward renderer needs heavy tuning, and APKs are 150–500 MB+ |
| Server reuse | Existing GDScript WebSocket protocol, tested against the TS server (M-E2E-1 handoff passes) | Rewrite the client protocol in C# (about 1–2 weeks); server unchanged | Rewrite in C++/Blueprint; server unchanged |
| Box/CI | 120 MB binary, headless import/export, lavapipe screenshots, GitHub Actions export already green | Editor plus Android module ≈ 15–20 GB, reinstalled after each box refresh. Headless licence activation needs Shane's account credentials (we must not use his password) | Editor is 40–100 GB; it needs a GPU for the editor (the box has none) and an Epic login to download |
| Time to a polished result | Continuing: the first 30 minutes now play (intro → wreck → Tide-Puck → harvest → camp) | Restart the client from zero; 6–10 weeks to reach today's feature set again | Longer than Unity |

## Why Godot wins for Isles of Mythos *now*
1. **Money.** Shane wants a money-making game. On Unity Personal, the moment the game passes about AUD 300k
   trailing revenue we owe Pro seats, and on Unreal 5 % above USD 1M. Godot costs nothing at any scale.
2. **The box cannot run Unreal** (no GPU, 40+ GB), and Unity's licence activation needs Shane's credentials,
   which agents must not handle. Every box refresh would mean re-downloading 15–100 GB.
3. **The look is not limited by the engine.** The "asset-flip" problem is fixed by a consistent art direction
   (shared cel-PBR shader, palette, sun, post), which Godot already does (`IslesArtDirection`). Better free
   assets are reachable from Godot: CC0 packs, and Fab free Standard assets that Shane downloads with his own
   Epic login (no agent login needed) and that we import as glTF.
4. **Momentum.** Switching resets the client. The server, protocol, tests and CI are already Godot-shaped.

## What we give up (honest)
- Unity's Asset Store breadth (rigged/animated humans, UI kits, VFX) and mature mobile tooling: profiler,
  Addressables, ad/IAP SDKs. Godot equivalents: the GodotGooglePlayBilling plugin, AdMob community plugins,
  and our own profiler hooks.
- Unreal's photoreal ceiling, which the S23 cannot run at 60 FPS anyway.

## Revisit gate
Switch to Unity 6 Personal (not Unreal) only if, after the S23 device pass, **both** of these are true:
- (a) Godot cannot hold 60 FPS in the 30-minute loop after optimisation;
- (b) the free-asset art bar still fails Shane's visual review.

If that happens, the TS server and protocol contract stay as they are, and only the client is ported.

## Action items from this decision
- Post an asset-sourcing task to the HQ doc: Fab and CC0 free assets for Silas, UTC privateers, creatures and
  the raft, with licence notes.
- Shane (optional): download chosen Fab free assets with his Epic account into the Isles Drive folder; agents
  then import them with provenance.
