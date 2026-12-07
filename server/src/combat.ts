import { gameSettings } from "./admin/game-settings.js";
export type DamageType = "physical" | "fire" | "water" | "earth" | "air" | "lightning" | "ice" | "shadow" | "light" | "arcane";
export type StatusEffectId = "burn" | "poison" | "slow" | "stun";

export interface WeaponSpec {
  id: string;
  damage: number;
  range: number;
  cooldownMs: number;
  staminaCost: number;
  damageType: DamageType;
  delivery: "melee" | "projectile";
  projectileSpeed?: number;
  projectileRadius?: number;
  criticalChance: number;
  criticalMultiplier: number;
  status?: { id: StatusEffectId; durationMs: number; magnitude: number };
  ammoType?: string;
}

export const WEAPONS: Record<string, WeaponSpec> = {
  cutlass: { id: "cutlass", delivery: "melee", damage: 20, range: 1.6, cooldownMs: 450, staminaCost: 8, damageType: "physical", criticalChance: 0.08, criticalMultiplier: 1.75 },
  dagger: { id: "dagger", delivery: "melee", damage: 14, range: 1.4, cooldownMs: 300, staminaCost: 6, damageType: "physical", criticalChance: 0.18, criticalMultiplier: 2 },
  flintlock: { id: "flintlock", delivery: "projectile", projectileSpeed: 18, projectileRadius: 0.12, damage: 35, range: 8, cooldownMs: 900, staminaCost: 10, damageType: "physical", criticalChance: 0.12, criticalMultiplier: 2, ammoType: "ammo.flintlock" },
  musket: { id: "musket", delivery: "projectile", projectileSpeed: 20, projectileRadius: 0.12, damage: 52, range: 12, cooldownMs: 1500, staminaCost: 14, damageType: "physical", criticalChance: 0.1, criticalMultiplier: 2.1 },
  bow: { id: "bow", delivery: "projectile", projectileSpeed: 16, projectileRadius: 0.14, damage: 24, range: 10, cooldownMs: 700, staminaCost: 8, damageType: "physical", criticalChance: 0.1, criticalMultiplier: 1.8 },
  fire_spell: { id: "fire_spell", delivery: "projectile", projectileSpeed: 12, projectileRadius: 0.2, damage: 28, range: 7, cooldownMs: 1100, staminaCost: 16, damageType: "fire", criticalChance: 0.1, criticalMultiplier: 2, status: { id: "burn", durationMs: 2500, magnitude: 4 } },
  harpoon: { id: "harpoon", delivery: "projectile", projectileSpeed: 14, projectileRadius: 0.16, damage: 18, range: 9, cooldownMs: 1000, staminaCost: 12, damageType: "physical", criticalChance: 0.05, criticalMultiplier: 1.6 },
};

export interface StatusEffect {
  id: StatusEffectId;
  remainingMs: number;
  magnitude: number;
}

export interface ThreatEntry {
  userId: string;
  threat: number;
  lastHitAt: number;
}

export type CreatureAiState = "idle" | "alert" | "chase" | "attack" | "flee" | "stunned" | "dead";

export interface CreatureAbility {
  id: string;
  cooldownMs: number;
  range: number;
  damage: number;
  damageType: DamageType;
  status?: { id: StatusEffectId; durationMs: number; magnitude: number };
}

export interface CombatTarget {
  id: string;
  species: string;
  x: number;
  y: number;
  hitboxRadius: number;
  level: number;
  health: number;
  maxHealth: number;
  defense: number;
  element: DamageType;
  speed: number;
  attack: number;
  stamina: number;
  maxStamina: number;
  aiState: CreatureAiState;
  aggroRange: number;
  attackRange: number;
  attackCooldownMs: number;
  nextAttackAt: number;
  nextAbilityAt: number;
  statuses: StatusEffect[];
  threat: Map<string, ThreatEntry>;
}

export interface DamageResult {
  amount: number;
  critical: boolean;
  killed: boolean;
  statusApplied?: StatusEffect;
}

export interface CreatureAiResult {
  targetUserId: string | null;
  state: CreatureAiState;
  moveX: number;
  moveY: number;
  ability?: CreatureAbility;
}

const ELEMENT_MULTIPLIERS: Record<DamageType, Partial<Record<DamageType, number>>> = {
  physical: {},
  fire: { ice: 1.25, water: 0.75 },
  water: { fire: 1.25, earth: 0.85 },
  earth: { lightning: 1.25, air: 0.85 },
  air: { earth: 1.15, lightning: 0.9 },
  lightning: { water: 1.25, earth: 0.75 },
  ice: { air: 1.2, fire: 0.75 },
  shadow: { light: 1.2 },
  light: { shadow: 1.2 },
  arcane: { physical: 1.1 },
};

export const CREATURE_STATS: Record<string, {
  health: number; defense: number; element: DamageType; speed: number; attack: number; aggroRange: number; attackRange: number; attackCooldownMs: number; ability?: CreatureAbility;
}> = {
  fire_wisp: { health: 55, defense: 3, element: "fire", speed: 2.2, attack: 10, aggroRange: 6, attackRange: 1.3, attackCooldownMs: 1100, ability: { id: "ember_burst", cooldownMs: 3600, range: 3.5, damage: 13, damageType: "fire", status: { id: "burn", durationMs: 2200, magnitude: 3 } } },
  slime: { health: 45, defense: 2, element: "water", speed: 1.4, attack: 7, aggroRange: 5, attackRange: 1.2, attackCooldownMs: 1200, ability: { id: "acid_burst", cooldownMs: 3500, range: 3.5, damage: 10, damageType: "water", status: { id: "slow", durationMs: 1500, magnitude: 0.35 } } },
  boar: { health: 70, defense: 5, element: "earth", speed: 2.1, attack: 11, aggroRange: 6, attackRange: 1.4, attackCooldownMs: 1400, ability: { id: "charge", cooldownMs: 4000, range: 4, damage: 18, damageType: "earth" } },
  raptor: { health: 90, defense: 7, element: "air", speed: 2.7, attack: 14, aggroRange: 8, attackRange: 1.6, attackCooldownMs: 1000, ability: { id: "pounce", cooldownMs: 3000, range: 5, damage: 22, damageType: "air", status: { id: "stun", durationMs: 700, magnitude: 1 } } },
};

export function weaponFor(id: string | null | undefined): WeaponSpec | null {
  return id ? WEAPONS[id] ?? null : null;
}

export function distance(a: { x: number; y: number }, b: { x: number; y: number }): number {
  return Math.hypot(a.x - b.x, a.y - b.y);
}

export function mitigateDamage(rawDamage: number, defense: number): number {
  if (!Number.isFinite(rawDamage) || rawDamage <= 0) return 0;
  const safeDefense = Number.isFinite(defense) ? Math.max(0, defense) : 0;
  return Math.max(1, Math.round(rawDamage - safeDefense));
}

export function calculateDamage(weapon: WeaponSpec, target: Pick<CombatTarget, "defense" | "element">, random = Math.random()): DamageResult {
  const critical = random < weapon.criticalChance;
  const multiplier = ELEMENT_MULTIPLIERS[weapon.damageType][target.element] ?? 1;
  const raw = weapon.damage * (critical ? weapon.criticalMultiplier : 1) * multiplier;
  const amount = Math.max(1, Math.round(raw - target.defense));
  return { amount, critical, killed: false };
}

export function applyDamage(target: CombatTarget, weapon: WeaponSpec, random = Math.random()): DamageResult {
  const result = calculateDamage(weapon, target, random);
  target.health = Math.max(0, target.health - result.amount);
  const status = weapon.status ? { ...weapon.status } : undefined;
  if (status) {
    target.statuses = target.statuses.filter((entry) => entry.id !== status.id);
    target.statuses.push({ id: status.id, remainingMs: status.durationMs, magnitude: status.magnitude });
    result.statusApplied = { id: status.id, remainingMs: status.durationMs, magnitude: status.magnitude };
  }
  result.killed = target.health <= 0;
  return result;
}

export function tickStatusEffects(health: number, statuses: StatusEffect[], dtMs: number): { health: number; statuses: StatusEffect[]; damage: number } {
  if (!Number.isFinite(dtMs) || dtMs <= 0) return { health, statuses: statuses.map((status) => ({ ...status })), damage: 0 };
  let damage = 0;
  const next: StatusEffect[] = [];
  for (const status of statuses) {
    const activeMs = Math.min(dtMs, status.remainingMs);
    if (status.id === "burn" || status.id === "poison") damage += status.magnitude * activeMs / 1000;
    const remainingMs = status.remainingMs - dtMs;
    if (remainingMs > 0) next.push({ ...status, remainingMs });
  }
  return { health: Math.max(0, health - damage), statuses: next, damage };
}

export function tickStatuses(target: CombatTarget, dtMs: number): number {
  const result = tickStatusEffects(target.health, target.statuses, dtMs);
  target.statuses = result.statuses;
  target.health = result.health;
  return result.damage;
}

export function addThreat(target: CombatTarget, userId: string, amount: number, now = Date.now()): void {
  if (!userId || !Number.isFinite(amount) || amount <= 0) return;
  const current = target.threat.get(userId);
  target.threat.set(userId, { userId, threat: (current?.threat ?? 0) + amount, lastHitAt: now });
  if (target.aiState !== "dead") target.aiState = "alert";
}

export function selectThreatTarget(target: CombatTarget, candidates: Iterable<{ userId: string; x: number; y: number }>): { userId: string; x: number; y: number } | null {
  let selected: { userId: string; x: number; y: number } | null = null;
  let bestThreat = -1;
  for (const candidate of candidates) {
    const entry = target.threat.get(candidate.userId);
    if (!entry || distance(target, candidate) > target.aggroRange * 1.5) continue;
    if (entry.threat > bestThreat) {
      bestThreat = entry.threat;
      selected = candidate;
    }
  }
  return selected;
}

export function tickCreatureAi(target: CombatTarget, candidates: Iterable<{ userId: string; x: number; y: number }>, now = Date.now(), dtMs = 250): CreatureAiResult {
  if (target.health <= 0) {
    target.aiState = "dead";
    return { targetUserId: null, state: "dead", moveX: 0, moveY: 0 };
  }
  const candidateList = [...candidates];
  let selected = selectThreatTarget(target, candidateList);
  if (!selected) {
    for (const candidate of candidateList) {
      if (distance(target, candidate) <= target.aggroRange) {
        selected = candidate;
        addThreat(target, candidate.userId, 1, now);
        break;
      }
    }
  }
  if (!selected) {
    target.aiState = "idle";
    target.stamina = Math.min(target.maxStamina, target.stamina + dtMs * 0.01);
    return { targetUserId: null, state: "idle", moveX: 0, moveY: 0 };
  }
  const d = distance(target, selected);
  if (d > target.attackRange) {
    target.aiState = "chase";
    const dx = selected.x - target.x;
    const dy = selected.y - target.y;
    const length = Math.hypot(dx, dy) || 1;
    return { targetUserId: selected.userId, state: "chase", moveX: dx / length, moveY: dy / length };
  }
  target.aiState = "attack";
  const species = CREATURE_STATS[target.species];
  const ability = species?.ability && now >= target.nextAbilityAt && d <= species.ability.range ? species.ability : undefined;
  if (ability) target.nextAbilityAt = now + ability.cooldownMs;
  return { targetUserId: selected.userId, state: "attack", moveX: 0, moveY: 0, ability };
}

export function createCombatTarget(id: string, species: string, x: number, y: number, level: number): CombatTarget {
  const stats = CREATURE_STATS[species] ?? { health: 50, defense: 3, element: "physical", speed: 1.5, attack: 8, aggroRange: 5, attackRange: 1.2, attackCooldownMs: 1400 };
  // Admin AI settings (validated 0.25-3), applied when a creature is spawned.
  const ai = gameSettings().ai;
  const scaledHealth = stats.health + Math.max(0, level - 1) * 10;
  return {
    id, species, x, y, hitboxRadius: 0.35, level, health: scaledHealth, maxHealth: scaledHealth,
    defense: stats.defense + Math.max(0, level - 1), element: stats.element,
    speed: stats.speed, attack: Math.max(1, Math.round((stats.attack + Math.max(0, level - 1) * 2) * ai.creatureAttackMultiplier)),
    stamina: 100, maxStamina: 100, aiState: "idle", aggroRange: stats.aggroRange * ai.creatureAggroMultiplier, attackRange: stats.attackRange,
    attackCooldownMs: stats.attackCooldownMs,
    nextAttackAt: 0, nextAbilityAt: 0, statuses: [], threat: new Map(),
  };
}


export function isMeleeHit(attacker: { x: number; y: number }, target: { x: number; y: number; hitboxRadius: number }, facingX: number, facingY: number, range: number, arcWidth = 0.9): boolean {
  const length = Math.hypot(facingX, facingY);
  if (!Number.isFinite(length) || length === 0) return false;
  const dx = target.x - attacker.x;
  const dy = target.y - attacker.y;
  const forward = (dx * facingX + dy * facingY) / length;
  if (forward < -target.hitboxRadius || forward > range + target.hitboxRadius) return false;
  const lateral = Math.abs(dx * facingY - dy * facingX) / length;
  return lateral <= arcWidth / 2 + target.hitboxRadius;
}

export interface CombatProjectile {
  id: string;
  ownerUserId: string;
  targetId: string;
  x: number;
  y: number;
  vx: number;
  vy: number;
  radius: number;
  weapon: WeaponSpec;
  expiresAt: number;
  replayFingerprint: string;
  distanceTravelled: number;
  maxRange: number;
}

export function createProjectile(
  id: string,
  ownerUserId: string,
  target: CombatTarget,
  origin: { x: number; y: number },
  facingX: number,
  facingY: number,
  weapon: WeaponSpec,
  now: number,
  replayFingerprint = "",
): CombatProjectile | null {
  const length = Math.hypot(facingX, facingY);
  if (!Number.isFinite(length) || length === 0 || weapon.delivery !== "projectile" || !weapon.projectileSpeed) return null;
  return {
    id, ownerUserId, targetId: target.id, x: origin.x, y: origin.y,
    vx: facingX / length * weapon.projectileSpeed,
    vy: facingY / length * weapon.projectileSpeed,
    radius: weapon.projectileRadius ?? 0.12,
    weapon, replayFingerprint, distanceTravelled: 0, maxRange: weapon.range,
    expiresAt: now + Math.max(1, Math.ceil((weapon.range / weapon.projectileSpeed) * 1000)),
  };
}

export function advanceProjectile(projectile: CombatProjectile, target: CombatTarget, dtSeconds: number, now: number): "flying" | "hit" | "expired" {
  if (!Number.isFinite(dtSeconds) || dtSeconds <= 0 || now >= projectile.expiresAt) return "expired";
  const stepX = projectile.vx * dtSeconds;
  const stepY = projectile.vy * dtSeconds;
  const stepDistance = Math.hypot(stepX, stepY);
  if (!Number.isFinite(stepDistance) || stepDistance <= 0) return "expired";

  const remainingRange = Math.max(0, projectile.maxRange - projectile.distanceTravelled);
  const travel = Math.min(stepDistance, remainingRange);
  const ratio = stepDistance > 0 ? travel / stepDistance : 0;
  const startX = projectile.x;
  const startY = projectile.y;
  const endX = startX + stepX * ratio;
  const endY = startY + stepY * ratio;
  projectile.x = endX;
  projectile.y = endY;
  projectile.distanceTravelled += travel;

  const targetDx = endX - startX;
  const targetDy = endY - startY;
  const segmentLengthSquared = targetDx * targetDx + targetDy * targetDy;
  const targetOffsetX = target.x - startX;
  const targetOffsetY = target.y - startY;
  const projection = segmentLengthSquared > 0
    ? Math.max(0, Math.min(1, (targetOffsetX * targetDx + targetOffsetY * targetDy) / segmentLengthSquared))
    : 0;
  const closestX = startX + targetDx * projection;
  const closestY = startY + targetDy * projection;
  if (Math.hypot(target.x - closestX, target.y - closestY) <= projectile.radius + target.hitboxRadius) return "hit";
  if (projectile.distanceTravelled >= projectile.maxRange || now >= projectile.expiresAt) return "expired";
  return "flying";
}

export function creatureAbilityDamage(target: CombatTarget, ability: CreatureAbility): DamageResult {
  const pseudoWeapon: WeaponSpec = {
    id: ability.id, damage: ability.damage, range: ability.range, cooldownMs: ability.cooldownMs,
    delivery: "melee",
    staminaCost: 0, damageType: ability.damageType, criticalChance: 0, criticalMultiplier: 1, status: ability.status,
  };
  return applyDamage(target, pseudoWeapon, 1);
}
