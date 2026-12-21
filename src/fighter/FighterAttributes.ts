/**
 * Fighter attribute data for the three fictional archetypes.
 * Values are the initial tuning values from the master specification.
 */
export type ArchetypeId = 'striker' | 'wrestler' | 'bjj';

export interface FighterAttributes {
  punchPower: number;
  punchSpeed: number;
  kickPower: number;
  kickSpeed: number;
  movement: number;
  stamina: number;
  recovery: number;
  headDefense: number;
  bodyDefense: number;
  legDefense: number;
  wrestling: number;
  takedownDefense: number;
  groundControl: number;
  submissionAttack: number;
  submissionDefense: number;
}

export interface FighterAppearance {
  skin: number;
  hair: number;
  shorts: number;
  shortsTrim: number;
  gloves: number;
  /** Multiplier on shoulder/chest width. */
  shoulderWidth: number;
  /** Multiplier on limb and torso thickness. */
  bulk: number;
  /** Multiplier on overall height. */
  height: number;
}

export interface FighterDefinition {
  id: ArchetypeId;
  name: string;
  archetype: string;
  attributes: FighterAttributes;
  /** Preferred striking/engagement distance in metres (spec 4.1). */
  preferredRange: number;
  appearance: FighterAppearance;
}

export const MAX_HEALTH = 100;

export const ARCHETYPES: Record<ArchetypeId, FighterDefinition> = {
  striker: {
    id: 'striker',
    name: 'Mateo "Viper" Reyes',
    archetype: 'Striker',
    preferredRange: 1.8,
    attributes: {
      punchPower: 88, punchSpeed: 90, kickPower: 80, kickSpeed: 85, movement: 90,
      stamina: 85, recovery: 82, headDefense: 78, bodyDefense: 75, legDefense: 75,
      wrestling: 48, takedownDefense: 60, groundControl: 40, submissionAttack: 35, submissionDefense: 48,
    },
    appearance: {
      skin: 0xc68a5e, hair: 0x1a120c, shorts: 0xb3121d, shortsTrim: 0xf2f2f2, gloves: 0x111111,
      shoulderWidth: 1.0, bulk: 0.95, height: 1.0,
    },
  },
  wrestler: {
    id: 'wrestler',
    name: 'Dmitri "Anvil" Volkov',
    archetype: 'Wrestler',
    preferredRange: 1.2,
    attributes: {
      punchPower: 70, punchSpeed: 68, kickPower: 62, kickSpeed: 65, movement: 75,
      stamina: 90, recovery: 85, headDefense: 75, bodyDefense: 80, legDefense: 75,
      wrestling: 94, takedownDefense: 92, groundControl: 95, submissionAttack: 65, submissionDefense: 85,
    },
    appearance: {
      skin: 0xe8c3a0, hair: 0x6b4a2b, shorts: 0x1846b8, shortsTrim: 0xe0c040, gloves: 0x111111,
      shoulderWidth: 1.1, bulk: 1.12, height: 0.97,
    },
  },
  bjj: {
    id: 'bjj',
    name: 'Rafael "Octopus" Lima',
    archetype: 'BJJ Specialist',
    preferredRange: 1.5,
    attributes: {
      punchPower: 65, punchSpeed: 70, kickPower: 60, kickSpeed: 65, movement: 72,
      stamina: 85, recovery: 80, headDefense: 75, bodyDefense: 80, legDefense: 75,
      wrestling: 70, takedownDefense: 72, groundControl: 90, submissionAttack: 96, submissionDefense: 95,
    },
    appearance: {
      skin: 0x8d5a3b, hair: 0x0d0a08, shorts: 0x15803d, shortsTrim: 0x111111, gloves: 0x111111,
      shoulderWidth: 0.98, bulk: 1.0, height: 1.03,
    },
  },
};

export function attributeTotal(a: FighterAttributes): number {
  let total = 0;
  for (const v of Object.values(a)) total += v;
  return total;
}

/** Generic attribute → multiplier mapping used by combat (spec 5.3): 0.75 + attr/100 × 0.5. */
export function attributeModifier(value: number): number {
  return 0.75 + (value / 100) * 0.5;
}

/**
 * Movement attribute → speed multiplier. Deliberately narrow (≈0.99–1.03) so the
 * spec's absolute movement speeds stay the baseline while fast fighters feel lighter.
 */
export function movementSpeedModifier(movement: number): number {
  return 0.85 + (movement / 100) * 0.2;
}
