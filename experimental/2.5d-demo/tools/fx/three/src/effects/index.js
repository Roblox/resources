import * as ambient from "./ambient.js";
import { capGlow } from "./cap.js";
import * as fire from "./fire.js";
import * as impact from "./impact.js";
import { createLamp } from "./lamp.js";
import * as magic from "./magic.js";
import * as mage from "./mage.js";
import * as party from "./party.js";
import * as perfect from "./perfect.js";
import * as timing from "./timing.js";
import { createBattleIntro, createFocusLines, createImpactStar } from "./screen.js";
import { createDashStreak, createSlash } from "./slash.js";
import * as world from "./world.js";

// Every effect that a book can name (books.js `effect`): a function of (ctx, options) that returns
// { root, palette, update(t) }.
const MAKERS = {
	lamp: createLamp,
	slash: createSlash,
	dashStreak: createDashStreak,
	hitSpark: impact.createHitSpark,
	hitCrit: impact.createHitCrit,
	parryFlash: impact.createParryFlash,
	perfectGlint: impact.createPerfectGlint,
	glint: impact.createGlint,
	knifeHit: impact.createKnifeHit,
	breakShatter: impact.createBreakShatter,
	shieldChip: impact.createShieldChip,
	dodgeDust: impact.createDodgeDust,
	goblinDust: impact.createGoblinDust,
	koPoof: impact.createKoPoof,
	knife: impact.createKnife,
	fireball: fire.createFireball,
	fireBurst: fire.createFireBurst,
	rainfireDrop: fire.createRainfireDrop,
	heal: magic.createHeal,
	potionPop: magic.createPotionPop,
	buffUp: magic.createBuffUp,
	levelUp: magic.createLevelUp,
	warCry: magic.createWarCry,
	mageCharge: magic.createMageCharge,
	victoryStars: magic.createVictoryStars,
	pollen: ambient.createPollen,
	petals: ambient.createPetals,
	battleIntro: createBattleIntro,
	butterflies: world.createButterflies,
	leaves: world.createLeaves,
	waterfallFoam: world.createWaterfallFoam,
	waterGlints: world.createWaterGlints,
	chimneySmoke: world.createChimneySmoke,
	sunbeams: world.createSunbeams,
	dustMotes: world.createDustMotes,
	windStreaks: world.createWindStreaks,
	birds: world.createBirds,
	turnRing: world.createTurnRing,
	goblinAlert: world.createGoblinAlert,
	godRays: world.createGodRays,
	rippleRings: world.createRippleRings,
	creekSparkle: world.createCreekSparkle,
	leafGust: world.createLeafGust,
	grassRipple: world.createGrassRipple,
	perfectBurst: perfect.createPerfectBurst,
	perfectRingFloor: perfect.createPerfectRingFloor,
	hitHeavy: impact.createHitHeavy,
	parryBurst: impact.createParryBurst,
	breakBurst: impact.createBreakBurst,
	speedLines: impact.createSpeedLines,
	summonCircleFloor: mage.createSummonCircleFloor,
	summonSigil: mage.createSummonSigil,
	runeMotes: mage.createRuneMotes,
	mageChargeBig: mage.createMageChargeBig,
	fireballBig: fire.createFireballBig,
	fireBurstBig: fire.createFireBurstBig,
	focusLines: createFocusLines,
	impactStar: createImpactStar,
	arrows: party.createArrows,
	piercingArrow: party.createPiercingArrow,
	arrowHit: party.createArrowHit,
	pierceBurst: party.createPierceBurst,
	arrowRain: party.createArrowRain,
	bowCharge: party.createBowCharge,
	hawkEyeAura: party.createHawkEyeAura,
	arcaneBolt: party.createArcaneBolt,
	arcaneHit: party.createArcaneHit,
	frostLance: party.createFrostLance,
	frostBurst: party.createFrostBurst,
	thunderStrike: party.createThunderStrike,
	mageCastGlow: party.createMageCastGlow,
	manaWardAura: party.createManaWardAura,
	maceHit: party.createMaceHit,
	healLight: party.createHealLight,
	prayerRingFloor: party.createPrayerRingFloor,
	holyPillar: party.createHolyPillar,
	holyBurst: party.createHolyBurst,
	blessingAura: party.createBlessingAura,
	reviveFeathers: party.createReviveFeathers,
	timingRing: timing.createTimingRing,
	timingSigil: timing.createTimingSigil,
	timingBurst: timing.createTimingBurst,
	timingFlash: timing.createTimingFlash,
};

// A glow book's options carry `glowCap` (books.js withGlow): its effect is made without it and then gets the cap pass on
// its glow layer (effects/cap.js), so that the glow lights what it covers and never paints over it.
export const EFFECTS = Object.fromEntries(
	Object.entries(MAKERS).map(([name, make]) => [
		name,
		(ctx, options) => {
			const { glowCap = null, ...rest } = options ?? {};
			const effect = make(ctx, options === undefined ? undefined : rest);
			return glowCap ? capGlow(effect, glowCap) : effect;
		},
	])
);
