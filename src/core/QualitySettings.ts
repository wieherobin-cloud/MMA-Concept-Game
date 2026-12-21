export type QualityLevel = 'low' | 'medium' | 'high';

export interface QualityPreset {
  level: QualityLevel;
  antialias: boolean;
  maxPixelRatio: number;
  shadows: boolean;
  shadowMapSize: number;
  /** PCF filter radius (higher = softer edges). */
  shadowRadius: number;
  /** Number of instanced crowd members (each 24 triangles). */
  crowdCount: number;
  /** Adds the third (rim/fill) dynamic light. */
  fillLight: boolean;
  /** Optional lightweight post-processing. Not implemented yet; always off. */
  postProcessing: boolean;
}

/**
 * Graphics presets. None of these change simulation, animation rate or gameplay.
 * Crowd budget: 24 tris × 1250 = 30,000 triangles at HIGH (spec limit 30k).
 */
export const QUALITY_PRESETS: Record<QualityLevel, QualityPreset> = {
  low: {
    level: 'low',
    antialias: false,
    maxPixelRatio: 1,
    shadows: true,
    shadowMapSize: 512,
    shadowRadius: 1,
    crowdCount: 450,
    fillLight: false,
    postProcessing: false,
  },
  medium: {
    level: 'medium',
    antialias: true,
    maxPixelRatio: 1.25,
    shadows: true,
    shadowMapSize: 1024,
    shadowRadius: 2,
    crowdCount: 900,
    fillLight: false,
    postProcessing: false,
  },
  high: {
    level: 'high',
    antialias: true,
    maxPixelRatio: 1.5,
    shadows: true,
    shadowMapSize: 2048,
    shadowRadius: 3,
    crowdCount: 1250,
    fillLight: true,
    postProcessing: false,
  },
};

const STORAGE_KEY = 'mma.quality';

export function loadQuality(): QualityLevel {
  try {
    const q = localStorage.getItem(STORAGE_KEY);
    if (q === 'low' || q === 'medium' || q === 'high') return q;
  } catch {
    /* storage unavailable */
  }
  return 'medium';
}

export function saveQuality(level: QualityLevel): void {
  try {
    localStorage.setItem(STORAGE_KEY, level);
  } catch {
    /* storage unavailable */
  }
}
